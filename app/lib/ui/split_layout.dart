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

import 'package:material_ui/material_ui.dart';

/// Screen and chat side by side on wide windows, one above the other on
/// phones held upright.
class SplitLayout extends StatelessWidget {
  const SplitLayout({super.key, required this.main, required this.side});

  final Widget main;
  final Widget side;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 800) {
          return Row(
            children: [
              Expanded(flex: 3, child: main),
              const VerticalDivider(width: 1),
              SizedBox(width: 340, child: side),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 3, child: main),
            const Divider(height: 1),
            Expanded(flex: 2, child: side),
          ],
        );
      },
    );
  }
}
