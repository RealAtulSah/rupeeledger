import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';

enum AnalyticsPeriod { daily, weekly, monthly, custom }

/// Filter state for [AnalyticsScreen].
@immutable
class AnalyticsFilter {
  const AnalyticsFilter({
    required this.period,
    required this.anchorDate,
    this.customRange,
    this.accountId,
  });

  final AnalyticsPeriod period;
  final DateTime anchorDate;
  final DateTimeRange? customRange;
  final String? accountId;

  (DateTime, DateTime) resolveRange() {
    switch (period) {
      case AnalyticsPeriod.daily:
        return (
          DateHelpers.startOfDay(anchorDate),
          DateHelpers.endOfDay(anchorDate),
        );
      case AnalyticsPeriod.weekly:
        return (
          DateHelpers.startOfWeek(anchorDate),
          DateHelpers.endOfWeek(anchorDate),
        );
      case AnalyticsPeriod.monthly:
        return (
          DateHelpers.startOfMonth(anchorDate),
          DateHelpers.endOfMonth(anchorDate),
        );
      case AnalyticsPeriod.custom:
        final range = customRange;
        if (range != null) {
          return (
            DateHelpers.startOfDay(range.start),
            DateHelpers.endOfDay(range.end),
          );
        }
        return (
          DateHelpers.startOfMonth(anchorDate),
          DateHelpers.endOfMonth(anchorDate),
        );
    }
  }

  AnalyticsFilter copyWith({
    AnalyticsPeriod? period,
    DateTime? anchorDate,
    DateTimeRange? customRange,
    String? accountId,
    bool clearAccountId = false,
  }) {
    return AnalyticsFilter(
      period: period ?? this.period,
      anchorDate: anchorDate ?? this.anchorDate,
      customRange: customRange ?? this.customRange,
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
    );
  }
}

class CategoryBreakdownItem {
  const CategoryBreakdownItem({
    required this.categoryId,
    required this.name,
    required this.amountPaise,
    required this.percent,
    required this.transactionCount,
    required this.color,
  });

  final String categoryId;
  final String name;
  final int amountPaise;
  final double percent;
  final int transactionCount;
  final Color color;
}

class MerchantBreakdownItem {
  const MerchantBreakdownItem({
    required this.merchant,
    required this.amountPaise,
    required this.percent,
    required this.transactionCount,
  });

  final String merchant;
  final int amountPaise;
  final double percent;
  final int transactionCount;
}

class CashflowBucket {
  const CashflowBucket({
    required this.label,
    required this.incomePaise,
    required this.expensePaise,
  });

  final String label;
  final int incomePaise;
  final int expensePaise;

  int get netPaise => incomePaise - expensePaise;
}

class AnalyticsData {
  const AnalyticsData({
    required this.rangeStart,
    required this.rangeEnd,
    required this.totalIncomePaise,
    required this.totalExpensePaise,
    required this.categoryBreakdown,
    required this.topMerchants,
    required this.barBuckets,
    required this.trendBuckets,
  });

  final DateTime rangeStart;
  final DateTime rangeEnd;
  final int totalIncomePaise;
  final int totalExpensePaise;
  final List<CategoryBreakdownItem> categoryBreakdown;
  final List<MerchantBreakdownItem> topMerchants;
  final List<CashflowBucket> barBuckets;
  final List<CashflowBucket> trendBuckets;

  int get netSavingsPaise => totalIncomePaise - totalExpensePaise;

  double get savingsRatePercent {
    if (totalIncomePaise <= 0) return 0.0;
    return (netSavingsPaise / totalIncomePaise) * 100.0;
  }
}

class AnalyticsFilterNotifier extends Notifier<AnalyticsFilter> {
  @override
  AnalyticsFilter build() {
    return AnalyticsFilter(
      period: AnalyticsPeriod.monthly,
      anchorDate: DateTime.now(),
    );
  }

  void setPeriod(AnalyticsPeriod period) {
    state = state.copyWith(period: period);
  }

  void setCustomRange(DateTimeRange range) {
    state = state.copyWith(
      period: AnalyticsPeriod.custom,
      customRange: range,
    );
  }

