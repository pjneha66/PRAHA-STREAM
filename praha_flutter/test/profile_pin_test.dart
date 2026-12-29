import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/profile_pin.dart';

void main() {
  test('hashPin stores a stretched value and verifyPin accepts it', () {
    final stored = hashPin('1234', iterations: 500);
    expect(isPbkdf2Hash(stored), isTrue);
    expect(stored.split('\$').length, 4);
    expect(stored.contains('1234'), isFalse);
    expect(verifyPin('1234', stored), isTrue);
    expect(verifyPin('1235', stored), isFalse);
    expect(verifyPin('', stored), isFalse);
  });

  test('verifyPin still accepts the legacy single SHA-256 digest', () {
    final legacy = crypto.sha256.convert(utf8.encode('praha-pin:4321')).toString();
    expect(isPbkdf2Hash(legacy), isFalse);
    expect(verifyPin('4321', legacy), isTrue);
    expect(verifyPin('1111', legacy), isFalse);
  });

  test('a malformed or empty stored value fails closed instead of throwing', () {
    expect(verifyPin('1234', null), isFalse);
    expect(verifyPin('1234', ''), isFalse);
    expect(verifyPin('1234', 'pbkdf2\$oops'), isFalse);
    expect(verifyPin('1234', 'pbkdf2\$0\$abcd\$ef'), isFalse);
    expect(verifyPin('1234', 'pbkdf2\$100\$zz\$ef'), isFalse);
  });
}
