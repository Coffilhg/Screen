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

// How one WebRTC connection is doing: the route, WebRTC's estimate of the
// bandwidth, and the picture and sound that go out or arrive (records
// 0011, 0012). The host shows it as the bandwidth bar and uses it for
// Auto; viewers see what arrives; the diagnostic builds log it as a line.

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

/// One reading of a connection. Rates are in bits per second; any part
/// may be null while WebRTC does not know it yet.
class LinkReading {
  const LinkReading({
    this.route,
    this.estimate,
    this.videoRate,
    this.audioRate,
    this.target,
    this.width,
    this.height,
    this.sourceWidth,
    this.sourceHeight,
    this.fps,
    this.limit,
    this.codec,
    this.engine,
    this.lost,
    this.audioLevel,
    this.keyFrames,
    this.frames,
    this.bufferMs,
    this.freezes,
    this.roundTripMs,
  });

  /// "udp host": the protocol and kind of route in use; null before the
  /// connection is up.
  final String? route;

  /// WebRTC's estimate of what the route can carry from this side
  /// ("available outgoing bitrate"): the upper bound the host sees.
  final num? estimate;
  final num? videoRate;
  final num? audioRate;

  /// What the video encoder is aiming for right now (host only).
  final num? target;
  final int? width, height;

  /// The captured picture before scaling (host only).
  final int? sourceWidth, sourceHeight;
  final num? fps;

  /// Why WebRTC lowered the size or frame rate: "none", "bandwidth",
  /// "cpu" or "other" (host only).
  final String? limit;
  final String? codec, engine;
  final int? lost;
  final num? audioLevel;

  /// Full pictures ("key frames") sent or received so far, and all frames.
  /// Every other frame only carries what changed since the one before.
  final int? keyFrames, frames;

  /// How long frames waited in the viewer's jitter buffer before being
  /// shown, on average since the last reading, in milliseconds (viewer
  /// only). The buffer smooths out uneven arrival at the cost of delay.
  final num? bufferMs;

  /// How often the picture stood still for noticeably long since the
  /// viewer joined (WebRTC's own "freeze" count, viewer only).
  final int? freezes;

  /// Time for a packet to go to the other device and back, in
  /// milliseconds, as WebRTC measures it on the route in use.
  final num? roundTripMs;

  /// Video and sound together.
  num? get rate => videoRate == null && audioRate == null
      ? null
      : (videoRate ?? 0) + (audioRate ?? 0);

  /// Share of the estimated bandwidth in use (0.85 = 85%).
  double? get share {
    final rate = this.rate, estimate = this.estimate;
    if (rate == null || estimate == null || estimate <= 0) return null;
    return rate / estimate;
  }

  /// For example: "udp host (room 5.1 Mbit/s) · sound 128 kbit/s ·
  /// video/H264 c2.qti.avc.encoder · 886x1920 of 1080x2340 · 30 fps ·
  /// 4.5 Mbit/s · aim 4.6 Mbit/s · limit none".
  String line() {
    final parts = <String>[
      route == null
          ? 'no route yet'
          : '$route${estimate == null ? '' : ' (room ${bits(estimate)})'}',
      'sound ${bits(audioRate)}'
          '${audioLevel == null ? '' : ' level ${audioLevel!.toStringAsFixed(3)}'}',
      '${codec ?? '?'} ${engine ?? ''}'.trim(),
      '${width}x$height'
          '${sourceWidth == null ? '' : ' of ${sourceWidth}x$sourceHeight'}',
      '${fps?.round() ?? '?'} fps',
      bits(videoRate),
      if (target != null) 'aim ${bits(target)}',
      if (limit != null) 'limit $limit',
      if (lost != null) 'lost $lost',
      if (keyFrames != null) 'full $keyFrames of ${frames ?? '?'}',
      if (bufferMs != null) 'buffer ${bufferMs!.round()} ms',
      if (freezes != null) 'freezes $freezes',
      if (roundTripMs != null) 'trip ${roundTripMs!.round()} ms',
    ];
    return parts.join(' · ');
  }

  static String bits(num? bits) => bits == null
      ? '? bit/s'
      : bits >= 1000000
      ? '${(bits / 1000000).toStringAsFixed(1)} Mbit/s'
      : '${(bits / 1000).round()} kbit/s';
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