  void setAccountFilter(String? accountId) {
    if (accountId == null) {
      state = state.copyWith(clearAccountId: true);
    } else {
      state = state.copyWith(accountId: accountId);
    }
  }

  void stepPeriod(int delta) {
    final anchor = state.anchorDate;
    switch (state.period) {
      case AnalyticsPeriod.daily:
        state = state.copyWith(
          anchorDate: DateTime(anchor.year, anchor.month, anchor.day + delta),
        );
      case AnalyticsPeriod.weekly:
        state = state.copyWith(
          anchorDate: DateTime(
            anchor.year,
            anchor.month,
            anchor.day + (delta * 7),
          ),
        );
      case AnalyticsPeriod.monthly:
        state = state.copyWith(
          anchorDate: DateTime(anchor.year, anchor.month + delta, 1),
        );
      case AnalyticsPeriod.custom:
        break;
    }
  }
}

final analyticsFilterProvider =
    NotifierProvider<AnalyticsFilterNotifier, AnalyticsFilter>(
  AnalyticsFilterNotifier.new,
);

/// Watches transactions within [start, end] (inclusive).
final _transactionsInWindowProvider = StreamProvider.family<
    List<Transaction>,
    ({DateTime start, DateTime end})>((ref, window) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.transactions)
        ..where(
          (t) =>
              t.occurredAt.isBiggerOrEqualValue(window.start) &
              t.occurredAt.isSmallerOrEqualValue(window.end),
        )
        ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
      .watch();
});

/// Strictly flat solid colors for charts (zero gradients).
const List<Color> analyticsFlatPalette = <Color>[
  Color(0xFF111827),
  Color(0xFF1D4ED8),
  Color(0xFF15803D),
  Color(0xFFB45309),
  Color(0xFFB91C1C),
  Color(0xFF0F766E),
  Color(0xFF4338CA),
  Color(0xFF6B7280),
];

