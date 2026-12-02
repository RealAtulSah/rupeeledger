import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:rupeeledger/core/database/seed_data.dart';
import 'package:rupeeledger/core/database/tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    SubCategories,
    Transactions,
    TransactionTags,
    RecurringRules,
    Debts,
    DebtSettlements,
    Budgets,
    SavingsGoals,
    GoalContributions,
    SmsQueue,
    AppSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'rupeeledger_db');
  }

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        await seedInitialData(this);
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.createTable(subCategories);
          await m.addColumn(transactions, transactions.subCategoryId);
          await m.addColumn(recurringRules, recurringRules.subCategoryId);
          await m.addColumn(smsQueue, smsQueue.subCategoryId);
          await seedDefaultSubCategories(this);
        }
      },
      beforeOpen: (OpeningDetails details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }
}
