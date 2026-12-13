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

/// No STUN or TURN servers: everyone is on the same local network, so the
/// devices' own addresses are enough. (Untested on devices so far.)
const _configuration = <String, dynamic>{
  'iceServers': <Map<String, dynamic>>[],
  'sdpSemantics': 'unified-plan',
};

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
      final connection = await createPeerConnection(_configuration);
      final peer = _Peer(connection);
      _connections[viewerId] = peer;
      for (final track in _stream.getTracks()) {
        final sender = await connection.addTrack(track, _stream);
        peer.senders.add(sender);
        if (track.kind == 'video') await _tune(sender);
      }
      // Network routes found by WebRTC go to the viewer as they turn up.
      connection.onIceCandidate = (candidate) {
        if (candidate.candidate == null) return;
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

  /// Video settings for a local network (owner's report 2026-12-14: poor
  /// quality and frame rate on viewers). By default WebRTC treats a shared
  /// screen as "keep the resolution, drop frames" and caps the bit rate
  /// for the internet. On a home network there is room for much more, and
  /// smooth motion matters as much as sharpness. Not yet measured on the
  /// devices; see record 0011.
  Future<void> _tune(RTCRtpSender sender) async {
    try {
      final parameters = sender.parameters;
      parameters.degradationPreference = RTCDegradationPreference.BALANCED;
      for (final encoding in parameters.encodings ?? <RTCRtpEncoding>[]) {
        encoding.maxBitrate = 8000000; // 8 Mbit/s
        encoding.maxFramerate = 30;
        encoding.scaleResolutionDownBy = 1.0;
      }
      await sender.setParameters(parameters);
    } catch (_) {
      // Older systems may refuse a setting; the defaults still work.
    }
  }

  Future<void> _onSignal(RoomSignal signal) async {
    final peer = _connections[signal.viewerId];
    if (peer == null) return;
    try {
      if (signal.type == Msg.answer) {
        await peer.connection.setRemoteDescription(
          RTCSessionDescription(
            signal.data['sdp'] as String?,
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
    await peer?.connection.close();
  }

  /// Swaps in a new capture (after the lock screen ended the old one,
  /// record 0009). Each viewer's connection keeps going; only the picture
  /// it carries changes, so nobody has to join again.
  Future<void> replaceStream(MediaStream stream) async {
    _stream = stream;
    final video = stream.getVideoTracks().firstOrNull;
    for (final peer in _connections.values) {
      for (final sender in peer.senders) {
        if (sender.track?.kind == 'video' || sender.track == null) {
          await sender.replaceTrack(video);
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

  Future<void> addCandidate(Map<String, dynamic> data) async {
    final candidate = RTCIceCandidate(
      data['candidate'] as String?,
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
