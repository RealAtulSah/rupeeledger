import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/utils/security_hash.dart';

/// Auto-lock timeout values persisted in `AppSettings.autoLockSeconds`.
class AutoLockTimeouts {
  AutoLockTimeouts._();

  static const int immediate = 0;
  static const int thirtySeconds = 30;
  static const int oneMinute = 60;
  static const int fiveMinutes = 300;
  static const int never = -1;

  static const List<({int seconds, String label})> options = [
    (seconds: immediate, label: 'Immediate'),
    (seconds: thirtySeconds, label: '30s'),
    (seconds: oneMinute, label: '1m'),
    (seconds: fiveMinutes, label: '5m'),
    (seconds: never, label: 'Never'),
  ];

  static String labelFor(int seconds) {
    for (final option in options) {
      if (option.seconds == seconds) return option.label;
    }
    return '${seconds}s';
  }
}

/// Manages salted SHA-256 PIN storage in [FlutterSecureStorage], biometric
/// authentication via [LocalAuthentication], Android `FLAG_SECURE` screen
/// protection via `MethodChannel`, and `AppSettings` security flags.
class SecurityService {
  SecurityService(
    this._db, {
    FlutterSecureStorage? secureStorage,
    LocalAuthentication? localAuth,
  })  : _storage = secureStorage ?? const FlutterSecureStorage(),
        _localAuth = localAuth ?? LocalAuthentication();

  static const MethodChannel _securityChannel =
      MethodChannel('com.rupeeledger.app/security');

  static const String _pinSaltKey = 'rupeeledger_pin_salt';
  static const String _pinHashKey = 'rupeeledger_pin_hash';
  static const String _pinLengthKey = 'rupeeledger_pin_length';

  final AppDatabase _db;
  final FlutterSecureStorage _storage;
  final LocalAuthentication _localAuth;

  /// Validates a PIN format (strictly 4 to 6 numeric digits).
  static bool isValidPinFormat(String pin) {
    return RegExp(r'^[0-9]{4,6}$').hasMatch(pin);
  }

  /// Reads the singleton [AppSetting] row.
  Future<AppSetting?> loadSettings() {
    return (_db.select(_db.appSettings)..where((s) => s.id.equals(1)))
        .getSingleOrNull();
  }

  /// Returns whether a PIN hash & salt are stored in secure storage.
  Future<bool> hasPin() async {
    final salt = await _storage.read(key: _pinSaltKey);
    final hash = await _storage.read(key: _pinHashKey);
    return salt != null &&
        salt.isNotEmpty &&
        hash != null &&
        hash.isNotEmpty;
  }

  /// Returns the configured PIN length (4..6), defaulting to 4 if unset.
  Future<int> getPinLength() async {
    final raw = await _storage.read(key: _pinLengthKey);
    final parsed = int.tryParse(raw ?? '');
    if (parsed != null && parsed >= 4 && parsed <= 6) {
      return parsed;
    }
    return 4;
  }

  /// Saves a new salted SHA-256 PIN record and enables PIN lock in settings.
  Future<void> setPin(String pin) async {
    if (!isValidPinFormat(pin)) {
      throw ArgumentError('PIN must be 4 to 6 numeric digits.');
    }
    final record = SecurityHash.createPinRecord(pin);
    await _storage.write(key: _pinSaltKey, value: record.salt);
    await _storage.write(key: _pinHashKey, value: record.hash);
    await _storage.write(key: _pinLengthKey, value: pin.length.toString());

    await _updateSettings(
      AppSettingsCompanion(
        pinEnabled: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Verifies [pin] against the stored salted SHA-256 hash in constant time.
  Future<bool> verifyPin(String pin) async {
    if (pin.isEmpty) return false;
    final salt = await _storage.read(key: _pinSaltKey);
    final expectedHash = await _storage.read(key: _pinHashKey);
    if (salt == null || expectedHash == null) return false;
    return SecurityHash.verifyPin(
      pin: pin,
      salt: salt,
      expectedHash: expectedHash,
    );
  }

  /// Removes stored PIN credentials and disables PIN & biometric lock.
  Future<void> clearPin() async {
    await _storage.delete(key: _pinSaltKey);
    await _storage.delete(key: _pinHashKey);
    await _storage.delete(key: _pinLengthKey);

    await _updateSettings(
      AppSettingsCompanion(
        pinEnabled: const Value(false),
        biometricEnabled: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Returns true if the device supports biometrics or device credentials.
  Future<bool> isBiometricSupported() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final deviceSupported = await _localAuth.isDeviceSupported();
      return canCheck || deviceSupported;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Returns enrolled biometric types (fingerprint, face, strong, weak).
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _localAuth.getAvailableBiometrics();
    } on PlatformException {
      return const <BiometricType>[];
    } on MissingPluginException {
      return const <BiometricType>[];
    }
  }

  /// Prompts the OS biometric / device credential sheet.
  Future<bool> authenticateWithBiometrics({
    String reason = 'Authenticate to unlock RupeeLedger',
    bool biometricOnly = false,
  }) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: biometricOnly,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Updates the biometric toggle in `AppSettings`.
  Future<void> setBiometricEnabled(bool enabled) async {
    await _updateSettings(
      AppSettingsCompanion(
        biometricEnabled: Value(enabled),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Updates `AppSettings.autoLockSeconds`.
  Future<void> setAutoLockSeconds(int seconds) async {
    await _updateSettings(
      AppSettingsCompanion(
        autoLockSeconds: Value(seconds),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Enables or disables Android `WindowManager.LayoutParams.FLAG_SECURE`
  /// via `MethodChannel('com.rupeeledger.app/security')` and persists setting.
  Future<void> setScreenshotProtection(
    bool enabled, {
    bool persist = true,
  }) async {
    try {
      await _securityChannel.invokeMethod<void>(
        'setScreenshotProtection',
        <String, dynamic>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Safe no-op in non-Android test environments.
    } on PlatformException {
      // Ignore if window unavailable.
    }
    if (persist) {
      await _updateSettings(
        AppSettingsCompanion(
          screenshotProtection: Value(enabled),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  Future<void> _updateSettings(AppSettingsCompanion companion) async {
    final existing = await loadSettings();
    if (existing == null) {
      await _db.into(_db.appSettings).insert(
            AppSettingsCompanion.insert(
              id: const Value(1),
              pinEnabled: companion.pinEnabled,
              biometricEnabled: companion.biometricEnabled,
              autoLockSeconds: companion.autoLockSeconds,
              screenshotProtection: companion.screenshotProtection,
              updatedAt: DateTime.now(),
            ),
            mode: InsertMode.insertOrReplace,
          );
      return;
    }
    await (_db.update(_db.appSettings)..where((s) => s.id.equals(1)))
        .write(companion);
  }
}

final securityServiceProvider = Provider<SecurityService>((ref) {
  return SecurityService(ref.watch(appDatabaseProvider));
});
