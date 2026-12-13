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

// The whole screen of a room (record 0008): the stream, as large as it fits
// without losing its shape, black around it; points people make; turning
// with two fingers; and the ways to open the in-feed menu: holding the
// screen, the right mouse button, the M key.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/chat_item.dart';
import 'chat_panel.dart';
import 'turning.dart';

class StreamStage extends StatefulWidget {
  const StreamStage({
    super.key,
    required this.renderer,
    required this.turner,
    this.instead,
    required this.points,
    required this.onMenu,
    this.onPoint,
    this.status,
    this.placeholder = 'Waiting for the screen…',
    this.compact = false,
    this.hintFor = 'chat, turning, leaving',
  });

  /// The stream; null on the host's own device, which shows [instead].
  final RTCVideoRenderer? renderer;
  final Turner turner;

  /// Shown in place of the stream when [renderer] is null.
  final Widget? instead;

  /// Every chat line of the room: points become markers, the rest is shown
  /// briefly over the stream so it is not missed.
  final Stream<ChatItem> points;
  final VoidCallback onMenu;

  /// Tapping the picture reports where, as fractions of the picture
  /// (0..1 across and down, before turning). Null: taps do nothing.
  final void Function(double x, double y)? onPoint;

  /// A notice about the picture, shown at the top (record 0009).
  final ValueListenable<String?>? status;
  final String placeholder;

  /// In a picture-in-picture window: only the picture.
  final bool compact;

  /// What the menu holds, for the hint shown when the room opens.
  final String hintFor;

  @override
  State<StreamStage> createState() => _StreamStageState();
}

class _StreamStageState extends State<StreamStage> {
  static const markerFor = Duration(seconds: 8);
  static const lineFor = Duration(seconds: 6);

  final _markers = <ChatItem>[];
  final _lines = <ChatItem>[];
  late final StreamSubscription<ChatItem> _subscription;
  late final TwistDetector _twist;
  bool _twisted = false; // a twist happened: the lifting finger is no tap
  bool _hint = true;

  @override
  void initState() {
    super.initState();
    _subscription = widget.points.listen(_onItem);
    _twist = TwistDetector(
      onStart: () {
        _twisted = true;
        widget.turner.startFollowing();
      },
      onUpdate: widget.turner.follow,
      onEnd: (_) => widget.turner.release(),
    );
    Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  void _onItem(ChatItem item) {
    if (!mounted) return;
    final list = item.kind == ChatKind.point ? _markers : _lines;
    setState(() {
      list.add(item);
      if (list == _lines && _lines.length > 3) _lines.removeAt(0);
    });
    Timer(item.kind == ChatKind.point ? markerFor : lineFor, () {
      if (mounted) setState(() => list.remove(item));
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyM) {
      widget.onMenu();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR) {
      widget.turner.by(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _pointerUp(PointerEvent event) {
    _twist.up(event.pointer);
    if (_twisted && !_twist.active) {
      // Let the tap recogniser see the lift first, then forget the twist.
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        if (!_twist.active) _twisted = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerDown: (event) => _twist.down(event.pointer, event.position),
        onPointerMove: (event) => _twist.move(event.pointer, event.position),
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerUp,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: widget.compact ? null : widget.onMenu,
          onSecondaryTapUp: widget.compact ? null : (_) => widget.onMenu(),
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                widget.renderer == null
                    ? (widget.instead ?? const SizedBox.shrink())
                    : _picture(),
                if (!widget.compact) ...[
                  if (widget.status != null) _status(),
                  _chatLines(),
                  if (_hint) _hintText(desktop),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture() {
    return ValueListenableBuilder(
      // The renderer tells listeners when the video's size changes.
      valueListenable: widget.renderer!,
      builder: (context, value, _) {
        final hasVideo = value.width > 0 && value.height > 0;
        if (!hasVideo) {
          return Center(
            child: Text(
              widget.placeholder,
              style: const TextStyle(color: Colors.white70),
            ),
          );
        }
        return AnimatedBuilder(
          animation: widget.turner.angle,
          builder: (context, _) {
            final angle = widget.turner.angle.value;
            return TurnedFit(
              angle: angle,
              aspect: value.width / value.height,
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  onTapUp: widget.onPoint == null
                      ? null
                      : (details) {
                          if (_twisted) return;
                          widget.onPoint!(
                            (details.localPosition.dx / box.maxWidth).clamp(
                              0,
                              1,
                            ),
                            (details.localPosition.dy / box.maxHeight).clamp(
                              0,
                              1,
                            ),
                          );
                        },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RTCVideoView(widget.renderer!),
                      for (final point in _markers)
                        _Marker(
                          at: Offset(
                            point.x! * box.maxWidth,
                            point.y! * box.maxHeight,
                          ),
                          // Kept upright however the stream is turned.
                          angle: -angle,
                          label: point.text.isEmpty
                              ? point.from
                              : '${point.from}: ${point.text}',
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _status() {
    return Align(
      alignment: Alignment.topCenter,
      child: ValueListenableBuilder<String?>(
        valueListenable: widget.status!,
        builder: (context, text, _) => text == null
            ? const SizedBox.shrink()
            : SafeArea(
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _chatLines() {
    return Align(
      alignment: Alignment.bottomLeft,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in _lines)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  constraints: const BoxConstraints(maxWidth: 360),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: ChatLine(line, light: true),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hintText(bool desktop) {
    return Align(
      alignment: const Alignment(0, 0.6),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            desktop
                ? 'Press M or right-click for the menu: ${widget.hintFor}.'
                : 'Hold the screen for the menu: ${widget.hintFor}.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker({required this.at, required this.angle, required this.label});

  final Offset at;
  final double angle;
  final String label;
  static const size = 28.0;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: angle,
          alignment: Alignment.topLeft,
          origin: const Offset(size / 2, size / 2),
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
      ),
    );
  }
}