  // The jitter buffer's running totals at the previous reading: seconds
  // waited by all frames so far, and how many frames that covers.
  num? _bufferSeconds;
  num? _bufferFrames;

  Future<String> line() async => (await read()).line();

  Future<LinkReading> read() async {
    final reports = await _connection.getStats();
    final byId = {for (final report in reports) report.id: report.values};
    final now = DateTime.now();
    final seconds = _at == null
        ? null
        : now.difference(_at!).inMilliseconds / 1000;
    _at = now;

    final rtp = sending ? 'outbound-rtp' : 'inbound-rtp';
    final bytesKey = sending ? 'bytesSent' : 'bytesReceived';
    Map<dynamic, dynamic>? video, audio, source;
    for (final report in reports) {
      final values = report.values;
      if (report.type == rtp && values['kind'] == 'video') video = values;
      if (report.type == rtp && values['kind'] == 'audio') audio = values;
      if (report.type == 'media-source' && values['kind'] == 'video') {
        source = values;
      }
    }
    final videoBytes = video?[bytesKey];
    final audioBytes = audio?[bytesKey];
    final videoRate = _rate(videoBytes, _videoBytes, seconds);
    final audioRate = _rate(audioBytes, _audioBytes, seconds);
    if (videoBytes is num) _videoBytes = videoBytes;
    if (audioBytes is num) _audioBytes = audioBytes;

    // Average wait in the jitter buffer since the last reading: the growth
    // of the total wait divided by the growth of the frame count.
    num? bufferMs;
    final waited = video?['jitterBufferDelay'];
    final emitted = video?['jitterBufferEmittedCount'];
    if (!sending && waited is num && emitted is num) {
      final before = _bufferSeconds, count = _bufferFrames;
      if (before != null && count != null && emitted > count) {
        bufferMs = (waited - before) / (emitted - count) * 1000;
      }
      _bufferSeconds = waited;
      _bufferFrames = emitted;
    }

    final pair = _pair(reports, byId);
    final trip = _number(pair?['currentRoundTripTime']);
    final local = byId[pair?['localCandidateId']];
    return LinkReading(
      route: local == null
          ? null
          : '${local['protocol']} ${local['candidateType']}',
      estimate: _number(pair?['availableOutgoingBitrate']),
      videoRate: videoRate,
      audioRate: audioRate,
      target: sending ? _number(video?['targetBitrate']) : null,
      width: _int(video?['frameWidth']),
      height: _int(video?['frameHeight']),
      sourceWidth: _int(source?['width']),
      sourceHeight: _int(source?['height']),
      fps: _number(video?['framesPerSecond']),
      limit: sending ? _text(video?['qualityLimitationReason']) : null,
      codec: _text(byId[video?['codecId']]?['mimeType']),
      engine: _text(
        video?[sending ? 'encoderImplementation' : 'decoderImplementation'],
      ),
      lost: sending ? null : _int(video?['packetsLost']),
      audioLevel: sending ? null : _number(audio?['audioLevel']),
      keyFrames: _int(
        video?[sending ? 'keyFramesEncoded' : 'keyFramesDecoded'],
      ),
      frames: _int(video?[sending ? 'framesEncoded' : 'framesDecoded']),
      bufferMs: bufferMs,
      freezes: sending ? null : _int(video?['freezeCount']),
      roundTripMs: trip == null ? null : trip * 1000,
    );
  }

  // The pair of addresses in use.
  static Map<dynamic, dynamic>? _pair(
    List<StatsReport> reports,
    Map<String, Map<dynamic, dynamic>> byId,
  ) {
    for (final report in reports) {
      if (report.type == 'transport') {
        final pair = byId[report.values['selectedCandidatePairId']];
        if (pair != null) return pair;
      }
    }
    for (final report in reports) {
      final values = report.values;
      if (report.type == 'candidate-pair' &&
          values['state'] == 'succeeded' &&
          values['nominated'] == true) {
        return values;
      }
    }
    return null;
  }

  static num? _number(Object? value) => value is num ? value : null;
  static String? _text(Object? value) => value is String ? value : null;
  static int? _int(Object? value) => value is num ? value.toInt() : null;

  static num? _rate(Object? bytes, num? before, double? seconds) {
    if (bytes is! num || before == null || seconds == null || seconds <= 0) {
      return null;
    }
    return (bytes - before) * 8 / seconds;
  }
}
