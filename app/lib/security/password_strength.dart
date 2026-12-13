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

// Estimates how hard a room password is to guess (record 0006), entirely
// on the device.
//
// The idea: an attacker does not try every combination of characters; they
// try well-known passwords and words first, then simple patterns. So the
// password is split into pieces, each piece is priced at how many guesses
// it would take to hit it that way, and the prices are added up as "bits"
// (each bit doubles the number of guesses).

import 'dart:math';

/// How strong a password is, as shown by the bar under the password field.
enum PasswordLevel {
  /// Nothing typed: the room will be open.
  none,

  /// Red: found quickly by anyone trying common passwords.
  weak,

  /// Orange: better, but a determined guesser gets there.
  fair,

  /// Green: good for a room.
  good,

  /// Blue: strong.
  strong,
}

class PasswordStrength {
  const PasswordStrength(this.bits, this.level);

  /// Estimated guesses needed, as a power of two.
  final double bits;
  final PasswordLevel level;

  /// How full the bar is, from 0 to 1.
  double get fill =>
      level == PasswordLevel.none ? 0 : max(0.08, min(1, bits / strongBits));

  static const fairBits = 28.0;
  static const goodBits = 40.0;
  static const strongBits = 60.0;

  static PasswordStrength of(String password) {
    if (password.isEmpty) return const PasswordStrength(0, PasswordLevel.none);
    final bits = _estimateBits(password);
    final level = bits < fairBits
        ? PasswordLevel.weak
        : bits < goodBits
        ? PasswordLevel.fair
        : bits < strongBits
        ? PasswordLevel.good
        : PasswordLevel.strong;
    return PasswordStrength(bits, level);
  }
}

double _log2(num value) => log(value) / ln2;

/// The cheapest way to build [password] from pieces, in bits.
///
/// `cost[i]` is the cheapest price of the first `i` characters. For every
/// position, each kind of piece that can start there is tried; this is
/// "dynamic programming": the answer is built from answers to smaller
/// versions of the same question.
double _estimateBits(String password) {
  final chars = password.runes.toList();
  final n = chars.length;
  final pool = _poolSize(chars);
  final lower = String.fromCharCodes(chars).toLowerCase().runes.toList();
  final plain = lower.map(_unLeet).toList();

  final cost = List<double>.filled(n + 1, double.infinity);
  cost[0] = 0;
  for (var start = 0; start < n; start++) {
    if (cost[start] == double.infinity) continue;
    void offer(int end, double bits) {
      if (cost[start] + bits < cost[end]) cost[end] = cost[start] + bits;
    }

    // One character on its own, guessed from the whole character set.
    offer(start + 1, _log2(pool));

    for (var end = start + 3; end <= n; end++) {
      // A well-known password or word, maybe with capitals or look-alike
      // symbols: priced by its place in the list, plus a little for the
      // variations. Looked up as typed (lower case) and with the look-alikes
      // undone, because lists contain both "123456" and "password".
      final lowered = lower.sublist(start, end);
      final asTyped = _commonRank[String.fromCharCodes(lowered)];
      final unswapped =
          _commonRank[String.fromCharCodes(plain.sublist(start, end))];
      final capitals = _sameList(chars.sublist(start, end), lowered) ? 0 : 1;
      if (asTyped != null) offer(end, _log2(asTyped + 2) + capitals);
      if (unswapped != null) offer(end, _log2(unswapped + 2) + capitals + 1);
      // The same character over and over: "aaaa", "1111".
      if (_isRepeat(chars, start, end)) {
        offer(end, _log2(pool) + _log2(end - start));
      }
      // A run up or down the alphabet, digits or a keyboard row.
      if (_isSequence(lower, start, end)) {
        offer(end, _log2(pool) + _log2(end - start) + 1);
      }
    }
    // A year such as 1987 or 2026.
    if (start + 4 <= n) {
      final year = int.tryParse(
        String.fromCharCodes(chars.sublist(start, start + 4)),
      );
      if (year != null && year >= 1900 && year <= 2099) offer(start + 4, 8);
    }
  }
  return cost[n];
}

int _poolSize(List<int> chars) {
  var lower = false, upper = false, digit = false, symbol = false;
  var other = false;
  for (final c in chars) {
    if (c >= 0x61 && c <= 0x7a) {
      lower = true;
    } else if (c >= 0x41 && c <= 0x5a) {
      upper = true;
    } else if (c >= 0x30 && c <= 0x39) {
      digit = true;
    } else if (c < 0x80) {
      symbol = true;
    } else {
      other = true;
    }
  }
  return (lower ? 26 : 0) +
      (upper ? 26 : 0) +
      (digit ? 10 : 0) +
      (symbol ? 33 : 0) +
      (other ? 100 : 0);
}

