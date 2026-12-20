/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// Finding rooms (records 0005 and 0006), with announcements sent to this
// machine only, on a free port, so the test never touches the real network.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:screen/net/discovery.dart';
import 'package:screen/net/room_crypto.dart';
import 'package:screen/net/room_server.dart';
import 'package:screen/platform/direct_link.dart';

void main() {
  final cleanups = <void Function()>[];
  tearDown(() {
    for (final cleanup in cleanups.reversed) {
      cleanup();
    }
    cleanups.clear();
  });

  // Questions go to this machine only; port 9 is the standard "discard"
  // port, so nobody answers unless a test says otherwise.
  Future<RoomBrowser> browser({int askPort = 9}) async {
    final browser = await RoomBrowser.start(
      port: 0,
      askPort: askPort,
      askTargets: [InternetAddress.loopbackIPv4],
    );
    cleanups.add(browser.stop);
    return browser;
  }

  Future<RoomServer> room(String name) async {
    final server = await RoomServer.open(
      roomName: name,
      hostName: 'Host',
      port: 0,
    );
    cleanups.add(() => server.close());
    return server;
  }

  Future<void> announce(RoomServer server, RoomBrowser browser) async {
    final announcer = await RoomAnnouncer.start(
      server.announcement,
      port: browser.port,
      askPort: 0,
      targets: [InternetAddress.loopbackIPv4],
    );
    cleanups.add(announcer.stop);
  }

  test('a room appears with the ID computed from its key', () async {
    final list = await browser();
    final server = await room('Living room');
    final found = list.rooms
        .firstWhere((rooms) => rooms.isNotEmpty)
        .timeout(const Duration(seconds: 10));
    await announce(server, list);
    final rooms = await found;
    expect(rooms.single.name, 'Living room');
    expect(rooms.single.id, server.id);
    expect(rooms.single.port, server.port);
    expect(rooms.single.sameName, isFalse);
  });

  test('an announcement claiming another ID is not believed', () async {
    final list = await browser();
    final server = await room('Kitchen');
    final found = list.rooms
        .firstWhere((rooms) => rooms.isNotEmpty)
        .timeout(const Duration(seconds: 10));
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    cleanups.add(socket.close);
    final forged = {...server.announcement(), 'id': 'AAAAAAAA'};
    socket.send(
      utf8.encode(jsonEncode(forged)),
      InternetAddress.loopbackIPv4,
      list.port,
    );
    expect((await found).single.id, server.id);
  });

  test('two rooms with one name are both shown and flagged', () async {
    final list = await browser();
    final first = await room('Office');
    final second = await room(' office ');
    final both = list.rooms
        .firstWhere((rooms) => rooms.length == 2)
        .timeout(const Duration(seconds: 15));
    await announce(first, list);
    await announce(second, list);
    final rooms = await both;
    expect(rooms.every((room) => room.sameName), isTrue);
    expect(rooms.map((room) => room.id).toSet(), {first.id, second.id});
    expect(await list.nameInUse('OFFICE', listen: Duration.zero), isTrue);
    expect(await list.nameInUse('Garden', listen: Duration.zero), isFalse);
  });

  test('a room does not count as taking its own name', () async {
    final list = await browser();
    final server = await room('Studio');
    final found = list.rooms
        .firstWhere((rooms) => rooms.isNotEmpty)
        .timeout(const Duration(seconds: 10));
    await announce(server, list);
    await found;
    expect(
      await list.nameInUse(
        'studio',
        ownKey: server.publicKey,
        listen: Duration.zero,
      ),
      isFalse,
    );
  });

  test('a room that is never broadcast is found by asking', () async {
    // Some routers drop a device's broadcasts. The room here broadcasts to
    // nobody, so the list can only find it by asking and being answered.
    final server = await room('Attic');
    final announcer = await RoomAnnouncer.start(
      server.announcement,
      askPort: 0,
      targets: const [],
    );
    cleanups.add(announcer.stop);
    final list = await browser(askPort: announcer.askPort!);
    final rooms = await list.rooms
        .firstWhere((rooms) => rooms.isNotEmpty)
        .timeout(const Duration(seconds: 10));
    expect(rooms.single.name, 'Attic');
    expect(rooms.single.id, server.id);
  });

  test('IDs are long enough to type and read out', () {
    expect(RoomCrypto.formatId('ABCDEFGH'), 'ABCD-EFGH');
    expect(RoomCrypto.parseId('abcd efgh'), 'ABCDEFGH');
  });

  test('a direct advert is read, and a broken one ignored', () {
    final key = base64Encode(List.filled(32, 7));
    final advert = DirectAdvert.parse({
      'n': 'Living room',
      'h': 'Sam',
      'k': key,
      'p': '47821',
      'l': '1',
      'g': 'DIRECT-ab-Screen',
      's': 'secret-passphrase',
    });
    expect(advert, isNotNull);
    expect(advert!.name, 'Living room');
    expect(advert.locked, isTrue);
    expect(advert.port, 47821);
    expect(advert.group.network, 'DIRECT-ab-Screen');
    // No group to join, a short key, a bad port: not usable.
    expect(DirectAdvert.parse({'k': key, 'p': '47821'}), isNull);
    expect(
      DirectAdvert.parse({
        'k': base64Encode([1, 2, 3]),
        'p': '47821',
        'g': 'DIRECT-ab-Screen',
        's': 'x',
      }),
      isNull,
    );
    expect(
      DirectAdvert.parse({
        'k': key,
        'p': '99999',
        'g': 'DIRECT-ab-Screen',
        's': 'x',
      }),
      isNull,
    );
  });

  test('searching again forgets the list and asks at once', () async {
    final browser = await RoomBrowser.start(
      port: 0,
      askPort: 9, // nothing answers there
      askTargets: [InternetAddress.loopbackIPv4],
    );
    addTearDown(browser.stop);
    final lists = <List<FoundRoom>>[];
    final subscription = browser.rooms.listen(lists.add);
    addTearDown(subscription.cancel);
    await browser.rescan();
    await Future<void>.delayed(Duration.zero);
    expect(lists, [isEmpty]);
  });
}
