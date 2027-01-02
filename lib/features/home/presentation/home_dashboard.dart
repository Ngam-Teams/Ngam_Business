import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/merchant_notification_service.dart';
import '../../../core/services/ngam_teams_service.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/stat_card.dart';
import '../../analytics/data/analytics_service.dart';
import '../../customers/presentation/customers_hub_page.dart';
import '../../inbox/data/merchant_chat_service.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_capabilities.dart';
import '../../settings/models/store_readiness.dart';
import '../../store/presentation/store_hub_page.dart';
import 'widgets/store_readiness_card.dart';

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({super.key});

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> with WidgetsBindingObserver {
  final AnalyticsService _analytics = AnalyticsService();
  final BusinessService _businessService = BusinessService();

  Map<String, dynamic>? _businessProfile;
  StoreReadinessReport? _readinessReport;
  bool _loadingBusiness = true;
  bool _showNotificationPrompt = false;
  int _todayBookingsCount = 0;
  int _pendingBookingsCount = 0;
  bool _loadingBookingKpis = false;
  Map<String, dynamic>? _overviewData;
  bool _loadingOverview = true;
  int _overviewSeq = 0;
  int _bookingKpiSeq = 0;
  String? _lastLoadedBusinessId;
  Timer? _autoRefreshTimer;

  BusinessCapabilities get _caps => BusinessCapabilities.fromProfile(
        _businessProfile ?? BusinessService.cachedProfile,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _businessProfile = BusinessService.cachedProfile;
    _loadingBusiness = _businessProfile == null;
    _lastLoadedBusinessId = _businessProfile?['id']?.toString();
    _overviewData =
        AnalyticsService.getCachedOverviewStatsForBusiness(_lastLoadedBusinessId);
    _loadingOverview = _overviewData == null;
    if (_lastLoadedBusinessId != null && _lastLoadedBusinessId!.isNotEmpty) {
      AnalyticsService.ensureRealtimeSync(_lastLoadedBusinessId);
      if (_caps.isBookingCore) {
        _loadBookingKpis(_lastLoadedBusinessId!);
      }
    }
    _loadOverviewStats(forceRefresh: true);

    BusinessService.profileNotifier.addListener(_onProfileUpdated);
    AnalyticsService.liveUpdateNotifier.addListener(_onLiveDataChanged);
    _loadBusinessProfile();
    _checkWebNotificationPermission();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        _loadOverviewStats(forceRefresh: true);
        final bizId = _lastLoadedBusinessId;
        if (bizId != null && bizId.isNotEmpty && _caps.isBookingCore) {
          _loadBookingKpis(bizId);
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) {
          AppUpdateService.checkOnStartup(context);
        }
      });
    });
  }

  void _onLiveDataChanged() {
    if (!mounted) return;
    _loadOverviewStats(forceRefresh: true);
    final bizId = _lastLoadedBusinessId;
    if (bizId != null && bizId.isNotEmpty && _caps.isBookingCore) {
      _loadBookingKpis(bizId);
    }
  }

  Future<void> _loadOverviewStats({bool forceRefresh = false}) async {
    final reqSeq = ++_overviewSeq;
    final expectedBizId = _lastLoadedBusinessId;
    if (mounted && _overviewData == null && !_loadingOverview) {
      setState(() => _loadingOverview = true);
    }
    try {
      final data = await _analytics.fetchOverviewStats(
        forceRefresh: forceRefresh,
      );
      if (!mounted || reqSeq != _overviewSeq) return;
      if (expectedBizId != null &&
          _lastLoadedBusinessId != null &&
          expectedBizId != _lastLoadedBusinessId) {
        return;
      }
      setState(() {
        _overviewData = data;
        _loadingOverview = false;
      });
    } catch (e) {
      debugPrint('[HomeDashboard] Load overview stats failed: $e');
      if (!mounted || reqSeq != _overviewSeq) return;
      setState(() => _loadingOverview = false);
    }
  }

  Future<void> _checkWebNotificationPermission() async {
    if (!kIsWeb) return;
    try {
      final supported = await MerchantNotificationService.instance.isSupported();
      if (!supported) return;
      final perm = await MerchantNotificationService.instance.getPermissionStatus();
      if (mounted && perm == 'default') {
        setState(() => _showNotificationPrompt = true);
      }
    } catch (_) {}
  }

  Future<void> _enableWebNotifications() async {
    try {
      final result = await MerchantNotificationService.instance.requestPermission();
      if (!mounted) return;
      setState(() => _showNotificationPrompt = false);
      if (result == 'granted') {
        SoundService.instance.playOrderChime();
        showGlassToast(
          context,
          'dashboard.notif_enabled_toast'.tr(),
          color: const Color(0xFF10B981),
        );
      } else if (result == 'denied') {
        showGlassToast(
          context,
          'dashboard.notif_denied_toast'.tr(),
          isError: true,
        );
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadBusinessProfile();
      AnalyticsService.ensureRealtimeSync(_lastLoadedBusinessId);
      _loadOverviewStats(forceRefresh: true);
      final bizId = _lastLoadedBusinessId;
      if (bizId != null && bizId.isNotEmpty && _caps.isBookingCore) {
        _loadBookingKpis(bizId);
      }
    }
  }

  void _onProfileUpdated() {
    if (mounted) {
      final updatedProfile = BusinessService.profileNotifier.value;
      final newId = updatedProfile?['id']?.toString();
      final bool idChanged = newId != null && newId != _lastLoadedBusinessId;

      setState(() {
        _businessProfile = updatedProfile;
        if (_businessProfile != null) {
          _loadingBusiness = false;
        }
        if (idChanged) {
          _todayBookingsCount = 0;
          _pendingBookingsCount = 0;
          _lastLoadedBusinessId = newId;
          _overviewData =
              AnalyticsService.getCachedOverviewStatsForBusiness(newId);
          _loadingOverview = _overviewData == null;
        }
      });
      if (idChanged) {
        _loadOverviewStats(forceRefresh: true);
      }
      if (newId != null && newId.isNotEmpty) {
        AnalyticsService.ensureRealtimeSync(newId);
        if (updatedProfile != null) {
          _refreshReadiness(updatedProfile);
          if (BusinessCapabilities.fromProfile(updatedProfile).isBookingCore) {
            _loadBookingKpis(newId);
          }
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoRefreshTimer?.cancel();
    BusinessService.profileNotifier.removeListener(_onProfileUpdated);
    AnalyticsService.liveUpdateNotifier.removeListener(_onLiveDataChanged);
    super.dispose();
  }

  Future<void> _refreshReadiness(Map<String, dynamic> profile) async {
    try {
      final report = await _businessService.evaluateStoreReadiness(profile);
      if (mounted) {
        setState(() => _readinessReport = report);
      }
    } catch (e) {
      debugPrint('[HomeDashboard] evaluateStoreReadiness failed: $e');
    }
  }

  Future<void> _loadBookingKpis(String businessId) async {
    final reqSeq = ++_bookingKpiSeq;
    if (mounted && !_loadingBookingKpis) {
      setState(() => _loadingBookingKpis = true);
    }
    try {
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final startOfDay = DateTime(now.year, now.month, now.day);

      final rows = await Supabase.instance.client
          .from('bookings')
          .select('id, status, booking_date, created_at, booking_metadata')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(150);

      int todayCount = 0;
      int pendingCount = 0;
      for (final raw in (rows as List)) {
        if (raw is! Map) continue;
        final rawSt = (raw['status'] ?? 'pending').toString().toLowerCase().trim();
        final meta = raw['booking_metadata'] is Map
            ? raw['booking_metadata'] as Map
            : const {};
        final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();

        // Hide abandoned unpaid checkout holds
        if (rawSt == 'holding' && paySt != 'paid') continue;
        if (paySt == 'pending' && rawSt != 'holding') continue;

        final effectiveSt = (rawSt == 'holding' && paySt == 'paid') ? 'pending' : rawSt;
        final isCancelledOrRefunded = effectiveSt == 'cancelled' ||
            effectiveSt == 'rejected' ||
            effectiveSt == 'no_show' ||
            effectiveSt == 'refunded' ||
            effectiveSt == 'refund_pending' ||
            paySt == 'refunded' ||
            paySt == 'refund_pending';
        if (isCancelledOrRefunded) continue;

        final bDate = (raw['booking_date'] ?? '').toString().trim();
        final checkIn = (meta['check_in_date'] ?? '').toString().trim();
        final createdDt =
            DateTime.tryParse((raw['created_at'] ?? '').toString())?.toLocal();
        final isScheduledToday =
            bDate.startsWith(todayStr) || checkIn.startsWith(todayStr);
        final isCreatedToday =
            createdDt != null && !createdDt.isBefore(startOfDay);
        if (isScheduledToday || isCreatedToday) {
          todayCount++;
        }

        if (effectiveSt == 'pending') {
          pendingCount++;
        }
      }

      if (!mounted || reqSeq != _bookingKpiSeq || _lastLoadedBusinessId != businessId) {
        return;
      }
      setState(() {
        _todayBookingsCount = todayCount;
        _pendingBookingsCount = pendingCount;
        _loadingBookingKpis = false;
      });
    } catch (e) {
      debugPrint('[HomeDashboard] Load booking KPIs failed: $e');
      if (mounted && reqSeq == _bookingKpiSeq) {
        setState(() => _loadingBookingKpis = false);
      }
    }
  }

  Future<void> _loadBusinessProfile({bool forceRefresh = false}) async {
    final profile = await _businessService.getBusinessProfile(forceRefresh: forceRefresh);
    if (mounted) {
      final newId = profile?['id']?.toString();
      final bool idChanged = newId != null && newId != _lastLoadedBusinessId;

      setState(() {
        _businessProfile = profile;
        _loadingBusiness = false;
        if (idChanged) {
          _todayBookingsCount = 0;
          _pendingBookingsCount = 0;
          _lastLoadedBusinessId = newId;
          _overviewData =
              AnalyticsService.getCachedOverviewStatsForBusiness(newId);
          _loadingOverview = _overviewData == null;
        }
      });
      if (idChanged) {
        _loadOverviewStats(forceRefresh: true);
      }
      if (newId != null && newId.isNotEmpty && profile != null) {
        AnalyticsService.ensureRealtimeSync(newId);
        MerchantChatService.refreshUnreadCount(newId);
        _refreshReadiness(profile);
        if (BusinessCapabilities.fromProfile(profile).isBookingCore) {
          _loadBookingKpis(newId);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final caps = _caps;
    final data = _overviewData ??
        AnalyticsService.getCachedOverviewStatsForBusiness(_lastLoadedBusinessId);
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

    final double todayRev = (data?['todayRevenue'] as num?)?.toDouble() ?? 0.0;
    final int todayOrders = (data?['todayOrders'] as num?)?.toInt() ?? 0;
    final int pendingOrders = (data?['pendingOrders'] as num?)?.toInt() ?? 0;
    final double monthlyRev = (data?['monthlyRevenue'] as num?)?.toDouble() ?? 0.0;

    final loading = _loadingOverview && data == null;

    final todayRevSpark = (data?['todayRevenueSparkline'] as List?)
        ?.map((e) => (e as num).toDouble())
        .toList();
        final todayOrdSpark = (data?['todayOrdersSparkline'] as List?)
            ?.map((e) => (e as num).toDouble())
            .toList();
        final pendingOrdSpark = (data?['pendingOrdersSparkline'] as List?)
            ?.map((e) => (e as num).toDouble())
            .toList();
        final monthlyRevSpark = (data?['monthlyRevenueSparkline'] as List?)
            ?.map((e) => (e as num).toDouble())
            .toList();

        final bool isBookingCore = caps.isBookingCore;
        final int kpi2Count = isBookingCore ? _todayBookingsCount : todayOrders;
        final int kpi3Count = isBookingCore ? _pendingBookingsCount : pendingOrders;
        final bool kpiBookingLoading =
            isBookingCore ? (loading && _loadingBookingKpis) : loading;

        final cards = [
          StatCard(
            label: 'dashboard.today_revenue'.tr(),
            value: fmt.format(todayRev),
            isLoading: loading,
            subtitle: 'dashboard.stat_today'.tr(),
            icon: HugeIcons.strokeRoundedMoney01,
            accentColor: const Color(0xFF42A5F5),
            sparklineData: todayRevSpark,
            onTap: () => switchAppShellTab(3),
          ),
          StatCard(
            label: isBookingCore
                ? 'dashboard.today_bookings'.tr()
                : 'dashboard.today_orders'.tr(),
            value: kpi2Count.toString(),
            isLoading: kpiBookingLoading,
            subtitle: kpi2Count > 0
                ? (isBookingCore
                    ? 'dashboard.stat_bookings_count'.tr(args: [kpi2Count.toString()])
                    : 'dashboard.stat_orders_count'.tr(args: [kpi2Count.toString()]))
                : 'dashboard.stat_active'.tr(),
            icon: isBookingCore
                ? HugeIcons.strokeRoundedCalendar03
                : HugeIcons.strokeRoundedShoppingCart02,
            accentColor: const Color(0xFF44CF6C),
            sparklineData: todayOrdSpark,
            onTap: () => switchToStoreMode(
              isBookingCore ? StoreHubMode.booking : StoreHubMode.orders,
            ),
          ),
          StatCard(
            label: isBookingCore
                ? 'dashboard.pending_bookings'.tr()
                : 'dashboard.pending_orders'.tr(),
            value: kpi3Count.toString(),
            isLoading: kpiBookingLoading,
            subtitle: kpi3Count > 0
                ? 'dashboard.stat_action_needed'.tr(args: [kpi3Count.toString()])
                : 'dashboard.stat_cleared'.tr(),
            badgeColor: kpi3Count > 0 ? const Color(0xFFF9C80E) : const Color(0xFF44CF6C),
            icon: HugeIcons.strokeRoundedTime02,
            accentColor: const Color(0xFFF9C80E),
            sparklineData: pendingOrdSpark,
            onTap: () => switchToStoreMode(
              isBookingCore ? StoreHubMode.booking : StoreHubMode.orders,
            ),
          ),
          StatCard(
            label: 'dashboard.monthly_revenue'.tr(),
            value: fmt.format(monthlyRev),
            isLoading: loading,
            subtitle: 'dashboard.stat_this_month'.tr(),
            icon: HugeIcons.strokeRoundedChartIncrease,
            accentColor: const Color(0xFFAB47BC),
            sparklineData: monthlyRevSpark,
            onTap: () => switchAppShellTab(3),
          ),
        ];

        final hasLocation = _businessProfile?['latitude'] != null && _businessProfile?['longitude'] != null;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;

            // In PORTRAIT mode (orientation == portrait or tall window height > width with width < 960),
            // ALWAYS use the portrait layout (2x2 cards, vertical scroll) so tablets in portrait never get squashed.
            final orientation = MediaQuery.orientationOf(context);
            final isPortrait = orientation == Orientation.portrait || (height > width && width < 960);
            final isLandscape = !isPortrait && (orientation == Orientation.landscape || width > height);

            final hasName = (_businessProfile?['business_name'] ?? '').toString().trim().isNotEmpty;
            final hasAddress = (_businessProfile?['address_line'] ?? '').toString().trim().isNotEmpty;
            final hasPhone = (_businessProfile?['business_phone'] ?? '').toString().trim().isNotEmpty;
            final showBanner = !_loadingBusiness &&
                (!hasLocation || !hasName || !hasAddress || !hasPhone);

            final showReadinessCard = !_loadingBusiness &&
                _businessProfile != null &&
                _readinessReport != null &&
                !_readinessReport!.isPublished;

            // In landscape or wide screens: ALWAYS keep Recent Activity & Quick Actions SIDE-BY-SIDE!
            final hasTopBanners = _showNotificationPrompt || showReadinessCard || showBanner;
            if (isLandscape) {
              // Only lock into full-viewport non-scrolling layout when vertical space is genuinely comfortable
              if (height >= (hasTopBanners ? 700 : 560)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showNotificationPrompt) _buildNotificationOptInBanner(context),
                    if (showReadinessCard)
                      StoreReadinessCard(
                        profile: _businessProfile!,
                        report: _readinessReport!,
                        compactDefault: true,
                        onRefreshNeeded: () => _loadBusinessProfile(forceRefresh: true),
                      )
                    else if (showBanner)
                      _buildProfileIncompleteBanner(context),
                    _buildStatCards(cards, width, isLandscape: true),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: width < 900 ? 5 : 2,
                            child: _buildRecentActivity(isDesktop: true, liveRaw: data?['recentActivities'] as List?),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: width < 900 ? 7 : 3,
                            child: _buildQuickActions(context, isDesktop: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }

              // Ultra-short landscape screen (< 360px height)
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 40),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showNotificationPrompt) _buildNotificationOptInBanner(context),
                    if (showReadinessCard)
                      StoreReadinessCard(
                        profile: _businessProfile!,
                        report: _readinessReport!,
                        onRefreshNeeded: () => _loadBusinessProfile(forceRefresh: true),
                      )
                    else if (showBanner)
                      _buildProfileIncompleteBanner(context),
                    _buildStatCards(cards, width, isLandscape: true),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 380,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: width < 900 ? 5 : 2,
                            child: _buildRecentActivity(isDesktop: true, liveRaw: data?['recentActivities'] as List?),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: width < 900 ? 7 : 3,
                            child: _buildQuickActions(context, isDesktop: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            // Mobile portrait layout (vertical phone) with Pull-to-Refresh
            return RefreshIndicator(
              onRefresh: () async {
                final bizId = _lastLoadedBusinessId;
                await Future.wait([
                  _loadOverviewStats(forceRefresh: true),
                  _loadBusinessProfile(forceRefresh: true),
                  if (bizId != null && bizId.isNotEmpty && caps.isBookingCore)
                    _loadBookingKpis(bizId),
                ]);
              },
              color: const Color(0xFF2196F3),
              backgroundColor: NgamSurfaceTokens.cardBg(
                Theme.of(context).brightness == Brightness.dark,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 100),
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showNotificationPrompt) _buildNotificationOptInBanner(context),
                    if (showReadinessCard)
                      StoreReadinessCard(
                        profile: _businessProfile!,
                        report: _readinessReport!,
                        onRefreshNeeded: () => _loadBusinessProfile(forceRefresh: true),
                      )
                    else if (showBanner)
                      _buildProfileIncompleteBanner(context),
                    _buildStatCards(cards, width, isLandscape: false),
                    const SizedBox(height: 16),
                    if ((data?['recentActivities'] as List?)?.isNotEmpty == true) ...[
                      _buildRecentActivity(
                        isDesktop: false,
                        liveRaw: data?['recentActivities'] as List?,
                      ),
                      const SizedBox(height: 16),
                      _buildQuickActions(context, isDesktop: false),
                    ] else ...[
                      _buildQuickActions(context, isDesktop: false),
                      const SizedBox(height: 16),
                      _buildRecentActivity(
                        isDesktop: false,
                        liveRaw: data?['recentActivities'] as List?,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
  }

  Widget _buildNotificationOptInBanner(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = const Color(0xFF2196F3);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? Colors.white70 : const Color(0xFF475569);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? accent.withValues(alpha: 0.14)
            : accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedNotification02,
                color: accent,
                size: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'dashboard.notif_banner_title'.tr(),
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'dashboard.notif_banner_sub'.tr(),
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: _enableWebNotifications,
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'dashboard.notif_banner_btn'.tr(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _showNotificationPrompt = false),
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedCancel01,
              color: textSecondary,
              size: 16,
            ),
            padding: const EdgeInsets.only(left: 4),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileIncompleteBanner(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amber = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFFF9C80E).withValues(alpha: 0.12)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: amber.withValues(alpha: isDark ? 0.35 : 0.30),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final isNarrow = c.maxWidth < 450;
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: amber.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedStore01,
                        color: amber,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'dashboard.location_banner_title'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'dashboard.location_banner_sub'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      await context.push('/business-profile');
                      _loadBusinessProfile();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                    child: Text(
                      'dashboard.location_banner_btn'.tr(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: amber.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedStore01,
                  color: amber,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'dashboard.location_banner_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'dashboard.location_banner_sub'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: () async {
                  await context.push('/business-profile');
                  _loadBusinessProfile();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                child: Text(
                  'dashboard.location_banner_btn'.tr(),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatCards(List<Widget> cards, double width, {bool isLandscape = false}) {
    // Only place 4 cards in 1 row if it is TRUE landscape and width is wide enough (>= 720px)
    final bool useFourColumns = isLandscape && width >= 720;

    if (useFourColumns) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 12),
          Expanded(child: cards[1]),
          const SizedBox(width: 12),
          Expanded(child: cards[2]),
          const SizedBox(width: 12),
          Expanded(child: cards[3]),
        ],
      );
    } else {
      return Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 12),
              Expanded(child: cards[1]),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 12),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      );
    }
  }

  String _formatRelativeTime(String isoString, BuildContext context) {
    final dt = DateTime.tryParse(isoString)?.toLocal();
    if (dt == null) return 'dashboard.just_now'.tr();
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'dashboard.just_now'.tr();
    if (diff.inMinutes < 60) return 'dashboard.time_min_ago'.tr(args: [diff.inMinutes.toString()]);
    if (diff.inHours < 24) return 'dashboard.time_hour_ago'.tr(args: [diff.inHours.toString()]);
    return 'dashboard.time_day_ago'.tr(args: [diff.inDays.toString()]);
  }

  String _formatActivityEvent(Map<String, dynamic> map) {
    final isBooking = map['type'] == 'booking';
    final st = (map['status'] ?? 'pending').toString().toLowerCase();

    if (isBooking) {
      final rawSvc = (map['service_name'] ?? '').toString().trim();
      final rawCust = (map['customer_name'] ?? '').toString().trim();
      final svc = rawSvc.isNotEmpty ? rawSvc : 'dashboard.act_default_service'.tr();
      final cust = rawCust.isNotEmpty ? rawCust : 'dashboard.act_default_customer'.tr();
      final stLabel = switch (st) {
        'completed' => 'dashboard.act_status_completed'.tr(),
        'confirmed' => 'dashboard.act_status_confirmed'.tr(),
        'cancelled' => 'dashboard.act_status_cancelled'.tr(),
        _ => 'dashboard.act_status_pending'.tr(),
      };
      return 'dashboard.act_booking_event'.tr(args: [svc, cust, stLabel]);
    }

    final refCode = (map['ref_code'] ?? '').toString().trim();
    final amt = (map['amount'] ?? '').toString().trim();
    if (refCode.isNotEmpty) {
      final stLabel = switch (st) {
        'completed' => 'dashboard.act_status_completed'.tr(),
        'ready' => 'dashboard.act_status_ready'.tr(),
        'preparing' || 'in_progress' => 'dashboard.act_status_preparing'.tr(),
        'cancelled' => 'dashboard.act_status_cancelled'.tr(),
        _ => 'dashboard.act_status_received'.tr(),
      };
      return 'dashboard.act_order_event'.tr(args: [refCode, stLabel, amt.isNotEmpty ? amt : '0.00']);
    }

    return (map['event'] ?? '').toString();
  }

  Widget _buildRecentActivity({bool isDesktop = false, List<dynamic>? liveRaw}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final liveGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final List<({Color color, String event, dynamic icon, String time, VoidCallback? onTap})> displayActivities;
    if (liveRaw != null && liveRaw.isNotEmpty) {
      displayActivities = liveRaw.take(isDesktop ? 5 : 3).map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        final isBooking = map['type'] == 'booking';
        final st = (map['status'] ?? '').toString();
        final Color c = st == 'completed'
            ? const Color(0xFF44CF6C)
            : st == 'cancelled'
                ? const Color(0xFFEF4444)
                : isBooking
                    ? const Color(0xFF8B5CF6)
                    : const Color(0xFF42A5F5);
        final dynamic ic = isBooking
            ? HugeIcons.strokeRoundedCalendar01
            : HugeIcons.strokeRoundedShoppingCart02;
        return (
          time: _formatRelativeTime((map['created_at'] ?? '').toString(), context),
          event: _formatActivityEvent(map),
          icon: ic,
          color: c,
          onTap: isBooking
              ? () => switchToStoreMode(StoreHubMode.booking)
              : () => switchToStoreMode(StoreHubMode.orders),
        );
      }).toList();
    } else {
      displayActivities = const [];
    }

    return _buildPanel(
      title: 'dashboard.recent_activity'.tr(),
      icon: HugeIcons.strokeRoundedActivity01,
      expand: isDesktop,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: liveGreen.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: liveGreen.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: liveGreen,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              'dashboard.live_feed'.tr(),
              style: TextStyle(
                color: liveGreen,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      child: displayActivities.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedClock01,
                      size: 36,
                      color: NgamSurfaceTokens.textMuted(isDark),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'dashboard.no_activity'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : isDesktop
              ? Scrollbar(
                  thumbVisibility: true,
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    physics: const BouncingScrollPhysics(),
                    itemCount: displayActivities.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) => _buildActivityItem(displayActivities[i]),
                  ),
                )
              : Column(
                  children: displayActivities
                      .map(
                        (act) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildActivityItem(act),
                        ),
                      )
                      .toList(),
                ),
    );
  }

  Widget _buildActivityItem(({Color color, String event, dynamic icon, String time, VoidCallback? onTap}) act) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effColor = NgamSurfaceTokens.readableAccent(act.color, isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: act.onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: effColor.withValues(alpha: isDark ? 0.15 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: HugeIcon(
                  icon: act.icon,
                  color: effColor,
                  size: 16,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      act.event,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      act.time,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (act.onTap != null)
                HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  size: 12,
                  color: NgamSurfaceTokens.textMuted(isDark),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions(BuildContext context, {bool isDesktop = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final caps = _caps;
    final profile = _businessProfile ?? BusinessService.cachedProfile;
    final settings = profile?['settings'];
    final op = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;

    bool explicitWalkIn = false;
    bool explicitPos = false;
    bool explicitKds = false;
    bool explicitOrdersTab = false;
    if (op != null) {
      if (op['service_modes'] is List) {
        final modes = (op['service_modes'] as List)
            .map((e) => e.toString().toLowerCase())
            .toList();
        explicitWalkIn = modes.contains('walkin');
      } else if (op['enable_walkin'] == true) {
        explicitWalkIn = true;
      }
      explicitPos = op['enable_pos'] == true;
      explicitKds = op['enable_kds'] == true;
      explicitOrdersTab = op['enable_orders_tab'] == true;
    }

    final primaryCatalogAction = caps.isPetHotel
        ? (
            label: 'dashboard.qa_pet_cabins'.tr(),
            icon: HugeIcons.strokeRoundedHome01,
            color: const Color(0xFF8B5CF6),
            onTap: () => context.push('/stay-rooms-management'),
          )
        : caps.isStayOrPetHotel
            ? (
                label: caps.isWholeUnitStay
                    ? 'dashboard.qa_stay_units'.tr()
                    : 'dashboard.qa_stay_rooms'.tr(),
                icon: caps.isWholeUnitStay
                    ? HugeIcons.strokeRoundedHome01
                    : HugeIcons.strokeRoundedHotel01,
                color: const Color(0xFF8B5CF6),
                onTap: () => context.push('/stay-rooms-management'),
              )
            : caps.isSportsCourts
                ? (
                    label: 'dashboard.qa_courts'.tr(),
                    icon: HugeIcons.strokeRoundedFootballPitch,
                    color: const Color(0xFF10B981),
                    onTap: () => context.push('/courts-management'),
                  )
                : caps.isAppointmentService
                    ? (
                        label: 'dashboard.qa_services'.tr(),
                        icon: HugeIcons.strokeRoundedSparkles,
                        color: const Color(0xFF44CF6C),
                        onTap: () => context.push('/services-management'),
                      )
                    : (
                        label: caps.isFnb
                            ? 'dashboard.qa_menu'.tr()
                            : 'dashboard.qa_products'.tr(),
                        icon: HugeIcons.strokeRoundedPackageDelivered,
                        color: const Color(0xFFF9C80E),
                        onTap: () => context.push('/product-catalogue'),
                      );

    final showSecondaryProducts = caps.isAppointmentService ||
        ((caps.isStayOrPetHotel || caps.isSportsCourts) &&
            (explicitOrdersTab || explicitPos));

    final actions = <({String label, dynamic icon, Color color, VoidCallback onTap})>[
      primaryCatalogAction,
      (
        label: 'dashboard.qa_bookings'.tr(),
        icon: HugeIcons.strokeRoundedCalendar01,
        color: const Color(0xFF42A5F5),
        onTap: () => context.push('/appointments'),
      ),
      if (showSecondaryProducts)
        (
          label: 'dashboard.qa_products'.tr(),
          icon: HugeIcons.strokeRoundedPackageDelivered,
          color: const Color(0xFFF9C80E),
          onTap: () => context.push('/product-catalogue'),
        ),
      if (caps.showQueueQuickAction || explicitWalkIn)
        (
          label: 'dashboard.qa_smart_queue'.tr(),
          icon: HugeIcons.strokeRoundedTv01,
          color: const Color(0xFF6C5CE7),
          onTap: () => context.push('/queue'),
        ),
      if (caps.showKdsQuickAction || explicitKds)
        (
          label: 'dashboard.qa_kds'.tr(),
          icon: HugeIcons.strokeRoundedTask01,
          color: const Color(0xFFF9C80E),
          onTap: () => context.push('/kds'),
        ),
      if (caps.showCashDrawerQuickAction || explicitPos)
        (
          label: 'dashboard.qa_cash_drawer'.tr(),
          icon: HugeIcons.strokeRoundedMoney01,
          color: const Color(0xFF26C6DA),
          onTap: () => context.push('/cash-drawer'),
        ),
      if (caps.showReceiptPrinterQuickAction || explicitPos)
        (
          label: 'dashboard.qa_receipts'.tr(),
          icon: HugeIcons.strokeRoundedPrinter,
          color: const Color(0xFFEC4899),
          onTap: () => context.push('/receipt-settings'),
        ),
      (
        label: 'dashboard.qa_hours'.tr(),
        icon: HugeIcons.strokeRoundedTime02,
        color: const Color(0xFF26C6DA),
        onTap: () => context.push('/operating-hours'),
      ),
      (
        label: 'dashboard.qa_store_profile'.tr(),
        icon: HugeIcons.strokeRoundedStore01,
        color: const Color(0xFF42A5F5),
        onTap: () async {
          await context.push('/business-profile');
          _loadBusinessProfile();
        },
      ),
      (
        label: 'dashboard.qa_inbox'.tr(),
        icon: HugeIcons.strokeRoundedChatting01,
        color: const Color(0xFF42A5F5),
        onTap: () => switchToCustomersTab(CustomersHubTab.chat),
      ),
      (
        label: 'dashboard.qa_customers'.tr(),
        icon: HugeIcons.strokeRoundedUserGroup,
        color: const Color(0xFFAB47BC),
        onTap: () => context.push('/customers'),
      ),
      (
        label: 'dashboard.qa_reviews'.tr(),
        icon: HugeIcons.strokeRoundedStar,
        color: const Color(0xFFFFA726),
        onTap: () => context.push('/customer-reviews'),
      ),
      (
        label: 'dashboard.qa_promotions'.tr(),
        icon: HugeIcons.strokeRoundedDiscountTag02,
        color: const Color(0xFF44CF6C),
        onTap: () => context.push('/promotions'),
      ),
      (
        label: 'dashboard.qa_loyalty'.tr(),
        icon: HugeIcons.strokeRoundedAward01,
        color: const Color(0xFFF59E0B),
        onTap: () => context.push('/loyalty'),
      ),
      (
        label: 'dashboard.qa_feed_studio'.tr(),
        icon: HugeIcons.strokeRoundedVideo01,
        color: const Color(0xFFEC4899),
        onTap: () => context.push('/feed-studio'),
      ),
      (
        label: 'dashboard.qa_qr_standee'.tr(),
        icon: HugeIcons.strokeRoundedQrCode,
        color: const Color(0xFF6C5CE7),
        onTap: () => context.push('/qr-generator'),
      ),
      (
        label: 'dashboard.qa_whatsapp'.tr(),
        icon: HugeIcons.strokeRoundedWhatsapp,
        color: const Color(0xFF25D366),
        onTap: () => _openWhatsAppMarketing(context),
      ),
      (
        label: 'dashboard.qa_payouts'.tr(),
        icon: HugeIcons.strokeRoundedMoneySend02,
        color: const Color(0xFF10B981),
        onTap: () => context.push('/payouts'),
      ),
      (
        label: 'dashboard.qa_payroll'.tr(),
        icon: HugeIcons.strokeRoundedCoins01,
        color: const Color(0xFF10B981),
        onTap: () => context.push('/payroll'),
      ),
      (
        label: 'dashboard.qa_teams'.tr(),
        icon: HugeIcons.strokeRoundedUserGroup,
        color: const Color(0xFFE5B9FF),
        onTap: () => NgamTeamsService.showTeamsHubModal(
          context,
          businessName:
              (_businessProfile?['business_name'] ?? BusinessService.cachedProfile?['business_name'])
                  as String?,
        ),
      ),
      (
        label: 'dashboard.qa_audit_logs'.tr(),
        icon: HugeIcons.strokeRoundedClock01,
        color: const Color(0xFF38BDF8),
        onTap: () => context.push('/audit-logs'),
      ),
      (
        label: 'dashboard.qa_integrations'.tr(),
        icon: HugeIcons.strokeRoundedGlobe02,
        color: const Color(0xFFA78BFA),
        onTap: () => context.push('/integrations'),
      ),
      (
        label: 'dashboard.qa_help_center'.tr(),
        icon: HugeIcons.strokeRoundedShield01,
        color: const Color(0xFF818CF8),
        onTap: () async {
          final text = Uri.encodeComponent('dashboard.support_wa_message'.tr());
          final uri = Uri.parse('https://wa.me/601115892468?text=$text');
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } else if (context.mounted) {
            showGlassToast(context, 'orders.cannot_open_whatsapp'.tr(), isError: true);
          }
        },
      ),
    ];

    return _buildPanel(
      title: 'dashboard.quick_actions'.tr(),
      icon: HugeIcons.strokeRoundedZap,
      expand: isDesktop,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.subtleFill(isDark),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Text(
          'dashboard.tools_count'.tr(args: [actions.length.toString()]),
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final availableWidth = constraints.maxWidth;

          // Desktop: 6 columns; Narrow / Mobile: 3 columns or Tablet: 4 columns
          final isDesktopGrid = isDesktop && availableWidth >= 440;
          final crossAxisCount = isDesktopGrid ? 6 : (availableWidth < 420 ? 3 : 4);
          final rowCount = (actions.length / crossAxisCount).ceil();

          const crossAxisSpacing = 8.0;
          const mainAxisSpacing = 8.0;
          const minCardHeight = 86.0;

          double cardHeight = 102.0;
          ScrollPhysics physics = const NeverScrollableScrollPhysics();

          if (isDesktop && availableHeight.isFinite && availableHeight > 0) {
            final totalVerticalSpacing = (rowCount - 1) * mainAxisSpacing;
            final dynamicHeight = (availableHeight - totalVerticalSpacing) / rowCount;

            if (dynamicHeight >= minCardHeight) {
              cardHeight = dynamicHeight;
              physics = const NeverScrollableScrollPhysics();
            } else {
              cardHeight = minCardHeight;
              physics = const BouncingScrollPhysics();
            }
          }

          final bool canScroll = isDesktop && (physics is! NeverScrollableScrollPhysics);

          final grid = GridView.builder(
            padding: EdgeInsets.zero,
            physics: isDesktop ? physics : const NeverScrollableScrollPhysics(),
            shrinkWrap: !isDesktop,
            itemCount: actions.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: mainAxisSpacing,
              crossAxisSpacing: crossAxisSpacing,
              mainAxisExtent: cardHeight,
            ),
            itemBuilder: (context, i) {
              final a = actions[i];
              return _QuickActionButton(
                label: a.label,
                icon: a.icon,
                color: a.color,
                onTap: a.onTap,
                cardHeight: cardHeight,
              );
            },
          );

          if (canScroll) {
            return Scrollbar(
              thumbVisibility: true,
              child: grid,
            );
          }
          return grid;
        },
      ),
    );
  }

  Widget _buildPanel({
    required String title,
    required dynamic icon,
    required Widget child,
    Widget? trailing,
    bool expand = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: expand ? double.infinity : null,
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(
        isDark: isDark,
        radius: 22.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: HugeIcon(
                  icon: icon,
                  color: const Color(0xFF42A5F5),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (trailing != null) ...[
                const Spacer(),
                trailing,
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (expand)
            Expanded(child: child)
          else
            child,
        ],
      ),
    );
  }

  void _openWhatsAppMarketing(BuildContext context) {
    final profile = _businessProfile ?? BusinessService.cachedProfile;
    final rawName =
        (profile?['business_name'] ?? profile?['name'] ?? profile?['title'] ?? '')
            .toString()
            .trim();
    final storeName = rawName.isNotEmpty ? rawName : 'dashboard.default_store_name'.tr();
    final handle = (profile?['business_handle'] as String?)?.trim() ?? '';
    final storeLink = AppEnvUrls.storeUrl(handle: handle);
    final templateCategory = _caps.whatsappTemplateCategory;

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _WhatsAppBroadcastSheet(
        storeName: storeName,
        storeLink: storeLink,
        templateCategory: templateCategory,
      ),
    );
  }
}

class _QuickActionButton extends StatefulWidget {
  final String label;
  final dynamic icon;
  final Color color;
  final VoidCallback onTap;
  final double cardHeight;

  const _QuickActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    required this.cardHeight,
  });

  @override
  State<_QuickActionButton> createState() => _QuickActionButtonState();
}

