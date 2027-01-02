import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../core/utils/file_saver/file_saver.dart';
import '../../../../widgets/glass_bottom_sheet.dart';
import '../../../../widgets/glass_toast.dart';
import '../../models/analytics_models.dart';

class AnalyticsFormatters {
  static String rm(double amount) => 'RM ${amount.toStringAsFixed(2)}';

  static String growthText(double? pct) {
    if (pct == null) return 'analytics.new_baseline'.tr();
    final sign = pct >= 0 ? '+' : '';
    return '$sign${pct.toStringAsFixed(1)}%';
  }

  static String weekdayShort(int weekday) {
    switch (weekday) {
      case 1:
        return 'analytics.wd_mon'.tr();
      case 2:
        return 'analytics.wd_tue'.tr();
      case 3:
        return 'analytics.wd_wed'.tr();
      case 4:
        return 'analytics.wd_thu'.tr();
      case 5:
        return 'analytics.wd_fri'.tr();
      case 6:
        return 'analytics.wd_sat'.tr();
      case 7:
        return 'analytics.wd_sun'.tr();
      default:
        return '';
    }
  }

  static String weekdayFull(int weekday) {
    switch (weekday) {
      case 1:
        return 'analytics.wd_full_mon'.tr();
      case 2:
        return 'analytics.wd_full_tue'.tr();
      case 3:
        return 'analytics.wd_full_wed'.tr();
      case 4:
        return 'analytics.wd_full_thu'.tr();
      case 5:
        return 'analytics.wd_full_fri'.tr();
      case 6:
        return 'analytics.wd_full_sat'.tr();
      case 7:
        return 'analytics.wd_full_sun'.tr();
      default:
        return '';
    }
  }

  static String paymentLabel(String key) {
    switch (key) {
      case 'duitnow_qr':
        return 'analytics.pay_duitnow_qr_short'.tr();
      case 'fpx':
        return 'analytics.pay_fpx_short'.tr();
      case 'card':
        return 'analytics.pay_card_short'.tr();
      case 'cash':
        return 'analytics.pay_cash_short'.tr();
      default:
        return 'analytics.pay_other_short'.tr();
    }
  }

  static String channelLabel(String key) {
    switch (key) {
      case 'pos':
        return 'analytics.channel_pos'.tr();
      case 'online':
        return 'analytics.channel_online'.tr();
      case 'qr':
        return 'analytics.channel_qr'.tr();
      case 'pickup':
        return 'analytics.channel_pickup'.tr();
      case 'booking':
        return 'analytics.channel_bookings'.tr();
      default:
        return 'analytics.channel_other'.tr();
    }
  }

  static String statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'delivered':
        return 'analytics.status_completed'.tr();
      case 'confirmed':
      case 'in_progress':
      case 'preparing':
      case 'ready':
        return 'analytics.status_active'.tr();
      case 'pending':
        return 'analytics.status_pending'.tr();
      case 'cancelled':
      case 'rejected':
        return 'analytics.status_cancelled'.tr();
      case 'refunded':
      case 'refund_pending':
        return 'analytics.status_refunded'.tr();
      case 'no_show':
        return 'analytics.status_no_show'.tr();
      default:
        return status;
    }
  }

  static Color statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'delivered':
        return const Color(0xFF44CF6C);
      case 'confirmed':
      case 'in_progress':
      case 'preparing':
      case 'ready':
        return const Color(0xFF42A5F5);
      case 'pending':
        return const Color(0xFFF9C80E);
      case 'cancelled':
      case 'rejected':
      case 'refunded':
      case 'refund_pending':
      case 'no_show':
        return const Color(0xFFFF6B6B);
      default:
        return const Color(0xFF94A3B8);
    }
  }
}

/// Horizontal period pill bar shared across AnalyticsPage and all drilldowns.
/// Supports both tap and smooth iOS-style horizontal finger dragging.
class AnalyticsPeriodSelector extends StatefulWidget {
  final AnalyticsPeriod selected;
  final ValueChanged<AnalyticsPeriod> onChanged;
  final bool isDark;

  const AnalyticsPeriodSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.isDark,
  });

  @override
  State<AnalyticsPeriodSelector> createState() =>
      _AnalyticsPeriodSelectorState();
}

class _AnalyticsPeriodSelectorState extends State<AnalyticsPeriodSelector> {
  double? _dragAlignX;
  int? _dragIndex;

