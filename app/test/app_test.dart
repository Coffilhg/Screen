/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The home page, the password field and the picture panels (record 0012),
// drawn without a device.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen/main.dart';
import 'package:screen/stream/host_streaming.dart';
import 'package:screen/stream/link_stats.dart';
import 'package:screen/stream/stream_settings.dart';
import 'package:screen/ui/password_field.dart';
import 'package:screen/ui/picture_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the home page asks for a name and looks for rooms', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'name': 'Sam'});
    await tester.pumpWidget(const ScreenApp());
    await tester.pump();
    expect(find.text('Your name'), findsOneWidget);
    expect(find.text('Rooms on this network'), findsOneWidget);
    expect(find.text('Join by address'), findsOneWidget);
  });

  testWidgets('the password bar warns, then colours as it fills', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PasswordField(controller: controller)),
      ),
    );
    expect(find.textContaining('A password is always better'), findsOneWidget);

    Color barColour() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .color!;

    controller.text = 'password123';
    await tester.pumpAndSettle();
    expect(find.textContaining('Weak'), findsOneWidget);
    expect(barColour(), Colors.red);

    controller.text = 'xK9#mQ2\$vL7!pR4&zT';
    await tester.pumpAndSettle();
    expect(find.text('Strong'), findsOneWidget);
    expect(barColour(), Colors.blue);
  });

  testWidgets('viewers see what the host chose and what arrives', (
    tester,
  ) async {
    final chosen = ValueNotifier<Map<String, dynamic>?>(null);
    final arriving = ValueNotifier<LinkReading?>(null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PictureInfo(chosen: chosen, arriving: arriving),
        ),
      ),
    );
    expect(find.textContaining('has not said'), findsOneWidget);
    chosen.value = const StreamSettings(priority: Priority.smoothness)
        .toJson()
        .cast<String, dynamic>();
    arriving.value = const LinkReading(
      width: 432,
      height: 960,
      fps: 29.6,
      videoRate: 1100000,
    );
    await tester.pump();
    expect(
      find.text(
        'The host chose: Size Auto · Frame rate Auto · smooth motion first',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Arriving here: 432 × 960 at 30 fps, 1.1 Mbit/s'),
      findsOneWidget,
    );
  });

  testWidgets('the host sees each viewer against the bandwidth, in units', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final links = ValueNotifier<List<ViewerLink>>([
      const ViewerLink(
        'Phone',
        LinkReading(videoRate: 4.2e6, audioRate: 0.1e6, estimate: 5e6),
      ),
      const ViewerLink(
        'Laptop',
        LinkReading(videoRate: 3e6, estimate: 5e6, limit: 'bandwidth'),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BandwidthBars(links: links)),
      ),
    );
    await tester.pump();
    expect(
      find.textContaining(
        'Phone: 4.30 / 5.00 Mbit/s (using 86% of the estimated bandwidth)',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Good'), findsOneWidget);
    expect(find.textContaining('Too much'), findsOneWidget);
    // The unit can be changed: megabytes per second.
    await tester.tap(find.text('Mbit/s').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('MB/s').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Phone: 0.54 / 0.63 MB/s'), findsOneWidget);
  });
}
