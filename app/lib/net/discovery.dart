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

// Finding rooms on the local network (records 0005 and 0006).
//
// A host shouts a small announcement once a second as a UDP "broadcast":
// one packet that every device on the network receives. Viewers listen and
// keep a list. Announcements carry nothing secret, and nothing in them is
// trusted: the room's ID is computed here from the announced key.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'connection.dart';
import 'room_crypto.dart';

/// The UDP port announcements are sent to.
const discoveryPort = 47820;

/// A room seen on the network.
class FoundRoom {
  const FoundRoom({
    required this.key,
    required this.id,
    required this.name,
    required this.host,
    required this.address,
    required this.port,
    required this.locked,
    required this.viewers,
    required this.seen,
    this.sameName = false,
  });

  /// The room's public key; joining checks the room still has it.
  final Uint8List key;

  /// The ID computed from [key] (capital letters, no dash).
  final String id;
  final String name;
  final String host;
  final String address;
  final int port;
  final bool locked;
  final int viewers;
  final DateTime seen;

  /// Another room on the network uses the same name: one of them may be a
  /// fake. The list tells people to check the ID with the host.
  final bool sameName;

  FoundRoom _with({required bool sameName}) => FoundRoom(
    key: key,
    id: id,
    name: name,
    host: host,
    address: address,
    port: port,
    locked: locked,
    viewers: viewers,
    seen: seen,
    sameName: sameName,
  );
}

/// Room names are compared without regard to case or surrounding spaces,
/// so "Living room" and "living room " count as the same name.
String nameKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Tells the network about a room, once a second, until stopped.
class RoomAnnouncer {
  RoomAnnouncer._(this._socket, this._announcement, this._targets);

  /// [announcement] is read again for every packet, so changes such as the
  /// number of viewers show up in other devices' lists.
  static Future<RoomAnnouncer> start(
    Map<String, Object?> Function() announcement, {
    int port = discoveryPort,
    List<InternetAddress>? targets,
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final announcer = RoomAnnouncer._(
      socket,
      announcement,
      targets ?? await _broadcastTargets(),
    );
    announcer._timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => announcer._send(port),
    );
    announcer._send(port);
    return announcer;
  }

  final RawDatagramSocket _socket;
  final Map<String, Object?> Function() _announcement;
  final List<InternetAddress> _targets;
  Timer? _timer;

  void _send(int port) {
    final data = utf8.encode(jsonEncode(_announcement()));
    for (final target in _targets) {
      try {
        _socket.send(data, target, port);
      } on SocketException {
        // One unreachable network (for example a disconnected adapter)
        // must not stop the others.
      }
    }
  }

  void stop() {
    _timer?.cancel();
    _socket.close();
  }

  /// Where to send announcements: the "everyone" address, plus a guess at
  /// each local network's own broadcast address. Some systems only send
  /// 255.255.255.255 out of one network adapter, so the guesses help
  /// computers with several. Dart does not tell us the network's size, so
  /// the common home size (the last number varies, /24) is assumed.
  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.isLoopback || address.isLinkLocal) continue;
          final parts = address.address.split('.');
          targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    } on SocketException {
      // Only the "everyone" address then.
    }
    return [for (final target in targets) InternetAddress(target)];
  }
}

/// Listens for announcements and keeps the list of rooms.
class RoomBrowser {
  RoomBrowser._(this._socket) {
    _socket.listen((event) {
      if (event == RawSocketEvent.read) _read();
    });
    _expiry = Timer.periodic(const Duration(seconds: 1), (_) => _expire());
  }

  /// Starts listening. Throws [SocketException] if the port cannot be
  /// opened (for example when the system's firewall refuses).
  static Future<RoomBrowser> start({int port = discoveryPort}) async {
    // `reuseAddress` lets a second copy of the app on the same computer
    // listen too.
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    return RoomBrowser._(socket);
  }

  /// A room that stopped announcing for this long is dropped.
  static const forgetAfter = Duration(seconds: 4);

  final RawDatagramSocket _socket;
  Timer? _expiry;
  final _rooms = <String, FoundRoom>{}; // by key, base64
  final _ids = <String, Future<String>>{}; // computed once per key
  final _changes = StreamController<List<FoundRoom>>.broadcast();

  /// The port listened on.
  int get port => _socket.port;

  /// The current list, sorted by name, whenever it changes.
  Stream<List<FoundRoom>> get rooms => _changes.stream;

  /// The list right now.
  List<FoundRoom> get current => _sorted();

  void _read() {
    final datagram = _socket.receive();
    if (datagram == null) return;
    _handle(datagram.data, datagram.address.address);
  }

  Future<void> _handle(List<int> data, String address) async {
    final Map<String, dynamic> json;
    try {
      final value = jsonDecode(utf8.decode(data));
      if (value is! Map<String, dynamic>) return;
      json = value;
    } on FormatException {
      return; // not ours, or damaged
    }
    if (json['magic'] != Msg.magic) return;
    final keyText = json['key'], port = json['port'];
    if (keyText is! String || port is! int || port < 1 || port > 65535) return;
    final Uint8List key;
    try {
      key = base64Decode(keyText);
    } on FormatException {
      return;
    }
    if (key.length != 32) return;

    // The slow ID hash runs once per key; `putIfAbsent` stores the Future
    // so announcements arriving meanwhile wait for the same computation.
    final id = await _ids.putIfAbsent(keyText, () => RoomCrypto.roomId(key));
    if (_changes.isClosed) return;
    _rooms[keyText] = FoundRoom(
      key: key,
      id: id,
      name: _text(json['name'], 48),
      host: _text(json['host'], 32),
      address: address,
      port: port,
      locked: json['locked'] == true,
      viewers: json['viewers'] is int ? json['viewers'] as int : 0,
      seen: DateTime.now(),
    );
    _changes.add(_sorted());
  }

  void _expire() {
    final now = DateTime.now();
    final before = _rooms.length;
    _rooms.removeWhere((_, room) => now.difference(room.seen) > forgetAfter);
    if (_rooms.length != before && !_changes.isClosed) {
      _changes.add(_sorted());
    }
  }

  List<FoundRoom> _sorted() {
    final counts = <String, int>{};
    for (final room in _rooms.values) {
      counts.update(nameKey(room.name), (n) => n + 1, ifAbsent: () => 1);
    }
    final list = [
      for (final room in _rooms.values)
        room._with(sameName: counts[nameKey(room.name)]! > 1),
    ];
    list.sort((a, b) {
      final byName = nameKey(a.name).compareTo(nameKey(b.name));
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return list;
  }

  /// Whether a room called [name] is on the network, other than the one
  /// with [ownKey]. Waits [listen] first so that rooms announce themselves.
  Future<bool> nameInUse(
    String name, {
    List<int>? ownKey,
    Duration listen = const Duration(milliseconds: 2500),
  }) async {
    await Future<void>.delayed(listen);
    return _rooms.values.any(
      (room) =>
          nameKey(room.name) == nameKey(name) &&
          (ownKey == null || !RoomCrypto.sameBytes(room.key, ownKey)),
    );
  }

  void stop() {
    _expiry?.cancel();
    _socket.close();
    _changes.close();
  }

  static String _text(Object? value, int max) {
    final text = value is String ? value.trim() : '';
    final runes = text.runes;
    return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
  }
}