/// Undoes common "leet" swaps such as @ for a and 0 for o.
int _unLeet(int c) => switch (String.fromCharCode(c)) {
  '@' || '4' => 0x61, // a
  '8' => 0x62, // b
  '3' => 0x65, // e
  '6' || '9' => 0x67, // g
  '1' || '!' || '|' => 0x69, // i
  '0' => 0x6f, // o
  r'$' || '5' => 0x73, // s
  '7' || '+' => 0x74, // t
  '2' => 0x7a, // z
  _ => c,
};

bool _sameList(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _isRepeat(List<int> chars, int start, int end) {
  for (var i = start + 1; i < end; i++) {
    if (chars[i] != chars[start]) return false;
  }
  return true;
}

const _rows = [
  'abcdefghijklmnopqrstuvwxyz',
  '01234567890',
  'qwertyuiop',
  'asdfghjkl',
  'zxcvbnm',
  'qwertzuiop', // German keyboards
  'azertyuiop', // French keyboards
  '1qaz2wsx3edc4rfv5tgb6yhn7ujm8ik9ol0p',
];

bool _isSequence(List<int> lower, int start, int end) {
  final piece = String.fromCharCodes(lower.sublist(start, end));
  final reversed = String.fromCharCodes(lower.sublist(start, end).reversed);
  return _rows.any((row) => row.contains(piece) || row.contains(reversed));
}

/// Well-known passwords and words, most common first. Written in lower case
/// without leet swaps; the estimate undoes those before looking here.
final Map<String, int> _commonRank = {
  for (final (index, word) in _common.indexed) word: index,
};

const _common = [
  '123456',
  'password',
  '12345678',
  'qwerty',
  '123456789',
  '12345',
  '1234',
  '111111',
  '1234567',
  'dragon',
  '123123',
  'baseball',
  'abc123',
  'football',
  'monkey',
  'letmein',
  'shadow',
  'master',
  '696969',
  'mustang',
  '666666',
  'qwertyuiop',
  '123321',
  '1234567890',
  'superman',
  '654321',
  '1qaz2wsx',
  '7777777',
  'qazwsx',
  'jordan',
  'jennifer',
  '123qwe',
  '121212',
  'killer',
  'trustno1',
  'hunter',
  'harley',
  'zxcvbnm',
  'asdfgh',
  'buster',
  'batman',
  'soccer',
  'tigger',
  'charlie',
  'robert',
  'access',
  'love',
  'iloveyou',
  'sunshine',
  'princess',
  'admin',
  'welcome',
  'login',
  'passw0rd',
  'starwars',
  'hello',
  'freedom',
  'whatever',
  'ninja',
  'azerty',
  'solo',
  'flower',
  'hottie',
  'loveme',
  'zaq1zaq1',
  'michael',
  'secret',
  'pass',
  'test',
  'guest',
  'root',
  'user',
  'default',
  'changeme',
  'administrator',
  'computer',
  'internet',
  'samsung',
  'android',
  'apple',
  'google',
  'iphone',
  'pokemon',
  'minecraft',
  'roblox',
  'fortnite',
  'cookie',
  'cheese',
  'chocolate',
  'summer',
  'winter',
  'spring',
  'autumn',
  'monday',
  'friday',
  'sunday',
  'january',
  'december',
  'orange',
  'banana',
  'purple',
  'yellow',
  'silver',
  'golden',
  'diamond',
  'angel',
  'baby',
  'family',
  'friend',
  'friends',
  'forever',
  'happy',
  'lucky',
  'money',
  'music',
  'game',
  'gamer',
  'player',
  'hacker',
  'matrix',
  'phoenix',
  'tiger',
  'lion',
  'eagle',
  'wolf',
  'bear',
  'dog',
  'cat',
  'puppy',
  'kitty',
  'horse',
  'thomas',
  'daniel',
  'andrew',
  'joshua',
  'jessica',
  'ashley',
  'anna',
  'maria',
  'alex',
  'max',
  'sam',
  'nicole',
  'hannah',
  'secure',
  'private',
  'qwerty123',
  'password1',
  'password123',
  'admin123',
  'welcome1',
  'letmein1',
  'abcd1234',
  'aa123456',
  'p@ssword',
  'mypassword',
  'nopassword',
  'temp',
  'temp123',
  'demo',
  'office',
  'home',
  'house',
  'school',
  'work',
  'wifi',
  'router',
  'network',
  'screen',
  'share',
  'room',
  'meeting',
  'stream',
  'video',
  'chat',
  'party',
  'hello123',
  'zxcvbn',
  'asdf',
  'qwer',
  'abc',
  'abcd',
  'abcdef',
  'aaaaaa',
  '000000',
  '112233',
  '159753',
  '987654321',
];
