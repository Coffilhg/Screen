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

// One line in a room's chat: a message, a point on the screen, or a notice
// such as "Sam joined".

/// What kind of line a [ChatItem] is. A Dart `enum` is a fixed set of
/// named values; `.name` gives the value's name as text.
enum ChatKind {
  /// A chat message (typed or a quick-chat phrase).
  chat,

  /// "Point with a message": a spot on the shared screen plus a short text.
  point,

  /// A notice from the room itself, such as someone joining or leaving.
  notice,
}

class ChatItem {
  const ChatItem({
    required this.id,
    required this.kind,
    required this.from,
    required this.text,
    required this.time,
    this.quick = false,
    this.x,
    this.y,
  });

  /// Rebuilds an item received over the network. Unknown or missing fields
  /// get harmless defaults rather than failing the whole connection.
  factory ChatItem.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'];
    return ChatItem(
      id: _string(json['id']),
      kind: ChatKind.values.firstWhere(
        (kind) => kind.name == kindName,
        orElse: () => ChatKind.chat,
      ),
      from: _string(json['from']),
      text: _string(json['text']),
      time: DateTime.fromMillisecondsSinceEpoch(_int(json['time'])),
      quick: json['quick'] == true,
      x: _double(json['x']),
      y: _double(json['y']),
    );
  }

  final String id;
  final ChatKind kind;

  /// Who sent it ("" for notices).
  final String from;
  final String text;
  final DateTime time;

  /// Sent with a quick-chat button rather than typed.
  final bool quick;

  /// For [ChatKind.point]: where on the shared screen, from 0 to 1 across
  /// (x) and down (y), so it fits any screen size. Null for other kinds.
  /// A `?` after a type means the value may be null.
  final double? x;
  final double? y;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'from': from,
    'text': text,
    'time': time.millisecondsSinceEpoch,
    'quick': quick,
    if (x != null) 'x': x,
    if (y != null) 'y': y,
  };

  static String _string(Object? value) => value is String ? value : '';
  static int _int(Object? value) => value is num ? value.toInt() : 0;
  static double? _double(Object? value) =>
      value is num ? value.toDouble() : null;
}
