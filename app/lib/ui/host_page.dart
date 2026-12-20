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

// Hosting a room (record 0008): the room's name, ID and who is watching,
// with the latest chat and points over it. Hold the screen (right-click or
// M on a computer, Back on Android) for the menu: the address, chat, "Show
// points live", the small window, stopping.
//
// The host's own screen is not shown here: on the device being shared, a
// picture of the screen contains itself, endlessly (seen on a phone, a
// "hall of mirrors" that looked frozen), and the real screen is right
// there anyway.
//
// In the small window (picture-in-picture) a host sees the chat instead:
// their own screen is right there anyway.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../net/room_crypto.dart';
import '../platform/android_bridge.dart';
import '../platform/features.dart';
import '../stream/host_session.dart';
import '../stream/host_streaming.dart';
import '../stream/screen_capture.dart';
import 'chat_panel.dart';
import 'picture_settings.dart';
import 'pip_frame.dart';
import 'room_menu.dart';
import 'room_view.dart';
import 'stream_stage.dart';
import 'test_pattern.dart';
import 'turning.dart';

class HostPage extends StatefulWidget {
  const HostPage({super.key, required this.session});

  final HostSession session;

  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final _turner = Turner(this);

  // Keeps the page's view (its hint, chat lines) when the window shrinks
  // into the small window and back.
  final _stageKey = GlobalKey();
  late final RoomView _room;
  StreamSubscription<String>? _actions;
  List<String> _addresses = const [];
  bool _pipSupported = false;
  bool _waitingForPermission = false;

  HostSession get _session => widget.session;
  String get _hostLabel => '${_session.server.hostName} (host)';

