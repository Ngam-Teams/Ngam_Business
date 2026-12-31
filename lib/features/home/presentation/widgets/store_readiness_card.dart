import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../settings/data/business_service.dart';
import '../../../settings/models/store_readiness.dart';
import '../../../settings/presentation/business_kyc_page.dart';

/// Graphite Neutral (0% border) Store Readiness Checklist card displayed at the
/// top of the Overview Dashboard while a store is in Draft (`is_published == false`).
class StoreReadinessCard extends StatefulWidget {
  final Map<String, dynamic> profile;
  final StoreReadinessReport report;
  final VoidCallback onRefreshNeeded;
  final bool compactDefault;
  final EdgeInsetsGeometry? margin;

  const StoreReadinessCard({
    super.key,
    required this.profile,
    required this.report,
    required this.onRefreshNeeded,
    this.compactDefault = true,
    this.margin,
  });

  @override
  State<StoreReadinessCard> createState() => _StoreReadinessCardState();
}

class _StoreReadinessCardState extends State<StoreReadinessCard> {
  late bool _expanded;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.compactDefault;
  }

  Future<void> _handleStepTap(ReadinessStep step) async {
    final bizId = widget.profile['id']?.toString() ?? '';
    if (step.route == '__kyc__') {
      if (bizId.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BusinessKycPage(businessId: bizId)),
      );
      widget.onRefreshNeeded();
      return;
    }
    await context.push(step.route);
    widget.onRefreshNeeded();
  }

  Future<void> _handleLaunch() async {
    if (_publishing || !widget.report.isReadyToPublish) return;
    final bizId = widget.profile['id']?.toString() ?? '';
    if (bizId.isEmpty) return;

    setState(() => _publishing = true);
    try {
      await BusinessService().setBusinessPublished(bizId, true);
      if (mounted) {
        showGlassToast(context, 'store_readiness.launch_success'.tr());
        widget.onRefreshNeeded();
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(
          context,
          'store_readiness.publish_error'.tr(),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final report = widget.report;
    final accent = NgamSurfaceTokens.readableAccent(
      report.isReadyToPublish
          ? const Color(0xFF10B981)
          : (report.isPetHotel
              ? const Color(0xFFF97316)
              : const Color(0xFFF59E0B)),
      isDark,
    );
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    final subCard = NgamSurfaceTokens.subCardBg(isDark);

    return Container(
      margin: widget.margin ?? const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: NgamSurfaceTokens.cardDecoration(
        isDark: isDark,
        radius: 22.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Compact Header Row (Tap anywhere to expand/collapse) ─────
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.16 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'store_readiness.draft_badge'.tr(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'store_readiness.progress_label'.tr(
                    args: ['${report.completedCount}', '${report.totalCount}'],
                  ),
                  style: TextStyle(
                    color: secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 28,
                  height: 28,
                  decoration: NgamSurfaceTokens.subCardDecoration(
                    isDark: isDark,
                    radius: 8,
                  ),
                  alignment: Alignment.center,
                  child: HugeIcon(
                    icon: _expanded
                        ? HugeIcons.strokeRoundedArrowUp01
                        : HugeIcons.strokeRoundedArrowDown01,
                    color: secondaryText,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          Text(
            report.isReadyToPublish
                ? 'store_readiness.card_ready_title'.tr()
                : 'store_readiness.card_title'.tr(),
            style: TextStyle(
              color: primaryText,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),

          // ── Progress Bar ─────────────────────────────────────────────
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: report.progress,
              minHeight: 7,
              backgroundColor: subCard,
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),

          // ── 1-Tap Quick Setup CTA for Newly Onboarded Booking Niches ─
          if (report.listingCount == 0 &&
              (report.isStayBusiness ||
                  report.isSportsCourts ||
                  report.isAppointmentService)) ...[
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final Color ctaBaseColor = report.isPetHotel
                    ? const Color(0xFFF97316)
                    : (report.isStayBusiness
                        ? const Color(0xFF8B5CF6)
                        : (report.isSportsCourts
                            ? const Color(0xFF10B981)
                            : const Color(0xFF3B82F6)));
                final ctaColor =
                    NgamSurfaceTokens.readableAccent(ctaBaseColor, isDark);
                final dynamic ctaIcon = report.isStayBusiness
                    ? HugeIcons.strokeRoundedHome01
                    : (report.isSportsCourts
                        ? HugeIcons.strokeRoundedFootballPitch
                        : HugeIcons.strokeRoundedCalendarCheckIn01);
                final String ctaText = report.isPetHotel
                    ? 'store_readiness.pet_hotel_quick_cta'.tr()
                    : (report.isStayBusiness
                        ? 'store_readiness.stay_quick_cta'.tr()
                        : (report.isSportsCourts
                            ? 'store_readiness.courts_quick_cta'.tr()
                            : 'store_readiness.services_quick_cta'.tr()));

                return Material(
                  color: ctaBaseColor.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      await context.push(report.listingsRoute);
                      widget.onRefreshNeeded();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          HugeIcon(
                            icon: ctaIcon,
                            color: ctaColor,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              ctaText,
                              style: TextStyle(
                                color: ctaColor,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedArrowRight01,
                            color: ctaColor,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],

          // ── Expandable 6-Step Checklist ──────────────────────────────
          if (_expanded) ...[
            const SizedBox(height: 14),
            ...report.steps.map((step) {
              final badgeColor = NgamSurfaceTokens.readableAccent(
                step.statusBadgeColor ?? const Color(0xFFF59E0B),
                isDark,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: subCard,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _handleStepTap(step),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          HugeIcon(
                            icon: step.isDone
                                ? HugeIcons.strokeRoundedCheckmarkCircle02
                                : step.icon,
                            color: step.isDone
                                ? const Color(0xFF10B981)
                                : secondaryText,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  step.titleKey.tr(),
                                  style: TextStyle(
                                    color: step.isDone
                                        ? secondaryText
                                        : primaryText,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    decoration: step.isDone
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  step.subtitleKey.tr(),
                                  style: TextStyle(
                                    color: mutedText,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (step.statusBadgeKey != null && !step.isDone) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: isDark ? 0.18 : 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                step.statusBadgeKey!.tr(),
                                style: TextStyle(
                                  color: badgeColor,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (!step.isDone)
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedArrowRight01,
                              color: mutedText,
                              size: 16,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed:
                    (report.isReadyToPublish && !_publishing) ? _handleLaunch : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  disabledBackgroundColor: subCard,
                  foregroundColor: Colors.white,
                  disabledForegroundColor: mutedText,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _publishing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        report.isReadyToPublish
                            ? 'store_readiness.launch_btn'.tr()
                            : 'store_readiness.locked_hint'.tr(),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
