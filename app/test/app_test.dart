/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The app starts and shows the placeholder page.

import 'package:flutter_test/flutter_test.dart';
import 'package:screen/main.dart';

void main() {
  testWidgets('the app starts and says that nothing is built yet', (
    tester,
  ) async {
    await tester.pumpWidget(const ScreenApp());
    expect(find.textContaining('not built yet'), findsOneWidget);
  });
}
