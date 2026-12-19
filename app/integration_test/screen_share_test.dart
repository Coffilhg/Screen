/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// Shares this computer's screen to a viewer on the same machine, through a
// password room and real WebRTC, and checks that video arrives.
//
// Runs on a computer only (it captures the first screen without asking):
//   flutter test integration_test/screen_share_test.dart -d windows
// (or -d linux, -d macos). On macOS the system asks for screen recording
// permission the first time.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:screen/net/room_client.dart';
import 'package:screen/net/room_server.dart';
import 'package:screen/stream/host_streaming.dart';
import 'package:screen/stream/screen_capture.dart';
import 'package:screen/stream/viewer_streaming.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the screen reaches a viewer through a password room', (
    tester,
  ) async {
    // Real sockets and timers need real time, not the test's fake clock.
    await tester.runAsync(() async {
      var stream = await ScreenCapture.start();
      final server = await RoomServer.open(
        roomName: 'Integration',
        hostName: 'Host',
        password: 'correct horse',
        port: 0,
      );
      final host = HostStreaming(server, stream);
      final client = await RoomClient.connect(
        '127.0.0.1',
        server.port,
        name: 'Viewer',
        password: 'correct horse',
        expectedKey: server.publicKey,
      );
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      // Muted: the sound would otherwise play on this computer.
      final viewer = ViewerStreaming(client, renderer)..soundOn = false;
      final states = <String>[];
      viewer.state.listen(states.add);

      // Wait until the viewer's renderer knows the video's size, which
      // happens only once decoded frames arrive.
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (renderer.videoWidth == 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      final width = renderer.videoWidth, height = renderer.videoHeight;
      // The computer's own sound travels with the picture (record 0011).
      final hostSound = ScreenCapture.hasSound(stream);
      final viewerSound = viewer.hasSound;

      // Sharing starts again (as after a phone's lock screen, record 0009):
      // a new capture replaces the old one in the same connection, and the
      // viewer keeps receiving frames without joining again.
      final before = await viewer.framesDecoded();
      final fresh = await ScreenCapture.start();
      await host.replaceStream(fresh);
      await ScreenCapture.stop(stream, keepService: true);
      await Future<void>.delayed(const Duration(seconds: 3));
      final after = await viewer.framesDecoded();
      stream = fresh;

      await viewer.close();
      await client.leave();
      await host.close();
      await server.close();
      await ScreenCapture.stop(stream);
      await renderer.dispose();

      expect(states, contains('Connected'));
      expect(
        width,
        greaterThan(0),
        reason: 'no video arrived; states: $states',
      );
      expect(height, greaterThan(0));
      expect(hostSound, isTrue, reason: 'the capture has no sound track');
      expect(viewerSound, isTrue, reason: 'no sound track reached the viewer');
      expect(
        after,
        greaterThan(before),
        reason: 'no frames after replacing the capture',
      );
    });
  });
}
