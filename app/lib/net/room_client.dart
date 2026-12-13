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

// A viewer's side of a room (record 0005): joins, then sends and receives
// chat, points and WebRTC signalling.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'chat_item.dart';
import 'connection.dart';
import 'room_crypto.dart';

/// What the host told us after letting us in.
class Welcome {
  const Welcome({
    required this.room,
    required this.host,
    required this.you,
    required this.locked,
    required this.history,
  });

  final String room;
  final String host;

  /// Our id in this room.
  final String you;

  /// The room has a password, and everything is encrypted.
  final bool locked;

  /// Recent chat, oldest first.
  final List<ChatItem> history;
}

/// The viewer's half of the join handshake on an open [connection].
///
/// Throws [DeniedException] with a reason for the user when the host says
/// no (or a password is needed), and other exceptions when the other side
/// is not a Screen room.
Future<Welcome> joinRoom(
  Connection connection, {
  required String name,
  String password = '',
  Duration timeout = const Duration(seconds: 20),
}) async {
  final hello = await connection.receive().timeout(timeout);
  if (hello.type == Msg.denied) throw DeniedException(_reason(hello));
  if (hello.type != Msg.hello) {
    throw const FormatException('This is not a Screen room');
  }
  final offer = hello.json();
  if (offer['magic'] != Msg.magic) {
    throw const FormatException(
      'The host uses a version of Screen that this one cannot talk to',
    );
  }

  final request = <String, Object?>{'name': name};
  SessionCipher? cipher;
  if (offer['locked'] == true) {
    if (password.isEmpty) {
      throw const DeniedException('This room needs a password');
    }
    final salt = base64Decode(offer['salt'] as String);
    final serverNonce = base64Decode(offer['nonce'] as String);
    final asked = offer['iterations'];
    final iterations = (asked is int ? asked : RoomCrypto.pbkdf2Iterations)
        .clamp(RoomCrypto.minIterations, RoomCrypto.maxIterations);
    final passwordKey = await RoomCrypto.passwordKey(
      password,
      salt,
      iterations: iterations,
    );
    final clientNonce = RoomCrypto.random(16);
    request['nonce'] = base64Encode(clientNonce);
    request['proof'] = base64Encode(
      await RoomCrypto.joinProof(passwordKey, serverNonce, clientNonce),
    );
    cipher = SessionCipher(
      await RoomCrypto.sessionKey(passwordKey, serverNonce, clientNonce),
      server: false,
    );
  }
  await connection.sendJson(Msg.join, request);

  final reply = await connection.receive().timeout(timeout);
  if (reply.type == Msg.denied) throw DeniedException(_reason(reply));
  if (reply.type != Msg.accepted) {
    throw const FormatException('Unexpected reply from the host');
  }
  connection.cipher = cipher;
  // In password rooms WELCOME is the first encrypted message: reading it
  // proves the host knows the password too, not only that it said "yes".
  final welcome = await connection.receive().timeout(timeout);
  if (welcome.type != Msg.welcome) {
    throw const FormatException('Unexpected reply from the host');
  }
  final json = welcome.json();
  final history = json['history'];
  return Welcome(
    room: json['room'] as String? ?? '',
    host: json['host'] as String? ?? '',
    you: json['you'] as String? ?? '',
    locked: cipher != null,
    history: [
      if (history is List)
        for (final item in history)
          if (item is Map<String, dynamic>) ChatItem.fromJson(item),
    ],
  );
}

String _reason(Packet packet) {
  try {
    final reason = packet.json()['reason'];
    if (reason is String && reason.isNotEmpty) return reason;
  } on FormatException {
    // fall through to the generic reason
  }
  return 'The host did not let you in';
}

/// A joined room, from the viewer's side.
class RoomClient {
  RoomClient._(this._connection, this.welcome) {
    _connection.startKeepAlive();
    _readLoop();
  }

  /// Connects to the room at [address]:[port] and joins it.
  static Future<RoomClient> connect(
    String address,
    int port, {
    required String name,
    String password = '',
  }) async {
    final socket = await Socket.connect(
      address,
      port,
      timeout: const Duration(seconds: 5),
    );
    final connection = Connection(socket);
    try {
      final welcome = await joinRoom(
        connection,
        name: name,
        password: password,
      );
      return RoomClient._(connection, welcome);
    } catch (_) {
      await connection.close();
      rethrow;
    }
  }

  final Connection _connection;
  final Welcome welcome;
  final _items = StreamController<ChatItem>.broadcast();
  final _people = StreamController<List<String>>.broadcast();
  final _signals = StreamController<(int, Map<String, dynamic>)>.broadcast();
  final _ended = Completer<String>();

  /// New chat messages, points and notices.
  Stream<ChatItem> get items => _items.stream;

  /// Everyone in the room (host first), whenever it changes.
  Stream<List<String>> get people => _people.stream;

  /// WebRTC signalling from the host: (message type, data). A "record"
  /// such as `(int, Map)` is Dart's way to bundle values without a class.
  Stream<(int, Map<String, dynamic>)> get signals => _signals.stream;

  /// Completes once, with a reason for the user, when the room is left.
  Future<String> get ended => _ended.future;

  // `'cid': ?id` puts the key in the map only when `id` is not null.
  Future<void> sendChat(String text, {bool quick = false, String? id}) =>
      _connection.sendJson(Msg.chat, {
        'text': text,
        'quick': quick,
        'cid': ?id,
      });

  /// Points at ([x], [y]) on the shared screen, each from 0 to 1.
  Future<void> sendPoint(double x, double y, String text, {String? id}) =>
      _connection.sendJson(Msg.point, {
        'x': x,
        'y': y,
        'text': text,
        'cid': ?id,
      });

  Future<void> sendSignal(int type, Map<String, Object?> data) {
    assert(type == Msg.offer || type == Msg.answer || type == Msg.candidate);
    return _connection.sendJson(type, data);
  }

  /// Leaves the room.
  Future<void> leave() async {
    await _connection.send(Msg.bye).catchError((Object _) {});
    await _finish('You left the room');
  }

  Future<void> _readLoop() async {
    var reason = 'The connection to the host was lost';
    try {
      while (true) {
        final packet = await _connection.receive();
        switch (packet.type) {
          case Msg.item:
            _items.add(ChatItem.fromJson(packet.json()));
          case Msg.people:
            final people = packet.json()['people'];
            if (people is List) {
              _people.add(people.whereType<String>().toList());
            }
          case Msg.offer || Msg.answer || Msg.candidate:
            _signals.add((packet.type, packet.json()));
          case Msg.bye:
            reason = 'The host closed the room';
            return;
          default:
            break; // PING, and types from newer versions
        }
      }
    } catch (_) {
      // reason stays "lost"
    } finally {
      await _finish(reason);
    }
  }

  Future<void> _finish(String reason) async {
    if (_ended.isCompleted) return;
    _ended.complete(reason);
    await _connection.close();
    await _items.close();
    await _people.close();
    await _signals.close();
  }
}
