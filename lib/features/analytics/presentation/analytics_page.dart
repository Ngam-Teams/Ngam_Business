import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/skeleton_box.dart';
import '../../../widgets/stat_card.dart';
import '../../settings/data/business_service.dart';
import '../data/analytics_service.dart';
import '../models/analytics_models.dart';
import 'widgets/analytics_shared_widgets.dart';

// =============================================================================
// AnalyticsPage — 100% Real-Time Business Intelligence & Owner Command Center
// Combines Orders + Bookings + Inventory + CRM + Reviews + Vouchers
// Every card & panel drills down to its dedicated detail/management page.
// =============================================================================

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key});

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage>
    with WidgetsBindingObserver {
  final AnalyticsService _service = AnalyticsService();
  AnalyticsPeriod _selectedPeriod = AnalyticsPeriod.sevenDays;
  AnalyticsPeriodData? _data;
  bool _isLoading = true;
  int? _selectedBarIndex;
  int _loadSeq = 0;

  String? get _activeBusinessId =>
      BusinessService.cachedProfile?['id']?.toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    AnalyticsService.liveUpdateNotifier.addListener(_onLiveDataChanged);
    AnalyticsService.ensureRealtimeSync(_activeBusinessId);
    _data = AnalyticsService.getCachedPeriodData(
      _selectedPeriod,
      businessId: _activeBusinessId,
    );
    _isLoading = _data == null;
    _loadData(period: _selectedPeriod, forceRefresh: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    AnalyticsService.liveUpdateNotifier.removeListener(_onLiveDataChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AnalyticsService.ensureRealtimeSync(_activeBusinessId);
      _loadData(period: _selectedPeriod, forceRefresh: true);
    }
  }

  void _onProfileChanged() {
    if (!mounted) return;
    final bizId = _activeBusinessId;
    AnalyticsService.ensureRealtimeSync(bizId);
    setState(() {
      _data = AnalyticsService.getCachedPeriodData(
        _selectedPeriod,
        businessId: bizId,
      );
      _isLoading = _data == null;
    });
    _loadData(period: _selectedPeriod, forceRefresh: true);
  }

  void _onLiveDataChanged() {
    if (!mounted) return;
    _loadData(period: _selectedPeriod, forceRefresh: true);
  }

  Future<void> _loadData({
    AnalyticsPeriod? period,
    bool forceRefresh = false,
  }) async {
    final targetPeriod = period ?? _selectedPeriod;
    final reqSeq = ++_loadSeq;
    if (mounted && _data == null) {
      setState(() => _isLoading = true);
    }
    final fresh = await _service.fetchPeriodAnalytics(
      targetPeriod,
      forceRefresh: forceRefresh,
    );
    // Discard stale/out-of-order responses when user switched period or refreshed again.
    if (!mounted || reqSeq != _loadSeq || targetPeriod != _selectedPeriod) {
      return;
    }
    setState(() {
      _data = fresh;
      _isLoading = false;
      _selectedBarIndex = null;
    });
  }

  void _onPeriodChanged(AnalyticsPeriod period) {
    if (period == _selectedPeriod) return;
    setState(() {
      _selectedPeriod = period;
      _selectedBarIndex = null;
      _data = AnalyticsService.getCachedPeriodData(
        period,
        businessId: _activeBusinessId,
      );
      _isLoading = _data == null;
    });
    _loadData(period: period, forceRefresh: true);
  }

  String _periodQuery() => _selectedPeriod.queryValue;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final data = _data ?? AnalyticsPeriodData.empty(_selectedPeriod);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 720;
        final isTablet =
            constraints.maxWidth >= 720 && constraints.maxWidth < 1100;

        return RefreshIndicator(
          onRefresh: () => _loadData(forceRefresh: true),
          color: const Color(0xFF42A5F5),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTopControlsBar(data, isMobile, isDark),
                const SizedBox(height: 20),

                // 1. Primary Clickable KPI Stat Cards (real data + real growth %)
                _buildPrimaryKpiGrid(data, isMobile, isTablet),
                const SizedBox(height: 18),

                // 2. Essential Owner Operations Strip (6 clickable cards)
                _buildOwnerOperationsSection(data, isMobile, isTablet, isDark),
                const SizedBox(height: 20),

                // 3. Revenue Trend Chart + Top Selling Items
                if (isMobile) ...[
                  _buildRevenueChartPanel(data, isDark),
                  const SizedBox(height: 18),
                  _buildTopItemsPanel(data, isDark),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: _buildRevenueChartPanel(data, isDark),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 2,
                        child: _buildTopItemsPanel(data, isDark),
                      ),
                    ],
                  ),
                const SizedBox(height: 20),

                // 4. Real Peak Hours Heatmap + Real Sales Channels & Payment Methods
                if (isMobile) ...[
                  _buildPeakHoursPanel(data, isDark),
                  const SizedBox(height: 18),
                  _buildChannelsAndPaymentsPanel(data, isDark),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildPeakHoursPanel(data, isDark)),
                      const SizedBox(width: 20),
                      Expanded(
                        child: _buildChannelsAndPaymentsPanel(data, isDark),
                      ),
                    ],
                  ),
                const SizedBox(height: 20),

                // 5. Real Data-Driven Smart Business Insights (actionable links!)
                _buildSmartInsightsPanel(data, isDark),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Top Controls Bar: Period Switcher + Refresh + Export Report
  // ---------------------------------------------------------------------------

  Widget _buildTopControlsBar(
    AnalyticsPeriodData data,
    bool isMobile,
    bool isDark,
  ) {
    final periodBar = AnalyticsPeriodSelector(
      selected: _selectedPeriod,
      onChanged: _onPeriodChanged,
      isDark: isDark,
    );

    final exportBtn = ElevatedButton.icon(
      onPressed: () => AnalyticsExportHelper.showExportSheet(context, data),
      icon: const HugeIcon(
        icon: HugeIcons.strokeRoundedDownload04,
        color: Colors.white,
        size: 16,
      ),
      label: Text(
        'analytics.export_short'.tr(),
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF42A5F5),
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: periodBar,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => _loadData(forceRefresh: true),
                tooltip: 'common.refresh'.tr(),
                style: IconButton.styleFrom(
                  backgroundColor: NgamSurfaceTokens.card(isDark),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedRefresh,
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: exportBtn),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        periodBar,
        Row(
          children: [
            IconButton(
              onPressed: () => _loadData(forceRefresh: true),
              tooltip: 'common.refresh'.tr(),
              style: IconButton.styleFrom(
                backgroundColor: NgamSurfaceTokens.card(isDark),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedRefresh,
                color: NgamSurfaceTokens.textPrimary(isDark),
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            exportBtn,
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Primary 4 KPI StatCards (100% Real + Clickable)
  // ---------------------------------------------------------------------------

  Widget _buildPrimaryKpiGrid(
    AnalyticsPeriodData data,
    bool isMobile,
    bool isTablet,
  ) {
    final periodShort = _selectedPeriod.shortLabelKey.tr();
    final revGrowth = data.revenueGrowthPercent;
    final txGrowth = data.transactionsGrowthPercent;
    final aovGrowth = data.aovGrowthPercent;

    final revBadgeColor = revGrowth == null
        ? const Color(0xFF42A5F5)
        : (revGrowth >= 0 ? const Color(0xFF44CF6C) : const Color(0xFFFF6B6B));

    final txBadgeColor = data.totalPendingCount > 0
        ? const Color(0xFFF9C80E)
        : (txGrowth == null
            ? const Color(0xFF42A5F5)
            : (txGrowth >= 0
                ? const Color(0xFF44CF6C)
                : const Color(0xFFFF6B6B)));

    final txBadgeText = data.totalPendingCount > 0
        ? 'analytics.pending_badge'.tr(args: ['${data.totalPendingCount}'])
        : AnalyticsFormatters.growthText(txGrowth);

    final aovBadgeColor = aovGrowth == null
        ? const Color(0xFFF9C80E)
        : (aovGrowth >= 0 ? const Color(0xFF44CF6C) : const Color(0xFFFF6B6B));

    final stockIssues = data.totalStockIssueCount;
    final stockBadgeText = stockIssues > 0
        ? 'analytics.stock_alert_badge'.tr(args: ['$stockIssues'])
        : 'analytics.in_stock'.tr();
    final stockBadgeColor = data.outOfStockCount > 0
        ? const Color(0xFFFF6B6B)
        : (stockIssues > 0
            ? const Color(0xFFF9C80E)
            : const Color(0xFF44CF6C));

    final aovSparkline = List<double>.generate(
      data.revenueSparkline.length,
      (i) {
        final rev = data.revenueSparkline[i];
        final tx = i < data.transactionsSparkline.length
            ? data.transactionsSparkline[i]
            : 0.0;
        return tx > 0 ? rev / tx : 0.0;
      },
    );
    final catalogueSparkline = List<double>.filled(
      4,
      data.activeCatalogueCount.toDouble(),
    );

    final cards = [
      StatCard(
        label: 'analytics.revenue_period'.tr(args: [periodShort]),
        value: _isLoading ? '...' : AnalyticsFormatters.rm(data.totalRevenue),
        subtitle: _isLoading ? null : AnalyticsFormatters.growthText(revGrowth),
        icon: HugeIcons.strokeRoundedMoney01,
        accentColor: const Color(0xFF44CF6C),
        badgeColor: revBadgeColor,
        sparklineData: _isLoading ? null : data.revenueSparkline,
        isLoading: _isLoading,
        onTap: () => context.push('/analytics/revenue?period=${_periodQuery()}'),
      ),
      StatCard(
        label: 'analytics.transactions_period'.tr(args: [periodShort]),
        value: _isLoading ? '...' : '${data.totalTransactions}',
        subtitle: _isLoading ? null : txBadgeText,
        icon: HugeIcons.strokeRoundedShoppingBag01,
        accentColor: const Color(0xFF42A5F5),
        badgeColor: txBadgeColor,
        sparklineData: _isLoading ? null : data.transactionsSparkline,
        isLoading: _isLoading,
        onTap: () =>
            context.push('/analytics/transactions?period=${_periodQuery()}'),
      ),
      StatCard(
        label: 'analytics.average_ticket'.tr(),
        value: _isLoading ? '...' : AnalyticsFormatters.rm(data.avgOrderValue),
        subtitle: _isLoading ? null : AnalyticsFormatters.growthText(aovGrowth),
        icon: HugeIcons.strokeRoundedAnalytics01,
        accentColor: const Color(0xFFF9C80E),
        badgeColor: aovBadgeColor,
        sparklineData: _isLoading ? null : aovSparkline,
        isLoading: _isLoading,
        onTap: () => context.push('/analytics/revenue?period=${_periodQuery()}'),
      ),
      StatCard(
        label: 'analytics.active_catalogue'.tr(),
        value: _isLoading
            ? '...'
            : 'analytics.items_count'.tr(args: ['${data.activeCatalogueCount}']),
        subtitle: _isLoading ? null : stockBadgeText,
        icon: HugeIcons.strokeRoundedPackage,
        accentColor: const Color(0xFFAB47BC),
        badgeColor: stockBadgeColor,
        sparklineData: _isLoading ? null : catalogueSparkline,
        isLoading: _isLoading,
        onTap: () => context.push(
          '/analytics/products?period=${_periodQuery()}&tab=${stockIssues > 0 ? 'stock' : 'products'}',
        ),
      ),
    ];

    if (!isMobile && !isTablet) {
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
    }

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

  // ---------------------------------------------------------------------------
  // 2. Owner Essential Operations Strip (6 clickable business-health cards)
  // ---------------------------------------------------------------------------

  Widget _buildOwnerOperationsSection(
    AnalyticsPeriodData data,
    bool isMobile,
    bool isTablet,
    bool isDark,
  ) {
    final opsCards = [
      _OwnerOpCardData(
        title: 'analytics.op_settlement_title'.tr(),
        value: _isLoading ? '...' : AnalyticsFormatters.rm(data.onlineRevenue),
        subtitle: 'analytics.op_settlement_sub'.tr(
          args: [AnalyticsFormatters.rm(data.cashRevenue)],
        ),
        icon: HugeIcons.strokeRoundedWallet02,
        accent: const Color(0xFF42A5F5),
        onTap: () => context.push('/payouts'),
      ),
      _OwnerOpCardData(
        title: 'analytics.op_bookings_title'.tr(),
        value: _isLoading ? '...' : '${data.upcomingBookingsCount}',
        subtitle: 'analytics.op_bookings_sub'.tr(
          args: [AnalyticsFormatters.rm(data.upcomingBookingsValue)],
        ),
        icon: HugeIcons.strokeRoundedCalendar03,
        accent: const Color(0xFFFF7043),
        onTap: () => context.push('/appointments'),
      ),
      _OwnerOpCardData(
        title: 'analytics.op_customers_title'.tr(),
        value: _isLoading ? '...' : '${data.uniqueCustomersCount}',
        subtitle: 'analytics.op_customers_sub'.tr(
          args: [data.repeatRatePercent.toStringAsFixed(0)],
        ),
        icon: HugeIcons.strokeRoundedUserGroup,
        accent: const Color(0xFF44CF6C),
        onTap: () => context.push('/customers'),
      ),
      _OwnerOpCardData(
        title: 'analytics.op_cancelled_title'.tr(),
        value: _isLoading
            ? '...'
            : AnalyticsFormatters.rm(data.cancelledRefundedValue),
        subtitle: 'analytics.op_cancelled_sub'.tr(
          args: [
            '${data.cancelledRefundedCount}',
            data.cancellationRatePercent.toStringAsFixed(1),
          ],
        ),
        icon: HugeIcons.strokeRoundedCancelCircle,
        accent: const Color(0xFFFF6B6B),
        onTap: () => context.push(
          '/analytics/transactions?period=${_periodQuery()}&filter=cancelled',
        ),
      ),
      _OwnerOpCardData(
        title: 'analytics.op_rating_title'.tr(),
        value: _isLoading
            ? '...'
            : (data.totalReviewsCount > 0
                ? '${data.averageRating.toStringAsFixed(1)} ★'
                : '—'),
        subtitle: data.unrepliedReviewsCount > 0
            ? 'analytics.op_rating_unreplied'.tr(
                args: ['${data.unrepliedReviewsCount}'],
              )
            : 'analytics.op_rating_total'.tr(
                args: ['${data.totalReviewsCount}'],
              ),
        icon: HugeIcons.strokeRoundedStar,
        accent: const Color(0xFFF9C80E),
        onTap: () => context.push('/customer-reviews'),
      ),
      _OwnerOpCardData(
        title: 'analytics.op_vouchers_title'.tr(),
        value: _isLoading
            ? '...'
            : AnalyticsFormatters.rm(data.discountsTotal),
        subtitle: 'analytics.op_vouchers_sub'.tr(
          args: ['${data.activeVouchersCount}'],
        ),
        icon: HugeIcons.strokeRoundedTicket01,
        accent: const Color(0xFFAB47BC),
        onTap: () => context.push('/promotions'),
      ),
    ];

    final cols = isMobile ? 2 : (isTablet ? 3 : 3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            'analytics.owner_essentials_heading'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ),
        GridView.builder(
          padding: EdgeInsets.zero,
          itemCount: opsCards.length,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: isMobile ? 114 : 116,
          ),
          itemBuilder: (context, idx) =>
              _buildOwnerOpCard(opsCards[idx], isDark),
        ),
      ],
    );
  }

  Widget _buildOwnerOpCard(_OwnerOpCardData item, bool isDark) {
    final c = NgamSurfaceTokens.readableAccent(item.accent, isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: NgamSurfaceTokens.cardDecoration(
            isDark: isDark,
            radius: 18,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: HugeIcon(icon: item.icon, color: c, size: 15),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedArrowRight01,
                    color: NgamSurfaceTokens.textMuted(isDark),
                    size: 14,
                  ),
                ],
              ),
              if (_isLoading)
                const SkeletonBox(width: 72, height: 18)
              else
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.value,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: NgamSurfaceTokens.textMuted(isDark),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3A. Real Period Revenue Trend Chart (Orders + Bookings stacked)
  // ---------------------------------------------------------------------------

  Widget _buildRevenueChartPanel(AnalyticsPeriodData data, bool isDark) {
    final series = data.revenueSeries;
    final rawMax = series.fold(
      0.0,
      (m, b) => b.totalRevenue > m ? b.totalRevenue : m,
    );
    final maxVal = rawMax > 0 ? rawMax : 100.0;
    final selBucket = (_selectedBarIndex != null &&
            _selectedBarIndex! >= 0 &&
            _selectedBarIndex! < series.length)
        ? series[_selectedBarIndex!]
        : null;

    return AnalyticsSectionPanel(
      title: 'analytics.revenue_trend_period'.tr(
        args: [_selectedPeriod.labelKey.tr()],
      ),
      subtitle: selBucket != null
          ? '${selBucket.label}: ${AnalyticsFormatters.rm(selBucket.totalRevenue)} (${'analytics.tx_count_short'.tr(args: ['${selBucket.transactionCount}'])})'
          : 'analytics.orders_vs_bookings_sub'.tr(
              args: [
                AnalyticsFormatters.rm(data.ordersNetRevenue),
                AnalyticsFormatters.rm(data.bookingsRevenue),
              ],
            ),
      icon: HugeIcons.strokeRoundedChartColumn,
      accentColor: const Color(0xFF42A5F5),
      isDark: isDark,
      onTapHeader: () =>
          context.push('/analytics/revenue?period=${_periodQuery()}'),
      child: _isLoading
          ? const SkeletonBox(width: double.infinity, height: 170)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 168,
                  child: series.isEmpty
                      ? Center(
                          child: Text(
                            'analytics.no_data_yet'.tr(),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textMuted(isDark),
                            ),
                          ),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(series.length, (i) {
                            final b = series[i];
                            final isSelected = _selectedBarIndex == i;
                            final totalFrac =
                                (b.totalRevenue / maxVal).clamp(0.0, 1.0);
                            final barHeight = b.totalRevenue > 0
                                ? (122 * totalFrac).clamp(6.0, 122.0)
                                : 3.0;
                            final bookingHeight = b.totalRevenue > 0
                                ? barHeight *
                                    (b.bookingsRevenue / b.totalRevenue)
                                : 0.0;
                            final orderHeight =
                                (barHeight - bookingHeight).clamp(0.0, 122.0);

                            return Expanded(
                              child: GestureDetector(
                                onTap: () => setState(
                                  () => _selectedBarIndex =
                                      _selectedBarIndex == i ? null : i,
                                ),
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 2.5),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (isSelected && b.totalRevenue > 0)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 4),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              b.totalRevenue
                                                  .toStringAsFixed(0),
                                              style: TextStyle(
                                                color: NgamSurfaceTokens
                                                    .textPrimary(isDark),
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (bookingHeight > 0.5)
                                              AnimatedContainer(
                                                duration: Duration(
                                                  milliseconds: 320 + i * 30,
                                                ),
                                                height: bookingHeight,
                                                width: double.infinity,
                                                color: isSelected || b.isCurrent
                                                    ? const Color(0xFFFF7043)
                                                    : const Color(0xFFFF7043)
                                                        .withValues(alpha: 0.65),
                                              ),
                                            AnimatedContainer(
                                              duration: Duration(
                                                milliseconds: 320 + i * 30,
                                              ),
                                              height: orderHeight,
                                              width: double.infinity,
                                              color: b.totalRevenue <= 0
                                                  ? NgamSurfaceTokens.subtleFill(
                                                      isDark,
                                                    )
                                                  : (isSelected || b.isCurrent
                                                      ? const Color(0xFF42A5F5)
                                                      : const Color(0xFF42A5F5)
                                                          .withValues(
                                                            alpha: 0.55,
                                                          )),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          b.label,
                                          style: TextStyle(
                                            color: isSelected || b.isCurrent
                                                ? NgamSurfaceTokens.textPrimary(
                                                    isDark,
                                                  )
                                                : NgamSurfaceTokens.textMuted(
                                                    isDark,
                                                  ),
                                            fontSize: 10.5,
                                            fontWeight:
                                                isSelected || b.isCurrent
                                                    ? FontWeight.w800
                                                    : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _legendDot(
                      const Color(0xFF42A5F5),
                      'analytics.orders_revenue_label'.tr(),
                      isDark,
                    ),
                    const SizedBox(width: 16),
                    _legendDot(
                      const Color(0xFFFF7043),
                      'analytics.bookings_revenue_label'.tr(),
                      isDark,
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _legendDot(Color color, String label, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: NgamSurfaceTokens.textMuted(isDark),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 3B. Top Selling Products & Services/Rooms (real RM + qty)
  // ---------------------------------------------------------------------------

  Widget _buildTopItemsPanel(AnalyticsPeriodData data, bool isDark) {
    final combined = [...data.topProducts, ...data.topServices]
      ..sort((a, b) {
        final revCmp = b.revenue.compareTo(a.revenue);
        return revCmp != 0 ? revCmp : b.quantity.compareTo(a.quantity);
      });
    final topFive = combined.take(5).toList();
    final maxRev = topFive.isNotEmpty && topFive.first.revenue > 0
        ? topFive.first.revenue
        : 1.0;

    return AnalyticsSectionPanel(
      title: 'analytics.top_selling_all_title'.tr(),
      subtitle: 'analytics.ranked_by_revenue'.tr(),
      icon: HugeIcons.strokeRoundedAward01,
      accentColor: const Color(0xFF44CF6C),
      isDark: isDark,
      onTapHeader: () =>
          context.push('/analytics/products?period=${_periodQuery()}'),
      child: _isLoading
          ? const SkeletonBox(width: double.infinity, height: 160)
          : topFive.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'analytics.no_data_yet'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                      ),
                    ),
                  ),
                )
              : Column(
                  children: List.generate(topFive.length, (i) {
                    final item = topFive[i];
                    final ratio = (item.revenue / maxRev).clamp(0.0, 1.0);
                    final color = item.isBookingService
                        ? const Color(0xFFFF7043)
                        : const Color(0xFF42A5F5);
                    final c = NgamSurfaceTokens.readableAccent(color, isDark);

                    return InkWell(
                      onTap: () => context.push(
                        '/analytics/products?period=${_periodQuery()}&tab=${item.isBookingService ? 'services' : 'products'}',
                      ),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 13),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: c.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        color: c,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(
                                        isDark,
                                      ),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      AnalyticsFormatters.rm(item.revenue),
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textPrimary(
                                          isDark,
                                        ),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      'analytics.qty_sold_short'.tr(
                                        args: ['${item.quantity}'],
                                      ),
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textMuted(
                                          isDark,
                                        ),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: ratio,
                                backgroundColor: NgamSurfaceTokens.subtleFill(
                                  isDark,
                                ),
                                valueColor: AlwaysStoppedAnimation<Color>(c),
                                minHeight: 5.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4A. Real Hourly Peak Heatmap (ZERO fake numbers)
  // ---------------------------------------------------------------------------

  Widget _buildPeakHoursPanel(AnalyticsPeriodData data, bool isDark) {
    final slots = data.peakHours;
    final maxCount = slots.fold(0, (m, s) => s.count > m ? s.count : m);
    final busiestDayStr = data.busiestWeekday != null
        ? AnalyticsFormatters.weekdayFull(data.busiestWeekday!)
        : null;

    return AnalyticsSectionPanel(
      title: 'analytics.hourly_peak_heatmap'.tr(),
      subtitle: 'analytics.hourly_real_subtitle'.tr(),
      icon: HugeIcons.strokeRoundedClock01,
      accentColor: const Color(0xFFF9C80E),
      isDark: isDark,
      onTapHeader: () =>
          context.push('/analytics/channels?period=${_periodQuery()}'),
      child: _isLoading
          ? const SkeletonBox(width: double.infinity, height: 150)
          : maxCount == 0
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'analytics.no_data_yet'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                      ),
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 118,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: slots.map((slot) {
                          final ratio = maxCount > 0
                              ? (slot.count / maxCount).clamp(0.0, 1.0)
                              : 0.0;
                          final isHot = ratio >= 0.75;
                          final isWarm = ratio >= 0.4 && !isHot;
                          final baseColor = isHot
                              ? const Color(0xFFFF6B6B)
                              : (isWarm
                                  ? const Color(0xFFF9C80E)
                                  : const Color(0xFF42A5F5));
                          final barH = slot.count > 0
                              ? (74 * ratio).clamp(8.0, 74.0)
                              : 4.0;

                          return Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2.5),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (slot.count > 0)
                                    Text(
                                      '${slot.count}',
                                      style: TextStyle(
                                        color: isHot
                                            ? NgamSurfaceTokens.readableAccent(
                                                const Color(0xFFFF6B6B),
                                                isDark,
                                              )
                                            : NgamSurfaceTokens.textMuted(
                                                isDark,
                                              ),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  const SizedBox(height: 4),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 350),
                                    height: barH,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(6),
                                      color: slot.count > 0
                                          ? baseColor.withValues(
                                              alpha: isHot ? 0.92 : 0.65,
                                            )
                                          : NgamSurfaceTokens.subtleFill(isDark),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      slot.label,
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textMuted(
                                          isDark,
                                        ),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9C80E).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFF9C80E).withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedFire,
                            color: NgamSurfaceTokens.readableAccent(
                              const Color(0xFFF9C80E),
                              isDark,
                            ),
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              busiestDayStr != null && data.peakHourLabel != null
                                  ? 'analytics.peak_summary_banner'.tr(
                                      args: [data.peakHourLabel!, busiestDayStr],
                                    )
                                  : 'analytics.peak_hour_only_banner'.tr(
                                      args: [data.peakHourLabel ?? '—'],
                                    ),
                              style: TextStyle(
                                color: NgamSurfaceTokens.readableAccent(
                                  const Color(0xFFF9C80E),
                                  isDark,
                                ),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4B. Real Sales Channels & Payment Methods Distribution (ZERO fake percents)
  // ---------------------------------------------------------------------------

  Widget _buildChannelsAndPaymentsPanel(
    AnalyticsPeriodData data,
    bool isDark,
  ) {
    return AnalyticsSectionPanel(
      title: 'analytics.order_channels_payment'.tr(),
      subtitle: 'analytics.channels_real_subtitle'.tr(),
      icon: HugeIcons.strokeRoundedPieChart,
      accentColor: const Color(0xFFAB47BC),
      isDark: isDark,
      onTapHeader: () =>
          context.push('/analytics/channels?period=${_periodQuery()}'),
      child: _isLoading
          ? const SkeletonBox(width: double.infinity, height: 150)
          : (data.salesChannels.isEmpty && data.paymentMethods.isEmpty)
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'analytics.no_data_yet'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                      ),
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'analytics.sales_channels_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...data.salesChannels
                        .take(4)
                        .map((item) => _buildProgressRow(item, isDark)),
                    const SizedBox(height: 14),
                    Text(
                      'analytics.payment_breakdown'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...data.paymentMethods
                        .take(4)
                        .map((item) => _buildProgressRow(item, isDark)),
                  ],
                ),
    );
  }

  Widget _buildProgressRow(BreakdownItem item, bool isDark) {
    final c = NgamSurfaceTokens.readableAccent(item.color, isDark);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.labelKey.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${AnalyticsFormatters.rm(item.amount)} (${item.percentage.toStringAsFixed(0)}%)',
                style: TextStyle(
                  color: c,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (item.percentage / 100.0).clamp(0.0, 1.0),
              backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
              valueColor: AlwaysStoppedAnimation<Color>(c),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. Real Data-Driven Smart Business Insights (100% live & clickable)
  // ---------------------------------------------------------------------------

  Widget _buildSmartInsightsPanel(AnalyticsPeriodData data, bool isDark) {
    return AnalyticsSectionPanel(
      title: 'analytics.smart_insights_title'.tr(),
      subtitle: 'analytics.smart_insights_subtitle'.tr(),
      icon: HugeIcons.strokeRoundedSparkles,
      accentColor: const Color(0xFF42A5F5),
      isDark: isDark,
      child: _isLoading
          ? const SkeletonBox(width: double.infinity, height: 120)
          : Column(
              children: data.insights.map((ins) {
                final (icon, color) = _insightVisual(ins.severity);
                final c = NgamSurfaceTokens.readableAccent(color, isDark);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => context.push(ins.actionRoute),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subCardBg(isDark),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: NgamSurfaceTokens.border(isDark),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: HugeIcon(icon: icon, color: c, size: 17),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ins.titleKey.tr(args: ins.titleArgs),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(
                                        isDark,
                                      ),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    ins.descKey.tr(args: ins.descArgs),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textSecondary(
                                        isDark,
                                      ),
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        ins.actionLabelKey.tr(),
                                        style: TextStyle(
                                          color: c,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      HugeIcon(
                                        icon: HugeIcons.strokeRoundedArrowRight01,
                                        color: c,
                                        size: 13,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }

  (List<List<dynamic>>, Color) _insightVisual(InsightSeverity severity) {
    switch (severity) {
      case InsightSeverity.positive:
        return (HugeIcons.strokeRoundedChartIncrease, const Color(0xFF44CF6C));
      case InsightSeverity.warning:
        return (HugeIcons.strokeRoundedAlert02, const Color(0xFFF9C80E));
      case InsightSeverity.alert:
        return (HugeIcons.strokeRoundedAlertCircle, const Color(0xFFFF6B6B));
      case InsightSeverity.info:
        return (HugeIcons.strokeRoundedSparkles, const Color(0xFF42A5F5));
    }
  }
}

class _OwnerOpCardData {
  final String title;
  final String value;
  final String subtitle;
  final dynamic icon;
  final Color accent;
  final VoidCallback onTap;

  const _OwnerOpCardData({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });
}
