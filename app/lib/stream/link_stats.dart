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

// A one-line summary of how one WebRTC connection is doing: how the video
// travels and what arrives (record 0011). For diagnostics only: the
// diagnostic viewer prints it, and a host built with
// `--dart-define=SCREEN_STATS=true` writes it to the system log.

import 'package:flutter_webrtc/flutter_webrtc.dart';

/// The size of the captured picture before any scaling, from a sending
/// connection's figures; null until WebRTC knows it.
Future<(int, int)?> sourceSize(RTCPeerConnection connection) async {
  for (final report in await connection.getStats()) {
    final values = report.values;
    if (report.type == 'media-source' && values['kind'] == 'video') {
      final width = values['width'];
      final height = values['height'];
      if (width is num && height is num && width > 0 && height > 0) {
        return (width.toInt(), height.toInt());
      }
    }
  }
  return null;
}

class LinkStats {
  LinkStats(this._connection, {required this.sending});

  final RTCPeerConnection _connection;

  /// True on the host (what goes out), false on a viewer (what comes in).
  final bool sending;

  // The previous reading, for the bit rates.
  num? _videoBytes;
  num? _audioBytes;
  DateTime? _at;

  /// For example: "udp host · video/VP8 c2.qti.vp8.encoder · 1080x2340 ·
  /// 30 fps · 6.1 Mbit/s · limit none · sound 96 kbit/s".
  Future<String> line() async {
    final reports = await _connection.getStats();
    final byId = {for (final report in reports) report.id: report.values};
    final now = DateTime.now();
    final seconds = _at == null
        ? null
        : now.difference(_at!).inMilliseconds / 1000;
    _at = now;
    final parts = <String>[_transport(reports, byId)];

    final rtp = sending ? 'outbound-rtp' : 'inbound-rtp';
    final bytesKey = sending ? 'bytesSent' : 'bytesReceived';
    for (final report in reports) {
      if (report.type != rtp) continue;
      final values = report.values;
      final bytes = values[bytesKey];
      if (values['kind'] == 'video') {
        final codec = byId[values['codecId']]?['mimeType'] ?? '?';
        final engine =
            values[sending ? 'encoderImplementation' : 'decoderImplementation'];
        parts
          ..add('$codec ${engine ?? ''}'.trim())
          ..add(
            '${values['frameWidth']}x${values['frameHeight']}'
            '${sending ? ' of ${_source(reports)}' : ''}',
          )
          ..add('${_whole(values['framesPerSecond'])} fps')
          ..add(_rate(bytes, _videoBytes, seconds));
        if (sending) {
          final target = values['targetBitrate'];
          if (target is num) parts.add('aim ${_bits(target)}');
          parts.add('limit ${values['qualityLimitationReason'] ?? '?'}');
        } else {
          parts.add('lost ${values['packetsLost'] ?? 0}');
        }
        if (bytes is num) _videoBytes = bytes;
      } else if (values['kind'] == 'audio') {
        final level = values['audioLevel'];
        parts.add(
          'sound ${_rate(bytes, _audioBytes, seconds)}'
          '${level is num ? ' level ${level.toStringAsFixed(3)}' : ''}',
        );
        if (bytes is num) _audioBytes = bytes;
      }
    }
    return parts.join(' · ');
  }

  // "udp host": the protocol and kind of route of the pair in use.
  static String _transport(
    List<StatsReport> reports,
    Map<String, Map<dynamic, dynamic>> byId,
  ) {
    Map<dynamic, dynamic>? pair;
    for (final report in reports) {
      if (report.type == 'transport') {
        pair = byId[report.values['selectedCandidatePairId']];
      }
    }
    if (pair == null) {
      for (final report in reports) {
        final values = report.values;
        if (report.type == 'candidate-pair' &&
            values['state'] == 'succeeded' &&
            values['nominated'] == true) {
          pair = values;
        }
      }
    }
    final local = byId[pair?['localCandidateId']];
    if (local == null) return 'no route yet';
    // WebRTC's own estimate of what the route can carry right now.
    final room = pair?['availableOutgoingBitrate'];
    return '${local['protocol']} ${local['candidateType']}'
        '${room is num ? ' (room ${_bits(room)})' : ''}';
  }

  static String _source(List<StatsReport> reports) {
    for (final report in reports) {
      final values = report.values;
      if (report.type == 'media-source' && values['kind'] == 'video') {
        return '${values['width']}x${values['height']}';
      }
    }
    return '?';
  }

  static String _whole(Object? value) =>
      value is num ? value.round().toString() : '?';

  static String _rate(Object? bytes, num? before, double? seconds) {
    if (bytes is! num || before == null || seconds == null || seconds <= 0) {
      return '? bit/s';
    }
    return _bits((bytes - before) * 8 / seconds);
  }

  static String _bits(num bits) => bits >= 1000000
      ? '${(bits / 1000000).toStringAsFixed(1)} Mbit/s'
      : '${(bits / 1000).round()} kbit/s';
}