final analyticsDataProvider = Provider<AsyncValue<AnalyticsData>>((ref) {
  final filter = ref.watch(analyticsFilterProvider);
  final (rangeStart, rangeEnd) = filter.resolveRange();

  // For Daily period, fetch a 7-day window ending on rangeEnd so Bar/Line charts
  // display a 7-day comparison while KPIs & Donut reflect the selected day.
  final queryStart = filter.period == AnalyticsPeriod.daily
      ? DateHelpers.startOfDay(
          rangeStart.subtract(const Duration(days: 6)),
        )
      : rangeStart;

  final txAsync = ref.watch(
    _transactionsInWindowProvider((start: queryStart, end: rangeEnd)),
  );
  final categoriesAsync = ref.watch(categoriesProvider);

  if (txAsync.isLoading || categoriesAsync.isLoading) {
    return const AsyncValue.loading();
  }
  if (txAsync.hasError) {
    return AsyncValue.error(
      txAsync.error!,
      txAsync.stackTrace ?? StackTrace.current,
    );
  }

  final allTxs = txAsync.value ?? const <Transaction>[];
  final categories = categoriesAsync.value ?? const <Category>[];
  final categoryMap = <String, Category>{
    for (final c in categories) c.id: c,
  };

  bool matchesAccount(Transaction tx) {
    final accId = filter.accountId;
    if (accId == null) return true;
    return tx.accountId == accId || tx.toAccountId == accId;
  }

  final scopedWindowTxs = allTxs.where(matchesAccount).toList();
  final kpiTxs = scopedWindowTxs
      .where(
        (t) =>
            !t.occurredAt.isBefore(rangeStart) &&
            !t.occurredAt.isAfter(rangeEnd),
      )
      .toList();

  var totalIncome = 0;
  var totalExpense = 0;

  final categoryTotals = <String, int>{};
  final categoryCounts = <String, int>{};
  final merchantTotals = <String, int>{};
  final merchantCounts = <String, int>{};

  for (final tx in kpiTxs) {
    if (tx.type == TransactionTypes.income) {
      totalIncome += tx.amountPaise;
    } else if (tx.type == TransactionTypes.expense) {
      totalExpense += tx.amountPaise;

      final catKey = tx.categoryId ?? 'uncategorized';
      categoryTotals[catKey] = (categoryTotals[catKey] ?? 0) + tx.amountPaise;
      categoryCounts[catKey] = (categoryCounts[catKey] ?? 0) + 1;

      final rawMerchant = tx.merchant?.trim();
      final merchantKey =
          (rawMerchant != null && rawMerchant.isNotEmpty) ? rawMerchant : tx.title.trim();
      if (merchantKey.isNotEmpty) {
        merchantTotals[merchantKey] =
            (merchantTotals[merchantKey] ?? 0) + tx.amountPaise;
        merchantCounts[merchantKey] = (merchantCounts[merchantKey] ?? 0) + 1;
      }
    }
  }

  final sortedCategoryEntries = categoryTotals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final categoryBreakdown = <CategoryBreakdownItem>[];
  for (var i = 0; i < sortedCategoryEntries.length; i++) {
    final entry = sortedCategoryEntries[i];
    final catName = entry.key == 'uncategorized'
        ? 'Uncategorized'
        : (categoryMap[entry.key]?.name ?? 'Other');
    final percent =
        totalExpense > 0 ? (entry.value / totalExpense) * 100.0 : 0.0;
    categoryBreakdown.add(
      CategoryBreakdownItem(
        categoryId: entry.key,
        name: catName,
        amountPaise: entry.value,
        percent: percent,
        transactionCount: categoryCounts[entry.key] ?? 0,
        color: analyticsFlatPalette[i % analyticsFlatPalette.length],
      ),
    );
  }

  final sortedMerchantEntries = merchantTotals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final topMerchants = sortedMerchantEntries.take(6).map((entry) {
    final percent =
        totalExpense > 0 ? (entry.value / totalExpense) * 100.0 : 0.0;
    return MerchantBreakdownItem(
      merchant: entry.key,
      amountPaise: entry.value,
      percent: percent,
      transactionCount: merchantCounts[entry.key] ?? 0,
    );
  }).toList();

  final barBuckets = _buildBarBuckets(
    filter: filter,
    rangeStart: queryStart,
    rangeEnd: rangeEnd,
    txs: scopedWindowTxs,
  );

  final trendBuckets = _buildTrendBuckets(
    filter: filter,
    rangeStart: queryStart,
    rangeEnd: rangeEnd,
    txs: scopedWindowTxs,
  );

  return AsyncValue.data(
    AnalyticsData(
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      totalIncomePaise: totalIncome,
      totalExpensePaise: totalExpense,
      categoryBreakdown: categoryBreakdown,
      topMerchants: topMerchants,
      barBuckets: barBuckets,
      trendBuckets: trendBuckets,
    ),
  );
});

