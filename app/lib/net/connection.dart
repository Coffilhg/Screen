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

// The room channel's messages over one TCP connection (record 0005).
//
// TCP delivers a stream of bytes, not separate messages, so every message
// is "framed": `[4-byte length][body]`. The body is `[type][payload]`, and
// in password rooms it is AES-GCM encrypted once the viewer has joined.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';

import 'room_crypto.dart';

/// Message types. Each is one byte at the start of a message body.
abstract final class Msg {
  /// Sent in every HELLO and room announcement. A different value means a
  /// different (incompatible) version of the protocol.
  static const magic = 'screen/2';

  // Host -> viewer.
  static const hello = 1;
  static const accepted = 3;
  static const denied = 4;
  static const welcome = 5;
  static const item = 11; // a chat message, a point or a notice (ChatItem)
  static const people = 12;
  static const status = 13; // a notice about the picture, or none (record 0009)
  static const picture = 14; // the host's picture settings (record 0012)

  // Viewer -> host.
  static const key = 6; // the viewer's one-time public key (record 0006)
  static const join = 2;
  static const chat = 20;
  static const point = 21;

  // Both ways. The WebRTC signalling only ever goes between the host and
  // one viewer; viewers never see each other's.
  static const offer = 40;
  static const answer = 41;
  static const candidate = 42;
  static const ping = 30;
  static const bye = 31;
}

/// One received message.
class Packet {
  const Packet(this.type, this.payload);

  final int type;
  final Uint8List payload;

  /// The payload read as a JSON object. Throws [FormatException] if it is
  /// anything else, which ends the connection.
  Map<String, dynamic> json() {
    final value = jsonDecode(utf8.decode(payload));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object');
    }
    return value;
  }
}

/// The other side refused us, with a reason meant for the user.
class DeniedException implements Exception {
  const DeniedException(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// The connection ended (closed by either side, or the network was lost).
class ConnectionClosed implements Exception {
  const ConnectionClosed();
  @override
  String toString() => 'The connection was closed';
}

/// Splits the incoming byte stream back into message bodies.
///
/// A `StreamTransformer` turns one stream into another; `async*` with
/// `yield` makes a function that produces a stream, one value at a time.
class FrameDecoder extends StreamTransformerBase<Uint8List, Uint8List> {
  const FrameDecoder({this.maxLength = Connection.maxMessage});

  final int maxLength;

  @override
  Stream<Uint8List> bind(Stream<Uint8List> stream) async* {
    var pending = Uint8List(0);
    await for (final chunk in stream) {
      pending = pending.isEmpty
          ? chunk
          : (BytesBuilder(copy: false)
                  ..add(pending)
                  ..add(chunk))
                .takeBytes();
      while (pending.length >= 4) {
        final length = ByteData.sublistView(pending, 0, 4).getUint32(0);
        if (length < 1 || length > maxLength) {
          throw FormatException('Bad message length $length');
        }
        if (pending.length < 4 + length) break;
        yield Uint8List.sublistView(pending, 4, 4 + length);
        pending = Uint8List.sublistView(pending, 4 + length);
      }
    }
  }
}

/// One TCP connection speaking the room protocol.
class Connection {
  Connection(this._socket)
    : _frames = StreamQueue(_socket.transform(const FrameDecoder())) {
    // Messages are small and interactive (chat, signalling): send them at
    // once instead of letting TCP wait to fill a bigger packet.
    _socket.setOption(SocketOption.tcpNoDelay, true);
  }

  /// The largest message accepted. Room messages are small; this only
  /// stops a broken or hostile peer from making us buffer gigabytes.
  static const maxMessage = 1024 * 1024;

  final Socket _socket;
  final StreamQueue<Uint8List> _frames;
  Future<void> _sendChain = Future.value();
  Timer? _keepAlive;
  DateTime _lastReceived = DateTime.now();
  DateTime _lastSent = DateTime.now();
  bool _closed = false;

  /// Set once the handshake has agreed a key; from then on every message is
  /// encrypted. Stays null in open rooms.
  SessionCipher? cipher;

  /// The other side's network address.
  InternetAddress get remoteAddress => _socket.remoteAddress;

  /// Sends one message.
  ///
  /// Sends are chained one after the other: encryption is asynchronous, and
  /// without the chain two sends started together could reach the network
  /// in a different order than their counters, which the other side would
  /// reject as tampering.
  Future<void> send(int type, [List<int> payload = const []]) {
    final sent = _sendChain.then((_) async {
      if (_closed) throw const ConnectionClosed();
      final body = Uint8List(payload.length + 1)
        ..[0] = type
        ..setRange(1, payload.length + 1, payload);
      final wire = await cipher?.seal(body) ?? body;
      final length = ByteData(4)..setUint32(0, wire.length);
      _socket
        ..add(length.buffer.asUint8List())
        ..add(wire);
      await _socket.flush();
      _lastSent = DateTime.now();
    });
    // The chain itself must survive a failed send, or every later send
    // would fail too; the caller still sees the error through `sent`.
    _sendChain = sent.catchError((Object _) {});
    return sent;
  }

  /// Sends a JSON object as the payload.
  Future<void> sendJson(int type, Map<String, Object?> json) =>
      send(type, utf8.encode(jsonEncode(json)));

  /// Waits for the next message. Call it from one place at a time.
  Future<Packet> receive() async {
    final Uint8List wire;
    try {
      if (!await _frames.hasNext) throw const ConnectionClosed();
      wire = await _frames.next;
    } on SocketException {
      throw const ConnectionClosed();
    }
    _lastReceived = DateTime.now();
    final body = await cipher?.open(wire) ?? wire;
    if (body.isEmpty) throw const FormatException('Empty message');
    return Packet(body[0], Uint8List.sublistView(body, 1));
  }

  /// Keeps an idle connection alive and notices a dead one: sends a PING
  /// when nothing was sent for [interval], and closes the connection when
  /// nothing arrived for [timeout] (the other device left the network).
  void startKeepAlive({
    Duration interval = const Duration(seconds: 5),
    Duration timeout = const Duration(seconds: 20),
  }) {
    _keepAlive?.cancel();
    _keepAlive = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      if (now.difference(_lastReceived) > timeout) {
        close();
      } else if (now.difference(_lastSent) > interval) {
        send(Msg.ping).ignore();
      }
    });
  }

  /// Closes the connection. Safe to call more than once.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _keepAlive?.cancel();
    _socket.destroy();
    await _frames.cancel(immediate: true);
  }
}
