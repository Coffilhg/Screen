/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The host's picture settings (record 0012): what each choice does to the
// size, frame rate and what WebRTC may give up, and how they travel.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:screen/stream/link_stats.dart';
import 'package:screen/stream/stream_settings.dart';
import 'package:screen/ui/picture_settings.dart';

void main() {
  test('Auto keeps the longer side at 1920 and never enlarges', () {
    const auto = StreamSettings();
    expect(_sent(auto, 1080, 2340), (864, 1872)); // multiples of 8
    expect(auto.scaleFor(1920, 1080), 1.0);
    expect(auto.scaleFor(1280, 720), 1.0);
    expect(auto.maxFramerate, 30);
    // WebRTC never resizes on its own: Screen does, in even steps.
    expect(auto.degradation, RTCDegradationPreference.MAINTAIN_RESOLUTION);
  });

  test('Auto picks a size that fits the estimated bandwidth', () {
    const auto = StreamSettings();
    // A phone's 1080x2340 screen.
    expect(auto.autoSideFor(5e6, 1080, 2340), 1920);
    expect(auto.autoSideFor(1.1e6, 1080, 2340), 960);
    expect(auto.autoSideFor(0.2e6, 1080, 2340), 360);
    // Smooth motion plans for 60 fps: a smaller picture.
    const smooth = StreamSettings(priority: Priority.smoothness);
    expect(
      smooth.autoSideFor(5e6, 1080, 2340),
      lessThan(auto.autoSideFor(5e6, 1080, 2340)),
    );
    // Sharp picture plans for fewer frames: a larger one.
    const sharp = StreamSettings(priority: Priority.sharpness);
    expect(sharp.autoSideFor(1.1e6, 1080, 2340), greaterThan(960));
    // The side picked is used for the scale; never larger than the screen.
    expect(_sent(auto, 1080, 2340, autoSide: 960), (432, 936));
    expect(_sent(auto, 1080, 2400, autoSide: 540), (216, 480));
    expect(auto.scaleFor(800, 600, autoSide: 960), 1.0);
  });

  test('every size sent is a multiple of 8, with the same shape', () {
    // Measured: an odd 192x427 made WebRTC give up the hardware encoder.
    for (final (width, height) in [(1080, 2400), (1080, 2340), (1920, 1080)]) {
      for (final side in StreamSettings.autoSides) {
        final (w, h) = _sent(
          const StreamSettings(),
          width,
          height,
          autoSide: side,
        );
        expect(
          w.isEven && h.isEven,
          isTrue,
          reason: '$width x $height at $side',
        );
        expect(w / h, closeTo(width / height, 0.001));
      }
      for (final size in [480, 720, 1080, 999]) {
        final (w, h) = _sent(StreamSettings(size: size), width, height);
        expect(
          w.isEven && h.isEven,
          isTrue,
          reason: '$width x $height at ${size}p',
        );
      }
    }
  });

  test('a chosen size is the shorter side, as in 1080p', () {
    const p720 = StreamSettings(size: 720);
    expect(_sent(p720, 1080, 2340), (720, 1560));
    expect(_sent(p720, 2340, 1080), (1560, 720)); // the phone turned
    expect(p720.scaleFor(640, 480), 1.0); // never larger
    const full = StreamSettings(size: StreamSettings.fullSize);
    expect(full.scaleFor(3840, 2160), 1.0);
    expect(p720.degradation, RTCDegradationPreference.MAINTAIN_RESOLUTION);
  });

  test('the priority only applies when both are on Auto', () {
    const smooth = StreamSettings(priority: Priority.smoothness);
    expect(smooth.maxFramerate, 60);
    expect(smooth.plannedFps, 60);
    const sharp = StreamSettings(priority: Priority.sharpness);
    expect(sharp.plannedFps, 15);
    const fixedFps = StreamSettings(fps: 24, priority: Priority.sharpness);
    expect(fixedFps.plannedFps, 24);
    expect(fixedFps.maxFramerate, 24);
    const both = StreamSettings(size: 1080, fps: 60);
    expect(both.summary, 'Size 1080p · Frame rate 60 fps');
    expect(smooth.summary, contains('smooth motion first'));
  });

  test('settings travel as JSON, and nonsense becomes Auto', () {
    const chosen = StreamSettings(size: 900, fps: 45);
    expect(StreamSettings.fromJson(chosen.toJson()), chosen);
    const full = StreamSettings(size: StreamSettings.fullSize);
    expect(StreamSettings.fromJson(full.toJson()), full);
    expect(
      StreamSettings.fromJson({'size': 99999, 'fps': -3, 'priority': 'x'}),
      const StreamSettings(),
    );
    expect(StreamSettings.fromJson(null), const StreamSettings());
  });

  test('rates show in the chosen unit', () {
    expect(RateUnit.megabits.format(4500000), '4.50');
    expect(RateUnit.megabytes.format(4500000), '0.56');
    expect(RateUnit.kilobits.format(4500000), '4500');
    expect(RateUnit.kilobytes.format(4500000), '563');
  });

  test('the bar turns red when the picture needs more than there is', () {
    LinkHealth health(num rate, num estimate, [String? limit]) => LinkHealth.of(
      LinkReading(videoRate: rate, estimate: estimate, limit: limit),
    );
    expect(health(4.0e6, 5.0e6), LinkHealth.good);
    expect(health(4.9e6, 5.0e6), LinkHealth.limit);
    expect(health(5.5e6, 5.0e6), LinkHealth.tooMuch);
    expect(health(3.0e6, 5.0e6, 'bandwidth'), LinkHealth.tooMuch);
    expect(LinkHealth.of(const LinkReading()), LinkHealth.unknown);
  });
}

/// The size sent for a capture of [width] x [height], as WebRTC rounds it.
(int, int) _sent(
  StreamSettings settings,
  int width,
  int height, {
  int autoSide = StreamSettings.autoMaxSide,
}) {
  final scale = settings.scaleFor(width, height, autoSide: autoSide);
  return ((width / scale).floor(), (height / scale).floor());
}
