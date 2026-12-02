import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/features/sms_inbox/data/sms_platform_service.dart';
import 'package:rupeeledger/services/notification_service.dart';
import 'package:workmanager/workmanager.dart';

const String kRupeeLedgerPeriodicTaskName = 'rupeeledger_periodic_check';
const String kRupeeLedgerProcessSmsTaskName = 'rupeeledger_process_sms';

/// WorkManager entry-point running in a background Dart isolate.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final db = AppDatabase();
    try {
      if (taskName == kRupeeLedgerProcessSmsTaskName) {
        await BackgroundWorkerService.processIncomingSms(db);
      } else {
        await BackgroundWorkerService.runPeriodicChecks(db);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      await db.close();
    }
  });
}

/// Syncs ₹ledger balances and spending figures to the Android home-screen
/// `QuickAddWidgetProvider` via `home_widget`.
class HomeWidgetSyncService {
  const HomeWidgetSyncService();

  static const String androidWidgetName = 'QuickAddWidgetProvider';
  static const String keyNetWorth = 'net_worth';
  static const String keyTodaySpend = 'today_spend';
  static const String keyMonthSpend = 'month_spend';

  /// Computes net worth, today's spend, and current month's spend from [db]
  /// and pushes formatted `₹` values to Android `QuickAddWidgetProvider`.
  Future<void> syncFromDatabase(AppDatabase db) async {
    final now = DateTime.now();
    final todayStart = DateHelpers.startOfDay(now);
    final todayEnd = DateHelpers.endOfDay(now);
    final monthStart = DateHelpers.startOfMonth(now);
    final monthEnd = DateHelpers.endOfMonth(now);

    final accounts = await (db.select(db.accounts)
          ..where((a) => a.isArchived.equals(false)))
        .get();
    final netWorthPaise = accounts
        .where((a) => a.includeInNetWorth)
        .fold<int>(0, (sum, a) => sum + a.currentBalancePaise);

    final monthExpenses = await (db.select(db.transactions)
          ..where(
            (t) =>
                t.type.equals(TransactionTypes.expense) &
                t.occurredAt.isBiggerOrEqualValue(monthStart) &
                t.occurredAt.isSmallerOrEqualValue(monthEnd),
          ))
        .get();

    var monthSpendPaise = 0;
    var todaySpendPaise = 0;
    for (final tx in monthExpenses) {
      monthSpendPaise += tx.amountPaise;
      if (!tx.occurredAt.isBefore(todayStart) &&
          !tx.occurredAt.isAfter(todayEnd)) {
        todaySpendPaise += tx.amountPaise;
      }
    }

    try {
      await HomeWidget.saveWidgetData<String>(
        keyNetWorth,
        CurrencyFormatter.formatPaise(netWorthPaise, showDecimals: false),
      );
      await HomeWidget.saveWidgetData<String>(
        keyTodaySpend,
        CurrencyFormatter.formatPaise(todaySpendPaise, showDecimals: false),
      );
      await HomeWidget.saveWidgetData<String>(
        keyMonthSpend,
        CurrencyFormatter.formatPaise(monthSpendPaise, showDecimals: false),
      );
      await HomeWidget.updateWidget(
        name: androidWidgetName,
        androidName: androidWidgetName,
      );
    } catch (_) {
      // Safe no-op in widget tests or unsupported desktop hosts.
    }
  }
}

/// Schedules WorkManager background checks and orchestrates recurring rule
/// reminders, auto-posting, budget alerts, SMS buffer draining, and widget sync.
class BackgroundWorkerService {
  BackgroundWorkerService(this._db, this._widgetSync);

  final AppDatabase _db;
  final HomeWidgetSyncService _widgetSync;
  bool _initialized = false;

  /// Initializes WorkManager and registers the periodic 6-hour background check.
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Workmanager().initialize(callbackDispatcher);
      await Workmanager().registerPeriodicTask(
        kRupeeLedgerPeriodicTaskName,
        kRupeeLedgerPeriodicTaskName,
        frequency: const Duration(hours: 6),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (_) {
      // Safe no-op in widget tests or unsupported desktop hosts.
    }
    _initialized = true;
  }

  /// Runs checks immediately inside the active isolate and updates home widget.
  Future<void> syncNow() => runPeriodicChecks(_db, widgetSync: _widgetSync);

  /// Drains SMS buffered by `SmsReceiver`, runs `IndianSmsParser`, queues new
  /// items into `SmsQueue`, posts a notification for the newest pending item,
  /// and refreshes the Android home-screen widget.
  static Future<int> processIncomingSms(
    AppDatabase db, {
    HomeWidgetSyncService widgetSync = const HomeWidgetSyncService(),
    NotificationService? notifications,
  }) async {
    final notifier = notifications ?? NotificationService();
    final settings = await (db.select(db.appSettings)
          ..where((s) => s.id.equals(1)))
        .getSingleOrNull();

    final queuedCount = await _drainAndNotifyIncomingSms(
      db,
      notifier: notifier,
      smsAutoDetectEnabled: settings?.smsAutoDetectEnabled ?? true,
    );

    await widgetSync.syncFromDatabase(db);
    return queuedCount;
  }

