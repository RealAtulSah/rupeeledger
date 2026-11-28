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
import 'package:rupeeledger/features/recurring/data/recurring_repository.dart';

enum _RecurringFilter { all, active, pausedOrDone }

/// Opens the flat modal bottom sheet to create or edit a [RecurringRule].
Future<void> showRecurringFormSheet(
  BuildContext context, {
  RecurringRule? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => RecurringFormSheet(existing: existing),
  );
}

/// Tab content inside [PlanScreen] for Recurring Bills, EMIs, and Scheduled Income.
class RecurringTab extends ConsumerStatefulWidget {
  const RecurringTab({super.key});

  @override
  ConsumerState<RecurringTab> createState() => _RecurringTabState();
}

class _RecurringTabState extends ConsumerState<RecurringTab> {
  _RecurringFilter _filter = _RecurringFilter.active;

  @override
  Widget build(BuildContext context) {
    final rulesAsync = ref.watch(recurringRulesProvider);
    final accountsAsync = ref.watch(allAccountsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);

    final accounts = accountsAsync.value ?? const <Account>[];
    final categories = categoriesAsync.value ?? const <Category>[];
    final accountMap = {for (final a in accounts) a.id: a};
    final categoryMap = {for (final c in categories) c.id: c};

    return rulesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Padding(
        padding: AppTheme.pagePadding,
        child: EmptyStateCard(
          icon: Icons.error_outline,
          title: 'Could not load recurring rules',
          subtitle: err.toString(),
        ),
      ),
      data: (rules) {
        final now = DateTime.now();
        final today = DateHelpers.startOfDay(now);

        final activeRules = rules.where((r) => r.isActive).toList();
        var monthlyOutflowPaise = 0;
        var monthlyInflowPaise = 0;
        var dueOrOverdueCount = 0;

        for (final r in activeRules) {
          final monthlyApprox = _approximateMonthlyPaise(r);
          if (r.type == TransactionTypes.expense) {
            monthlyOutflowPaise += monthlyApprox;
          } else if (r.type == TransactionTypes.income) {
            monthlyInflowPaise += monthlyApprox;
          }
          final diffDays =
              DateHelpers.startOfDay(r.nextDueAt).difference(today).inDays;
          if (diffDays <= r.reminderDaysBefore) {
            dueOrOverdueCount++;
          }
        }

        final filtered = switch (_filter) {
          _RecurringFilter.all => rules,
          _RecurringFilter.active => activeRules,
          _RecurringFilter.pausedOrDone =>
            rules.where((r) => !r.isActive).toList(),
        };

        return ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.pageHorizontalPadding,
            12,
            AppTheme.pageHorizontalPadding,
            96,
          ),
          children: [
            _RecurringSummaryCard(
              monthlyOutflowPaise: monthlyOutflowPaise,
              monthlyInflowPaise: monthlyInflowPaise,
              activeCount: activeRules.length,
              dueCount: dueOrOverdueCount,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterPill(
                          label: 'Active (${activeRules.length})',
                          selected: _filter == _RecurringFilter.active,
                          onTap: () =>
                              setState(() => _filter = _RecurringFilter.active),
                        ),
                        const SizedBox(width: 8),
                        _FilterPill(
                          label: 'All (${rules.length})',
                          selected: _filter == _RecurringFilter.all,
                          onTap: () =>
                              setState(() => _filter = _RecurringFilter.all),
                        ),
                        const SizedBox(width: 8),
                        _FilterPill(
                          label:
                              'Paused / Done (${rules.length - activeRules.length})',
                          selected: _filter == _RecurringFilter.pausedOrDone,
                          onTap: () => setState(
                            () => _filter = _RecurringFilter.pausedOrDone,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => showRecurringFormSheet(context),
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
                icon: Icons.event_repeat_outlined,
                title: rules.isEmpty
                    ? 'No recurring bills or EMIs'
                    : 'No rules in this view',
                subtitle: rules.isEmpty
                    ? 'Add rent, SIPs, loan EMIs, subscriptions, or salary schedules to track due dates and installments.'
                    : 'Switch filter above or create a new recurring rule.',
                actionLabel: 'Add Recurring Rule',
                onAction: () => showRecurringFormSheet(context),
              )
            else
              for (final rule in filtered) ...[
                _RecurringRuleCard(
                  rule: rule,
                  accountName: accountMap[rule.accountId]?.name ?? 'Account',
                  toAccountName: rule.toAccountId != null
                      ? accountMap[rule.toAccountId!]?.name
                      : null,
                  categoryName: rule.categoryId != null
                      ? categoryMap[rule.categoryId!]?.name
                      : null,
                  today: today,
                ),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }

  int _approximateMonthlyPaise(RecurringRule r) {
    final step = r.intervalCount < 1 ? 1 : r.intervalCount;
    switch (r.frequency) {
      case RecurringFrequencies.daily:
        return (r.amountPaise * (30 / step)).round();
      case RecurringFrequencies.weekly:
        return (r.amountPaise * (4.33 / step)).round();
      case RecurringFrequencies.monthly:
        return (r.amountPaise / step).round();
      case RecurringFrequencies.yearly:
        return (r.amountPaise / (12 * step)).round();
      default:
        return r.amountPaise;
    }
  }
}

class _RecurringSummaryCard extends StatelessWidget {
  const _RecurringSummaryCard({
    required this.monthlyOutflowPaise,
    required this.monthlyInflowPaise,
    required this.activeCount,
    required this.dueCount,
  });

  final int monthlyOutflowPaise;
  final int monthlyInflowPaise;
  final int activeCount;
  final int dueCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Monthly Scheduled Estimate',
                  style: textTheme.labelMedium,
                ),
              ),
              SemanticBadge(
                label: dueCount > 0 ? '$dueCount due / soon' : '$activeCount active',
                tone: dueCount > 0 ? SemanticTone.warning : SemanticTone.neutral,
                compact: true,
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
                    Text('Bills & EMIs', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    MoneyText(
                      monthlyOutflowPaise,
                      tone: SemanticTone.expense,
                      style: textTheme.titleMedium,
                      showDecimals: false,
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 32, color: colors.border),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Recurring Income', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    MoneyText(
                      monthlyInflowPaise,
                      tone: SemanticTone.income,
                      style: textTheme.titleMedium,
                      showDecimals: false,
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

class _RecurringRuleCard extends ConsumerStatefulWidget {
  const _RecurringRuleCard({
    required this.rule,
    required this.accountName,
    this.toAccountName,
    this.categoryName,
    required this.today,
  });

  final RecurringRule rule;
  final String accountName;
  final String? toAccountName;
  final String? categoryName;
  final DateTime today;

  @override
  ConsumerState<_RecurringRuleCard> createState() => _RecurringRuleCardState();
}

class _RecurringRuleCardState extends ConsumerState<_RecurringRuleCard> {
  bool _posting = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final rule = widget.rule;

    final dueDay = DateHelpers.startOfDay(rule.nextDueAt);
    final diffDays = dueDay.difference(widget.today).inDays;
    final isOverdue = rule.isActive && diffDays < 0;
    final isDueSoon =
        rule.isActive && diffDays >= 0 && diffDays <= rule.reminderDaysBefore;

    final typeTone = switch (rule.type) {
      TransactionTypes.income => SemanticTone.income,
      TransactionTypes.transfer => SemanticTone.transfer,
      _ => SemanticTone.expense,
    };

    final dueBadgeText = !rule.isActive
        ? (rule.totalInstallments != null &&
                rule.completedInstallments >= rule.totalInstallments!
            ? 'Completed'
            : 'Paused')
        : isOverdue
            ? 'Overdue ${diffDays.abs()}d'
            : diffDays == 0
                ? 'Due Today'
                : diffDays == 1
                    ? 'Due Tomorrow'
                    : 'Next ${DateHelpers.friendlyDateLabel(rule.nextDueAt)}';

    final dueBadgeTone = !rule.isActive
        ? SemanticTone.neutral
        : isOverdue
            ? SemanticTone.expense
            : isDueSoon
                ? SemanticTone.warning
                : SemanticTone.neutral;

    final hasInstallments =
        rule.totalInstallments != null && rule.totalInstallments! > 0;
    final progressRatio = hasInstallments
        ? (rule.completedInstallments / rule.totalInstallments!).clamp(0.0, 1.0)
        : 0.0;

    final accountSubtitle = rule.type == TransactionTypes.transfer &&
            widget.toAccountName != null
        ? '${widget.accountName} -> ${widget.toAccountName}'
        : widget.categoryName != null
            ? '${widget.accountName} · ${widget.categoryName}'
            : widget.accountName;

    return FlatCard(
      onTap: () => showRecurringFormSheet(context, existing: rule),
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
                      rule.title,
                      style: textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$accountSubtitle · ${_frequencyLabel(rule)}',
                      style: textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    rule.amountPaise,
                    tone: typeTone,
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  SemanticBadge(
                    label: dueBadgeText,
                    tone: dueBadgeTone,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              SemanticBadge(
                label: _typeLabel(rule.type),
                tone: typeTone,
                compact: true,
              ),
              if (rule.autoPost)
                const SemanticBadge(
                  label: 'Auto-post',
                  tone: SemanticTone.transfer,
                  compact: true,
                ),
              if (!hasInstallments)
                SemanticBadge(
                  label: '${rule.completedInstallments} posted',
                  tone: SemanticTone.neutral,
                  compact: true,
                ),
            ],
          ),
          if (hasInstallments) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Installments',
                  style: textTheme.bodySmall,
                ),
                Text(
                  '${rule.completedInstallments} / ${rule.totalInstallments}',
                  style: CurrencyFormatter.tabularFigures(textTheme.labelMedium)
                      .copyWith(color: colors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _FlatProgressBar(
              ratio: progressRatio,
              fillColor:
                  rule.completedInstallments >= rule.totalInstallments!
                      ? colors.income
                      : colors.accent,
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 8),
          Row(
            children: [
              if (rule.isActive)
                OutlinedButton.icon(
                  onPressed: _posting ? null : () => _postNow(rule),
                  icon: _posting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.bolt_outlined, size: 16),
                  label: const Text('Post Now'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: textTheme.labelMedium,
                  ),
                )
              else
                TextButton(
                  onPressed: () => ref
                      .read(recurringRepositoryProvider)
                      .setActive(rule.id, true),
                  child: const Text('Resume'),
                ),
              const Spacer(),
              IconButton(
                tooltip: rule.isActive ? 'Pause' : 'Activate',
                onPressed: () => ref
                    .read(recurringRepositoryProvider)
                    .setActive(rule.id, !rule.isActive),
                icon: Icon(
                  rule.isActive
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Edit',
                onPressed: () => showRecurringFormSheet(context, existing: rule),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _confirmDelete(rule),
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

  Future<void> _postNow(RecurringRule rule) async {
    setState(() => _posting = true);
    try {
      await ref
          .read(ledgerServiceProvider)
          .postRecurringInstallment(rule.id, postedAt: DateTime.now());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Posted ${rule.title} (${CurrencyFormatter.formatPaise(rule.amountPaise)})',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to post installment: $e')),
      );
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<void> _confirmDelete(RecurringRule rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Recurring Rule'),
        content: Text(
          'Delete "${rule.title}"? Past posted transactions will stay in your ledger.',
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
      await ref.read(recurringRepositoryProvider).deleteRule(rule.id);
    }
  }

  String _typeLabel(String type) {
    switch (type) {
      case TransactionTypes.income:
        return 'Income';
      case TransactionTypes.transfer:
        return 'Transfer';
      default:
        return 'Expense';
    }
  }

  String _frequencyLabel(RecurringRule rule) {
    final unit = switch (rule.frequency) {
      RecurringFrequencies.daily => rule.intervalCount == 1 ? 'Daily' : 'days',
      RecurringFrequencies.weekly =>
        rule.intervalCount == 1 ? 'Weekly' : 'weeks',
      RecurringFrequencies.monthly =>
        rule.intervalCount == 1 ? 'Monthly' : 'months',
      RecurringFrequencies.yearly =>
        rule.intervalCount == 1 ? 'Yearly' : 'years',
      _ => rule.frequency,
    };
    if (rule.intervalCount <= 1) return unit;
    return 'Every ${rule.intervalCount} $unit';
  }
}

class RecurringFormSheet extends ConsumerStatefulWidget {
  const RecurringFormSheet({super.key, this.existing});

  final RecurringRule? existing;

  @override
  ConsumerState<RecurringFormSheet> createState() => _RecurringFormSheetState();
}

class _RecurringFormSheetState extends ConsumerState<RecurringFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _intervalCtrl;
  late final TextEditingController _installmentsCtrl;
  late final TextEditingController _reminderDaysCtrl;
  late final TextEditingController _noteCtrl;

  late String _type;
  late String _frequency;
  late DateTime _nextDueAt;
  late bool _autoPost;
  late bool _isActive;
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? TransactionTypes.expense;
    _frequency = e?.frequency ?? RecurringFrequencies.monthly;
    _nextDueAt = e?.nextDueAt ?? DateTime.now();
    _autoPost = e?.autoPost ?? false;
    _isActive = e?.isActive ?? true;
    _accountId = e?.accountId;
    _toAccountId = e?.toAccountId;
    _categoryId = e?.categoryId;

    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _amountCtrl = TextEditingController(
      text: e != null ? (e.amountPaise / 100.0).toStringAsFixed(2) : '',
    );
    _intervalCtrl = TextEditingController(
      text: (e?.intervalCount ?? 1).toString(),
    );
    _installmentsCtrl = TextEditingController(
      text: e?.totalInstallments?.toString() ?? '',
    );
    _reminderDaysCtrl = TextEditingController(
      text: (e?.reminderDaysBefore ?? 1).toString(),
    );
    _noteCtrl = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _amountCtrl.dispose();
    _intervalCtrl.dispose();
    _installmentsCtrl.dispose();
    _reminderDaysCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final filteredCategories = categories
        .where(
          (c) =>
              c.type ==
              (_type == TransactionTypes.income
                  ? TransactionTypes.income
                  : TransactionTypes.expense),
        )
        .toList();

    _accountId ??= accounts.isNotEmpty ? accounts.first.id : null;
    if (_type == TransactionTypes.transfer &&
        _toAccountId == null &&
        accounts.length > 1) {
      _toAccountId = accounts
          .firstWhere(
            (a) => a.id != _accountId,
            orElse: () => accounts.first,
          )
          .id;
    }
    if (_type != TransactionTypes.transfer &&
        (_categoryId == null ||
            !filteredCategories.any((c) => c.id == _categoryId)) &&
        filteredCategories.isNotEmpty) {
      _categoryId = filteredCategories.first.id;
    }

    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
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
                      widget.existing == null
                          ? 'New Recurring Rule'
                          : 'Edit Recurring Rule',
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
                    value: TransactionTypes.expense,
                    label: Text('Expense'),
                  ),
                  ButtonSegment(
                    value: TransactionTypes.income,
                    label: Text('Income'),
                  ),
                  ButtonSegment(
                    value: TransactionTypes.transfer,
                    label: Text('Transfer'),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (val) {
                  setState(() {
                    _type = val.first;
                    _categoryId = null;
                  });
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Title (e.g., Home Rent, Car EMI, SIP)',
                ),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a title' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Amount (₹)',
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
              if (accounts.isEmpty)
                const SemanticBadge(
                  label: 'Create an active account first',
                  tone: SemanticTone.warning,
                )
              else
                DropdownButtonFormField<String>(
                  initialValue:
                      accounts.any((a) => a.id == _accountId) ? _accountId : null,
                  decoration: InputDecoration(
                    labelText: _type == TransactionTypes.transfer
                        ? 'From Account'
                        : 'Account',
                  ),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                  validator: (v) => v == null ? 'Select an account' : null,
                ),
              if (_type == TransactionTypes.transfer && accounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: accounts.any((a) => a.id == _toAccountId)
                      ? _toAccountId
                      : null,
                  decoration: const InputDecoration(labelText: 'To Account'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _toAccountId = v),
                  validator: (v) {
                    if (v == null) return 'Select destination account';
                    if (v == _accountId) return 'Accounts must be different';
                    return null;
                  },
                ),
              ],
              if (_type != TransactionTypes.transfer &&
                  filteredCategories.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue:
                      filteredCategories.any((c) => c.id == _categoryId)
                          ? _categoryId
                          : null,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final c in filteredCategories)
                      DropdownMenuItem(value: c.id, child: Text(c.name)),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _frequency,
                      decoration: const InputDecoration(labelText: 'Frequency'),
                      items: const [
                        DropdownMenuItem(
                          value: RecurringFrequencies.daily,
                          child: Text('Daily'),
                        ),
                        DropdownMenuItem(
                          value: RecurringFrequencies.weekly,
                          child: Text('Weekly'),
                        ),
                        DropdownMenuItem(
                          value: RecurringFrequencies.monthly,
                          child: Text('Monthly'),
                        ),
                        DropdownMenuItem(
                          value: RecurringFrequencies.yearly,
                          child: Text('Yearly'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _frequency = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _intervalCtrl,
                      decoration: const InputDecoration(labelText: 'Every'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final parsed = int.tryParse(v ?? '');
                        if (parsed == null || parsed < 1) return 'Min 1';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _installmentsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Total EMIs (optional)',
                        hintText: 'Unlimited',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final parsed = int.tryParse(v.trim());
                        if (parsed == null || parsed < 1) return 'Min 1';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _reminderDaysCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Remind days before',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final parsed = int.tryParse(v ?? '');
                        if (parsed == null || parsed < 0) return 'Min 0';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FlatCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _nextDueAt,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _nextDueAt = picked);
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
                          Text('Next Due Date', style: textTheme.bodySmall),
                          Text(
                            DateHelpers.formatFullDate(_nextDueAt),
                            style: textTheme.titleSmall,
                          ),
                        ],
                      ),
                    ),
                    Text('Change', style: textTheme.labelMedium),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-post when due'),
                subtitle: const Text(
                  'Automatically create ledger entry on due date',
                ),
                value: _autoPost,
                onChanged: (v) => setState(() => _autoPost = v),
              ),
              if (widget.existing != null)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Rule active'),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
                maxLines: 2,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || accounts.isEmpty ? null : _submit,
                child: Text(
                  widget.existing == null ? 'Save Rule' : 'Update Rule',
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
    if (_accountId == null) return;

    setState(() => _saving = true);
    try {
      final paise = CurrencyFormatter.parseRupeesToPaise(_amountCtrl.text)!;
      final interval = int.parse(_intervalCtrl.text.trim());
      final installments = _installmentsCtrl.text.trim().isEmpty
          ? null
          : int.parse(_installmentsCtrl.text.trim());
      final reminderDays = int.parse(_reminderDaysCtrl.text.trim());

      final repo = ref.read(recurringRepositoryProvider);
      if (widget.existing == null) {
        await repo.createRule(
          title: _titleCtrl.text,
          type: _type,
          amountPaise: paise,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          frequency: _frequency,
          intervalCount: interval,
          nextDueAt: _nextDueAt,
          totalInstallments: installments,
          autoPost: _autoPost,
          reminderDaysBefore: reminderDays,
          note: _noteCtrl.text,
        );
      } else {
        await repo.updateRule(
          id: widget.existing!.id,
          title: _titleCtrl.text,
          type: _type,
          amountPaise: paise,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          frequency: _frequency,
          intervalCount: interval,
          nextDueAt: _nextDueAt,
          endAt: widget.existing!.endAt,
          totalInstallments: installments,
          autoPost: _autoPost,
          reminderDaysBefore: reminderDays,
          isActive: _isActive,
          note: _noteCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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

class _FlatProgressBar extends StatelessWidget {
  const _FlatProgressBar({
    required this.ratio,
    required this.fillColor,
  });

  final double ratio;
  final Color fillColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: colors.border, width: 0.75),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: ratio.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}
