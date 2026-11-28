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
import 'package:rupeeledger/features/accounts/presentation/account_form_sheet.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';
import 'package:rupeeledger/features/transactions/data/transactions_providers.dart';
import 'package:rupeeledger/features/transactions/presentation/transaction_widgets.dart';

/// Account detail view with metadata, balance reconciliation, and per-account ledger.
class AccountDetailScreen extends ConsumerWidget {
  const AccountDetailScreen({
    super.key,
    required this.accountId,
  });

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountAsync = ref.watch(accountByIdProvider(accountId));
    final txAsync = ref.watch(accountTransactionsProvider(accountId));
    final allAccounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final allWithTags =
        ref.watch(ledgerTransactionsStreamProvider).value ?? const <TransactionWithTags>[];

    final accountsById = {for (final a in allAccounts) a.id: a};
    final categoriesById = {for (final c in categories) c.id: c};
    final tagsByTxId = {for (final item in allWithTags) item.transaction.id: item.tags};

    return accountAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: const Text('Account')),
        body: Padding(
          padding: AppTheme.pagePadding,
          child: EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load account',
            subtitle: '$err',
          ),
        ),
      ),
      data: (account) {
        if (account == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Account')),
            body: const Padding(
              padding: AppTheme.pagePadding,
              child: EmptyStateCard(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Account not found',
                subtitle: 'This account may have been removed.',
              ),
            ),
          );
        }

        final colors = context.rupeeColors;
        return Scaffold(
          appBar: AppBar(
            title: Text(account.name),
            actions: [
              IconButton(
                tooltip: 'Edit account',
                onPressed: () => showAccountFormSheet(context, existing: account),
                icon: const Icon(Icons.edit_outlined),
              ),
              PopupMenuButton<String>(
                onSelected: (value) async {
                  if (value == 'reconcile') {
                    await _showReconcileDialog(context, ref, account);
                  } else if (value == 'archive') {
                    await ref
                        .read(accountsRepositoryProvider)
                        .setArchived(account.id, !account.isArchived);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'reconcile',
                    child: Text('Reconcile Balance'),
                  ),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(
                      account.isArchived ? 'Unarchive Account' : 'Archive Account',
                    ),
                  ),
                ],
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => context.push(
              '${AppRoutes.quickAdd}?type=${TransactionTypes.expense}&accountId=${Uri.encodeComponent(account.id)}',
            ),
            icon: const Icon(Icons.add),
            label: const Text('Add Entry'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pageHorizontalPadding,
              12,
              AppTheme.pageHorizontalPadding,
              96,
            ),
            children: [
              FlatCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              SemanticBadge(
                                label: AppIconRegistry.labelForAccountType(
                                  account.type,
                                ),
                                tone: SemanticTone.transfer,
                                compact: true,
                              ),
                              if (account.lastFour != null &&
                                  account.lastFour!.isNotEmpty)
                                SemanticBadge(
                                  label: '•••• ${account.lastFour}',
                                  tone: SemanticTone.neutral,
                                  compact: true,
                                ),
                              if (!account.includeInNetWorth)
                                const SemanticBadge(
                                  label: 'Excluded from Net Worth',
                                  tone: SemanticTone.warning,
                                  compact: true,
                                ),
                              if (account.isArchived)
                                const SemanticBadge(
                                  label: 'Archived',
                                  tone: SemanticTone.neutral,
                                  compact: true,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Current Balance',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    MoneyText(
                      account.currentBalancePaise,
                      tone: account.currentBalancePaise < 0
                          ? SemanticTone.expense
                          : null,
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
                                'Opening Balance',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 2),
                              MoneyText(
                                account.openingBalancePaise,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showReconcileDialog(context, ref, account),
                          icon: const Icon(Icons.tune, size: 16),
                          label: const Text('Reconcile'),
                        ),
                      ],
                    ),
                    if (account.institution != null &&
                        account.institution!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Institution: ${account.institution}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Account Ledger',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              txAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                ),
                error: (err, _) => EmptyStateCard(
                  icon: Icons.error_outline,
                  title: 'Could not load transactions',
                  subtitle: '$err',
                ),
                data: (transactions) {
                  if (transactions.isEmpty) {
                    return EmptyStateCard(
                      icon: Icons.receipt_long_outlined,
                      title: 'No transactions yet',
                      subtitle: 'Transactions recorded in ${account.name} appear here.',
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < transactions.length; i++) ...[
                        if (i == 0 ||
                            DateHelpers.startOfDay(transactions[i - 1].occurredAt) !=
                                DateHelpers.startOfDay(transactions[i].occurredAt)) ...[
                          if (i > 0) const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              DateHelpers.friendlyDateLabel(
                                transactions[i].occurredAt,
                              ),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        ],
                        TransactionListTile(
                          transaction: transactions[i],
                          accountsById: accountsById,
                          categoriesById: categoriesById,
                          tags: tagsByTxId[transactions[i].id] ?? const <String>[],
                          perspectiveAccountId: account.id,
                          onTap: () => showTransactionDetailSheet(
                            context,
                            ref,
                            transaction: transactions[i],
                            tags: tagsByTxId[transactions[i].id] ?? const <String>[],
                            accountsById: accountsById,
                            categoriesById: categoriesById,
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
        );
      },
    );
  }

  Future<void> _showReconcileDialog(
    BuildContext context,
    WidgetRef ref,
    Account account,
  ) async {
    final formKey = GlobalKey<FormState>();
    final balanceController = TextEditingController(
      text: formatPaiseForInput(account.currentBalancePaise),
    );
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reconcile Balance'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Enter the actual verified balance for ${account.name}. A balancing ledger entry will be created automatically.',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: balanceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Actual Balance (₹)',
                  prefixText: '₹ ',
                ),
                validator: (v) {
                  if (parseRupeesToPaiseStrict(v ?? '', allowNegative: true) ==
                      null) {
                    return 'Enter a valid amount';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: noteController,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'e.g. Bank passbook check',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Adjust'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      balanceController.dispose();
      noteController.dispose();
      return;
    }

    final targetPaise = parseRupeesToPaiseStrict(
      balanceController.text,
      allowNegative: true,
    )!;
    final adjusted = await ref.read(accountsRepositoryProvider).reconcileBalance(
          account: account,
          targetBalancePaise: targetPaise,
          note: noteController.text,
        );
    balanceController.dispose();
    noteController.dispose();

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          adjusted
              ? 'Balance reconciled with ledger adjustment'
              : 'Balance already matches',
        ),
      ),
    );
  }
}
