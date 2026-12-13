/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The home page and the password field, drawn without a device.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen/main.dart';
import 'package:screen/ui/password_field.dart';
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
}
