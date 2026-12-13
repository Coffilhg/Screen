/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// Turning the stream (record 0008): the turned picture still fits, a tap on
// it points at the right spot of the original picture, and the turn
// settles on whole quarters.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen/ui/turning.dart';

void main() {
  Offset? tapped;

  // A 2:1 "picture" in an 800x600 space, turned by [angle].
  Widget stage(double angle) => MaterialApp(
    home: Center(
      child: SizedBox(
        width: 800,
        height: 600,
        child: TurnedFit(
          angle: angle,
          aspect: 2,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapUp: (details) => tapped = Offset(
                details.localPosition.dx / box.maxWidth,
                details.localPosition.dy / box.maxHeight,
              ),
              child: const ColoredBox(key: Key('picture'), color: Colors.red),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('unturned, a wide picture fills the width', (tester) async {
    await tester.pumpWidget(stage(0));
    final size = tester.getSize(find.byKey(const Key('picture')));
    expect(size.width, closeTo(800, 0.5));
    expect(size.height, closeTo(400, 0.5));
  });

  testWidgets('turned a quarter, it fits the height instead', (tester) async {
    await tester.pumpWidget(stage(math.pi / 2));
    // Its own box is 2:1; turned upright it must fit 600 high: 600 x 300.
    final size = tester.getSize(find.byKey(const Key('picture')));
    expect(size.width, closeTo(600, 0.5));
    expect(size.height, closeTo(300, 0.5));
  });

  testWidgets('a tap on the turned picture finds the original spot', (
    tester,
  ) async {
    await tester.pumpWidget(stage(math.pi / 2));
    // Turned a quarter clockwise, the picture's top left corner is at the
    // top right of what is seen. The screen centre is (400, 300) plus the
    // 800x600 box's offset; the turned picture spans 300 across, 600 down.
    final centre = tester.getCenter(find.byType(TurnedFit));
    tapped = null;
    // Near the seen top right corner: x = centre + 150 - 10, y = top + 10.
    await tester.tapAt(centre + const Offset(140, -290));
    expect(tapped, isNotNull);
    expect(tapped!.dx, closeTo(10 / 600, 0.01)); // near the picture's left
    expect(tapped!.dy, closeTo(10 / 300, 0.01)); // near its top
  });

  testWidgets('turns settle on whole quarters', (tester) async {
    late Turner turner;
    await tester.pumpWidget(
      MaterialApp(home: _TurnerHost(onReady: (value) => turner = value)),
    );
    turner.by(1);
    await tester.pumpAndSettle();
    expect(turner.angle.value, closeTo(math.pi / 2, 0.001));
    turner.startFollowing();
    turner.follow(0.9); // fingers turned about 52 more degrees
    turner.release();
    await tester.pumpAndSettle();
    expect(turner.quarters, 2);
    expect(turner.angle.value, closeTo(math.pi, 0.001));
    // "As it comes" goes to the nearest whole turn (0 or 360 degrees look
    // the same), so the picture never spins the long way round.
    turner.reset();
    await tester.pumpAndSettle();
    final rest = turner.angle.value % (2 * math.pi);
    expect(math.min(rest, 2 * math.pi - rest), closeTo(0, 0.001));
    turner.by(-1); // a quarter back from there, then as it comes again
    await tester.pumpAndSettle();
    turner.reset();
    await tester.pumpAndSettle();
    final again = turner.angle.value % (2 * math.pi);
    expect(math.min(again, 2 * math.pi - again), closeTo(0, 0.001));
  });
}

class _TurnerHost extends StatefulWidget {
  const _TurnerHost({required this.onReady});
  final void Function(Turner) onReady;
  @override
  State<_TurnerHost> createState() => _TurnerHostState();
}

class _TurnerHostState extends State<_TurnerHost>
    with TickerProviderStateMixin {
  late final _turner = Turner(this);

  @override
  void initState() {
    super.initState();
    widget.onReady(_turner);
  }

  @override
  void dispose() {
    _turner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
