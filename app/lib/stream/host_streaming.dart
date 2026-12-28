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
// carrying the captured screen and sound. All the setup messages
// ("signalling") go through the room's encrypted channel, which ties the
// video to the room's key and password.
//
// Every two seconds it also reads each connection's figures: they feed the
// host's bandwidth bar, and in Auto they keep the video under a share of
// the estimated bandwidth (records 0011, 0012).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../net/connection.dart';
import '../net/room_server.dart';
import 'link_stats.dart';
import 'sdp.dart';
import 'stream_settings.dart';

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

/// One viewer's connection, as the host's bandwidth bar shows it.
class ViewerLink {
  const ViewerLink(this.name, this.reading);
  final String name;
  final LinkReading reading;
}

class HostStreaming {
  HostStreaming(this._server, this._stream, [StreamSettings? settings])
    : _settings = settings ?? const StreamSettings() {
    _subscriptions = [
      _server.joined.listen((viewer) => _connect(viewer.id)),
      _server.left.listen((viewer) => _disconnect(viewer.id)),
      _server.signals.listen(_onSignal),
    ];
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  final RoomServer _server;
  MediaStream _stream;
  StreamSettings _settings;
  late final List<StreamSubscription<Object?>> _subscriptions;
  late final Timer _timer;
  final _connections = <String, _Peer>{};
  bool _checking = false;

  /// Each viewer's connection, every two seconds (empty with nobody
  /// watching).
  final links = ValueNotifier<List<ViewerLink>>(const []);

  /// Applies the host's new picture settings to every viewer at once.
  Future<void> apply(StreamSettings settings) async {
    _settings = settings;
    for (final peer in _connections.values.toList()) {
      await peer.configure(settings);
    }
  }

  /// Puts HEVC (H265) at the front of the video formats this host offers.
  ///
  /// HEVC needs about half the data of H264 for the same picture, which
  /// matters on a busy 2.4 GHz Wi-Fi: in our tests a phone sending HEVC
  /// showed 14-27 frames a second where H264 showed 3-11 (record 0011).
  /// Only the order changes, nothing is removed: a viewer that cannot
  /// take HEVC answers with the next format it can (H264), so this is
  /// safe to offer everyone.
  ///
  /// Kept to Android hosts because that is all we measured; computers
  /// keep WebRTC's own order.
  Future<void> _preferHevc(RTCPeerConnection connection) async {
    // `?? []`: the plugin may report no list at all; treat it as empty.
    final all = (await getRtpSenderCapabilities('video')).codecs ?? [];
    final hevc = all.where((c) => c.mimeType == 'video/H265').toList();
    if (hevc.isEmpty) return; // this phone cannot send HEVC
    final rest = all.where((c) => c.mimeType != 'video/H265');
    for (final t in await connection.getTransceivers()) {
      if (t.sender.track?.kind == 'video') {
        // `...` spreads both lists into one new list, HEVC first.
        await t.setCodecPreferences([...hevc, ...rest]);
      }
    }
  }

  Future<void> _connect(String viewerId) async {
    try {
      final connection = await createPeerConnection(peerConfiguration);
      if (_logStats) {
        // Which video formats this device can send (HEVC is H265).
        final codecs = await getRtpSenderCapabilities('video');
        // ignore: avoid_print
        print(
          'screen-stats host codecs: '
          '${codecs.codecs?.map((c) => c.mimeType).toSet().join(' ')}',
        );
      }
      final peer = _Peer(connection);
      _connections[viewerId] = peer;
      for (final track in _stream.getTracks()) {
        final sender = await connection.addTrack(track, _stream);
        if (track.kind == 'video') {
          peer.video = sender;
        } else {
          peer.audio = sender;
          await _limitSound(sender);
        }
      }
      await peer.configure(_settings);
      // Offer HEVC (H265) first when this phone can send it (record 0011).
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _preferHevc(connection);
      }
      // Network routes found by WebRTC go to the viewer as they turn up.
      connection.onIceCandidate = (candidate) {
        final text = candidate.candidate;
        if (text == null || isTcpCandidate(text)) return;
        _server.sendSignal(viewerId, Msg.candidate, {
          'candidate': text,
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

  // Sound needs little: 128 kbit/s, as asked for in sdp.dart.
  static Future<void> _limitSound(RTCRtpSender sender) async {
    try {
      final parameters = sender.parameters;
      for (final encoding in parameters.encodings ?? <RTCRtpEncoding>[]) {
        encoding.maxBitrate = 128000;
      }
      await sender.setParameters(parameters);
    } catch (_) {
      // Refused: Opus's own limit still applies.
    }
  }

  /// Reads every connection's figures, adjusts each to them (the size once
  /// the capture's size is known; in Auto, the bit rate), and updates
  /// [links].
  Future<void> _check() async {
    if (_checking) return; // the previous round is still running
    _checking = true;
    try {
      final result = <ViewerLink>[];
      for (final MapEntry(key: id, value: peer)
          in _connections.entries.toList()) {
        final LinkReading reading;
        try {
          reading = await peer.stats.read();
        } catch (_) {
          continue; // closed meanwhile
        }
        if (_logStats) {
          // `print` reaches the system log (logcat on Android) in any build.
          // ignore: avoid_print
          print('screen-stats ${id.substring(0, 4)}: ${reading.line()}');
        }
        await peer.configure(_settings, reading: reading);
        result.add(ViewerLink(_server.viewerName(id) ?? 'A viewer', reading));
      }
      if (!_closed) links.value = result;
    } finally {
      _checking = false;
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
            sdp == null ? null : videoBitrates(opusForMedia(sdp)),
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
  /// record 0009, or a computer captures at a new frame rate, record
  /// 0012). Each viewer's connection keeps going; only the picture and
  /// sound it carries change, so nobody has to join again.
  Future<void> replaceStream(MediaStream stream) async {
    _stream = stream;
    final video = stream.getVideoTracks().firstOrNull;
    final audio = stream.getAudioTracks().firstOrNull;
    for (final peer in _connections.values) {
      await peer.video?.replaceTrack(video);
      if (audio != null) await peer.audio?.replaceTrack(audio);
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

  bool _closed = false;

  Future<void> close() async {
    _closed = true;
    _timer.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    for (final id in _connections.keys.toList()) {
      await _disconnect(id);
    }
    links.value = const [];
  }
}

class _Peer {
  _Peer(this.connection) : stats = LinkStats(connection, sending: true);
  final RTCPeerConnection connection;
  final LinkStats stats;
  RTCRtpSender? video;
  RTCRtpSender? audio;
  final _early = <RTCIceCandidate>[];
  bool _ready = false;

  // What the video sender was last set to, to change it only when needed.
  StreamSettings? _settings;
  double _scale = 1.0;
  (int, int)? _source;

  // One change at a time: settings and the two-second check can overlap.
  Future<void> _queue = Future.value();

  /// Sets the video sender from [settings] and, when given, the latest
  /// [reading] of this connection.
  Future<void> configure(StreamSettings settings, {LinkReading? reading}) {
    final done = _queue.then((_) => _configure(settings, reading));
    _queue = done.catchError((Object _) {});
    return done;
  }

  Future<void> _configure(StreamSettings settings, LinkReading? reading) async {
    final sender = video;
    if (sender == null) return;
    final width = reading?.sourceWidth, height = reading?.sourceHeight;
    if (width != null && height != null && width > 0 && height > 0) {
      _source = (width, height);
    }
    final source = _source;
    _pickAutoSide(settings, reading);
    final scale = source == null
        ? 1.0
        : settings.scaleFor(source.$1, source.$2, autoSide: _autoSide);
    final changed = settings != _settings || scale != _scale;
    if (!changed) return;
    try {
      final parameters = sender.parameters;
      parameters.degradationPreference = settings.degradation;
      for (final encoding in parameters.encodings ?? <RTCRtpEncoding>[]) {
        encoding.maxBitrate = maxBitrate;
        encoding.maxFramerate = settings.maxFramerate;
        encoding.scaleResolutionDownBy = scale;
      }
      await sender.setParameters(parameters);
      _settings = settings;
      _scale = scale;
    } catch (_) {
      // Refused (or the viewer left): the previous settings stay.
    }
  }

  // Auto's longer side for this viewer: picked from their bandwidth
  // estimate (StreamSettings.autoSideFor), so a viewer on a slow link gets
  // a smaller picture without making it worse for the others. It shrinks
  // after two readings in a row (4 s) say so, and grows one step at a time
  // after three (6 s), so it does not flap.
  int _autoSide = StreamSettings.autoMaxSide;
  int _smaller = 0, _larger = 0;

  void _pickAutoSide(StreamSettings settings, LinkReading? reading) {
    final estimate = reading?.estimate, source = _source;
    if (settings.size != null || estimate == null || source == null) return;
    var wanted = settings.autoSideFor(
      estimate,
      source.$1,
      source.$2,
      sound: reading?.audioRate ?? 0,
    );
    // WebRTC drops frames for the bandwidth (it never resizes, see
    // StreamSettings.degradation): unless sharpness comes first, a smaller
    // picture is the better trade.
    final sent = reading?.fps;
    final sides = StreamSettings.autoSides;
    if (reading?.limit == 'bandwidth' &&
        settings.priority != Priority.sharpness &&
        sent != null &&
        sent < settings.plannedFps * 0.75 &&
        wanted >= _autoSide &&
        _autoSide != sides.last) {
      wanted = sides[sides.indexOf(_autoSide) + 1];
    }
    if (wanted < _autoSide) {
      _larger = 0;
      if (++_smaller >= 2) {
        _autoSide = wanted;
        _smaller = 0;
      }
    } else if (wanted > _autoSide) {
      _smaller = 0;
      if (++_larger >= 3) {
        _autoSide = sides[sides.indexOf(_autoSide) - 1]; // one step up
        _larger = 0;
      }
    } else {
      _smaller = _larger = 0;
    }
  }

  /// The most the video may use: only a generous ceiling. WebRTC's own
  /// rate control aims below its estimate of the bandwidth (79-89% in the
  /// measurements, record 0012), which is the headroom Auto keeps. Capping
  /// it lower was tried and dropped: WebRTC learns that there is more room
  /// only by trying, so a cap under its estimate let the estimate only
  /// fall.
  static const maxBitrate = 20000000; // 20 Mbit/s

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
