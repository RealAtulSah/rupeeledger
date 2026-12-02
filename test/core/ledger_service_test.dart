import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/seed_data.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/features/categories/data/categories_repository.dart';

void main() {
  late AppDatabase db;
  late LedgerService ledger;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    ledger = LedgerService(db);
    // Trigger onCreate + seedInitialData before tests query accounts/categories.
    await db.select(db.accounts).get();
  });

  tearDown(() async {
    await db.close();
  });

  Future<Account> getAccount(String id) async {
    return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  }

  group('LedgerService ACID Transactions', () {
    test('create, update, and delete income adjusts balances atomically', () async {
      final txId = await ledger.createTransaction(
        type: TransactionTypes.income,
        amountPaise: 5000000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_inc_salary',
        title: 'Monthly Salary',
        tags: const ['salary', 'payroll', 'salary'],
      );

      var bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 5000000);

      final tags = await (db.select(db.transactionTags)
            ..where((t) => t.transactionId.equals(txId)))
          .get();
      expect(tags.map((t) => t.tag).toSet(), {'salary', 'payroll'});

      // Update: move income to cash account with a higher amount.
      await ledger.updateTransaction(
        transactionId: txId,
        type: TransactionTypes.income,
        amountPaise: 6500000,
        accountId: SeedIds.cashAccount,
        categoryId: 'cat_inc_salary',
        title: 'Updated Salary',
        occurredAt: DateTime(2026, 11, 1),
        tags: const ['bonus'],
      );

      bank = await getAccount(SeedIds.bankUpiAccount);
      var cash = await getAccount(SeedIds.cashAccount);
      expect(bank.currentBalancePaise, 0);
      expect(cash.currentBalancePaise, 6500000);

      final updatedTags = await (db.select(db.transactionTags)
            ..where((t) => t.transactionId.equals(txId)))
          .get();
      expect(updatedTags.map((t) => t.tag).toList(), ['bonus']);

      await ledger.deleteTransaction(txId);
      cash = await getAccount(SeedIds.cashAccount);
      expect(cash.currentBalancePaise, 0);
    });

    test('create, update, and delete expense restores balances accurately', () async {
      await ledger.createTransaction(
        type: TransactionTypes.income,
        amountPaise: 100000,
        accountId: SeedIds.bankUpiAccount,
        title: 'Initial Deposit',
      );

      final expId = await ledger.createTransaction(
        type: TransactionTypes.expense,
        amountPaise: 25050,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_exp_food',
        title: 'Dinner',
      );

      var bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 74950);

      await ledger.updateTransaction(
        transactionId: expId,
        type: TransactionTypes.expense,
        amountPaise: 30000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_exp_food',
        title: 'Dinner + Dessert',
        occurredAt: DateTime(2026, 11, 5),
      );

      bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 70000);

      await ledger.deleteTransaction(expId);
      bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 100000);
    });

    test('transfer create, update, delete and input validation', () async {
      await ledger.createTransaction(
        type: TransactionTypes.income,
        amountPaise: 200000,
        accountId: SeedIds.bankUpiAccount,
        title: 'Opening',
      );

      final transferId = await ledger.createTransaction(
        type: TransactionTypes.transfer,
        amountPaise: 50000,
        accountId: SeedIds.bankUpiAccount,
        toAccountId: SeedIds.cashAccount,
        title: 'ATM Withdrawal',
      );

      var bank = await getAccount(SeedIds.bankUpiAccount);
      var cash = await getAccount(SeedIds.cashAccount);
      expect(bank.currentBalancePaise, 150000);
      expect(cash.currentBalancePaise, 50000);

      // Update transfer amount and swap accounts.
      await ledger.updateTransaction(
        transactionId: transferId,
        type: TransactionTypes.transfer,
        amountPaise: 25000,
        accountId: SeedIds.cashAccount,
        toAccountId: SeedIds.bankUpiAccount,
        title: 'Cash Deposit',
        occurredAt: DateTime(2026, 11, 10),
      );

      bank = await getAccount(SeedIds.bankUpiAccount);
      cash = await getAccount(SeedIds.cashAccount);
      expect(bank.currentBalancePaise, 225000);
      expect(cash.currentBalancePaise, -25000);

      await ledger.deleteTransaction(transferId);
      bank = await getAccount(SeedIds.bankUpiAccount);
      cash = await getAccount(SeedIds.cashAccount);
      expect(bank.currentBalancePaise, 200000);
      expect(cash.currentBalancePaise, 0);

      await expectLater(
        () => ledger.createTransaction(
          type: TransactionTypes.transfer,
          amountPaise: 1000,
          accountId: SeedIds.bankUpiAccount,
          toAccountId: SeedIds.bankUpiAccount,
          title: 'Invalid self transfer',
        ),
        throwsArgumentError,
      );
      await expectLater(
        () => ledger.createTransaction(
          type: TransactionTypes.expense,
          amountPaise: 0,
          accountId: SeedIds.bankUpiAccount,
          title: 'Zero amount',
        ),
        throwsArgumentError,
      );
    });

    test('postRecurringInstallment auto-deactivates after final installment', () async {
      final now = DateTime(2026, 11, 1, 9, 0);
      await db.into(db.recurringRules).insert(
            RecurringRulesCompanion.insert(
              id: 'rule_emi_1',
              title: 'Laptop EMI',
              type: TransactionTypes.expense,
              amountPaise: 500000,
              accountId: SeedIds.bankUpiAccount,
              categoryId: const Value('cat_exp_emi'),
              frequency: RecurringFrequencies.monthly,
              nextDueAt: now,
              totalInstallments: const Value(2),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final tx1 = await ledger.postRecurringInstallment('rule_emi_1');
      var rule = await (db.select(db.recurringRules)
            ..where((r) => r.id.equals('rule_emi_1')))
          .getSingle();
      expect(rule.completedInstallments, 1);
      expect(rule.isActive, isTrue);
      expect(rule.nextDueAt, DateTime(2026, 12, 1, 9, 0));

      final postedTx1 = await (db.select(db.transactions)
            ..where((t) => t.id.equals(tx1)))
          .getSingle();
      expect(postedTx1.recurringRuleId, 'rule_emi_1');

      await ledger.postRecurringInstallment('rule_emi_1');
      rule = await (db.select(db.recurringRules)
            ..where((r) => r.id.equals('rule_emi_1')))
          .getSingle();
      expect(rule.completedInstallments, 2);
      expect(rule.isActive, isFalse);

      final bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, -1000000);
    });

    test('recordDebtSettlement handles partial and full settlements for lent & borrowed', () async {
      final now = DateTime(2026, 11, 1);
      await db.into(db.debts).insert(
            DebtsCompanion.insert(
              id: 'debt_lent_1',
              personName: 'Aarav',
              direction: DebtDirections.lent,
              principalPaise: 500000,
              remainingPaise: 500000,
              accountId: const Value(SeedIds.bankUpiAccount),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await ledger.recordDebtSettlement(
        debtId: 'debt_lent_1',
        amountPaise: 200000,
        accountId: SeedIds.bankUpiAccount,
        note: 'First installment',
      );

      var debt = await (db.select(db.debts)
            ..where((d) => d.id.equals('debt_lent_1')))
          .getSingle();
      expect(debt.remainingPaise, 300000);
      expect(debt.status, DebtStatuses.partial);

      var bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 200000);

      // Attempting to over-settle must fail atomically.
      await expectLater(
        () => ledger.recordDebtSettlement(
          debtId: 'debt_lent_1',
          amountPaise: 300001,
          accountId: SeedIds.bankUpiAccount,
        ),
        throwsArgumentError,
      );

      await ledger.recordDebtSettlement(
        debtId: 'debt_lent_1',
        amountPaise: 300000,
        accountId: SeedIds.bankUpiAccount,
      );

      debt = await (db.select(db.debts)
            ..where((d) => d.id.equals('debt_lent_1')))
          .getSingle();
      expect(debt.remainingPaise, 0);
      expect(debt.status, DebtStatuses.settled);

      bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 500000);

      final settlements = await (db.select(db.debtSettlements)
            ..where((s) => s.debtId.equals('debt_lent_1')))
          .get();
      expect(settlements.length, 2);

      // Borrowed debt repayment should create an expense and reduce balance.
      await db.into(db.debts).insert(
            DebtsCompanion.insert(
              id: 'debt_borrowed_1',
              personName: 'Priya',
              direction: DebtDirections.borrowed,
              principalPaise: 100000,
              remainingPaise: 100000,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await ledger.recordDebtSettlement(
        debtId: 'debt_borrowed_1',
        amountPaise: 100000,
        accountId: SeedIds.bankUpiAccount,
      );
      bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, 400000);
    });

    test('contributeToSavingsGoal creates transfer/expense and marks completed', () async {
      final now = DateTime(2026, 11, 1);
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: 'acc_goal_vault',
              name: 'Emergency Vault',
              type: AccountTypes.bank,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.savingsGoals).insert(
            SavingsGoalsCompanion.insert(
              id: 'goal_1',
              name: 'Emergency Fund',
              targetPaise: 1000000,
              linkedAccountId: const Value('acc_goal_vault'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final contribId = await ledger.contributeToSavingsGoal(
        goalId: 'goal_1',
        amountPaise: 400000,
        accountId: SeedIds.bankUpiAccount,
      );
      final contrib = await (db.select(db.goalContributions)
            ..where((c) => c.id.equals(contribId)))
          .getSingle();
      expect(contrib.transactionId, isNotNull);

      final linkedTx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(contrib.transactionId!)))
          .getSingle();
      expect(linkedTx.type, TransactionTypes.transfer);

      var bank = await getAccount(SeedIds.bankUpiAccount);
      var vault = await getAccount('acc_goal_vault');
      expect(bank.currentBalancePaise, -400000);
      expect(vault.currentBalancePaise, 400000);

      await ledger.contributeToSavingsGoal(
        goalId: 'goal_1',
        amountPaise: 600000,
        accountId: SeedIds.bankUpiAccount,
      );

      final goal = await (db.select(db.savingsGoals)
            ..where((g) => g.id.equals('goal_1')))
          .getSingle();
      expect(goal.savedPaise, 1000000);
      expect(goal.isCompleted, isTrue);

      vault = await getAccount('acc_goal_vault');
      expect(vault.currentBalancePaise, 1000000);
    });

    test('approveSmsItem posts transaction, updates balance, and prevents double approval', () async {
      final now = DateTime(2026, 11, 12, 14, 30);
      await db.into(db.smsQueue).insert(
            SmsQueueCompanion.insert(
              id: 'sms_1',
              sender: 'AD-HDFCBK',
              rawBody: 'Rs. 450.00 debited from A/c XX1234 to SWIGGY via UPI',
              receivedAt: now,
              parsedType: TransactionTypes.expense,
              parsedAmountPaise: 45000,
              parsedMerchant: const Value('SWIGGY'),
              parsedAccountLastFour: const Value('1234'),
              suggestedAccountId: const Value(SeedIds.bankUpiAccount),
              suggestedCategoryId: const Value('cat_exp_food'),
              smsHash: 'hash_sms_1',
              createdAt: now,
            ),
          );

      final txId = await ledger.approveSmsItem(smsQueueId: 'sms_1');
      final sms = await (db.select(db.smsQueue)
            ..where((s) => s.id.equals('sms_1')))
          .getSingle();
      expect(sms.status, SmsStatuses.approved);
      expect(sms.transactionId, txId);

      final bank = await getAccount(SeedIds.bankUpiAccount);
      expect(bank.currentBalancePaise, -45000);

      await expectLater(
        () => ledger.approveSmsItem(smsQueueId: 'sms_1'),
        throwsStateError,
      );
    });

    test('persists subCategoryId on create, update, recurring post, and SMS approval', () async {
      final now = DateTime(2026, 11, 14, 9, 0);

      // Create & update with subCategoryId.
      final txId = await ledger.createTransaction(
        type: TransactionTypes.expense,
        amountPaise: 32000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_exp_food',
        subCategoryId: 'sub_food_delivery',
        title: 'Swiggy Dinner',
        occurredAt: now,
      );
      var tx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txId)))
          .getSingle();
      expect(tx.subCategoryId, 'sub_food_delivery');

      await ledger.updateTransaction(
        transactionId: txId,
        type: TransactionTypes.expense,
        amountPaise: 35000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_exp_food',
        subCategoryId: 'sub_food_dining_out',
        title: 'Restaurant Dinner',
        occurredAt: now,
      );
      tx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txId)))
          .getSingle();
      expect(tx.subCategoryId, 'sub_food_dining_out');

      // Recurring rule propagates subCategoryId.
      await db.into(db.recurringRules).insert(
            RecurringRulesCompanion.insert(
              id: 'rule_sub_1',
              title: 'Broadband',
              type: TransactionTypes.expense,
              amountPaise: 99900,
              accountId: SeedIds.bankUpiAccount,
              categoryId: const Value('cat_exp_bills'),
              subCategoryId: const Value('sub_bills_internet'),
              frequency: RecurringFrequencies.monthly,
              nextDueAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          );
      final recTxId = await ledger.postRecurringInstallment('rule_sub_1');
      final recTx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(recTxId)))
          .getSingle();
      expect(recTx.subCategoryId, 'sub_bills_internet');

      // SMS approval propagates subCategoryId (explicit override or queued value).
      await db.into(db.smsQueue).insert(
            SmsQueueCompanion.insert(
              id: 'sms_sub_1',
              sender: 'AD-HDFCBK',
              rawBody: 'Rs. 180 debited at Blue Tokai',
              receivedAt: now,
              parsedType: TransactionTypes.expense,
              parsedAmountPaise: 18000,
              parsedMerchant: const Value('Blue Tokai'),
              suggestedAccountId: const Value(SeedIds.bankUpiAccount),
              suggestedCategoryId: const Value('cat_exp_food'),
              subCategoryId: const Value('sub_food_coffee_snacks'),
              smsHash: 'hash_sms_sub_1',
              createdAt: now,
            ),
          );
      final smsTxId = await ledger.approveSmsItem(smsQueueId: 'sms_sub_1');
      final smsTx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(smsTxId)))
          .getSingle();
      expect(smsTx.subCategoryId, 'sub_food_coffee_snacks');
    });

    test('CategoriesRepository createSubCategory, deleteSubCategory, and FK-safe deleteCategory', () async {
      final repo = CategoriesRepository(db);
      final now = DateTime(2026, 11, 15, 11, 0);

      // Create custom category + two sub-categories.
      final catId = await repo.createCategory(
        name: 'Pets & Vet',
        type: TransactionTypes.expense,
        iconName: 'pets',
      );
      final subA = await repo.createSubCategory(
        categoryId: catId,
        name: 'Pet Food',
      );
      final subB = await repo.createSubCategory(
        categoryId: catId,
        name: 'Vet Visits',
      );

      final subs = await (db.select(db.subCategories)
            ..where((s) => s.categoryId.equals(catId)))
          .get();
      expect(subs.map((s) => s.name).toSet(), {'Pet Food', 'Vet Visits'});

      // Create transaction, recurring rule, SMS queue item, and budget referencing catId & sub-categories.
      final txA = await ledger.createTransaction(
        type: TransactionTypes.expense,
        amountPaise: 40000,
        accountId: SeedIds.cashAccount,
        categoryId: catId,
        subCategoryId: subA,
        title: 'Dog Kibble',
        occurredAt: now,
      );
      final txB = await ledger.createTransaction(
        type: TransactionTypes.expense,
        amountPaise: 120000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: catId,
        subCategoryId: subB,
        title: 'Vaccination',
        occurredAt: now,
      );
      await db.into(db.recurringRules).insert(
            RecurringRulesCompanion.insert(
              id: 'rule_pet_1',
              title: 'Monthly Grooming',
              type: TransactionTypes.expense,
              amountPaise: 80000,
              accountId: SeedIds.bankUpiAccount,
              categoryId: Value(catId),
              subCategoryId: Value(subA),
              frequency: RecurringFrequencies.monthly,
              nextDueAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.smsQueue).insert(
            SmsQueueCompanion.insert(
              id: 'sms_pet_1',
              sender: 'AD-ICICIB',
              rawBody: 'Rs. 500 spent at PetStore',
              receivedAt: now,
              parsedType: TransactionTypes.expense,
              parsedAmountPaise: 50000,
              suggestedAccountId: const Value(SeedIds.bankUpiAccount),
              suggestedCategoryId: Value(catId),
              subCategoryId: Value(subA),
              smsHash: 'hash_pet_1',
              createdAt: now,
            ),
          );
      await db.into(db.budgets).insert(
            BudgetsCompanion.insert(
              id: 'budget_pet_1',
              categoryId: catId,
              monthKey: '2026-11',
              limitPaise: 500000,
              createdAt: now,
              updatedAt: now,
            ),
          );

      // Delete subA -> clears subCategoryId on referencing rows without deleting transactions.
      await repo.deleteSubCategory(subA);
      final subRowsAfterSubDelete = await (db.select(db.subCategories)
            ..where((s) => s.categoryId.equals(catId)))
          .get();
      expect(subRowsAfterSubDelete.map((s) => s.id).toList(), [subB]);

      final txARowAfterSubDelete = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txA)))
          .getSingle();
      expect(txARowAfterSubDelete.categoryId, catId);
      expect(txARowAfterSubDelete.subCategoryId, isNull);

      final ruleAfterSubDelete = await (db.select(db.recurringRules)
            ..where((r) => r.id.equals('rule_pet_1')))
          .getSingle();
      expect(ruleAfterSubDelete.subCategoryId, isNull);

      final smsAfterSubDelete = await (db.select(db.smsQueue)
            ..where((s) => s.id.equals('sms_pet_1')))
          .getSingle();
      expect(smsAfterSubDelete.subCategoryId, isNull);

      // FK-safe deleteCategory -> clears categoryId & subCategoryId on transactions/rules/SMS,
      // removes dependent budgets & remaining sub-categories, and deletes the category.
      await repo.deleteCategory(catId);

      final deletedCat = await (db.select(db.categories)
            ..where((c) => c.id.equals(catId)))
          .getSingleOrNull();
      expect(deletedCat, isNull);

      final remainingSubs = await (db.select(db.subCategories)
            ..where((s) => s.categoryId.equals(catId)))
          .get();
      expect(remainingSubs, isEmpty);

      final remainingBudgets = await (db.select(db.budgets)
            ..where((b) => b.categoryId.equals(catId)))
          .get();
      expect(remainingBudgets, isEmpty);

      final txBRowAfterCatDelete = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txB)))
          .getSingle();
      expect(txBRowAfterCatDelete.categoryId, isNull);
      expect(txBRowAfterCatDelete.subCategoryId, isNull);

      final ruleAfterCatDelete = await (db.select(db.recurringRules)
            ..where((r) => r.id.equals('rule_pet_1')))
          .getSingle();
      expect(ruleAfterCatDelete.categoryId, isNull);
      expect(ruleAfterCatDelete.subCategoryId, isNull);

      final smsAfterCatDelete = await (db.select(db.smsQueue)
            ..where((s) => s.id.equals('sms_pet_1')))
          .getSingle();
      expect(smsAfterCatDelete.suggestedCategoryId, isNull);
      expect(smsAfterCatDelete.subCategoryId, isNull);
    });
  });
}
