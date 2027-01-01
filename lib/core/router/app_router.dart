import 'package:easy_localization/easy_localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/auth_service.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/signup_page.dart';
import '../../features/auth/presentation/reset_password_page.dart';
import '../../features/auth/presentation/quick_business_onboarding_sheet.dart';
import '../../features/home/presentation/home_dashboard.dart';
import '../../features/customers/presentation/customers_hub_page.dart';
import '../../features/store/presentation/store_hub_page.dart';
import '../../features/analytics/data/analytics_service.dart';
import '../../features/analytics/models/analytics_models.dart';
import '../../features/analytics/presentation/analytics_page.dart';
import '../../features/analytics/presentation/pages/analytics_revenue_detail_page.dart';
import '../../features/analytics/presentation/pages/analytics_transactions_detail_page.dart';
import '../../features/analytics/presentation/pages/analytics_products_detail_page.dart';
import '../../features/analytics/presentation/pages/analytics_channels_detail_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/settings/presentation/business_profile_page.dart';
import '../../features/settings/presentation/business_type_page.dart';
import '../../features/products/presentation/product_catalogue_page.dart';
import '../../features/settings/presentation/staff_management_page.dart';
import '../../features/appointments/presentation/appointments_page.dart';
import '../../features/reviews/presentation/customer_reviews_page.dart';
import '../../features/promotions/presentation/promotions_page.dart';
import '../../features/inventory/presentation/inventory_page.dart';
import '../../features/settings/presentation/operating_hours_page.dart';
import '../../features/settings/presentation/shipping_settings_page.dart';
import '../../features/customers/presentation/customer_insights_page.dart';
import '../../features/payouts/presentation/payouts_page.dart';
import '../../features/qr/presentation/qr_generator_page.dart';
import '../../features/hardware/presentation/receipt_settings_page.dart';
import '../../features/cash_drawer/presentation/cash_drawer_page.dart';
import '../../features/inbox/data/merchant_chat_service.dart';
import '../../features/inbox/presentation/merchant_inbox_page.dart';
import '../../features/kds/presentation/kds_page.dart';
import '../../features/settings/presentation/subscription_plans_page.dart';
import '../../features/queue/presentation/queue_page.dart';
import '../../features/queue/presentation/queue_tv_display_page.dart';
import '../../features/payroll/presentation/payroll_management_page.dart';
import '../../features/loyalty/presentation/loyalty_stamps_page.dart';
import '../../features/settings/presentation/mfa_setup_page.dart';
import '../../features/settings/presentation/audit_logs_page.dart';
import '../../features/settings/presentation/courts_management_page.dart';
import '../../features/settings/presentation/stay_rooms_management_page.dart';
import '../../features/services/presentation/services_management_page.dart';
import '../../features/feed/presentation/feed_management_page.dart';
import '../../features/integrations/presentation/integrations_page.dart';
import '../../features/support/presentation/merchant_help_center_page.dart';
import '../../widgets/dashboard_scaffold.dart';
import '../services/merchant_notification_service.dart';
import '../../features/settings/data/business_service.dart';
import 'modal_back_observer.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

// ---------------------------------------------------------------------------
// Unauthorized screen
// ---------------------------------------------------------------------------
class _UnauthorizedScreen extends StatelessWidget {
  const _UnauthorizedScreen();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HugeIcon(
              icon: HugeIcons.strokeRoundedLock,
              color: Colors.redAccent,
              size: 56,
              strokeWidth: 2.1,
            ),
            const SizedBox(height: 20),
            Text(
              'auth.unauthorized_title'.tr(),
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF111827),
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'auth.unauthorized_desc'.tr(),
              style: TextStyle(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.5)
                    : const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () async {
                await AuthService().signOut();
                if (context.mounted) context.go('/login');
              },
              child: Text('auth.back_to_login'.tr()),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Global AppShell Tab Switcher Helper
// ---------------------------------------------------------------------------
void Function(int index)? _appShellTabSwitcher;

/// Global helper to switch the primary AppShell tab without throwing routing errors
/// 0: Overview, 1: Customers Hub, 2: Store Hub, 3: Analytics, 4: Settings
void switchAppShellTab(int index) {
  if (_appShellTabSwitcher != null) {
    _appShellTabSwitcher!(index);
  } else {
    switch (index) {
      case 1:
        appRouter.go('/customers-hub');
        break;
      case 2:
        appRouter.go('/store');
        break;
      case 3:
        appRouter.go('/analytics');
        break;
      case 4:
        appRouter.go('/settings');
        break;
      default:
        appRouter.go('/home');
        break;
    }
  }
}

/// Switches straight into Tab 2 (`Kedai`) and activates the requested Store mode
/// (e.g. `StoreHubMode.orders` or `StoreHubMode.booking`).
void switchToStoreMode(StoreHubMode mode) {
  StoreHubPage.requestMode(mode);
  switchAppShellTab(2);
}

/// Switches straight into Tab 1 (`Pelanggan`) and activates the requested sub-tab
/// (e.g. `CustomersHubTab.chat`, `CustomersHubTab.disputes`, `CustomersHubTab.info`).
void switchToCustomersTab(CustomersHubTab tab) {
  CustomersHubPage.requestTab(tab);
  switchAppShellTab(1);
}

// ---------------------------------------------------------------------------
// Main app shell — houses all tabs
// ---------------------------------------------------------------------------
class _AppShell extends StatefulWidget {
  final int initialTab;
  const _AppShell({this.initialTab = 0});

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  static const _tabPaths = ['/home', '/customers-hub', '/store', '/analytics', '/settings'];

