import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/security/data/security_service.dart';
import 'package:rupeeledger/features/security/presentation/lock_controller.dart';

/// Settings screen for PIN setup/change/removal, biometric unlock, auto-lock
/// timeout, and Android `FLAG_SECURE` screenshot protection.
class SecuritySettingsScreen extends ConsumerStatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  ConsumerState<SecuritySettingsScreen> createState() =>
      _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState
    extends ConsumerState<SecuritySettingsScreen> {
  bool _biometricSupported = false;

  @override
  void initState() {
    super.initState();
    _checkBiometrics();
  }

  Future<void> _checkBiometrics() async {
    final supported =
        await ref.read(securityServiceProvider).isBiometricSupported();
    if (mounted) {
      setState(() => _biometricSupported = supported);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final lockState = ref.watch(appLockProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Security & Privacy')),
      body: ListView(
        padding: AppTheme.pagePadding,
        children: [
          FlatCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('App PIN Lock', style: textTheme.titleMedium),
                          const SizedBox(height: 3),
                          Text(
                            lockState.pinEnabled
                                ? '${lockState.pinLength}-digit salted SHA-256 PIN active'
                                : 'Protect your ledger with a 4–6 digit PIN',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    SemanticBadge(
                      label: lockState.pinEnabled ? 'Enabled' : 'Off',
                      tone: lockState.pinEnabled
                          ? SemanticTone.income
                          : SemanticTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (!lockState.pinEnabled)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _openPinSetupDialog(isChange: false),
                      child: const Text('Set Up PIN'),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _openPinSetupDialog(isChange: true),
                          child: const Text('Change PIN'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _confirmRemovePin,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.expense,
                            side: BorderSide(color: colors.expense),
                          ),
                          child: const Text('Remove PIN'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FlatCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  value: lockState.biometricEnabled,
                  onChanged: lockState.pinEnabled && _biometricSupported
                      ? (enabled) => _toggleBiometric(enabled)
                      : null,
                  title: Text('Biometric Unlock', style: textTheme.titleSmall),
                  subtitle: Text(
                    !_biometricSupported
                        ? 'Biometric hardware not available on this device'
                        : (!lockState.pinEnabled
                            ? 'Set up an App PIN first to enable biometrics'
                            : 'Unlock quickly with fingerprint or face unlock'),
                    style: textTheme.bodySmall,
                  ),
                ),
                Divider(height: 1, color: colors.border),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Auto-Lock Timeout', style: textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text(
                        'Lock RupeeLedger automatically after leaving the app',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in AutoLockTimeouts.options)
                            ChoiceChip(
                              label: Text(option.label),
                              selected:
                                  lockState.autoLockSeconds == option.seconds,
                              onSelected: lockState.pinEnabled
                                  ? (_) => ref
                                      .read(appLockProvider.notifier)
                                      .setAutoLockSeconds(option.seconds)
                                  : null,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.border),
                SwitchListTile(
                  value: lockState.screenshotProtection,
                  onChanged: (enabled) async {
                    await ref
                        .read(appLockProvider.notifier)
                        .setScreenshotProtection(enabled);
                    if (mounted) {
                      _showSnack(
                        enabled
                            ? 'Screenshot & recents preview protection enabled.'
                            : 'Screenshot protection disabled.',
                      );
                    }
                  },
                  title: Text(
                    'Screenshot Protection',
                    style: textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    'Blocks screenshots and hides balances in app switcher (FLAG_SECURE)',
                    style: textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleBiometric(bool enabled) async {
    if (enabled) {
      final authenticated = await ref
          .read(securityServiceProvider)
          .authenticateWithBiometrics(
            reason: 'Verify biometrics to enable fingerprint/face unlock',
          );
      if (!authenticated) {
        if (mounted) {
          _showSnack('Biometric verification cancelled or failed.');
        }
        return;
      }
    }
    await ref.read(appLockProvider.notifier).setBiometricEnabled(enabled);
  }

  Future<void> _openPinSetupDialog({required bool isChange}) async {
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(isChange ? 'Change App PIN' : 'Set Up App PIN'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isChange) ...[
                    TextField(
                      controller: currentController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'Current PIN',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: newController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: 'New PIN (4–6 digits)',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New PIN',
                      counterText: '',
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: context.rupeeColors.expense,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    if (isChange) {
                      final ok = await ref
                          .read(securityServiceProvider)
                          .verifyPin(currentController.text.trim());
                      if (!ok) {
                        setDialogState(
                          () => errorText = 'Current PIN is incorrect.',
                        );
                        return;
                      }
                    }
                    final nextPin = newController.text.trim();
                    final confirmPin = confirmController.text.trim();
                    if (!SecurityService.isValidPinFormat(nextPin)) {
                      setDialogState(
                        () => errorText = 'PIN must be 4 to 6 numeric digits.',
                      );
                      return;
                    }
                    if (nextPin != confirmPin) {
                      setDialogState(() => errorText = 'PINs do not match.');
                      return;
                    }
                    await ref
                        .read(appLockProvider.notifier)
                        .setupOrChangePin(nextPin);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                  child: const Text('Save PIN'),
                ),
              ],
            );
          },
        );
      },
    );

    currentController.dispose();
    newController.dispose();
    confirmController.dispose();

    if (saved == true && mounted) {
      _showSnack(isChange ? 'App PIN updated.' : 'App PIN enabled.');
    }
  }

  Future<void> _confirmRemovePin() async {
    final pinController = TextEditingController();
    String? errorText;

    final removed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Remove App PIN'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter your current PIN to disable PIN and biometric lock.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pinController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: 'Current PIN',
                      counterText: '',
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: context.rupeeColors.expense,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final ok = await ref
                        .read(securityServiceProvider)
                        .verifyPin(pinController.text.trim());
                    if (!ok) {
                      setDialogState(() => errorText = 'Incorrect PIN.');
                      return;
                    }
                    await ref.read(appLockProvider.notifier).removePin();
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                  child: const Text('Remove'),
                ),
              ],
            );
          },
        );
      },
    );

    pinController.dispose();
    if (removed == true && mounted) {
      _showSnack('App PIN removed.');
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
