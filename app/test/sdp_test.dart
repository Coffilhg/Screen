/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The session-description changes for sound and UDP (record 0011).

import 'package:flutter_test/flutter_test.dart';
import 'package:screen/stream/sdp.dart';

// A shortened answer as WebRTC writes it, with Windows-style line ends.
const _answer =
    'v=0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111 63\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'a=rtpmap:63 red/48000/2\r\n'
    'a=fmtp:63 111/111\r\n'
    'm=video 9 UDP/TLS/RTP/SAVPF 96\r\n'
    'a=rtpmap:96 VP8/90000\r\n';

void main() {
  test('Opus asks for two channels and a media bit rate', () {
    final changed = opusForMedia(_answer, bitrate: 96000);
    expect(
      changed,
      contains(
        'a=fmtp:111 minptime=10;useinbandfec=1;stereo=1;sprop-stereo=1;'
        'maxaveragebitrate=96000\r\n',
      ),
    );
    // Other codecs and the line ends are left as they were.
    expect(changed, contains('a=fmtp:63 111/111\r\n'));
    expect(changed.split('\r\n'), hasLength(_answer.split('\r\n').length));
  });

  test('existing Opus settings are replaced, not repeated', () {
    final once = opusForMedia(_answer);
    expect(opusForMedia(once), once);
    final mono = _answer.replaceFirst('useinbandfec=1', 'stereo=0');
    expect(opusForMedia(mono), contains('minptime=10;stereo=1;'));
  });

  test('a description without Opus is left alone', () {
    const video =
        'v=0\nm=video 9 UDP/TLS/RTP/SAVPF 96\na=rtpmap:96 VP8/90000\n';
    expect(opusForMedia(video), video);
  });

  test('video codecs start, and stay, at a local-network bit rate', () {
    const offer =
        'm=video 9 UDP/TLS/RTP/SAVPF 96 97 98\r\n'
        'a=rtpmap:96 VP8/90000\r\n'
        'a=rtpmap:97 rtx/90000\r\n'
        'a=fmtp:97 apt=96\r\n'
        'a=rtpmap:98 H264/90000\r\n'
        'a=fmtp:98 level-asymmetry-allowed=1;profile-level-id=42e01f\r\n';
    final changed = videoBitrates(offer, startKbps: 3000, minKbps: 900);
    // VP8 had no settings line: one is added after it.
    expect(
      changed,
      contains(
        'a=rtpmap:96 VP8/90000\r\n'
        'a=fmtp:96 x-google-start-bitrate=3000;x-google-min-bitrate=900\r\n',
      ),
    );
    // H264's existing line gets the settings appended.
    expect(
      changed,
      contains(
        'profile-level-id=42e01f;x-google-start-bitrate=3000;'
        'x-google-min-bitrate=900',
      ),
    );
    // Retransmission (rtx) is not a video codec and is left alone.
    expect(changed, contains('a=fmtp:97 apt=96\r\n'));
    expect(videoBitrates(changed, startKbps: 3000, minKbps: 900), changed);
  });

  test('TCP routes are recognised, UDP ones are not', () {
    expect(
      isTcpCandidate(
        'candidate:1 1 tcp 1518280447 <address> 9 typ host tcptype active',
      ),
      isTrue,
    );
    expect(
      isTcpCandidate('candidate:2 1 UDP 2122260223 <address> 50000 typ host'),
      isFalse,
    );
    expect(isTcpCandidate(''), isFalse);
  });

  test('the address in a route is read for the direct-only filter', () {
    expect(
      candidateAddress(
        'candidate:1 1 udp 2122260223 192.168.49.1 50000 typ host',
      ),
      '192.168.49.1',
    );
    expect(candidateAddress('candidate:1 1 udp'), isNull);
  });
}
