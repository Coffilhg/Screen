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

import 'package:flutter/foundation.dart';

import 'chat_item.dart';
import 'connection.dart';
import 'room_crypto.dart';

/// What the host told us after letting us in.
class Welcome {
  const Welcome({
    required this.room,
    required this.host,
    required this.roomId,
    required this.you,
    required this.locked,
    required this.history,
    this.status,
    this.picture,
  });

  final String room;
  final String host;

  /// The room's ID, computed here from the room's key (record 0006).
  final String roomId;

  /// Our id in this room.
  final String you;

  /// The room has a password.
  final bool locked;

  /// Recent chat, oldest first.
  final List<ChatItem> history;

  /// What the host says about the picture right now, if anything.
  final String? status;

  /// The host's picture settings, if the host sent them (record 0012).
  final Map<String, dynamic>? picture;
}

/// The room that answered is not the one that was picked: its key, and so
/// its ID, is different. Nothing secret was sent to it.
class WrongRoomException implements Exception {
  const WrongRoomException(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// The viewer's half of the join handshake on an open [connection].
///
/// Pass the room's public key from the room list as [expectedKey], or an ID
/// the user typed as [expectedId]: the handshake stops before anything
/// secret is sent if the room does not match.
///
/// Throws [DeniedException] with a reason for the user when the host says
/// no (or a password is needed), [WrongRoomException] for a mismatch, and
/// other exceptions when the other side is not a Screen room.
Future<Welcome> joinRoom(
  Connection connection, {
  required String name,
  String password = '',
  List<int>? expectedKey,
  String? expectedId,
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
  final locked = offer['locked'] == true;
  if (locked && password.isEmpty) {
    throw const DeniedException('This room needs a password');
  }

  // Is this the room the user meant? Checked before anything is sent.
  final roomKey = base64Decode(offer['key'] as String);
  if (expectedKey != null && !RoomCrypto.sameBytes(roomKey, expectedKey)) {
    throw const WrongRoomException(
      'A different room answered at this address. Nothing was sent to it.',
    );
  }
  final roomId = await RoomCrypto.roomId(roomKey);
  if (expectedId != null && roomId != expectedId) {
    throw WrongRoomException(
      'The room at this address has the ID ${RoomCrypto.formatId(roomId)}, '
      'not ${RoomCrypto.formatId(expectedId)}. Nothing was sent to it.',
    );
  }

  // Our one-time key pair, combined with the room's key: from here on only
  // the holder of the room's key can read what we send.
  final serverNonce = base64Decode(offer['nonce'] as String);
  final ownKeys = await RoomCrypto.newKeyPair();
  final ownKey = await RoomCrypto.publicKeyOf(ownKeys);
  final channel = await RoomCrypto.channelKey(
    await RoomCrypto.sharedSecret(ownKeys, roomKey),
    serverNonce,
    ownKey,
    roomKey,
  );
  await connection.sendJson(Msg.key, {'key': base64Encode(ownKey)});
  connection.cipher = SessionCipher(channel, server: false);

  final request = <String, Object?>{'name': name};
  SessionCipher? passwordCipher;
  if (locked) {
    final salt = base64Decode(offer['salt'] as String);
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
      await RoomCrypto.joinProof(
        passwordKey,
        serverNonce,
        clientNonce,
        channel,
      ),
    );
    passwordCipher = SessionCipher(
      await RoomCrypto.sessionKey(passwordKey, channel, clientNonce),
      server: false,
    );
  }
  await connection.sendJson(Msg.join, request);

  final reply = await connection.receive().timeout(timeout);
  if (reply.type == Msg.denied) throw DeniedException(_reason(reply));
  if (reply.type != Msg.accepted) {
    throw const FormatException('Unexpected reply from the host');
  }
  // In password rooms WELCOME is the first message under the password key:
  // reading it proves the host knows the password too.
  if (passwordCipher != null) connection.cipher = passwordCipher;
  final welcome = await connection.receive().timeout(timeout);
  if (welcome.type != Msg.welcome) {
    throw const FormatException('Unexpected reply from the host');
  }
  final json = welcome.json();
  final history = json['history'];
  return Welcome(
    room: json['room'] as String? ?? '',
    host: json['host'] as String? ?? '',
    roomId: roomId,
    you: json['you'] as String? ?? '',
    locked: locked,
    status: json['status'] as String?,
    picture: json['picture'] is Map<String, dynamic>
        ? json['picture'] as Map<String, dynamic>
        : null,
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
    List<int>? expectedKey,
    String? expectedId,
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
        expectedKey: expectedKey,
        expectedId: expectedId,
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
  // Not "broadcast": a plain StreamController keeps every event until its
  // one listener arrives. The host sends its video offer right after we
  // join, often before the viewer page is ready to listen; a broadcast
  // stream would drop it and the video would never start.
  final _signals = StreamController<(int, Map<String, dynamic>)>();

  /// Everything said in the room so far, oldest first: the history from
  /// the welcome plus everything received since. Read it once, then follow
  /// [items]; nothing can arrive in between, because Dart runs one piece of
  /// code at a time.
  late final List<ChatItem> log = [...welcome.history];

  /// Everyone in the room (host first), as last heard.
  List<String> currentPeople = const [];

  /// What the host says about the picture, for example that their phone
  /// locked (record 0009); null when there is nothing to say.
  late final status = ValueNotifier<String?>(welcome.status);

  /// The host's picture settings as sent (size, frame rate, priority;
  /// record 0012); null if the host has not said.
  late final picture = ValueNotifier<Map<String, dynamic>?>(welcome.picture);
  final _ended = Completer<String>();

  /// New chat messages, points and notices.
  Stream<ChatItem> get items => _items.stream;

  /// Everyone in the room (host first), whenever it changes.
  Stream<List<String>> get people => _people.stream;

  /// WebRTC signalling from the host: (message type, data). Only one
  /// listener is allowed, and it receives what arrived before it. A "record"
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
            final item = ChatItem.fromJson(packet.json());
            log.add(item);
            _items.add(item);
          case Msg.people:
            final people = packet.json()['people'];
            if (people is List) {
              currentPeople = people.whereType<String>().toList();
              _people.add(currentPeople);
            }
          case Msg.offer || Msg.answer || Msg.candidate:
            _signals.add((packet.type, packet.json()));
          case Msg.status:
            final text = packet.json()['text'];
            status.value = text is String && text.isNotEmpty ? text : null;
          case Msg.picture:
            picture.value = packet.json();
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
    // Not awaited: a plain StreamController's close() only completes once
    // a listener has seen the end, and there may never be one.
    unawaited(_signals.close());
  }
}
