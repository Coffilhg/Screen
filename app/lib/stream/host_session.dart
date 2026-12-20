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

// Everything a host has running while sharing: the room, its announcer,
// the captured screen and the video to each viewer. Also what happens when
// the phone locks (record 0009) and "Show points live" (record 0010).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../net/chat_item.dart';
import '../net/discovery.dart';
import '../net/room_server.dart';
import '../platform/android_bridge.dart';
import '../platform/direct_link.dart';
import '../platform/features.dart';
import 'host_streaming.dart';
import 'screen_capture.dart';
import 'stream_settings.dart';

class HostSession {
  HostSession._(
    this.server,
    this._announcer,
    MediaStream stream,
    this._streaming,
    this._screen,
    this._screenIndex,
    StreamSettings settings,
  ) : stream = ValueNotifier(stream),
      settings = ValueNotifier(settings),
      _captureRate = settings.maxFramerate {
    server.setPicture(settings.toJson());
    _subscriptions = [
      AndroidBridge.screenEvents.listen(_onScreenEvent),
      AndroidBridge.notificationActions.listen((action) {
        if (action == 'resume') resume().ignore();
      }),
      server.items.listen(_onItem),
    ];
  }

  /// Captures the screen and opens the room. Throws [CaptureException] if
  /// the screen cannot be captured; nothing is left running then.
  static Future<HostSession> start({
    required String roomName,
    required String hostName,
    required String password,
    ScreenChoice? screen,
    int screenIndex = 0,
    StreamSettings settings = const StreamSettings(),
  }) async {
    final stream = await ScreenCapture.start(
      screen: screen,
      frameRate: settings.maxFramerate,
    );
    try {
      final server = await RoomServer.open(
        roomName: roomName,
        hostName: hostName,
        password: password,
      );
      final announcer = await RoomAnnouncer.start(server.announcement);
      final session = HostSession._(
        server,
        announcer,
        stream,
        HostStreaming(server, stream, settings),
        screen,
        screenIndex,
        settings,
      );
      // The direct connection, if the host had it on last time and
      // Android already allows it (no question pops up by itself).
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool('direct.host') == true &&
          await DirectLink.allowed()) {
        session.setDirect(true).ignore();
      }
      return session;
    } catch (_) {
      await ScreenCapture.stop(stream);
      rethrow;
    }
  }

  final RoomServer server;
  final RoomAnnouncer _announcer;
  final HostStreaming _streaming;
  final ScreenChoice? _screen;
  final int _screenIndex;
  late final List<StreamSubscription<Object?>> _subscriptions;
  bool _closed = false;

  /// What is being shared right now; changes when sharing starts again.
  final ValueNotifier<MediaStream> stream;

  /// The lock screen ended the capture: the host must allow sharing again.
  final needsResume = ValueNotifier<bool>(false);

  /// Whether points are drawn over the host's screen (record 0010).
  final livePoints = ValueNotifier<bool>(false);

  /// The host's picture settings: size, frame rate, priority (record
  /// 0012). Change them with [applySettings].
  final ValueNotifier<StreamSettings> settings;

  /// How often a computer's screen is captured right now.
  int _captureRate;

  /// The direct connection for phones nearby (record 0013).
  final direct = ValueNotifier<DirectHosting>(const DirectHosting());

  /// Turns the direct connection on or off, and remembers it for the next
  /// share. On: Wi-Fi Direct group plus the room's advert (DirectLink).
  Future<void> setDirect(bool on) async {
    if (_closed) return;
    (await SharedPreferences.getInstance()).setBool('direct.host', on).ignore();
    if (!on) {
      direct.value = const DirectHosting();
      server.directGroup = null;
      await DirectLink.stopHosting();
      return;
    }
    direct.value = const DirectHosting(starting: true);
    try {
      await DirectLink.ensureReady();
      final (network, passphrase) = await DirectLink.host(
        name: server.roomName,
        host: server.hostName,
        key: Uint8List.fromList(server.publicKey),
        port: server.port,
        locked: server.locked,
      );
      if (_closed) {
        await DirectLink.stopHosting();
        return;
      }
      direct.value = DirectHosting(network: network);
      server.directGroup = {'g': network, 's': passphrase};
    } on DirectException catch (error) {
      direct.value = DirectHosting(problem: error.message);
    }
  }

  /// Each viewer's connection, for the bandwidth bar.
  ValueListenable<List<ViewerLink>> get links => _streaming.links;

  /// Uses [next] from now on: for every viewer at once, remembered on this
  /// device for the next time, and shown to the viewers. A computer whose
  /// capture runs at another frame rate captures again.
  Future<void> applySettings(StreamSettings next) async {
    if (_closed || next == settings.value) return;
    settings.value = next;
    server.setPicture(next.toJson());
    await _streaming.apply(next);
    next.save().ignore();
    if (!Platform.isAndroid && next.maxFramerate != _captureRate) {
      _captureRate = next.maxFramerate;
      await _recapture();
    }
  }

  // A new capture in place of the running one, in the same connections.
  Future<void> _recapture() async {
    final fresh = await ScreenCapture.start(
      screen: _screen,
      keepService: true,
      frameRate: _captureRate,
    );
    final old = stream.value;
    await _streaming.replaceStream(fresh);
    stream.value = fresh;
    await ScreenCapture.stop(old, keepService: true);
  }

  // --- The phone locking (record 0009) ------------------------------------

  Future<void> _onScreenEvent(String event) async {
    if (event == 'screenOff') {
      server.setStatus(
        'The host\'s screen turned off. The picture continues when '
        'they are back.',
      );
    } else if (event == 'unlocked') {
      if (await _captureEnded()) {
        needsResume.value = true;
        server.setStatus(
          'Paused: the host\'s phone locked, and Android ends screen '
          'sharing on the lock screen. It continues once they allow '
          'sharing again.',
        );
        await AndroidBridge.askToResume();
      } else {
        server.setStatus(null);
      }
    }
  }

  /// Whether the capture ended while the screen was off. Android 15 and
  /// later always end it on the lock screen (seen in the system log on a
  /// phone, 2026-12-13); on older ones the frames tell, if anyone watches.
  Future<bool> _captureEnded() async {
    if (await AndroidBridge.sdkInt() >= 35) return true;
    final before = await _streaming.framesEncoded();
    if (before == null) return false;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final after = await _streaming.framesEncoded();
    return after == null || after <= before;
  }

  /// Asks for the screen again and carries on in the same room. Throws
  /// [CaptureException] if the user says no; the room stays open.
  Future<void> resume() async {
    if (_closed) return;
    await _recapture();
    needsResume.value = false;
    server.setStatus(null);
  }

  // --- Show points live (record 0010) -------------------------------------

  /// Switches the overlay on or off. Returns why it cannot be switched on,
  /// or null if it worked.
  Future<LivePointsBlock?> setLivePoints(bool on) async {
    if (!on) {
      livePoints.value = false;
      await LivePoints.hide();
      return null;
    }
    final block = await LivePoints.check();
    if (block != null) return block;
    final shown = await LivePoints.show(screen: _screenIndex);
    livePoints.value = shown;
    return shown ? null : LivePointsBlock.needsPermission;
  }

  void _onItem(ChatItem item) {
    if (!livePoints.value || item.kind != ChatKind.point) return;
    final label = item.text.isEmpty ? item.from : '${item.from}: ${item.text}';
    LivePoints.point(item.x!, item.y!, label).ignore();
  }

  // --- Closing --------------------------------------------------------------

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    if (livePoints.value) await LivePoints.hide();
    if (direct.value.network != null) await DirectLink.stopHosting();
    _announcer.stop();
    await _streaming.close();
    await server.close();
    await ScreenCapture.stop(stream.value);
  }
}

/// Where the host's direct connection stands (record 0013).
class DirectHosting {
  const DirectHosting({this.starting = false, this.network, this.problem});

  final bool starting;

  /// The group's name while it is on.
  final String? network;

  /// Why it could not be turned on.
  final String? problem;

  bool get on => starting || network != null;
}
