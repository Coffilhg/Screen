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

// Password handling for rooms (record 0005).
//
// The password itself never goes over the network:
//  - the host derives `passwordKey = PBKDF2(password, salt)` once, when the
//    room is created;
//  - a joining viewer receives the salt and a fresh random "server nonce",
//    derives the same key and proves it knows it with
//    `HMAC(passwordKey, "join" | serverNonce | clientNonce)`;
//  - both sides then derive a key for this one connection and encrypt every
//    message with AES-256-GCM (see SessionCipher).
//
// All algorithms come from package:cryptography; nothing here is home-made
// except how they are put together.

import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Helpers for the room handshake. A Dart "abstract final class" with only
/// static members is the usual way to group functions under one name: it
/// can be neither created nor extended.
abstract final class RoomCrypto {
  /// PBKDF2 rounds. More rounds make every password guess slower, for an
  /// attacker as well as for a joining viewer.
  static const pbkdf2Iterations = 60000;

  /// The range a viewer accepts from a host. The lower end stops a fake host
  /// from making guesses cheap; the upper end stops it from freezing us.
  static const minIterations = 10000;
  static const maxIterations = 2000000;

  static final _random = Random.secure();
  static final _hmac = Hmac.sha256();

  /// [length] random bytes from the operating system's secure generator.
  static Uint8List random(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  /// The 32-byte key derived from a room password.
  static Future<Uint8List> passwordKey(
    String password,
    List<int> salt, {
    int iterations = pbkdf2Iterations,
  }) async {
    final pbkdf2 = Pbkdf2.hmacSha256(iterations: iterations, bits: 256);
    final key = await pbkdf2.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  /// HMAC-SHA256 over several parts. Each part is preceded by its length,
  /// so ("ab", "c") and ("a", "bc") can never give the same result.
  static Future<Uint8List> hmac(List<int> key, List<List<int>> parts) async {
    final data = BytesBuilder(copy: false);
    for (final part in parts) {
      final length = ByteData(4)..setUint32(0, part.length);
      data
        ..add(length.buffer.asUint8List())
        ..add(part);
    }
    final mac = await _hmac.calculateMac(
      data.takeBytes(),
      secretKey: SecretKey(key),
    );
    return Uint8List.fromList(mac.bytes);
  }

  /// What a viewer sends to prove it knows the password.
  static Future<Uint8List> joinProof(
    List<int> passwordKey,
    List<int> serverNonce,
    List<int> clientNonce,
  ) => hmac(passwordKey, [_ascii('join'), serverNonce, clientNonce]);

  /// The key for one connection. Different nonces every time, so every
  /// connection gets its own key even with the same password.
  static Future<Uint8List> sessionKey(
    List<int> passwordKey,
    List<int> serverNonce,
    List<int> clientNonce,
  ) => hmac(passwordKey, [_ascii('session'), serverNonce, clientNonce]);

  /// Compares two byte lists in constant time: it always looks at every
  /// byte, so the time taken does not reveal where the first difference is.
  static bool sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }

  static List<int> _ascii(String text) => text.codeUnits;
}

/// AES-256-GCM for one connection, with counter-based nonces.
///
/// Each side counts the messages it sends and receives. The nonce of a
/// message is (direction, counter), so it is never sent and never reused. A
/// replayed, reordered or dropped message arrives with the wrong counter and
/// fails to decrypt, which closes the connection.
class SessionCipher {
  SessionCipher(List<int> key, {required bool server})
    : _key = SecretKey(key),
      _sendDirection = server ? _fromServer : _fromClient,
      _receiveDirection = server ? _fromClient : _fromServer;

  // Four ASCII letters each, just to tell the two directions apart.
  static const _fromServer = 0x53525652; // "SRVR"
  static const _fromClient = 0x434c4e54; // "CLNT"
  static const macLength = 16;
  static final _aes = AesGcm.with256bits();

  final SecretKey _key;
  final int _sendDirection;
  final int _receiveDirection;
  int _sendCounter = 0;
  int _receiveCounter = 0;

  /// Encrypts [plain]. Messages must be sealed in the order they are sent:
  /// the counter is taken at the moment of the call.
  Future<Uint8List> seal(List<int> plain) async {
    final nonce = _nonce(_sendDirection, _sendCounter++);
    final box = await _aes.encrypt(plain, secretKey: _key, nonce: nonce);
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  /// Decrypts [sealed]; throws if it was changed, replayed or reordered.
  Future<Uint8List> open(List<int> sealed) async {
    final nonce = _nonce(_receiveDirection, _receiveCounter++);
    if (sealed.length < macLength) {
      throw const FormatException('Encrypted message too short');
    }
    final split = sealed.length - macLength;
    final box = SecretBox(
      sealed.sublist(0, split),
      nonce: nonce,
      mac: Mac(sealed.sublist(split)),
    );
    return Uint8List.fromList(await _aes.decrypt(box, secretKey: _key));
  }

  static List<int> _nonce(int direction, int counter) {
    // 12 bytes: 4 for the direction, 8 for the counter. Written as two
    // 32-bit halves because 64-bit writes are not available everywhere.
    final bytes = ByteData(12)
      ..setUint32(0, direction)
      ..setUint32(4, counter ~/ 0x100000000)
      ..setUint32(8, counter % 0x100000000);
    return bytes.buffer.asUint8List();
  }
}
