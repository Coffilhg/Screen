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

// Finding rooms on the local network (records 0005, 0006 and 0007).
//
// Two ways at once, because some Wi-Fi routers pass broadcasts in one
// direction only:
// - A host shouts a small announcement once a second as a UDP "broadcast":
//   one packet that every device on the network receives.
// - A viewer broadcasts a short question ("any rooms here?") every two
//   seconds, and every host answers it directly, to that viewer only.
// - Every four seconds the viewer also puts the question directly to each
//   address of its local network, for routers that drop broadcasts from
//   some devices altogether (record 0007).
// Announcements carry nothing secret, and nothing in them is trusted: the
// room's ID is computed here from the announced key.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../platform/direct_link.dart' show DirectGroup;
import 'connection.dart';
import 'room_crypto.dart';

/// The UDP port announcements are sent to.
const discoveryPort = 47820;

/// The UDP port hosts listen on for "any rooms here?" questions.
const discoveryAskPort = 47822;

/// The question a viewer broadcasts. Hosts answer with their announcement.
Map<String, Object?> _question() => {'magic': Msg.magic, 'ask': true};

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
    this.direct,
    this.directOffer,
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

  /// Set for a room found nearby over Wi-Fi Direct (record 0013): how to
  /// join its group. Its [address] is then only known after joining.
  final DirectGroup? direct;

  /// A room found on the network whose host also offers a direct
  /// connection: the home page then lists it a second time, as Direct.
  final DirectGroup? directOffer;

  /// This room joined through its direct group instead.
  FoundRoom asDirect(DirectGroup group) => FoundRoom(
    key: key,
    id: id,
    name: name,
    host: host,
    address: '',
    port: port,
    locked: locked,
    viewers: viewers,
    seen: seen,
    sameName: sameName,
    direct: group,
  );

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
    direct: direct,
    directOffer: directOffer,
  );
}

/// Room names are compared without regard to case or surrounding spaces,
/// so "Living room" and "living room " count as the same name.
String nameKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Tells the network about a room, once a second, until stopped, and
/// answers viewers who ask.
class RoomAnnouncer {
  RoomAnnouncer._(
    this._socket,
    this._questions,
    this._announcement,
    this._targets,
  );

  /// [announcement] is read again for every packet, so changes such as the
  /// number of viewers show up in other devices' lists. The other
  /// parameters exist for tests.
  static Future<RoomAnnouncer> start(
    Map<String, Object?> Function() announcement, {
    int port = discoveryPort,
    int askPort = discoveryAskPort,
    List<InternetAddress>? targets,
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    RawDatagramSocket? questions;
    try {
      questions = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        askPort,
        reuseAddress: true,
      );
    } on SocketException {
      // Without it the room is still announced; only questions go unheard.
    }
    final announcer = RoomAnnouncer._(
      socket,
      questions,
      announcement,
      targets ?? await broadcastTargets(),
    );
    questions?.listen((event) {
      if (event == RawSocketEvent.read) announcer._answer();
    });
    announcer._timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => announcer._send(port),
    );
    announcer._send(port);
    return announcer;
  }

  final RawDatagramSocket _socket;
  final RawDatagramSocket? _questions;
  final Map<String, Object?> Function() _announcement;
  final List<InternetAddress> _targets;
  Timer? _timer;

  /// The port questions are heard on, or null if it could not be opened.
  int? get askPort => _questions?.port;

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

  /// Answers one question, straight back to the device that asked.
  void _answer() {
    final datagram = _questions?.receive();
    if (datagram == null) return;
    try {
      final json = jsonDecode(utf8.decode(datagram.data));
      if (json is! Map || json['magic'] != Msg.magic || json['ask'] != true) {
        return;
      }
      _socket.send(
        utf8.encode(jsonEncode(_announcement())),
        datagram.address,
        datagram.port,
      );
    } on FormatException {
      // Not a question of ours.
    } on SocketException {
      // The asker is unreachable; it will ask again.
    }
  }

  void stop() {
    _timer?.cancel();
    _socket.close();
    _questions?.close();
  }
}

/// Every other address on this device's local networks, assuming the
/// common home size (/24: only the last number differs). Only private
/// address ranges; at most a few hundred addresses.
Future<List<InternetAddress>> _neighbours() async {
  final result = <InternetAddress>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        final parts = address.address.split('.').map(int.parse).toList();
        final private =
            parts[0] == 10 ||
            (parts[0] == 192 && parts[1] == 168) ||
            (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31);
        if (!private || address.isLoopback) continue;
        for (var last = 1; last <= 254; last++) {
          if (last == parts[3]) continue;
          result.add(
            InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.$last'),
          );
        }
        if (result.length > 1000) return result;
      }
    }
  } on SocketException {
    // No sweep then.
  }
  return result;
}

