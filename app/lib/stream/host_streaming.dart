/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or (at
    your option) any later version.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero
    General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program. If not, see https://www.gnu.org/licenses/.

    SPDX-License-Identifier: AGPL-3.0-or-later

    GitHub Repository/Branch with latest version, documentation, etc:
    https://github.com/Coffilhg/Screen
    Stars are appreciated!
*/

// The WebRTC side of hosting (record 0005): one connection per viewer,
// carrying the captured screen. All the setup messages ("signalling") go
// through the room's encrypted channel, which ties the video to the room's
// key and password.

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../net/connection.dart';
import '../net/room_server.dart';
import 'link_stats.dart';
import 'sdp.dart';

/// Every connection's settings, on both sides (viewer_streaming.dart).
const peerConfiguration = <String, dynamic>{
  // No STUN or TURN servers: everyone is on the same local network, so the
  // devices' own addresses are enough.
  'iceServers': <Map<String, dynamic>>[],
  'sdpSemantics': 'unified-plan',
  // Sound and video go over UDP only (record 0011). Understood by
  // flutter_webrtc on Android; everywhere, TCP routes are also dropped
  // before they are sent or used (`isTcpCandidate`).
  'tcpCandidatePolicy': 'disabled',
};

/// A host built with `--dart-define=SCREEN_STATS=true` writes each
/// viewer's connection figures to the system log every two seconds.
const _logStats = bool.fromEnvironment('SCREEN_STATS');

class HostStreaming {
  HostStreaming(this._server, this._stream) {
    _subscriptions = [
      _server.joined.listen((viewer) => _connect(viewer.id)),
      _server.left.listen((viewer) => _disconnect(viewer.id)),
      _server.signals.listen(_onSignal),
    ];
  }

  final RoomServer _server;
  MediaStream _stream;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _connections = <String, _Peer>{};

  Future<void> _connect(String viewerId) async {
    try {
      final connection = await createPeerConnection(peerConfiguration);
      final peer = _Peer(connection);
      _connections[viewerId] = peer;
      for (final track in _stream.getTracks()) {
        final sender = await connection.addTrack(track, _stream);
        peer.senders.add(sender);
        if (track.kind == 'video') {
          await _tune(sender, bitrate: 8000000, framerate: 30); // 8 Mbit/s
          _fitSize(viewerId, peer, sender).ignore();
        } else {
          await _tune(sender, bitrate: 128000); // 128 kbit/s, as in sdp.dart
        }
      }
      if (_logStats) peer.logEvery(const Duration(seconds: 2), viewerId);
      // Network routes found by WebRTC go to the viewer as they turn up.
      connection.onIceCandidate = (candidate) {
        final text = candidate.candidate;
        if (text == null || isTcpCandidate(text)) return;
        _server.sendSignal(viewerId, Msg.candidate, {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        });
      };
      final offer = await connection.createOffer();
      await connection.setLocalDescription(offer);
      await _server.sendSignal(viewerId, Msg.offer, {
        'type': offer.type,
        'sdp': offer.sdp,
      });
    } catch (_) {
      // Most likely the viewer left while this was being set up. Without a
      // video connection they still have the chat.
      await _disconnect(viewerId);
    }
  }

  /// Settings for a local network (owner's report 2026-12-14: poor
  /// quality and frame rate on viewers). By default WebRTC treats a shared
  /// screen as "keep the resolution, drop frames" and caps the bit rate
  /// for the internet. On a home network there is room for much more, and
  /// smooth motion matters as much as sharpness (record 0011).
  Future<void> _tune(
    RTCRtpSender sender, {
    required int bitrate,
    int? framerate,
  }) async {
    try {
      final parameters = sender.parameters;
      if (framerate != null) {
        parameters.degradationPreference = RTCDegradationPreference.BALANCED;
      }
      for (final encoding in parameters.encodings ?? <RTCRtpEncoding>[]) {
        encoding.maxBitrate = bitrate;
        if (framerate != null) {
          encoding.maxFramerate = framerate;
          encoding.scaleResolutionDownBy = 1.0;
        }
      }
      await sender.setParameters(parameters);
    } catch (_) {
      // Older systems may refuse a setting; the defaults still work.
    }
  }

  /// The longest side of the picture viewers get, in pixels (record 0011).
  /// Measured on a phone sharing 1080x2340: the Wi-Fi carried about 3-6
  /// Mbit/s, thin for that many pixels, and cheaper phones' hardware
  /// decoders often stop at 1920. Fewer pixels give each one more of the
  /// data, so the picture is cleaner, and every viewer can decode it.
  static const maxSide = 1920;

