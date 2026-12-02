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
import 'package:rupeeledger/features/transactions/data/transactions_providers.dart';
import 'package:rupeeledger/features/transactions/presentation/transaction_widgets.dart';

/// Full searchable, filterable daily-grouped transaction ledger.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final filter = ref.watch(transactionFilterProvider);
    final filteredAsync = ref.watch(filteredTransactionsProvider);
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final subCategories =
        ref.watch(allSubCategoriesProvider).value ?? const <SubCategory>[];

    final accountsById = {for (final a in accounts) a.id: a};
    final categoriesById = {for (final c in categories) c.id: c};
    final subCategoriesById = {for (final s in subCategories) s.id: s};

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'Quick Add',
        onPressed: () => context.push(AppRoutes.quickAdd),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            RupeeScaffoldHeader(
              title: 'Ledger',
              subtitle: 'All income, expenses, and transfers',
              trailing: OutlinedButton.icon(
                onPressed: () => _openFilterSheet(context),
                icon: const Icon(Icons.tune, size: 18),
                label: Text(
                  filter.activeFilterCount > 0
                      ? 'Filter (${filter.activeFilterCount})'
                      : 'Filter',
                ),
              ),
            ),
            Padding(
              padding: AppTheme.horizontalPagePadding,
              child: TextField(
                controller: _searchController,
                onChanged: (value) =>
                    ref.read(transactionFilterProvider.notifier).setQuery(value),
                decoration: InputDecoration(
                  hintText: 'Search title, merchant, note, or #tag',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: filter.query.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(transactionFilterProvider.notifier)
                                .setQuery('');
                          },
                          icon: const Icon(Icons.close, size: 18),
                        )
                      : null,
                ),
              ),
            ),
            if (filter.activeFilterCount > 0) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: AppTheme.horizontalPagePadding,
                  children: [
                    if (filter.type != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          label: Text(_capitalize(filter.type!)),
                          onDeleted: () => ref
                              .read(transactionFilterProvider.notifier)
                              .update(filter.copyWith(type: () => null)),
                        ),
                      ),
                    if (filter.accountId != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          label: Text(
                            accountsById[filter.accountId]?.name ?? 'Account',
                          ),
                          onDeleted: () => ref
                              .read(transactionFilterProvider.notifier)
                              .update(filter.copyWith(accountId: () => null)),
                        ),
                      ),
                    if (filter.categoryId != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          label: Text(
                            categoriesById[filter.categoryId]?.name ?? 'Category',
                          ),
                          onDeleted: () => ref
                              .read(transactionFilterProvider.notifier)
                              .update(filter.copyWith(categoryId: () => null)),
                        ),
                      ),
                    if (filter.tag != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          label: Text('#${filter.tag}'),
                          onDeleted: () => ref
                              .read(transactionFilterProvider.notifier)
                              .update(filter.copyWith(tag: () => null)),
                        ),
                      ),
                    if (filter.dateRange != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          label: Text(
                            '${DateHelpers.friendlyDateLabel(filter.dateRange!.start)} - ${DateHelpers.friendlyDateLabel(filter.dateRange!.end)}',
                          ),
                          onDeleted: () => ref
                              .read(transactionFilterProvider.notifier)
                              .update(filter.copyWith(dateRange: () => null)),
                        ),
                      ),
                    ActionChip(
                      label: const Text('Clear all'),
                      onPressed: () {
                        _searchController.clear();
                        ref.read(transactionFilterProvider.notifier).clearAll();
                      },
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: filteredAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Padding(
                  padding: AppTheme.pagePadding,
                  child: EmptyStateCard(
                    icon: Icons.error_outline,
                    title: 'Could not load transactions',
                    subtitle: '$err',
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return Padding(
                      padding: AppTheme.pagePadding,
                      child: EmptyStateCard(
                        icon: Icons.receipt_long_outlined,
                        title: filter.hasAnyFilter
                            ? 'No matching transactions'
                            : 'No transactions yet',
                        subtitle: filter.hasAnyFilter
                            ? 'Try adjusting your search or filters.'
                            : 'Tap + to record your first income, expense, or transfer.',
                        actionLabel: filter.hasAnyFilter
                            ? 'Clear Filters'
                            : 'Add Transaction',
                        onAction: () {
                          if (filter.hasAnyFilter) {
                            _searchController.clear();
                            ref
                                .read(transactionFilterProvider.notifier)
                                .clearAll();
                          } else {
                            context.push(AppRoutes.quickAdd);
                          }
                        },
                      ),
                    );
                  }

                  final groups = _groupByDay(items);
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.pageHorizontalPadding,
                      4,
                      AppTheme.pageHorizontalPadding,
                      96,
                    ),
                    itemCount: groups.length,
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (index > 0) const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Text(
                                  DateHelpers.friendlyDateLabel(group.day),
                                  style: Theme.of(context).textTheme.labelMedium,
                                ),
                                const Spacer(),
                                MoneyText(
                                  group.netPaise,
                                  showSign: group.netPaise != 0,
                                  tone: group.netPaise > 0
                                      ? SemanticTone.income
                                      : (group.netPaise < 0
                                          ? SemanticTone.expense
                                          : SemanticTone.neutral),
                                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                        color: group.netPaise > 0
                                            ? colors.income
                                            : (group.netPaise < 0
                                                ? colors.expense
                                                : colors.textSecondary),
                                      ),
                                ),
                              ],
                            ),
                          ),
                          for (final item in group.items) ...[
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
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<_DailyGroup> _groupByDay(List<TransactionWithTags> items) {
    final grouped = <DateTime, List<TransactionWithTags>>{};
    for (final item in items) {
      final day = DateHelpers.startOfDay(item.transaction.occurredAt);
      (grouped[day] ??= <TransactionWithTags>[]).add(item);
    }
    return [
      for (final entry in grouped.entries)
        _DailyGroup(
          day: entry.key,
          items: entry.value,
          netPaise: entry.value.fold<int>(0, (sum, item) {
            switch (item.transaction.type) {
              case TransactionTypes.income:
                return sum + item.transaction.amountPaise;
              case TransactionTypes.expense:
                return sum - item.transaction.amountPaise;
              default:
                return sum;
            }
          }),
        ),
    ];
  }

  Future<void> _openFilterSheet(BuildContext context) async {
    final current = ref.read(transactionFilterProvider);
    final result = await showModalBottomSheet<TransactionFilter>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TransactionFilterSheet(initial: current),
    );
    if (result != null) {
      ref.read(transactionFilterProvider.notifier).update(result);
    }
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

class _DailyGroup {
  const _DailyGroup({
    required this.day,
    required this.items,
    required this.netPaise,
  });

  final DateTime day;
  final List<TransactionWithTags> items;
  final int netPaise;
}

class _TransactionFilterSheet extends ConsumerStatefulWidget {
  const _TransactionFilterSheet({required this.initial});

  final TransactionFilter initial;

  @override
  ConsumerState<_TransactionFilterSheet> createState() =>
      _TransactionFilterSheetState();
}

class _TransactionFilterSheetState
    extends ConsumerState<_TransactionFilterSheet> {
  String? _type;
  String? _accountId;
  String? _categoryId;
  String? _tag;
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    _type = widget.initial.type;
    _accountId = widget.initial.accountId;
    _categoryId = widget.initial.categoryId;
    _tag = widget.initial.tag;
    _dateRange = widget.initial.dateRange;
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final tags = ref.watch(allTransactionTagsProvider).value ?? const <String>[];

    final filteredCategories = _type == null
        ? categories
        : categories.where((c) => c.type == _type).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filter Ledger',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _type = null;
                        _accountId = null;
                        _categoryId = null;
                        _tag = null;
                        _dateRange = null;
                      });
                    },
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('Type', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All'),
                    selected: _type == null,
                    onSelected: (_) => setState(() {
                      _type = null;
                    }),
                  ),
                  for (final t in const [
                    (TransactionTypes.expense, 'Expense'),
                    (TransactionTypes.income, 'Income'),
                    (TransactionTypes.transfer, 'Transfer'),
                  ])
                    ChoiceChip(
                      label: Text(t.$2),
                      selected: _type == t.$1,
                      onSelected: (_) => setState(() {
                        _type = t.$1;
                        if (_categoryId != null &&
                            !categories.any(
                              (c) => c.id == _categoryId && c.type == _type,
                            )) {
                          _categoryId = null;
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String?>(
                initialValue: _accountId,
                decoration: const InputDecoration(labelText: 'Account'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Accounts'),
                  ),
                  for (final a in accounts)
                    DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text(a.name),
                    ),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: filteredCategories.any((c) => c.id == _categoryId)
                    ? _categoryId
                    : null,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Categories'),
                  ),
                  for (final c in filteredCategories)
                    DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(c.name),
                    ),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: tags.contains(_tag) ? _tag : null,
                  decoration: const InputDecoration(labelText: 'Tag'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Tags'),
                    ),
                    for (final tag in tags)
                      DropdownMenuItem<String?>(
                        value: tag,
                        child: Text('#$tag'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _tag = v),
                ),
              ],
              const SizedBox(height: 14),
              Text('Date Range', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All Time'),
                    selected: _dateRange == null,
                    onSelected: (_) => setState(() => _dateRange = null),
                  ),
                  ActionChip(
                    label: const Text('This Month'),
                    onPressed: () {
                      final now = DateTime.now();
                      setState(() {
                        _dateRange = DateTimeRange(
                          start: DateHelpers.startOfMonth(now),
                          end: DateHelpers.endOfMonth(now),
                        );
                      });
                    },
                  ),
                  ActionChip(
                    label: const Text('Last 7 Days'),
                    onPressed: () {
                      final now = DateTime.now();
                      setState(() {
                        _dateRange = DateTimeRange(
                          start: DateHelpers.startOfDay(
                            now.subtract(const Duration(days: 6)),
                          ),
                          end: DateHelpers.endOfDay(now),
                        );
                      });
                    },
                  ),
                  ActionChip(
                    label: Text(
                      _dateRange == null
                          ? 'Pick Custom...'
                          : '${DateHelpers.friendlyDateLabel(_dateRange!.start)} - ${DateHelpers.friendlyDateLabel(_dateRange!.end)}',
                    ),
                    onPressed: () async {
                      final picked = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                        initialDateRange: _dateRange,
                      );
                      if (picked != null) {
                        setState(() => _dateRange = picked);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop(
                    widget.initial.copyWith(
                      type: () => _type,
                      accountId: () => _accountId,
                      categoryId: () => _categoryId,
                      tag: () => _tag,
                      dateRange: () => _dateRange,
                    ),
                  );
                },
                child: const Text('Apply Filters'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
