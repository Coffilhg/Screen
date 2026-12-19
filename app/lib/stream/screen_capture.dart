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

// Capturing this device's screen as a WebRTC video stream (record 0005).
//
// Each system does it differently:
// - Android asks the user, then needs a visible foreground service.
// - Windows, macOS and Linux can list screens; the user picks one if there
//   are several.
// - iOS can only share a whole screen through a separate broadcast
//   extension, which does not exist yet, so iOS devices can only watch.

import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../platform/android_bridge.dart';

/// Why capturing did not start, worded for the user.
class CaptureException implements Exception {
  const CaptureException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A screen the user can choose on a computer.
class ScreenChoice {
  const ScreenChoice(this.id, this.name);
  final String id;
  final String name;
}

abstract final class ScreenCapture {
  /// Whether this device can share its screen at all.
  static bool get supported =>
      Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isLinux;

  /// The screens of a computer; empty on phones.
  static Future<List<ScreenChoice>> screens() async {
    if (Platform.isAndroid || Platform.isIOS) return const [];
    final sources = await desktopCapturer.getSources(
      types: [SourceType.Screen],
    );
    return [for (final source in sources) ScreenChoice(source.id, source.name)];
  }

  /// Starts capturing. On a computer pass the chosen [screen] (or null for
  /// the first). Throws [CaptureException] if it cannot start.
  ///
  /// [keepService]: a capture is already running (or just ended) and this
  /// one replaces it; a refusal must not stop the visible service, which
  /// the room still needs.
  ///
  /// [frameRate]: how often a computer's screen is captured (record 0012).
  /// Phones deliver frames as the screen changes; there the frame rate is
  /// set on the video instead.
  static Future<MediaStream> start({
    ScreenChoice? screen,
    bool keepService = false,
    int frameRate = 30,
  }) async {
    if (!supported) {
      throw const CaptureException(
        'This device can watch rooms but cannot share its screen yet.',
      );
    }
    try {
      if (Platform.isAndroid) {
        // 1. Android's own "start recording or casting?" question.
        final agreed = await Helper.requestCapturePermission();
        if (!agreed) {
          throw const CaptureException(
            'Screen sharing was not allowed, so nothing is being shared.',
          );
        }
        // 2. The visible service, which must run before the capture.
        await AndroidBridge.startCaptureService();
        // 3. The capture itself.
        final stream = await navigator.mediaDevices.getDisplayMedia({
          'video': true,
          'audio': false,
        });
        // 4. The phone's own sound, if Android allows it.
        await _addPhoneSound(stream);
        return stream;
      }
      final chosen = screen ?? (await screens()).firstOrNull;
      if (chosen == null) {
        throw const CaptureException('No screen was found to share.');
      }
      return await navigator.mediaDevices.getDisplayMedia({
        'video': {
          'deviceId': {'exact': chosen.id},
          'mandatory': {'frameRate': frameRate.toDouble()},
        },
        // The computer's own sound ("loopback"), so viewers hear it too.
        // Supported by flutter_webrtc on Windows; elsewhere it is ignored
        // or refused, and the catch below then reports it.
        'audio': Platform.isWindows,
      });
    } on CaptureException {
      if (!keepService) await AndroidBridge.stopCaptureService();
      rethrow;
    } catch (error) {
      if (!keepService) await AndroidBridge.stopCaptureService();
      throw CaptureException('The screen could not be captured: $error');
    }
  }

  /// Adds what the phone is playing to [stream] (record 0011). The sound
  /// track looks like a microphone to flutter_webrtc, but the Android side
  /// has switched the microphone off and feeds it the playback capture
  /// instead. The first time, Android asks for the microphone permission,
  /// which playback capture needs. Refused, or on Android 9 and older,
  /// sharing goes on without sound.
  static Future<void> _addPhoneSound(MediaStream stream) async {
    try {
      if (!await AndroidBridge.prepareSound()) return;
      final sound = await navigator.mediaDevices.getUserMedia({
        // Voice-call cleaning would treat music as noise and change its
        // loudness, so all of it is off: viewers hear the sound as it is.
        'audio': {
          'mandatory': {
            'googEchoCancellation': false,
            'googNoiseSuppression': false,
            'googAutoGainControl': false,
            'googHighpassFilter': false,
          },
        },
      });
      final track = sound.getAudioTracks().firstOrNull;
      // The track moves into the screen's stream, so the viewers get one
      // stream with both. `sound` itself is left alone: releasing it would
      // also release the track.
      if (track != null) await stream.addTrack(track);
    } catch (_) {
      // Most likely the permission was refused: video only.
    }
  }

  /// Whether [stream] carries sound.
  static bool hasSound(MediaStream stream) =>
      stream.getAudioTracks().isNotEmpty;

  /// Stops capturing and, on Android, the visible service, unless
  /// [keepService] (a new capture is about to replace this one).
  static Future<void> stop(
    MediaStream stream, {
    bool keepService = false,
  }) async {
    for (final track in stream.getTracks()) {
      await track.stop();
    }
    await stream.dispose();
    if (!keepService) await AndroidBridge.stopCaptureService();
  }
}