class _QuickActionButtonState extends State<_QuickActionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effColor = NgamSurfaceTokens.readableAccent(widget.color, isDark);
    final isSpacious = widget.cardHeight >= 92;
    final iconBoxSize = isSpacious ? 36.0 : 32.0;
    final iconSize = isSpacious ? 19.0 : 17.0;
    final fontSize = isSpacious ? 11.0 : 10.5;
    final baseTileColor = isDark
        ? Colors.white.withValues(alpha: _isHovered ? 0.08 : 0.04)
        : (_isHovered ? const Color(0xFFE5E5EA) : const Color(0xFFF8FAFC));

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: baseTileColor,
              border: Border.all(
                color: _isHovered
                    ? effColor.withValues(alpha: 0.45)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.black.withValues(alpha: 0.06)),
                width: 1,
              ),
              boxShadow: _isHovered
                  ? [
                      BoxShadow(
                        color: effColor.withValues(alpha: 0.10),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: iconBoxSize,
                  height: iconBoxSize,
                  decoration: BoxDecoration(
                    color: effColor.withValues(alpha: isDark ? 0.16 : 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: HugeIcon(
                    icon: widget.icon,
                    color: effColor,
                    size: iconSize,
                    strokeWidth: 2.1,
                  ),
                ),
                SizedBox(height: isSpacious ? 8 : 6),
                SizedBox(
                  height: isSpacious ? 28 : 24,
                  child: Center(
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.92)
                            : const Color(0xFF0F172A),
                        fontSize: fontSize,
                        fontWeight: FontWeight.w700,
                        height: 1.22,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WhatsAppBroadcastSheet extends StatefulWidget {
  final String storeName;
  final String storeLink;
  final String templateCategory;

  const _WhatsAppBroadcastSheet({
    required this.storeName,
    required this.storeLink,
    required this.templateCategory,
  });

  @override
  State<_WhatsAppBroadcastSheet> createState() => _WhatsAppBroadcastSheetState();
}

class _WhatsAppBroadcastSheetState extends State<_WhatsAppBroadcastSheet> {
  late final List<({String chipLabel, String body})> _templates;
  int _selectedIdx = 0;
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    final args = [widget.storeName, widget.storeLink];
    switch (widget.templateCategory) {
      case 'stay':
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_stay_promo'.tr(),
            body: 'dashboard.wa_tpl_stay_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_stay_avail'.tr(),
            body: 'dashboard.wa_tpl_stay_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_stay_loyalty'.tr(),
            body: 'dashboard.wa_tpl_stay_3'.tr(args: args),
          ),
        ];
        break;
      case 'pet_hotel':
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_pet_promo'.tr(),
            body: 'dashboard.wa_tpl_pet_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_pet_avail'.tr(),
            body: 'dashboard.wa_tpl_pet_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_pet_loyalty'.tr(),
            body: 'dashboard.wa_tpl_pet_3'.tr(args: args),
          ),
        ];
        break;
      case 'sports':
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_sports_promo'.tr(),
            body: 'dashboard.wa_tpl_sports_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_sports_slots'.tr(),
            body: 'dashboard.wa_tpl_sports_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_sports_loyalty'.tr(),
            body: 'dashboard.wa_tpl_sports_3'.tr(args: args),
          ),
        ];
        break;
      case 'services':
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_services_promo'.tr(),
            body: 'dashboard.wa_tpl_services_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_services_slots'.tr(),
            body: 'dashboard.wa_tpl_services_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_services_loyalty'.tr(),
            body: 'dashboard.wa_tpl_services_3'.tr(args: args),
          ),
        ];
        break;
      case 'retail':
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_retail_promo'.tr(),
            body: 'dashboard.wa_tpl_retail_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_retail_new'.tr(),
            body: 'dashboard.wa_tpl_retail_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_retail_loyalty'.tr(),
            body: 'dashboard.wa_tpl_retail_3'.tr(args: args),
          ),
        ];
        break;
      default:
        _templates = [
          (
            chipLabel: 'dashboard.wa_chip_fnb_promo'.tr(),
            body: 'dashboard.wa_tpl_fnb_1'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_fnb_new'.tr(),
            body: 'dashboard.wa_tpl_fnb_2'.tr(args: args),
          ),
          (
            chipLabel: 'dashboard.wa_chip_fnb_loyalty'.tr(),
            body: 'dashboard.wa_tpl_fnb_3'.tr(args: args),
          ),
        ];
        break;
    }
    _textCtrl = TextEditingController(text: _templates[0].body);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Widget _buildChip(String label, int idx, bool isDark) {
    final isSel = _selectedIdx == idx;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedIdx = idx;
          _textCtrl.text = _templates[idx].body;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSel
              ? const Color(0xFF25D366).withValues(alpha: isDark ? 0.22 : 0.14)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? const Color(0xFF25D366) : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSel
                ? (isDark ? const Color(0xFF25D366) : const Color(0xFF15803D))
                : NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 12,
            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF25D366).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const HugeIcon(
                  icon: HugeIcons.strokeRoundedWhatsapp,
                  color: Color(0xFF25D366),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'dashboard.quick_broadcast'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'dashboard.quick_broadcast_desc'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'dashboard.wa_pick_template'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(
              _templates.length,
              (i) => _buildChip(_templates[i].chipLabel, i, isDark),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _textCtrl,
            maxLines: 4,
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 13,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: NgamSurfaceTokens.subCardBg(isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF25D366)),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                    side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, size: 18),
                  label: Text('dashboard.copy_text'.tr()),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _textCtrl.text));
                    Navigator.pop(context);
                    showGlassToast(context, 'dashboard.text_copied'.tr(), color: const Color(0xFF25D366));
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedWhatsapp, color: Colors.white, size: 18),
                  label: Text('dashboard.open_whatsapp'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    final text = Uri.encodeComponent(_textCtrl.text);
                    final url = Uri.parse('https://wa.me/?text=$text');
                    if (await canLaunchUrl(url)) {
                      await launchUrl(url, mode: LaunchMode.externalApplication);
                    }
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}