  late int _selectedIndex;
  late final Set<int> _activatedTabs;
  final List<int> _tabHistory = [];
  bool _isUpdatingTabInternally = false;
  late bool _checkingOnboarding;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialTab.clamp(0, 4);
    _activatedTabs = {_selectedIndex};
    final cached = BusinessService.cachedProfile;
    _checkingOnboarding =
        cached == null || QuickBusinessOnboardingSheet.needsQuickSetup(cached);
    _appShellTabSwitcher = (index) {
      if (mounted) {
        _onTabSelected(index, updateRoute: true);
      }
    };
    ModalBackNavigatorObserver.instance.setCanRouterPop(() => appRouter.canPop());
    ModalBackNavigatorObserver.instance.setRootShellBackHandler(_handleShellBack);
    _initOrderAlerts();
  }

  @override
  void didUpdateWidget(covariant _AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab && widget.initialTab != _selectedIndex) {
      final newIndex = widget.initialTab.clamp(0, 4);
      if (!_isUpdatingTabInternally && _selectedIndex != newIndex) {
        _tabHistory.add(_selectedIndex);
        if (_tabHistory.length > 25) {
          _tabHistory.removeAt(0);
        }
      }
      setState(() {
        _selectedIndex = newIndex;
        _activatedTabs.add(newIndex);
      });
    }
  }

  void _onTabSelected(int index, {bool updateRoute = true, bool recordHistory = true}) {
    if (index < 0 || index >= _tabPaths.length) return;
    final changed = _selectedIndex != index;
    if (changed) {
      if (recordHistory) {
        _tabHistory.add(_selectedIndex);
        if (_tabHistory.length > 25) {
          _tabHistory.removeAt(0);
        }
      }
      setState(() {
        _selectedIndex = index;
        _activatedTabs.add(index);
      });
    }
    if (updateRoute && mounted) {
      _isUpdatingTabInternally = true;
      Router.neglect(context, () {
        context.go(_tabPaths[index]);
      });
      if (changed && recordHistory) {
        ModalBackNavigatorObserver.instance.recordWebTabChange();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _isUpdatingTabInternally = false;
      });
    }
  }

  void _handleShellBack() {
    if (!mounted) return;

    // 0. Dismiss any open BottomSheet, Dialog, or imperative Navigator.push page first
    if (ModalBackNavigatorObserver.instance.dismissTopModal()) {
      return;
    }

    // 1. Pop back through previously visited tabs in history
    while (_tabHistory.isNotEmpty) {
      final previousTab = _tabHistory.removeLast();
      if (previousTab != _selectedIndex &&
          previousTab >= 0 &&
          previousTab < _tabPaths.length) {
        _onTabSelected(previousTab, updateRoute: true, recordHistory: false);
        return;
      }
    }

    // 2. If user is on a tab other than Home (0), return to Home first
    if (_selectedIndex != 0) {
      _onTabSelected(0, updateRoute: true, recordHistory: false);
      return;
    }

    // 3. Already on Home (Overview) tab: stay safely on Home and NEVER exit
    // the app on single or double system back press.
  }

  Future<void> _initOrderAlerts() async {
    try {
      final cachedBefore = BusinessService.cachedProfile;
      final cachedAlreadyOnboarded =
          cachedBefore != null && !QuickBusinessOnboardingSheet.needsQuickSetup(cachedBefore);

      var profile = await BusinessService().getBusinessProfile(
        autoCreate: false,
        forceRefresh: true,
      );

      // Never kick a merchant to /onboarding if the network/auth fetch failed transiently
      if (BusinessService.lastFetchFailed) {
        if (mounted && _checkingOnboarding) {
          setState(() => _checkingOnboarding = false);
        }
        profile ??= cachedBefore;
      } else if (QuickBusinessOnboardingSheet.needsQuickSetup(profile)) {
        // Double-check once if we previously had a completed business in cache
        // (protects against momentary RLS / token race on PWA update reload)
        if (cachedAlreadyOnboarded && profile == null) {
          await Future.delayed(const Duration(milliseconds: 1200));
          profile = await BusinessService().getBusinessProfile(
            autoCreate: false,
            forceRefresh: true,
          );
        }
        if (mounted &&
            !BusinessService.lastFetchFailed &&
            QuickBusinessOnboardingSheet.needsQuickSetup(profile)) {
          context.go('/onboarding', extra: profile);
          return;
        }
      }

      if (mounted && _checkingOnboarding) {
        setState(() => _checkingOnboarding = false);
      }
      final businessId = profile?['id']?.toString();
      if (businessId != null && mounted) {
        // Pre-warm analytics & unread chat badge immediately on app open
        unawaited(AnalyticsService().fetchOverviewStats(forceRefresh: true));
        unawaited(MerchantChatService.refreshUnreadCount(businessId));
        MerchantNotificationService.instance.initialize(
          businessId: businessId,
          onTabSwitch: (index) {
            if (mounted) {
              _onTabSelected(index, updateRoute: true);
            }
          },
        );
      }
    } catch (e) {
      debugPrint('[AppShell] Error initializing order alerts: $e');
      if (mounted && _checkingOnboarding) {
        setState(() => _checkingOnboarding = false);
      }
    }
  }

  @override
  void dispose() {
    ModalBackNavigatorObserver.instance.setRootShellBackHandler(null);
    MerchantNotificationService.instance.dispose();
    super.dispose();
  }

  List<({dynamic icon, String label, int badgeCount})> _getNavItems(
    BuildContext context,
    int unreadChatCount,
  ) =>
      [
        (icon: HugeIcons.strokeRoundedHome01, label: 'nav.overview'.tr(), badgeCount: 0),
        (
          icon: HugeIcons.strokeRoundedChatting01,
          label: 'nav.customers'.tr(),
          badgeCount: unreadChatCount,
        ),
        (icon: HugeIcons.strokeRoundedStore01, label: 'nav.store'.tr(), badgeCount: 0),
        (icon: HugeIcons.strokeRoundedAnalytics01, label: 'nav.analytics'.tr(), badgeCount: 0),
        (icon: HugeIcons.strokeRoundedSettings01, label: 'nav.settings'.tr(), badgeCount: 0),
      ];

  List<String> _getTitles(BuildContext context) => [
    'nav.overview'.tr(),
    'nav.customers'.tr(),
    'nav.store'.tr(),
    'nav.analytics'.tr(),
    'nav.settings'.tr(),
  ];

  List<String> _getSubtitles(BuildContext context) => [
    'nav.tagline_overview'.tr(),
    'nav.tagline_customers'.tr(),
    'nav.tagline_store'.tr(),
    'nav.tagline_analytics'.tr(),
    'nav.tagline_settings'.tr(),
  ];

  Widget _buildTab(int index) {
    if (!_activatedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    switch (index) {
      case 0:
        return const HomeDashboard();
      case 1:
        return const CustomersHubPage();
      case 2:
        return const StoreHubPage();
      case 3:
        return const AnalyticsPage();
      case 4:
        return const SettingsPage();
      default:
        return const HomeDashboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingOnboarding) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Color(0xFF2196F3),
          ),
        ),
      );
    }

    final titles = _getTitles(context);
    final subtitles = _getSubtitles(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleShellBack();
      },
      child: ValueListenableBuilder<int>(
        valueListenable: MerchantChatService.totalUnreadNotifier,
        builder: (context, unreadCount, _) {
          final navItems = _getNavItems(context, unreadCount);
          return DashboardScaffold(
            selectedIndex: _selectedIndex,
            onNavTap: (i) => _onTabSelected(i),
            onNotificationTap: () => switchToCustomersTab(CustomersHubTab.chat),
            pageTitle: titles[_selectedIndex],
            pageSubtitle: subtitles[_selectedIndex],
            navItems: navItems,
            child: IndexedStack(
              index: _selectedIndex,
              children: List.generate(5, (index) => _buildTab(index)),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Converts a Stream into a Listenable for GoRouter reactive re-evaluation
// ---------------------------------------------------------------------------
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.asBroadcastStream().listen(
      (dynamic _) => notifyListeners(),
    );
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------
final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  observers: [ModalBackNavigatorObserver.instance],
  initialLocation: '/',
  refreshListenable: GoRouterRefreshStream(Supabase.instance.client.auth.onAuthStateChange),
  redirect: (context, state) {
    final user = Supabase.instance.client.auth.currentUser;
    final isGoingToAuth =
        state.uri.path == '/login' || 
        state.uri.path == '/signup' || 
        state.uri.path == '/reset-password' || 
        state.uri.path == '/unauthorized';

    // Password recovery: benarkan akses ke /reset-password tanpa redirect ke /home atau /login
    if (state.uri.path == '/reset-password') {
      return null;
    }

    // Not logged in — send to login (unless already going there)
    if (user == null) {
      return isGoingToAuth ? null : '/login';
    }

    // Jika akaun mempunyai 2FA aktif tetapi sesi masih AAL1, kekalkan di /login untuk pengesahan TOTP
    final aal = Supabase.instance.client.auth.mfa.getAuthenticatorAssuranceLevel();
    final needsMfa = aal.nextLevel == AuthenticatorAssuranceLevels.aal2 &&
        aal.currentLevel != AuthenticatorAssuranceLevels.aal2;
    if (needsMfa) {
      return state.uri.path == '/login' ? null : '/login';
    }

    // Logged in (AAL2 jika 2FA aktif) and going to auth screen — redirect to home
    if (state.uri.path == '/login' || state.uri.path == '/signup') {
      return '/';
    }

    return null;
  },
  routes: [
    GoRoute(
      path: '/',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(),
      ),
    ),
    GoRoute(
      path: '/home',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 0),
      ),
    ),
    GoRoute(
      path: '/customers-hub',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 1),
      ),
    ),
    GoRoute(
      path: '/orders',
      pageBuilder: (context, state) {
        StoreHubPage.requestMode(StoreHubMode.orders);
        return const NoTransitionPage(
          key: ValueKey('app-shell'),
          child: _AppShell(initialTab: 2),
        );
      },
    ),
    GoRoute(
      path: '/pos',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 2),
      ),
    ),
    GoRoute(
      path: '/store',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 2),
      ),
    ),
    GoRoute(
      path: '/analytics',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 3),
      ),
    ),
    GoRoute(
      path: '/analytics/revenue',
      builder: (context, state) => AnalyticsRevenueDetailPage(
        initialPeriod: AnalyticsPeriod.fromQuery(state.uri.queryParameters['period']),
      ),
    ),
    GoRoute(
      path: '/analytics/transactions',
      builder: (context, state) => AnalyticsTransactionsDetailPage(
        initialPeriod: AnalyticsPeriod.fromQuery(state.uri.queryParameters['period']),
        initialFilter: state.uri.queryParameters['filter'] ?? 'all',
      ),
    ),
    GoRoute(
      path: '/analytics/products',
      builder: (context, state) => AnalyticsProductsDetailPage(
        initialPeriod: AnalyticsPeriod.fromQuery(state.uri.queryParameters['period']),
        initialTab: state.uri.queryParameters['tab'] ?? 'products',
      ),
    ),
    GoRoute(
      path: '/analytics/channels',
      builder: (context, state) => AnalyticsChannelsDetailPage(
        initialPeriod: AnalyticsPeriod.fromQuery(state.uri.queryParameters['period']),
      ),
    ),
    GoRoute(
      path: '/settings',
      pageBuilder: (context, state) => const NoTransitionPage(
        key: ValueKey('app-shell'),
        child: _AppShell(initialTab: 4),
      ),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginPage(),
    ),
    GoRoute(
      path: '/signup',
      builder: (context, state) => const SignupPage(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => QuickBusinessOnboardingSheet(
        profile: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/reset-password',
      builder: (context, state) => const ResetPasswordPage(),
    ),
    GoRoute(
      path: '/unauthorized',
      builder: (context, state) => const _UnauthorizedScreen(),
    ),
    GoRoute(
      path: '/business-profile',
      builder: (context, state) => const BusinessProfilePage(),
    ),
    GoRoute(
      path: '/business-type',
      builder: (context, state) => BusinessTypePage(
        initialSelectedId: state.uri.queryParameters['current'],
      ),
    ),
    GoRoute(
      path: '/product-catalogue',
      builder: (context, state) => const ProductCataloguePage(),
    ),
    GoRoute(
      path: '/courts-management',
      builder: (context, state) => const CourtsManagementPage(),
    ),
    GoRoute(
      path: '/stay-rooms-management',
      builder: (context, state) => const StayRoomsManagementPage(),
    ),
    GoRoute(
      path: '/services-management',
      builder: (context, state) => const ServicesManagementPage(),
    ),
    GoRoute(
      path: '/staff-management',
      builder: (context, state) => const StaffManagementPage(),
    ),
    GoRoute(
      path: '/appointments',
      builder: (context, state) => const AppointmentsPage(),
    ),
    GoRoute(
      path: '/customer-reviews',
      builder: (context, state) => const CustomerReviewsPage(),
    ),
    GoRoute(
      path: '/promotions',
      builder: (context, state) => const PromotionsPage(),
    ),
    GoRoute(
      path: '/inventory',
      builder: (context, state) => const InventoryPage(),
    ),
    GoRoute(
      path: '/operating-hours',
      builder: (context, state) => const OperatingHoursPage(),
    ),
    GoRoute(
      path: '/shipping-settings',
      builder: (context, state) => const ShippingSettingsPage(),
    ),
    GoRoute(
      path: '/customers',
      builder: (context, state) => const CustomerInsightsPage(),
    ),
    GoRoute(
      path: '/payouts',
      builder: (context, state) => const PayoutsPage(),
    ),
    GoRoute(
      path: '/qr-generator',
      builder: (context, state) => const QrGeneratorPage(),
    ),
    GoRoute(
      path: '/receipt-settings',
      builder: (context, state) => const ReceiptSettingsPage(),
    ),
    GoRoute(
      path: '/cash-drawer',
      builder: (context, state) => const CashDrawerPage(),
    ),
    GoRoute(
      path: '/merchant-inbox',
      builder: (context, state) {
        final extra = state.extra is Map ? state.extra as Map : null;
        return MerchantInboxPage(
          initialConversationId: extra?['conversationId']?.toString(),
          initialCustomerId: extra?['customerId']?.toString(),
          initialContextType: extra?['contextType']?.toString(),
          initialContextId: extra?['contextId']?.toString(),
        );
      },
    ),
    GoRoute(
      path: '/kds',
      builder: (context, state) => const KdsPage(),
    ),
    GoRoute(
      path: '/subscription-plans',
      builder: (context, state) => const SubscriptionPlansPage(),
    ),
    GoRoute(
      path: '/queue',
      builder: (context, state) => const QueuePage(),
    ),
    GoRoute(
      path: '/queue/tv',
      builder: (context, state) => const QueueTvDisplayPage(),
    ),
    GoRoute(
      path: '/payroll',
      builder: (context, state) => const PayrollManagementPage(),
    ),
    GoRoute(
      path: '/loyalty',
      builder: (context, state) => const LoyaltyStampsPage(),
    ),
    GoRoute(
      path: '/mfa-setup',
      builder: (context, state) => const MfaSetupPage(),
    ),
    GoRoute(
      path: '/audit-logs',
      builder: (context, state) => const AuditLogsPage(),
    ),
    GoRoute(
      path: '/feed-studio',
      builder: (context, state) => const FeedManagementPage(),
    ),
    GoRoute(
      path: '/integrations',
      builder: (context, state) => const IntegrationsPage(),
    ),
    GoRoute(
      path: '/help-center',
      builder: (context, state) {
        final tabParam = state.uri.queryParameters['tab'];
        final initialTab = tabParam == 'report'
            ? 1
            : (tabParam == 'tickets' ? 2 : 0);
        return MerchantHelpCenterPage(initialTab: initialTab);
      },
    ),
  ],
);
