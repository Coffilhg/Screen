/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The room channel (record 0005) over real sockets on this machine: joining,
// passwords, lockout, chat, points, signalling, and the encryption itself.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:screen/net/chat_item.dart';
import 'package:screen/net/connection.dart';
import 'package:screen/net/room_client.dart';
import 'package:screen/net/room_crypto.dart';
import 'package:screen/net/room_server.dart';

void main() {
  final servers = <RoomServer>[];
  final clients = <RoomClient>[];
  final connections = <Connection>[];

  tearDown(() async {
    for (final client in clients) {
      await client.leave();
    }
    for (final connection in connections) {
      await connection.close();
    }
    for (final server in servers) {
      await server.close();
    }
    clients.clear();
    connections.clear();
    servers.clear();
  });

  // Fewer PBKDF2 rounds and a short wrong-password pause keep tests fast;
  // the logic is the same.
  Future<RoomServer> openRoom({String? password}) async {
    final server = await RoomServer.open(
      roomName: 'Test room',
      hostName: 'Host',
      password: password,
      port: 0,
      iterations: RoomCrypto.minIterations,
      wrongPasswordDelay: const Duration(milliseconds: 10),
    );
    servers.add(server);
    return server;
  }

  Future<RoomClient> join(
    RoomServer server,
    String name, {
    String password = '',
  }) async {
    final client = await RoomClient.connect(
      '127.0.0.1',
      server.port,
      name: name,
      password: password,
    );
    clients.add(client);
    return client;
  }

  Future<Connection> rawConnection(RoomServer server) async {
    final connection = Connection(
      await Socket.connect('127.0.0.1', server.port),
    );
    connections.add(connection);
    return connection;
  }

  // Waits for the first event that matches, failing instead of hanging.
  Future<T> next<T>(Stream<T> stream, [bool Function(T)? test]) => stream
      .firstWhere(test ?? (_) => true)
      .timeout(const Duration(seconds: 5));

  test('an open room relays chat and points', () async {
    final server = await openRoom();
    expect(server.locked, isFalse);
    final alice = await join(server, 'Alice');
    expect(alice.welcome.room, 'Test room');
    expect(alice.welcome.locked, isFalse);

    final echoed = next(alice.items, (item) => item.kind == ChatKind.chat);
    await alice.sendChat('hello', id: 'abc');
    final chat = await echoed;
    expect(chat.text, 'hello');
    expect(chat.from, 'Alice');
    expect(chat.id, 'abc');

    final onHost = next(server.items, (item) => item.kind == ChatKind.point);
    final onViewer = next(alice.items, (item) => item.kind == ChatKind.point);
    await alice.sendPoint(0.25, 0.75, 'here');
    final point = await onHost;
    expect(point.x, 0.25);
    expect(point.y, 0.75);
    expect(point.text, 'here');
    expect((await onViewer).text, 'here');
  });

  test('a point outside the screen is dropped', () async {
    final server = await openRoom();
    final alice = await join(server, 'Alice');
    final seen = <ChatItem>[];
    final subscription = server.items.listen(seen.add);
    await alice.sendPoint(1.5, 0.5, 'outside');
    final echoed = next(alice.items, (item) => item.text == 'after');
    await alice.sendChat('after');
    await echoed;
    await subscription.cancel();
    expect(seen.where((item) => item.kind == ChatKind.point), isEmpty);
  });

  test('a password room turns away a wrong password', () async {
    final server = await openRoom(password: 's3cret');
    expect(server.locked, isTrue);
    await expectLater(
      join(server, 'Mallory', password: 'guess'),
      throwsA(
        isA<DeniedException>().having(
          (e) => e.reason,
          'reason',
          'Wrong password',
        ),
      ),
    );
    expect(server.viewerCount, 0);
  });

  test('a password room asks for a password before connecting', () async {
    final server = await openRoom(password: 's3cret');
    await expectLater(join(server, 'Alice'), throwsA(isA<DeniedException>()));
  });

  test('a client that skips the key exchange gets nothing', () async {
    final server = await openRoom(password: 's3cret');
    server.sendHostChat('secret plans');
    final connection = await rawConnection(server);
    expect((await connection.receive()).type, Msg.hello);
    await connection.sendJson(Msg.join, {'name': 'Eve'});
    await expectLater(connection.receive(), throwsA(isA<ConnectionClosed>()));
    expect(server.viewerCount, 0);
  });

  test('a client that skips the password proof gets only DENIED', () async {
    final server = await openRoom(password: 's3cret');
    server.sendHostChat('secret plans');
    final connection = await rawConnection(server);
    final hello = (await connection.receive()).json();
    // Do the key exchange properly, then "forget" the proof.
    final roomKey = base64Decode(hello['key'] as String);
    final ownKeys = await RoomCrypto.newKeyPair();
    final ownKey = await RoomCrypto.publicKeyOf(ownKeys);
    final channel = await RoomCrypto.channelKey(
      await RoomCrypto.sharedSecret(ownKeys, roomKey),
      base64Decode(hello['nonce'] as String),
      ownKey,
      roomKey,
    );
    await connection.sendJson(Msg.key, {'key': base64Encode(ownKey)});
    connection.cipher = SessionCipher(channel, server: false);
    await connection.sendJson(Msg.join, {'name': 'Eve'});
    expect((await connection.receive()).type, Msg.denied);
    // And then the host hangs up: no history, no people, nothing else.
    await expectLater(connection.receive(), throwsA(isA<ConnectionClosed>()));
    expect(server.viewerCount, 0);
  });

  test('the room ID comes from the room key', () async {
    final server = await openRoom();
    expect(server.id, matches(RegExp('^[A-Z]{${RoomCrypto.idLength}}\$')));
    expect(await RoomCrypto.roomId(server.publicKey), server.id);
    expect(
      RoomCrypto.parseId(' ${RoomCrypto.formatId(server.id)} '.toLowerCase()),
      server.id,
    );
    expect(RoomCrypto.parseId('ABC'), isNull);
    final other = await openRoom();
    expect(other.id, isNot(server.id));
  });

  test('joining checks the room key before sending anything', () async {
    final real = await openRoom(password: 's3cret');
    final fake = await openRoom(password: 'anything');
    final joins = <RoomViewer>[];
    final subscription = fake.joined.listen(joins.add);
    // Picked "real" from the list, but "fake" answers at the address.
    await expectLater(
      RoomClient.connect(
        '127.0.0.1',
        fake.port,
        name: 'Alice',
        password: 's3cret',
        expectedKey: real.publicKey,
      ),
      throwsA(isA<WrongRoomException>()),
    );
    await expectLater(
      RoomClient.connect(
        '127.0.0.1',
        fake.port,
        name: 'Alice',
        password: 's3cret',
        expectedId: real.id,
      ),
      throwsA(isA<WrongRoomException>()),
    );
    await subscription.cancel();
    expect(joins, isEmpty);

    final alice = await RoomClient.connect(
      '127.0.0.1',
      real.port,
      name: 'Alice',
      password: 's3cret',
      expectedId: real.id,
    );
    clients.add(alice);
    expect(alice.welcome.roomId, real.id);
  });

  test('someone listening on the network cannot read an open room', () async {
    final server = await openRoom();
    // A relay between viewer and host that records every byte, like a
    // device listening on the Wi-Fi would see them.
    final seen = BytesBuilder();
    final relay = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    relay.listen((viewerSide) async {
      final hostSide = await Socket.connect('127.0.0.1', server.port);
      viewerSide.listen((bytes) {
        seen.add(bytes);
        hostSide.add(bytes);
      }, onDone: hostSide.destroy);
      hostSide.listen((bytes) {
        seen.add(bytes);
        viewerSide.add(bytes);
      }, onDone: viewerSide.destroy);
    });
    final alice = await RoomClient.connect(
      '127.0.0.1',
      relay.port,
      name: 'Alice',
    );
    clients.add(alice);
    final echoed = next(alice.items, (item) => item.text == 'meet at noon');
    await alice.sendChat('meet at noon');
    await echoed;
    await relay.close();
    final wire = latin1.decode(seen.takeBytes());
    expect(wire, isNot(contains('meet at noon')));
    expect(wire, isNot(contains('Alice')));
  });

  test('an unusable all-zero key is refused', () async {
    final keys = await RoomCrypto.newKeyPair();
    await expectLater(
      RoomCrypto.sharedSecret(keys, List.filled(32, 0)),
      throwsA(isA<FormatException>()),
    );
  });

  test('the right password lets in, and everything is relayed', () async {
    final server = await openRoom(password: 's3cret');
    final joined = next(server.joined);
    final bob = await join(server, 'Bob', password: 's3cret');
    expect(bob.welcome.locked, isTrue);
    final viewer = await joined;
    expect(viewer.name, 'Bob');
    expect(viewer.id, bob.welcome.you);

    final chat = next(bob.items, (item) => item.text == 'hi bob');
    server.sendHostChat('hi bob');
    expect((await chat).from, 'Host (host)');

    // WebRTC signalling: host -> viewer and viewer -> host.
    final offer = next(bob.signals);
    await server.sendSignal(viewer.id, Msg.offer, {'sdp': 'v=0 offer'});
    final (type, data) = await offer;
    expect(type, Msg.offer);
    expect(data['sdp'], 'v=0 offer');

    final answer = next(server.signals);
    await bob.sendSignal(Msg.answer, {'sdp': 'v=0 answer'});
    final signal = await answer;
    expect(signal.viewerId, viewer.id);
    expect(signal.type, Msg.answer);
    expect(signal.data['sdp'], 'v=0 answer');
  });

  test('a viewer that starts listening late still gets the offer', () async {
    // The host offers video the moment someone joins. The viewer page
    // only starts listening once its video renderer is ready, which can be
    // later. The offer must wait for it instead of being lost.
    final server = await openRoom(password: 's3cret');
    server.joined.listen(
      (viewer) => server.sendSignal(viewer.id, Msg.offer, {'sdp': 'early'}),
    );
    final bob = await join(server, 'Bob', password: 's3cret');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final (type, data) = await next(bob.signals);
    expect(type, Msg.offer);
    expect(data['sdp'], 'early');
    // The chat from that moment is kept too.
    expect(bob.log.map((item) => item.text), contains('Bob joined'));
    expect(bob.currentPeople, contains('Bob'));
  });

  test('a notice about the picture reaches viewers, also late ones', () async {
    // Record 0009: "Paused: the host's phone locked".
    final server = await openRoom(password: 's3cret');
    final alice = await join(server, 'Alice', password: 's3cret');
    expect(alice.status.value, isNull);
    server.setStatus('Paused');
    await _until(() => alice.status.value == 'Paused');
    final bob = await join(server, 'Bob', password: 's3cret');
    expect(bob.status.value, 'Paused');
    server.setStatus(null);
    await _until(() => alice.status.value == null && bob.status.value == null);
  });

  test("the host's picture settings reach viewers, also late ones", () async {
    // Record 0012: viewers see the size and frame rate the host chose.
    final server = await openRoom(password: 's3cret');
    final alice = await join(server, 'Alice', password: 's3cret');
    expect(alice.picture.value, isNull);
    server.setPicture({'size': 720, 'fps': 'auto', 'priority': 'balanced'});
    await _until(() => alice.picture.value?['size'] == 720);
    final bob = await join(server, 'Bob', password: 's3cret');
    expect(bob.picture.value?['size'], 720);
  });

  test('history reaches a viewer who joins later', () async {
    final server = await openRoom(password: 's3cret');
    server.sendHostChat('before you came');
    final carol = await join(server, 'Carol', password: 's3cret');
    expect(
      carol.welcome.history.map((item) => item.text),
      contains('before you came'),
    );
  });

  test('too many wrong passwords lock the address out', () async {
    final server = await openRoom(password: 'right');
    for (var i = 0; i < RoomServer.maxWrongPasswords; i++) {
      await expectLater(
        join(server, 'M', password: 'wrong$i'),
        throwsA(isA<DeniedException>()),
      );
    }
    await expectLater(
      join(server, 'M', password: 'right'),
      throwsA(
        isA<DeniedException>().having(
          (e) => e.reason,
          'reason',
          startsWith('Too many'),
        ),
      ),
    );
  });

  test('leaving tells the host', () async {
    final server = await openRoom();
    final dave = await join(server, 'Dave');
    final left = next(server.left);
    await dave.leave();
    clients.remove(dave);
    expect((await left).name, 'Dave');
    expect(server.viewerCount, 0);
  });

  test('closing the room tells the viewers', () async {
    final server = await openRoom();
    final erin = await join(server, 'Erin');
    await server.close();
    servers.remove(server);
    expect(
      await erin.ended.timeout(const Duration(seconds: 5)),
      'The host closed the room',
    );
  });

  test('the cipher refuses tampered and replayed messages', () async {
    final key = RoomCrypto.random(32);
    final host = SessionCipher(key, server: true);
    final viewer = SessionCipher(key, server: false);

    final sealed = await host.seal([1, 2, 3]);
    expect(await viewer.open(sealed), [1, 2, 3]);
    // Replay: the viewer's counter has moved on, so the same bytes fail.
    await expectLater(viewer.open(sealed), throwsA(anything));

    final freshViewer = SessionCipher(key, server: false);
    final tampered = await host.seal([4, 5, 6]);
    tampered[0] ^= 1;
    await expectLater(freshViewer.open(tampered), throwsA(anything));

    // A message encrypted by the viewer cannot be passed off as the host's.
    final reflected = await viewer.seal([7]);
    await expectLater(
      SessionCipher(key, server: false).open(reflected),
      throwsA(anything),
    );
  });

  test('frames survive being split and merged by the network', () async {
    Uint8List frame(List<int> body) {
      final length = ByteData(4)..setUint32(0, body.length);
      return Uint8List.fromList([...length.buffer.asUint8List(), ...body]);
    }

    final bytes = [
      ...frame([1, 2, 3]),
      ...frame([4]),
      ...frame([5, 6]),
    ];
    // Deliver the bytes in awkward pieces: 1, 5, 2, then the rest.
    final pieces = [
      bytes.sublist(0, 1),
      bytes.sublist(1, 6),
      bytes.sublist(6, 8),
      bytes.sublist(8),
    ].map(Uint8List.fromList);
    final frames = await Stream.fromIterable(pieces)
        .transform(const FrameDecoder())
        .toList();
    expect(frames, [
      [1, 2, 3],
      [4],
      [5, 6],
    ]);
  });

  test('an oversized frame is refused', () async {
    final length = ByteData(4)..setUint32(0, Connection.maxMessage + 1);
    final stream = Stream.value(length.buffer.asUint8List())
        .transform(const FrameDecoder());
    await expectLater(stream.toList(), throwsA(isA<FormatException>()));
  });
}

/// Waits (up to five seconds) until [condition] holds.
Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
