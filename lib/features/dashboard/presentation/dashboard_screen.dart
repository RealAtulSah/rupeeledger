import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/router/app_router.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/accounts/data/accounts_providers.dart';
import 'package:rupeeledger/features/dashboard/data/dashboard_providers.dart';
import 'package:rupeeledger/features/transactions/data/transactions_providers.dart';
import 'package:rupeeledger/features/transactions/presentation/transaction_widgets.dart';

/// Home dashboard with Net Worth, Monthly summary, Pending SMS alert,
/// Quick Actions, Upcoming Bills/EMIs, and Recent Transactions.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final now = DateTime.now();
    final breakdownAsync = ref.watch(netWorthBreakdownProvider);
    final monthlyAsync = ref.watch(monthlySummaryProvider);
    final pendingSmsAsync = ref.watch(pendingSmsCountProvider);
    final upcomingRulesAsync = ref.watch(upcomingRecurringRulesProvider);
    final recentTxAsync = ref.watch(ledgerTransactionsStreamProvider);

    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final subCategories =
        ref.watch(allSubCategoriesProvider).value ?? const <SubCategory>[];
    final accountsById = {for (final a in accounts) a.id: a};
    final categoriesById = {for (final c in categories) c.id: c};
    final subCategoriesById = {for (final s in subCategories) s.id: s};

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            RupeeScaffoldHeader(
              title: '₹ledger',
              subtitle: DateHelpers.monthTitle(now),
              leading: Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border),
                ),
                child: Image.asset(
                  'assets/images/rupeeledger_mark.png',
                  fit: BoxFit.contain,
                ),
              ),
              trailing: OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.accounts),
                icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                label: const Text('Accounts'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Padding(
              padding: AppTheme.horizontalPagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pending SMS Alert Banner
                  pendingSmsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (count) {
                      if (count <= 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: FlatCard(
                          backgroundColor: colors.warningBg,
                          borderColor: colors.warning,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onTap: () => context.push(AppRoutes.smsInbox),
                          child: Row(
                            children: [
                              Icon(
                                Icons.sms_outlined,
                                size: 20,
                                color: colors.warning,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '$count bank / UPI SMS ${count == 1 ? 'entry' : 'entries'} waiting for approval',
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: colors.warning,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right,
                                size: 20,
                                color: colors.warning,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                  // Net Worth Flat Card
                  FlatCard(
                    onTap: () => context.push(AppRoutes.accounts),
                    child: breakdownAsync.when(
                      loading: () => const SizedBox(
                        height: 84,
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (err, _) => Text('Error loading accounts: $err'),
                      data: (breakdown) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Net Worth',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              const Spacer(),
                              Icon(
                                Icons.arrow_forward_ios,
                                size: 13,
                                color: colors.textSecondary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          MoneyText(
                            breakdown.netWorthPaise,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 14),
                          Divider(height: 1, color: colors.border),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Total Assets',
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
                                      'Credit Card Liability',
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
                  const SizedBox(height: 12),

                  // Monthly Income vs Expense Summary Cards
                  monthlyAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (summary) => Row(
                      children: [
                        Expanded(
                          child: FlatCard(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const SemanticBadge(
                                      label: 'Income',
                                      tone: SemanticTone.income,
                                      icon: Icons.arrow_downward_rounded,
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                MoneyText(
                                  summary.incomePaise,
                                  tone: SemanticTone.income,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'This month',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FlatCard(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const SemanticBadge(
                                      label: 'Expense',
                                      tone: SemanticTone.expense,
                                      icon: Icons.arrow_upward_rounded,
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                MoneyText(
                                  summary.expensePaise,
                                  tone: SemanticTone.expense,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'This month',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Quick Actions (50/50 Expense & Income + compact SMS Queue bar)
                  Text(
                    'Quick Actions',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickActionButton(
                          label: 'Expense',
                          icon: Icons.remove_circle_outline,
                          fg: colors.expense,
                          bg: colors.expenseBg,
                          borderColor: colors.expense.withValues(alpha: 0.35),
                          onTap: () => context.push(
                            '${AppRoutes.quickAdd}?type=${TransactionTypes.expense}',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _QuickActionButton(
                          label: 'Income',
                          icon: Icons.add_circle_outline,
                          fg: colors.income,
                          bg: colors.incomeBg,
                          borderColor: colors.income.withValues(alpha: 0.35),
                          onTap: () => context.push(
                            '${AppRoutes.quickAdd}?type=${TransactionTypes.income}',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FlatCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    onTap: () => context.push(AppRoutes.smsInbox),
                    child: Row(
                      children: [
                        Icon(
                          Icons.sms_outlined,
                          size: 18,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'SMS Queue',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if ((pendingSmsAsync.value ?? 0) > 0) ...[
                          SemanticBadge(
                            label: '${pendingSmsAsync.value} pending',
                            tone: SemanticTone.warning,
                            compact: true,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),

                  // Upcoming Bills / EMIs Strip
                  upcomingRulesAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (rules) {
                      if (rules.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 22),
                          Row(
                            children: [
                              Text(
                                'Upcoming Bills & EMIs',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () => context.go(AppRoutes.plan),
                                child: const Text('Manage'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 132,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: rules.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 10),
                              itemBuilder: (context, index) {
                                final rule = rules[index];
                                return _UpcomingBillCard(
                                  rule: rule,
                                  accountName:
                                      accountsById[rule.accountId]?.name ??
                                          'Account',
                                  onPost: () async {
                                    await ref
                                        .read(ledgerServiceProvider)
                                        .postRecurringInstallment(rule.id);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Posted "${rule.title}"'),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  // Recent Transactions
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Text(
                        'Recent Transactions',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => context.go(AppRoutes.transactions),
                        child: const Text('See all'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  recentTxAsync.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (err, _) => EmptyStateCard(
                      icon: Icons.error_outline,
                      title: 'Could not load activity',
                      subtitle: '$err',
                    ),
                    data: (items) {
                      final recent = items.take(8).toList();
                      if (recent.isEmpty) {
                        return EmptyStateCard(
                          icon: Icons.receipt_long_outlined,
                          title: 'No transactions yet',
                          subtitle:
                              'Record your first expense, income, or transfer to see activity here.',
                          actionLabel: 'Add Expense',
                          onAction: () => context.push(
                            '${AppRoutes.quickAdd}?type=${TransactionTypes.expense}',
                          ),
                        );
                      }

                      return Column(
                        children: [
                          for (final item in recent) ...[
                            TransactionListTile(
                              transaction: item.transaction,
                              accountsById: accountsById,
                              categoriesById: categoriesById,
                              subCategoriesById: subCategoriesById,
                              tags: item.tags,
                              onTap: () => showTransactionDetailSheet(
                                context,
                                ref,
                                transaction: item.transaction,
                                tags: item.tags,
                                accountsById: accountsById,
                                categoriesById: categoriesById,
                                subCategoriesById: subCategoriesById,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.label,
    required this.icon,
    required this.fg,
    required this.bg,
    required this.borderColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        onTap: onTap,
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpcomingBillCard extends StatelessWidget {
  const _UpcomingBillCard({
    required this.rule,
    required this.accountName,
    required this.onPost,
  });

  final RecurringRule rule;
  final String accountName;
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    final today = DateHelpers.startOfDay(DateTime.now());
    final dueDay = DateHelpers.startOfDay(rule.nextDueAt);
    final diffDays = dueDay.difference(today).inDays;

    final String dueLabel;
    final SemanticTone dueTone;
    if (diffDays < 0) {
      dueLabel = 'Overdue ${-diffDays}d';
      dueTone = SemanticTone.expense;
    } else if (diffDays == 0) {
      dueLabel = 'Due Today';
      dueTone = SemanticTone.warning;
    } else if (diffDays == 1) {
      dueLabel = 'Tomorrow';
      dueTone = SemanticTone.warning;
    } else {
      dueLabel = DateHelpers.friendlyDateLabel(rule.nextDueAt);
      dueTone = SemanticTone.neutral;
    }

    return SizedBox(
      width: 210,
      child: FlatCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SemanticBadge(label: dueLabel, tone: dueTone, compact: true),
                const Spacer(),
                InkWell(
                  onTap: onPost,
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      'Post',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              rule.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 2),
            Text(
              accountName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            MoneyText(
              rule.amountPaise,
              tone: rule.type == TransactionTypes.income
                  ? SemanticTone.income
                  : SemanticTone.expense,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
