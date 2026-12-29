import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;

/// Profile PIN crypto, ported from the React app's `services/profilePin.ts`.
///
/// Only a derived value is ever stored — never the PIN itself. New PINs use
/// PBKDF2-HMAC-SHA-256 with a per-PIN random salt; `verifyPin` still accepts the
/// old single SHA-256 digest so existing profiles keep unlocking, and the caller
/// re-hashes to the new format on a successful legacy unlock.
const int kPinPbkdf2Iterations = 210000;
const String _pbkdf2Prefix = 'pbkdf2\$';
const String _legacySaltPrefix = 'praha-pin:';
const int _saltBytes = 16;

String _toHex(List<int> bytes) => bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

Uint8List? _fromHex(String hex) {
  if (!RegExp(r'^[0-9a-f]*$').hasMatch(hex) || hex.length.isOdd) return null;
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i += 1) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _derive(String pin, List<int> salt, int iterations) {
  final derivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
    ..init(pc.Pbkdf2Parameters(Uint8List.fromList(salt), iterations, 32));
  final key = derivator.process(Uint8List.fromList(utf8.encode(pin)));
  return _toHex(key);
}

String _legacyHash(String pin) => _toHex(crypto.sha256.convert(utf8.encode('$_legacySaltPrefix$pin')).bytes);

final Random _random = Random.secure();

/// Hashes a PIN for storage as `pbkdf2$<iterations>$<saltHex>$<hashHex>`.
String hashPin(String pin, {int iterations = kPinPbkdf2Iterations}) {
  final salt = Uint8List.fromList(List<int>.generate(_saltBytes, (_) => _random.nextInt(256)));
  final hash = _derive(pin, salt, iterations);
  return '$_pbkdf2Prefix$iterations\$${_toHex(salt)}\$$hash';
}

/// True when a stored value uses the stretched format rather than the legacy digest.
bool isPbkdf2Hash(String? stored) => stored != null && stored.startsWith(_pbkdf2Prefix);

bool _timingSafeEqualHex(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i += 1) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// Checks a PIN against a stored value, accepting both formats. A malformed
/// stored value returns false instead of throwing, so a corrupted profile cannot
/// lock the app in the PIN screen.
bool verifyPin(String pin, String? stored) {
  if (stored == null || stored.isEmpty) return false;
  if (!stored.startsWith(_pbkdf2Prefix)) {
    return _timingSafeEqualHex(_legacyHash(pin), stored);
  }
  final parts = stored.split('\$');
  // pbkdf2 $ iterations $ salt $ hash
  if (parts.length != 4) return false;
  final iterations = int.tryParse(parts[1]);
  final salt = _fromHex(parts[2]);
  final expected = parts[3];
  if (iterations == null || iterations <= 0 || salt == null || expected.isEmpty) return false;
  return _timingSafeEqualHex(_derive(pin, salt, iterations), expected);
}
