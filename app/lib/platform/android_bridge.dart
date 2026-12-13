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

// Calls into the Android-only code in MainActivity.kt. On other systems
// every call does nothing.

import 'dart:io';

import 'package:flutter/services.dart';

abstract final class AndroidBridge {
  static const _channel = MethodChannel('screen/android');

  /// Starts the visible "sharing your screen" service. Returns once it is
  /// running; Android 14 and later refuse to capture before that.
  static Future<void> startCaptureService() async {
    if (Platform.isAndroid) await _channel.invokeMethod('startCaptureService');
  }

  static Future<void> stopCaptureService() async {
    if (Platform.isAndroid) await _channel.invokeMethod('stopCaptureService');
  }

  /// Asks the Wi-Fi to deliver broadcast packets (room announcements).
  static Future<void> setMulticastLock(bool on) async {
    if (Platform.isAndroid) await _channel.invokeMethod('setMulticastLock', on);
  }
}
