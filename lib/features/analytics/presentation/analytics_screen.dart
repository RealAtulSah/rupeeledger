import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/analytics/data/analytics_providers.dart';

/// Analytics screen featuring period & account filters, KPIs, flat `fl_chart`
/// visualizations (zero gradients), and Top Categories & Merchants cards.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  int? _touchedPieIndex;

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(analyticsFilterProvider);
    final analyticsAsync = ref.watch(analyticsDataProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RupeeScaffoldHeader(
              title: 'Analytics',
              subtitle: _periodLabel(filter),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.pageHorizontalPadding,
                  4,
                  AppTheme.pageHorizontalPadding,
                  32,
                ),
                children: [
                  _FilterBar(
                    filter: filter,
                    accounts: accounts,
                    onPickCustomRange: () => _pickCustomRange(context, filter),
                  ),
                  const SizedBox(height: 14),
                  analyticsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (err, _) => EmptyStateCard(
                      icon: Icons.error_outline,
                      title: 'Could not compute analytics',
                      subtitle: err.toString(),
                    ),
                    data: (data) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _KpiSummaryGrid(data: data),
                        const SizedBox(height: 14),
                        _CategoryDonutCard(
                          data: data,
                          touchedIndex: _touchedPieIndex,
                          onTouchIndexChanged: (idx) {
                            setState(() => _touchedPieIndex = idx);
                          },
                        ),
                        const SizedBox(height: 14),
                        _IncomeExpenseBarCard(
                          buckets: data.barBuckets,
                          period: filter.period,
                        ),
                        const SizedBox(height: 14),
                        _CashflowTrendCard(
                          buckets: data.trendBuckets,
                          period: filter.period,
                        ),
                        const SizedBox(height: 14),
                        _TopCategoriesCard(
                          categories: data.categoryBreakdown,
                          colors: colors,
                          textTheme: textTheme,
                        ),
                        const SizedBox(height: 14),
                        _TopMerchantsCard(
                          merchants: data.topMerchants,
                          colors: colors,
                          textTheme: textTheme,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCustomRange(
    BuildContext context,
    AnalyticsFilter filter,
  ) async {
    final (start, end) = filter.resolveRange();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: filter.customRange ??
          DateTimeRange(
            start: DateHelpers.startOfDay(start),
            end: DateHelpers.startOfDay(end),
          ),
    );
    if (picked != null) {
      ref.read(analyticsFilterProvider.notifier).setCustomRange(picked);
    }
  }

  String _periodLabel(AnalyticsFilter filter) {
    final (start, end) = filter.resolveRange();
    final fmt = DateFormat('d MMM yyyy');
    switch (filter.period) {
      case AnalyticsPeriod.daily:
        return DateHelpers.friendlyDateLabel(start);
      case AnalyticsPeriod.weekly:
        return '${DateFormat('d MMM').format(start)} – ${fmt.format(end)}';
      case AnalyticsPeriod.monthly:
        return DateHelpers.monthTitle(start);
      case AnalyticsPeriod.custom:
        return '${DateFormat('d MMM').format(start)} – ${fmt.format(end)}';
    }
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({
    required this.filter,
    required this.accounts,
    required this.onPickCustomRange,
  });

  final AnalyticsFilter filter;
  final List<Account> accounts;
  final VoidCallback onPickCustomRange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeFg = isDark ? const Color(0xFF0E1013) : Colors.white;
    final notifier = ref.read(analyticsFilterProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              for (final entry in <(AnalyticsPeriod, String)>[
                (AnalyticsPeriod.daily, 'Daily'),
                (AnalyticsPeriod.weekly, 'Weekly'),
                (AnalyticsPeriod.monthly, 'Monthly'),
                (AnalyticsPeriod.custom, 'Custom'),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      if (entry.$1 == AnalyticsPeriod.custom) {
                        onPickCustomRange();
                      } else {
                        notifier.setPeriod(entry.$1);
                      }
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: filter.period == entry.$1
                            ? colors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        entry.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: filter.period == entry.$1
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
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FlatCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                onTap: filter.period == AnalyticsPeriod.custom
                    ? onPickCustomRange
                    : null,
                child: Row(
                  children: [
                    if (filter.period != AnalyticsPeriod.custom)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.stepPeriod(-1),
                        icon: const Icon(Icons.chevron_left, size: 20),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.date_range_outlined, size: 18),
                      ),
                    Expanded(
                      child: Text(
                        _rangeDisplayText(filter),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall,
                      ),
                    ),
                    if (filter.period != AnalyticsPeriod.custom)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.stepPeriod(1),
                        icon: const Icon(Icons.chevron_right, size: 20),
                      )
                    else
                      const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 145,
              child: DropdownButtonFormField<String?>(
                initialValue: accounts.any((a) => a.id == filter.accountId)
                    ? filter.accountId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'All Accounts',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final a in accounts)
                    DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text(
                        a.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: notifier.setAccountFilter,
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _rangeDisplayText(AnalyticsFilter filter) {
    final (start, end) = filter.resolveRange();
    switch (filter.period) {
      case AnalyticsPeriod.daily:
        return DateHelpers.friendlyDateLabel(start);
      case AnalyticsPeriod.weekly:
        return '${DateFormat('d MMM').format(start)} - ${DateFormat('d MMM').format(end)}';
      case AnalyticsPeriod.monthly:
        return DateHelpers.monthTitle(start);
      case AnalyticsPeriod.custom:
        return '${DateFormat('d MMM').format(start)} - ${DateFormat('d MMM').format(end)}';
    }
  }
}

class _KpiSummaryGrid extends StatelessWidget {
  const _KpiSummaryGrid({required this.data});

  final AnalyticsData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final netPositive = data.netSavingsPaise >= 0;
    final rateText = data.totalIncomePaise > 0
        ? '${data.savingsRatePercent.toStringAsFixed(1)}%'
        : '—';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _KpiTile(
                label: 'Total Income',
                child: MoneyText(
                  data.totalIncomePaise,
                  tone: SemanticTone.income,
                  style: textTheme.titleLarge,
                  showDecimals: false,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KpiTile(
                label: 'Total Expense',
                child: MoneyText(
                  data.totalExpensePaise,
                  tone: SemanticTone.expense,
                  style: textTheme.titleLarge,
                  showDecimals: false,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _KpiTile(
                label: 'Net Savings',
                child: MoneyText(
                  data.netSavingsPaise,
                  showSign: true,
                  tone:
                      netPositive ? SemanticTone.income : SemanticTone.expense,
                  style: textTheme.titleLarge,
                  showDecimals: false,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KpiTile(
                label: 'Savings Rate',
                child: Text(
                  rateText,
                  style: CurrencyFormatter.tabularFigures(textTheme.titleLarge)
                      .copyWith(
                    color: data.totalIncomePaise <= 0
                        ? colors.textSecondary
                        : (netPositive ? colors.income : colors.expense),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return FlatCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.bodySmall),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: child,
          ),
        ],
      ),
    );
  }
}

class _CategoryDonutCard extends StatelessWidget {
  const _CategoryDonutCard({
    required this.data,
    required this.touchedIndex,
    required this.onTouchIndexChanged,
  });

  final AnalyticsData data;
  final int? touchedIndex;
  final ValueChanged<int?> onTouchIndexChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Expense by Category', style: textTheme.titleMedium),
              if (data.totalExpensePaise > 0)
                MoneyText(
                  data.totalExpensePaise,
                  style: textTheme.labelLarge,
                  showDecimals: false,
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (data.categoryBreakdown.isEmpty || data.totalExpensePaise <= 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No expenses recorded for this period',
                  style: textTheme.bodySmall,
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 196,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(
                    PieChartData(
                      centerSpaceRadius: 52,
                      sectionsSpace: 2,
                      startDegreeOffset: -90,
                      pieTouchData: PieTouchData(
                        touchCallback: (event, response) {
                          if (!event.isInterestedForInteractions ||
                              response == null ||
                              response.touchedSection == null) {
                            onTouchIndexChanged(null);
                            return;
                          }
                          onTouchIndexChanged(
                            response.touchedSection!.touchedSectionIndex,
                          );
                        },
                      ),
                      sections: [
                        for (var i = 0; i < data.categoryBreakdown.length; i++)
                          PieChartSectionData(
                            value: data.categoryBreakdown[i].amountPaise
                                .toDouble(),
                            color: data.categoryBreakdown[i].color,
                            radius: touchedIndex == i ? 42 : 34,
                            showTitle: false,
                          ),
                      ],
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        touchedIndex != null &&
                                touchedIndex! >= 0 &&
                                touchedIndex! < data.categoryBreakdown.length
                            ? data.categoryBreakdown[touchedIndex!].name
                            : 'Total Spend',
                        style: textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      MoneyText(
                        touchedIndex != null &&
                                touchedIndex! >= 0 &&
                                touchedIndex! < data.categoryBreakdown.length
                            ? data.categoryBreakdown[touchedIndex!].amountPaise
                            : data.totalExpensePaise,
                        style: textTheme.titleSmall,
                        compact: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Divider(height: 1, color: colors.border),
            const SizedBox(height: 10),
            for (final item in data.categoryBreakdown) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: item.color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.name,
                        style: textTheme.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 48,
                      child: Text(
                        '${item.percent.toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: CurrencyFormatter.tabularFigures(
                          textTheme.bodySmall,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    MoneyText(
                      item.amountPaise,
                      style: textTheme.labelLarge,
                      showDecimals: false,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _IncomeExpenseBarCard extends StatelessWidget {
  const _IncomeExpenseBarCard({
    required this.buckets,
    required this.period,
  });

  final List<CashflowBucket> buckets;
  final AnalyticsPeriod period;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    var maxPaise = 0;
    for (final b in buckets) {
      maxPaise = math.max(maxPaise, math.max(b.incomePaise, b.expensePaise));
    }
    final hasValues = maxPaise > 0;
    final maxY = hasValues ? (maxPaise * 1.2) : 100000.0;

    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Income vs Expense', style: textTheme.titleMedium),
                    if (period == AnalyticsPeriod.daily)
                      Text('7-day comparison', style: textTheme.bodySmall),
                  ],
                ),
              ),
              _LegendDot(color: colors.income, label: 'Income'),
              const SizedBox(width: 12),
              _LegendDot(color: colors.expense, label: 'Expense'),
            ],
          ),
          const SizedBox(height: 16),
          if (!hasValues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No income or expense data in this window',
                  style: textTheme.bodySmall,
                ),
              ),
            )
          else
            SizedBox(
              height: 210,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  minY: 0,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: maxY / 4,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: colors.border,
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(
                    show: true,
                    border: Border(
                      bottom: BorderSide(color: colors.border, width: 1),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => colors.textPrimary,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final kind = rodIndex == 0 ? 'Income' : 'Expense';
                        return BarTooltipItem(
                          '$kind\n${CurrencyFormatter.formatCompactPaise(rod.toY.round())}',
                          CurrencyFormatter.tabularFigures(
                            TextStyle(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF0E1013)
                                  : Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 52,
                        interval: maxY / 4,
                        getTitlesWidget: (value, meta) {
                          if (value == meta.max) return const SizedBox.shrink();
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              CurrencyFormatter.formatCompactPaise(
                                value.round(),
                              ),
                              style: CurrencyFormatter.tabularFigures(
                                textTheme.labelSmall,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (value, meta) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= buckets.length) {
                            return const SizedBox.shrink();
                          }
                          final stride = buckets.length > 8 ? 2 : 1;
                          if (idx % stride != 0) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              buckets[idx].label,
                              style: textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < buckets.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 4,
                        barRods: [
                          BarChartRodData(
                            toY: buckets[i].incomePaise.toDouble(),
                            color: colors.income,
                            width: buckets.length > 8 ? 6 : 10,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                          BarChartRodData(
                            toY: buckets[i].expensePaise.toDouble(),
                            color: colors.expense,
                            width: buckets.length > 8 ? 6 : 10,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CashflowTrendCard extends StatelessWidget {
  const _CashflowTrendCard({
    required this.buckets,
    required this.period,
  });

  final List<CashflowBucket> buckets;
  final AnalyticsPeriod period;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    var minNet = 0;
    var maxNet = 0;
    var hasNonZero = false;
    for (final b in buckets) {
      if (b.netPaise != 0) hasNonZero = true;
      minNet = math.min(minNet, b.netPaise);
      maxNet = math.max(maxNet, b.netPaise);
    }

    final span = (maxNet - minNet).abs();
    final pad = span == 0 ? 10000.0 : span * 0.2;
    final minY = minNet - pad;
    final maxY = maxNet + pad;

    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Net Cashflow Trend', style: textTheme.titleMedium),
                  Text(
                    period == AnalyticsPeriod.daily
                        ? 'Daily net cashflow (7 days)'
                        : 'Net income minus expense per period',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
              _LegendDot(color: colors.transfer, label: 'Net'),
            ],
          ),
          const SizedBox(height: 16),
          if (buckets.isEmpty || !hasNonZero)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'Not enough cashflow activity to plot trend',
                  style: textTheme.bodySmall,
                ),
              ),
            )
          else
            SizedBox(
              height: 200,
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: math.max(0, buckets.length - 1).toDouble(),
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: math.max(1, (maxY - minY) / 4),
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: value.abs() < 1
                          ? colors.textSecondary
                          : colors.border,
                      strokeWidth: value.abs() < 1 ? 1.2 : 1,
                    ),
                  ),
                  borderData: FlBorderData(
                    show: true,
                    border: Border(
                      bottom: BorderSide(color: colors.border, width: 1),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => colors.textPrimary,
                      getTooltipItems: (spots) {
                        return spots.map((spot) {
                          final idx = spot.x.round();
                          final label =
                              (idx >= 0 && idx < buckets.length)
                                  ? buckets[idx].label
                                  : '';
                          return LineTooltipItem(
                            '$label\n${CurrencyFormatter.formatCompactPaise(spot.y.round(), showSign: true)}',
                            CurrencyFormatter.tabularFigures(
                              TextStyle(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFF0E1013)
                                    : Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList();
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 54,
                        interval: math.max(1, (maxY - minY) / 4),
                        getTitlesWidget: (value, meta) {
                          if (value == meta.max || value == meta.min) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              CurrencyFormatter.formatCompactPaise(
                                value.round(),
                              ),
                              style: CurrencyFormatter.tabularFigures(
                                textTheme.labelSmall,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        interval: 1,
                        getTitlesWidget: (value, meta) {
                          final idx = value.round();
                          if (idx < 0 || idx >= buckets.length) {
                            return const SizedBox.shrink();
                          }
                          final stride = buckets.length > 15
                              ? 5
                              : (buckets.length > 8 ? 2 : 1);
                          if (idx % stride != 0 &&
                              idx != buckets.length - 1) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              buckets[idx].label,
                              style: textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (var i = 0; i < buckets.length; i++)
                          FlSpot(i.toDouble(), buckets[i].netPaise.toDouble()),
                      ],
                      isCurved: false,
                      color: colors.transfer,
                      barWidth: 2.5,
                      isStrokeCapRound: true,
                      dotData: FlDotData(
                        show: buckets.length <= 14,
                        getDotPainter: (spot, percent, barData, index) {
                          return FlDotCirclePainter(
                            radius: 3.5,
                            color: colors.transfer,
                            strokeWidth: 1.5,
                            strokeColor: colors.surface,
                          );
                        },
                      ),
                      // Strictly ZERO area gradient
                      belowBarData: BarAreaData(show: false),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TopCategoriesCard extends StatelessWidget {
  const _TopCategoriesCard({
    required this.categories,
    required this.colors,
    required this.textTheme,
  });

  final List<CategoryBreakdownItem> categories;
  final RupeeColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final top = categories.take(5).toList();
    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Top Categories', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          if (top.isEmpty)
            Text('No expense categories in this period', style: textTheme.bodySmall)
          else
            for (var i = 0; i < top.length; i++) ...[
              _RankedRow(
                rank: i + 1,
                title: top[i].name,
                subtitle: '${top[i].transactionCount} txns · ${top[i].percent.toStringAsFixed(1)}%',
                amountPaise: top[i].amountPaise,
                barColor: top[i].color,
                ratio: (top[i].percent / 100.0).clamp(0.0, 1.0),
              ),
              if (i < top.length - 1) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _TopMerchantsCard extends StatelessWidget {
  const _TopMerchantsCard({
    required this.merchants,
    required this.colors,
    required this.textTheme,
  });

  final List<MerchantBreakdownItem> merchants;
  final RupeeColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return FlatCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Top Merchants', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          if (merchants.isEmpty)
            Text('No merchant expenses in this period', style: textTheme.bodySmall)
          else
            for (var i = 0; i < merchants.length; i++) ...[
              _RankedRow(
                rank: i + 1,
                title: merchants[i].merchant,
                subtitle:
                    '${merchants[i].transactionCount} txns · ${merchants[i].percent.toStringAsFixed(1)}%',
                amountPaise: merchants[i].amountPaise,
                barColor: colors.accent,
                ratio: (merchants[i].percent / 100.0).clamp(0.0, 1.0),
              ),
              if (i < merchants.length - 1) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow({
    required this.rank,
    required this.title,
    required this.subtitle,
    required this.amountPaise,
    required this.barColor,
    required this.ratio,
  });

  final int rank;
  final String title;
  final String subtitle;
  final int amountPaise;
  final Color barColor;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: colors.border),
              ),
              child: Text(
                '$rank',
                style: CurrencyFormatter.tabularFigures(textTheme.labelSmall),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: CurrencyFormatter.tabularFigures(textTheme.bodySmall),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            MoneyText(
              amountPaise,
              style: textTheme.labelLarge,
              showDecimals: false,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          height: 5,
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: BorderRadius.circular(3),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: ratio.clamp(0.02, 1.0),
            child: Container(
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: textTheme.labelSmall),
      ],
    );
  }
}
