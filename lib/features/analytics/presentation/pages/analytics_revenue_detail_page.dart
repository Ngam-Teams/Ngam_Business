import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_nav_button.dart';
import '../../../../widgets/skeleton_box.dart';
import '../../data/analytics_service.dart';
import '../../models/analytics_models.dart';
import '../widgets/analytics_shared_widgets.dart';

/// Dedicated Revenue & Financial Breakdown drilldown page (`/analytics/revenue`).
class AnalyticsRevenueDetailPage extends StatefulWidget {
  final AnalyticsPeriod initialPeriod;

  const AnalyticsRevenueDetailPage({
    super.key,
    this.initialPeriod = AnalyticsPeriod.sevenDays,
  });

  @override
  State<AnalyticsRevenueDetailPage> createState() =>
      _AnalyticsRevenueDetailPageState();
}

class _AnalyticsRevenueDetailPageState
    extends State<AnalyticsRevenueDetailPage> {
  final AnalyticsService _service = AnalyticsService();
  late AnalyticsPeriod _period;
  AnalyticsPeriodData? _data;
  bool _isLoading = true;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    AnalyticsService.liveUpdateNotifier.addListener(_onLiveDataChanged);
    _data = AnalyticsService.getCachedPeriodData(_period);
    _isLoading = _data == null;
    _load(period: _period, forceRefresh: true);
  }

  @override
  void dispose() {
    AnalyticsService.liveUpdateNotifier.removeListener(_onLiveDataChanged);
    super.dispose();
  }

  void _onLiveDataChanged() {
    if (!mounted) return;
    _load(period: _period, forceRefresh: true);
  }

  Future<void> _load({AnalyticsPeriod? period, bool forceRefresh = false}) async {
    final targetPeriod = period ?? _period;
    final reqSeq = ++_loadSeq;
    if (mounted && _data == null) setState(() => _isLoading = true);
    final res = await _service.fetchPeriodAnalytics(
      targetPeriod,
      forceRefresh: forceRefresh,
    );
    if (!mounted || reqSeq != _loadSeq || targetPeriod != _period) return;
    setState(() {
      _data = res;
      _isLoading = false;
    });
  }

  void _onPeriodChanged(AnalyticsPeriod p) {
    if (p == _period) return;
    setState(() {
      _period = p;
      _data = AnalyticsService.getCachedPeriodData(p);
      _isLoading = _data == null;
    });
    _load(period: p, forceRefresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final data = _data ?? AnalyticsPeriodData.empty(_period);

    return GlassScaffold(
      title: 'analytics.revenue_detail_title'.tr(),
      subtitle: _period.labelKey.tr(),
      fallbackRoute: '/analytics',
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedDownload04,
          tooltip: 'analytics.export_report'.tr(),
          onTap: () => AnalyticsExportHelper.showExportSheet(context, data),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedRefresh,
          tooltip: 'common.refresh'.tr(),
          onTap: () => _load(forceRefresh: true),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => _load(forceRefresh: true),
        color: const Color(0xFF42A5F5),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 74, 20, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: AnalyticsPeriodSelector(
                  selected: _period,
                  onChanged: _onPeriodChanged,
                  isDark: isDark,
                ),
              ),
              const SizedBox(height: 18),
              if (_isLoading)
                _buildLoadingSkeleton(isDark)
              else ...[
                _buildNetRevenueHero(data, isDark),
                const SizedBox(height: 16),
                _buildFinancialLedger(data, isDark),
                const SizedBox(height: 16),
                _buildCashVsOnlineCard(data, isDark),
                const SizedBox(height: 16),
                _buildPeriodBreakdownTable(data, isDark),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(bool isDark) {
    return Column(
      children: List.generate(
        3,
        (_) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Container(
            height: 140,
            decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 22),
            padding: const EdgeInsets.all(20),
            child: const SkeletonBox(width: double.infinity, height: 100),
          ),
        ),
      ),
    );
  }

  Widget _buildNetRevenueHero(AnalyticsPeriodData data, bool isDark) {
    final growth = data.revenueGrowthPercent;
    final isUp = (growth ?? 0) >= 0;
    final badgeColor = growth == null
        ? const Color(0xFF42A5F5)
        : (isUp ? const Color(0xFF44CF6C) : const Color(0xFFFF6B6B));
    final displayBadge = NgamSurfaceTokens.readableAccent(badgeColor, isDark);

    final total = data.totalRevenue;
    final ordersPct = total > 0 ? (data.ordersNetRevenue / total) : 0.0;
    final bookingsPct = total > 0 ? (data.bookingsRevenue / total) : 0.0;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'analytics.net_sales'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: displayBadge.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AnalyticsFormatters.growthText(growth),
                  style: TextStyle(
                    color: displayBadge,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            AnalyticsFormatters.rm(data.totalRevenue),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'analytics.previous_period_compare'.tr(
              args: [AnalyticsFormatters.rm(data.previousTotalRevenue)],
            ),
            style: TextStyle(
              color: NgamSurfaceTokens.textMuted(isDark),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 18),
          // Split bar: Product Orders vs Service/Stay Bookings
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: total > 0
                  ? Row(
                      children: [
                        if (ordersPct > 0)
                          Expanded(
                            flex: (ordersPct * 1000).round().clamp(1, 1000),
                            child: Container(color: const Color(0xFF42A5F5)),
                          ),
                        if (bookingsPct > 0)
                          Expanded(
                            flex: (bookingsPct * 1000).round().clamp(1, 1000),
                            child: Container(color: const Color(0xFFFF7043)),
                          ),
                      ],
                    )
                  : Container(
                      color: NgamSurfaceTokens.subtleFill(isDark),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _splitTile(
                  isDark: isDark,
                  color: const Color(0xFF42A5F5),
                  label: 'analytics.orders_revenue_label'.tr(),
                  value: AnalyticsFormatters.rm(data.ordersNetRevenue),
                  sub: 'analytics.tx_count_short'.tr(args: ['${data.validOrdersCount}']),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _splitTile(
                  isDark: isDark,
                  color: const Color(0xFFFF7043),
                  label: 'analytics.bookings_revenue_label'.tr(),
                  value: AnalyticsFormatters.rm(data.bookingsRevenue),
                  sub: 'analytics.tx_count_short'.tr(args: ['${data.validBookingsCount}']),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _splitTile({
    required bool isDark,
    required Color color,
    required String label,
    required String value,
    required String sub,
  }) {
    final c = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            sub,
            style: TextStyle(
              color: NgamSurfaceTokens.textMuted(isDark),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialLedger(AnalyticsPeriodData data, bool isDark) {
    return AnalyticsSectionPanel(
      title: 'analytics.financial_breakdown_title'.tr(),
      subtitle: 'analytics.financial_breakdown_sub'.tr(),
      icon: HugeIcons.strokeRoundedInvoice01,
      accentColor: const Color(0xFF44CF6C),
      isDark: isDark,
      child: Column(
        children: [
          _ledgerRow(
            label: 'analytics.total_revenue'.tr(),
            value: AnalyticsFormatters.rm(data.grossSales),
            isDark: isDark,
          ),
          _ledgerRow(
            label: 'analytics.discounts_vouchers'.tr(),
            value: '-${AnalyticsFormatters.rm(data.discountsTotal)}',
            valueColor: const Color(0xFFF9C80E),
            isDark: isDark,
          ),
          _ledgerRow(
            label: 'analytics.shipping_fees_collected'.tr(),
            value: '-${AnalyticsFormatters.rm(data.shippingFeesTotal)}',
            isDark: isDark,
          ),
          Divider(color: NgamSurfaceTokens.divider(isDark), height: 22),
          _ledgerRow(
            label: 'analytics.net_sales'.tr(),
            value: AnalyticsFormatters.rm(data.totalRevenue),
            valueColor: const Color(0xFF44CF6C),
            isBold: true,
            isDark: isDark,
          ),
          const SizedBox(height: 10),
          _ledgerRow(
            label: 'analytics.cancelled_refunded_loss'.tr(
              args: ['${data.cancelledRefundedCount}'],
            ),
            value: AnalyticsFormatters.rm(data.cancelledRefundedValue),
            valueColor: const Color(0xFFFF6B6B),
            isDark: isDark,
          ),
          _ledgerRow(
            label: 'analytics.average_ticket'.tr(),
            value: AnalyticsFormatters.rm(data.avgOrderValue),
            isDark: isDark,
          ),
          if (data.estimatedMarginPercent != null) ...[
            Divider(color: NgamSurfaceTokens.divider(isDark), height: 22),
            _ledgerRow(
              label: 'analytics.estimated_cogs'.tr(),
              value: AnalyticsFormatters.rm(data.estimatedCostOfGoods),
              isDark: isDark,
            ),
            _ledgerRow(
              label: 'analytics.estimated_gross_profit'.tr(),
              value:
                  '${AnalyticsFormatters.rm(data.estimatedGrossProfit)} (${data.estimatedMarginPercent!.toStringAsFixed(1)}%)',
              valueColor: const Color(0xFF44CF6C),
              isBold: true,
              isDark: isDark,
            ),
          ] else ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'analytics.cogs_tip'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textMuted(isDark),
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ledgerRow({
    required String label,
    required String value,
    Color? valueColor,
    bool isBold = false,
    required bool isDark,
  }) {
    final resolvedValColor = valueColor != null
        ? NgamSurfaceTokens.readableAccent(valueColor, isDark)
        : NgamSurfaceTokens.textPrimary(isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: isBold
                    ? NgamSurfaceTokens.textPrimary(isDark)
                    : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: isBold ? 14 : 13,
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: resolvedValColor,
              fontSize: isBold ? 15 : 13.5,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashVsOnlineCard(AnalyticsPeriodData data, bool isDark) {
    final total = data.cashRevenue + data.onlineRevenue;
    final cashPct = total > 0 ? (data.cashRevenue / total) * 100 : 0.0;
    final onlinePct = total > 0 ? (data.onlineRevenue / total) * 100 : 0.0;

    return AnalyticsSectionPanel(
      title: 'analytics.settlement_split_title'.tr(),
      subtitle: 'analytics.settlement_split_sub'.tr(),
      icon: HugeIcons.strokeRoundedWallet02,
      accentColor: const Color(0xFFAB47BC),
      isDark: isDark,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _splitTile(
                  isDark: isDark,
                  color: const Color(0xFF44CF6C),
                  label: 'analytics.pay_cash_short'.tr(),
                  value: AnalyticsFormatters.rm(data.cashRevenue),
                  sub: '${cashPct.toStringAsFixed(1)}%',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _splitTile(
                  isDark: isDark,
                  color: const Color(0xFF42A5F5),
                  label: 'analytics.online_cashless'.tr(),
                  value: AnalyticsFormatters.rm(data.onlineRevenue),
                  sub: '${onlinePct.toStringAsFixed(1)}%',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/payouts'),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedBank,
                    color: Color(0xFF42A5F5),
                    size: 16,
                  ),
                  label: Text('analytics.open_payouts'.tr()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF42A5F5),
                    side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/cash-drawer'),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedMoney03,
                    color: Color(0xFF44CF6C),
                    size: 16,
                  ),
                  label: Text('analytics.open_cash_drawer'.tr()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF44CF6C),
                    side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodBreakdownTable(AnalyticsPeriodData data, bool isDark) {
    final series = data.revenueSeries;
    return AnalyticsSectionPanel(
      title: 'analytics.period_ledger_title'.tr(),
      subtitle: 'analytics.period_ledger_sub'.tr(),
      icon: HugeIcons.strokeRoundedCalendar03,
      accentColor: const Color(0xFF42A5F5),
      isDark: isDark,
      child: series.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'analytics.no_data_yet'.tr(),
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                ),
              ),
            )
          : Column(
              children: series.reversed.map((b) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: b.isCurrent
                        ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.12 : 0.08)
                        : NgamSurfaceTokens.subCardBg(isDark),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: b.isCurrent
                          ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
                          : NgamSurfaceTokens.border(isDark),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(
                          b.label,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'analytics.tx_count_short'.tr(args: ['${b.transactionCount}']),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        AnalyticsFormatters.rm(b.totalRevenue),
                        style: TextStyle(
                          color: b.totalRevenue > 0
                              ? NgamSurfaceTokens.textPrimary(isDark)
                              : NgamSurfaceTokens.textMuted(isDark),
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }
}
