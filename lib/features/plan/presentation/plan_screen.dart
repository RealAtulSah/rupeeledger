import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/budgets_goals/data/budgets_goals_repository.dart';
import 'package:rupeeledger/features/budgets_goals/presentation/budgets_goals_tab.dart';
import 'package:rupeeledger/features/debts/presentation/debts_tab.dart';
import 'package:rupeeledger/features/recurring/presentation/recurring_tab.dart';

/// Planning hub combining **Budgets & Goals**, **Recurring & EMIs**, and **Debts**.
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialTabIndex.clamp(0, 2);
  }

  static const _tabs = <(String label, String subtitle)>[
    ('Budgets & Goals', 'Monthly spending limits and savings targets'),
    ('Recurring & EMIs', 'Scheduled bills, SIPs, EMIs, and income'),
    ('Debts', 'Money lent to or borrowed from people'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeFg = isDark ? const Color(0xFF0E1013) : Colors.white;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RupeeScaffoldHeader(
              title: 'Plan',
              subtitle: _tabs[_selectedIndex].$2,
              trailing: FilledButton.icon(
                onPressed: _onQuickAdd,
                icon: const Icon(Icons.add, size: 18),
                label: Text(switch (_selectedIndex) {
                  0 => 'Budget',
                  1 => 'Rule',
                  _ => 'Debt',
                }),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
            ),
            Padding(
              padding: AppTheme.horizontalPagePadding,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < _tabs.length; i++)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedIndex = i),
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: _selectedIndex == i
                                  ? colors.accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              _tabs[i].$1,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _selectedIndex == i
                                    ? activeFg
                                    : colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: IndexedStack(
                index: _selectedIndex,
                children: const [
                  BudgetsGoalsTab(),
                  RecurringTab(),
                  DebtsTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _onQuickAdd() {
    switch (_selectedIndex) {
      case 0:
        final month = ref.read(selectedBudgetMonthProvider);
        showBudgetFormSheet(context, monthKey: DateHelpers.monthKey(month));
      case 1:
        showRecurringFormSheet(context);
      case 2:
        showDebtFormSheet(context);
    }
  }
}
