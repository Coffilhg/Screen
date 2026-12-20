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

// The WebRTC side of watching (record 0005): answers the host's offer and
// shows the incoming video.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../net/connection.dart';
import '../net/room_client.dart';
import 'host_streaming.dart' show peerConfiguration;
import 'link_stats.dart';
import 'sdp.dart';

/// A viewer built with `--dart-define=SCREEN_STATS=true` writes its
/// connection figures to the system log every two seconds (record 0011).
const _logStats = bool.fromEnvironment('SCREEN_STATS');

class ViewerStreaming {
  /// [onlyNetwork]: an address prefix such as "192.168.49." when the room
  /// was joined over Wi-Fi Direct (record 0013). Only routes on that
  /// network are tried first, so the video takes the direct path and not
  /// the router, which both phones may also be on. If that does not
  /// connect in [directWait], the other routes are tried too: measured
  /// with an Android 12 host, WebRTC could not send over its Wi-Fi Direct
  /// group at all, so the video went nowhere.
  ViewerStreaming(this._client, this.renderer, {this.onlyNetwork}) {
    _subscription = _client.signals.listen(_onSignal);
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _measure());
  }

  late final Timer _timer;

  /// What arrives here (size, frame rate, bit rate), every two seconds
  /// once connected (record 0012).
  final reading = ValueNotifier<LinkReading?>(null);

  Future<void> _measure() async {
    final stats = _stats;
    if (stats == null) return;
    try {
      final latest = await stats.read();
      if (_stats != stats) return; // a new connection meanwhile
      reading.value = latest;
      if (_logStats) {
        // ignore: avoid_print
        print('screen-stats viewer: ${latest.line()}');
      }
    } catch (_) {
      // Closed meanwhile.
    }
  }

  final RoomClient _client;
  final String? onlyNetwork;

  /// How long the direct path gets before the router is tried too.
  static const directWait = Duration(seconds: 8);

  // Routes held back while only the direct network is tried: the host's,
  // and this device's own (not yet sent).
  final _heldRemote = <RTCIceCandidate>[];
  final _heldLocal = <RTCIceCandidate>[];
  bool _wide = false; // every network allowed now
  bool _connected = false;
  Timer? _fallback;

  // Whether a route may be tried now: never over TCP (UDP only), and
  // only on [onlyNetwork] until the direct path has had its chance.
  bool _usable(String candidate) {
    final prefix = onlyNetwork;
    if (prefix == null || _wide) return true;
    return candidateAddress(candidate)?.startsWith(prefix) ?? false;
  }

  /// The direct path did not connect in time: tries the router too.
  Future<void> _widen(RTCPeerConnection connection) async {
    if (_wide || _connected || _connection != connection) return;
    _wide = true;
    _report(
      'The video goes through the router: these phones could not send it '
      'directly. The chat stays on the direct connection.',
    );
    for (final candidate in _heldRemote) {
      await connection.addCandidate(candidate);
    }
    for (final candidate in _heldLocal) {
      await _sendCandidate(candidate);
    }
    _heldRemote.clear();
    _heldLocal.clear();
  }

  Future<void> _sendCandidate(RTCIceCandidate candidate) =>
      _client.sendSignal(Msg.candidate, {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });

  /// Where the video is drawn; shown by an `RTCVideoView`.
  final RTCVideoRenderer renderer;
  late final StreamSubscription<(int, Map<String, dynamic>)> _subscription;
  RTCPeerConnection? _connection;
  LinkStats? _stats;
  final _early = <RTCIceCandidate>[];
  final _sound = <MediaStreamTrack>[];
  bool _soundOn = true;
  final _state = StreamController<String>.broadcast();

  /// Short status lines for the screen ("Connecting…", "Connected", …).
  Stream<String> get state => _state.stream;

  Future<void> _onSignal((int, Map<String, dynamic>) signal) async {
    final (type, data) = signal;
    try {
      if (type == Msg.offer) {
        await _answer(data);
      } else if (type == Msg.candidate) {
        final text = data['candidate'] as String?;
        if (text == null || isTcpCandidate(text)) return; // UDP only
        final candidate = RTCIceCandidate(
          text,
          data['sdpMid'] as String?,
          data['sdpMLineIndex'] as int?,
        );
        if (!_usable(text)) {
          _heldRemote.add(candidate);
          return;
        }
        final connection = _connection;
        if (connection == null) {
          _early.add(candidate);
        } else {
          await connection.addCandidate(candidate);
        }
      }
    } catch (error) {
      _report('The video could not be set up: $error');
    }
  }

  Future<void> _answer(Map<String, dynamic> offer) async {
    _report('Connecting…');
    await _connection?.close();
    _sound.clear();
    _fallback?.cancel();
    _connected = false;
    final connection = await createPeerConnection(peerConfiguration);
    connection.onTrack = (event) {
      // The host's sound plays by itself as soon as it arrives; muting
      // only switches this viewer's copy off.
      if (event.track.kind == 'audio') {
        _sound.add(event.track);
        event.track.enabled = _soundOn;
      }
      if (event.streams.isNotEmpty) renderer.srcObject = event.streams.first;
    };
    connection.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _connected = true;
          _report('Connected');
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _report(
            'The video could not get through. The room chat still works.',
          );
        default:
          break;
      }
    };
    connection.onIceCandidate = (candidate) {
      final text = candidate.candidate;
      if (text == null || isTcpCandidate(text)) return; // UDP only
      if (_usable(text)) {
        _sendCandidate(candidate);
      } else {
        _heldLocal.add(candidate);
      }
    };
    if (onlyNetwork != null && !_wide) {
      _fallback = Timer(directWait, () => _widen(connection));
    }
    await connection.setRemoteDescription(
      RTCSessionDescription(offer['sdp'] as String?, offer['type'] as String?),
    );
    _connection = connection;
    _stats = LinkStats(connection, sending: false);
    for (final candidate in _early) {
      await connection.addCandidate(candidate);
    }
    _early.clear();
    final answer = await connection.createAnswer();
    await connection.setLocalDescription(answer);
    await _client.sendSignal(Msg.answer, {
      'type': answer.type,
      'sdp': answer.sdp,
    });
  }

  /// Whether the host's sound plays here. On by default.
  bool get soundOn => _soundOn;

  set soundOn(bool on) {
    _soundOn = on;
    for (final track in _sound) {
      track.enabled = on;
    }
  }

  /// Whether the host sends sound at all (known once the video is set up).
  bool get hasSound => _sound.isNotEmpty;

  /// One line on how the connection is doing, for diagnostics.
  Future<String> statsLine() async =>
      await _stats?.line() ?? 'not connected yet';

  /// How many video frames have been decoded so far (0 before the video
  /// starts). For diagnostics: a number that stops growing is a frozen
  /// picture.
  Future<int> framesDecoded() async {
    final connection = _connection;
    if (connection == null) return 0;
    for (final report in await connection.getStats()) {
      if (report.type == 'inbound-rtp' && report.values['kind'] == 'video') {
        final frames = report.values['framesDecoded'];
        if (frames is num) return frames.toInt();
      }
    }
    return 0;
  }

  void _report(String text) {
    if (!_state.isClosed) _state.add(text);
  }

  Future<void> close() async {
    _timer.cancel();
    _fallback?.cancel();
    await _subscription.cancel();
    await _connection?.close();
    _connection = null;
    _stats = null;
    await _state.close();
  }
}
