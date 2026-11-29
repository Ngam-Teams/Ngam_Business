import 'package:easy_localization/easy_localization.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../widgets/glass_toast.dart';
import '../../../widgets/stat_card.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../analytics/data/analytics_service.dart';
import '../../orders/data/orders_service.dart';
import '../../settings/data/business_service.dart';
import '../../inbox/data/merchant_chat_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/ngam_teams_service.dart';

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({super.key});

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> with WidgetsBindingObserver {
  final AnalyticsService _analytics = AnalyticsService();
  final BusinessService _businessService = BusinessService();

  Map<String, dynamic>? _businessProfile;
  bool _loadingBusiness = true;
  late Future<Map<String, dynamic>> _overviewFuture;
  String? _lastLoadedBusinessId;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _businessProfile = BusinessService.cachedProfile;
    _loadingBusiness = _businessProfile == null;
    _lastLoadedBusinessId = _businessProfile?['id']?.toString();
    _overviewFuture = _analytics.fetchOverviewStats(forceRefresh: true);

    BusinessService.profileNotifier.addListener(_onProfileUpdated);
    _loadBusinessProfile();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        setState(() {
          _overviewFuture = _analytics.fetchOverviewStats(forceRefresh: true);
        });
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadBusinessProfile();
      setState(() {
        _overviewFuture = _analytics.fetchOverviewStats(forceRefresh: true);
      });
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
          _lastLoadedBusinessId = newId;
          _overviewFuture = _analytics.fetchOverviewStats(forceRefresh: true);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoRefreshTimer?.cancel();
    BusinessService.profileNotifier.removeListener(_onProfileUpdated);
    super.dispose();
  }

  Future<void> _loadBusinessProfile() async {
    final profile = await _businessService.getBusinessProfile();
    if (mounted) {
      final newId = profile?['id']?.toString();
      final bool idChanged = newId != null && newId != _lastLoadedBusinessId;

      setState(() {
        _businessProfile = profile;
        _loadingBusiness = false;
        if (idChanged) {
          _lastLoadedBusinessId = newId;
          _overviewFuture = _analytics.fetchOverviewStats(forceRefresh: true);
        }
      });
      if (newId != null && newId.isNotEmpty) {
        MerchantChatService.refreshUnreadCount(newId);
      }
    }
  }



  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _overviewFuture,
      builder: (context, snapshot) {
        final data = snapshot.data ?? AnalyticsService.cachedOverviewStats;
        final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

        final double todayRev = (data?['todayRevenue'] as num?)?.toDouble() ?? 0.0;
        final int todayOrders = (data?['todayOrders'] as num?)?.toInt() ?? 0;
        final int pendingOrders = (data?['pendingOrders'] as num?)?.toInt() ?? 0;
        final double monthlyRev = (data?['monthlyRevenue'] as num?)?.toDouble() ?? 0.0;

        final loading = (snapshot.connectionState == ConnectionState.waiting) && data == null;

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
            label: 'dashboard.today_orders'.tr(),
            value: todayOrders.toString(),
            isLoading: loading,
            subtitle: todayOrders > 0
                ? 'dashboard.stat_orders_count'.tr(args: [todayOrders.toString()])
                : 'dashboard.stat_active'.tr(),
            icon: HugeIcons.strokeRoundedShoppingCart02,
            accentColor: const Color(0xFF44CF6C),
            sparklineData: todayOrdSpark,
            onTap: () => switchAppShellTab(1),
          ),
          StatCard(
            label: 'dashboard.pending_orders'.tr(),
            value: pendingOrders.toString(),
            isLoading: loading,
            subtitle: pendingOrders > 0
                ? 'dashboard.stat_action_needed'.tr(args: [pendingOrders.toString()])
                : 'dashboard.stat_cleared'.tr(),
            badgeColor: pendingOrders > 0 ? const Color(0xFFF9C80E) : const Color(0xFF44CF6C),
            icon: HugeIcons.strokeRoundedTime02,
            accentColor: const Color(0xFFF9C80E),
            sparklineData: pendingOrdSpark,
            onTap: () => switchAppShellTab(1),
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

            final showBanner = !_loadingBusiness &&
                (!hasLocation || (_businessProfile?['address_line'] ?? '').isEmpty);

            // In landscape or wide screens: ALWAYS keep Recent Activity & Quick Actions SIDE-BY-SIDE!
            if (isLandscape) {
              // Full-viewport non-scrolling layout when height is sufficient (fills full screen like before)
              if (height >= 480) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showBanner) _buildProfileIncompleteBanner(context),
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
                    if (showBanner) _buildProfileIncompleteBanner(context),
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
                final f = _analytics.fetchOverviewStats(forceRefresh: true);
                setState(() {
                  _overviewFuture = f;
                });
                await f;
              },
              color: const Color(0xFF42A5F5),
              backgroundColor: const Color(0xFF141424),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 100),
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showBanner) _buildProfileIncompleteBanner(context),
                    _buildStatCards(cards, width, isLandscape: false),
                    const SizedBox(height: 16),
                    _buildQueueHeroCard(context),
                    const SizedBox(height: 16),
                    _buildRecentActivity(isDesktop: false, liveRaw: data?['recentActivities'] as List?),
                    const SizedBox(height: 16),
                    _buildQuickActions(context, isDesktop: false),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  
  Widget _buildQueueHeroCard(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF6366F1).withValues(alpha: 0.35),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withValues(alpha: 0.15),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/queue'),
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedTicket01,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Giliran Walk-In (Smart Queue)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(radius: 3, backgroundColor: Color(0xFF10B981)),
                                    SizedBox(width: 4),
                                    Text(
                                      'LIVE',
                                      style: TextStyle(
                                        color: Color(0xFF10B981),
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Keluarkan tiket pelanggan, panggil giliran & paparan TV kedai',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.65),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowRight01,
                      color: Colors.white54,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => context.push('/queue'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF6366F1),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedUserGroup,
                          color: Colors.white,
                          size: 16,
                        ),
                        label: const Text(
                          'Papan Giliran',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.push('/queue/tv'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedTv01,
                          color: Colors.white70,
                          size: 16,
                        ),
                        label: const Text(
                          'Paparan TV',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileIncompleteBanner(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFF9C80E).withValues(alpha: 0.15),
            Colors.white.withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFF9C80E).withValues(alpha: 0.4),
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
                        color: const Color(0xFFF9C80E).withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedLocation01,
                        color: Color(0xFFF9C80E),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'dashboard.location_banner_title'.tr(),
                        style: const TextStyle(
                          color: Colors.white,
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
                  style: const TextStyle(
                    color: Colors.white70,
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
                      backgroundColor: const Color(0xFFF9C80E),
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                    child: const Text(
                      'Add Details',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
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
                  color: const Color(0xFFF9C80E).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const HugeIcon(
                  icon: HugeIcons.strokeRoundedLocation01,
                  color: Color(0xFFF9C80E),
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'dashboard.location_banner_sub'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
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
                  backgroundColor: const Color(0xFFF9C80E),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                child: const Text(
                  'Add Details',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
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
    final List<({Color color, String event, dynamic icon, String time, VoidCallback? onTap})> displayActivities;
    if (liveRaw != null && liveRaw.isNotEmpty) {
      displayActivities = liveRaw.map((item) {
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
              ? () => context.push('/appointments')
              : () => switchAppShellTab(1),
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
          color: const Color(0xFF44CF6C).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFF44CF6C).withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF44CF6C),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              'dashboard.live_feed'.tr(),
              style: const TextStyle(
                color: Color(0xFF44CF6C),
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
                    const Icon(Icons.history_rounded, size: 36, color: Colors.white24),
                    const SizedBox(height: 8),
                    Text(
                      'dashboard.no_activity'.tr(),
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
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
                  color: act.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: HugeIcon(
                  icon: act.icon,
                  color: act.color,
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
                      style: const TextStyle(
                        color: Colors.white,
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
                        color: Colors.white.withValues(alpha: 0.35),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (act.onTap != null)
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 12,
                  color: Colors.white.withValues(alpha: 0.25),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions(BuildContext context, {bool isDesktop = false}) {
    final actions = [
      (
        label: 'Smart Queue\n& TV Display',
        icon: HugeIcons.strokeRoundedTv01,
        color: const Color(0xFF6C5CE7),
        onTap: () => context.push('/queue'),
      ),
      (
        label: 'Payroll &\nKomisen Staf',
        icon: HugeIcons.strokeRoundedCoins01,
        color: const Color(0xFF10B981),
        onTap: () => context.push('/payroll'),
      ),
      (
        label: 'Kad Cop Digital\nLoyalty',
        icon: HugeIcons.strokeRoundedAward01,
        color: const Color(0xFFF59E0B),
        onTap: () => context.push('/loyalty'),
      ),
      (
        label: 'Bookings &\nSlots',
        icon: HugeIcons.strokeRoundedCalendar01,
        color: const Color(0xFF42A5F5),
        onTap: () => context.push('/appointments'),
      ),
      (
        label: 'products_stock.tile_label'.tr(),
        icon: HugeIcons.strokeRoundedPackageDelivered,
        color: const Color(0xFFF9C80E),
        onTap: () => context.push('/product-catalogue'),
      ),
      (
        label: 'Feed & Post\nStudio',
        icon: HugeIcons.strokeRoundedVideo01,
        color: const Color(0xFFEC4899),
        onTap: () => context.push('/feed-studio'),
      ),
      (
        label: 'Promotions &\nVouchers',
        icon: HugeIcons.strokeRoundedDiscountTag02,
        color: const Color(0xFF44CF6C),
        onTap: () => context.push('/promotions'),
      ),
      (
        label: 'Customer\nReviews',
        icon: HugeIcons.strokeRoundedStar,
        color: const Color(0xFFFFA726),
        onTap: () => context.push('/customer-reviews'),
      ),
      (
        label: 'Hours &\nRush Mode',
        icon: HugeIcons.strokeRoundedTime02,
        color: const Color(0xFF26C6DA),
        onTap: () => context.push('/operating-hours'),
      ),
      (
        label: 'Customer VIPs\n& Insights',
        icon: HugeIcons.strokeRoundedUserGroup,
        color: const Color(0xFFAB47BC),
        onTap: () => context.push('/customers'),
      ),
      (
        label: 'services_hub.tile_label'.tr(),
        icon: HugeIcons.strokeRoundedSparkles,
        color: const Color(0xFF44CF6C),
        onTap: () => context.push('/services-management'),
      ),
      (
        label: 'Business Details\n& Map Pin',
        icon: HugeIcons.strokeRoundedStore01,
        color: const Color(0xFF42A5F5),
        onTap: () async {
          await context.push('/business-profile');
          _loadBusinessProfile();
        },
      ),
      (
        label: 'Payouts &\nSettlement',
        icon: HugeIcons.strokeRoundedMoneySend02,
        color: const Color(0xFF10B981),
        onTap: () => context.push('/payouts'),
      ),
      (
        label: 'Live Order\nBoard',
        icon: HugeIcons.strokeRoundedTv01,
        color: const Color(0xFFF9C80E),
        onTap: () => context.push('/kds'),
      ),
      (
        label: 'Customer Inbox\n& Chat',
        icon: HugeIcons.strokeRoundedChatting01,
        color: const Color(0xFF42A5F5),
        onTap: () => context.push('/merchant-inbox'),
      ),
      (
        label: 'QR & Standee\nGenerator',
        icon: HugeIcons.strokeRoundedQrCode,
        color: const Color(0xFF6C5CE7),
        onTap: () => context.push('/qr-generator'),
      ),
      (
        label: 'Cash Drawer\n& Z-Report',
        icon: HugeIcons.strokeRoundedMoney01,
        color: const Color(0xFF26C6DA),
        onTap: () => context.push('/cash-drawer'),
      ),
      (
        label: 'Receipts &\nPrinter',
        icon: HugeIcons.strokeRoundedPrinter,
        color: const Color(0xFFEC4899),
        onTap: () => context.push('/receipt-settings'),
      ),
      (
        label: 'Ngam Teams\n& Pasukan',
        icon: HugeIcons.strokeRoundedUserGroup,
        color: const Color(0xFFE5B9FF),
        onTap: () => NgamTeamsService.showTeamsHubModal(
          context,
          businessName: (_businessProfile?['business_name'] ?? BusinessService.cachedProfile?['business_name']) as String?,
        ),
      ),
      (
        label: 'WhatsApp\nMarketing',
        icon: HugeIcons.strokeRoundedWhatsapp,
        color: const Color(0xFF25D366),
        onTap: () => _openWhatsAppMarketing(context),
      ),
      (
        label: 'Eksport\nLaporan Z',
        icon: HugeIcons.strokeRoundedDownload04,
        color: const Color(0xFFF9C80E),
        onTap: () => _openDailyReportExport(context),
      ),
      (
        label: 'dashboard.action_help_center'.tr(),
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
      (
        label: 'Log Audit\nKeselamatan',
        icon: HugeIcons.strokeRoundedClock01,
        color: const Color(0xFF38BDF8),
        onTap: () => context.push('/audit-logs'),
      ),
      (
        label: 'dashboard.action_integrations'.tr(),
        icon: HugeIcons.strokeRoundedGlobe02,
        color: const Color(0xFFA78BFA),
        onTap: () => context.push('/integrations'),
      ),
    ];

    return _buildPanel(
      title: 'dashboard.quick_actions'.tr(),
      icon: HugeIcons.strokeRoundedZap,
      expand: isDesktop,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          'dashboard.tools_count'.tr(args: [actions.length.toString()]),
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final availableWidth = constraints.maxWidth;

          // Desktop: 6 columns x 4 rows = 24 buttons!
          // Narrow / Mobile: 3 columns (8 rows) or Tablet: 4 columns (6 rows)
          final isDesktopGrid = isDesktop && availableWidth >= 440;
          final crossAxisCount = isDesktopGrid ? 6 : (availableWidth < 420 ? 3 : 4);
          final rowCount = (actions.length / crossAxisCount).ceil();

          const crossAxisSpacing = 8.0;
          const mainAxisSpacing = 8.0;
          const minCardHeight = 74.0;

          double cardHeight = 84.0;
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: expand ? double.infinity : null,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.15),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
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
                    style: const TextStyle(
                      color: Colors.white,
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
        ),
      ),
    );
  }

  Widget _buildTemplateChip(String label, int index, int selectedIdx, VoidCallback onTap) {
    final isSel = index == selectedIdx;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF25D366).withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isSel ? const Color(0xFF25D366) : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSel ? const Color(0xFF25D366) : Colors.white70,
            fontSize: 11,
            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  void _openWhatsAppMarketing(BuildContext context) {
    final profile = _businessProfile ?? BusinessService.cachedProfile;
    final storeName = (profile?['business_name'] ?? profile?['name'] ?? profile?['title'] ?? 'Kedai Kami').toString().trim();
    final handle = (profile?['business_handle'] as String?)?.trim() ?? '';
    final storeLink = handle.isNotEmpty ? 'https://ngam.dev/@$handle' : 'https://ngam.dev';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141424),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _WhatsAppBroadcastSheet(storeName: storeName, storeLink: storeLink),
    );
  }

  void _openDailyReportExport(BuildContext context) async {
    final profile = _businessProfile ?? BusinessService.cachedProfile;
    final storeName = (profile?['business_name'] ?? profile?['name'] ?? profile?['title'] ?? 'Kedai Kami').toString().trim();
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
    final dateStr = DateFormat('dd MMMM yyyy').format(DateTime.now());

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141424),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return FutureBuilder<List<OrderModel>>(
          future: OrdersService().fetchOrders(),
          builder: (context, snapshot) {
            final orders = snapshot.data ?? [];
            final today = DateTime.now();
            final todayOrders = orders.where((o) =>
                o.createdAt.year == today.year &&
                o.createdAt.month == today.month &&
                o.createdAt.day == today.day).toList();

            final totalRev = todayOrders
                .where((o) => o.status != 'cancelled')
                .fold<double>(0.0, (sum, o) => sum + o.total);
            final completedCount = todayOrders.where((o) => o.status == 'completed').length;
            final pendingCount = todayOrders.where((o) => o.status == 'pending').length;

            return Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9C80E).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const HugeIcon(
                          icon: HugeIcons.strokeRoundedDownload04,
                          color: Color(0xFFF9C80E),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ringkasan Jualan Harian (Z-Reading)',
                              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '$storeName • $dateStr',
                              style: const TextStyle(color: Colors.white54, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Jumlah Jualan Hari Ini', style: TextStyle(color: Colors.white70, fontSize: 13)),
                            Text(fmt.format(totalRev), style: const TextStyle(color: Color(0xFF44CF6C), fontSize: 18, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const Divider(height: 20, color: Colors.white12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Jumlah Pesanan', style: TextStyle(color: Colors.white70, fontSize: 13)),
                            Text('${todayOrders.length} Pesanan', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Selesai / Menunggu', style: TextStyle(color: Colors.white54, fontSize: 12)),
                            Text('$completedCount Selesai • $pendingCount Menunggu', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(Icons.share_rounded, size: 18),
                          label: Text('dashboard.copy_summary'.tr()),
                          onPressed: () {
                            final reportText = '''
📊 RINGKASAN JUALAN (Z-REPORT)
🏪 Kedai: $storeName
📅 Tarikh: $dateStr
💰 Jumlah Jualan: ${fmt.format(totalRev)}
📦 Jumlah Pesanan: ${todayOrders.length}
✅ Selesai: $completedCount
⏳ Menunggu: $pendingCount
— Dijana oleh Ngam Business
''';
                            Clipboard.setData(ClipboardData(text: reportText));
                            Navigator.pop(ctx);
                            showGlassToast(context, 'dashboard.summary_copied'.tr());
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFF9C80E),
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: Text('dashboard.export_csv'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: () async {
                            String sanitizeCsv(dynamic value) {
                              if (value == null) return '';
                              var s = value.toString();
                              if (s.startsWith('=') || s.startsWith('+') || s.startsWith('-') || s.startsWith('@') || s.startsWith('\t') || s.startsWith('\r')) {
                                s = "'$s";
                              }
                              if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
                                s = '"${s.replaceAll('"', '""')}"';
                              }
                              return s;
                            }

                            final buffer = StringBuffer();
                            buffer.writeln('ID_Pesanan,Tarikh,Pelanggan,Jumlah_RM,Status,Sumber');
                            for (final o in todayOrders) {
                              buffer.writeln('${sanitizeCsv(o.id)},${sanitizeCsv(o.createdAt.toIso8601String())},${sanitizeCsv(o.customerName ?? "Pelanggan")},${o.total.toStringAsFixed(2)},${sanitizeCsv(o.status)},${sanitizeCsv(o.source)}');
                            }
                            final safeDate = DateFormat('yyyy-MM-dd').format(today);
                            await saveAndDownloadCsv(
                              csvContent: buffer.toString(),
                              fileName: 'Z_Report_$safeDate.csv',
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              showGlassToast(context, 'dashboard.csv_downloaded'.tr());
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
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
    final isSpacious = widget.cardHeight >= 92;
    final iconBoxSize = isSpacious ? 32.0 : 26.0;
    final iconSize = isSpacious ? 17.0 : 14.0;
    final fontSize = isSpacious ? 11.0 : (widget.cardHeight >= 82 ? 10.5 : 9.5);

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
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: Colors.white.withValues(
                alpha: _isHovered ? 0.08 : 0.04,
              ),
              border: Border.all(
                color: _isHovered
                    ? widget.color.withValues(alpha: 0.45)
                    : Colors.white.withValues(alpha: 0.08),
                width: 1,
              ),
              boxShadow: _isHovered
                  ? [
                      BoxShadow(
                        color: widget.color.withValues(alpha: 0.10),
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
                    color: widget.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(isSpacious ? 9 : 7),
                  ),
                  child: Center(
                    child: widget.icon is IconData
                        ? Icon(
                            widget.icon as IconData,
                            color: widget.color,
                            size: iconSize,
                          )
                        : HugeIcon(
                            icon: widget.icon,
                            color: widget.color,
                            size: iconSize,
                            strokeWidth: 2.1,
                          ),
                  ),
                ),
                SizedBox(height: isSpacious ? 6 : 4),
                Flexible(
                  child: Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      letterSpacing: -0.2,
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

  const _WhatsAppBroadcastSheet({
    required this.storeName,
    required this.storeLink,
  });

  @override
  State<_WhatsAppBroadcastSheet> createState() => _WhatsAppBroadcastSheetState();
}

class _WhatsAppBroadcastSheetState extends State<_WhatsAppBroadcastSheet> {
  late final List<String> _templates;
  int _selectedIdx = 0;
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    _templates = [
      '🎉 Promosi Istimewa Hujung Minggu!\nJom nikmati hidangan lazat di ${widget.storeName} hari ini! Kumpul cop ganjaran digital untuk setiap pembelian.\n\nLihat menu & pesan terus di sini:\n${widget.storeLink}',
      '🔥 Menu Panas & Menarik!\nAda menu istimewa menanti anda di ${widget.storeName} hari ini. Disediakan segar setiap masa!\n\nPesan awal untuk elak beratur:\n${widget.storeLink}',
      '🏷️ Baucar Ganjaran Khas!\nTerima kasih kerana setia bersama ${widget.storeName}. Dapatkan tawaran diskaun menarik untuk pesanan anda!\n\nSemak promosi terkini di sini:\n${widget.storeLink}',
    ];
    _textCtrl = TextEditingController(text: _templates[0]);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Widget _buildChip(String label, int idx) {
    final isSel = _selectedIdx == idx;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedIdx = idx;
          _textCtrl.text = _templates[idx];
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF25D366).withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? const Color(0xFF25D366) : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSel ? const Color(0xFF25D366) : Colors.white70,
            fontSize: 12,
            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'dashboard.quick_broadcast_desc'.tr(),
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Pilih Templat Promosi:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildChip('Promosi', 0),
              const SizedBox(width: 8),
              _buildChip('Menu Baru', 1),
              const SizedBox(width: 8),
              _buildChip('Ganjaran Cop', 2),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _textCtrl,
            maxLines: 4,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF25D366))),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 18),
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
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedWhatsapp, color: Colors.black, size: 18),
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
