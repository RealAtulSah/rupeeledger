import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/debts/data/debts_repository.dart';

enum _DebtFilter { open, lent, borrowed, settled }

/// Opens the flat modal bottom sheet to create or edit a [Debt].
Future<void> showDebtFormSheet(
  BuildContext context, {
  Debt? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => DebtFormSheet(existing: existing),
  );
}

/// Tab content inside [PlanScreen] for Lending & Borrowing tracker.
class DebtsTab extends ConsumerStatefulWidget {
  const DebtsTab({super.key});

  @override
  ConsumerState<DebtsTab> createState() => _DebtsTabState();
}

class _DebtsTabState extends ConsumerState<DebtsTab> {
  _DebtFilter _filter = _DebtFilter.open;

  @override
  Widget build(BuildContext context) {
    final debtsAsync = ref.watch(debtsProvider);
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final accountMap = {for (final a in accounts) a.id: a};

    return debtsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Padding(
        padding: AppTheme.pagePadding,
        child: EmptyStateCard(
          icon: Icons.error_outline,
          title: 'Could not load debts',
          subtitle: err.toString(),
        ),
      ),
      data: (debts) {
        var totalLentRemaining = 0;
        var totalBorrowedRemaining = 0;
        var openCount = 0;
        var settledCount = 0;

        for (final d in debts) {
          if (d.status == DebtStatuses.settled) {
            settledCount++;
          } else {
            openCount++;
            if (d.direction == DebtDirections.lent) {
              totalLentRemaining += d.remainingPaise;
            } else {
              totalBorrowedRemaining += d.remainingPaise;
            }
          }
        }

        final filtered = debts.where((d) {
          switch (_filter) {
            case _DebtFilter.open:
              return d.status != DebtStatuses.settled;
            case _DebtFilter.lent:
              return d.direction == DebtDirections.lent &&
                  d.status != DebtStatuses.settled;
            case _DebtFilter.borrowed:
              return d.direction == DebtDirections.borrowed &&
                  d.status != DebtStatuses.settled;
            case _DebtFilter.settled:
              return d.status == DebtStatuses.settled;
          }
        }).toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.pageHorizontalPadding,
            12,
            AppTheme.pageHorizontalPadding,
            96,
          ),
          children: [
            _DebtSummaryCard(
              lentPaise: totalLentRemaining,
              borrowedPaise: totalBorrowedRemaining,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _DebtFilterPill(
                          label: 'Open ($openCount)',
                          selected: _filter == _DebtFilter.open,
                          onTap: () =>
                              setState(() => _filter = _DebtFilter.open),
                        ),
                        const SizedBox(width: 8),
                        _DebtFilterPill(
                          label: 'Lent',
                          selected: _filter == _DebtFilter.lent,
                          onTap: () =>
                              setState(() => _filter = _DebtFilter.lent),
                        ),
                        const SizedBox(width: 8),
                        _DebtFilterPill(
                          label: 'Borrowed',
                          selected: _filter == _DebtFilter.borrowed,
                          onTap: () =>
                              setState(() => _filter = _DebtFilter.borrowed),
                        ),
                        const SizedBox(width: 8),
                        _DebtFilterPill(
                          label: 'Settled ($settledCount)',
                          selected: _filter == _DebtFilter.settled,
                          onTap: () =>
                              setState(() => _filter = _DebtFilter.settled),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => showDebtFormSheet(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              EmptyStateCard(
                icon: Icons.handshake_outlined,
                title: debts.isEmpty
                    ? 'No lending or borrowing records'
                    : 'No records in this view',
                subtitle: debts.isEmpty
                    ? 'Track money lent to friends or borrowed from others and record partial or full settlements.'
                    : 'Switch filter above or add a new debt entry.',
                actionLabel: 'Add Debt Record',
                onAction: () => showDebtFormSheet(context),
              )
            else
              for (final debt in filtered) ...[
                _DebtCard(
                  debt: debt,
                  accountName: debt.accountId != null
                      ? accountMap[debt.accountId!]?.name
                      : null,
                ),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

class _DebtSummaryCard extends StatelessWidget {
  const _DebtSummaryCard({
    required this.lentPaise,
    required this.borrowedPaise,
  });

  final int lentPaise;
  final int borrowedPaise;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final netPaise = lentPaise - borrowedPaise;

    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Outstanding Balances',
                  style: textTheme.labelMedium,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Net: ', style: textTheme.bodySmall),
                  MoneyText(
                    netPaise,
                    showSign: true,
                    showDecimals: false,
                    tone: netPaise >= 0
                        ? SemanticTone.income
                        : SemanticTone.expense,
                    style: textTheme.labelLarge,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('To Receive (Lent)', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    MoneyText(
                      lentPaise,
                      tone: SemanticTone.income,
                      style: textTheme.titleLarge,
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 38, color: colors.border),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('To Pay (Borrowed)', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    MoneyText(
                      borrowedPaise,
                      tone: SemanticTone.expense,
                      style: textTheme.titleLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DebtCard extends ConsumerWidget {
  const _DebtCard({
    required this.debt,
    this.accountName,
  });

  final Debt debt;
  final String? accountName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final isLent = debt.direction == DebtDirections.lent;
    final isSettled = debt.status == DebtStatuses.settled;

    final settledPaise =
        (debt.principalPaise - debt.remainingPaise).clamp(0, debt.principalPaise);
    final ratio = debt.principalPaise <= 0
        ? 0.0
        : (settledPaise / debt.principalPaise).clamp(0.0, 1.0);

    final today = DateHelpers.startOfDay(DateTime.now());
    final isOverdue = !isSettled &&
        debt.dueAt != null &&
        DateHelpers.startOfDay(debt.dueAt!).isBefore(today);

    return FlatCard(
      onTap: () => _openHistorySheet(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      debt.personName,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        SemanticBadge(
                          label: isLent ? 'Lent' : 'Borrowed',
                          tone: isLent
                              ? SemanticTone.income
                              : SemanticTone.expense,
                          compact: true,
                        ),
                        const SizedBox(width: 6),
                        SemanticBadge(
                          label: _statusLabel(debt.status),
                          tone: isSettled
                              ? SemanticTone.neutral
                              : debt.status == DebtStatuses.partial
                                  ? SemanticTone.transfer
                                  : SemanticTone.warning,
                          compact: true,
                        ),
                        if (debt.dueAt != null) ...[
                          const SizedBox(width: 6),
                          SemanticBadge(
                            label: isOverdue
                                ? 'Overdue'
                                : 'Due ${DateHelpers.friendlyDateLabel(debt.dueAt!)}',
                            tone: isOverdue
                                ? SemanticTone.expense
                                : SemanticTone.neutral,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    debt.remainingPaise,
                    tone: isSettled
                        ? SemanticTone.neutral
                        : (isLent ? SemanticTone.income : SemanticTone.expense),
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('of ', style: textTheme.bodySmall),
                      MoneyText(
                        debt.principalPaise,
                        tone: SemanticTone.neutral,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (debt.personPhone != null || accountName != null || debt.note != null) ...[
            const SizedBox(height: 8),
            Text(
              [
                ?debt.personPhone,
                ?accountName,
                ?debt.note,
              ].join(' · '),
              style: textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 12),
          Container(
            height: 7,
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: colors.border, width: 0.75),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ratio,
              child: Container(
                decoration: BoxDecoration(
                  color: isSettled
                      ? colors.income
                      : (isLent ? colors.income : colors.transfer),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!isSettled)
                OutlinedButton.icon(
                  onPressed: () => _openSettlementSheet(context),
                  icon: const Icon(Icons.payments_outlined, size: 16),
                  label: const Text('Settle'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: textTheme.labelMedium,
                  ),
                ),
              if (!isSettled) const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => _openHistorySheet(context),
                icon: const Icon(Icons.history, size: 16),
                label: const Text('History'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Edit',
                onPressed: () => showDebtFormSheet(context, existing: debt),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _confirmDelete(context, ref),
                icon: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: colors.expense,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case DebtStatuses.partial:
        return 'Partial';
      case DebtStatuses.settled:
        return 'Settled';
      default:
        return 'Open';
    }
  }

  void _openSettlementSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DebtSettlementSheet(debt: debt),
    );
  }

  void _openHistorySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DebtHistorySheet(debt: debt),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Debt Record'),
        content: Text(
          'Delete debt record for "${debt.personName}"? Existing ledger transactions remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(debtsRepositoryProvider).deleteDebt(debt.id);
    }
  }
}

class DebtFormSheet extends ConsumerStatefulWidget {
  const DebtFormSheet({super.key, this.existing});

  final Debt? existing;

  @override
  ConsumerState<DebtFormSheet> createState() => _DebtFormSheetState();
}

class _DebtFormSheetState extends ConsumerState<DebtFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;

  late String _direction;
  String? _accountId;
  DateTime? _dueAt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _direction = e?.direction ?? DebtDirections.lent;
    _accountId = e?.accountId;
    _dueAt = e?.dueAt;

    _nameCtrl = TextEditingController(text: e?.personName ?? '');
    _phoneCtrl = TextEditingController(text: e?.personPhone ?? '');
    _amountCtrl = TextEditingController(
      text: e != null ? (e.principalPaise / 100.0).toStringAsFixed(2) : '',
    );
    _noteCtrl = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? 'New Debt Record' : 'Edit Debt',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: DebtDirections.lent,
                    label: Text('I Lent (To Receive)'),
                  ),
                  ButtonSegment(
                    value: DebtDirections.borrowed,
                    label: Text('I Borrowed (To Pay)'),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: (v) => setState(() => _direction = v.first),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Person / Entity Name'),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Principal Amount (₹)',
                  prefixText: '₹ ',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: CurrencyFormatter.tabularFigures(textTheme.bodyLarge),
                validator: (v) {
                  final paise = CurrencyFormatter.parseRupeesToPaise(v ?? '');
                  if (paise == null || paise <= 0) {
                    return 'Enter a valid amount greater than ₹0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'Phone Number (optional)',
                ),
                keyboardType: TextInputType.phone,
              ),
              if (accounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: accounts.any((a) => a.id == _accountId)
                      ? _accountId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Preferred Account (optional)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('None'),
                    ),
                    for (final a in accounts)
                      DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text(a.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              ],
              const SizedBox(height: 12),
              FlatCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _dueAt ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _dueAt = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.event_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Due Date (optional)', style: textTheme.bodySmall),
                          Text(
                            _dueAt != null
                                ? DateHelpers.formatFullDate(_dueAt!)
                                : 'No due date set',
                            style: textTheme.titleSmall,
                          ),
                        ],
                      ),
                    ),
                    if (_dueAt != null)
                      IconButton(
                        onPressed: () => setState(() => _dueAt = null),
                        icon: const Icon(Icons.clear, size: 18),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
                maxLines: 2,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(
                  widget.existing == null ? 'Save Debt' : 'Update Debt',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final paise = CurrencyFormatter.parseRupeesToPaise(_amountCtrl.text)!;
      final repo = ref.read(debtsRepositoryProvider);
      if (widget.existing == null) {
        await repo.createDebt(
          personName: _nameCtrl.text,
          personPhone: _phoneCtrl.text,
          direction: _direction,
          principalPaise: paise,
          accountId: _accountId,
          dueAt: _dueAt,
          note: _noteCtrl.text,
        );
      } else {
        await repo.updateDebt(
          existing: widget.existing!,
          personName: _nameCtrl.text,
          personPhone: _phoneCtrl.text,
          direction: _direction,
          principalPaise: paise,
          accountId: _accountId,
          dueAt: _dueAt,
          note: _noteCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class DebtSettlementSheet extends ConsumerStatefulWidget {
  const DebtSettlementSheet({super.key, required this.debt});

  final Debt debt;

  @override
  ConsumerState<DebtSettlementSheet> createState() =>
      _DebtSettlementSheetState();
}

class _DebtSettlementSheetState extends ConsumerState<DebtSettlementSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;

  String? _accountId;
  DateTime _settledAt = DateTime.now();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _accountId = widget.debt.accountId;
    _amountCtrl = TextEditingController(
      text: (widget.debt.remainingPaise / 100.0).toStringAsFixed(2),
    );
    _noteCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    _accountId ??= accounts.isNotEmpty ? accounts.first.id : null;

    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final isLent = widget.debt.direction == DebtDirections.lent;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Record Settlement',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${isLent ? "Receiving from" : "Repaying to"} ${widget.debt.personName}',
                style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: 12),
              FlatCard(
                backgroundColor: colors.background,
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Remaining Balance', style: textTheme.bodySmall),
                    MoneyText(
                      widget.debt.remainingPaise,
                      tone: isLent ? SemanticTone.income : SemanticTone.expense,
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  _QuickAmountChip(
                    label: '25%',
                    onTap: () => _setFraction(0.25),
                  ),
                  _QuickAmountChip(
                    label: '50%',
                    onTap: () => _setFraction(0.5),
                  ),
                  _QuickAmountChip(
                    label: 'Full Amount',
                    onTap: () => _setFraction(1.0),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Settlement Amount (₹)',
                  prefixText: '₹ ',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: CurrencyFormatter.tabularFigures(textTheme.bodyLarge),
                validator: (v) {
                  final paise = CurrencyFormatter.parseRupeesToPaise(v ?? '');
                  if (paise == null || paise <= 0) {
                    return 'Enter an amount greater than ₹0';
                  }
                  if (paise > widget.debt.remainingPaise) {
                    return 'Cannot exceed remaining ${CurrencyFormatter.formatPaise(widget.debt.remainingPaise)}';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              if (accounts.isEmpty)
                const SemanticBadge(
                  label: 'No active accounts available',
                  tone: SemanticTone.warning,
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: accounts.any((a) => a.id == _accountId)
                      ? _accountId
                      : accounts.first.id,
                  decoration: InputDecoration(
                    labelText: isLent ? 'Deposit Into Account' : 'Pay From Account',
                  ),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 12),
              FlatCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _settledAt,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _settledAt = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Settlement Date', style: textTheme.bodySmall),
                          Text(
                            DateHelpers.formatFullDate(_settledAt),
                            style: textTheme.titleSmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || accounts.isEmpty ? null : _submit,
                child: const Text('Record Settlement'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setFraction(double fraction) {
    final paise = fraction >= 1.0
        ? widget.debt.remainingPaise
        : (widget.debt.remainingPaise * fraction).round();
    _amountCtrl.text = (paise / 100.0).toStringAsFixed(2);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _accountId == null) return;
    setState(() => _saving = true);
    try {
      final paise = CurrencyFormatter.parseRupeesToPaise(_amountCtrl.text)!;
      await ref.read(ledgerServiceProvider).recordDebtSettlement(
            debtId: widget.debt.id,
            amountPaise: paise,
            accountId: _accountId!,
            settledAt: _settledAt,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to settle: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class DebtHistorySheet extends ConsumerWidget {
  const DebtHistorySheet({super.key, required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settlementsAsync = ref.watch(debtSettlementsProvider(debt.id));
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final accountMap = {for (final a in accounts) a.id: a};
    final textTheme = Theme.of(context).textTheme;
    final colors = context.rupeeColors;
    final isLent = debt.direction == DebtDirections.lent;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.88,
      builder: (ctx, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(debt.personName, style: textTheme.titleLarge),
                      Text(
                        'Settlement History',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.border),
          Expanded(
            child: settlementsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text(err.toString())),
              data: (items) {
                if (items.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: EmptyStateCard(
                      icon: Icons.history,
                      title: 'No settlements yet',
                      subtitle:
                          'Use "Settle" on the debt card to record partial or full payments.',
                    ),
                  );
                }
                return ListView.separated(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = items[idx];
                    final accName =
                        accountMap[s.accountId]?.name ?? 'Account';
                    return FlatCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  DateHelpers.formatFullDate(s.settledAt),
                                  style: textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  s.note != null && s.note!.isNotEmpty
                                      ? '$accName · ${s.note}'
                                      : accName,
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          MoneyText(
                            s.amountPaise,
                            tone: isLent
                                ? SemanticTone.income
                                : SemanticTone.expense,
                            style: textTheme.titleMedium,
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAmountChip extends StatelessWidget {
  const _QuickAmountChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _DebtFilterPill extends StatelessWidget {
  const _DebtFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? colors.accent : colors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? colors.accent : colors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected
                ? (Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF0E1013)
                    : Colors.white)
                : colors.textPrimary,
          ),
        ),
      ),
    );
  }
}
