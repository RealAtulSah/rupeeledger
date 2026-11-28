import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/features/security/data/security_service.dart';

/// Immutable lock state managed by [AppLockNotifier].
@immutable
class AppLockState {
  const AppLockState({
    this.isInitialized = false,
    this.isLocked = false,
    this.pinEnabled = false,
    this.biometricEnabled = false,
    this.autoLockSeconds = AutoLockTimeouts.immediate,
    this.screenshotProtection = false,
    this.pinLength = 4,
    this.lastPausedAt,
    this.isAuthenticating = false,
    this.failedAttempts = 0,
    this.errorMessage,
  });

  final bool isInitialized;
  final bool isLocked;
  final bool pinEnabled;
  final bool biometricEnabled;
  final int autoLockSeconds;
  final bool screenshotProtection;
  final int pinLength;
  final DateTime? lastPausedAt;
  final bool isAuthenticating;
  final int failedAttempts;
  final String? errorMessage;

  AppLockState copyWith({
    bool? isInitialized,
    bool? isLocked,
    bool? pinEnabled,
    bool? biometricEnabled,
    int? autoLockSeconds,
    bool? screenshotProtection,
    int? pinLength,
    DateTime? lastPausedAt,
    bool clearLastPausedAt = false,
    bool? isAuthenticating,
    int? failedAttempts,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AppLockState(
      isInitialized: isInitialized ?? this.isInitialized,
      isLocked: isLocked ?? this.isLocked,
      pinEnabled: pinEnabled ?? this.pinEnabled,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
      screenshotProtection: screenshotProtection ?? this.screenshotProtection,
      pinLength: pinLength ?? this.pinLength,
      lastPausedAt:
          clearLastPausedAt ? null : (lastPausedAt ?? this.lastPausedAt),
      isAuthenticating: isAuthenticating ?? this.isAuthenticating,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Riverpod [Notifier] managing app lock status, lifecycle auto-lock timeouts,
/// PIN verification, biometric unlock, and screen protection synchronization.
class AppLockNotifier extends Notifier<AppLockState> {
  @override
  AppLockState build() {
    Future.microtask(initialize);
    return const AppLockState();
  }

  SecurityService get _service => ref.read(securityServiceProvider);

  /// Loads security settings + PIN state on startup and applies `FLAG_SECURE`.
  Future<void> initialize() async {
    final settings = await _service.loadSettings();
    final hasPin = await _service.hasPin();
    final pinLength = await _service.getPinLength();

    final pinActive = (settings?.pinEnabled ?? false) && hasPin;
    final biometricActive =
        pinActive && (settings?.biometricEnabled ?? false);
    final autoLockSeconds =
        settings?.autoLockSeconds ?? AutoLockTimeouts.immediate;
    final screenProtection = settings?.screenshotProtection ?? false;

    await _service.setScreenshotProtection(screenProtection, persist: false);

    state = state.copyWith(
      isInitialized: true,
      isLocked: pinActive,
      pinEnabled: pinActive,
      biometricEnabled: biometricActive,
      autoLockSeconds: autoLockSeconds,
      screenshotProtection: screenProtection,
      pinLength: pinLength,
      clearError: true,
    );
  }

  /// Call when the app moves to background (`AppLifecycleState.paused`).
  void onAppPaused() {
    if (!state.pinEnabled) return;
    final now = DateTime.now();
    final shouldLockImmediately =
        state.autoLockSeconds == AutoLockTimeouts.immediate;
    state = state.copyWith(
      lastPausedAt: now,
      isLocked: shouldLockImmediately ? true : state.isLocked,
    );
  }

  /// Call when the app returns to foreground (`AppLifecycleState.resumed`).
  void onAppResumed() {
    if (!state.pinEnabled || state.isLocked) return;
    if (state.autoLockSeconds == AutoLockTimeouts.never) return;

    final pausedAt = state.lastPausedAt;
    if (pausedAt == null) return;

    final elapsedSeconds = DateTime.now().difference(pausedAt).inSeconds;
    if (elapsedSeconds >= state.autoLockSeconds) {
      state = state.copyWith(
        isLocked: true,
        clearLastPausedAt: true,
        clearError: true,
      );
    }
  }

  /// Verifies [pin] against the salted SHA-256 hash and unlocks if valid.
  Future<bool> unlockWithPin(String pin) async {
    if (state.isAuthenticating) return false;
    state = state.copyWith(isAuthenticating: true, clearError: true);

    final valid = await _service.verifyPin(pin);
    if (valid) {
      state = state.copyWith(
        isLocked: false,
        isAuthenticating: false,
        failedAttempts: 0,
        clearLastPausedAt: true,
        clearError: true,
      );
      return true;
    }

    final attempts = state.failedAttempts + 1;
    state = state.copyWith(
      isAuthenticating: false,
      failedAttempts: attempts,
      errorMessage: 'Incorrect PIN. Please try again.',
    );
    return false;
  }

  /// Triggers OS biometric prompt and unlocks if authenticated.
  Future<bool> unlockWithBiometrics() async {
    if (!state.biometricEnabled || state.isAuthenticating) return false;
    state = state.copyWith(isAuthenticating: true, clearError: true);

    final success = await _service.authenticateWithBiometrics();
    if (success) {
      state = state.copyWith(
        isLocked: false,
        isAuthenticating: false,
        failedAttempts: 0,
        clearLastPausedAt: true,
        clearError: true,
      );
      return true;
    }

    state = state.copyWith(
      isAuthenticating: false,
      errorMessage: 'Biometric authentication did not succeed.',
    );
    return false;
  }

  /// Locks the app immediately if a PIN is configured.
  void lockNow() {
    if (!state.pinEnabled) return;
    state = state.copyWith(isLocked: true, clearError: true);
  }

  /// Sets or updates the 4-6 digit PIN and refreshes lock state.
  Future<void> setupOrChangePin(String newPin) async {
    await _service.setPin(newPin);
    state = state.copyWith(
      pinEnabled: true,
      pinLength: newPin.length,
      isLocked: false,
      failedAttempts: 0,
      clearError: true,
    );
  }

  /// Removes the PIN and disables biometric lock.
  Future<void> removePin() async {
    await _service.clearPin();
    state = state.copyWith(
      pinEnabled: false,
      biometricEnabled: false,
      isLocked: false,
      failedAttempts: 0,
      clearLastPausedAt: true,
      clearError: true,
    );
  }

  /// Enables or disables biometric unlock.
  Future<void> setBiometricEnabled(bool enabled) async {
    await _service.setBiometricEnabled(enabled);
    state = state.copyWith(biometricEnabled: enabled);
  }

  /// Updates the auto-lock timeout (`AutoLockTimeouts` constants).
  Future<void> setAutoLockSeconds(int seconds) async {
    await _service.setAutoLockSeconds(seconds);
    state = state.copyWith(autoLockSeconds: seconds);
  }

  /// Updates Android `FLAG_SECURE` screenshot protection.
  Future<void> setScreenshotProtection(bool enabled) async {
    await _service.setScreenshotProtection(enabled);
    state = state.copyWith(screenshotProtection: enabled);
  }
}

final appLockProvider = NotifierProvider<AppLockNotifier, AppLockState>(
  AppLockNotifier.new,
);
