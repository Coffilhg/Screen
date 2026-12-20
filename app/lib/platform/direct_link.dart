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

// Direct connections between phones over Wi-Fi Direct (record 0013), on
// Android 10 and newer. The Android side (DirectLink.kt) makes the group
// and the adverts; this side turns them into rooms in the list, joins
// them, and keeps the host's switch.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'android_bridge.dart';

/// How to join a room's direct group, from its advert.
class DirectGroup {
  const DirectGroup(this.network, this.passphrase);
  final String network;
  final String passphrase;
}

class DirectException implements Exception {
  const DirectException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A room as a nearby phone's advert describes it.
class DirectAdvert {
  const DirectAdvert({
    required this.key,
    required this.name,
    required this.host,
    required this.port,
    required this.locked,
    required this.group,
  });

  final Uint8List key;
  final String name;
  final String host;
  final int port;
  final bool locked;
  final DirectGroup group;

  /// Reads an advert; null if it is not a usable one.
  static DirectAdvert? parse(Map<String, String> record) {
    final Uint8List key;
    try {
      key = base64Decode(record['k'] ?? '');
    } on FormatException {
      return null;
    }
    final port = int.tryParse(record['p'] ?? '');
    final network = record['g'], passphrase = record['s'];
    if (key.length != 32 ||
        port == null ||
        port < 1 ||
        port > 65535 ||
        network == null ||
        passphrase == null) {
      return null;
    }
    String text(String? value, int max) {
      final trimmed = (value ?? '').trim();
      return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
    }

    return DirectAdvert(
      key: key,
      name: text(record['n'], 48),
      host: text(record['h'], 32),
      port: port,
      locked: record['l'] == '1',
      group: DirectGroup(network, passphrase),
    );
  }
}

abstract final class DirectLink {
  /// Whether this device can use direct connections at all.
  static Future<bool> supported() async =>
      Platform.isAndroid && await AndroidBridge.directSupported();

  /// Asks for the permission if needed (Android shows its own question).
  /// Throws [DirectException] with what to do if it cannot be used.
  static Future<void> ensureReady() async {
    if (!await supported()) {
      throw const DirectException(
        'Direct connections need Android 10 or newer with Wi-Fi Direct.',
      );
    }
    if (!await AndroidBridge.directAllowed() &&
        !await AndroidBridge.directAsk()) {
      throw const DirectException(
        'Android needs the "nearby devices" permission for this (called '
        'location on Android 12 and older; Screen never reads where you '
        'are). You can allow it in Android\'s app settings.',
      );
    }
    // Measured on an Android 12 phone: with location off, even starting a
    // group was refused (record 0013).
    if (await AndroidBridge.directLocationOff()) {
      throw const DirectException(
        'Before Android 13, direct connections also need location to be '
        'turned on in the quick settings (Screen never reads where you '
        'are).',
      );
    }
  }

  /// Whether the permission is already there (nothing is asked).
  static Future<bool> allowed() async =>
      await supported() && await AndroidBridge.directAllowed();

  /// Adverts from phones nearby, while [search] runs (about two minutes).
  static Stream<DirectAdvert> get adverts => AndroidBridge.directRooms
      .map(DirectAdvert.parse)
      .where((advert) => advert != null)
      .cast<DirectAdvert>();

  /// Starts looking for rooms nearby; results arrive on [adverts].
  static Future<void> search() async {
    final answer = await AndroidBridge.directDiscover();
    final error = answer?['error'];
    if (error != null) throw DirectException('$error');
  }

  /// Joins [group]; returns the host's address on it.
  static Future<String> join(DirectGroup group) async {
    final answer = await AndroidBridge.directJoin(
      group.network,
      group.passphrase,
    );
    final address = answer?['address'];
    if (address is String) return address;
    throw DirectException(
      '${answer?['error'] ?? 'The phone could not connect directly.'}',
    );
  }

  /// Leaves a group joined with [join]. Harmless if there is none.
  static Future<void> leave() => AndroidBridge.directLeave();

  /// For a host: makes the group and advertises the room in it. Returns
  /// the group's name and passphrase.
  static Future<(String, String)> host({
    required String name,
    required String host,
    required Uint8List key,
    required int port,
    required bool locked,
  }) async {
    final answer = await AndroidBridge.directHost({
      'n': name,
      'h': host,
      'k': base64Encode(key),
      'p': '$port',
      'l': locked ? '1' : '0',
    });
    final network = answer?['network'], passphrase = answer?['passphrase'];
    if (network is String && passphrase is String) {
      return (network, passphrase);
    }
    throw DirectException(
      '${answer?['error'] ?? 'The direct connection could not start.'}',
    );
  }

  static Future<void> stopHosting() => AndroidBridge.directStopHosting();
}