  @override
  void initState() {
    super.initState();
    final server = _session.server;
    _room = RoomView(
      name: server.roomName,
      id: server.id,
      locked: server.locked,
      items: server.history,
      people: [_hostLabel, for (final viewer in server.viewers) viewer.name],
      newItems: server.items,
      newPeople: server.people.map(
        (viewers) => [_hostLabel, for (final viewer in viewers) viewer.name],
      ),
      send: (text, {required quick}) => server.sendHostChat(text, quick: quick),
    );
    _actions = AndroidBridge.notificationActions.listen((action) {
      if (action == 'pip') _pip();
    });
    WidgetsBinding.instance.addObserver(this);
    PictureInPicture.supported().then((supported) {
      if (mounted) setState(() => _pipSupported = supported);
    });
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

  // Coming back from Android's "Display over other apps" page.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForPermission) {
      _waitingForPermission = false;
      _setLivePoints(true, askAgain: false);
    }
  }

  Future<void> _setLivePoints(bool on, {bool askAgain = true}) async {
    final block = await _session.setLivePoints(on);
    if (!mounted || block == null) return;
    if (block == LivePointsBlock.unsupported) {
      _tell('Showing points over other windows is not available here yet.');
      return;
    }
    if (!askAgain) {
      _tell(
        'Points stay inside Screen: drawing over other apps is not allowed.',
      );
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Allow Screen over other apps?'),
        content: const Text(
          'To draw the points people make on top of whatever you share, '
          'Android needs your permission to "display over other apps". '
          'Turn it on for Screen on the next page, then come back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open the setting'),
          ),
        ],
      ),
    );
    if (go != true) return;
    _waitingForPermission = true;
    await LivePoints.requestPermission();
  }

  Future<void> _resume() async {
    try {
      await _session.resume();
    } on CaptureException catch (error) {
      if (mounted) _tell(error.message);
    }
  }

  /// The small window, upright: it shows the chat.
  void _pip() => PictureInPicture.enter(3 / 4);

  void _tell(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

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

  void _menu() {
    showRoomMenu(
      context,
      room: _room,
      turner: _turner,
      onPip: _pipSupported ? _pip : null,
      pipLabel: 'Chat in a small window',
      turning: false,
      controls: (context) => [
        // The capture's size, once WebRTC has measured it (any viewer).
        ValueListenableBuilder(
          valueListenable: _session.links,
          builder: (context, links, _) {
            final reading = links.firstOrNull?.reading;
            final width = reading?.sourceWidth, height = reading?.sourceHeight;
            return PictureSettingsEditor(
              settings: _session.settings,
              onChanged: (next) => _session.applySettings(next).ignore(),
              source: width == null || height == null ? null : (width, height),
            );
          },
        ),
        BandwidthBars(links: _session.links),
        const Divider(),
        if (_addresses.isNotEmpty)
          SelectableText(
            'To join by address: ${_addresses.join(' or ')}, '
            'port ${_session.server.port}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (!_session.server.locked)
          const Text(
            'No password: anyone on this network can watch.',
            style: TextStyle(color: Colors.orange),
          ),
        _SoundNote(sharing: ScreenCapture.hasSound(_session.stream.value)),
        if (Platform.isAndroid)
          ValueListenableBuilder<DirectHosting>(
            valueListenable: _session.direct,
            builder: (context, state, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Direct connection for phones nearby'),
              subtitle: Text(switch (state) {
                DirectHosting(problem: final String problem) => problem,
                DirectHosting(starting: true) => 'Starting…',
                DirectHosting(network: final String network) =>
                  'On ($network). Android phones nearby see this room as '
                      'Direct and can join it without the router, which is '
                      'often faster. Computers still use the network.',
                _ =>
                  'Lets Android phones nearby join without the router '
                      '(Wi-Fi Direct), often faster. The password still '
                      'protects the room.',
              }),
              value: state.on,
              onChanged: state.starting
                  ? null
                  : (on) => _session.setDirect(on).ignore(),
            ),
          ),
        ValueListenableBuilder<bool>(
          valueListenable: _session.livePoints,
          builder: (context, on, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show points live'),
            subtitle: Text(
              LivePoints.supported
                  ? 'Draws the points people make over everything on your '
                        'screen, also outside Screen.'
                  : 'Not available on this system yet; points show here '
                        'and in the chat.',
            ),
            value: on,
            onChanged: LivePoints.supported ? _setLivePoints : null,
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () {
              Navigator.pop(context); // the menu
              _confirmStop();
            },
            icon: const Icon(Icons.stop_screen_share),
            label: const Text('Stop sharing'),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _actions?.cancel();
    PictureInPicture.exit();
    _session.close();
    _turner.dispose();
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PictureInPicture.active,
      builder: (context, small, _) {
        if (small) {
          return PipFrame(
            child: Theme(
              data: ThemeData(
                colorSchemeSeed: Colors.teal,
                brightness: Brightness.dark,
              ),
              child: Material(
                child: ListenableBuilder(
                  listenable: _room,
                  builder: (context, _) => ChatList(items: _room.items),
                ),
              ),
            ),
          );
        }
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _menu();
          },
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                StreamStage(
                  key: _stageKey,
                  renderer: null,
                  hintFor: 'chat, showing points live, stopping',
                  turner: _turner,
                  points: _session.server.items,
                  onMenu: _menu,
                  instead: _Sharing(room: _room, links: _session.links),
                ),
                _ResumeBanner(session: _session, onResume: _resume),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// After the lock screen ended the capture (record 0009): what happened and
/// a button to share again.
class _ResumeBanner extends StatelessWidget {
  const _ResumeBanner({required this.session, required this.onResume});

  final HostSession session;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: session.needsResume,
      builder: (context, needed, _) => !needed
          ? const SizedBox.shrink()
          : Align(
              alignment: Alignment.topCenter,
              child: SafeArea(
                child: Card(
                  margin: const EdgeInsets.all(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Sharing stopped when your phone locked: Android '
                          'ends screen sharing on the lock screen. The room '
                          'is still open.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: onResume,
                          icon: const Icon(Icons.screen_share),
                          label: const Text('Share again'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// What the host sees in place of their own screen.
class _Sharing extends StatelessWidget {
  const _Sharing({required this.room, required this.links});

  final RoomView room;
  final ValueListenable<List<ViewerLink>> links;

  @override
  Widget build(BuildContext context) {
    const light = TextStyle(color: Colors.white70);
    final details = Center(
      child: ListenableBuilder(
        listenable: room,
        builder: (context, _) {
          final watching = room.people.skip(1).toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.screen_share, color: Colors.white54, size: 48),
              const SizedBox(height: 12),
              Text(
                'Sharing your screen in "${room.name}"',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                'Room ID ${RoomCrypto.formatId(room.id)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                watching.isEmpty
                    ? 'Nobody is watching yet.'
                    : 'Watching: ${watching.join(', ')}',
                style: light,
              ),
              if (watching.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                  child: BandwidthBars(links: links, light: true),
                ),
              const SizedBox(height: 16),
              const Text(
                'Go to whatever you want to show. Points and chat appear '
                'here, and with "Show points live" also over other apps.',
                textAlign: TextAlign.center,
                style: light,
              ),
            ],
          );
        },
      ),
    );
    if (!showTestPattern) return details;
    // Diagnostic builds only: busy motion behind the details.
    return Stack(
      fit: StackFit.expand,
      children: [const TestPattern(), details],
    );
  }
}

/// Whether viewers hear this device, and why not (record 0011).
class _SoundNote extends StatelessWidget {
  const _SoundNote({required this.sharing});
  final bool sharing;

  @override
  Widget build(BuildContext context) {
    final String text;
    if (sharing) {
      text = Platform.isAndroid
          ? 'Viewers hear what this phone plays (media and games), at full '
                'strength even with your volume down. Calls and '
                'notifications stay private, and some apps block it.'
          : 'Viewers hear what this computer plays, except Screen itself.';
    } else if (Platform.isAndroid) {
      text =
          'No sound is shared. Android needs the microphone permission for '
          'this (Screen never records the microphone itself), and Android '
          '10 or newer. Stop sharing and share again to be asked again.';
    } else {
      text = 'No sound is shared from this device yet.';
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(sharing ? Icons.volume_up : Icons.volume_off),
      title: Text(sharing ? 'Sharing sound' : 'Not sharing sound'),
      subtitle: Text(text),
    );
  }
}
