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

// What the pages and the in-feed menu show about a room, the same way for
// a host and a viewer: its name, ID, lock, the people in it and the chat.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../net/chat_item.dart';

class RoomView extends ChangeNotifier {
  RoomView({
    required this.name,
    required this.id,
    required this.locked,
    required List<ChatItem> items,
    required this._people,
    required Stream<ChatItem> newItems,
    required Stream<List<String>> newPeople,
    required this.send,
  }) : _items = [...items] {
    _subscriptions = [
      newItems.listen((item) {
        _items.add(item);
        notifyListeners();
      }),
      newPeople.listen((people) {
        _people = people;
        notifyListeners();
      }),
    ];
  }

  final String name;

  /// The room's ID, letters only (see RoomCrypto.formatId).
  final String id;
  final bool locked;

  /// Sends a chat message as this device's person.
  final void Function(String text, {required bool quick}) send;

  final List<ChatItem> _items;
  List<String> _people;
  late final List<StreamSubscription<Object?>> _subscriptions;

  /// Everything said, oldest first.
  List<ChatItem> get items => List.unmodifiable(_items);

  /// Everyone in the room, the host first.
  List<String> get people => _people;

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }
}
