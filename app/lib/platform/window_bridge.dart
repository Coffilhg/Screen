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

// Calls into the Windows-only code in windows/runner/window_bridge.cpp:
// the small always-on-top window used as picture-in-picture, and the
// overlay for "Show points live". On other systems every call does
// nothing.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class WindowBridge {
  static const _channel = MethodChannel('screen/window');

  /// Whether the window is shrunk into its picture-in-picture corner.
  static final pipActive = ValueNotifier<bool>(false);

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null; // in tests, where the runner's code is not loaded
    }
  }

  /// Shrinks the window into a corner, on top of other windows, shaped
  /// [aspect] (width / height).
  static Future<void> enterPip(double aspect) async {
    await _call('enterPip', {'aspect': aspect});
    if (Platform.isWindows) pipActive.value = true;
  }

  static Future<void> exitPip() async {
    await _call('exitPip');
    pipActive.value = false;
  }

  /// Shows the overlay over the [screen]-th screen.
  static Future<void> overlayShow(int screen) =>
      _call('overlayShow', {'screen': screen});
  static Future<void> overlayHide() => _call('overlayHide');
  static Future<void> overlayPoint(double x, double y, String label) =>
      _call('overlayPoint', {'x': x, 'y': y, 'label': label});
}
