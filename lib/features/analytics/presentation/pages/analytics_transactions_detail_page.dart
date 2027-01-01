import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/router/app_router.dart';
import '../../../store/presentation/store_hub_page.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_nav_button.dart';
import '../../../../widgets/skeleton_box.dart';
import '../../data/analytics_service.dart';
import '../../models/analytics_models.dart';
import '../widgets/analytics_shared_widgets.dart';

/// Dedicated Orders & Bookings Performance drilldown page (`/analytics/transactions`).
class AnalyticsTransactionsDetailPage extends StatefulWidget {
  final AnalyticsPeriod initialPeriod;
  final String initialFilter; // all | orders | bookings | pending | cancelled

  const AnalyticsTransactionsDetailPage({
    super.key,
    this.initialPeriod = AnalyticsPeriod.sevenDays,
    this.initialFilter = 'all',
  });

  @override
  State<AnalyticsTransactionsDetailPage> createState() =>
      _AnalyticsTransactionsDetailPageState();
}

class _AnalyticsTransactionsDetailPageState
    extends State<AnalyticsTransactionsDetailPage> {
  final AnalyticsService _service = AnalyticsService();
  final TextEditingController _searchCtrl = TextEditingController();
  late AnalyticsPeriod _period;
  late String _filter;
  String _query = '';
  AnalyticsPeriodData? _data;
  bool _isLoading = true;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _filter = widget.initialFilter;
    AnalyticsService.liveUpdateNotifier.addListener(_onLiveDataChanged);
    _data = AnalyticsService.getCachedPeriodData(_period);
    _isLoading = _data == null;
    _load(period: _period, forceRefresh: true);
  }

  @override
  void dispose() {
    AnalyticsService.liveUpdateNotifier.removeListener(_onLiveDataChanged);
    _searchCtrl.dispose();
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

  List<AnalyticsTransactionItem> _filtered(AnalyticsPeriodData data) {
    final q = _query.trim().toLowerCase();
    return data.transactions.where((tx) {
      switch (_filter) {
        case 'orders':
          if (tx.isBooking) return false;
          break;
        case 'bookings':
          if (!tx.isBooking) return false;
          break;
        case 'pending':
          if (tx.status != 'pending' &&
              tx.status != 'preparing' &&
              tx.status != 'confirmed' &&
              tx.status != 'ready') {
            return false;
          }
          break;
        case 'cancelled':
          if (!tx.isCancelledOrRefunded) return false;
          break;
      }
      if (q.isEmpty) return true;
      return tx.refCode.toLowerCase().contains(q) ||
          tx.customerName.toLowerCase().contains(q) ||
          tx.title.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final data = _data ?? AnalyticsPeriodData.empty(_period);
    final items = _filtered(data);

    return GlassScaffold(
      title: 'analytics.transactions_detail_title'.tr(),
      subtitle: _period.labelKey.tr(),
      fallbackRoute: '/analytics',
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedDownload04,
          tooltip: 'export.raw_csv'.tr(),
          onTap: () => AnalyticsExportHelper.exportRawCsv(context, data),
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
              const SizedBox(height: 16),
              if (_isLoading)
                const SkeletonBox(width: double.infinity, height: 180)
              else ...[
                _buildSummaryStrip(data, isDark),
                const SizedBox(height: 14),
                _buildQuickManageRow(isDark),
                const SizedBox(height: 16),
                _buildSearchAndFilters(isDark),
                const SizedBox(height: 14),
                if (items.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(28),
                    decoration: NgamSurfaceTokens.cardDecoration(
                      isDark: isDark,
                      radius: 20,
                    ),
                    child: Center(
                      child: Text(
                        'analytics.no_transactions_match'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                else
                  ...items.map((tx) => _buildTxCard(tx, isDark)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryStrip(AnalyticsPeriodData data, bool isDark) {
    final completed = data.completedOrdersCount + data.completedBookingsCount;
    return Row(
      children: [
        Expanded(
          child: _miniMetric(
            label: 'analytics.status_completed'.tr(),
            value: '$completed',
            color: const Color(0xFF44CF6C),
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _miniMetric(
            label: 'analytics.status_pending'.tr(),
            value: '${data.totalPendingCount}',
            color: const Color(0xFFF9C80E),
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _miniMetric(
            label: 'analytics.cancel_rate_short'.tr(),
            value: '${data.cancellationRatePercent.toStringAsFixed(1)}%',
            color: const Color(0xFFFF6B6B),
            isDark: isDark,
          ),
        ),
      ],
    );
  }

  Widget _miniMetric({
    required String label,
    required String value,
    required Color color,
    required bool isDark,
  }) {
    final c = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              color: c,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickManageRow(bool isDark) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              if (context.canPop()) context.pop();
              switchToStoreMode(StoreHubMode.orders);
            },
            icon: const HugeIcon(
              icon: HugeIcons.strokeRoundedInvoice01,
              color: Color(0xFF42A5F5),
              size: 16,
            ),
            label: Text('analytics.manage_orders'.tr()),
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
            onPressed: () => context.push('/appointments'),
            icon: const HugeIcon(
              icon: HugeIcons.strokeRoundedCalendar03,
              color: Color(0xFFFF7043),
              size: 16,
            ),
            label: Text('analytics.manage_bookings'.tr()),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFF7043),
              side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchAndFilters(bool isDark) {
    final filters = [
      ('all', 'analytics.filter_all'.tr()),
      ('orders', 'analytics.filter_orders'.tr()),
      ('bookings', 'analytics.filter_bookings'.tr()),
      ('pending', 'analytics.status_pending'.tr()),
      ('cancelled', 'analytics.status_cancelled'.tr()),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 13.5,
          ),
          decoration: InputDecoration(
            hintText: 'analytics.search_transactions_hint'.tr(),
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
            prefixIcon: Padding(
              padding: const EdgeInsets.all(12),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedSearch01,
                color: NgamSurfaceTokens.textMuted(isDark),
                size: 18,
              ),
            ),
            filled: true,
            fillColor: NgamSurfaceTokens.card(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filters.map((f) {
              final sel = _filter == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: sel,
                  onSelected: (_) => setState(() => _filter = f.$1),
                  label: Text(f.$2),
                  selectedColor: const Color(0xFF42A5F5),
                  backgroundColor: NgamSurfaceTokens.card(isDark),
                  labelStyle: TextStyle(
                    color: sel
                        ? Colors.white
                        : NgamSurfaceTokens.textSecondary(isDark),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildTxCard(AnalyticsTransactionItem tx, bool isDark) {
    final stColor = NgamSurfaceTokens.readableAccent(
      AnalyticsFormatters.statusColor(tx.status),
      isDark,
    );
    final dtStr = DateFormat('dd MMM, hh:mm a').format(tx.createdAt);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (tx.isBooking
                      ? const Color(0xFFFF7043)
                      : const Color(0xFF42A5F5))
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: HugeIcon(
              icon: tx.isBooking
                  ? HugeIcons.strokeRoundedCalendar03
                  : HugeIcons.strokeRoundedShoppingBag01,
              color: tx.isBooking
                  ? const Color(0xFFFF7043)
                  : const Color(0xFF42A5F5),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tx.isBooking ? tx.title : tx.refCode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: stColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        AnalyticsFormatters.statusLabel(tx.status),
                        style: TextStyle(
                          color: stColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${tx.customerName.isNotEmpty ? tx.customerName : 'analytics.walk_in_customer'.tr()} • ${AnalyticsFormatters.paymentLabel(tx.paymentMethod)} • $dtStr',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textMuted(isDark),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            AnalyticsFormatters.rm(tx.netAmount),
            style: TextStyle(
              color: tx.isCancelledOrRefunded
                  ? NgamSurfaceTokens.textMuted(isDark)
                  : NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.w900,
              fontSize: 14,
              decoration: tx.isCancelledOrRefunded
                  ? TextDecoration.lineThrough
                  : TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}
