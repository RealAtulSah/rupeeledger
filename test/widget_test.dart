import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/seed_data.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/security_hash.dart';
import 'package:rupeeledger/features/dashboard/presentation/dashboard_screen.dart';
import 'package:rupeeledger/features/security/data/security_service.dart';
import 'package:rupeeledger/features/security/presentation/lock_controller.dart';
import 'package:rupeeledger/features/security/presentation/lock_screen.dart';
import 'package:rupeeledger/features/transactions/presentation/quick_add_screen.dart';
import 'package:rupeeledger/main.dart';
import 'package:rupeeledger/services/background_worker.dart';
import 'package:rupeeledger/services/notification_service.dart';

class _NoopNotificationService extends NotificationService {
  @override
  Future<void> initialize({
    void Function(NotificationResponse)? onNotificationTap,
  }) async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> showRecurringDueAlert({
    required String ruleId,
    required String title,
    required int amountPaise,
    required DateTime dueAt,
  }) async {}

  @override
  Future<void> showBudgetAlert({
    required String categoryId,
    required String categoryName,
    required int spentPaise,
    required int limitPaise,
    required int percentUsed,
  }) async {}
}

class _NoopBackgroundWorkerService extends BackgroundWorkerService {
  _NoopBackgroundWorkerService(super.db, super.widgetSync);

  @override
  Future<void> initialize() async {}
}

class _InMemorySecurityService extends SecurityService {
  _InMemorySecurityService(
    super.db, {
    String? initialPin,
  }) {
    if (initialPin != null) {
      final record = SecurityHash.createPinRecord(initialPin);
      _salt = record.salt;
      _hash = record.hash;
      _pinLength = initialPin.length;
    }
  }

  String? _salt;
  String? _hash;
  int _pinLength = 4;
  bool _pinEnabled = false;
  bool _biometricEnabled = false;
  int _autoLockSeconds = AutoLockTimeouts.immediate;
  bool _screenshotProtection = false;

  void seedPinEnabled(bool enabled) {
    _pinEnabled = enabled;
  }

  @override
  Future<AppSetting?> loadSettings() async {
    return AppSetting(
      id: 1,
      themeMode: 'system',
      currencyCode: 'INR',
      defaultAccountId: SeedIds.bankUpiAccount,
      pinEnabled: _pinEnabled,
      biometricEnabled: _biometricEnabled,
      autoLockSeconds: _autoLockSeconds,
      screenshotProtection: _screenshotProtection,
      smsAutoDetectEnabled: true,
      budgetAlertsEnabled: true,
      recurringRemindersEnabled: true,
      updatedAt: DateTime(2026, 11, 28),
    );
  }

  @override
  Future<bool> hasPin() async => _salt != null && _hash != null;

  @override
  Future<int> getPinLength() async => _pinLength;

  @override
  Future<void> setPin(String pin) async {
    final record = SecurityHash.createPinRecord(pin);
    _salt = record.salt;
    _hash = record.hash;
    _pinLength = pin.length;
    _pinEnabled = true;
  }

  @override
  Future<bool> verifyPin(String pin) async {
    if (_salt == null || _hash == null) return false;
    return SecurityHash.verifyPin(
      pin: pin,
      salt: _salt!,
      expectedHash: _hash!,
    );
  }

  @override
  Future<void> clearPin() async {
    _salt = null;
    _hash = null;
    _pinEnabled = false;
    _biometricEnabled = false;
  }

  @override
  Future<bool> isBiometricSupported() async => false;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => const [];

  @override
  Future<bool> authenticateWithBiometrics({
    String reason = 'Authenticate to unlock RupeeLedger',
    bool biometricOnly = false,
  }) async =>
      false;

  @override
  Future<void> setBiometricEnabled(bool enabled) async {
    _biometricEnabled = enabled;
  }

  @override
  Future<void> setAutoLockSeconds(int seconds) async {
    _autoLockSeconds = seconds;
  }

  @override
  Future<void> setScreenshotProtection(
    bool enabled, {
    bool persist = true,
  }) async {
    _screenshotProtection = enabled;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<AppDatabase> createSeededDb(WidgetTester tester) async {
    final db = await tester.runAsync(() async {
      final instance = AppDatabase(NativeDatabase.memory());
      await instance.select(instance.accounts).get();
      return instance;
    });
    addTearDown(() async {
      await tester.runAsync(() => db!.close());
    });
    return db!;
  }

  Future<void> pumpFrames(WidgetTester tester, [int count = 6]) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> disposeTestTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(tester, 3);
  }

