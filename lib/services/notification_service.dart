import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';

/// Local notification channels and alert helpers for ₹ledger.
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String billsChannelId = 'rupeeledger_bills';
  static const String budgetsChannelId = 'rupeeledger_budgets';
  static const String smsChannelId = 'rupeeledger_sms_v2';
  static const int smsNotificationId = 4202;
  static const String smsAddNowActionId = 'add_now';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  bool get _isAndroidSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Initializes [FlutterLocalNotificationsPlugin] and creates Android channels.
  Future<void> initialize({
    void Function(NotificationResponse)? onNotificationTap,
  }) async {
    if (_initialized) return;
    if (!_isAndroidSupported) {
      _initialized = true;
      return;
    }

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidInit);

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: onNotificationTap,
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            billsChannelId,
            'Bills & EMI Reminders',
            description: 'Upcoming and due recurring bills, SIPs, and EMIs',
            importance: Importance.high,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            budgetsChannelId,
            'Budget Alerts',
            description: 'Alerts when category spending nears or exceeds budget',
            importance: Importance.defaultImportance,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            smsChannelId,
            'Detected SMS Transactions',
            description: 'Instant on-device alerts for detected bank and UPI SMS',
            importance: Importance.high,
          ),
        );
      }
    } catch (_) {
      // Safe no-op when plugin platform instance is unregistered (e.g. widget tests).
    }

    _initialized = true;
  }

  /// Returns launch details if the app was cold-started by tapping a notification
  /// or notification action (e.g. `add_now`).
  Future<NotificationAppLaunchDetails?> getLaunchDetails() async {
    if (!_isAndroidSupported) return null;
    try {
      return await _plugin.getNotificationAppLaunchDetails();
    } catch (_) {
      return null;
    }
  }

  /// Requests Android 13+ `POST_NOTIFICATIONS` permission.
  Future<bool> requestPermissions() async {
    await initialize();
    if (!_isAndroidSupported) return true;
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return (await androidPlugin?.requestNotificationsPermission()) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Displays a reminder for a due or upcoming recurring bill / EMI.
  Future<void> showRecurringDueAlert({
    required String ruleId,
    required String title,
    required int amountPaise,
    required DateTime dueAt,
  }) async {
    await initialize();
    final formattedAmount = CurrencyFormatter.formatPaise(amountPaise);
    final dueLabel = DateHelpers.friendlyDateLabel(dueAt);

    await _safeShow(
      id: _stableNotificationId('bill:$ruleId'),
      title: 'Upcoming Bill / EMI: $title',
      body: '$formattedAmount due $dueLabel',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          billsChannelId,
          'Bills & EMI Reminders',
          channelDescription: 'Upcoming and due recurring bills, SIPs, and EMIs',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: '/plan',
    );
  }

  /// Displays a budget threshold or overrun alert.
  Future<void> showBudgetAlert({
    required String categoryId,
    required String categoryName,
    required int spentPaise,
    required int limitPaise,
    required int percentUsed,
  }) async {
    await initialize();
    final spentStr = CurrencyFormatter.formatPaise(spentPaise, showDecimals: false);
    final limitStr = CurrencyFormatter.formatPaise(limitPaise, showDecimals: false);
    final isOver = spentPaise >= limitPaise;

    await _safeShow(
      id: _stableNotificationId('budget:$categoryId'),
      title: isOver
          ? 'Budget Exceeded: $categoryName'
          : 'Budget Alert: $categoryName ($percentUsed%)',
      body: 'Spent $spentStr of $limitStr monthly limit',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          budgetsChannelId,
          'Budget Alerts',
          channelDescription: 'Alerts when category spending nears or exceeds budget',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
      payload: '/plan',
    );
  }

  /// Displays a high-priority local notification when an Indian bank/UPI SMS is queued.
  Future<void> showDetectedSmsAlert({
    required String smsQueueId,
    required String type,
    required int amountPaise,
    String? merchant,
  }) async {
    await initialize();
    final amountStr = CurrencyFormatter.formatPaise(amountPaise);
    final direction = type == TransactionTypes.income ? 'Credited' : 'Spent';
    final payee =
        (merchant != null && merchant.trim().isNotEmpty) ? ' · ${merchant.trim()}' : '';

    await _safeShow(
      id: smsNotificationId,
      title: '₹ledger — Bank/UPI SMS Detected',
      body: '$direction $amountStr$payee • Tap to add',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          smsChannelId,
          'Detected SMS Transactions',
          channelDescription:
              'Instant on-device alerts for detected bank and UPI SMS',
          importance: Importance.high,
          priority: Priority.high,
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction(
              smsAddNowActionId,
              'Add Now',
              showsUserInterface: true,
            ),
          ],
        ),
      ),
      payload: '/sms-inbox?smsId=$smsQueueId',
    );
  }

  Future<void> _safeShow({
    required int id,
    required String title,
    required String body,
    required NotificationDetails notificationDetails,
    String? payload,
  }) async {
    if (!_isAndroidSupported) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: notificationDetails,
        payload: payload,
      );
    } catch (_) {
      // Safe no-op in widget/unit test environments.
    }
  }

  Future<void> cancel(int id) async {
    if (!_isAndroidSupported) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  Future<void> cancelAll() async {
    if (!_isAndroidSupported) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  int _stableNotificationId(String key) => key.hashCode & 0x7fffffff;
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});
