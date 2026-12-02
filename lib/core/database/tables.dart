import 'package:drift/drift.dart';

/// Supported transaction types stored in `Transactions.type` and `RecurringRules.type`.
class TransactionTypes {
  TransactionTypes._();

  static const String income = 'income';
  static const String expense = 'expense';
  static const String transfer = 'transfer';
}

/// Supported account types stored in `Accounts.type`.
class AccountTypes {
  AccountTypes._();

  static const String cash = 'cash';
  static const String bank = 'bank';
  static const String upi = 'upi';
  static const String creditCard = 'credit_card';
  static const String wallet = 'wallet';
}

/// Supported debt directions stored in `Debts.direction`.
class DebtDirections {
  DebtDirections._();

  static const String lent = 'lent';
  static const String borrowed = 'borrowed';
}

/// Supported debt statuses stored in `Debts.status`.
class DebtStatuses {
  DebtStatuses._();

  static const String open = 'open';
  static const String partial = 'partial';
  static const String settled = 'settled';
}

/// Supported SMS queue statuses stored in `SmsQueue.status`.
class SmsStatuses {
  SmsStatuses._();

  static const String pending = 'pending';
  static const String approved = 'approved';
  static const String dismissed = 'dismissed';
}

/// Supported recurring frequencies stored in `RecurringRules.frequency`.
class RecurringFrequencies {
  RecurringFrequencies._();

  static const String daily = 'daily';
  static const String weekly = 'weekly';
  static const String monthly = 'monthly';
  static const String yearly = 'yearly';
}

class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  IntColumn get openingBalancePaise =>
      integer().withDefault(const Constant(0))();
  IntColumn get currentBalancePaise =>
      integer().withDefault(const Constant(0))();
  TextColumn get institution => text().nullable()();
  TextColumn get lastFour => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  TextColumn get iconName =>
      text().withDefault(const Constant('account_balance_wallet'))();
  BoolColumn get includeInNetWorth =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get iconName => text().withDefault(const Constant('category'))();
  TextColumn get colorHex => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SubCategories extends Table {
  TextColumn get id => text()();
  TextColumn get categoryId => text().references(
        Categories,
        #id,
        onDelete: KeyAction.cascade,
      )();
  TextColumn get name => text()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()();
  IntColumn get amountPaise => integer()();
  @ReferenceName('outgoingTransactions')
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingTransactions')
  TextColumn get toAccountId =>
      text().nullable().references(Accounts, #id)();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get subCategoryId => text().nullable().references(
        SubCategories,
        #id,
        onDelete: KeyAction.setNull,
      )();
  TextColumn get title => text()();
  TextColumn get note => text().nullable()();
  TextColumn get merchant => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get receiptPath => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get recurringRuleId => text().nullable()();
  TextColumn get smsQueueId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class TransactionTags extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId => text().references(
        Transactions,
        #id,
        onDelete: KeyAction.cascade,
      )();
  TextColumn get tag => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class RecurringRules extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get type => text()();
  IntColumn get amountPaise => integer()();
  @ReferenceName('outgoingRecurringRules')
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingRecurringRules')
  TextColumn get toAccountId =>
      text().nullable().references(Accounts, #id)();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get subCategoryId => text().nullable().references(
        SubCategories,
        #id,
        onDelete: KeyAction.setNull,
      )();
  TextColumn get frequency => text()();
  IntColumn get intervalCount => integer().withDefault(const Constant(1))();
  DateTimeColumn get nextDueAt => dateTime()();
  DateTimeColumn get endAt => dateTime().nullable()();
  IntColumn get totalInstallments => integer().nullable()();
  IntColumn get completedInstallments =>
      integer().withDefault(const Constant(0))();
  BoolColumn get autoPost => boolean().withDefault(const Constant(false))();
  IntColumn get reminderDaysBefore =>
      integer().withDefault(const Constant(1))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Debts extends Table {
  TextColumn get id => text()();
  TextColumn get personName => text()();
  TextColumn get personPhone => text().nullable()();
  TextColumn get direction => text()();
  IntColumn get principalPaise => integer()();
  IntColumn get remainingPaise => integer()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  DateTimeColumn get dueAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get status =>
      text().withDefault(const Constant(DebtStatuses.open))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class DebtSettlements extends Table {
  TextColumn get id => text()();
  TextColumn get debtId => text().references(
        Debts,
        #id,
        onDelete: KeyAction.cascade,
      )();
  IntColumn get amountPaise => integer()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get transactionId => text().nullable().references(
        Transactions,
        #id,
        onDelete: KeyAction.setNull,
      )();
  DateTimeColumn get settledAt => dateTime()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Budgets extends Table {
  TextColumn get id => text()();
  TextColumn get categoryId => text().references(Categories, #id)();
  TextColumn get monthKey => text()();
  IntColumn get limitPaise => integer()();
  IntColumn get alertThresholdPercent =>
      integer().withDefault(const Constant(80))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {categoryId, monthKey},
      ];
}

class SavingsGoals extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get targetPaise => integer()();
  IntColumn get savedPaise => integer().withDefault(const Constant(0))();
  TextColumn get linkedAccountId =>
      text().nullable().references(Accounts, #id)();
  DateTimeColumn get targetDate => dateTime().nullable()();
  TextColumn get iconName => text().withDefault(const Constant('savings'))();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class GoalContributions extends Table {
  TextColumn get id => text()();
  TextColumn get goalId => text().references(
        SavingsGoals,
        #id,
        onDelete: KeyAction.cascade,
      )();
  IntColumn get amountPaise => integer()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get transactionId => text().nullable().references(
        Transactions,
        #id,
        onDelete: KeyAction.setNull,
      )();
  DateTimeColumn get contributedAt => dateTime()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SmsQueue extends Table {
  TextColumn get id => text()();
  TextColumn get sender => text()();
  TextColumn get rawBody => text()();
  DateTimeColumn get receivedAt => dateTime()();
  TextColumn get parsedType => text()();
  IntColumn get parsedAmountPaise => integer()();
  TextColumn get parsedMerchant => text().nullable()();
  TextColumn get parsedAccountLastFour => text().nullable()();
  TextColumn get suggestedAccountId =>
      text().nullable().references(Accounts, #id)();
  TextColumn get suggestedCategoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get subCategoryId => text().nullable().references(
        SubCategories,
        #id,
        onDelete: KeyAction.setNull,
      )();
  TextColumn get status =>
      text().withDefault(const Constant(SmsStatuses.pending))();
  TextColumn get transactionId => text().nullable().references(
        Transactions,
        #id,
        onDelete: KeyAction.setNull,
      )();
  TextColumn get smsHash => text().unique()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Singleton settings row (id = 1).
class AppSettings extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get themeMode => text().withDefault(const Constant('system'))();
  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();
  TextColumn get defaultAccountId => text().nullable()();
  BoolColumn get pinEnabled => boolean().withDefault(const Constant(false))();
  BoolColumn get biometricEnabled =>
      boolean().withDefault(const Constant(false))();
  IntColumn get autoLockSeconds => integer().withDefault(const Constant(0))();
  BoolColumn get screenshotProtection =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get smsAutoDetectEnabled =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get budgetAlertsEnabled =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get recurringRemindersEnabled =>
      boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
