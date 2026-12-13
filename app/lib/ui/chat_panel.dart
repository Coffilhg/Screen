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

// The room's chat: messages, points and notices, a text box and quick-chat
// buttons.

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

class ChatPanel extends StatefulWidget {
  const ChatPanel({
    super.key,
    required this.items,
    required this.onSend,
    this.people = const [],
  });

  /// Everything said so far, oldest first.
  final List<ChatItem> items;
  final void Function(String text, {required bool quick}) onSend;
  final List<String> people;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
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
    final theme = Theme.of(context);
    // Newest at the bottom: the list is drawn reversed so it stays scrolled
    // to the newest message by itself.
    final items = widget.items.reversed.toList();
    return Column(
      children: [
        if (widget.people.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              'In the room: ${widget.people.join(', ')}',
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(8),
            itemCount: items.length,
            itemBuilder: (context, index) => _Line(items[index]),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final phrase in quickPhrases)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(phrase),
                    onPressed: () => widget.onSend(phrase, quick: true),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    hintText: 'Message',
                    counterText: '',
                    isDense: true,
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
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.item);
  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return switch (item.kind) {
      ChatKind.notice => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(
          item.text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ),
      ChatKind.point => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(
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
      ),
      ChatKind.chat => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${item.from}: ',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextSpan(text: item.text),
            ],
          ),
        ),
      ),
    };
  }
}
