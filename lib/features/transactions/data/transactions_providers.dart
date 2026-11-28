import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';

/// Strict integer-paise parser avoiding floating-point rounding drift.
///
/// Accepts formats like `"1,250.50"`, `"₹500"`, `".50"`, or `"-1200"`.
/// Returns `null` if invalid or if negative when [allowNegative] is `false`.
int? parseRupeesToPaiseStrict(String raw, {bool allowNegative = false}) {
  var cleaned = raw.replaceAll('₹', '').replaceAll(',', '').trim();
  if (cleaned.isEmpty) return null;

  var isNegative = false;
  if (cleaned.startsWith('-')) {
    if (!allowNegative) return null;
    isNegative = true;
    cleaned = cleaned.substring(1).trim();
  } else if (cleaned.startsWith('+')) {
    cleaned = cleaned.substring(1).trim();
  }

  if (cleaned.isEmpty) return null;
  final match = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(cleaned);
  if (match == null) return null;

  final wholePart = match.group(1) ?? '';
  final fracPart = match.group(2) ?? '';
  if (wholePart.isEmpty && fracPart.isEmpty) return null;
  if (fracPart.length > 2) return null;

  final rupees = wholePart.isEmpty ? 0 : int.tryParse(wholePart);
  if (rupees == null) return null;

  final paddedFrac = fracPart.padRight(2, '0');
  final paiseFraction = int.tryParse(paddedFrac);
  if (paiseFraction == null) return null;

  final total = (rupees * 100) + paiseFraction;
  return isNegative ? -total : total;
}

/// Formats integer paise to plain decimal string for text field initialization.
String formatPaiseForInput(int paise) {
  final sign = paise < 0 ? '-' : '';
  final abs = paise.abs();
  final rupees = abs ~/ 100;
  final rem = abs % 100;
  if (rem == 0) return '$sign$rupees';
  return '$sign$rupees.${rem.toString().padLeft(2, '0')}';
}

/// Bundled transaction row with its attached tags.
class TransactionWithTags {
  const TransactionWithTags({
    required this.transaction,
    required this.tags,
  });

  final Transaction transaction;
  final List<String> tags;
}

/// Watches distinct tags across all transactions for filter & autocomplete.
final allTransactionTagsProvider = StreamProvider<List<String>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.transactionTags).watch().map((rows) {
    final set = rows.map((r) => r.tag.trim()).where((t) => t.isNotEmpty).toSet();
    final sorted = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  });
});

/// Fetches a single transaction with tags for editing.
final transactionWithTagsProvider =
    FutureProvider.family<TransactionWithTags?, String>((ref, id) async {
  final db = ref.watch(appDatabaseProvider);
  final tx = await (db.select(db.transactions)..where((t) => t.id.equals(id)))
      .getSingleOrNull();
  if (tx == null) return null;
  final tagRows = await (db.select(db.transactionTags)
        ..where((t) => t.transactionId.equals(id)))
      .get();
  return TransactionWithTags(
    transaction: tx,
    tags: tagRows.map((r) => r.tag).toList(),
  );
});

/// Filter state for [TransactionsScreen].
@immutable
class TransactionFilter {
  const TransactionFilter({
    this.query = '',
    this.type,
    this.accountId,
    this.categoryId,
    this.tag,
    this.dateRange,
  });

  final String query;
  final String? type;
  final String? accountId;
  final String? categoryId;
  final String? tag;
  final DateTimeRange? dateRange;

  int get activeFilterCount {
    var count = 0;
    if (type != null) count++;
    if (accountId != null) count++;
    if (categoryId != null) count++;
    if (tag != null) count++;
    if (dateRange != null) count++;
    return count;
  }

  bool get hasAnyFilter => query.trim().isNotEmpty || activeFilterCount > 0;

  TransactionFilter copyWith({
    String? query,
    String? Function()? type,
    String? Function()? accountId,
    String? Function()? categoryId,
    String? Function()? tag,
    DateTimeRange? Function()? dateRange,
  }) {
    return TransactionFilter(
      query: query ?? this.query,
      type: type != null ? type() : this.type,
      accountId: accountId != null ? accountId() : this.accountId,
      categoryId: categoryId != null ? categoryId() : this.categoryId,
      tag: tag != null ? tag() : this.tag,
      dateRange: dateRange != null ? dateRange() : this.dateRange,
    );
  }
}