  /// Executes recurring due checks, budget threshold alerts, buffered SMS
  /// ingestion, and home-screen widget synchronization.
  static Future<void> runPeriodicChecks(
    AppDatabase db, {
    HomeWidgetSyncService widgetSync = const HomeWidgetSyncService(),
    NotificationService? notifications,
  }) async {
    final notifier = notifications ?? NotificationService();
    final settings = await (db.select(db.appSettings)
          ..where((s) => s.id.equals(1)))
        .getSingleOrNull();
    final now = DateTime.now();

    // 1. Drain any SMS buffered while app was closed.
    await _drainAndNotifyIncomingSms(
      db,
      notifier: notifier,
      smsAutoDetectEnabled: settings?.smsAutoDetectEnabled ?? true,
    );

    // 2. Check active recurring rules for auto-post and due reminders.
    final activeRules = await (db.select(db.recurringRules)
          ..where((r) => r.isActive.equals(true)))
        .get();
    final ledger = LedgerService(db);
    final remindEnabled = settings?.recurringRemindersEnabled ?? true;

    for (final rule in activeRules) {
      if (rule.autoPost && !rule.nextDueAt.isAfter(now)) {
        await ledger.postRecurringInstallment(rule.id);
        continue;
      }

      if (remindEnabled) {
        final remindWindowStart = rule.nextDueAt.subtract(
          Duration(days: rule.reminderDaysBefore),
        );
        if (!now.isBefore(remindWindowStart)) {
          await notifier.showRecurringDueAlert(
            ruleId: rule.id,
            title: rule.title,
            amountPaise: rule.amountPaise,
            dueAt: rule.nextDueAt,
          );
        }
      }
    }

    // 3. Check monthly category budgets for threshold alerts.
    if (settings?.budgetAlertsEnabled ?? true) {
      final monthKey = DateHelpers.monthKey(now);
      final budgets = await (db.select(db.budgets)
            ..where((b) => b.monthKey.equals(monthKey)))
          .get();

      if (budgets.isNotEmpty) {
        final monthStart = DateHelpers.startOfMonth(now);
        final monthEnd = DateHelpers.endOfMonth(now);
        final monthExpenses = await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.type.equals(TransactionTypes.expense) &
                    t.occurredAt.isBiggerOrEqualValue(monthStart) &
                    t.occurredAt.isSmallerOrEqualValue(monthEnd),
              ))
            .get();

        final spentByCategory = <String, int>{};
        for (final tx in monthExpenses) {
          final catId = tx.categoryId;
          if (catId != null) {
            spentByCategory[catId] =
                (spentByCategory[catId] ?? 0) + tx.amountPaise;
          }
        }

        final categories = await db.select(db.categories).get();
        final categoryNames = {for (final c in categories) c.id: c.name};

        for (final budget in budgets) {
          if (budget.limitPaise <= 0) continue;
          final spent = spentByCategory[budget.categoryId] ?? 0;
          final percentUsed = ((spent * 100) / budget.limitPaise).round();
          if (percentUsed >= budget.alertThresholdPercent) {
            await notifier.showBudgetAlert(
              categoryId: budget.categoryId,
              categoryName: categoryNames[budget.categoryId] ?? 'Category',
              spentPaise: spent,
              limitPaise: budget.limitPaise,
              percentUsed: percentUsed,
            );
          }
        }
      }
    }

    // 4. Refresh Android home-screen widget data.
    await widgetSync.syncFromDatabase(db);
  }

  static Future<int> _drainAndNotifyIncomingSms(
    AppDatabase db, {
    required NotificationService notifier,
    required bool smsAutoDetectEnabled,
  }) async {
    if (!smsAutoDetectEnabled) return 0;

    final smsService = SmsPlatformService(db);
    final buffered = await smsService.drainPendingBackgroundSms();
    final insertedIds = await smsService.ingestRawMessagesReturningIds(buffered);
    if (insertedIds.isEmpty) return 0;

    final pending = await (db.select(db.smsQueue)
          ..where((s) => s.status.equals(SmsStatuses.pending))
          ..orderBy([
            (s) => OrderingTerm.desc(s.receivedAt),
            (s) => OrderingTerm.desc(s.createdAt),
          ])
          ..limit(1))
        .getSingleOrNull();

    if (pending != null) {
      await notifier.showDetectedSmsAlert(
        smsQueueId: pending.id,
        type: pending.parsedType,
        amountPaise: pending.parsedAmountPaise,
        merchant: pending.parsedMerchant,
      );
    }

    return insertedIds.length;
  }
}

final homeWidgetSyncServiceProvider = Provider<HomeWidgetSyncService>((ref) {
  return const HomeWidgetSyncService();
});

final backgroundWorkerServiceProvider =
    Provider<BackgroundWorkerService>((ref) {
  return BackgroundWorkerService(
    ref.watch(appDatabaseProvider),
    ref.watch(homeWidgetSyncServiceProvider),
  );
});
