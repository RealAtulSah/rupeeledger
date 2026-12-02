import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/seed_data.dart';
import 'package:rupeeledger/core/database/tables.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  /// Creates an exact v1 SQLite schema (without `sub_categories` or
  /// `sub_category_id` columns) and seeds sample v1 data with `user_version = 1`.
  NativeDatabase createV1SeededMemoryDb() {
    final epochNow = DateTime(2026, 11, 15, 10, 30).millisecondsSinceEpoch ~/ 1000;

    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('''
          CREATE TABLE accounts (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            opening_balance_paise INTEGER NOT NULL DEFAULT 0,
            current_balance_paise INTEGER NOT NULL DEFAULT 0,
            institution TEXT NULL,
            last_four TEXT NULL,
            color_hex TEXT NULL,
            icon_name TEXT NOT NULL DEFAULT 'account_balance_wallet',
            include_in_net_worth INTEGER NOT NULL DEFAULT 1,
            is_archived INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          );

          CREATE TABLE categories (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            icon_name TEXT NOT NULL DEFAULT 'category',
            color_hex TEXT NULL,
            is_default INTEGER NOT NULL DEFAULT 0,
            is_archived INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          );

          CREATE TABLE transactions (
            id TEXT NOT NULL PRIMARY KEY,
            type TEXT NOT NULL,
            amount_paise INTEGER NOT NULL,
            account_id TEXT NOT NULL REFERENCES accounts (id),
            to_account_id TEXT NULL REFERENCES accounts (id),
            category_id TEXT NULL REFERENCES categories (id),
            title TEXT NOT NULL,
            note TEXT NULL,
            merchant TEXT NULL,
            payment_method TEXT NULL,
            receipt_path TEXT NULL,
            occurred_at INTEGER NOT NULL,
            recurring_rule_id TEXT NULL,
            sms_queue_id TEXT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          );

          CREATE TABLE transaction_tags (
            id TEXT NOT NULL PRIMARY KEY,
            transaction_id TEXT NOT NULL REFERENCES transactions (id) ON DELETE CASCADE,
            tag TEXT NOT NULL
          );

          CREATE TABLE recurring_rules (
            id TEXT NOT NULL PRIMARY KEY,
            title TEXT NOT NULL,
            type TEXT NOT NULL,
            amount_paise INTEGER NOT NULL,
            account_id TEXT NOT NULL REFERENCES accounts (id),
            to_account_id TEXT NULL REFERENCES accounts (id),
            category_id TEXT NULL REFERENCES categories (id),
            frequency TEXT NOT NULL,
            interval_count INTEGER NOT NULL DEFAULT 1,
            next_due_at INTEGER NOT NULL,
            end_at INTEGER NULL,
            total_installments INTEGER NULL,
            completed_installments INTEGER NOT NULL DEFAULT 0,
            auto_post INTEGER NOT NULL DEFAULT 0,
            reminder_days_before INTEGER NOT NULL DEFAULT 1,
            is_active INTEGER NOT NULL DEFAULT 1,
            note TEXT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          );

          CREATE TABLE debts (
            id TEXT NOT NULL PRIMARY KEY,
            person_name TEXT NOT NULL,
            person_phone TEXT NULL,
            direction TEXT NOT NULL,
            principal_paise INTEGER NOT NULL,
            remaining_paise INTEGER NOT NULL,
            account_id TEXT NULL REFERENCES accounts (id),
            due_at INTEGER NULL,
            note TEXT NULL,
            status TEXT NOT NULL DEFAULT 'open',
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          );

          CREATE TABLE debt_settlements (
            id TEXT NOT NULL PRIMARY KEY,
            debt_id TEXT NOT NULL REFERENCES debts (id) ON DELETE CASCADE,
            amount_paise INTEGER NOT NULL,
            account_id TEXT NOT NULL REFERENCES accounts (id),
            transaction_id TEXT NULL REFERENCES transactions (id) ON DELETE SET NULL,
            settled_at INTEGER NOT NULL,
            note TEXT NULL,
            created_at INTEGER NOT NULL
          );

          CREATE TABLE budgets (
            id TEXT NOT NULL PRIMARY KEY,
            category_id TEXT NOT NULL REFERENCES categories (id),
            month_key TEXT NOT NULL,
            limit_paise INTEGER NOT NULL,
            alert_threshold_percent INTEGER NOT NULL DEFAULT 80,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            UNIQUE (category_id, month_key)
          );

          CREATE TABLE savings_goals (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            target_paise INTEGER NOT NULL,
            saved_paise INTEGER NOT NULL DEFAULT 0,
            linked_account_id TEXT NULL REFERENCES accounts (id),
            target_date INTEGER NULL,
            icon_name TEXT NOT NULL DEFAULT 'savings',
            is_completed INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          );

          CREATE TABLE goal_contributions (
            id TEXT NOT NULL PRIMARY KEY,
            goal_id TEXT NOT NULL REFERENCES savings_goals (id) ON DELETE CASCADE,
            amount_paise INTEGER NOT NULL,
            account_id TEXT NOT NULL REFERENCES accounts (id),
            transaction_id TEXT NULL REFERENCES transactions (id) ON DELETE SET NULL,
            contributed_at INTEGER NOT NULL,
            note TEXT NULL,
            created_at INTEGER NOT NULL
          );

          CREATE TABLE sms_queue (
            id TEXT NOT NULL PRIMARY KEY,
            sender TEXT NOT NULL,
            raw_body TEXT NOT NULL,
            received_at INTEGER NOT NULL,
            parsed_type TEXT NOT NULL,
            parsed_amount_paise INTEGER NOT NULL,
            parsed_merchant TEXT NULL,
            parsed_account_last_four TEXT NULL,
            suggested_account_id TEXT NULL REFERENCES accounts (id),
            suggested_category_id TEXT NULL REFERENCES categories (id),
            status TEXT NOT NULL DEFAULT 'pending',
            transaction_id TEXT NULL REFERENCES transactions (id) ON DELETE SET NULL,
            sms_hash TEXT NOT NULL UNIQUE,
            created_at INTEGER NOT NULL
          );

          CREATE TABLE app_settings (
            id INTEGER NOT NULL PRIMARY KEY DEFAULT 1,
            theme_mode TEXT NOT NULL DEFAULT 'system',
            currency_code TEXT NOT NULL DEFAULT 'INR',
            default_account_id TEXT NULL,
            pin_enabled INTEGER NOT NULL DEFAULT 0,
            biometric_enabled INTEGER NOT NULL DEFAULT 0,
            auto_lock_seconds INTEGER NOT NULL DEFAULT 0,
            screenshot_protection INTEGER NOT NULL DEFAULT 0,
            sms_auto_detect_enabled INTEGER NOT NULL DEFAULT 1,
            budget_alerts_enabled INTEGER NOT NULL DEFAULT 1,
            recurring_reminders_enabled INTEGER NOT NULL DEFAULT 1,
            updated_at INTEGER NOT NULL
          );
        ''');

        // Seed v1 accounts, categories (subset + custom), transactions, rules, SMS, budget, settings.
        rawDb.execute('''
          INSERT INTO accounts (id, name, type, opening_balance_paise, current_balance_paise, sort_order, created_at, updated_at)
          VALUES
            ('${SeedIds.cashAccount}', 'Cash', 'cash', 10000, 10000, 0, $epochNow, $epochNow),
            ('${SeedIds.bankUpiAccount}', 'Bank / UPI', 'upi', 500000, 455000, 1, $epochNow, $epochNow);

          INSERT INTO categories (id, name, type, icon_name, is_default, sort_order, created_at)
          VALUES
            ('cat_exp_food', 'Food & Dining', 'expense', 'restaurant', 1, 0, $epochNow),
            ('cat_exp_groceries', 'Groceries & Kirana', 'expense', 'shopping_basket', 1, 1, $epochNow),
            ('cat_exp_transport', 'Travel & Fuel', 'expense', 'directions_car', 1, 2, $epochNow),
            ('cat_inc_salary', 'Salary', 'income', 'work', 1, 0, $epochNow),
            ('cat_custom_v1', 'Custom V1 Category', 'expense', 'category', 0, 99, $epochNow);

          INSERT INTO transactions (id, type, amount_paise, account_id, category_id, title, merchant, occurred_at, created_at, updated_at)
          VALUES
            ('tx_v1_1', 'expense', 45000, '${SeedIds.bankUpiAccount}', 'cat_exp_food', 'Masala Dosa', 'MTR', $epochNow, $epochNow, $epochNow);

          INSERT INTO recurring_rules (id, title, type, amount_paise, account_id, category_id, frequency, next_due_at, created_at, updated_at)
          VALUES
            ('rule_v1_1', 'Broadband Bill', 'expense', 99900, '${SeedIds.bankUpiAccount}', 'cat_exp_food', 'monthly', $epochNow, $epochNow, $epochNow);

          INSERT INTO sms_queue (id, sender, raw_body, received_at, parsed_type, parsed_amount_paise, parsed_merchant, suggested_account_id, suggested_category_id, status, sms_hash, created_at)
          VALUES
            ('sms_v1_1', 'AD-HDFCBK', 'Rs. 250 debited at ZOMATO', $epochNow, 'expense', 25000, 'ZOMATO', '${SeedIds.bankUpiAccount}', 'cat_exp_food', 'pending', 'v1_hash_1', $epochNow);

          INSERT INTO budgets (id, category_id, month_key, limit_paise, created_at, updated_at)
          VALUES
            ('budget_v1_1', 'cat_exp_food', '2026-11', 1000000, $epochNow, $epochNow);

          INSERT INTO app_settings (id, theme_mode, default_account_id, updated_at)
          VALUES
            (1, 'dark', '${SeedIds.bankUpiAccount}', $epochNow);

          PRAGMA user_version = 1;
        ''');
      },
    );
  }

  Future<Set<String>> tableColumns(AppDatabase db, String tableName) async {
    final rows = await db.customSelect('PRAGMA table_info($tableName)').get();
    return {for (final r in rows) r.read<String>('name')};
  }

  test('Drift v1 -> v2 migration creates SubCategories, seeds defaults, adds subCategoryId columns, and preserves v1 data', () async {
    final db = AppDatabase(createV1SeededMemoryDb());
    addTearDown(db.close);

    expect(db.schemaVersion, 2);

    // Trigger migration by querying a table.
    final accounts = await db.select(db.accounts).get();
    expect(accounts.length, 2);
    expect(
      accounts.firstWhere((a) => a.id == SeedIds.bankUpiAccount).currentBalancePaise,
      455000,
    );

    // Verify user_version upgraded to 2.
    final versionRow = await db.customSelect('PRAGMA user_version').getSingle();
    expect(versionRow.read<int>('user_version'), 2);

    // Verify sub_categories table exists with expected columns.
    final subCatCols = await tableColumns(db, 'sub_categories');
    expect(
      subCatCols,
      containsAll([
        'id',
        'category_id',
        'name',
        'is_default',
        'is_archived',
        'sort_order',
        'created_at',
      ]),
    );

    // Verify sub_category_id column added to transactions, recurring_rules, sms_queue.
    expect(await tableColumns(db, 'transactions'), contains('sub_category_id'));
    expect(await tableColumns(db, 'recurring_rules'), contains('sub_category_id'));
    expect(await tableColumns(db, 'sms_queue'), contains('sub_category_id'));

    // Verify default sub-categories were seeded for existing v1 categories (and skipped absent categories cleanly).
    final subCategories = await db.select(db.subCategories).get();
    expect(subCategories, isNotEmpty);
    final subIds = {for (final s in subCategories) s.id};
    expect(
      subIds,
      containsAll([
        'sub_food_dining_out',
        'sub_food_delivery',
        'sub_food_coffee_snacks',
        'sub_groc_daily',
        'sub_groc_supermarket',
        'sub_trans_fuel',
        'sub_sal_base',
      ]),
    );
    // Absent categories (e.g. cat_exp_rent wasn't in v1 mock) must not have seeded rows.
    expect(subIds.contains('sub_rent_house'), isFalse);

    // Verify existing v1 rows are preserved with null subCategoryId.
    final txs = await db.select(db.transactions).get();
    expect(txs.length, 1);
    expect(txs.first.id, 'tx_v1_1');
    expect(txs.first.title, 'Masala Dosa');
    expect(txs.first.amountPaise, 45000);
    expect(txs.first.categoryId, 'cat_exp_food');
    expect(txs.first.subCategoryId, isNull);

    final rules = await db.select(db.recurringRules).get();
    expect(rules.length, 1);
    expect(rules.first.id, 'rule_v1_1');
    expect(rules.first.subCategoryId, isNull);

    final smsItems = await db.select(db.smsQueue).get();
    expect(smsItems.length, 1);
    expect(smsItems.first.id, 'sms_v1_1');
    expect(smsItems.first.subCategoryId, isNull);

    final categories = await db.select(db.categories).get();
    expect(categories.any((c) => c.id == 'cat_custom_v1'), isTrue);

    final settings = await (db.select(db.appSettings)
          ..where((s) => s.id.equals(1)))
        .getSingle();
    expect(settings.themeMode, 'dark');

    // Verify writing a transaction referencing a newly seeded sub-category works with FK enforcement.
    final now = DateTime(2026, 11, 20);
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            id: 'tx_v2_1',
            type: TransactionTypes.expense,
            amountPaise: 15000,
            accountId: SeedIds.bankUpiAccount,
            categoryId: const Value('cat_exp_food'),
            subCategoryId: const Value('sub_food_coffee_snacks'),
            title: 'Filter Coffee',
            occurredAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    final inserted = await (db.select(db.transactions)
          ..where((t) => t.id.equals('tx_v2_1')))
        .getSingle();
    expect(inserted.subCategoryId, 'sub_food_coffee_snacks');
  });
}
