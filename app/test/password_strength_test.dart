/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)
    SPDX-License-Identifier: AGPL-3.0-or-later
    https://github.com/Coffilhg/Screen
*/

// The password strength estimate behind the bar (record 0006).

import 'package:flutter_test/flutter_test.dart';
import 'package:screen/security/password_strength.dart';

void main() {
  PasswordLevel level(String password) => PasswordStrength.of(password).level;

  test('nothing typed means an open room', () {
    expect(level(''), PasswordLevel.none);
    expect(PasswordStrength.of('').fill, 0);
  });

  test('well-known passwords are weak, however they are dressed up', () {
    for (final password in [
      'admin',
      'password',
      'password123',
      'Password1',
      'P@ssw0rd!',
      '123456',
      '12345678',
      'qwerty',
      'qwertyuiop',
      'iloveyou',
      'Admin2026',
      'letmein!',
    ]) {
      expect(level(password), PasswordLevel.weak, reason: password);
    }
  });

  test('patterns are weak', () {
    for (final password in [
      'aaaaaaaaaaaa',
      'abcdefghij',
      '9876543210',
      'zxcvbnm123',
    ]) {
      expect(level(password), PasswordLevel.weak, reason: password);
    }
  });

  test('short random passwords are not strong', () {
    expect(level('k7#Q'), PasswordLevel.weak);
    expect(level('k7#Qw2'), isNot(PasswordLevel.strong));
  });

  test('longer random passwords climb through the levels', () {
    expect(level('k7#Qw2!m'), isIn([PasswordLevel.fair, PasswordLevel.good]));
    expect(
      level('xK9#mQ2vL7!p'),
      isIn([PasswordLevel.good, PasswordLevel.strong]),
    );
    expect(level('xK9#mQ2\$vL7!pR4&zT'), PasswordLevel.strong);
  });

  test('a sentence of uncommon words is strong', () {
    expect(level('plum radiator gallop whisker'), PasswordLevel.strong);
  });

  test('the bar fills as the password gets stronger', () {
    final fills = [
      'a',
      'ab3',
      'ab3#K',
      'ab3#Kq9',
      'ab3#Kq9!x',
      'ab3#Kq9!xW2',
    ].map((p) => PasswordStrength.of(p).fill).toList();
    for (var i = 1; i < fills.length; i++) {
      expect(fills[i], greaterThanOrEqualTo(fills[i - 1]));
    }
    expect(fills.first, greaterThan(0));
    expect(PasswordStrength.of('xK9#mQ2\$vL7!pR4&zT').fill, 1);
  });
}
