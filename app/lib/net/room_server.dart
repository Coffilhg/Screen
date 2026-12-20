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

// The host's side of a room (record 0005): accepts viewers, checks the
// password, relays chat and points, and passes WebRTC signalling between
// the host and each viewer.
//
// Nothing (no chat, no list of people, no signalling) reaches a viewer
// before it has passed the password check.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import 'chat_item.dart';
import 'connection.dart';
import 'room_crypto.dart';

/// A WebRTC signalling message between the host and one viewer.
class RoomSignal {
  const RoomSignal(this.viewerId, this.type, this.data);

  final String viewerId;

  /// [Msg.offer], [Msg.answer] or [Msg.candidate].
  final int type;
  final Map<String, dynamic> data;
}

/// Someone in the room, as the host sees them.
class RoomViewer {
  const RoomViewer(this.id, this.name);
  final String id;
  final String name;
}

class RoomServer {
  RoomServer._(
    this._serverSocket, {
    required this.roomName,
    required this.hostName,
    // `this._salt` stores the argument straight into the private field;
    // callers still write it without the underscore, as `salt:`.
    required this._keyPair,
    required this.publicKey,
    required this.id,
    required this._salt,
    required this._passwordKey,
    required this._iterations,
    required this._wrongPasswordDelay,
    required this._clock,
  });

