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

// The pieces of a room's chat: one line, the message box with the
// quick-chat phrases, and a plain list (used in the host's small window).

import 'package:material_ui/material_ui.dart';

import '../net/chat_item.dart';

/// Phrases one tap away. Kept short so they fit on a phone.
const quickPhrases = [
  '👍',
  'Look here',
  'Wait',
  'Go on',
  'Done',
  'Can you repeat?',
];

/// One line of chat: a message, a point, or a notice.
class ChatLine extends StatelessWidget {
  const ChatLine(this.item, {super.key, this.light = false});

  final ChatItem item;

  /// White text, for lines drawn over the stream.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = light
        ? const TextStyle(color: Colors.white, fontSize: 14)
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: switch (item.kind) {
        ChatKind.notice => Text(
          item.text,
          style: light ? style : theme.textTheme.bodySmall,
        ),
        ChatKind.point => Text.rich(
          TextSpan(
            style: style,
            children: [
              const WidgetSpan(
                child: Icon(Icons.ads_click, size: 16, color: Colors.amber),
              ),
              TextSpan(
                text:
                    ' ${item.from} pointed'
                    '${item.text.isEmpty ? '' : ': ${item.text}'}',
              ),
            ],
          ),
        ),
        ChatKind.chat => Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(
                text: '${item.from}: ',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextSpan(text: item.text),
            ],
          ),
        ),
      },
    );
  }
}

/// The quick-chat phrases and a box to type a message.
class MessageBox extends StatefulWidget {
  const MessageBox({super.key, required this.onSend});

  final void Function(String text, {required bool quick}) onSend;

  @override
  State<MessageBox> createState() => _MessageBoxState();
}

class _MessageBoxState extends State<MessageBox> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text, quick: false);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final phrase in quickPhrases)
              ActionChip(
                label: Text(phrase),
                onPressed: () => widget.onSend(phrase, quick: true),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: 'Message',
                  counterText: '',
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            IconButton(
              tooltip: 'Send',
              icon: const Icon(Icons.send),
              onPressed: _send,
            ),
          ],
        ),
      ],
    );
  }
}

/// The chat as a list, newest at the bottom (the host's small window).
class ChatList extends StatelessWidget {
  const ChatList({super.key, required this.items});

  final List<ChatItem> items;

  @override
  Widget build(BuildContext context) {
    final newestFirst = items.reversed.toList();
    // Drawn reversed so it stays at the newest line by itself.
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(8),
      itemCount: newestFirst.length,
      itemBuilder: (context, index) => ChatLine(newestFirst[index]),
    );
  }
}