  void _updateDrag(double localDx, double width) {
    final values = AnalyticsPeriod.values;
    final count = values.length;
    if (count <= 1 || width <= 0) return;
    final segW = width / count;
    final clampedLeft = (localDx - segW / 2).clamp(0.0, width - segW);
    final maxTravel = width - segW;
    final frac = maxTravel > 0 ? (clampedLeft / maxTravel).clamp(0.0, 1.0) : 0.0;
    final alignX = -1.0 + (2.0 * frac);
    final idx = (localDx / segW).floor().clamp(0, count - 1);
    if (_dragIndex != idx) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _dragAlignX = alignX;
      _dragIndex = idx;
    });
  }

  void _endDrag() {
    final target = _dragIndex;
    setState(() {
      _dragAlignX = null;
      _dragIndex = null;
    });
    if (target != null) {
      final period = AnalyticsPeriod.values[target];
      if (period != widget.selected) {
        widget.onChanged(period);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = AnalyticsPeriod.values;
    final count = values.length;
    final selectedIdx = values.indexOf(widget.selected).clamp(0, count - 1);
    final activeIdx = _dragIndex ?? selectedIdx;
    final isDragging = _dragAlignX != null;
    final restAlignX =
        count <= 1 ? 0.0 : -1.0 + (2.0 * selectedIdx / (count - 1));
    final alignX = _dragAlignX ?? restAlignX;

    return Container(
      height: 40,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.card(widget.isDark),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(
          color: NgamSurfaceTokens.border(widget.isDark),
          width: 0.8,
        ),
      ),
      child: IntrinsicWidth(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) =>
                  _updateDrag(d.localPosition.dx, width),
              onHorizontalDragUpdate: (d) =>
                  _updateDrag(d.localPosition.dx, width),
              onHorizontalDragEnd: (_) => _endDrag(),
              onHorizontalDragCancel: _endDrag,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedAlign(
                      duration: isDragging
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment(alignX, 0),
                      child: FractionallySizedBox(
                        widthFactor: 1.0 / count,
                        heightFactor: 1.0,
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 120),
                          scale: isDragging ? 0.96 : 1.0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF42A5F5),
                              borderRadius: BorderRadius.circular(50),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(count, (i) {
                      final period = values[i];
                      final isSel = i == activeIdx;
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onChanged(period);
                          },
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              period.shortLabelKey.tr(),
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                color: isSel
                                    ? Colors.white
                                    : NgamSurfaceTokens.textSecondary(
                                        widget.isDark),
                                fontSize: 11.5,
                                fontWeight:
                                    isSel ? FontWeight.w700 : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Reusable dashboard card panel with optional "View Details →" tap action.
class AnalyticsSectionPanel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final dynamic icon;
  final Color accentColor;
  final Widget child;
  final bool isDark;
  final VoidCallback? onTapHeader;
  final String? actionLabel;

  const AnalyticsSectionPanel({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    this.accentColor = const Color(0xFF42A5F5),
    required this.child,
    required this.isDark,
    this.onTapHeader,
    this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    final displayAccent = NgamSurfaceTokens.readableAccent(accentColor, isDark);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onTapHeader,
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: displayAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: HugeIcon(
                    icon: icon,
                    color: displayAccent,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 11.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (onTapHeader != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: displayAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          actionLabel ?? 'analytics.view_details'.tr(),
                          style: TextStyle(
                            color: displayAccent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedArrowRight01,
                          color: displayAccent,
                          size: 13,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

/// Real period-filtered report & CSV exporter (zero fake fallback transactions).
class AnalyticsExportHelper {
  static Future<void> showExportSheet(
    BuildContext context,
    AnalyticsPeriodData data,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final periodLabel = data.period.labelKey.tr();
        return GlassBottomSheetShell(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedDownload04,
                      color: Color(0xFF42A5F5),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'analytics.export_sheet_title'.tr(args: [periodLabel]),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'analytics.export_sheet_subtitle'.tr(
                            args: [
                              '${data.transactions.length}',
                              AnalyticsFormatters.rm(data.totalRevenue),
                            ],
                          ),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _exportTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedDocumentValidation,
                color: const Color(0xFFFF6B6B),
                title: 'export.executive_report'.tr(),
                subtitle: 'analytics.export_exec_desc'.tr(),
                onTap: () {
                  Navigator.pop(ctx);
                  exportExecutiveReport(context, data);
                },
              ),
              const SizedBox(height: 10),
              _exportTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedGridTable,
                color: const Color(0xFF44CF6C),
                title: 'export.raw_csv'.tr(),
                subtitle: 'analytics.export_csv_desc'.tr(),
                onTap: () {
                  Navigator.pop(ctx);
                  exportRawCsv(context, data);
                },
              ),
              const SizedBox(height: 10),
              _exportTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedShare01,
                color: const Color(0xFF25D366),
                title: 'export.wa_digest'.tr(),
                subtitle: 'analytics.export_wa_desc'.tr(),
                onTap: () {
                  Navigator.pop(ctx);
                  exportWhatsAppDigest(context, data);
                },
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  static Widget _exportTile({
    required bool isDark,
    required dynamic icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final displayColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: displayColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: HugeIcon(icon: icon, color: displayColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            HugeIcon(
              icon: HugeIcons.strokeRoundedArrowRight01,
              color: NgamSurfaceTokens.textMuted(isDark),
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  static String _csvEscape(String value) {
    final clean = value.replaceAll('\n', ' ').replaceAll('\r', ' ');
    if (clean.contains(',') || clean.contains('"')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  static Future<void> exportRawCsv(
    BuildContext context,
    AnalyticsPeriodData data,
  ) async {
    showGlassToast(context, 'export.preparing'.tr());
    final buf = StringBuffer();
    buf.writeln(
      'Date,Time,Ref Code,Type,Item/Title,Customer,Channel,Payment Method,Gross (RM),Discount (RM),Shipping (RM),Net Revenue (RM),Status',
    );
    for (final tx in data.transactions) {
      final d = tx.createdAt;
      final dateStr =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final timeStr =
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
      buf.writeln([
        dateStr,
        timeStr,
        _csvEscape(tx.refCode),
        tx.isBooking ? 'BOOKING' : 'ORDER',
        _csvEscape(tx.title),
        _csvEscape(tx.customerName.isEmpty ? 'Walk-In' : tx.customerName),
        _csvEscape(tx.channelKey.toUpperCase()),
        _csvEscape(tx.paymentMethod.toUpperCase()),
        tx.grossAmount.toStringAsFixed(2),
        tx.discountAmount.toStringAsFixed(2),
        tx.shippingFee.toStringAsFixed(2),
        tx.isCancelledOrRefunded ? '0.00' : tx.netAmount.toStringAsFixed(2),
        tx.status.toUpperCase(),
      ].join(','));
    }

    final fileName =
        'Ngam_Analytics_${data.period.queryValue}_${DateTime.now().millisecondsSinceEpoch}.csv';
    try {
      await saveAndDownloadCsv(
        csvContent: buf.toString(),
        fileName: fileName,
      );
      if (context.mounted) {
        showGlassToast(context, 'export.csv_success'.tr());
      }
    } catch (_) {
      if (context.mounted) {
        showGlassToast(context, 'export.export_failed'.tr(), isError: true);
      }
    }
  }

  static Future<void> exportExecutiveReport(
    BuildContext context,
    AnalyticsPeriodData data,
  ) async {
    showGlassToast(context, 'export.preparing'.tr());
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final periodLabel = data.period.labelKey.tr();

    final buf = StringBuffer();
    buf.writeln('======================================================');
    buf.writeln('      NGAM BUSINESS - EXECUTIVE ANALYTICS REPORT      ');
    buf.writeln('======================================================');
    buf.writeln('Business : ${data.businessName}');
    buf.writeln('Period   : $periodLabel');
    buf.writeln('Generated: $dateStr');
    buf.writeln('');
    buf.writeln('1. REVENUE & PROFIT SUMMARY');
    buf.writeln('------------------------------------------------------');
    buf.writeln('Net Revenue (Total)   : RM ${data.totalRevenue.toStringAsFixed(2)}');
    buf.writeln('  - Product Orders    : RM ${data.ordersNetRevenue.toStringAsFixed(2)} (${data.validOrdersCount})');
    buf.writeln('  - Bookings / Stays  : RM ${data.bookingsRevenue.toStringAsFixed(2)} (${data.validBookingsCount})');
    buf.writeln('Gross Sales           : RM ${data.grossSales.toStringAsFixed(2)}');
    buf.writeln('Discounts / Vouchers  : -RM ${data.discountsTotal.toStringAsFixed(2)}');
    buf.writeln('Shipping Fees         : RM ${data.shippingFeesTotal.toStringAsFixed(2)}');
    buf.writeln('Cancelled / Refunded  : RM ${data.cancelledRefundedValue.toStringAsFixed(2)} (${data.cancelledRefundedCount})');
    buf.writeln('Average Ticket (AOV)  : RM ${data.avgOrderValue.toStringAsFixed(2)}');
    if (data.estimatedMarginPercent != null) {
      buf.writeln('Est. Gross Profit     : RM ${data.estimatedGrossProfit.toStringAsFixed(2)} (${data.estimatedMarginPercent!.toStringAsFixed(1)}%)');
    }
    buf.writeln('');
    buf.writeln('2. SETTLEMENT & PAYMENT BREAKDOWN');
    buf.writeln('------------------------------------------------------');
    buf.writeln('Cash Revenue          : RM ${data.cashRevenue.toStringAsFixed(2)}');
    buf.writeln('Online / Cashless     : RM ${data.onlineRevenue.toStringAsFixed(2)}');
    for (final p in data.paymentMethods) {
      buf.writeln('  - ${p.labelKey.tr().padRight(18)}: RM ${p.amount.toStringAsFixed(2)} (${p.percentage.toStringAsFixed(1)}%, ${p.count} tx)');
    }
    buf.writeln('');
    buf.writeln('3. OPERATIONS, CUSTOMERS & INVENTORY');
    buf.writeln('------------------------------------------------------');
    buf.writeln('Total Transactions    : ${data.totalTransactions}');
    buf.writeln('Pending Action        : ${data.totalPendingCount}');
    buf.writeln('Cancellation Rate     : ${data.cancellationRatePercent.toStringAsFixed(1)}%');
    buf.writeln('Unique Customers      : ${data.uniqueCustomersCount} (Repeat Rate: ${data.repeatRatePercent.toStringAsFixed(1)}%)');
    buf.writeln('Upcoming Bookings     : ${data.upcomingBookingsCount} (RM ${data.upcomingBookingsValue.toStringAsFixed(2)})');
    buf.writeln('Active Catalogue      : ${data.activeCatalogueCount} (Out of Stock: ${data.outOfStockCount}, Low Stock: ${data.lowStockCount})');
    buf.writeln('Store Rating          : ${data.averageRating.toStringAsFixed(1)} / 5.0 (${data.totalReviewsCount} reviews, ${data.unrepliedReviewsCount} unreplied)');
    buf.writeln('');
    buf.writeln('4. TOP SELLING ITEMS');
    buf.writeln('------------------------------------------------------');
    final combinedTop = [...data.topProducts, ...data.topServices]
      ..sort((a, b) => b.revenue.compareTo(a.revenue));
    if (combinedTop.isEmpty) {
      buf.writeln('No sales items recorded in this period.');
    } else {
      for (int i = 0; i < combinedTop.length && i < 10; i++) {
        final it = combinedTop[i];
        buf.writeln('${i + 1}. ${it.name} — ${it.quantity} sold — RM ${it.revenue.toStringAsFixed(2)}');
      }
    }
    buf.writeln('======================================================');

    try {
      await saveAndDownloadText(
        textContent: buf.toString(),
        fileName: 'Ngam_Executive_Report_${data.period.queryValue}_$dateStr.txt',
      );
      if (context.mounted) {
        showGlassToast(context, 'export.report_success'.tr());
      }
    } catch (_) {
      if (context.mounted) {
        showGlassToast(context, 'export.export_failed'.tr(), isError: true);
      }
    }
  }

  static Future<void> exportWhatsAppDigest(
    BuildContext context,
    AnalyticsPeriodData data,
  ) async {
    showGlassToast(context, 'export.preparing'.tr());
    final periodLabel = data.period.labelKey.tr();
    final growth = AnalyticsFormatters.growthText(data.revenueGrowthPercent);
    final topItem = data.topProducts.isNotEmpty
        ? data.topProducts.first
        : (data.topServices.isNotEmpty ? data.topServices.first : null);

    final digest = '''*NGAM BUSINESS — ${data.businessName}*
*$periodLabel*

*Net Revenue:* RM ${data.totalRevenue.toStringAsFixed(2)} ($growth)
- Orders: RM ${data.ordersNetRevenue.toStringAsFixed(2)} (${data.validOrdersCount})
- Bookings: RM ${data.bookingsRevenue.toStringAsFixed(2)} (${data.validBookingsCount})
- Cash: RM ${data.cashRevenue.toStringAsFixed(2)} | Online: RM ${data.onlineRevenue.toStringAsFixed(2)}

*Key Metrics:*
- Avg Ticket: RM ${data.avgOrderValue.toStringAsFixed(2)}
- Customers: ${data.uniqueCustomersCount} (Repeat: ${data.repeatRatePercent.toStringAsFixed(0)}%)
- Pending: ${data.totalPendingCount} | Cancelled: ${data.cancelledRefundedCount}
- Low/Out of Stock: ${data.totalStockIssueCount}
${topItem != null ? '- Top Item: ${topItem.name} (${topItem.quantity}x, RM ${topItem.revenue.toStringAsFixed(2)})' : ''}
''';

    try {
      await saveAndDownloadText(
        textContent: digest,
        fileName:
            'Ngam_WhatsApp_Digest_${data.period.queryValue}_${DateTime.now().millisecondsSinceEpoch}.txt',
      );
      if (context.mounted) {
        showGlassToast(context, 'export.report_success'.tr());
      }
    } catch (_) {
      if (context.mounted) {
        showGlassToast(context, 'export.export_failed'.tr(), isError: true);
      }
    }
  }
}
