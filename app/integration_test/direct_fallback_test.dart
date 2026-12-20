/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// A viewer that joined "directly" (record 0013) first tries only routes on
// the direct network. If the video does not connect that way, it must
// still arrive through the other routes. Here the "direct network" is one
// that does not exist on this computer (203.0.113.x is reserved for
// documentation), so only the fallback can carry the video.
//
// Runs on a computer only (it captures the first screen without asking):
//   flutter test integration_test/direct_fallback_test.dart -d windows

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

  testWidgets('the video falls back to other routes when direct fails', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final stream = await ScreenCapture.start();
      final server = await RoomServer.open(
        roomName: 'Fallback',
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
      final viewer = ViewerStreaming(
        client,
        renderer,
        onlyNetwork: '203.0.113.',
      )..soundOn = false;
      final states = <String>[];
      viewer.state.listen(states.add);

      final started = DateTime.now();
      final deadline = started.add(const Duration(seconds: 40));
      while (renderer.videoWidth == 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      final waited = DateTime.now().difference(started);
      final width = renderer.videoWidth;

      await viewer.close();
      await client.leave();
      await host.close();
      await server.close();
      await ScreenCapture.stop(stream);
      await renderer.dispose();

      expect(width, greaterThan(0), reason: 'no video; states: $states');
      expect(
        states.any((state) => state.contains('through the router')),
        isTrue,
        reason: 'the viewer was not told; states: $states',
      );
      // Not before the direct path had its chance.
      expect(waited, greaterThanOrEqualTo(ViewerStreaming.directWait));
    });
  });
}
