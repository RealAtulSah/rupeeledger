import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/router/app_router.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/accounts/data/accounts_providers.dart';
import 'package:rupeeledger/features/accounts/presentation/account_form_sheet.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';

/// Lists Cash, Bank, UPI, Credit Card, and Wallet accounts with Net Worth summary.
class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final allAccountsAsync = ref.watch(allAccountsProvider);
    final breakdownAsync = ref.watch(netWorthBreakdownProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            onPressed: () => setState(() => _showArchived = !_showArchived),
            icon: Icon(
              _showArchived
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAccountFormSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Account'),
      ),
      body: allAccountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Padding(
          padding: AppTheme.pagePadding,
          child: EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load accounts',
            subtitle: '$err',
          ),
        ),
        data: (accounts) {
          final active = accounts.where((a) => !a.isArchived).toList();
          final archived = accounts.where((a) => a.isArchived).toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pageHorizontalPadding,
              12,
              AppTheme.pageHorizontalPadding,
              96,
            ),
            children: [
              breakdownAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (breakdown) => FlatCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Net Worth',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      MoneyText(
                        breakdown.netWorthPaise,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: colors.border),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Assets',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 2),
                                MoneyText(
                                  breakdown.assetsPaise,
                                  tone: SemanticTone.income,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Credit Card Due',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 2),
                                MoneyText(
                                  breakdown.creditCardLiabilityPaise,
                                  tone: breakdown.creditCardLiabilityPaise > 0
                                      ? SemanticTone.expense
                                      : SemanticTone.neutral,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (active.isEmpty)
                EmptyStateCard(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'No active accounts',
                  subtitle: 'Add a cash, bank, UPI, credit card, or wallet account.',
                  actionLabel: 'Add Account',
                  onAction: () => showAccountFormSheet(context),
                )
              else ...[
                Text(
                  'Active Accounts (${active.length})',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                for (final account in active) ...[
                  _AccountTile(
                    account: account,
                    onTap: () => context.push(AppRoutes.accountDetailPath(account.id)),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              if (_showArchived && archived.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Archived (${archived.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
                const SizedBox(height: 10),
                for (final account in archived) ...[
                  _AccountTile(
                    account: account,
                    onTap: () => context.push(AppRoutes.accountDetailPath(account.id)),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.onTap,
  });

  final Account account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final isCreditCard = account.type == AccountTypes.creditCard;
    final balanceTone = account.currentBalancePaise < 0
        ? SemanticTone.expense
        : (isCreditCard ? SemanticTone.neutral : null);

    final metaParts = <String>[
      AppIconRegistry.labelForAccountType(account.type),
      if (account.institution != null && account.institution!.isNotEmpty)
        account.institution!,
      if (account.lastFour != null && account.lastFour!.isNotEmpty)
        '•••• ${account.lastFour}',
    ];

    return FlatCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.border),
            ),
            child: Icon(
              AppIconRegistry.resolve(account.iconName),
              size: 20,
              color: account.isArchived ? colors.textSecondary : colors.textPrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: account.isArchived
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                            ),
                      ),
                    ),
                    if (!account.includeInNetWorth) ...[
                      const SizedBox(width: 6),
                      const SemanticBadge(
                        label: 'Excluded',
                        tone: SemanticTone.neutral,
                        compact: true,
                      ),
                    ],
                    if (account.isArchived) ...[
                      const SizedBox(width: 6),
                      const SemanticBadge(
                        label: 'Archived',
                        tone: SemanticTone.neutral,
                        compact: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  metaParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          MoneyText(
            account.currentBalancePaise,
            tone: balanceTone,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
