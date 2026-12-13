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

// Hosting a room: its name, ID and address, a preview of what is shared
// with the points people make, and the chat.

import 'dart:async';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/chat_item.dart';
import '../net/discovery.dart';
import '../net/room_crypto.dart';
import '../net/room_server.dart';
import '../stream/host_streaming.dart';
import '../stream/screen_capture.dart';
import 'chat_panel.dart';
import 'screen_view.dart';
import 'split_layout.dart';

class HostPage extends StatefulWidget {
  const HostPage({
    super.key,
    required this.server,
    required this.announcer,
    required this.stream,
    required this.streaming,
  });

  final RoomServer server;
  final RoomAnnouncer announcer;
  final MediaStream stream;
  final HostStreaming streaming;

  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  final _preview = RTCVideoRenderer();
  // Start from what the room already has, then follow it.
  late final _items = <ChatItem>[...widget.server.history];
  late List<String> _viewers = [
    for (final viewer in widget.server.viewers) viewer.name,
  ];
  List<String> _addresses = const [];
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _closed = false;

  RoomServer get _server => widget.server;

  @override
  void initState() {
    super.initState();
    _preview.initialize().then((_) {
      if (mounted) setState(() => _preview.srcObject = widget.stream);
    });
    _subscriptions
      ..add(_server.items.listen((item) => setState(() => _items.add(item))))
      ..add(
        _server.people.listen(
          (viewers) => setState(
            () => _viewers = [for (final viewer in viewers) viewer.name],
          ),
        ),
      );
    _findAddresses();
  }

  /// This device's addresses, for people who join by typing them.
  Future<void> _findAddresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final addresses = [
      for (final interface in interfaces)
        for (final address in interface.addresses)
          if (!address.isLoopback && !address.isLinkLocal) address.address,
    ];
    if (mounted) setState(() => _addresses = addresses);
  }

  Future<void> _stop() async {
    if (_closed) return;
    _closed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    widget.announcer.stop();
    await widget.streaming.close();
    await _server.close();
    await ScreenCapture.stop(widget.stream);
  }

  @override
  void dispose() {
    _stop();
    _preview.dispose();
    super.dispose();
  }

  Future<void> _confirmStop() async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop sharing?'),
        content: const Text('The room closes for everyone in it.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep sharing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (stop == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Room ID ', style: theme.textTheme.titleMedium),
              SelectableText(
                RoomCrypto.formatId(_server.id),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Text(
            'People joining can check this ID to be sure it is your room.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            _server.locked
                ? 'Password protected.'
                : 'No password: anyone on this network can watch.',
            style: TextStyle(color: _server.locked ? null : Colors.orange),
          ),
          if (_addresses.isNotEmpty)
            SelectableText(
              'Address: ${_addresses.join(' or ')}, port ${_server.port}',
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 4),
          Text(
            _viewers.isEmpty
                ? 'Nobody has joined yet.'
                : 'Watching: ${_viewers.join(', ')}',
          ),
        ],
      ),
    );
    final main = Column(
      children: [
        info,
        Expanded(
          child: ScreenView(
            renderer: _preview,
            points: _server.items,
            placeholder: 'Starting…',
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(4),
          child: Text(
            'What you share, with the points people make. Points also '
            'appear in the chat.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
    final chat = ChatPanel(
      items: _items,
      onSend: (text, {required quick}) =>
          _server.sendHostChat(text, quick: quick),
    );
    // `PopScope` catches the back button so the room is not closed by
    // accident.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmStop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_server.roomName),
          actions: [
            TextButton.icon(
              onPressed: _confirmStop,
              icon: const Icon(Icons.stop_screen_share),
              label: const Text('Stop'),
            ),
          ],
        ),
        body: SplitLayout(main: main, side: chat),
      ),
    );
  }
}
