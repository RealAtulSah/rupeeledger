import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';

/// Current-month cashflow totals in integer paise.
class MonthlyCashflowSummary {
  const MonthlyCashflowSummary({
    required this.incomePaise,
    required this.expensePaise,
    required this.transactionCount,
  });

  final int incomePaise;
  final int expensePaise;
  final int transactionCount;

  int get netPaise => incomePaise - expensePaise;
}

/// Reactive stream of current-month income and expense totals.
final monthlySummaryProvider = StreamProvider<MonthlyCashflowSummary>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final now = DateTime.now();
  final monthStart = DateHelpers.startOfMonth(now);
  final monthEnd = DateHelpers.endOfMonth(now);

  return (db.select(db.transactions)
        ..where(
          (t) =>
              t.occurredAt.isBiggerOrEqualValue(monthStart) &
              t.occurredAt.isSmallerOrEqualValue(monthEnd),
        ))
      .watch()
      .map((rows) {
    var income = 0;
    var expense = 0;
    for (final tx in rows) {
      if (tx.type == TransactionTypes.income) {
        income += tx.amountPaise;
      } else if (tx.type == TransactionTypes.expense) {
        expense += tx.amountPaise;
      }
    }
    return MonthlyCashflowSummary(
      incomePaise: income,
      expensePaise: expense,
      transactionCount: rows.length,
    );
  });
});

/// Reactive stream of active recurring bills/EMIs ordered by earliest due date.
final upcomingRecurringRulesProvider =
    StreamProvider<List<RecurringRule>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.recurringRules)
        ..where((r) => r.isActive.equals(true))
        ..orderBy([(r) => OrderingTerm.asc(r.nextDueAt)])
        ..limit(10))
      .watch();
});
