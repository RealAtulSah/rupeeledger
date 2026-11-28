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
import 'package:rupeeledger/features/budgets_goals/data/budgets_goals_repository.dart';

/// Opens the flat modal bottom sheet to create or edit a monthly [Budget].
Future<void> showBudgetFormSheet(
  BuildContext context, {
  required String monthKey,
  Budget? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => BudgetFormSheet(monthKey: monthKey, existing: existing),
  );
}

/// Opens the flat modal bottom sheet to create or edit a [SavingsGoal].
Future<void> showGoalFormSheet(
  BuildContext context, {
  SavingsGoal? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => GoalFormSheet(existing: existing),
  );
}

/// Tab content inside [PlanScreen] for Monthly Category Budgets & Savings Goals.
class BudgetsGoalsTab extends ConsumerWidget {
  const BudgetsGoalsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMonth = ref.watch(selectedBudgetMonthProvider);
    final monthKey = DateHelpers.monthKey(selectedMonth);
    final budgetsAsync = ref.watch(monthlyBudgetProgressProvider(monthKey));
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final accountMap = {for (final a in accounts) a.id: a};

    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.pageHorizontalPadding,
        12,
        AppTheme.pageHorizontalPadding,
        96,
      ),
      children: [
        // Month selector bar
        FlatCard(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous Month',
                onPressed: () => ref
                    .read(selectedBudgetMonthProvider.notifier)
                    .previousMonth(),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    DateHelpers.monthTitle(selectedMonth),
                    style: textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next Month',
                onPressed: () =>
                    ref.read(selectedBudgetMonthProvider.notifier).nextMonth(),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Monthly Budgets Header
        Row(
          children: [
            Expanded(
              child: Text('Monthly Budgets', style: textTheme.titleMedium),
            ),
            OutlinedButton.icon(
              onPressed: () => showBudgetFormSheet(context, monthKey: monthKey),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Budget'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        budgetsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (err, _) => EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load budgets',
            subtitle: err.toString(),
          ),
          data: (items) {
            if (items.isEmpty) {
              return EmptyStateCard(
                icon: Icons.pie_chart_outline,
                title: 'No budgets for ${DateHelpers.monthTitle(selectedMonth)}',
                subtitle:
                    'Set monthly spending limits per category with alert thresholds at 80% or custom levels.',
                actionLabel: 'Set Category Budget',
                onAction: () =>
                    showBudgetFormSheet(context, monthKey: monthKey),
              );
            }

            final totalLimit =
                items.fold<int>(0, (sum, i) => sum + i.budget.limitPaise);
            final totalSpent =
                items.fold<int>(0, (sum, i) => sum + i.spentPaise);
            final overallRatio =
                totalLimit <= 0 ? 0.0 : (totalSpent / totalLimit);
            final overallPercent = (overallRatio * 100).round();

            return Column(
              children: [
                FlatCard(
                  backgroundColor: colors.surface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Total Budgeted', style: textTheme.labelMedium),
                          SemanticBadge(
                            label: '$overallPercent% used',
                            tone: totalSpent > totalLimit
                                ? SemanticTone.expense
                                : overallPercent >= 80
                                    ? SemanticTone.warning
                                    : SemanticTone.neutral,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          MoneyText(
                            totalSpent,
                            style: textTheme.titleLarge,
                            tone: totalSpent > totalLimit
                                ? SemanticTone.expense
                                : null,
                          ),
                          Text('  /  ', style: textTheme.bodySmall),
                          MoneyText(
                            totalLimit,
                            style: textTheme.titleSmall,
                            tone: SemanticTone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _SolidProgressBar(
                        ratio: overallRatio,
                        fillColor: totalSpent > totalLimit
                            ? colors.expense
                            : overallPercent >= 80
                                ? colors.warning
                                : colors.accent,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final item in items) ...[
                  _BudgetCard(item: item, monthKey: monthKey),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),

        const SizedBox(height: 18),

        // Savings Goals Header
        Row(
          children: [
            Expanded(
              child: Text('Savings Goals', style: textTheme.titleMedium),
            ),
            OutlinedButton.icon(
              onPressed: () => showGoalFormSheet(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New Goal'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        goalsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (err, _) => EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load savings goals',
            subtitle: err.toString(),
          ),
          data: (goals) {
            if (goals.isEmpty) {
              return EmptyStateCard(
                icon: Icons.savings_outlined,
                title: 'No savings goals yet',
                subtitle:
                    'Create emergency fund, travel, or gadget goals and track contributions from your accounts.',
                actionLabel: 'Create Savings Goal',
                onAction: () => showGoalFormSheet(context),
              );
            }

            return Column(
              children: [
                for (final goal in goals) ...[
                  _SavingsGoalCard(
                    goal: goal,
                    linkedAccountName: goal.linkedAccountId != null
                        ? accountMap[goal.linkedAccountId!]?.name
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _BudgetCard extends ConsumerWidget {
  const _BudgetCard({
    required this.item,
    required this.monthKey,
  });

  final BudgetWithProgress item;
  final String monthKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    final Color barColor;
    final SemanticTone tone;
    if (item.isExceeded) {
      barColor = colors.expense;
      tone = SemanticTone.expense;
    } else if (item.isWarning) {
      barColor = colors.warning;
      tone = SemanticTone.warning;
    } else {
      barColor = colors.accent;
      tone = SemanticTone.neutral;
    }

    return FlatCard(
      onTap: () => showBudgetFormSheet(
        context,
        monthKey: monthKey,
        existing: item.budget,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.category?.name ?? 'Category',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Alert at ${item.budget.alertThresholdPercent}%',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              SemanticBadge(
                label: '${item.percent}%',
                tone: tone,
                compact: true,
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Delete Budget',
                onPressed: () => ref
                    .read(budgetsGoalsRepositoryProvider)
                    .deleteBudget(item.budget.id),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _SolidProgressBar(ratio: item.ratio, fillColor: barColor),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Spent ', style: textTheme.bodySmall),
                  MoneyText(
                    item.spentPaise,
                    style: textTheme.labelMedium?.copyWith(
                      color: item.isExceeded
                          ? colors.expense
                          : item.isWarning
                              ? colors.warning
                              : colors.textPrimary,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.remainingPaise >= 0 ? 'Left ' : 'Over ',
                    style: textTheme.bodySmall,
                  ),
                  MoneyText(
                    item.remainingPaise.abs(),
                    style: textTheme.labelMedium?.copyWith(
                      color: item.remainingPaise >= 0
                          ? colors.textPrimary
                          : colors.expense,
                    ),
                  ),
                  Text(' of ', style: textTheme.bodySmall),
                  MoneyText(
                    item.budget.limitPaise,
                    style: textTheme.bodySmall,
                    showDecimals: false,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SavingsGoalCard extends ConsumerWidget {
  const _SavingsGoalCard({
    required this.goal,
    this.linkedAccountName,
  });

  final SavingsGoal goal;
  final String? linkedAccountName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final ratio = goal.targetPaise <= 0
        ? 0.0
        : (goal.savedPaise / goal.targetPaise).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();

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
                    Text(goal.name, style: textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (goal.isCompleted)
                          const SemanticBadge(
                            label: 'Goal Reached',
                            tone: SemanticTone.income,
                            compact: true,
                          )
                        else
                          SemanticBadge(
                            label: '$percent%',
                            tone: SemanticTone.transfer,
                            compact: true,
                          ),
                        if (linkedAccountName != null)
                          SemanticBadge(
                            label: linkedAccountName!,
                            tone: SemanticTone.neutral,
                            compact: true,
                          ),
                        if (goal.targetDate != null)
                          SemanticBadge(
                            label:
                                'By ${DateHelpers.friendlyDateLabel(goal.targetDate!)}',
                            tone: SemanticTone.neutral,
                            compact: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    goal.savedPaise,
                    tone: goal.isCompleted
                        ? SemanticTone.income
                        : SemanticTone.transfer,
                    style: textTheme.titleMedium,
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('of ', style: textTheme.bodySmall),
                      MoneyText(
                        goal.targetPaise,
                        tone: SemanticTone.neutral,
                        style: textTheme.bodySmall,
                        showDecimals: false,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SolidProgressBar(
            ratio: ratio,
            fillColor: goal.isCompleted ? colors.income : colors.transfer,
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _openContributeSheet(context),
                icon: const Icon(Icons.add_circle_outline, size: 16),
                label: const Text('Contribute'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: textTheme.labelMedium,
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => _openHistorySheet(context),
                icon: const Icon(Icons.history, size: 16),
                label: const Text('History'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Edit Goal',
                onPressed: () => showGoalFormSheet(context, existing: goal),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Delete Goal',
                onPressed: () => _confirmDeleteGoal(context, ref),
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

  void _openContributeSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ContributeGoalSheet(goal: goal),
    );
  }

  void _openHistorySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => GoalHistorySheet(goal: goal),
    );
  }

  Future<void> _confirmDeleteGoal(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Savings Goal'),
        content: Text(
          'Delete "${goal.name}"? Ledger transactions will remain in your history.',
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
      await ref.read(budgetsGoalsRepositoryProvider).deleteGoal(goal.id);
    }
  }
}

class BudgetFormSheet extends ConsumerStatefulWidget {
  const BudgetFormSheet({
    super.key,
    required this.monthKey,
    this.existing,
  });

  final String monthKey;
  final Budget? existing;

  @override
  ConsumerState<BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends ConsumerState<BudgetFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _limitCtrl;
  String? _categoryId;
  late double _thresholdPercent;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _categoryId = e?.categoryId;
    _thresholdPercent = (e?.alertThresholdPercent ?? 80).toDouble();
    _limitCtrl = TextEditingController(
      text: e != null ? (e.limitPaise / 100.0).toStringAsFixed(0) : '',
    );
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final expenseCategories = categories
        .where((c) => c.type == TransactionTypes.expense)
        .toList();
    if (_categoryId == null && expenseCategories.isNotEmpty) {
      _categoryId = expenseCategories.first.id;
    }

    final textTheme = Theme.of(context).textTheme;
    final colors = context.rupeeColors;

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
                      widget.existing == null
                          ? 'Set Monthly Budget'
                          : 'Edit Budget',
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
              if (expenseCategories.isEmpty)
                const SemanticBadge(
                  label: 'No expense categories found',
                  tone: SemanticTone.warning,
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: expenseCategories.any((c) => c.id == _categoryId)
                      ? _categoryId
                      : expenseCategories.first.id,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final c in expenseCategories)
                      DropdownMenuItem(value: c.id, child: Text(c.name)),
                  ],
                  onChanged: widget.existing != null
                      ? null
                      : (v) => setState(() => _categoryId = v),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _limitCtrl,
                decoration: const InputDecoration(
                  labelText: 'Monthly Limit (₹)',
                  prefixText: '₹ ',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: CurrencyFormatter.tabularFigures(textTheme.bodyLarge),
                validator: (v) {
                  final paise = CurrencyFormatter.parseRupeesToPaise(v ?? '');
                  if (paise == null || paise <= 0) {
                    return 'Enter a valid limit greater than ₹0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Alert Threshold', style: textTheme.titleSmall),
                  Text(
                    '${_thresholdPercent.round()}%',
                    style: CurrencyFormatter.tabularFigures(textTheme.titleSmall)
                        .copyWith(color: colors.warning),
                  ),
                ],
              ),
              Slider(
                value: _thresholdPercent,
                min: 50,
                max: 100,
                divisions: 10,
                label: '${_thresholdPercent.round()}%',
                onChanged: (v) => setState(() => _thresholdPercent = v),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving || expenseCategories.isEmpty ? null : _submit,
                child: Text(
                  widget.existing == null ? 'Save Budget' : 'Update Budget',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _categoryId == null) return;
    setState(() => _saving = true);
    try {
      final paise = CurrencyFormatter.parseRupeesToPaise(_limitCtrl.text)!;
      await ref.read(budgetsGoalsRepositoryProvider).upsertBudget(
            id: widget.existing?.id,
            categoryId: _categoryId!,
            monthKey: widget.monthKey,
            limitPaise: paise,
            alertThresholdPercent: _thresholdPercent.round(),
          );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class GoalFormSheet extends ConsumerStatefulWidget {
  const GoalFormSheet({super.key, this.existing});

  final SavingsGoal? existing;

  @override
  ConsumerState<GoalFormSheet> createState() => _GoalFormSheetState();
}

class _GoalFormSheetState extends ConsumerState<GoalFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _targetCtrl;
  String? _linkedAccountId;
  DateTime? _targetDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _linkedAccountId = e?.linkedAccountId;
    _targetDate = e?.targetDate;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _targetCtrl = TextEditingController(
      text: e != null ? (e.targetPaise / 100.0).toStringAsFixed(0) : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetCtrl.dispose();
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
                      widget.existing == null
                          ? 'New Savings Goal'
                          : 'Edit Savings Goal',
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
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Goal Name (e.g., Emergency Fund, Goa Trip)',
                ),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a goal name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _targetCtrl,
                decoration: const InputDecoration(
                  labelText: 'Target Amount (₹)',
                  prefixText: '₹ ',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: CurrencyFormatter.tabularFigures(textTheme.bodyLarge),
                validator: (v) {
                  final paise = CurrencyFormatter.parseRupeesToPaise(v ?? '');
                  if (paise == null || paise <= 0) {
                    return 'Enter a valid target greater than ₹0';
                  }
                  return null;
                },
              ),
              if (accounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: accounts.any((a) => a.id == _linkedAccountId)
                      ? _linkedAccountId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Linked Destination Account (optional)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('None (Earmark only)'),
                    ),
                    for (final a in accounts)
                      DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text(a.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _linkedAccountId = v),
                ),
              ],
              const SizedBox(height: 12),
              FlatCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _targetDate ??
                        DateTime.now().add(const Duration(days: 90)),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _targetDate = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.flag_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Target Date (optional)',
                            style: textTheme.bodySmall,
                          ),
                          Text(
                            _targetDate != null
                                ? DateHelpers.formatFullDate(_targetDate!)
                                : 'No target date',
                            style: textTheme.titleSmall,
                          ),
                        ],
                      ),
                    ),
                    if (_targetDate != null)
                      IconButton(
                        onPressed: () => setState(() => _targetDate = null),
                        icon: const Icon(Icons.clear, size: 18),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(
                  widget.existing == null ? 'Create Goal' : 'Update Goal',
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
      final targetPaise =
          CurrencyFormatter.parseRupeesToPaise(_targetCtrl.text)!;
      final repo = ref.read(budgetsGoalsRepositoryProvider);
      if (widget.existing == null) {
        await repo.createGoal(
          name: _nameCtrl.text,
          targetPaise: targetPaise,
          linkedAccountId: _linkedAccountId,
          targetDate: _targetDate,
        );
      } else {
        await repo.updateGoal(
          existing: widget.existing!,
          name: _nameCtrl.text,
          targetPaise: targetPaise,
          linkedAccountId: _linkedAccountId,
          targetDate: _targetDate,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class ContributeGoalSheet extends ConsumerStatefulWidget {
  const ContributeGoalSheet({super.key, required this.goal});

  final SavingsGoal goal;

  @override
  ConsumerState<ContributeGoalSheet> createState() =>
      _ContributeGoalSheetState();
}

class _ContributeGoalSheetState extends ConsumerState<ContributeGoalSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _accountId;
  DateTime _contributedAt = DateTime.now();
  bool _recordLedgerTx = true;
  bool _saving = false;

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
    final remaining =
        (widget.goal.targetPaise - widget.goal.savedPaise).clamp(0, widget.goal.targetPaise);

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
                      'Contribute to ${widget.goal.name}',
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
              FlatCard(
                backgroundColor: colors.background,
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Remaining to Target', style: textTheme.bodySmall),
                    MoneyText(
                      remaining,
                      tone: SemanticTone.transfer,
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Contribution Amount (₹)',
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
                  initialValue: accounts.any((a) => a.id == _accountId)
                      ? _accountId
                      : accounts.first.id,
                  decoration: const InputDecoration(labelText: 'From Account'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Update account ledger'),
                subtitle: Text(
                  widget.goal.linkedAccountId != null &&
                          widget.goal.linkedAccountId != _accountId
                      ? 'Records a transfer to linked goal account'
                      : 'Records an earmarked expense in ledger',
                ),
                value: _recordLedgerTx,
                onChanged: (v) => setState(() => _recordLedgerTx = v),
              ),
              const SizedBox(height: 8),
              FlatCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _contributedAt,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _contributedAt = picked);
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
                          Text('Date', style: textTheme.bodySmall),
                          Text(
                            DateHelpers.formatFullDate(_contributedAt),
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
                child: const Text('Add Contribution'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _accountId == null) return;
    setState(() => _saving = true);
    try {
      final paise = CurrencyFormatter.parseRupeesToPaise(_amountCtrl.text)!;
      await ref.read(ledgerServiceProvider).contributeToSavingsGoal(
            goalId: widget.goal.id,
            amountPaise: paise,
            accountId: _accountId!,
            contributedAt: _contributedAt,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
            recordLedgerTransaction: _recordLedgerTx,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Contribution failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class GoalHistorySheet extends ConsumerWidget {
  const GoalHistorySheet({super.key, required this.goal});

  final SavingsGoal goal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contribAsync = ref.watch(goalContributionsProvider(goal.id));
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final accountMap = {for (final a in accounts) a.id: a};
    final textTheme = Theme.of(context).textTheme;
    final colors = context.rupeeColors;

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
                      Text(goal.name, style: textTheme.titleLarge),
                      Text(
                        'Contribution History',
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
            child: contribAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text(err.toString())),
              data: (items) {
                if (items.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: EmptyStateCard(
                      icon: Icons.savings_outlined,
                      title: 'No contributions yet',
                      subtitle:
                          'Tap "Contribute" on the goal card to start saving toward this target.',
                    ),
                  );
                }
                return ListView.separated(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    final accName =
                        accountMap[item.accountId]?.name ?? 'Account';
                    return FlatCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  DateHelpers.formatFullDate(
                                    item.contributedAt,
                                  ),
                                  style: textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.note != null && item.note!.isNotEmpty
                                      ? '$accName · ${item.note}'
                                      : accName,
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          MoneyText(
                            item.amountPaise,
                            tone: SemanticTone.income,
                            showSign: true,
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

class _SolidProgressBar extends StatelessWidget {
  const _SolidProgressBar({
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
