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
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../net/discovery.dart';
import '../net/room_crypto.dart';
import '../platform/android_bridge.dart';
import '../platform/direct_link.dart';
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

  // Rooms advertised nearby over Wi-Fi Direct (record 0013), by key.
  final _direct = <String, FoundRoom>{};
  StreamSubscription<DirectAdvert>? _adverts;
  bool _directPossible = false; // Android 10+ with Wi-Fi Direct
  bool _directOn = false; // searching nearby phones
  String? _directProblem;

  // Shown while the reload button's search runs.
  bool _searching = false;
  Timer? _searchingTimer;

  @override
  void initState() {
    super.initState();
    _loadName();
    _listen();
    _startDirect(ask: false);
  }

  /// Starts (or restarts) looking for rooms nearby over Wi-Fi Direct.
  /// [ask]: may Android's permission question be shown (only when the
  /// person tapped something)? Without it, the search runs only if the
  /// permission is already there.
  Future<void> _startDirect({required bool ask}) async {
    final possible = await DirectLink.supported();
    if (!mounted) return;
    setState(() => _directPossible = possible);
    if (!possible) return;
    try {
      if (!ask && !await DirectLink.allowed()) return;
      await DirectLink.ensureReady();
      _adverts ??= DirectLink.adverts.listen(_onAdvert);
      await DirectLink.search();
      if (mounted) {
        setState(() {
          _directOn = true;
          _directProblem = null;
        });
      }
    } on DirectException catch (error) {
      if (mounted) setState(() => _directProblem = error.message);
    }
  }

  Future<void> _onAdvert(DirectAdvert advert) async {
    final id = await RoomCrypto.roomId(advert.key);
    if (!mounted) return;
    setState(() {
      _direct[base64Encode(advert.key)] = FoundRoom(
        key: advert.key,
        id: id,
        name: advert.name,
        host: advert.host,
        address: '',
        port: advert.port,
        locked: advert.locked,
        viewers: 0,
        seen: DateTime.now(),
        direct: advert.group,
      );
    });
  }

  /// Rooms to join directly: those whose adverts came over Wi-Fi Direct,
  /// and those on the network whose host offers a direct connection too.
  List<FoundRoom> _directRooms() {
    final rooms = {..._direct};
    if (_directPossible) {
      for (final room in _rooms) {
        final offer = room.directOffer;
        final key = base64Encode(room.key);
        if (offer != null && !rooms.containsKey(key)) {
          rooms[key] = room.asDirect(offer);
        }
      }
    }
    return rooms.values.toList();
  }

  /// The reload button: forgets both lists and asks everyone again.
  Future<void> _searchAgain() async {
    _searchingTimer?.cancel();
    setState(() {
      _searching = true;
      _direct.clear();
    });
    // Long enough for rooms on the network to answer (they announce every
    // second), so the bar means "looking", not "nothing there".
    _searchingTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _searching = false);
    });
    await _browser?.rescan();
    // Also after a failed start (location was off, say): checking again is
    // how its warning goes away once the person has fixed the cause.
    if (_directOn || _directProblem != null) await _startDirect(ask: false);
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
    _searchingTimer?.cancel();
    _adverts?.cancel();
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
                  IconButton(
                    tooltip: 'Search again',
                    onPressed: _searching ? null : _searchAgain,
                    icon: const Icon(Icons.refresh),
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
              // A thin bar while searching again; the same height when
              // idle, so the list does not jump.
              SizedBox(
                height: 4,
                child: _searching ? const LinearProgressIndicator() : null,
              ),
              if (_browserError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _browserError!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                )
              else if (_rooms.isEmpty && _directRooms().isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Looking for rooms… Rooms appear here when someone on '
                    'the same network shares their screen.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final room in [..._rooms, ..._directRooms()])
                _RoomTile(
                  room,
                  onTap: () {
                    final name = _validName;
                    if (name != null) joinFoundRoom(context, room, name);
                  },
                ),
              if (_directPossible) ...[
                const SizedBox(height: 16),
                _DirectCard(
                  searching: _directOn,
                  problem: _directProblem,
                  onStart: () => _startDirect(ask: true),
                ),
              ],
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
    final direct = room.direct != null;
    return Card(
      child: ListTile(
        leading: Icon(room.locked ? Icons.lock : Icons.lock_open),
        title: Text(room.name),
        subtitle: Text(
          '${direct ? 'Direct · ' : ''}'
          'ID ${RoomCrypto.formatId(room.id)} · ${room.host}'
          '${direct ? '' : ' · $watching'}'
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

/// Finding rooms on phones nearby, without the router (record 0013).
class _DirectCard extends StatelessWidget {
  const _DirectCard({
    required this.searching,
    required this.problem,
    required this.onStart,
  });

  final bool searching;
  final String? problem;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Phones nearby (direct)', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          searching
              ? 'Looking for phones sharing with "Direct connection" on. '
                    'Their rooms appear above, marked Direct; joining them '
                    'skips the router, which is often faster.'
              : 'Phones sharing with "Direct connection" on can be joined '
                    'without the router (Wi-Fi Direct), which is often '
                    'faster.',
          style: theme.textTheme.bodySmall,
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              problem!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (!searching)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.wifi_tethering),
              label: const Text('Find phones nearby'),
            ),
          ),
      ],
    );
  }
}
