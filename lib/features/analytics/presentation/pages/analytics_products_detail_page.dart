import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_nav_button.dart';
import '../../../../widgets/ngam_network_image.dart';
import '../../../../widgets/skeleton_box.dart';
import '../../data/analytics_service.dart';
import '../../models/analytics_models.dart';
import '../widgets/analytics_shared_widgets.dart';

/// Dedicated Products, Services & Inventory Health drilldown page (`/analytics/products`).
class AnalyticsProductsDetailPage extends StatefulWidget {
  final AnalyticsPeriod initialPeriod;
  final String initialTab; // products | services | stock

  const AnalyticsProductsDetailPage({
    super.key,
    this.initialPeriod = AnalyticsPeriod.sevenDays,
    this.initialTab = 'products',
  });

  @override
  State<AnalyticsProductsDetailPage> createState() =>
      _AnalyticsProductsDetailPageState();
}

class _AnalyticsProductsDetailPageState
    extends State<AnalyticsProductsDetailPage> {
  final AnalyticsService _service = AnalyticsService();
  late AnalyticsPeriod _period;
  late String _tab;
  AnalyticsPeriodData? _data;
  bool _isLoading = true;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _tab = widget.initialTab;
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
      title: 'analytics.products_detail_title'.tr(),
      subtitle: _period.labelKey.tr(),
      fallbackRoute: '/analytics',
      actionItems: [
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
                _buildInventoryOverview(data, isDark),
                const SizedBox(height: 14),
                _buildQuickActionButtons(isDark),
                const SizedBox(height: 16),
                _buildTabRow(data, isDark),
                const SizedBox(height: 14),
                if (_tab == 'products')
                  _buildTopItemsList(data.topProducts, isDark, isService: false)
                else if (_tab == 'services')
                  _buildTopItemsList(data.topServices, isDark, isService: true)
                else
                  _buildStockAlertsList(data.stockAlerts, isDark),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInventoryOverview(AnalyticsPeriodData data, bool isDark) {
    return Row(
      children: [
        Expanded(
          child: _metricBox(
            label: 'analytics.active_catalogue'.tr(),
            value: '${data.activeCatalogueCount}',
            color: const Color(0xFF42A5F5),
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metricBox(
            label: 'analytics.low_stock_label'.tr(),
            value: '${data.lowStockCount}',
            color: const Color(0xFFF9C80E),
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metricBox(
            label: 'analytics.out_of_stock_label'.tr(),
            value: '${data.outOfStockCount}',
            color: const Color(0xFFFF6B6B),
            isDark: isDark,
          ),
        ),
      ],
    );
  }

  Widget _metricBox({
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
            style: TextStyle(color: c, fontSize: 20, fontWeight: FontWeight.w900),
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

  Widget _buildQuickActionButtons(bool isDark) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _navChip(
          label: 'analytics.open_catalogue'.tr(),
          icon: HugeIcons.strokeRoundedPackage,
          color: const Color(0xFF42A5F5),
          onTap: () => context.push('/product-catalogue'),
          isDark: isDark,
        ),
        _navChip(
          label: 'analytics.open_inventory'.tr(),
          icon: HugeIcons.strokeRoundedAlert02,
          color: const Color(0xFFF9C80E),
          onTap: () => context.push('/inventory'),
          isDark: isDark,
        ),
        _navChip(
          label: 'analytics.open_services'.tr(),
          icon: HugeIcons.strokeRoundedBriefcase01,
          color: const Color(0xFF44CF6C),
          onTap: () => context.push('/services-management'),
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _navChip({
    required String label,
    required dynamic icon,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    final c = NgamSurfaceTokens.readableAccent(color, isDark);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.card(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(icon: icon, color: c, size: 15),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabRow(AnalyticsPeriodData data, bool isDark) {
    final tabs = [
      ('products', 'analytics.tab_top_products'.tr(args: ['${data.topProducts.length}'])),
      ('services', 'analytics.tab_top_services'.tr(args: ['${data.topServices.length}'])),
      ('stock', 'analytics.tab_stock_alerts'.tr(args: ['${data.stockAlerts.length}'])),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((t) {
          final sel = _tab == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              selected: sel,
              onSelected: (_) => setState(() => _tab = t.$1),
              label: Text(t.$2),
              selectedColor: const Color(0xFF42A5F5),
              backgroundColor: NgamSurfaceTokens.card(isDark),
              labelStyle: TextStyle(
                color: sel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTopItemsList(
    List<TopItemStat> items,
    bool isDark, {
    required bool isService,
  }) {
    if (items.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
        child: Center(
          child: Text(
            'analytics.no_data_yet'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
          ),
        ),
      );
    }

    final totalRev = items.fold(0.0, (a, b) => a + b.revenue);
    final maxRev = items.first.revenue > 0 ? items.first.revenue : 1.0;

    return AnalyticsSectionPanel(
      title: isService
          ? 'analytics.top_services_title'.tr()
          : 'analytics.top_selling_items'.tr(),
      subtitle: 'analytics.ranked_by_revenue'.tr(),
      icon: isService
          ? HugeIcons.strokeRoundedCalendar03
          : HugeIcons.strokeRoundedAward01,
      accentColor: isService ? const Color(0xFFFF7043) : const Color(0xFF42A5F5),
      isDark: isDark,
      child: Column(
        children: List.generate(items.length, (i) {
          final it = items[i];
          final sharePct = totalRev > 0 ? (it.revenue / totalRev) * 100 : 0.0;
          final barVal = (it.revenue / maxRev).clamp(0.0, 1.0);
          final accent = isService
              ? const Color(0xFFFF7043)
              : const Color(0xFF42A5F5);
          final c = NgamSurfaceTokens.readableAccent(accent, isDark);

          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'analytics.item_sold_share'.tr(
                              args: [
                                '${it.quantity}',
                                sharePct.toStringAsFixed(1),
                              ],
                            ),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textMuted(isDark),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          AnalyticsFormatters.rm(it.revenue),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                        if (it.estimatedProfit != null)
                          Text(
                            'analytics.profit_short'.tr(
                              args: [AnalyticsFormatters.rm(it.estimatedProfit!)],
                            ),
                            style: TextStyle(
                              color: NgamSurfaceTokens.readableAccent(
                                const Color(0xFF44CF6C),
                                isDark,
                              ),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: barVal,
                    backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
                    valueColor: AlwaysStoppedAnimation<Color>(c),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStockAlertsList(List<StockAlertItem> alerts, bool isDark) {
    if (alerts.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
        child: Column(
          children: [
            const HugeIcon(
              icon: HugeIcons.strokeRoundedCheckmarkCircle02,
              color: Color(0xFF44CF6C),
              size: 36,
            ),
            const SizedBox(height: 10),
            Text(
              'analytics.stock_all_healthy'.tr(),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: alerts.map((item) {
        final color = item.isOutOfStock
            ? const Color(0xFFFF6B6B)
            : const Color(0xFFF9C80E);
        final c = NgamSurfaceTokens.readableAccent(color, isDark);
        return InkWell(
          onTap: () => context.push('/inventory'),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 16,
            ),
            child: Row(
              children: [
                if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: NgamNetworkImage(
                      imageUrl: item.imageUrl!,
                      width: 44,
                      height: 44,
                      cacheWidth: 160,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedPackage,
                        color: c,
                        size: 20,
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${AnalyticsFormatters.rm(item.price)} • ${'analytics.stock_threshold_label'.tr(args: ['${item.threshold}'])}',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    item.isOutOfStock
                        ? 'analytics.out_of_stock_label'.tr()
                        : '${item.stock} ${item.unit}',
                    style: TextStyle(
                      color: c,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
