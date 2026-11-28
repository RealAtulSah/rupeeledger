import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/seed_data.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/features/backup_export/data/backup_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase sourceDb;
  late AppDatabase targetDb;
  late LedgerService sourceLedger;
  late BackupExportService sourceBackup;
  late BackupExportService targetBackup;
  late Directory tempDocsDir;

  setUp(() async {
    sourceDb = AppDatabase(NativeDatabase.memory());
    targetDb = AppDatabase(NativeDatabase.memory());
    sourceLedger = LedgerService(sourceDb);
    sourceBackup = BackupExportService(sourceDb);
    targetBackup = BackupExportService(targetDb);

    // Ensure both databases run onCreate + seedInitialData.
    await sourceDb.select(sourceDb.accounts).get();
    await targetDb.select(targetDb.accounts).get();

    tempDocsDir = Directory.systemTemp.createTempSync('rupeeledger_test_');
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDocsDir.path;
      }
      return null;
    });
  });

  tearDown(() async {
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    await sourceDb.close();
    await targetDb.close();
    if (await tempDocsDir.exists()) {
      await tempDocsDir.delete(recursive: true);
    }
  });

  test('Full JSON backup -> restore round-trip into fresh DB preserves all tables and sanitizes lock flags', () async {
    final now = DateTime(2026, 11, 20, 12, 0);

    // Custom account + category
    await sourceDb.into(sourceDb.accounts).insert(
          AccountsCompanion.insert(
            id: 'acc_hdfc_cc',
            name: 'HDFC Millennia',
            type: AccountTypes.creditCard,
            lastFour: const Value('4321'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat_custom_coffee',
            name: 'Specialty Coffee',
            type: TransactionTypes.expense,
            iconName: const Value('coffee'),
            createdAt: now,
          ),
        );

    // Transactions + tags
    final incomeTxId = await sourceLedger.createTransaction(
      type: TransactionTypes.income,
      amountPaise: 7500000,
      accountId: SeedIds.bankUpiAccount,
      categoryId: 'cat_inc_salary',
      title: 'Nov Salary',
      occurredAt: DateTime(2026, 11, 1, 10, 0),
      tags: const ['salary', 'nov'],
    );
    final expenseTxId = await sourceLedger.createTransaction(
      type: TransactionTypes.expense,
      amountPaise: 35000,
      accountId: 'acc_hdfc_cc',
      categoryId: 'cat_custom_coffee',
      title: 'Blue Tokai',
      merchant: 'Blue Tokai',
      paymentMethod: 'card',
      note: 'Pour over beans',
      occurredAt: DateTime(2026, 11, 15, 16, 30),
      tags: const ['coffee', 'treat'],
    );

    // Recurring rule
    await sourceDb.into(sourceDb.recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: 'rec_1',
            title: 'Broadband',
            type: TransactionTypes.expense,
            amountPaise: 99900,
            accountId: SeedIds.bankUpiAccount,
            categoryId: const Value('cat_exp_bills'),
            frequency: RecurringFrequencies.monthly,
            nextDueAt: DateTime(2026, 12, 1),
            createdAt: now,
            updatedAt: now,
          ),
        );

    // Debt + settlement
    await sourceDb.into(sourceDb.debts).insert(
          DebtsCompanion.insert(
            id: 'debt_1',
            personName: 'Vikram',
            direction: DebtDirections.lent,
            principalPaise: 200000,
            remainingPaise: 200000,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceLedger.recordDebtSettlement(
      debtId: 'debt_1',
      amountPaise: 50000,
      accountId: SeedIds.cashAccount,
      settledAt: now,
    );

    // Budget
    await sourceDb.into(sourceDb.budgets).insert(
          BudgetsCompanion.insert(
            id: 'budget_1',
            categoryId: 'cat_exp_food',
            monthKey: '2026-11',
            limitPaise: 1500000,
            createdAt: now,
            updatedAt: now,
          ),
        );

    // Goal + contribution
    await sourceDb.into(sourceDb.savingsGoals).insert(
          SavingsGoalsCompanion.insert(
            id: 'goal_1',
            name: 'Goa Trip',
            targetPaise: 5000000,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceLedger.contributeToSavingsGoal(
      goalId: 'goal_1',
      amountPaise: 1000000,
      accountId: SeedIds.bankUpiAccount,
      contributedAt: now,
    );

    // SMS Queue
    await sourceDb.into(sourceDb.smsQueue).insert(
          SmsQueueCompanion.insert(
            id: 'sms_pending_1',
            sender: 'AD-HDFCBK',
            rawBody: 'Rs. 120.00 debited from A/c XX1234',
            receivedAt: now,
            parsedType: TransactionTypes.expense,
            parsedAmountPaise: 12000,
            smsHash: 'hash_pending_1',
            createdAt: now,
          ),
        );

    // AppSettings with pinEnabled/biometricEnabled enabled to verify sanitization.
    await (sourceDb.update(sourceDb.appSettings)..where((s) => s.id.equals(1)))
        .write(
      AppSettingsCompanion(
        themeMode: const Value('dark'),
        pinEnabled: const Value(true),
        biometricEnabled: const Value(true),
        autoLockSeconds: const Value(30),
        updatedAt: Value(now),
      ),
    );

    final jsonString = await sourceBackup.buildJsonBackupString();
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    expect(decoded['app'], 'RupeeLedger');
    expect(decoded['schemaVersion'], 1);

    final exportedSettings =
        ((decoded['tables'] as Map<String, dynamic>)['appSettings'] as List)
            .first as Map<String, dynamic>;
    expect(exportedSettings['pinEnabled'], isFalse);
    expect(exportedSettings['biometricEnabled'], isFalse);
    expect(exportedSettings['themeMode'], 'dark');
    expect(exportedSettings['autoLockSeconds'], 30);

    // Import into a brand-new database.
    final summary = await targetBackup.importJsonBackup(jsonString);
    expect(summary.accountsCount, 3);
    expect(summary.transactionsCount, 4); // salary, coffee, debt settlement, goal contrib
    expect(summary.recurringRulesCount, 1);
    expect(summary.debtsCount, 1);
    expect(summary.budgetsCount, 1);
    expect(summary.savingsGoalsCount, 1);

    final restoredBank = await (targetDb.select(targetDb.accounts)
          ..where((a) => a.id.equals(SeedIds.bankUpiAccount)))
        .getSingle();
    expect(restoredBank.currentBalancePaise, 6500000);

    final restoredCc = await (targetDb.select(targetDb.accounts)
          ..where((a) => a.id.equals('acc_hdfc_cc')))
        .getSingle();
    expect(restoredCc.currentBalancePaise, -35000);

    final restoredExpense = await (targetDb.select(targetDb.transactions)
          ..where((t) => t.id.equals(expenseTxId)))
        .getSingle();
    expect(restoredExpense.title, 'Blue Tokai');
    expect(restoredExpense.note, 'Pour over beans');

    final restoredIncomeTags = await (targetDb.select(targetDb.transactionTags)
          ..where((t) => t.transactionId.equals(incomeTxId)))
        .get();
    expect(restoredIncomeTags.map((t) => t.tag).toSet(), {'salary', 'nov'});

    final restoredDebt = await (targetDb.select(targetDb.debts)
          ..where((d) => d.id.equals('debt_1')))
        .getSingle();
    expect(restoredDebt.remainingPaise, 150000);
    expect(restoredDebt.status, DebtStatuses.partial);

    final restoredGoal = await (targetDb.select(targetDb.savingsGoals)
          ..where((g) => g.id.equals('goal_1')))
        .getSingle();
    expect(restoredGoal.savedPaise, 1000000);

    final restoredSettings = await (targetDb.select(targetDb.appSettings)
          ..where((s) => s.id.equals(1)))
        .getSingle();
    expect(restoredSettings.themeMode, 'dark');
    expect(restoredSettings.pinEnabled, isFalse);
    expect(restoredSettings.biometricEnabled, isFalse);
  });

  test('exportCsv generates valid UTF-8 CSV with headers, amounts, accounts, categories, and tags', () async {
    await sourceLedger.createTransaction(
      type: TransactionTypes.expense,
      amountPaise: 123450,
      accountId: SeedIds.bankUpiAccount,
      categoryId: 'cat_exp_food',
      title: 'Team Lunch',
      merchant: 'MTR',
      paymentMethod: 'upi',
      note: 'Client meeting',
      occurredAt: DateTime(2026, 11, 25, 13, 15),
      tags: const ['work', 'reimbursable'],
    );

    final csvFile = await sourceBackup.exportCsv();
    expect(await csvFile.exists(), isTrue);

    final raw = await csvFile.readAsString();
    final rows = csv.decode(raw);
    expect(rows.length, 2);
    expect(rows[0], [
      'Date',
      'Time',
      'Type',
      'Title',
      'Category',
      'Account',
      'To Account',
      'Amount (INR)',
      'Amount (Paise)',
      'Merchant',
      'Payment Method',
      'Tags',
      'Note',
    ]);
    expect(rows[1][0], '2026-11-25');
    expect(rows[1][1], '13:15');
    expect(rows[1][2], 'expense');
    expect(rows[1][3], 'Team Lunch');
    expect(rows[1][4], 'Food & Dining');
    expect(rows[1][5], 'Bank / UPI');
    expect(rows[1][7], '1234.50');
    expect(rows[1][8], '123450');
    expect(rows[1][9], 'MTR');
    expect(rows[1][10], 'upi');
    expect(rows[1][11], 'work; reimbursable');
    expect(rows[1][12], 'Client meeting');
  });
}
