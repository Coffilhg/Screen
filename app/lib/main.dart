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

// The entry point of the app. In Flutter everything on screen is a
// "widget": a small description of part of the screen. Widgets are nested
// inside each other; `runApp` takes the outermost one and shows it.
//
// Nothing of Screen exists yet: this first screen only says so, so that a
// build installed on a device never pretends to do more than it does.

import 'package:material_ui/material_ui.dart';

/// Dart starts every program at a top-level function called `main`.
void main() {
  runApp(const ScreenApp());
}

/// The whole app. `StatelessWidget` means it holds no state of its own:
/// it is drawn purely from what it is given (here: nothing).
class ScreenApp extends StatelessWidget {
  // `const` constructors let Flutter reuse the same object instead of
  // building a new one each time, and `super.key` passes the optional
  // `key` on to the parent class (keys help Flutter match old and new
  // widgets when a list changes).
  const ScreenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Screen',
      // A colour scheme generated from one seed colour, in light and dark
      // variants; the system setting picks which one is used.
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: const _NotYetPage(),
    );
  }
}

/// A placeholder page that says honestly what the app can do so far.
/// The leading underscore makes the class private to this file.
class _NotYetPage extends StatelessWidget {
  const _NotYetPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Screen is at its very start: sharing, rooms and chat '
            'are not built yet.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
