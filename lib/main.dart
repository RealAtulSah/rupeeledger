import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/router/app_router.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/features/recurring/data/recurring_repository.dart';
import 'package:rupeeledger/features/security/presentation/lock_controller.dart';
import 'package:rupeeledger/features/security/presentation/lock_screen.dart';
import 'package:rupeeledger/features/sms_inbox/data/sms_platform_service.dart';
import 'package:rupeeledger/services/background_worker.dart';
import 'package:rupeeledger/services/notification_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  runApp(
    const ProviderScope(
      child: RupeeLedgerApp(),
    ),
  );
}

/// Root application widget wired with [ProviderScope], [MaterialApp.router],
/// background service initialization, lifecycle lock gating, and widget sync.
class RupeeLedgerApp extends ConsumerStatefulWidget {
  const RupeeLedgerApp({super.key});

  @override
  ConsumerState<RupeeLedgerApp> createState() => _RupeeLedgerAppState();
}

class _RupeeLedgerAppState extends ConsumerState<RupeeLedgerApp> {
  late final AppLifecycleListener _lifecycleListener;
  StreamSubscription<Uri?>? _widgetClickSub;
  bool _bootstrapped = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onPause: () => ref.read(appLockProvider.notifier).onAppPaused(),
      onResume: () {
        ref.read(appLockProvider.notifier).onAppResumed();
        unawaited(_drainSmsOnResume());
      },
    );
    Future.microtask(_bootstrapServices);
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _widgetClickSub?.cancel();
    super.dispose();
  }

  Future<void> _bootstrapServices() async {
    if (_bootstrapped || !mounted) return;
    _bootstrapped = true;

    // 1. Initialize lock state & FLAG_SECURE screenshot protection.
    ref.read(appLockProvider);

    // 2. Initialize local notifications and handle tap / cold-start payloads.
    try {
      final notifier = ref.read(notificationServiceProvider);
      await notifier.initialize(
        onNotificationTap: _handleNotificationResponse,
      );
      final launchDetails = await notifier.getLaunchDetails();
      final launchResponse = launchDetails?.notificationResponse;
      if (launchDetails != null &&
          launchDetails.didNotificationLaunchApp &&
          launchResponse != null &&
          mounted) {
        _handleNotificationResponse(launchResponse);
      }
    } catch (_) {
      // Safe no-op in widget tests or non-Android hosts where plugin
      // platform instance is uninitialized.
    }

    // 3. Initialize WorkManager periodic background checks.
    try {
      await ref.read(backgroundWorkerServiceProvider).initialize();
    } catch (_) {
      // Safe no-op in widget tests or non-Android hosts.
    }

    // 4. Initialize SMS detection controller (drains buffer & listens live).
    ref.read(smsInboxControllerProvider);

    // 5. Listen to Android home-screen widget clicks (rupeeledger://quick-add).
    try {
      final initialUri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (initialUri != null && mounted) {
        _handleExternalUri(initialUri);
      }
      _widgetClickSub = HomeWidget.widgetClicked.listen((uri) {
        if (uri != null && mounted) {
          _handleExternalUri(uri);
        }
      });
    } catch (_) {
      // Safe no-op in widget tests or when widget bridge is unavailable.
    }

    // 6. Process due recurring bills/EMIs and sync home widget data.
    await _runStartupLedgerChecks();
  }

  Future<void> _runStartupLedgerChecks() async {
    if (!mounted) return;
    try {
      final db = ref.read(appDatabaseProvider);
      final ledger = ref.read(ledgerServiceProvider);
      final settings = ref.read(appSettingsProvider).value;

      final result = await RecurringProcessor.processDueRules(db, ledger);
      if ((settings?.recurringRemindersEnabled ?? true) &&
          result.reminders.isNotEmpty) {
        final notifier = ref.read(notificationServiceProvider);
        for (final item in result.reminders) {
          await notifier.showRecurringDueAlert(
            ruleId: item.rule.id,
            title: item.rule.title,
            amountPaise: item.rule.amountPaise,
            dueAt: item.rule.nextDueAt,
          );
        }
      }

      await ref.read(homeWidgetSyncServiceProvider).syncFromDatabase(db);
    } catch (_) {
      // Keep UI responsive even if startup checks fail or DB is mocked.
    }
  }

  Future<void> _drainSmsOnResume() async {
    if (!mounted) return;
    try {
      final settings = ref.read(appSettingsProvider).value;
      if (settings?.smsAutoDetectEnabled ?? true) {
        await ref
            .read(smsInboxControllerProvider.notifier)
            .drainBackgroundBuffer();
      }
    } catch (_) {
      // Ignore transient SMS drain failures on resume.
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    if (!mounted) return;
    final payload = response.payload;
    if (response.actionId == NotificationService.smsAddNowActionId) {
      final payloadUri = payload != null && payload.isNotEmpty
          ? Uri.tryParse(payload)
          : null;
      final query = <String, String>{
        ...?payloadUri?.queryParameters,
        'action': 'approveLatest',
      };
      final target = Uri(
        path: AppRoutes.smsInbox,
        queryParameters: query,
      ).toString();
      ref.read(appRouterProvider).go(target);
      return;
    }
    if (payload != null && payload.isNotEmpty) {
      ref.read(appRouterProvider).go(payload);
    }
  }

  void _handleExternalUri(Uri uri) {
    if (uri.scheme == 'rupeeledger' && uri.host == 'quick-add') {
      final target = Uri(
        path: AppRoutes.quickAdd,
        queryParameters:
            uri.queryParameters.isEmpty ? null : uri.queryParameters,
      ).toString();
      ref.read(appRouterProvider).go(target);
      return;
    }
    if (uri.scheme == 'rupeeledger' && uri.host == 'sms-inbox') {
      final target = Uri(
        path: AppRoutes.smsInbox,
        queryParameters:
            uri.queryParameters.isEmpty ? null : uri.queryParameters,
      ).toString();
      ref.read(appRouterProvider).go(target);
    }
  }

  void _syncHomeWidget() {
    if (!mounted) return;
    final db = ref.read(appDatabaseProvider);
    unawaited(ref.read(homeWidgetSyncServiceProvider).syncFromDatabase(db));
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final settingsAsync = ref.watch(appSettingsProvider);
    final lockState = ref.watch(appLockProvider);
    final themeMode = _parseThemeMode(settingsAsync.value?.themeMode);

    // Keep Android home-screen widget values updated whenever balances or
    // recent transactions change.
    ref.listen(accountsProvider, (_, _) => _syncHomeWidget());
    ref.listen(recentTransactionsProvider, (_, _) => _syncHomeWidget());

    return MaterialApp.router(
      title: '₹ledger',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
          ),
          child: Stack(
            children: [
              ?child,
              if (lockState.isLocked)
                const Positioned.fill(
                  child: LockScreen(),
                ),
            ],
          ),
        );
      },
    );
  }

  ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}
