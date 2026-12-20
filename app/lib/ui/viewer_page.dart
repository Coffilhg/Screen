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

// Watching a room (record 0008): only the stream, full screen. Hold the
// screen (right-click or M on a computer, Back on Android) for the menu:
// chat, turning, the small window, leaving. Tapping the picture points
// at that spot.

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/room_client.dart';
import '../platform/android_bridge.dart';
import '../platform/direct_link.dart';
import '../platform/features.dart';
import '../stream/viewer_streaming.dart';
import 'picture_settings.dart';
import 'pip_frame.dart';
import 'room_menu.dart';
import 'room_view.dart';
import 'stream_stage.dart';
import 'turning.dart';

class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key, required this.client, this.directNetwork});

  final RoomClient client;

  /// Set when the room was joined over Wi-Fi Direct (record 0013): the
  /// group's address prefix. The video then uses only that network, and
  /// leaving the room also leaves the group.
  final String? directNetwork;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

// `TickerProviderStateMixin` lets this State drive animations (the turn's
// spring) in step with the screen's frames.
class _ViewerPageState extends State<ViewerPage> with TickerProviderStateMixin {
  final _renderer = RTCVideoRenderer();

  // Keeps the stream view (its markers, chat lines, hint) when it moves
  // between the full page and the small window.
  final _stageKey = GlobalKey();
  late final _turner = Turner(this);
  late final RoomView _room;
  ViewerStreaming? _streaming;
  StreamSubscription<String>? _actions;
  bool _pipSupported = false;
  bool _leaving = false;

  RoomClient get _client => widget.client;

  @override
  void initState() {
    super.initState();
    final welcome = _client.welcome;
    // Start from what the room already said, then follow it (see
    // RoomClient.log).
    _room = RoomView(
      name: welcome.room,
      id: welcome.roomId,
      locked: welcome.locked,
      items: _client.log,
      people: _client.currentPeople,
      newItems: _client.items,
      newPeople: _client.people,
      send: (text, {required quick}) => _client.sendChat(text, quick: quick),
    );
    _start();
    _client.ended.then(_onEnded);
    _actions = AndroidBridge.notificationActions.listen((action) {
      if (action == 'pip') _pip();
    });
    AndroidBridge.showWatching(welcome.room);
    AndroidBridge.keepScreenOn(true);
    PictureInPicture.supported().then((supported) {
      if (mounted) setState(() => _pipSupported = supported);
    });
  }

  Future<void> _start() async {
    // The renderer needs its native part set up before it can show video.
    await _renderer.initialize();
    if (mounted) {
      setState(
        () => _streaming = ViewerStreaming(
          _client,
          _renderer,
          onlyNetwork: widget.directNetwork,
        ),
      );
    }
  }

  Future<void> _onEnded(String reason) async {
    if (_leaving || !mounted) return;
    await PictureInPicture.exit();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(reason),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  /// The small window, shaped like the picture as turned here.
  void _pip() {
    final value = _renderer.value;
    var aspect = value.width > 0 && value.height > 0
        ? value.width / value.height
        : 16 / 9;
    if (_turner.quarters.isOdd) aspect = 1 / aspect;
    PictureInPicture.enter(aspect);
  }

  Future<void> _point(double x, double y) async {
    final text = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Point here'),
        content: TextField(
          controller: text,
          autofocus: true,
          maxLength: 200,
          decoration: const InputDecoration(hintText: 'Message (optional)'),
          onSubmitted: (_) => Navigator.pop(context, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Point'),
          ),
        ],
      ),
    );
    if (send == true) await _client.sendPoint(x, y, text.text.trim());
  }

  void _menu() {
    showRoomMenu(
      context,
      room: _room,
      turner: _turner,
      onPip: _pipSupported ? _pip : null,
      controls: (context) => [
        if (_streaming case final streaming?)
          PictureInfo(chosen: _client.picture, arriving: streaming.reading),
        // `StatefulBuilder` lets just this row redraw when switched,
        // inside the menu that was built once.
        StatefulBuilder(
          builder: (context, redraw) {
            final streaming = _streaming;
            final hasSound = streaming?.hasSound ?? false;
            return SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                hasSound && streaming!.soundOn
                    ? Icons.volume_up
                    : Icons.volume_off,
              ),
              title: const Text('Sound'),
              subtitle: Text(
                hasSound
                    ? 'What the host\'s device is playing.'
                    : 'The host is not sharing sound.',
              ),
              value: hasSound && streaming!.soundOn,
              onChanged: hasSound
                  ? (on) => redraw(() => streaming!.soundOn = on)
                  : null,
            );
          },
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () {
            Navigator.pop(context); // the menu
            Navigator.pop(this.context); // the room
          },
          icon: const Icon(Icons.logout),
          label: const Text('Leave the room'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _leaving = true;
    _actions?.cancel();
    AndroidBridge.hideWatching();
    AndroidBridge.keepScreenOn(false);
    PictureInPicture.exit();
    _streaming?.close();
    _client.leave();
    if (widget.directNetwork != null) DirectLink.leave();
    _renderer.dispose();
    _turner.dispose();
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PictureInPicture.active,
      builder: (context, small, _) {
        final stage = StreamStage(
          key: _stageKey,
          renderer: _renderer,
          turner: _turner,
          points: _client.items,
          onMenu: _menu,
          onPoint: small ? null : _point,
          status: _client.status,
          compact: small,
        );
        if (small) return PipFrame(child: stage);
        // Back opens the menu; leaving a room is done from the menu.
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _menu();
          },
          child: Scaffold(backgroundColor: Colors.black, body: stage),
        );
      },
    );
  }
}
