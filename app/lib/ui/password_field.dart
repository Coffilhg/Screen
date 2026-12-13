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

// The room password field with its strength bar (record 0006).

import 'package:material_ui/material_ui.dart';

import '../security/password_strength.dart';

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

// A StatefulWidget keeps changing values (here: whether the password is
// shown) in a separate State object, which survives redraws.
class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    // Rebuilds the bar on every keystroke, without rebuilding the page.
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final strength = PasswordStrength.of(widget.controller.text);
        final (color, label) = _look(strength.level);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: widget.controller,
              obscureText: !_visible,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Room password',
                helperText: 'Optional, but recommended',
                suffixIcon: IconButton(
                  tooltip: _visible ? 'Hide password' : 'Show password',
                  icon: Icon(
                    _visible ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () => setState(() => _visible = !_visible),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // `TweenAnimationBuilder` slides the bar smoothly to its new
            // length instead of jumping.
            TweenAnimationBuilder<double>(
              tween: Tween(end: strength.fill),
              duration: const Duration(milliseconds: 200),
              builder: (context, fill, _) => ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: fill,
                  minHeight: 6,
                  color: color,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        );
      },
    );
  }

  (Color, String) _look(PasswordLevel level) => switch (level) {
    PasswordLevel.none => (
      Colors.transparent,
      'No password: anyone on this network can watch and chat. '
          'A password is always better than none.',
    ),
    PasswordLevel.weak => (Colors.red, 'Weak: easy to guess'),
    PasswordLevel.fair => (Colors.orange, 'Fair: could be guessed'),
    PasswordLevel.good => (Colors.green, 'Good'),
    PasswordLevel.strong => (Colors.blue, 'Strong'),
  };
}