  /// Opens a room. A `static Future` instead of a constructor, because
  /// opening the network port and deriving the password key take time and
  /// constructors cannot wait.
  ///
  /// [port] 0 lets the system pick a free port. If [port] is taken, another
  /// free one is used. The parameters after [password] exist for tests.
  static Future<RoomServer> open({
    required String roomName,
    required String hostName,
    String? password,
    int port = defaultPort,
    int iterations = RoomCrypto.pbkdf2Iterations,
    Duration wrongPasswordDelay = const Duration(milliseconds: 800),
    DateTime Function()? clock,
  }) async {
    final keyPair = await RoomCrypto.newKeyPair();
    final publicKey = await RoomCrypto.publicKeyOf(keyPair);
    final id = await RoomCrypto.roomId(publicKey);
    final salt = RoomCrypto.random(16);
    final passwordKey = (password == null || password.isEmpty)
        ? null
        : await RoomCrypto.passwordKey(password, salt, iterations: iterations);
    ServerSocket socket;
    try {
      socket = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    } on SocketException {
      socket = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
    final server = RoomServer._(
      socket,
      roomName: roomName,
      hostName: hostName,
      keyPair: keyPair,
      publicKey: publicKey,
      id: id,
      salt: salt,
      passwordKey: passwordKey,
      iterations: iterations,
      wrongPasswordDelay: wrongPasswordDelay,
      clock: clock ?? DateTime.now,
    );
    socket.listen(server._serve);
    return server;
  }

  static const defaultPort = 47821;
  static const maxWrongPasswords = 5;
  static const lockout = Duration(minutes: 1);
  static const handshakeTimeout = Duration(seconds: 20);
  static const historyLength = 100;
  static const maxChatLength = 500;
  static const maxPointLength = 200;
  static const maxNameLength = 32;

  final String roomName;
  final String hostName;
  final ServerSocket _serverSocket;
  final SimpleKeyPair _keyPair;

  /// The room's public key, announced on the network.
  final List<int> publicKey;

  /// The room's ID, derived from [publicKey] (record 0006). Shown next to
  /// the room's name so people can check they joined the right room.
  final String id;

  final List<int> _salt;
  final List<int>? _passwordKey;
  final int _iterations;
  final Duration _wrongPasswordDelay;
  final DateTime Function() _clock;

  final _viewers = <String, _Viewer>{};

  /// What viewers are told about the picture right now, for example that
  /// the host's phone locked (record 0009); null when all is well.
  String? _status;

  /// The host's picture settings (size, frame rate, priority), shown to
  /// viewers (record 0012); null until the host sets them.
  Map<String, Object?>? _picture;
  final _history = <ChatItem>[];
  final _failures = <String, _Failures>{}; // by network address
  bool _open = true;

  // "Broadcast" stream controllers allow any number of listeners. Events
  // sent while nobody listens are dropped.
  final _items = StreamController<ChatItem>.broadcast();
  final _people = StreamController<List<RoomViewer>>.broadcast();
  final _signals = StreamController<RoomSignal>.broadcast();
  final _joined = StreamController<RoomViewer>.broadcast();
  final _left = StreamController<RoomViewer>.broadcast();

  /// Every chat message, point and notice, including the host's own.
  Stream<ChatItem> get items => _items.stream;

  /// The viewers in the room, whenever someone joins or leaves.
  Stream<List<RoomViewer>> get people => _people.stream;

  /// WebRTC signalling sent by viewers to the host.
  Stream<RoomSignal> get signals => _signals.stream;

  /// A viewer passed the handshake: time to send them a WebRTC offer.
  Stream<RoomViewer> get joined => _joined.stream;

  /// A viewer left or was lost: close their WebRTC connection.
  Stream<RoomViewer> get left => _left.stream;

  /// Recent chat, oldest first (also what new viewers receive).
  List<ChatItem> get history => List.unmodifiable(_history);

  /// The viewers in the room right now.
  List<RoomViewer> get viewers => [
    for (final viewer in _viewers.values) viewer.info,
  ];

  bool get locked => _passwordKey != null;
  int get port => _serverSocket.port;
  int get viewerCount => _viewers.length;
  String get _hostLabel => '$hostName (host)';

  /// What the room tells the network about itself so it can be found.
  /// Contains nothing secret.
  Map<String, Object?> announcement() => {
    'magic': Msg.magic,
    'key': base64Encode(publicKey),
    'name': roomName,
    'host': hostName,
    'port': port,
    'locked': locked,
    'viewers': viewerCount,
    // How to join the host's Wi-Fi Direct group, while it is on (record
    // 0013): the same as its advert over Wi-Fi Direct, so a phone on this
    // network can take the direct path even if that advert does not reach
    // it.
    'direct': ?directGroup,
  };

  /// The host's Wi-Fi Direct group, as {"g": name, "s": passphrase}, or
  /// null when it is off (record 0013).
  Map<String, String>? directGroup;

  /// Posts a chat message from the host.
  void sendHostChat(String text, {bool quick = false}) {
    final trimmed = _limit(text.trim(), maxChatLength);
    if (trimmed.isEmpty) return;
    _publish(
      ChatItem(
        id: _newId(),
        kind: ChatKind.chat,
        from: _hostLabel,
        text: trimmed,
        time: _clock(),
        quick: quick,
      ),
    );
  }

  /// Tells every viewer something about the picture (null: nothing to
  /// say any more). Viewers who join later are told too.
  void setStatus(String? text) {
    if (text == _status) return;
    _status = text;
    for (final viewer in _viewers.values) {
      viewer.connection.sendJson(Msg.status, {'text': text}).ignore();
    }
  }

  String? get status => _status;

  /// Tells every viewer the host's picture settings. Viewers who join
  /// later are told too.
  void setPicture(Map<String, Object?> settings) {
    _picture = settings;
    for (final viewer in _viewers.values) {
      viewer.connection.sendJson(Msg.picture, settings).ignore();
    }
  }

  /// A viewer's name by their id, or null if they left.
  String? viewerName(String id) => _viewers[id]?.info.name;

  /// Sends WebRTC signalling to one viewer. Ignored if they already left.
  Future<void> sendSignal(
    String viewerId,
    int type,
    Map<String, Object?> data,
  ) {
    assert(type == Msg.offer || type == Msg.answer || type == Msg.candidate);
    final viewer = _viewers[viewerId];
    if (viewer == null) return Future.value();
    return viewer.connection.sendJson(type, data).catchError((Object _) {});
  }

  /// Closes the room: says goodbye to everyone and stops listening.
  Future<void> close() async {
    if (!_open) return;
    _open = false;
    await _serverSocket.close();
    final viewers = _viewers.values.toList();
    _viewers.clear();
    await Future.wait(
      viewers.map((viewer) async {
        await viewer.connection.send(Msg.bye).catchError((Object _) {});
        await viewer.connection.close();
      }),
    );
    for (final controller in [_items, _people, _signals, _joined, _left]) {
      await controller.close();
    }
  }

  // --- One connection, from handshake to goodbye --------------------------

  Future<void> _serve(Socket socket) async {
    final connection = Connection(socket);
    final address = socket.remoteAddress.address;
    _Viewer? viewer;
    try {
      if (!_open) return;
      if (_isLockedOut(address)) {
        await _deny(
          connection,
          'Too many wrong passwords. Try again in a minute.',
        );
        return;
      }

      final serverNonce = RoomCrypto.random(16);
      await connection.sendJson(Msg.hello, {
        'magic': Msg.magic,
        'room': roomName,
        'host': hostName,
        'locked': locked,
        'key': base64Encode(publicKey),
        'salt': base64Encode(_salt),
        'iterations': _iterations,
        'nonce': base64Encode(serverNonce),
      });

      // The viewer's one-time public key. From the two key pairs both sides
      // compute the same channel key; everything after this is encrypted.
      final keyMessage = await connection.receive().timeout(handshakeTimeout);
      if (keyMessage.type != Msg.key) return;
      final viewerKey = _decode(keyMessage.json()['key']);
      if (viewerKey == null) return;
      final channel = await RoomCrypto.channelKey(
        await RoomCrypto.sharedSecret(_keyPair, viewerKey),
        serverNonce,
        viewerKey,
        publicKey,
      );
      connection.cipher = SessionCipher(channel, server: true);

      final join = await connection.receive().timeout(handshakeTimeout);
      if (join.type != Msg.join) return;
      final request = join.json();
      final name = _cleanName(request['name']);

      SessionCipher? passwordCipher;
      final passwordKey = _passwordKey;
      if (passwordKey != null) {
        final clientNonce = _decode(request['nonce']);
        final proof = _decode(request['proof']);
        final valid =
            clientNonce != null &&
            clientNonce.length == 16 &&
            proof != null &&
            RoomCrypto.sameBytes(
              proof,
              await RoomCrypto.joinProof(
                passwordKey,
                serverNonce,
                clientNonce,
                channel,
              ),
            );
        if (!valid) {
          _recordFailure(address);
          // Slows down guessing even before the lockout starts.
          await Future<void>.delayed(_wrongPasswordDelay);
          await _deny(connection, 'Wrong password');
          return;
        }
        passwordCipher = SessionCipher(
          await RoomCrypto.sessionKey(passwordKey, channel, clientNonce),
          server: true,
        );
      }
      _failures.remove(address);
      if (!_open) return;

      await connection.send(Msg.accepted);
      // In password rooms the key changes to one that also depends on the
      // password. The viewer can only read WELCOME if it derived the same
      // key, which proves to the viewer that this host knows the password.
      if (passwordCipher != null) connection.cipher = passwordCipher;
      final self = _Viewer(_newId(), name, connection);
      // The welcome (with the history and status as they are now) is queued
      // and the viewer joins the list in the same step, with nothing in
      // between: whatever is said from here on is queued after the
      // welcome, and nothing said meanwhile can be missed. (Joining the
      // list only after the welcome had gone out lost such messages.)
      final welcomed = connection.sendJson(Msg.welcome, {
        'room': roomName,
        'host': hostName,
        'you': self.id,
        'status': _status,
        'picture': _picture,
        'history': [for (final item in _history) item.toJson()],
      });
      viewer = self;
      _viewers[self.id] = self;
      await welcomed;
      connection.startKeepAlive();
      _notice('$name joined');
      _publishPeople();
      _joined.add(self.info);

      while (true) {
        final packet = await connection.receive();
        switch (packet.type) {
          case Msg.chat:
            _onChat(self, packet.json());
          case Msg.point:
            _onPoint(self, packet.json());
          case Msg.offer || Msg.answer || Msg.candidate:
            _signals.add(RoomSignal(self.id, packet.type, packet.json()));
          case Msg.bye:
            return;
          default:
            break; // PING, and types from newer versions
        }
      }
    } catch (_) {
      // Any error (lost network, timeout, bad data, failed decryption)
      // ends this one connection; the room carries on.
    } finally {
      await connection.close();
      if (viewer != null && _viewers.remove(viewer.id) != null && _open) {
        _notice('${viewer.name} left');
        _publishPeople();
        _left.add(viewer.info);
      }
    }
  }

  void _onChat(_Viewer viewer, Map<String, dynamic> message) {
    final text = _limit(_string(message['text']).trim(), maxChatLength);
    if (text.isEmpty) return;
    _publish(
      ChatItem(
        id: _clientId(message['cid']),
        kind: ChatKind.chat,
        from: viewer.name,
        text: text,
        time: _clock(),
        quick: message['quick'] == true,
      ),
    );
  }

  void _onPoint(_Viewer viewer, Map<String, dynamic> message) {
    final x = message['x'], y = message['y'];
    if (x is! num || y is! num) return;
    if (x < 0 || x > 1 || y < 0 || y > 1) return;
    _publish(
      ChatItem(
        id: _clientId(message['cid']),
        kind: ChatKind.point,
        from: viewer.name,
        text: _limit(_string(message['text']).trim(), maxPointLength),
        time: _clock(),
        x: x.toDouble(),
        y: y.toDouble(),
      ),
    );
  }

  // --- Helpers -------------------------------------------------------------

  void _publish(ChatItem item) {
    _history.add(item);
    if (_history.length > historyLength) _history.removeAt(0);
    if (_open) _items.add(item);
    final json = item.toJson();
    for (final viewer in _viewers.values) {
      viewer.connection.sendJson(Msg.item, json).ignore();
    }
  }

  void _notice(String text) => _publish(
    ChatItem(
      id: _newId(),
      kind: ChatKind.notice,
      from: '',
      text: text,
      time: _clock(),
    ),
  );

  void _publishPeople() {
    final viewers = [for (final viewer in _viewers.values) viewer.info];
    if (_open) _people.add(viewers);
    final names = [_hostLabel, for (final viewer in viewers) viewer.name];
    for (final viewer in _viewers.values) {
      viewer.connection.sendJson(Msg.people, {'people': names}).ignore();
    }
  }

  Future<void> _deny(Connection connection, String reason) =>
      connection.sendJson(Msg.denied, {'reason': reason});

  bool _isLockedOut(String address) {
    final failures = _failures[address];
    return failures != null &&
        failures.count >= maxWrongPasswords &&
        failures.until.isAfter(_clock());
  }

  void _recordFailure(String address) {
    final previous = _failures[address];
    final now = _clock();
    final count = (previous == null || previous.until.isBefore(now))
        ? 1
        : previous.count + 1;
    _failures[address] = _Failures(count, now.add(lockout));
  }

  static String _cleanName(Object? value) {
    final name = _limit(
      _string(value).replaceAll(RegExp(r'\s+'), ' ').trim(),
      maxNameLength,
    );
    return name.isEmpty ? 'Viewer' : name;
  }

  /// Keeps an id chosen by the viewer only if it is short and plain, so it
  /// cannot be used to smuggle anything into other viewers' screens.
  static String _clientId(Object? value) {
    final id = _string(value);
    return RegExp(r'^[A-Za-z0-9-]{1,40}$').hasMatch(id) ? id : _newId();
  }

  static List<int>? _decode(Object? value) {
    if (value is! String) return null;
    try {
      return base64Decode(value);
    } on FormatException {
      return null;
    }
  }

  static String _string(Object? value) => value is String ? value : '';

  /// Cuts text to at most [max] characters without splitting an emoji or
  /// other character made of two UTF-16 code units.
  static String _limit(String text, int max) {
    final runes = text.runes;
    return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
  }

  static String _newId() {
    final bytes = RoomCrypto.random(6);
    return [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')]
        .join();
  }
}

class _Viewer {
  _Viewer(this.id, this.name, this.connection);
  final String id;
  final String name;
  final Connection connection;
  RoomViewer get info => RoomViewer(id, name);
}

class _Failures {
  const _Failures(this.count, this.until);
  final int count;
  final DateTime until;
}
