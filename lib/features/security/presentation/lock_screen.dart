import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/features/security/presentation/lock_controller.dart';

/// Full-screen flat PIN & biometric lock screen.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, this.onUnlocked});

  final VoidCallback? onUnlocked;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _enteredPin = '';
  bool _triedAutoBiometric = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybePromptBiometricOnLaunch();
    });
  }

  Future<void> _maybePromptBiometricOnLaunch() async {
    if (_triedAutoBiometric || !mounted) return;
    _triedAutoBiometric = true;
    final lockState = ref.read(appLockProvider);
    if (lockState.biometricEnabled && lockState.isLocked) {
      await _triggerBiometrics();
    }
  }

  Future<void> _triggerBiometrics() async {
    final unlocked =
        await ref.read(appLockProvider.notifier).unlockWithBiometrics();
    if (unlocked && mounted) {
      widget.onUnlocked?.call();
    }
  }

  void _onDigitTap(String digit) {
    final lockState = ref.read(appLockProvider);
    if (lockState.isAuthenticating || _enteredPin.length >= 6) return;

    setState(() {
      _enteredPin += digit;
    });

    if (_enteredPin.length == lockState.pinLength) {
      _submitPin();
    }
  }

  void _onBackspace() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
    });
  }

  Future<void> _submitPin() async {
    if (_enteredPin.length < 4) return;
    final pinToVerify = _enteredPin;
    final unlocked =
        await ref.read(appLockProvider.notifier).unlockWithPin(pinToVerify);
    if (!mounted) return;

    if (unlocked) {
      setState(() => _enteredPin = '');
      widget.onUnlocked?.call();
    } else {
      setState(() => _enteredPin = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final lockState = ref.watch(appLockProvider);
    final dotCount = lockState.pinLength.clamp(4, 6);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.pageHorizontalPadding,
            vertical: 24,
          ),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 64,
                height: 64,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: Image.asset(
                  'assets/images/rupeeledger_mark.png',
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 18),
              Text('Unlock RupeeLedger', style: textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                'Enter your $dotCount-digit PIN to continue',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < dotCount; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < _enteredPin.length
                            ? colors.accent
                            : Colors.transparent,
                        border: Border.all(
                          color: lockState.errorMessage != null
                              ? colors.expense
                              : (i < _enteredPin.length
                                  ? colors.accent
                                  : colors.border),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 22,
                child: lockState.errorMessage != null
                    ? Text(
                        lockState.errorMessage!,
                        style: TextStyle(
                          color: colors.expense,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    : null,
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Column(
                  children: [
                    _KeypadRow(
                      digits: const ['1', '2', '3'],
                      onDigitTap: _onDigitTap,
                    ),
                    const SizedBox(height: 12),
                    _KeypadRow(
                      digits: const ['4', '5', '6'],
                      onDigitTap: _onDigitTap,
                    ),
                    const SizedBox(height: 12),
                    _KeypadRow(
                      digits: const ['7', '8', '9'],
                      onDigitTap: _onDigitTap,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: lockState.biometricEnabled
                              ? _KeypadActionButton(
                                  icon: Icons.fingerprint,
                                  tooltip: 'Unlock with Biometrics',
                                  onTap: lockState.isAuthenticating
                                      ? null
                                      : _triggerBiometrics,
                                )
                              : const SizedBox(height: 60),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _KeypadDigitButton(
                            digit: '0',
                            onTap: () => _onDigitTap('0'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _KeypadActionButton(
                            icon: Icons.backspace_outlined,
                            tooltip: 'Backspace',
                            onTap: _onBackspace,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeypadRow extends StatelessWidget {
  const _KeypadRow({
    required this.digits,
    required this.onDigitTap,
  });

  final List<String> digits;
  final ValueChanged<String> onDigitTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < digits.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: _KeypadDigitButton(
              digit: digits[i],
              onTap: () => onDigitTap(digits[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _KeypadDigitButton extends StatelessWidget {
  const _KeypadDigitButton({
    required this.digit,
    required this.onTap,
  });

  final String digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 60,
          child: Center(
            child: Text(
              digit,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeypadActionButton extends StatelessWidget {
  const _KeypadActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return Material(
      color: colors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            height: 60,
            child: Center(
              child: Icon(icon, size: 24, color: colors.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}
