import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:uuid/uuid.dart';

/// Computed budget row enriched with category metadata and month-to-date spend.
class BudgetWithProgress {
  const BudgetWithProgress({
    required this.budget,
    required this.category,
    required this.spentPaise,
  });

  final Budget budget;
  final Category? category;
  final int spentPaise;

  double get ratio =>
      budget.limitPaise <= 0 ? 0.0 : spentPaise / budget.limitPaise;

  int get percent => (ratio * 100).round();

  bool get isExceeded => spentPaise > budget.limitPaise;

  bool get isWarning =>
      !isExceeded && percent >= budget.alertThresholdPercent;

  int get remainingPaise => budget.limitPaise - spentPaise;
}

/// Repository for monthly [Budgets] and [SavingsGoals].
class BudgetsGoalsRepository {
  BudgetsGoalsRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  Stream<List<Budget>> watchBudgetsForMonth(String monthKey) {
    return (_db.select(_db.budgets)
          ..where((b) => b.monthKey.equals(monthKey))
          ..orderBy([(b) => OrderingTerm.asc(b.createdAt)]))
        .watch();
  }

  Stream<List<Transaction>> watchMonthExpenses(String monthKey) {
    final monthStart = DateHelpers.parseMonthKey(monthKey);
    final monthEnd = DateHelpers.endOfMonth(monthStart);
    return (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.type.equals(TransactionTypes.expense) &
                t.occurredAt.isBiggerOrEqualValue(monthStart) &
                t.occurredAt.isSmallerOrEqualValue(monthEnd),
          ))
        .watch();
  }

  Future<void> upsertBudget({
    String? id,
    required String categoryId,
    required String monthKey,
    required int limitPaise,
    required int alertThresholdPercent,
  }) async {
    final now = DateTime.now();
    final existingByKey = await (_db.select(_db.budgets)
          ..where(
            (b) =>
                b.categoryId.equals(categoryId) &
                b.monthKey.equals(monthKey),
          ))
        .getSingleOrNull();

    final targetId = id ?? existingByKey?.id;
    if (targetId != null) {
      await (_db.update(_db.budgets)..where((b) => b.id.equals(targetId))).write(
        BudgetsCompanion(
          categoryId: Value(categoryId),
          monthKey: Value(monthKey),
          limitPaise: Value(limitPaise),
          alertThresholdPercent: Value(alertThresholdPercent.clamp(1, 100)),
          updatedAt: Value(now),
        ),
      );
      return;
    }

    await _db.into(_db.budgets).insert(
          BudgetsCompanion.insert(
            id: _uuid.v4(),
            categoryId: categoryId,
            monthKey: monthKey,
            limitPaise: limitPaise,
            alertThresholdPercent: Value(alertThresholdPercent.clamp(1, 100)),
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  Future<void> deleteBudget(String id) async {
    await (_db.delete(_db.budgets)..where((b) => b.id.equals(id))).go();
  }

  Stream<List<SavingsGoal>> watchGoals() {
    return (_db.select(_db.savingsGoals)
          ..orderBy([
            (g) => OrderingTerm.asc(g.isCompleted),
            (g) => OrderingTerm.asc(g.targetDate),
            (g) => OrderingTerm.asc(g.name),
          ]))
        .watch();
  }

  Stream<List<GoalContribution>> watchContributions(String goalId) {
    return (_db.select(_db.goalContributions)
          ..where((c) => c.goalId.equals(goalId))
          ..orderBy([
            (c) => OrderingTerm.desc(c.contributedAt),
            (c) => OrderingTerm.desc(c.createdAt),
          ]))
        .watch();
  }

  Future<String> createGoal({
    required String name,
    required int targetPaise,
    String? linkedAccountId,
    DateTime? targetDate,
    String iconName = 'savings',
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.savingsGoals).insert(
          SavingsGoalsCompanion.insert(
            id: id,
            name: name.trim(),
            targetPaise: targetPaise,
            linkedAccountId: Value(linkedAccountId),
            targetDate: Value(targetDate),
            iconName: Value(iconName),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> updateGoal({
    required SavingsGoal existing,
    required String name,
    required int targetPaise,
    String? linkedAccountId,
    DateTime? targetDate,
  }) async {
    await (_db.update(_db.savingsGoals)..where((g) => g.id.equals(existing.id)))
        .write(
      SavingsGoalsCompanion(
        name: Value(name.trim()),
        targetPaise: Value(targetPaise),
        linkedAccountId: Value(linkedAccountId),
        targetDate: Value(targetDate),
        isCompleted: Value(existing.savedPaise >= targetPaise),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteGoal(String id) async {
    await (_db.delete(_db.savingsGoals)..where((g) => g.id.equals(id))).go();
  }
}

class SelectedBudgetMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }

  void previousMonth() {
    state = DateTime(state.year, state.month - 1, 1);
  }

  void nextMonth() {
    state = DateTime(state.year, state.month + 1, 1);
  }

  void setMonth(DateTime month) {
    state = DateTime(month.year, month.month, 1);
  }
}

final selectedBudgetMonthProvider =
    NotifierProvider<SelectedBudgetMonthNotifier, DateTime>(
  SelectedBudgetMonthNotifier.new,
);

final budgetsGoalsRepositoryProvider = Provider<BudgetsGoalsRepository>((ref) {
  return BudgetsGoalsRepository(ref.watch(appDatabaseProvider));
});

final monthlyBudgetsRawProvider =
    StreamProvider.family<List<Budget>, String>((ref, monthKey) {
  return ref.watch(budgetsGoalsRepositoryProvider).watchBudgetsForMonth(monthKey);
});

final monthlyExpensesProvider =
    StreamProvider.family<List<Transaction>, String>((ref, monthKey) {
  return ref.watch(budgetsGoalsRepositoryProvider).watchMonthExpenses(monthKey);
});

final monthlyBudgetProgressProvider =
    Provider.family<AsyncValue<List<BudgetWithProgress>>, String>(
        (ref, monthKey) {
  final budgetsAsync = ref.watch(monthlyBudgetsRawProvider(monthKey));
  final expensesAsync = ref.watch(monthlyExpensesProvider(monthKey));
  final categoriesAsync = ref.watch(categoriesProvider);

  if (budgetsAsync.isLoading ||
      expensesAsync.isLoading ||
      categoriesAsync.isLoading) {
    return const AsyncValue.loading();
  }
  if (budgetsAsync.hasError) {
    return AsyncValue.error(
      budgetsAsync.error!,
      budgetsAsync.stackTrace ?? StackTrace.current,
    );
  }
  if (expensesAsync.hasError) {
    return AsyncValue.error(
      expensesAsync.error!,
      expensesAsync.stackTrace ?? StackTrace.current,
    );
  }

  final budgets = budgetsAsync.value ?? const <Budget>[];
  final expenses = expensesAsync.value ?? const <Transaction>[];
  final categories = categoriesAsync.value ?? const <Category>[];

  final categoryMap = <String, Category>{
    for (final c in categories) c.id: c,
  };
  final spentByCategory = <String, int>{};
  for (final tx in expenses) {
    final catId = tx.categoryId;
    if (catId == null) continue;
    spentByCategory[catId] = (spentByCategory[catId] ?? 0) + tx.amountPaise;
  }

  final items = budgets
      .map(
        (b) => BudgetWithProgress(
          budget: b,
          category: categoryMap[b.categoryId],
          spentPaise: spentByCategory[b.categoryId] ?? 0,
        ),
      )
      .toList()
    ..sort((a, b) => b.ratio.compareTo(a.ratio));

  return AsyncValue.data(items);
});

final savingsGoalsProvider = StreamProvider<List<SavingsGoal>>((ref) {
  return ref.watch(budgetsGoalsRepositoryProvider).watchGoals();
});

final goalContributionsProvider =
    StreamProvider.family<List<GoalContribution>, String>((ref, goalId) {
  return ref.watch(budgetsGoalsRepositoryProvider).watchContributions(goalId);
});