  /// Scales the picture down to [maxSide] once its size is known. The
  /// size comes from WebRTC's own figures for the capture, which work the
  /// same for a phone and a computer screen of any size.
  Future<void> _fitSize(
    String viewerId,
    _Peer peer,
    RTCRtpSender sender,
  ) async {
    for (var tries = 0; tries < 40; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (_connections[viewerId] != peer) return; // the viewer left
      final size = await sourceSize(peer.connection);
      if (size == null) continue;
      final (width, height) = size;
      final longest = width > height ? width : height;
      final scale = longest > maxSide ? longest / maxSide : 1.0;
      try {
        final parameters = sender.parameters;
        for (final encoding in parameters.encodings ?? <RTCRtpEncoding>[]) {
          encoding.scaleResolutionDownBy = scale;
        }
        await sender.setParameters(parameters);
      } catch (_) {
        // Refused: the full size still works.
      }
      return;
    }
  }

  Future<void> _onSignal(RoomSignal signal) async {
    final peer = _connections[signal.viewerId];
    if (peer == null) return;
    try {
      if (signal.type == Msg.answer) {
        final sdp = signal.data['sdp'] as String?;
        await peer.connection.setRemoteDescription(
          RTCSessionDescription(
            sdp == null ? null : videoStartBitrate(opusForMedia(sdp)),
            signal.data['type'] as String?,
          ),
        );
        await peer.flushCandidates();
      } else if (signal.type == Msg.candidate) {
        await peer.addCandidate(signal.data);
      }
    } catch (_) {
      // A broken answer from one viewer only ends that viewer's video.
      await _disconnect(signal.viewerId);
    }
  }

  Future<void> _disconnect(String viewerId) async {
    final peer = _connections.remove(viewerId);
    peer?.stopLogging();
    await peer?.connection.close();
  }

  /// Swaps in a new capture (after the lock screen ended the old one,
  /// record 0009). Each viewer's connection keeps going; only the picture
  /// and sound it carries change, so nobody has to join again.
  Future<void> replaceStream(MediaStream stream) async {
    _stream = stream;
    final video = stream.getVideoTracks().firstOrNull;
    final audio = stream.getAudioTracks().firstOrNull;
    for (final peer in _connections.values) {
      for (final sender in peer.senders) {
        // `kind` is fixed when the sender is made; its track may be gone.
        final kind = sender.track?.kind;
        if (kind == 'video') {
          await sender.replaceTrack(video);
        } else if (kind == 'audio' && audio != null) {
          await sender.replaceTrack(audio);
        }
      }
    }
  }

  /// How many frames have been encoded for the first viewer, or null with
  /// nobody watching. A number that stops growing while the screen
  /// changes means the capture has ended.
  Future<int?> framesEncoded() async {
    final peer = _connections.values.firstOrNull;
    if (peer == null) return null;
    for (final report in await peer.connection.getStats()) {
      if (report.type == 'outbound-rtp' && report.values['kind'] == 'video') {
        final frames = report.values['framesEncoded'];
        if (frames is num) return frames.toInt();
      }
    }
    return null;
  }

  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    for (final id in _connections.keys.toList()) {
      await _disconnect(id);
    }
  }
}

/// One WebRTC connection, plus the network routes that arrived before it
/// was ready for them (they may not be added before the answer is set).
class _Peer {
  _Peer(this.connection);
  final RTCPeerConnection connection;
  final senders = <RTCRtpSender>[];
  final _early = <RTCIceCandidate>[];
  bool _ready = false;
  Timer? _logger;

  void logEvery(Duration period, String viewerId) {
    final stats = LinkStats(connection, sending: true);
    _logger = Timer.periodic(period, (_) async {
      // `print` reaches the system log (logcat on Android) in any build.
      // ignore: avoid_print
      print('screen-stats ${viewerId.substring(0, 4)}: ${await stats.line()}');
    });
  }

  void stopLogging() => _logger?.cancel();

  Future<void> addCandidate(Map<String, dynamic> data) async {
    final text = data['candidate'] as String?;
    if (text != null && isTcpCandidate(text)) return; // UDP only
    final candidate = RTCIceCandidate(
      text,
      data['sdpMid'] as String?,
      data['sdpMLineIndex'] as int?,
    );
    if (_ready) {
      await connection.addCandidate(candidate);
    } else {
      _early.add(candidate);
    }
  }

  Future<void> flushCandidates() async {
    _ready = true;
    for (final candidate in _early) {
      await connection.addCandidate(candidate);
    }
    _early.clear();
  }
}
