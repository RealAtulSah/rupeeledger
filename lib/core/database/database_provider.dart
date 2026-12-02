import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/tables.dart';

/// Singleton [AppDatabase] provider, disposed automatically with the container.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// ACID [LedgerService] provider.
final ledgerServiceProvider = Provider<LedgerService>((ref) {
  return LedgerService(ref.watch(appDatabaseProvider));
});

/// Reactive stream of the singleton [AppSetting] row (`id = 1`).
final appSettingsProvider = StreamProvider<AppSetting?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.appSettings)..where((s) => s.id.equals(1)))
      .watchSingleOrNull();
});

/// Reactive stream of non-archived accounts ordered by `sortOrder`.
final accountsProvider = StreamProvider<List<Account>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.accounts)
        ..where((a) => a.isArchived.equals(false))
        ..orderBy([
          (a) => OrderingTerm.asc(a.sortOrder),
          (a) => OrderingTerm.asc(a.name),
        ]))
      .watch();
});

/// Reactive stream of all accounts (including archived).
final allAccountsProvider = StreamProvider<List<Account>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.accounts)
        ..orderBy([
          (a) => OrderingTerm.asc(a.sortOrder),
          (a) => OrderingTerm.asc(a.name),
        ]))
      .watch();
});

/// Reactive stream of non-archived categories ordered by `type` and `sortOrder`.
final categoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.categories)
        ..where((c) => c.isArchived.equals(false))
        ..orderBy([
          (c) => OrderingTerm.asc(c.type),
          (c) => OrderingTerm.asc(c.sortOrder),
          (c) => OrderingTerm.asc(c.name),
        ]))
      .watch();
});

/// Reactive stream of non-archived sub-categories ordered by `sortOrder` and `name`.
final subCategoriesProvider = StreamProvider<List<SubCategory>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.subCategories)
        ..where((s) => s.isArchived.equals(false))
        ..orderBy([
          (s) => OrderingTerm.asc(s.sortOrder),
          (s) => OrderingTerm.asc(s.name),
        ]))
      .watch();
});

/// Reactive stream of all sub-categories (including archived).
final allSubCategoriesProvider = StreamProvider<List<SubCategory>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.subCategories)
        ..orderBy([
          (s) => OrderingTerm.asc(s.sortOrder),
          (s) => OrderingTerm.asc(s.name),
        ]))
      .watch();
});

/// Reactive stream of recent transactions (newest first).
final recentTransactionsProvider = StreamProvider<List<Transaction>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.transactions)
        ..orderBy([
          (t) => OrderingTerm.desc(t.occurredAt),
          (t) => OrderingTerm.desc(t.createdAt),
        ])
        ..limit(50))
      .watch();
});

/// Reactive count of pending SMS items waiting for user approval.
final pendingSmsCountProvider = StreamProvider<int>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.smsQueue)
        ..where((s) => s.status.equals(SmsStatuses.pending)))
      .watch()
      .map((rows) => rows.length);
});

/// Reactive total net worth in paise across accounts included in net worth.
final netWorthPaiseProvider = Provider<AsyncValue<int>>((ref) {
  return ref.watch(accountsProvider).whenData((accounts) {
    return accounts
        .where((a) => a.includeInNetWorth)
        .fold<int>(0, (sum, a) => sum + a.currentBalancePaise);
  });
});
