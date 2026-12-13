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

// Keys, IDs and passwords for rooms (records 0005 and 0006).
//
// - Every room has its own X25519 key pair. The room's ID (8 letters) is a
//   slow hash of the public key, so a fake room cannot simply copy an ID.
// - A joining viewer makes a one-time key pair and combines it with the
//   room's public key ("Diffie-Hellman"): both sides get the same secret
//   without sending it, and only the real room can compute it. Everything
//   after that is encrypted with AES-256-GCM (see SessionCipher).
// - In password rooms the password itself never goes over the network: the
//   host derives `passwordKey = PBKDF2(password, salt)` once, and the viewer
//   proves it knows the same key with an HMAC over fresh random values,
//   sent inside the encrypted channel.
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

  /// Letters in a room ID, and rounds of the slow hash that makes it.
  /// Changing either changes every room's ID: all devices must agree.
  static const idLength = 8;
  static const idIterations = 50000;

  static final _random = Random.secure();
  static final _hmac = Hmac.sha256();
  static final _x25519 = X25519();

  /// [length] random bytes from the operating system's secure generator.
  static Uint8List random(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  /// A new X25519 key pair: for a room, or one-time for a joining viewer.
  static Future<SimpleKeyPair> newKeyPair() => _x25519.newKeyPair();

  /// The 32 bytes of [pair]'s public half, the part that may be shared.
  static Future<Uint8List> publicKeyOf(SimpleKeyPair pair) async =>
      Uint8List.fromList((await pair.extractPublicKey()).bytes);

  /// The secret that [own] and the holder of [otherPublicKey] both arrive
  /// at, without it ever crossing the network.
  static Future<Uint8List> sharedSecret(
    SimpleKeyPair own,
    List<int> otherPublicKey,
  ) async {
    if (otherPublicKey.length != 32) {
      throw const FormatException('Bad key length');
    }
    final secret = await _x25519.sharedSecretKey(
      keyPair: own,
      remotePublicKey: SimplePublicKey(
        otherPublicKey,
        type: KeyPairType.x25519,
      ),
    );
    final bytes = await secret.extractBytes();
    // A few special "keys" force the result to all zeros, which an attacker
    // could use to know the secret in advance. Refuse them.
    if (bytes.every((byte) => byte == 0)) {
      throw const FormatException('Unusable key');
    }
    return Uint8List.fromList(bytes);
  }

  /// The room ID (capital letters, [idLength] of them) for a room's public
  /// key. Deliberately slow: see record 0006.
  static Future<String> roomId(List<int> publicKey) async {
    final pbkdf2 = Pbkdf2.hmacSha256(iterations: idIterations, bits: 128);
    final derived = await pbkdf2.deriveKey(
      secretKey: SecretKey(publicKey),
      nonce: _ascii('screen room id 1'),
    );
    // Read the 16 bytes as one big number, then write it in "base 26".
    // BigInt is Dart's integer without a size limit.
    var number = BigInt.zero;
    for (final byte in await derived.extractBytes()) {
      number = (number << 8) | BigInt.from(byte);
    }
    final letters = StringBuffer();
    final base = BigInt.from(26);
    for (var i = 0; i < idLength; i++) {
      letters.writeCharCode(0x41 + (number % base).toInt()); // 0x41 is 'A'
      number ~/= base;
    }
    return letters.toString();
  }

  /// `ABCDEFGH` -> `ABCD-EFGH`, easier to read out loud.
  static String formatId(String id) => id.length == idLength
      ? '${id.substring(0, idLength ~/ 2)}-${id.substring(idLength ~/ 2)}'
      : id;

  /// Reads an ID a person typed: ignores case, spaces and dashes. Returns
  /// null if it cannot be an ID.
  static String? parseId(String typed) {
    final letters = typed.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    return RegExp('^[A-Z]{$idLength}\$').hasMatch(letters) ? letters : null;
  }

  /// The key for one connection before any password is involved, from the
  /// shared secret and everything both sides saw in the handshake.
  static Future<Uint8List> channelKey(
    List<int> sharedSecret,
    List<int> serverNonce,
    List<int> viewerKey,
    List<int> roomKey,
  ) => hmac(sharedSecret, [_ascii('channel'), serverNonce, viewerKey, roomKey]);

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

  /// What a viewer sends to prove it knows the password. Tied to this one
  /// connection's [channelKey], so it is worthless anywhere else.
  static Future<Uint8List> joinProof(
    List<int> passwordKey,
    List<int> serverNonce,
    List<int> clientNonce,
    List<int> channelKey,
  ) =>
      hmac(passwordKey, [_ascii('join'), serverNonce, clientNonce, channelKey]);

  /// The key for the rest of a password room connection: it depends on the
  /// password as well as the channel, so only a host that knows the
  /// password can talk to the viewer after the handshake.
  static Future<Uint8List> sessionKey(
    List<int> passwordKey,
    List<int> channelKey,
    List<int> clientNonce,
  ) => hmac(passwordKey, [_ascii('session'), channelKey, clientNonce]);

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
