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

// Picture-in-picture and "Show points live", whichever system the app runs
// on (records 0008 and 0010). The pages use these and never ask which
// system it is.

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'android_bridge.dart';
import 'window_bridge.dart';

abstract final class PictureInPicture {
  /// Whether this device can show the app in a small window at all.
  static Future<bool> supported() async {
    if (Platform.isAndroid) return AndroidBridge.pipSupported();
    return Platform.isWindows;
  }

  /// Whether the app is in its small window right now.
  static ValueListenable<bool> get active =>
      Platform.isAndroid ? AndroidBridge.pipActive : WindowBridge.pipActive;

  /// Opens the small window, shaped [aspect] (width / height).
  static Future<void> enter(double aspect) async {
    if (Platform.isAndroid) {
      await AndroidBridge.enterPip((aspect * 1000).round(), 1000);
    } else if (Platform.isWindows) {
      await WindowBridge.enterPip(aspect);
    }
  }

  /// Back to the full window. On Android the user does this with the
  /// window's own expand button, so there is nothing to call.
  static Future<void> exit() async {
    if (Platform.isWindows) await WindowBridge.exitPip();
  }
}

/// Why "Show points live" cannot be switched on, or null when it can.
enum LivePointsBlock { unsupported, needsPermission }

abstract final class LivePoints {
  static bool get supported => Platform.isAndroid || Platform.isWindows;

  /// Checks whether the overlay may be shown; null means it may.
  static Future<LivePointsBlock?> check() async {
    if (!supported) return LivePointsBlock.unsupported;
    if (Platform.isAndroid && !await AndroidBridge.overlayAllowed()) {
      return LivePointsBlock.needsPermission;
    }
    return null;
  }

  /// Opens the system page where the user can allow it (Android).
  static Future<void> requestPermission() => AndroidBridge.requestOverlay();

  /// Starts drawing points over the [screen]-th screen (computers).
  static Future<bool> show({int screen = 0}) async {
    if (Platform.isAndroid) return AndroidBridge.overlayShow();
    if (Platform.isWindows) {
      await WindowBridge.overlayShow(screen);
      return true;
    }
    return false;
  }

  static Future<void> hide() async {
    if (Platform.isAndroid) await AndroidBridge.overlayHide();
    if (Platform.isWindows) await WindowBridge.overlayHide();
  }

  /// Draws a point at ([x], [y]), fractions of the shared screen.
  static Future<void> point(double x, double y, String label) async {
    if (Platform.isAndroid) await AndroidBridge.overlayPoint(x, y, label);
    if (Platform.isWindows) await WindowBridge.overlayPoint(x, y, label);
  }
}
