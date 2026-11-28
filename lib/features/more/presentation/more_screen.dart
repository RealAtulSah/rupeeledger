import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/router/app_router.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';

/// Settings & tools hub for Accounts, Categories, SMS Inbox, Security, Backup,
/// and Theme Mode preference persisted in [AppSettings].
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final settingsAsync = ref.watch(appSettingsProvider);
    final pendingSmsCount = ref.watch(pendingSmsCountProvider).value ?? 0;
    final currentThemeMode = settingsAsync.value?.themeMode ?? 'system';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const RupeeScaffoldHeader(
              title: 'More',
              subtitle: 'Accounts, automation, security, and appearance',
            ),
            Padding(
              padding: AppTheme.horizontalPagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ledger Management',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  FlatCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _NavRow(
                          icon: Icons.account_balance_wallet_outlined,
                          title: 'Accounts & Cards',
                          subtitle: 'Cash, Bank, UPI, Credit Cards, and Wallets',
                          onTap: () => context.push(AppRoutes.accounts),
                        ),
                        Divider(height: 1, color: colors.border),
                        _NavRow(
                          icon: Icons.category_outlined,
                          title: 'Categories',
                          subtitle: 'Customize income & expense categories',
                          onTap: () => context.push(AppRoutes.categories),
                        ),
                        Divider(height: 1, color: colors.border),
                        _NavRow(
                          icon: Icons.sms_outlined,
                          title: 'Bank & UPI SMS Inbox',
                          subtitle: '100% on-device SMS detection queue',
                          trailing: pendingSmsCount > 0
                              ? SemanticBadge(
                                  label: '$pendingSmsCount pending',
                                  tone: SemanticTone.warning,
                                  compact: true,
                                )
                              : null,
                          onTap: () => context.push(AppRoutes.smsInbox),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Security & Data',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  FlatCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _NavRow(
                          icon: Icons.shield_outlined,
                          title: 'Security & App Lock',
                          subtitle: 'PIN, biometrics, auto-lock, screenshot lock',
                          onTap: () => context.push(AppRoutes.securitySettings),
                        ),
                        Divider(height: 1, color: colors.border),
                        _NavRow(
                          icon: Icons.download_outlined,
                          title: 'Backup, Restore & Export',
                          subtitle: 'Full JSON backup, CSV ledger, PDF statement',
                          onTap: () => context.push(AppRoutes.backupExport),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Appearance',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  FlatCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Theme Mode',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Flat minimalist light and dark surfaces',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'system',
                              icon: Icon(Icons.brightness_auto_outlined, size: 17),
                              label: Text('System'),
                            ),
                            ButtonSegment(
                              value: 'light',
                              icon: Icon(Icons.light_mode_outlined, size: 17),
                              label: Text('Light'),
                            ),
                            ButtonSegment(
                              value: 'dark',
                              icon: Icon(Icons.dark_mode_outlined, size: 17),
                              label: Text('Dark'),
                            ),
                          ],
                          selected: {
                            if (currentThemeMode == 'light' ||
                                currentThemeMode == 'dark')
                              currentThemeMode
                            else
                              'system',
                          },
                          onSelectionChanged: (selection) =>
                              _updateThemeMode(ref, selection.first),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FlatCard(
                    child: Row(
                      children: [
                        Container(
                          width: 64,
                          height: 52,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.border),
                          ),
                          child: Image.asset(
                            'assets/images/rupeeledger_logo.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'RupeeLedger',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Offline-first personal ledger • v1.0.0',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _updateThemeMode(WidgetRef ref, String mode) async {
    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now();
    final updated = await (db.update(db.appSettings)
          ..where((s) => s.id.equals(1)))
        .write(
      AppSettingsCompanion(
        themeMode: Value(mode),
        updatedAt: Value(now),
      ),
    );
    if (updated == 0) {
      await db.into(db.appSettings).insert(
            AppSettingsCompanion.insert(
              id: const Value(1),
              themeMode: Value(mode),
              updatedAt: now,
            ),
          );
    }
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: colors.border),
              ),
              child: Icon(icon, size: 19, color: colors.textPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 20, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}
