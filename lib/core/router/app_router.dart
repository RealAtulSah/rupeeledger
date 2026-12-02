import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rupeeledger/core/router/shell_scope.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/features/accounts/presentation/account_detail_screen.dart';
import 'package:rupeeledger/features/accounts/presentation/accounts_screen.dart';
import 'package:rupeeledger/features/analytics/presentation/analytics_screen.dart';
import 'package:rupeeledger/features/backup_export/presentation/backup_export_screen.dart';
import 'package:rupeeledger/features/categories/presentation/categories_screen.dart';
import 'package:rupeeledger/features/dashboard/presentation/dashboard_screen.dart';
import 'package:rupeeledger/features/more/presentation/more_screen.dart';
import 'package:rupeeledger/features/plan/presentation/plan_screen.dart';
import 'package:rupeeledger/features/security/presentation/lock_screen.dart';
import 'package:rupeeledger/features/security/presentation/security_settings_screen.dart';
import 'package:rupeeledger/features/sms_inbox/presentation/sms_inbox_screen.dart';
import 'package:rupeeledger/features/transactions/presentation/quick_add_screen.dart';
import 'package:rupeeledger/features/transactions/presentation/transactions_screen.dart';

/// Named route paths for ₹ledger.
class AppRoutes {
  AppRoutes._();

  static const String dashboard = '/dashboard';
  static const String transactions = '/transactions';
  static const String plan = '/plan';
  static const String analytics = '/analytics';

  static const String quickAdd = '/quick-add';
  static const String accounts = '/accounts';
  static const String accountDetail = '/accounts/:id';
  static const String categories = '/categories';
  static const String smsInbox = '/sms-inbox';
  static const String securitySettings = '/security-settings';
  static const String backupExport = '/backup-export';
  static const String lock = '/lock';

  static String accountDetailPath(String id) => '/accounts/$id';
}

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Application [GoRouter] provider with 4-tab [StatefulShellRoute],
/// top-right More drawer via [RupeeShellScope], and deep-link routes.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.dashboard,
    redirect: (context, state) {
      final uri = state.uri;
      if (uri.scheme == 'rupeeledger' && uri.host == 'quick-add') {
        return Uri(
          path: AppRoutes.quickAdd,
          queryParameters:
              uri.queryParameters.isEmpty ? null : uri.queryParameters,
        ).toString();
      }
      if (uri.scheme == 'rupeeledger' && uri.host == 'sms-inbox') {
        return Uri(
          path: AppRoutes.smsInbox,
          queryParameters:
              uri.queryParameters.isEmpty ? null : uri.queryParameters,
        ).toString();
      }
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _RupeeNavigationShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.transactions,
                builder: (context, state) => const TransactionsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.plan,
                builder: (context, state) {
                  final tabParam = state.uri.queryParameters['tab'];
                  final tabIndex = int.tryParse(tabParam ?? '') ?? 0;
                  return PlanScreen(initialTabIndex: tabIndex);
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.analytics,
                builder: (context, state) => const AnalyticsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.quickAdd,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => QuickAddScreen(
          initialType: state.uri.queryParameters['type'],
          transactionId: state.uri.queryParameters['txId'],
          initialAccountId: state.uri.queryParameters['accountId'],
        ),
      ),
      GoRoute(
        path: AppRoutes.accounts,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AccountsScreen(),
      ),
      GoRoute(
        path: AppRoutes.accountDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => AccountDetailScreen(
          accountId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.categories,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const CategoriesScreen(),
      ),
      GoRoute(
        path: AppRoutes.smsInbox,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => SmsInboxScreen(
          initialAction: state.uri.queryParameters['action'],
          focusSmsId: state.uri.queryParameters['smsId'],
        ),
      ),
      GoRoute(
        path: AppRoutes.securitySettings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SecuritySettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.backupExport,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BackupExportScreen(),
      ),
      GoRoute(
        path: AppRoutes.lock,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => LockScreen(
          onUnlocked: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.dashboard);
            }
          },
        ),
      ),
    ],
  );
});

class _RupeeNavigationShell extends StatefulWidget {
  const _RupeeNavigationShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<_RupeeNavigationShell> createState() => _RupeeNavigationShellState();
}

class _RupeeNavigationShellState extends State<_RupeeNavigationShell> {
  final _shellScaffoldKey = GlobalKey<ScaffoldState>(
    debugLabel: 'rupeeShellScaffold',
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;

    return RupeeShellScope(
      scaffoldKey: _shellScaffoldKey,
      child: Scaffold(
        key: _shellScaffoldKey,
        endDrawer: const MoreDrawer(),
        body: widget.navigationShell,
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: NavigationBar(
            selectedIndex: widget.navigationShell.currentIndex,
            onDestinationSelected: (index) {
              widget.navigationShell.goBranch(
                index,
                initialLocation: index == widget.navigationShell.currentIndex,
              );
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long),
                label: 'Ledger',
              ),
              NavigationDestination(
                icon: Icon(Icons.track_changes_outlined),
                selectedIcon: Icon(Icons.track_changes),
                label: 'Plan',
              ),
              NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: 'Analytics',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
