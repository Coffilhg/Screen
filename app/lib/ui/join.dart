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

// Joining a room from the viewer's side: the questions asked first, the
// connection, and errors worded for people.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../net/connection.dart';
import '../net/discovery.dart';
import '../net/room_client.dart';
import '../net/room_crypto.dart';
import '../net/room_server.dart';
import '../platform/direct_link.dart';
import 'viewer_page.dart';

/// Joins [room] from the list: warns about a shared name, asks for the
/// password if needed, connects, and opens the viewer.
Future<void> joinFoundRoom(
  BuildContext context,
  FoundRoom room,
  String name,
) async {
  final id = RoomCrypto.formatId(room.id);
  if (room.sameName) {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Two rooms have this name'),
        content: Text(
          'More than one room on this network is called "${room.name}". '
          'One may be pretending to be the other.\n\n'
          'Ask the host which ID their screen shows. This one is $id.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Join $id'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
  }
  var password = '';
  if (room.locked) {
    final typed = await _askPassword(context, room.name, id);
    if (typed == null || !context.mounted) return;
    password = typed;
  }
  final direct = room.direct;
  if (direct == null) {
    await _connectAndOpen(
      context,
      () => RoomClient.connect(
        room.address,
        room.port,
        name: name,
        password: password,
        expectedKey: room.key,
      ),
    );
    return;
  }
  // A room nearby (record 0013): join its Wi-Fi Direct group first, then
  // the room at the host's address on that group. The room's key is
  // checked as for any room, so a fake advert gets nothing.
  String? network;
  await _connectAndOpen(
    context,
    () async {
      final address = await DirectLink.join(direct);
      network = address.substring(0, address.lastIndexOf('.') + 1);
      try {
        return await RoomClient.connect(
          address,
          room.port,
          name: name,
          password: password,
          expectedKey: room.key,
        );
      } catch (_) {
        await DirectLink.leave();
        rethrow;
      }
    },
    directNetwork: () => network,
    joining: 'Connecting directly…',
  );
}

/// Joins by typing the host's address, for networks where rooms cannot be
/// found automatically.
Future<void> joinByAddress(BuildContext context, String name) async {
  final address = TextEditingController();
  final port = TextEditingController(text: '${RoomServer.defaultPort}');
  final id = TextEditingController();
  final password = TextEditingController();
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Join by address'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('The host\'s screen shows its address and room ID.'),
            TextField(
              controller: address,
              decoration: const InputDecoration(labelText: 'Address'),
              keyboardType: TextInputType.url,
            ),
            TextField(
              controller: port,
              decoration: const InputDecoration(labelText: 'Port'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: id,
              decoration: const InputDecoration(
                labelText: 'Room ID',
                helperText: 'Recommended: proves it is the right room',
              ),
              textCapitalization: TextCapitalization.characters,
            ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password (if the room has one)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Join'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final portNumber = int.tryParse(port.text.trim());
  final typedId = id.text.trim();
  final expectedId = typedId.isEmpty ? null : RoomCrypto.parseId(typedId);
  if (address.text.trim().isEmpty ||
      portNumber == null ||
      (typedId.isNotEmpty && expectedId == null)) {
    _tell(
      context,
      'Check the details: the address cannot be empty, the port is a '
      'number, and a room ID is ${RoomCrypto.idLength} letters.',
    );
    return;
  }
  await _connectAndOpen(
    context,
    () => RoomClient.connect(
      address.text.trim(),
      portNumber,
      name: name,
      password: password.text,
      expectedId: expectedId,
    ),
  );
}

Future<String?> _askPassword(BuildContext context, String room, String id) {
  final password = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Password for "$room"'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Room ID $id. Check it matches the host\'s screen first.'),
          TextField(
            controller: password,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, password.text),
          child: const Text('Join'),
        ),
      ],
    ),
  );
}

Future<void> _connectAndOpen(
  BuildContext context,
  Future<RoomClient> Function() connect, {
  String? Function()? directNetwork,
  String joining = 'Joining…',
}) async {
  // A small "Joining…" dialog while the handshake runs. It cannot be
  // dismissed; it closes itself when joining succeeds or fails.
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Text(joining),
          ],
        ),
      ),
    ),
  );
  try {
    final client = await connect();
    if (!context.mounted) {
      await client.leave();
      return;
    }
    Navigator.pop(context); // the "Joining…" dialog
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ViewerPage(client: client, directNetwork: directNetwork?.call()),
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    Navigator.pop(context);
    _tell(context, _explain(error));
  }
}

String _explain(Object error) => switch (error) {
  DeniedException(:final reason) => reason,
  WrongRoomException(:final reason) => reason,
  SocketException() =>
    'The room could not be reached. Is it still open, and is this device '
        'on the same network?',
  TimeoutException() => 'The room did not answer in time.',
  DirectException(:final message) => message,
  FormatException(:final message) => message,
  _ => 'Joining failed: $error',
};

void _tell(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
