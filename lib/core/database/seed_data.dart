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

  await seedDefaultSubCategories(db);
}

/// Inserts sensible Indian default sub-categories for default categories.
/// Safe to call both during initial DB creation and v1 -> v2 schema upgrades.
Future<void> seedDefaultSubCategories(AppDatabase db) async {
  final now = DateTime.now();
  final existingCategories = await db.select(db.categories).get();
  final existingIds = {for (final c in existingCategories) c.id};

  const defaultSubCategories = <({
    String id,
    String categoryId,
    String name,
    int sortOrder,
  })>[
    // Food & Dining
    (id: 'sub_food_dining_out', categoryId: 'cat_exp_food', name: 'Dining Out', sortOrder: 0),
    (id: 'sub_food_delivery', categoryId: 'cat_exp_food', name: 'Delivery', sortOrder: 1),
    (id: 'sub_food_coffee_snacks', categoryId: 'cat_exp_food', name: 'Coffee & Snacks', sortOrder: 2),
    // Groceries & Kirana
    (id: 'sub_groc_daily', categoryId: 'cat_exp_groceries', name: 'Daily Needs', sortOrder: 0),
    (id: 'sub_groc_supermarket', categoryId: 'cat_exp_groceries', name: 'Supermarket', sortOrder: 1),
    (id: 'sub_groc_fruits_veg', categoryId: 'cat_exp_groceries', name: 'Fruits & Vegetables', sortOrder: 2),
    // Travel & Fuel
    (id: 'sub_trans_fuel', categoryId: 'cat_exp_transport', name: 'Fuel', sortOrder: 0),
    (id: 'sub_trans_cab_auto', categoryId: 'cat_exp_transport', name: 'Cab & Auto', sortOrder: 1),
    (id: 'sub_trans_metro_bus', categoryId: 'cat_exp_transport', name: 'Metro & Bus', sortOrder: 2),
    (id: 'sub_trans_flights_train', categoryId: 'cat_exp_transport', name: 'Flights & Trains', sortOrder: 3),
    // Rent & Housing
    (id: 'sub_rent_house', categoryId: 'cat_exp_rent', name: 'House Rent', sortOrder: 0),
    (id: 'sub_rent_maintenance', categoryId: 'cat_exp_rent', name: 'Maintenance', sortOrder: 1),
    // Bills & Recharge
    (id: 'sub_bills_mobile', categoryId: 'cat_exp_bills', name: 'Mobile', sortOrder: 0),
    (id: 'sub_bills_internet', categoryId: 'cat_exp_bills', name: 'Internet', sortOrder: 1),
    (id: 'sub_bills_electricity', categoryId: 'cat_exp_bills', name: 'Electricity', sortOrder: 2),
    (id: 'sub_bills_gas_water', categoryId: 'cat_exp_bills', name: 'Gas & Water', sortOrder: 3),
    // Shopping
    (id: 'sub_shop_clothing', categoryId: 'cat_exp_shopping', name: 'Clothing', sortOrder: 0),
    (id: 'sub_shop_electronics', categoryId: 'cat_exp_shopping', name: 'Electronics', sortOrder: 1),
    (id: 'sub_shop_home', categoryId: 'cat_exp_shopping', name: 'Home', sortOrder: 2),
    // Medical & Health
    (id: 'sub_health_doctor', categoryId: 'cat_exp_health', name: 'Doctor', sortOrder: 0),
    (id: 'sub_health_pharmacy', categoryId: 'cat_exp_health', name: 'Pharmacy', sortOrder: 1),
    (id: 'sub_health_lab', categoryId: 'cat_exp_health', name: 'Lab Tests', sortOrder: 2),
    // Education
    (id: 'sub_edu_tuition', categoryId: 'cat_exp_education', name: 'Tuition & Courses', sortOrder: 0),
    (id: 'sub_edu_books', categoryId: 'cat_exp_education', name: 'Books & Supplies', sortOrder: 1),
    // EMI & Loans
    (id: 'sub_emi_home', categoryId: 'cat_exp_emi', name: 'Home Loan', sortOrder: 0),
    (id: 'sub_emi_personal', categoryId: 'cat_exp_emi', name: 'Personal & Card EMI', sortOrder: 1),
    // Entertainment
    (id: 'sub_ent_movies', categoryId: 'cat_exp_entertainment', name: 'Movies & Events', sortOrder: 0),
    (id: 'sub_ent_ott', categoryId: 'cat_exp_entertainment', name: 'OTT & Subscriptions', sortOrder: 1),
    // Family & Gifts
    (id: 'sub_fam_gifts', categoryId: 'cat_exp_family', name: 'Gifts', sortOrder: 0),
    (id: 'sub_fam_support', categoryId: 'cat_exp_family', name: 'Family Support', sortOrder: 1),
    // Salary
    (id: 'sub_sal_base', categoryId: 'cat_inc_salary', name: 'Base Salary', sortOrder: 0),
    (id: 'sub_sal_bonus', categoryId: 'cat_inc_salary', name: 'Bonus', sortOrder: 1),
    // Business & Freelance
    (id: 'sub_biz_consulting', categoryId: 'cat_inc_business', name: 'Freelance & Consulting', sortOrder: 0),
    (id: 'sub_biz_sales', categoryId: 'cat_inc_business', name: 'Business Sales', sortOrder: 1),
    // Interest & Dividends
    (id: 'sub_int_bank', categoryId: 'cat_inc_interest', name: 'Bank Interest', sortOrder: 0),
    (id: 'sub_int_dividends', categoryId: 'cat_inc_interest', name: 'Dividends', sortOrder: 1),
  ];

  final entries = [
    for (final s in defaultSubCategories)
      if (existingIds.contains(s.categoryId))
        SubCategoriesCompanion.insert(
          id: s.id,
          categoryId: s.categoryId,
          name: s.name,
          isDefault: const Value(true),
          sortOrder: Value(s.sortOrder),
          createdAt: now,
        ),
  ];

  if (entries.isEmpty) return;

  await db.batch((batch) {
    batch.insertAll(
      db.subCategories,
      entries,
      mode: InsertMode.insertOrIgnore,
    );
  });
}