/// Where to broadcast: the "everyone" address, plus a guess at each local
/// network's own broadcast address. Some systems only send 255.255.255.255
/// out of one network adapter, so the guesses help computers with several.
/// Dart does not tell us the network's size, so the common home size (the
/// last number varies, /24) is assumed.
Future<List<InternetAddress>> broadcastTargets() async {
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

/// Listens for announcements and keeps the list of rooms.
class RoomBrowser {
  RoomBrowser._(
    this._socket,
    this._asker,
    this._askTargets,
    this._askPort, {
    // Stored straight into _sweep; callers write `sweep:`.
    this._sweep = const [],
    this._findNeighbours = false,
  }) {
    // Announcements arrive on the shared port, answers to our questions on
    // the asking socket's own port; both are read the same way.
    for (final socket in [_socket, _asker]) {
      socket.listen((event) {
        if (event == RawSocketEvent.read) _read(socket);
      });
    }
    _expiry = Timer.periodic(const Duration(seconds: 1), (_) => _expire());
    _asking = Timer.periodic(const Duration(seconds: 2), (_) => _ask());
    _ask();
  }

  /// Starts listening and asking. Throws [SocketException] if the port
  /// cannot be opened (for example when the system's firewall refuses).
  /// The parameters exist for tests.
  static Future<RoomBrowser> start({
    int port = discoveryPort,
    int askPort = discoveryAskPort,
    List<InternetAddress>? askTargets,
  }) async {
    // `reuseAddress` lets a second copy of the app on the same computer
    // listen too.
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    final asker = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    asker.broadcastEnabled = true;
    return RoomBrowser._(
      socket,
      asker,
      askTargets ?? await broadcastTargets(),
      askPort,
      sweep: askTargets == null ? await _neighbours() : const [],
      findNeighbours: askTargets == null,
    );
  }

  /// Searches again right now (the home page's reload button): forgets
  /// the list, looks at this device's networks again (it may have joined
  /// another one), and asks every room, broadcast and directly, at once.
  /// Rooms that are there answer within a moment.
  Future<void> rescan() async {
    _rooms.clear();
    if (!_changes.isClosed) _changes.add(const []);
    if (_findNeighbours) _sweep = await _neighbours();
    _asked = 0; // the next question also goes to every neighbour
    _ask();
  }

  /// A room that stopped announcing for this long is dropped.
  static const forgetAfter = Duration(seconds: 4);

  final RawDatagramSocket _socket;
  final RawDatagramSocket _asker;
  final List<InternetAddress> _askTargets;
  final int _askPort;

  /// Every other address of this device's local networks, asked directly.
  List<InternetAddress> _sweep;
  final bool _findNeighbours;
  int _asked = 0;
  Timer? _expiry;
  Timer? _asking;
  final _rooms = <String, FoundRoom>{}; // by key, base64
  final _ids = <String, Future<String>>{}; // computed once per key
  final _changes = StreamController<List<FoundRoom>>.broadcast();

  /// The port listened on.
  int get port => _socket.port;

  /// The current list, sorted by name, whenever it changes.
  Stream<List<FoundRoom>> get rooms => _changes.stream;

  /// The list right now.
  List<FoundRoom> get current => _sorted();

  void _ask() {
    final data = utf8.encode(jsonEncode(_question()));
    // Every second time (every four seconds), also each neighbour directly.
    final sweep = _asked.isEven;
    _asked++;
    final targets = sweep ? [..._askTargets, ..._sweep] : _askTargets;
    for (final target in targets) {
      try {
        _asker.send(data, target, _askPort);
      } on SocketException {
        // As for announcements: one bad network must not stop the others.
      }
    }
  }

  void _read(RawDatagramSocket socket) {
    final datagram = socket.receive();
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
      directOffer: _directGroup(json['direct']),
    );
    _changes.add(_sorted());
  }

  static DirectGroup? _directGroup(Object? value) {
    if (value is! Map) return null;
    final network = value['g'], passphrase = value['s'];
    if (network is! String || passphrase is! String) return null;
    if (!network.startsWith('DIRECT-') || passphrase.length < 8) return null;
    return DirectGroup(network, passphrase);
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
    _asking?.cancel();
    _socket.close();
    _asker.close();
    _changes.close();
  }

  static String _text(Object? value, int max) {
    final text = value is String ? value.trim() : '';
    final runes = text.runes;
    return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
  }
}
