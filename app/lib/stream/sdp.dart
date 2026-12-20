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

// Small changes to a WebRTC session description ("SDP", the text two peers
// swap to agree on codecs). Kept apart so they can be tested.

/// Opus, the sound codec, is set up for voice calls by default: one channel
/// at about 32 kbit/s. Shared screens carry music and films, so this asks
/// for two channels and up to [bitrate] bits per second (record 0011).
///
/// Applied by the host to the viewer's answer: the sending side takes these
/// settings from what the receiving side says it accepts.
String opusForMedia(String sdp, {int bitrate = 128000}) {
  final rtpmap = RegExp(
    r'^a=rtpmap:(\d+) opus/48000/2\r?$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(sdp);
  if (rtpmap == null) return sdp;
  final payload = rtpmap.group(1);
  final wanted = {
    'stereo': '1',
    'sprop-stereo': '1',
    'maxaveragebitrate': '$bitrate',
  };
  final eol = sdp.contains('\r\n') ? '\r\n' : '\n';
  final lines = sdp.split(eol);
  for (var i = 0; i < lines.length; i++) {
    final prefix = 'a=fmtp:$payload ';
    if (!lines[i].startsWith(prefix)) continue;
    // "minptime=10;useinbandfec=1" -> a map, updated, joined again.
    final parameters = <String, String>{};
    for (final pair in lines[i].substring(prefix.length).split(';')) {
      final cut = pair.indexOf('=');
      if (cut > 0) {
        parameters[pair.substring(0, cut).trim()] = pair.substring(cut + 1);
      }
    }
    parameters.addAll(wanted);
    lines[i] =
        prefix + parameters.entries.map((e) => '${e.key}=${e.value}').join(';');
  }
  return lines.join(eol);
}

/// Bit rates for a local network, applied by the host to the viewer's
/// answer like [opusForMedia] (records 0011, 0012):
/// - start at [startKbps]: WebRTC starts every video at about 0.3 Mbit/s
///   and raises it only as the connection proves itself, which took about
///   ten seconds on a phone sharing its full screen: a blurry start;
/// - never below [minKbps]: on a busy home Wi-Fi (measured 2026-12-19:
///   pings of 80-500 ms) WebRTC took the delays for congestion and fell to
///   0.2 Mbit/s, one frame a second. A local network carries 1 Mbit/s even
///   then, so the picture keeps moving; the host's bandwidth bar shows
///   when even that is too much.
String videoBitrates(String sdp, {int startKbps = 4000, int minKbps = 1000}) {
  final eol = sdp.contains('\r\n') ? '\r\n' : '\n';
  final lines = sdp.split(eol);
  final video = RegExp(
    r'^a=rtpmap:(\d+) (VP8|VP9|H264|H265|AV1)/90000',
    caseSensitive: false,
  );
  final settings = {
    'x-google-start-bitrate': '$startKbps',
    'x-google-min-bitrate': '$minKbps',
  };
  final result = <String>[];
  for (var i = 0; i < lines.length; i++) {
    result.add(lines[i]);
    final match = video.firstMatch(lines[i]);
    if (match == null) continue;
    final prefix = 'a=fmtp:${match.group(1)} ';
    final at = lines.indexWhere((line) => line.startsWith(prefix));
    if (at < 0) {
      // No settings line for this codec yet: add one right after it.
      result.add(
        prefix + settings.entries.map((e) => '${e.key}=${e.value}').join(';'),
      );
      continue;
    }
    for (final MapEntry(:key, :value) in settings.entries) {
      if (!lines[at].contains('$key=')) lines[at] = '${lines[at]};$key=$value';
    }
  }
  return result.join(eol);
}

/// Whether an ICE candidate (a possible network route) uses TCP. Screen
/// sends sound and video only over UDP (record 0011): a lost packet is
/// skipped instead of holding up everything behind it.
bool isTcpCandidate(String candidate) {
  // "candidate:1 1 udp 2122260223 <address> 50000 typ host ..."
  final fields = candidate.split(' ');
  return fields.length > 2 && fields[2].toLowerCase() == 'tcp';
}

/// The network address in an ICE candidate, or null if there is none.
String? candidateAddress(String candidate) {
  // "candidate:1 1 udp 2122260223 <address> 50000 typ host ..."
  final fields = candidate.split(' ');
  return fields.length > 4 ? fields[4] : null;
}
