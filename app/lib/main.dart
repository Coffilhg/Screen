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

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/home_page.dart';

/// Dart starts every program at a top-level function called `main`.
/// `async` lets it wait (`await`) for set-up before the app is shown.
Future<void> main() async {
  // Needed before talking to platform code ahead of `runApp`.
  WidgetsFlutterBinding.ensureInitialized();
  // WebRTC's sound settings can only be chosen before its first use
  // (record 0011). On Android:
  // - the viewers' sound plays as media (the media volume, the
  //   loudspeaker or headphones), not as a call through the earpiece;
  // - two channels, and none of the phone's voice-call processing.
  // Elsewhere these options are ignored.
  await WebRTC.initialize(
    options: {
      'bypassVoiceProcessing': true,
      // Screen's own option (record 0014): stops WebRTC tying sockets to
      // the networks Android lists, so the video can use a direct link
      // between phones (Wi-Fi Direct, record 0013).
      'androidDisableNetworkMonitor': true,
      'androidAudioConfiguration': {
        'androidAudioAttributesUsageType': 'media',
        'androidAudioAttributesContentType': 'movie',
      },
    },
  );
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
      home: const HomePage(),
    );
  }
}
