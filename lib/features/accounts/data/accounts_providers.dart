import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:uuid/uuid.dart';

/// Breakdown of Assets, Credit Card Liabilities, and Net Worth across
/// active accounts flagged with `includeInNetWorth == true`.
class NetWorthBreakdown {
  const NetWorthBreakdown({
    required this.assetsPaise,
    required this.creditCardLiabilityPaise,
    required this.netWorthPaise,
  });

  final int assetsPaise;
  final int creditCardLiabilityPaise;
  final int netWorthPaise;
}

final netWorthBreakdownProvider = Provider<AsyncValue<NetWorthBreakdown>>((ref) {
  return ref.watch(accountsProvider).whenData((accounts) {
    var nonCcSum = 0;
    var ccSum = 0;
    for (final account in accounts) {
      if (!account.includeInNetWorth) continue;
      if (account.type == AccountTypes.creditCard) {
        ccSum += account.currentBalancePaise;
      } else {
        nonCcSum += account.currentBalancePaise;
      }
    }

    final int assets;
    final int liability;
    if (ccSum < 0) {
      assets = nonCcSum;
      liability = -ccSum;
    } else {
      assets = nonCcSum + ccSum;
      liability = 0;
    }

    return NetWorthBreakdown(
      assetsPaise: assets,
      creditCardLiabilityPaise: liability,
      netWorthPaise: nonCcSum + ccSum,
    );
  });
});

/// Reactive stream for a single account by ID.
final accountByIdProvider =
    StreamProvider.family<Account?, String>((ref, accountId) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.accounts)..where((a) => a.id.equals(accountId)))
      .watchSingleOrNull();
});

/// Reactive stream of transactions involving [accountId] (source or destination).
final accountTransactionsProvider =
    StreamProvider.family<List<Transaction>, String>((ref, accountId) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.transactions)
        ..where(
          (t) =>
              t.accountId.equals(accountId) | t.toAccountId.equals(accountId),
        )
        ..orderBy([
          (t) => OrderingTerm.desc(t.occurredAt),
          (t) => OrderingTerm.desc(t.createdAt),
        ]))
      .watch();
});

/// Repository for Account CRUD, archiving, and balance reconciliation.
class AccountsRepository {
  AccountsRepository(this._ref, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Ref _ref;
  final Uuid _uuid;

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  Future<String> createAccount({
    required String name,
    required String type,
    required int openingBalancePaise,
    String? institution,
    String? lastFour,
    required String iconName,
    required bool includeInNetWorth,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Account name cannot be empty');
    }
    final normalizedLastFour = _normalizeLastFour(lastFour);
    final existing = await _db.select(_db.accounts).get();
    final now = DateTime.now();
    final id = 'acc_${_uuid.v4()}';

    await _db.into(_db.accounts).insert(
          AccountsCompanion.insert(
            id: id,
            name: trimmedName,
            type: type,
            openingBalancePaise: Value(openingBalancePaise),
            currentBalancePaise: Value(openingBalancePaise),
            institution: Value(_nullIfEmpty(institution)),
            lastFour: Value(normalizedLastFour),
            iconName: Value(iconName),
            includeInNetWorth: Value(includeInNetWorth),
            sortOrder: Value(existing.length),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> updateAccount({
    required String id,
    required String name,
    required String type,
    required int openingBalancePaise,
    String? institution,
    String? lastFour,
    required String iconName,
    required bool includeInNetWorth,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Account name cannot be empty');
    }
    final normalizedLastFour = _normalizeLastFour(lastFour);

    await _db.transaction(() async {
      final existing = await (_db.select(_db.accounts)
            ..where((a) => a.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) {
        throw StateError('Account $id not found');
      }

      final openingDelta = openingBalancePaise - existing.openingBalancePaise;
      final updatedCurrent = existing.currentBalancePaise + openingDelta;

      await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(
          name: Value(trimmedName),
          type: Value(type),
          openingBalancePaise: Value(openingBalancePaise),
          currentBalancePaise: Value(updatedCurrent),
          institution: Value(_nullIfEmpty(institution)),
          lastFour: Value(normalizedLastFour),
          iconName: Value(iconName),
          includeInNetWorth: Value(includeInNetWorth),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  Future<void> setArchived(String id, bool archived) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Creates an ACID ledger adjustment transaction so [account]'s balance
  /// matches [targetBalancePaise] cleanly. Returns `true` if adjusted, `false`
  /// if already equal.
  Future<bool> reconcileBalance({
    required Account account,
    required int targetBalancePaise,
    String? note,
  }) async {
    final delta = targetBalancePaise - account.currentBalancePaise;
    if (delta == 0) return false;

    final ledger = _ref.read(ledgerServiceProvider);
    final isPositive = delta > 0;
    await ledger.createTransaction(
      type: isPositive ? TransactionTypes.income : TransactionTypes.expense,
      amountPaise: delta.abs(),
      accountId: account.id,
      title: 'Balance Reconciliation',
      note: _nullIfEmpty(note) ?? 'Manual balance adjustment',
      occurredAt: DateTime.now(),
    );
    return true;
  }

  String? _nullIfEmpty(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  String? _normalizeLastFour(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (!RegExp(r'^\d{4}$').hasMatch(trimmed)) {
      throw ArgumentError('Last 4 digits must be exactly 4 numeric digits');
    }
    return trimmed;
  }
}

final accountsRepositoryProvider = Provider<AccountsRepository>((ref) {
  return AccountsRepository(ref);
});
