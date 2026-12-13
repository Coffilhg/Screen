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

// Watching a room: the host's screen, tapping to point, and the chat.

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/chat_item.dart';
import '../net/room_client.dart';
import '../net/room_crypto.dart';
import '../stream/viewer_streaming.dart';
import 'chat_panel.dart';
import 'screen_view.dart';
import 'split_layout.dart';

class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key, required this.client});

  final RoomClient client;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  final _renderer = RTCVideoRenderer();
  ViewerStreaming? _streaming;
  // Start from what the room already said, then follow it (see
  // RoomClient.log).
  late final List<ChatItem> _items = [...widget.client.log];
  late List<String> _people = widget.client.currentPeople;
  String _status = 'Waiting for the screen…';
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _start();
    _subscriptions
      ..add(
        widget.client.items.listen((item) => setState(() => _items.add(item))),
      )
      ..add(
        widget.client.people.listen(
          (people) => setState(() => _people = people),
        ),
      );
    widget.client.ended.then(_onEnded);
  }

  Future<void> _start() async {
    // The renderer needs its native part set up before it can show video.
    await _renderer.initialize();
    final streaming = ViewerStreaming(widget.client, _renderer);
    _subscriptions.add(
      streaming.state.listen((status) {
        if (mounted) setState(() => _status = status);
      }),
    );
    if (mounted) setState(() => _streaming = streaming);
  }

  Future<void> _onEnded(String reason) async {
    if (_leaving || !mounted) return;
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
    if (send == true) await widget.client.sendPoint(x, y, text.text.trim());
  }

  @override
  void dispose() {
    _leaving = true;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _streaming?.close();
    widget.client.leave();
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final welcome = widget.client.welcome;
    final screen = Column(
      children: [
        Expanded(
          child: ScreenView(
            renderer: _renderer,
            points: widget.client.items,
            onPoint: _point,
            placeholder: _status,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(4),
          child: Text(
            'Tap the screen to point at something. $_status',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
    final chat = ChatPanel(
      items: _items,
      people: _people,
      onSend: (text, {required quick}) =>
          widget.client.sendChat(text, quick: quick),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(welcome.room),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              children: [
                Icon(welcome.locked ? Icons.lock : Icons.lock_open, size: 18),
                const SizedBox(width: 4),
                Text('ID ${RoomCrypto.formatId(welcome.roomId)}'),
              ],
            ),
          ),
        ],
      ),
      body: SplitLayout(main: screen, side: chat),
    );
  }
}
