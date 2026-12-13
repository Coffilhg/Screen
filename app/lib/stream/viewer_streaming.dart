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

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../net/connection.dart';
import '../net/room_client.dart';

class ViewerStreaming {
  ViewerStreaming(this._client, this.renderer) {
    _subscription = _client.signals.listen(_onSignal);
  }

  final RoomClient _client;

  /// Where the video is drawn; shown by an `RTCVideoView`.
  final RTCVideoRenderer renderer;
  late final StreamSubscription<(int, Map<String, dynamic>)> _subscription;
  RTCPeerConnection? _connection;
  final _early = <RTCIceCandidate>[];
  final _state = StreamController<String>.broadcast();

  /// Short status lines for the screen ("Connecting…", "Connected", …).
  Stream<String> get state => _state.stream;

  Future<void> _onSignal((int, Map<String, dynamic>) signal) async {
    final (type, data) = signal;
    try {
      if (type == Msg.offer) {
        await _answer(data);
      } else if (type == Msg.candidate) {
        final candidate = RTCIceCandidate(
          data['candidate'] as String?,
          data['sdpMid'] as String?,
          data['sdpMLineIndex'] as int?,
        );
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
    final connection = await createPeerConnection({
      'iceServers': <Map<String, dynamic>>[],
      'sdpSemantics': 'unified-plan',
    });
    connection.onTrack = (event) {
      if (event.streams.isNotEmpty) renderer.srcObject = event.streams.first;
    };
    connection.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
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
      if (candidate.candidate == null) return;
      _client.sendSignal(Msg.candidate, {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    await connection.setRemoteDescription(
      RTCSessionDescription(offer['sdp'] as String?, offer['type'] as String?),
    );
    _connection = connection;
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
    await _subscription.cancel();
    await _connection?.close();
    _connection = null;
    await _state.close();
  }
}
