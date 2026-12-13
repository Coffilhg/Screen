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

// The in-feed menu (record 0008): a sheet over the stream, opened by
// holding the screen, the right mouse button, M, or Back on Android. It
// opens over half the screen and can be pulled up to 85%, like Coffer's.

import 'package:material_ui/material_ui.dart';

import '../net/room_crypto.dart';
import 'chat_panel.dart';
import 'room_view.dart';
import 'turning.dart';

/// Opens the menu. [controls] are the host's or the viewer's own rows
/// (address, "Show points live", stop or leave), shown under the turning
/// buttons. [onPip] opens the small window; null where there is none.
Future<void> showRoomMenu(
  BuildContext context, {
  required RoomView room,
  required Turner turner,
  required List<Widget> Function(BuildContext context) controls,
  VoidCallback? onPip,
  String pipLabel = 'Small window',
  bool turning = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.85,
      builder: (context, scroll) => ListenableBuilder(
        listenable: room,
        builder: (context, _) => _MenuContent(
          scroll: scroll,
          room: room,
          turner: turner,
          controls: controls(context),
          onPip: onPip,
          pipLabel: pipLabel,
          turning: turning,
        ),
      ),
    ),
  );
}

class _MenuContent extends StatelessWidget {
  const _MenuContent({
    required this.scroll,
    required this.room,
    required this.turner,
    required this.controls,
    required this.onPip,
    required this.pipLabel,
    required this.turning,
  });

  final ScrollController scroll;
  final RoomView room;
  final Turner turner;
  final List<Widget> controls;
  final VoidCallback? onPip;
  final String pipLabel;

  /// Whether to offer turning the stream (viewers only).
  final bool turning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newestFirst = room.items.reversed.toList();
    return ListView(
      controller: scroll,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Icon(room.locked ? Icons.lock : Icons.lock_open, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(room.name, style: theme.textTheme.titleMedium),
            ),
            SelectableText(
              'ID ${RoomCrypto.formatId(room.id)}',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
        ),
        Text(
          'In the room: ${room.people.join(', ')}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (turning) ...[
              // "Back as it comes" first, so the turn buttons keep their
              // place (a lesson from Coffer's phone tests).
              OutlinedButton(
                onPressed: turner.reset,
                child: const Text('As it comes'),
              ),
              IconButton.outlined(
                tooltip: 'Turn a quarter left (Shift+R)',
                icon: const Icon(Icons.rotate_left),
                onPressed: () => turner.by(-1),
              ),
              IconButton.outlined(
                tooltip: 'Turn a quarter right (R)',
                icon: const Icon(Icons.rotate_right),
                onPressed: () => turner.by(1),
              ),
            ],
            if (onPip != null)
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(context);
                  onPip!();
                },
                icon: const Icon(Icons.picture_in_picture_alt),
                label: Text(pipLabel),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ...controls,
        const Divider(height: 24),
        Text('Chat', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        MessageBox(onSend: room.send),
        const SizedBox(height: 8),
        if (newestFirst.isEmpty)
          Text('Nothing said yet.', style: theme.textTheme.bodySmall)
        else
          for (final item in newestFirst) ChatLine(item),
      ],
    );
  }
}
