import 'package:drift/drift.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/tables.dart';

/// Deterministic seed IDs for initial accounts and categories.
class SeedIds {
  SeedIds._();

  static const String cashAccount = 'acc_cash';
  static const String bankUpiAccount = 'acc_bank_upi';
}

/// Inserts initial Indian categories, default Cash + Bank/UPI accounts,
/// and singleton [AppSettings] row on first database creation.
Future<void> seedInitialData(AppDatabase db) async {
  final now = DateTime.now();

  await db.batch((batch) {
    batch.insertAll(
      db.accounts,
      [
        AccountsCompanion.insert(
          id: SeedIds.cashAccount,
          name: 'Cash',
          type: AccountTypes.cash,
          iconName: const Value('payments'),
          colorHex: const Value('#15803D'),
          sortOrder: const Value(0),
          createdAt: now,
          updatedAt: now,
        ),
        AccountsCompanion.insert(
          id: SeedIds.bankUpiAccount,
          name: 'Bank / UPI',
          type: AccountTypes.upi,
          iconName: const Value('account_balance'),
          colorHex: const Value('#1D4ED8'),
          sortOrder: const Value(1),
          createdAt: now,
          updatedAt: now,
        ),
      ],
      mode: InsertMode.insertOrIgnore,
    );

    final expenseCategories = <({String id, String name, String icon})>[
      (id: 'cat_exp_food', name: 'Food & Dining', icon: 'restaurant'),
      (id: 'cat_exp_groceries', name: 'Groceries & Kirana', icon: 'shopping_basket'),
      (id: 'cat_exp_transport', name: 'Travel & Fuel', icon: 'directions_car'),
      (id: 'cat_exp_rent', name: 'Rent & Housing', icon: 'home'),
      (id: 'cat_exp_bills', name: 'Bills & Recharge', icon: 'receipt_long'),
      (id: 'cat_exp_shopping', name: 'Shopping', icon: 'shopping_bag'),
      (id: 'cat_exp_health', name: 'Medical & Health', icon: 'medical_services'),
      (id: 'cat_exp_education', name: 'Education', icon: 'school'),
      (id: 'cat_exp_emi', name: 'EMI & Loans', icon: 'credit_score'),
      (id: 'cat_exp_entertainment', name: 'Entertainment', icon: 'movie'),
      (id: 'cat_exp_family', name: 'Family & Gifts', icon: 'redeem'),
      (id: 'cat_exp_other', name: 'Other Expense', icon: 'more_horiz'),
    ];

    final incomeCategories = <({String id, String name, String icon})>[
      (id: 'cat_inc_salary', name: 'Salary', icon: 'work'),
      (id: 'cat_inc_business', name: 'Business & Freelance', icon: 'storefront'),
      (id: 'cat_inc_interest', name: 'Interest & Dividends', icon: 'trending_up'),
      (id: 'cat_inc_cashback', name: 'Cashback & Refunds', icon: 'currency_rupee'),
      (id: 'cat_inc_gift', name: 'Gifts & Bonus', icon: 'card_giftcard'),
      (id: 'cat_inc_other', name: 'Other Income', icon: 'add_circle_outline'),
    ];

    batch.insertAll(
      db.categories,
      [
        for (var i = 0; i < expenseCategories.length; i++)
          CategoriesCompanion.insert(
            id: expenseCategories[i].id,
            name: expenseCategories[i].name,
            type: TransactionTypes.expense,
            iconName: Value(expenseCategories[i].icon),
            isDefault: const Value(true),
            sortOrder: Value(i),
            createdAt: now,
          ),
        for (var i = 0; i < incomeCategories.length; i++)
          CategoriesCompanion.insert(
            id: incomeCategories[i].id,
            name: incomeCategories[i].name,
            type: TransactionTypes.income,
            iconName: Value(incomeCategories[i].icon),
            isDefault: const Value(true),
            sortOrder: Value(i),
            createdAt: now,
          ),
      ],
      mode: InsertMode.insertOrIgnore,
    );

    batch.insert(
      db.appSettings,
      AppSettingsCompanion.insert(
        id: const Value(1),
        defaultAccountId: const Value(SeedIds.bankUpiAccount),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
  });
}
