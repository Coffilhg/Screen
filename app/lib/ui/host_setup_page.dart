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

// Hosting: before the room opens (name, password, which screen), and the
// steps that open it.

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../net/discovery.dart';
import '../net/room_server.dart';
import '../stream/host_streaming.dart';
import '../stream/screen_capture.dart';
import 'host_page.dart';
import 'password_field.dart';

class HostSetupPage extends StatefulWidget {
  const HostSetupPage({super.key, required this.hostName, this.browser});

  final String hostName;

  /// The room list, used to check that the name is free. Null when rooms
  /// cannot be listed on this network.
  final RoomBrowser? browser;

  @override
  State<HostSetupPage> createState() => _HostSetupPageState();
}

class _HostSetupPageState extends State<HostSetupPage> {
  late final _name = TextEditingController(
    text: '${widget.hostName}\'s screen',
  );
  final _password = TextEditingController();
  List<ScreenChoice> _screens = const [];
  ScreenChoice? _screen;
  String? _busy; // what is happening right now, or null when idle

  @override
  void initState() {
    super.initState();
    ScreenCapture.screens().then((screens) {
      if (mounted) {
        setState(() {
          _screens = screens;
          _screen = screens.firstOrNull;
        });
      }
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) return _tell('Give the room a name first.');
    if (_password.text.isEmpty && !await _confirmOpenRoom()) return;

    setState(() => _busy = 'Checking that no other room uses this name…');
    final browser = widget.browser;
    if (browser != null && await browser.nameInUse(name)) {
      setState(() => _busy = null);
      return _tell(
        'A room called "$name" is already open on this network. '
        'Choose another name.',
      );
    }

    setState(() => _busy = 'Starting to capture the screen…');
    MediaStream stream;
    try {
      stream = await ScreenCapture.start(screen: _screen);
    } on CaptureException catch (error) {
      setState(() => _busy = null);
      return _tell(error.message);
    }

    setState(() => _busy = 'Opening the room…');
    try {
      final server = await RoomServer.open(
        roomName: name,
        hostName: widget.hostName,
        password: _password.text,
      );
      final announcer = await RoomAnnouncer.start(server.announcement);
      final streaming = HostStreaming(server, stream);
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => HostPage(
            server: server,
            announcer: announcer,
            stream: stream,
            streaming: streaming,
          ),
        ),
      );
    } catch (error) {
      await ScreenCapture.stop(stream);
      if (!mounted) return;
      setState(() => _busy = null);
      _tell('The room could not be opened: $error');
    }
  }

  Future<bool> _confirmOpenRoom() async {
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Share without a password?'),
        content: const Text(
          'Anyone on this network will be able to see your screen and '
          'read the chat. A password is always better than none.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Add a password'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Share openly'),
          ),
        ],
      ),
    );
    return open == true;
  }

  void _tell(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final busy = _busy;
    return Scaffold(
      appBar: AppBar(title: const Text('Share my screen')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _name,
                maxLength: 48,
                decoration: const InputDecoration(
                  labelText: 'Room name',
                  helperText: 'Shown to everyone on this network',
                ),
              ),
              const SizedBox(height: 16),
              PasswordField(controller: _password),
              if (_screens.length > 1) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<ScreenChoice>(
                  initialValue: _screen,
                  decoration: const InputDecoration(labelText: 'Screen'),
                  items: [
                    for (final screen in _screens)
                      DropdownMenuItem(value: screen, child: Text(screen.name)),
                  ],
                  onChanged: (screen) => setState(() => _screen = screen),
                ),
              ],
              const SizedBox(height: 24),
              if (busy != null)
                Row(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(width: 16),
                    Expanded(child: Text(busy)),
                  ],
                )
              else
                FilledButton.icon(
                  onPressed: _start,
                  icon: const Icon(Icons.screen_share),
                  label: const Text('Start sharing'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
