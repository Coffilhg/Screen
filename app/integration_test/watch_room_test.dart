/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// ignore_for_file: avoid_print (printing the log is the point of this test)

// A diagnostic viewer for a real room on the network: joins it, then logs
// once a second how many video frames have been decoded, the state of the
// connection, and how the video and sound arrive (route, codec, size,
// frame rate, bit rate, sound level). Used to see what happens when the
// host's phone screen turns off and on (record 0008) and to measure the
// quality (record 0011).
//
// Skipped unless told which room to join, through environment variables:
//   SCREEN_ROOM      address:port of the host, for example <host>:47821
//   SCREEN_PASSWORD  the room's password (leave unset for an open room)
//   SCREEN_SECONDS   how long to watch (default 60)
//   SCREEN_SOUND     1 to play the host's sound here (default off; the
//                    sound level is only measured while it plays)
// Then, on a computer:
//   flutter test integration_test/watch_room_test.dart -d windows

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:screen/net/room_client.dart';
import 'package:screen/stream/viewer_streaming.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final room = Platform.environment['SCREEN_ROOM'];

  testWidgets(
    'watch a real room and log the frames that arrive',
    skip: room == null,
    (tester) async {
      await tester.runAsync(() async {
        final parts = room!.split(':');
        final client = await RoomClient.connect(
          parts[0],
          int.parse(parts[1]),
          name: 'Diagnostic viewer',
          password: Platform.environment['SCREEN_PASSWORD'] ?? '',
        );
        final renderer = RTCVideoRenderer();
        await renderer.initialize();
        final viewer = ViewerStreaming(client, renderer)
          ..soundOn = Platform.environment['SCREEN_SOUND'] == '1';
        viewer.state.listen((state) => print('state: $state'));
        // What the host chose (record 0012), now and whenever it changes.
        void chosen() => print('host chose: ${client.picture.value}');
        chosen();
        client.picture.addListener(chosen);
        final seconds = int.parse(
          Platform.environment['SCREEN_SECONDS'] ?? '60',
        );
        var lastFrames = -1;
        for (var second = 0; second < seconds; second++) {
          await Future<void>.delayed(const Duration(seconds: 1));
          final frames = await viewer.framesDecoded();
          print(
            't=${second + 1}s frames=$frames '
            '(+${lastFrames < 0 ? 0 : frames - lastFrames}) '
            '${await viewer.statsLine()}',
          );
          lastFrames = frames;
        }
        await viewer.close();
        await client.leave();
        await renderer.dispose();
      });
    },
  );
}
