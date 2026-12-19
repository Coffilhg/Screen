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

// A moving test picture for diagnostic builds only (built with
// --dart-define=SCREEN_STATS=true; record 0012). A sharing host shows it
// behind its room details, so the video carries steady, busy motion that
// needs a lot of bandwidth, like a film would, without another app.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const showTestPattern = bool.fromEnvironment('SCREEN_STATS');

class TestPattern extends StatefulWidget {
  const TestPattern({super.key});

  @override
  State<TestPattern> createState() => _TestPatternState();
}

// `SingleTickerProviderStateMixin` gives the animation a clock that ticks
// once per screen refresh.
class _TestPatternState extends State<TestPattern>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1000),
  )..forward();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _Painter(_clock), child: const SizedBox.expand());
}

class _Painter extends CustomPainter {
  _Painter(this.clock) : super(repaint: clock);
  final AnimationController clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 1000; // seconds
    final paint = Paint();
    // Sliding colour bands across the whole picture.
    const bands = 24;
    for (var i = 0; i < bands; i++) {
      final hue = (i * 360 / bands + t * 90) % 360;
      paint.color = HSVColor.fromAHSV(1, hue, 0.8, 0.5).toColor();
      final y = (i / bands * size.height + t * 140) % size.height;
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, size.height / bands),
        paint,
      );
    }
    // Bouncing discs and a fine grid that keeps shifting: detail that a
    // video encoder cannot predict from one frame to the next.
    final random = math.Random(7);
    for (var i = 0; i < 40; i++) {
      final speed = 60 + random.nextDouble() * 240;
      final x = (random.nextDouble() * size.width + t * speed) % size.width;
      final y =
          size.height / 2 +
          math.sin(t * (1 + random.nextDouble() * 3) + i) * size.height / 2.2;
      paint.color = HSVColor.fromAHSV(
        1,
        (i * 37 + t * 50) % 360,
        0.9,
        0.95,
      ).toColor();
      canvas.drawCircle(Offset(x, y), 10 + random.nextDouble() * 50, paint);
    }
    paint.color = Colors.white24;
    final shift = (t * 37) % 16;
    for (var x = shift; x < size.width; x += 16) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_Painter oldDelegate) => false;
}