  testWidgets('RupeeLedgerApp boots with 5-tab navigation and switches Light/Dark theme', (tester) async {
    final db = await createSeededDb(tester);
    final fakeSecurity = _InMemorySecurityService(db);

    await tester.runAsync(() async {
      await (db.update(db.appSettings)..where((s) => s.id.equals(1))).write(
        AppSettingsCompanion(
          themeMode: const Value('light'),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          securityServiceProvider.overrideWithValue(fakeSecurity),
          notificationServiceProvider.overrideWithValue(_NoopNotificationService()),
          backgroundWorkerServiceProvider.overrideWithValue(
            _NoopBackgroundWorkerService(db, const HomeWidgetSyncService()),
          ),
        ],
        child: const RupeeLedgerApp(),
      ),
    );
    await pumpFrames(tester, 8);

    expect(find.text('Home'), findsWidgets);
    expect(find.text('Ledger'), findsOneWidget);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);

    var materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.light);
    final scaffoldCtx = tester.element(find.byType(DashboardScreen));
    expect(RupeeColors.of(scaffoldCtx).background, const Color(0xFFFAFAFA));
    expect(RupeeColors.of(scaffoldCtx).surface, const Color(0xFFFFFFFF));

    // Switch to dark theme via AppSettings stream.
    await tester.runAsync(() async {
      await (db.update(db.appSettings)..where((s) => s.id.equals(1))).write(
        AppSettingsCompanion(
          themeMode: const Value('dark'),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
    await pumpFrames(tester, 8);

    materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.dark);
    final darkCtx = tester.element(find.byType(DashboardScreen));
    expect(RupeeColors.of(darkCtx).background, const Color(0xFF0E1013));
    expect(RupeeColors.of(darkCtx).surface, const Color(0xFF171A1F));

    await disposeTestTree(tester);
  });

  testWidgets('LockScreen rejects invalid PIN and unlocks with valid PIN', (tester) async {
    final db = await createSeededDb(tester);
    final fakeSecurity = _InMemorySecurityService(db, initialPin: '2580')
      ..seedPinEnabled(true);
    var unlockedCalled = false;

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        securityServiceProvider.overrideWithValue(fakeSecurity),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: LockScreen(
            onUnlocked: () => unlockedCalled = true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);

    expect(find.text('Unlock RupeeLedger'), findsOneWidget);
    expect(find.text('Enter your 4-digit PIN to continue'), findsOneWidget);
    expect(container.read(appLockProvider).isLocked, isTrue);

    // Enter wrong PIN: 1111
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('1'));
      await tester.pump();
    }
    await pumpFrames(tester);

    expect(find.text('Incorrect PIN. Please try again.'), findsOneWidget);
    expect(unlockedCalled, isFalse);
    expect(container.read(appLockProvider).isLocked, isTrue);

    // Enter valid PIN: 2580
    for (final digit in ['2', '5', '8', '0']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await pumpFrames(tester);

    expect(unlockedCalled, isTrue);
    expect(container.read(appLockProvider).isLocked, isFalse);

    await disposeTestTree(tester);
  });

  testWidgets('DashboardScreen displays net worth, monthly summary, pending SMS, and activity', (tester) async {
    final db = await createSeededDb(tester);
    final ledger = LedgerService(db);
    final now = DateTime.now();

    await tester.runAsync(() async {
      await ledger.createTransaction(
        type: TransactionTypes.income,
        amountPaise: 5000000,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_inc_salary',
        title: 'Monthly Salary',
        occurredAt: now,
      );
      await ledger.createTransaction(
        type: TransactionTypes.expense,
        amountPaise: 125050,
        accountId: SeedIds.bankUpiAccount,
        categoryId: 'cat_exp_food',
        title: 'Dinner Out',
        occurredAt: now,
      );
      await db.into(db.smsQueue).insert(
            SmsQueueCompanion.insert(
              id: 'sms_dash_1',
              sender: 'AD-HDFCBK',
              rawBody: 'Rs. 200.00 debited from A/c XX1234',
              receivedAt: now,
              parsedType: TransactionTypes.expense,
              parsedAmountPaise: 20000,
              smsHash: 'hash_dash_1',
              createdAt: now,
            ),
          );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const DashboardScreen(),
        ),
      ),
    );
    await pumpFrames(tester, 8);

    expect(find.text('RupeeLedger'), findsOneWidget);
    expect(find.text('Net Worth'), findsOneWidget);
    expect(find.text('₹48,749.50'), findsWidgets);
    expect(find.text('Total Assets'), findsOneWidget);
    expect(find.text('Credit Card Liability'), findsOneWidget);
    expect(find.text('1 bank / UPI SMS entry waiting for approval'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Monthly Salary'), findsOneWidget);
    expect(find.text('Dinner Out'), findsOneWidget);

    await disposeTestTree(tester);
  });

  testWidgets('QuickAddScreen validates amount and persists valid expense to DB', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = await createSeededDb(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const QuickAddScreen(),
        ),
      ),
    );
    await pumpFrames(tester, 8);

    // Tap Save Transaction with empty amount to trigger Form validation.
    final saveButton = find.widgetWithText(FilledButton, 'Save Transaction');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await pumpFrames(tester);

    expect(find.text('Enter an amount greater than ₹0'), findsOneWidget);
    var txs = await tester.runAsync(() => db.select(db.transactions).get());
    expect(txs, isEmpty);

    // Enter valid amount and title, then save.
    final amountField = find.byType(TextFormField).first;
    await tester.enterText(amountField, '1250.50');
    final titleField = find.widgetWithText(TextFormField, 'Title');
    await tester.enterText(titleField, 'Metro Card');

    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await pumpFrames(tester, 8);

    txs = await tester.runAsync(() => db.select(db.transactions).get());
    expect(txs!.length, 1);
    expect(txs.first.title, 'Metro Card');
    expect(txs.first.amountPaise, 125050);
    expect(txs.first.type, TransactionTypes.expense);

    final bank = await tester.runAsync(
      () => (db.select(db.accounts)
            ..where((a) => a.id.equals(SeedIds.bankUpiAccount)))
          .getSingle(),
    );
    expect(bank!.currentBalancePaise, -125050);

    await disposeTestTree(tester);
  });
}