class TransactionFilterNotifier extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => const TransactionFilter();

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  void update(TransactionFilter next) {
    state = next;
  }

  void clearAll() {
    state = const TransactionFilter();
  }
}

final transactionFilterProvider =
    NotifierProvider<TransactionFilterNotifier, TransactionFilter>(
  TransactionFilterNotifier.new,
);

/// Watches transactions table directly and merges tags cleanly without losing updates.
final ledgerTransactionsStreamProvider =
    StreamProvider<List<TransactionWithTags>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final txAsync = ref.watch(_rawTransactionsProvider);
  final tagsAsync = ref.watch(_rawTagsProvider);

  final txs = txAsync.value ?? const <Transaction>[];
  final tagRows = tagsAsync.value ?? const <TransactionTag>[];

  // Emit synchronously once both streams have values; fall back to Stream.value
  // when loading/updating.
  if (txAsync.isLoading && !txAsync.hasValue) {
    return (db.select(db.transactions)
          ..orderBy([
            (t) => OrderingTerm.desc(t.occurredAt),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch()
        .asyncMap((rows) async {
      final tags = await db.select(db.transactionTags).get();
      return _joinTransactionsAndTags(rows, tags);
    });
  }

  return Stream.value(_joinTransactionsAndTags(txs, tagRows));
});

final _rawTransactionsProvider = StreamProvider<List<Transaction>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.transactions)
        ..orderBy([
          (t) => OrderingTerm.desc(t.occurredAt),
          (t) => OrderingTerm.desc(t.createdAt),
        ]))
      .watch();
});

final _rawTagsProvider = StreamProvider<List<TransactionTag>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.transactionTags).watch();
});

List<TransactionWithTags> _joinTransactionsAndTags(
  List<Transaction> txs,
  List<TransactionTag> tagRows,
) {
  final map = <String, List<String>>{};
  for (final row in tagRows) {
    (map[row.transactionId] ??= <String>[]).add(row.tag);
  }
  return [
    for (final tx in txs)
      TransactionWithTags(
        transaction: tx,
        tags: map[tx.id] ?? const <String>[],
      ),
  ];
}

/// Applies [transactionFilterProvider] over [ledgerTransactionsStreamProvider].
final filteredTransactionsProvider =
    Provider<AsyncValue<List<TransactionWithTags>>>((ref) {
  final filter = ref.watch(transactionFilterProvider);
  final raw = ref.watch(ledgerTransactionsStreamProvider);

  return raw.whenData((items) {
    final q = filter.query.trim().toLowerCase();
    final rangeStart =
        filter.dateRange != null ? DateHelpers.startOfDay(filter.dateRange!.start) : null;
    final rangeEnd =
        filter.dateRange != null ? DateHelpers.endOfDay(filter.dateRange!.end) : null;

    return items.where((item) {
      final tx = item.transaction;
      if (filter.type != null && tx.type != filter.type) return false;
      if (filter.accountId != null &&
          tx.accountId != filter.accountId &&
          tx.toAccountId != filter.accountId) {
        return false;
      }
      if (filter.categoryId != null && tx.categoryId != filter.categoryId) {
        return false;
      }
      if (filter.tag != null &&
          !item.tags.any((t) => t.toLowerCase() == filter.tag!.toLowerCase())) {
        return false;
      }
      if (rangeStart != null && tx.occurredAt.isBefore(rangeStart)) {
        return false;
      }
      if (rangeEnd != null && tx.occurredAt.isAfter(rangeEnd)) {
        return false;
      }
      if (q.isNotEmpty) {
        final inTitle = tx.title.toLowerCase().contains(q);
        final inMerchant = (tx.merchant ?? '').toLowerCase().contains(q);
        final inNote = (tx.note ?? '').toLowerCase().contains(q);
        final inTags = item.tags.any((t) => t.toLowerCase().contains(q));
        if (!inTitle && !inMerchant && !inNote && !inTags) return false;
      }
      return true;
    }).toList();
  });
});
