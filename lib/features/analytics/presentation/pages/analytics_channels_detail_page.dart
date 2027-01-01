import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_nav_button.dart';
import '../../../../widgets/skeleton_box.dart';
import '../../data/analytics_service.dart';
import '../../models/analytics_models.dart';
import '../widgets/analytics_shared_widgets.dart';

/// Dedicated Peak Hours, Weekday Traffic & Channels drilldown page (`/analytics/channels`).
class AnalyticsChannelsDetailPage extends StatefulWidget {
  final AnalyticsPeriod initialPeriod;

  const AnalyticsChannelsDetailPage({
    super.key,
    this.initialPeriod = AnalyticsPeriod.sevenDays,
  });

  @override
  State<AnalyticsChannelsDetailPage> createState() =>
      _AnalyticsChannelsDetailPageState();
}

class _AnalyticsChannelsDetailPageState
    extends State<AnalyticsChannelsDetailPage> {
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
      title: 'analytics.channels_detail_title'.tr(),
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
                _buildPeakHighlights(data, isDark),
                const SizedBox(height: 16),
                _buildHourlyBreakdown(data, isDark),
                const SizedBox(height: 16),
                _buildWeekdayBreakdown(data, isDark),
                const SizedBox(height: 16),
                _buildChannelsPanel(data, isDark),
                const SizedBox(height: 16),
                _buildPaymentsPanel(data, isDark),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPeakHighlights(AnalyticsPeriodData data, bool isDark) {
    final busiestDayStr = data.busiestWeekday != null
        ? AnalyticsFormatters.weekdayFull(data.busiestWeekday!)
        : 'analytics.no_data_yet'.tr();

    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 18,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'analytics.busiest_hour_label'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data.peakHourLabel ?? 'analytics.no_data_yet'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.readableAccent(
                      const Color(0xFFF9C80E),
                      isDark,
                    ),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (data.peakHourCount > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    'analytics.tx_count_short'.tr(args: ['${data.peakHourCount}']),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 18,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'analytics.busiest_day_label'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  busiestDayStr,
                  style: TextStyle(
                    color: NgamSurfaceTokens.readableAccent(
                      const Color(0xFF44CF6C),
                      isDark,
                    ),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (data.busiestWeekdayRevenue > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    AnalyticsFormatters.rm(data.busiestWeekdayRevenue),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHourlyBreakdown(AnalyticsPeriodData data, bool isDark) {
    final maxCount = data.peakHours.fold(0, (m, e) => e.count > m ? e.count : m);
    return AnalyticsSectionPanel(
      title: 'analytics.hourly_peak_heatmap'.tr(),
      subtitle: 'analytics.hourly_real_subtitle'.tr(),
      icon: HugeIcons.strokeRoundedClock01,
      accentColor: const Color(0xFFF9C80E),
      isDark: isDark,
      child: maxCount == 0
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
              children: data.peakHours.map((slot) {
                final ratio = maxCount > 0 ? slot.count / maxCount : 0.0;
                final isHot = ratio >= 0.75;
                final barColor = isHot
                    ? const Color(0xFFFF6B6B)
                    : (ratio >= 0.4
                        ? const Color(0xFFF9C80E)
                        : const Color(0xFF42A5F5));
                final c = NgamSurfaceTokens.readableAccent(barColor, isDark);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(
                          slot.label,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(
                            value: ratio,
                            backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
                            valueColor: AlwaysStoppedAnimation<Color>(c),
                            minHeight: 8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 96,
                        child: Text(
                          '${slot.count} • ${AnalyticsFormatters.rm(slot.revenue)}',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildWeekdayBreakdown(AnalyticsPeriodData data, bool isDark) {
    final maxRev = data.weekdayTraffic.fold(
      0.0,
      (m, e) => e.revenue > m ? e.revenue : m,
    );
    return AnalyticsSectionPanel(
      title: 'analytics.weekday_performance_title'.tr(),
      subtitle: 'analytics.weekday_performance_sub'.tr(),
      icon: HugeIcons.strokeRoundedCalendar03,
      accentColor: const Color(0xFF44CF6C),
      isDark: isDark,
      child: maxRev <= 0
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
              children: data.weekdayTraffic.map((wd) {
                final ratio = maxRev > 0 ? wd.revenue / maxRev : 0.0;
                final isTop = wd.weekday == data.busiestWeekday;
                final c = NgamSurfaceTokens.readableAccent(
                  isTop ? const Color(0xFF44CF6C) : const Color(0xFF42A5F5),
                  isDark,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(
                          AnalyticsFormatters.weekdayShort(wd.weekday),
                          style: TextStyle(
                            color: isTop
                                ? c
                                : NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(
                            value: ratio,
                            backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
                            valueColor: AlwaysStoppedAnimation<Color>(c),
                            minHeight: 8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 100,
                        child: Text(
                          AnalyticsFormatters.rm(wd.revenue),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildChannelsPanel(AnalyticsPeriodData data, bool isDark) {
    return AnalyticsSectionPanel(
      title: 'analytics.sales_channels_title'.tr(),
      icon: HugeIcons.strokeRoundedStore01,
      accentColor: const Color(0xFF42A5F5),
      isDark: isDark,
      child: _buildBreakdownList(data.salesChannels, isDark),
    );
  }

  Widget _buildPaymentsPanel(AnalyticsPeriodData data, bool isDark) {
    return AnalyticsSectionPanel(
      title: 'analytics.payment_breakdown'.tr(),
      icon: HugeIcons.strokeRoundedCreditCard,
      accentColor: const Color(0xFFAB47BC),
      isDark: isDark,
      child: _buildBreakdownList(data.paymentMethods, isDark),
    );
  }

  Widget _buildBreakdownList(List<BreakdownItem> items, bool isDark) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            'analytics.no_data_yet'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
          ),
        ),
      );
    }
    return Column(
      children: items.map((it) {
        final c = NgamSurfaceTokens.readableAccent(it.color, isDark);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      it.labelKey.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${AnalyticsFormatters.rm(it.amount)} (${it.percentage.toStringAsFixed(0)}%)',
                    style: TextStyle(
                      color: c,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (it.percentage / 100.0).clamp(0.0, 1.0),
                  backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
                  valueColor: AlwaysStoppedAnimation<Color>(c),
                  minHeight: 7,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
