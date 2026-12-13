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

// Turning the stream on this device only (record 0008), as in Coffer's
// feed, whose lib/player/rotation.dart this is taken from:
// - two fingers on the screen form a line; turning the hand turns the
//   stream with it, and when the fingers let go it settles on the nearest
//   quarter turn with a short spring;
// - buttons and the R key turn it a quarter with the same spring.
//
// The fingers are watched with a Listener, not one of Flutter's gesture
// recognizers: those compete for every touch (the "gesture arena"), and a
// rotation recognizer would fight the tap that points at the screen.

import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// How a turn settles on its quarter: a spring, critically damped (no
/// bounce), settled in about a quarter of a second.
const turnSpring = SpringDescription(mass: 1, stiffness: 400, damping: 40);

const quarterTurn = math.pi / 2;

class TwistDetector {
  TwistDetector({required this.onEnd, this.onStart, this.onUpdate});

  /// The second finger came down: a twist may begin.
  final VoidCallback? onStart;

  /// While two fingers turn: how far they have turned since the second
  /// came down, in radians, clockwise as seen on the screen.
  final void Function(double turned)? onUpdate;

  /// When the gesture ends: how far it turned in all.
  final void Function(double turned) onEnd;

  final Map<int, Offset> _fingers = {};
  double? _lastAngle;
  double _turned = 0;

  /// Whether two fingers are down (a twist may be going on).
  bool get active => _lastAngle != null;

  void down(int pointer, Offset at) {
    _fingers[pointer] = at;
    if (_fingers.length == 2) {
      _lastAngle = _angle();
      _turned = 0;
      onStart?.call();
    }
  }

  void move(int pointer, Offset at) {
    if (!_fingers.containsKey(pointer)) return;
    _fingers[pointer] = at;
    final last = _lastAngle;
    if (last == null || _fingers.length != 2) return;
    final now = _angle();
    // This step, brought into -pi..pi: from 170 to -170 degrees is a step
    // of 20, not of -340.
    var step = now - last;
    while (step > math.pi) {
      step -= 2 * math.pi;
    }
    while (step < -math.pi) {
      step += 2 * math.pi;
    }
    _lastAngle = now;
    _turned += step;
    onUpdate?.call(_turned);
  }

  void up(int pointer) {
    _fingers.remove(pointer);
    if (_fingers.length < 2 && _lastAngle != null) {
      _lastAngle = null;
      onEnd(_turned);
    }
  }

  /// The angle of the line from the first finger to the second. Screen
  /// coordinates grow downwards, so a growing angle is a turn clockwise.
  double _angle() {
    final points = _fingers.values.take(2).toList();
    final d = points[1] - points[0];
    return math.atan2(d.dy, d.dx);
  }
}

/// The stream's turn: an angle that follows the fingers and springs to
/// whole quarters. Listen to [angle] to redraw.
class Turner {
  Turner(TickerProvider vsync)
    : _controller = AnimationController.unbounded(vsync: vsync);

  final AnimationController _controller;
  double _base = 0;
  int _target = 0;

  /// The angle right now, in radians, clockwise.
  Animation<double> get angle => _controller;

  /// The quarter turn it is at or heading to.
  int get quarters => _target;

  /// Fingers started turning: remember where from.
  void startFollowing() {
    _controller.stop();
    _base = _controller.value;
  }

  void follow(double turned) => _controller.value = _base + turned;

  /// Fingers let go: settle on the nearest quarter.
  void release() => _settle((_controller.value / quarterTurn).round());

  /// A quarter turn clockwise (+1) or back (-1).
  void by(int quarters) => _settle(_target + quarters);

  /// Back as it comes: the nearest whole turn, so it never spins around.
  void reset() => _settle((_target / 4).round() * 4);

  void _settle(int quarters) {
    _target = quarters;
    _controller.animateWith(
      SpringSimulation(
        turnSpring,
        _controller.value,
        quarters * quarterTurn,
        _controller.velocity,
      ),
    );
  }

  void dispose() => _controller.dispose();
}

/// [child] turned by [angle] (radians, clockwise), as large as it fits in
/// the space while turned, keeping its shape ([aspect]: width / height).
///
/// The child gets a box of exactly its own shape, so a video drawn in it
/// fills it edge to edge, and anything placed inside by fractions (the
/// points) lands on the right spot of the picture. Touches inside it come
/// in the child's own, unturned coordinates.
class TurnedFit extends StatelessWidget {
  const TurnedFit({
    super.key,
    required this.angle,
    required this.aspect,
    required this.child,
  });

  final double angle;
  final double aspect;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cos = math.cos(angle).abs();
        final sin = math.sin(angle).abs();
        // A box of height h and width aspect*h, turned, takes
        // (aspect*h*cos + h*sin) across and (aspect*h*sin + h*cos) down;
        // the largest h for which both fit: "contain", for any angle.
        final height = math.min(
          box.maxWidth / (aspect * cos + sin),
          box.maxHeight / (aspect * sin + cos),
        );
        // OverflowBox lets the unturned box be wider than the screen (a
        // wide picture turned upright on a phone), centred; a SizedBox
        // would be squeezed to the screen first (a lesson from Coffer).
        return Center(
          child: Transform.rotate(
            angle: angle,
            child: OverflowBox(
              minWidth: aspect * height,
              maxWidth: aspect * height,
              minHeight: height,
              maxHeight: height,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