List<CashflowBucket> _buildBarBuckets({
  required AnalyticsFilter filter,
  required DateTime rangeStart,
  required DateTime rangeEnd,
  required List<Transaction> txs,
}) {
  final dayFormat = DateFormat('E');
  final shortDateFormat = DateFormat('d/M');
  final monthFormat = DateFormat('MMM');

  if (filter.period == AnalyticsPeriod.daily ||
      filter.period == AnalyticsPeriod.weekly) {
    final start = DateHelpers.startOfDay(rangeStart);
    return List.generate(7, (i) {
      final day = DateTime(start.year, start.month, start.day + i);
      final dayEnd = DateHelpers.endOfDay(day);
      return _sumBucket(
        label: filter.period == AnalyticsPeriod.daily
            ? shortDateFormat.format(day)
            : dayFormat.format(day),
        start: day,
        end: dayEnd,
        txs: txs,
      );
    });
  }

  if (filter.period == AnalyticsPeriod.monthly) {
    final year = rangeStart.year;
    final month = rangeStart.month;
    final lastDay = DateTime(year, month + 1, 0).day;
    final ranges = <(String, int, int)>[
      ('W1', 1, 7),
      ('W2', 8, 14),
      ('W3', 15, 21),
      ('W4', 22, lastDay),
    ];
    return [
      for (final (label, dStart, dEnd) in ranges)
        _sumBucket(
          label: label,
          start: DateTime(year, month, dStart),
          end: DateHelpers.endOfDay(DateTime(year, month, dEnd)),
          txs: txs,
        ),
    ];
  }

  // Custom period: adapt bucket granularity based on total span.
  final totalDays =
      DateHelpers.startOfDay(rangeEnd).difference(DateHelpers.startOfDay(rangeStart)).inDays + 1;
  if (totalDays <= 10) {
    final start = DateHelpers.startOfDay(rangeStart);
    return List.generate(totalDays, (i) {
      final day = DateTime(start.year, start.month, start.day + i);
      return _sumBucket(
        label: shortDateFormat.format(day),
        start: day,
        end: DateHelpers.endOfDay(day),
        txs: txs,
      );
    });
  }
  if (totalDays <= 90) {
    final buckets = <CashflowBucket>[];
    var cursor = DateHelpers.startOfDay(rangeStart);
    final endCap = DateHelpers.endOfDay(rangeEnd);
    while (!cursor.isAfter(endCap)) {
      final next = DateTime(cursor.year, cursor.month, cursor.day + 6);
      final bucketEnd = next.isAfter(endCap) ? endCap : DateHelpers.endOfDay(next);
      buckets.add(
        _sumBucket(
          label: shortDateFormat.format(cursor),
          start: cursor,
          end: bucketEnd,
          txs: txs,
        ),
      );
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
    }
    return buckets;
  }

  final buckets = <CashflowBucket>[];
  var cursor = DateTime(rangeStart.year, rangeStart.month, 1);
  final endCap = DateHelpers.endOfDay(rangeEnd);
  while (!cursor.isAfter(endCap)) {
    final monthEnd = DateHelpers.endOfMonth(cursor);
    buckets.add(
      _sumBucket(
        label: monthFormat.format(cursor),
        start: cursor.isBefore(rangeStart) ? rangeStart : cursor,
        end: monthEnd.isAfter(endCap) ? endCap : monthEnd,
        txs: txs,
      ),
    );
    cursor = DateTime(cursor.year, cursor.month + 1, 1);
  }
  return buckets;
}

List<CashflowBucket> _buildTrendBuckets({
  required AnalyticsFilter filter,
  required DateTime rangeStart,
  required DateTime rangeEnd,
  required List<Transaction> txs,
}) {
  final dayNumFormat = DateFormat('d');
  final shortDateFormat = DateFormat('d/M');

  if (filter.period == AnalyticsPeriod.monthly) {
    final year = rangeStart.year;
    final month = rangeStart.month;
    final lastDay = DateTime(year, month + 1, 0).day;
    return List.generate(lastDay, (i) {
      final day = DateTime(year, month, i + 1);
      return _sumBucket(
        label: dayNumFormat.format(day),
        start: day,
        end: DateHelpers.endOfDay(day),
        txs: txs,
      );
    });
  }

  final totalDays =
      DateHelpers.startOfDay(rangeEnd).difference(DateHelpers.startOfDay(rangeStart)).inDays + 1;
  if (totalDays <= 31) {
    final start = DateHelpers.startOfDay(rangeStart);
    return List.generate(totalDays, (i) {
      final day = DateTime(start.year, start.month, start.day + i);
      return _sumBucket(
        label: shortDateFormat.format(day),
        start: day,
        end: DateHelpers.endOfDay(day),
        txs: txs,
      );
    });
  }

  return _buildBarBuckets(
    filter: filter,
    rangeStart: rangeStart,
    rangeEnd: rangeEnd,
    txs: txs,
  );
}

CashflowBucket _sumBucket({
  required String label,
  required DateTime start,
  required DateTime end,
  required List<Transaction> txs,
}) {
  var income = 0;
  var expense = 0;
  for (final tx in txs) {
    if (tx.occurredAt.isBefore(start) || tx.occurredAt.isAfter(end)) continue;
    if (tx.type == TransactionTypes.income) {
      income += tx.amountPaise;
    } else if (tx.type == TransactionTypes.expense) {
      expense += tx.amountPaise;
    }
  }
  return CashflowBucket(
    label: label,
    incomePaise: income,
    expensePaise: expense,
  );
}
