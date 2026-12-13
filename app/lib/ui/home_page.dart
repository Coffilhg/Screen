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

// The first page: your name, the rooms on this network, and the way to
// share your own screen.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../net/discovery.dart';
import '../net/room_crypto.dart';
import '../platform/android_bridge.dart';
import '../stream/screen_capture.dart';
import 'host_setup_page.dart';
import 'join.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _name = TextEditingController();
  RoomBrowser? _browser;
  String? _browserError;
  List<FoundRoom> _rooms = const [];
  StreamSubscription<List<FoundRoom>>? _subscription;

  @override
  void initState() {
    super.initState();
    _loadName();
    _listen();
  }

  Future<void> _loadName() async {
    final preferences = await SharedPreferences.getInstance();
    _name.text = preferences.getString('name') ?? '';
    // Saved whenever it changes, so it is there next time.
    _name.addListener(() => preferences.setString('name', _name.text.trim()));
  }

  Future<void> _listen() async {
    await AndroidBridge.setMulticastLock(true);
    try {
      final browser = await RoomBrowser.start();
      _subscription = browser.rooms.listen((rooms) {
        if (mounted) setState(() => _rooms = rooms);
      });
      if (mounted) setState(() => _browser = browser);
    } catch (error) {
      if (mounted) {
        setState(
          () => _browserError =
              'Rooms on this network cannot be listed here ($error). '
              'You can still join by address.',
        );
      }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _browser?.stop();
    AndroidBridge.setMulticastLock(false);
    _name.dispose();
    super.dispose();
  }

  String? get _validName {
    final name = _name.text.trim();
    if (name.isNotEmpty) return name;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Type your name first, so others know who you are.'),
      ),
    );
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Screen')),
      floatingActionButton: ScreenCapture.supported
          ? FloatingActionButton.extended(
              onPressed: () {
                final name = _validName;
                if (name == null) return;
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        HostSetupPage(hostName: name, browser: _browser),
                  ),
                );
              },
              icon: const Icon(Icons.screen_share),
              label: const Text('Share my screen'),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              TextField(
                controller: _name,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: 'Your name',
                  helperText: 'Shown to the others in a room',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Rooms on this network',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final name = _validName;
                      if (name != null) joinByAddress(context, name);
                    },
                    child: const Text('Join by address'),
                  ),
                ],
              ),
              if (_browserError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _browserError!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                )
              else if (_rooms.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Looking for rooms… Rooms appear here when someone on '
                    'the same network shares their screen.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final room in _rooms)
                _RoomTile(
                  room,
                  onTap: () {
                    final name = _validName;
                    if (name != null) joinFoundRoom(context, room, name);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile(this.room, {required this.onTap});

  final FoundRoom room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final watching = room.viewers == 1
        ? '1 watching'
        : '${room.viewers} watching';
    return Card(
      child: ListTile(
        leading: Icon(room.locked ? Icons.lock : Icons.lock_open),
        title: Text(room.name),
        subtitle: Text(
          'ID ${RoomCrypto.formatId(room.id)} · ${room.host} · $watching'
          '${room.locked ? '' : ' · no password'}',
        ),
        trailing: room.sameName
            ? const Tooltip(
                message:
                    'Another room has the same name. Check the ID with '
                    'the host.',
                child: Icon(Icons.warning_amber, color: Colors.orange),
              )
            : null,
        onTap: onTap,
      ),
    );
  }
}
