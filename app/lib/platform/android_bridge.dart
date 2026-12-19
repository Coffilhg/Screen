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

// Calls into the Android-only code in MainActivity.kt, and what Android
// tells the app. On other systems every call does nothing.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class AndroidBridge {
  static const _channel = MethodChannel('screen/android');
  static bool _listening = false;
  static final _screenEvents = StreamController<String>.broadcast();
  static final _notificationActions = StreamController<String>.broadcast();

  /// Whether the app is shown in Android's picture-in-picture window.
  static final pipActive = ValueNotifier<bool>(false);

  /// "screenOff" and "unlocked" while sharing (record 0009).
  static Stream<String> get screenEvents {
    _listen();
    return _screenEvents.stream;
  }

  /// "pip" or "resume", from a notification's button (records 0008, 0009).
  static Stream<String> get notificationActions {
    _listen();
    return _notificationActions.stream;
  }

  /// Starts receiving calls from the Android side. Safe to call often.
  static void _listen() {
    if (_listening || !Platform.isAndroid) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'screenEvent':
          _screenEvents.add(call.arguments as String);
        case 'notificationAction':
          _notificationActions.add(call.arguments as String);
        case 'pipChanged':
          pipActive.value = call.arguments == true;
      }
    });
  }

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!Platform.isAndroid) return null;
    _listen();
    return _channel.invokeMethod<T>(method, arguments);
  }

  /// Starts the visible "sharing your screen" service. Returns once it is
  /// running; Android 14 and later refuse to capture before that.
  static Future<void> startCaptureService() => _call('startCaptureService');

  static Future<void> stopCaptureService() => _call('stopCaptureService');

  /// Points WebRTC's sound at what the phone is playing (record 0011).
  /// Call after each screen capture starts, before the sound track is
  /// made. False where that is not possible (before Android 10).
  static Future<bool> prepareSound() async =>
      await _call<bool>('prepareSound') ?? false;

  /// Asks the Wi-Fi to deliver broadcast packets (room announcements).
  static Future<void> setMulticastLock(bool on) =>
      _call('setMulticastLock', on);

  /// After the lock screen ended the capture: brings Screen forward to ask
  /// again, or shows a notification that does (record 0009).
  static Future<void> askToResume() => _call('askToResume');

  /// The "In the room" notification with its picture-in-picture button.
  static Future<void> showWatching(String room) => _call('showWatching', room);
  static Future<void> hideWatching() => _call('hideWatching');

  /// Keeps the screen on while Screen is in front (watching a room).
  static Future<void> keepScreenOn(bool on) => _call('keepScreenOn', on);

  /// Android's version number for programs ("API level"), 0 elsewhere.
  static Future<int> sdkInt() async => await _call<int>('sdkInt') ?? 0;

  static Future<bool> pipSupported() async =>
      await _call<bool>('pipSupported') ?? false;

  /// Opens the picture-in-picture window with the shape [width]:[height].
  static Future<bool> enterPip(int width, int height) async =>
      await _call<bool>('enterPip', {'width': width, 'height': height}) ??
      false;

  static Future<bool> overlayAllowed() async =>
      await _call<bool>('overlayAllowed') ?? false;

  /// Opens Android's "Display over other apps" page for Screen.
  static Future<void> requestOverlay() => _call('requestOverlay');

  static Future<bool> overlayShow() async =>
      await _call<bool>('overlayShow') ?? false;
  static Future<void> overlayHide() => _call('overlayHide');
  static Future<void> overlayPoint(double x, double y, String label) =>
      _call('overlayPoint', {'x': x, 'y': y, 'label': label});
}
