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

// The shared screen's video with "point with a message" markers on top.

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/chat_item.dart';

/// Where a video of [video] size is drawn inside [box] when it is scaled to
/// fit without cropping (black bars where the shapes differ).
Rect fittedRect(Size box, Size video) {
  if (video.width <= 0 || video.height <= 0) return Offset.zero & box;
  final scale = (box.width / video.width) < (box.height / video.height)
      ? box.width / video.width
      : box.height / video.height;
  final size = Size(video.width * scale, video.height * scale);
  return Offset((box.width - size.width) / 2, (box.height - size.height) / 2) &
      size;
}

/// Shows [renderer]'s video. Points from [points] appear as markers for a
/// few seconds. If [onPoint] is given, tapping the video reports where, as
/// fractions of the picture (0..1 across and down).
class ScreenView extends StatefulWidget {
  const ScreenView({
    super.key,
    required this.renderer,
    required this.points,
    this.onPoint,
    this.placeholder = 'Waiting for the screen…',
  });

  final RTCVideoRenderer renderer;
  final Stream<ChatItem> points;
  final void Function(double x, double y)? onPoint;
  final String placeholder;

  @override
  State<ScreenView> createState() => _ScreenViewState();
}

class _ScreenViewState extends State<ScreenView> {
  static const showFor = Duration(seconds: 8);
  final _visible = <ChatItem>[];
  StreamSubscription<ChatItem>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.points.listen((item) {
      if (item.kind != ChatKind.point || !mounted) return;
      setState(() => _visible.add(item));
      Timer(showFor, () {
        if (mounted) setState(() => _visible.remove(item));
      });
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) => ValueListenableBuilder(
          // The renderer tells listeners when the video's size changes.
          valueListenable: widget.renderer,
          builder: (context, value, _) {
            final box = constraints.biggest;
            final hasVideo = value.width > 0 && value.height > 0;
            final picture = fittedRect(box, Size(value.width, value.height));
            return GestureDetector(
              onTapUp: widget.onPoint == null || !hasVideo
                  ? null
                  : (details) {
                      final x =
                          (details.localPosition.dx - picture.left) /
                          picture.width;
                      final y =
                          (details.localPosition.dy - picture.top) /
                          picture.height;
                      if (x >= 0 && x <= 1 && y >= 0 && y <= 1) {
                        widget.onPoint!(x, y);
                      }
                    },
              child: Stack(
                children: [
                  Positioned.fill(child: RTCVideoView(widget.renderer)),
                  if (!hasVideo)
                    Center(
                      child: Text(
                        widget.placeholder,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  for (final point in _visible)
                    _Marker(
                      at: Offset(
                        picture.left + point.x! * picture.width,
                        picture.top + point.y! * picture.height,
                      ),
                      label: point.text.isEmpty
                          ? point.from
                          : '${point.from}: ${point.text}',
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker({required this.at, required this.label});

  final Offset at;
  final String label;
  static const size = 28.0;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: IgnorePointer(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.amber.withValues(alpha: 0.35),
                border: Border.all(color: Colors.amber, width: 3),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              constraints: const BoxConstraints(maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
