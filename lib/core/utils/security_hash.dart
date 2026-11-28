import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Salted SHA-256 PIN hashing and constant-time verification utilities.
class SecurityHash {
  SecurityHash._();

  static final Random _secureRandom = Random.secure();

  /// Generates a cryptographically secure random hex salt.
  static String generateSalt({int byteLength = 16}) {
    final bytes = List<int>.generate(
      byteLength,
      (_) => _secureRandom.nextInt(256),
    );
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Computes SHA-256 hex digest of `salt:pin`.
  static String hashPin(String pin, String salt) {
    final payload = utf8.encode('$salt:$pin');
    return sha256.convert(payload).toString();
  }

  /// Creates a new salt and salted SHA-256 hash for [pin].
  static ({String salt, String hash}) createPinRecord(String pin) {
    final salt = generateSalt();
    return (salt: salt, hash: hashPin(pin, salt));
  }

  /// Verifies [pin] against [expectedHash] using [salt] in constant time.
  static bool verifyPin({
    required String pin,
    required String salt,
    required String expectedHash,
  }) {
    final computed = hashPin(pin, salt);
    if (computed.length != expectedHash.length) return false;
    var diff = 0;
    for (var i = 0; i < computed.length; i++) {
      diff |= computed.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}
