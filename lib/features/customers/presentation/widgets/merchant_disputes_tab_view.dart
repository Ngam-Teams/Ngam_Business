import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../inbox/data/merchant_dispute_service.dart';
import '../../../inbox/presentation/merchant_dispute_room_page.dart';
import '../../../settings/data/business_service.dart';

/// Embedded live Disputes list view for the Customers Hub (`Pelanggan` -> `Pertikaian`).
class MerchantDisputesTabView extends StatefulWidget {
  final ValueChanged<int>? onOpenCountChanged;

  const MerchantDisputesTabView({
    super.key,
    this.onOpenCountChanged,
  });

  @override
  State<MerchantDisputesTabView> createState() => _MerchantDisputesTabViewState();
}

class _MerchantDisputesTabViewState extends State<MerchantDisputesTabView> {
  int _filterIndex = 0; // 0: Active, 1: Resolved, 2: All
  String? _businessId;
  String _businessName = 'Ngam Business';
  bool _isLoading = true;
  List<MerchantDisputeCase> _disputes = const [];
  StreamSubscription<List<MerchantDisputeCase>>? _sub;

  @override
  void initState() {
    super.initState();
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    _sub?.cancel();
    super.dispose();
  }

  void _onProfileChanged() {
    if (!mounted) return;
    _attachForProfile(BusinessService.profileNotifier.value);
  }

  Future<void> _bootstrap() async {
    final cached = BusinessService.cachedProfile;
    if (cached != null) {
      _attachForProfile(cached);
    }
    final live = await BusinessService().getBusinessProfile();
    if (mounted) {
      _attachForProfile(live);
      if (live == null) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _attachForProfile(Map<String, dynamic>? profile) {
    final bizId = profile?['id']?.toString().trim();
    if (bizId == null || bizId.isEmpty) return;
    _businessName = (profile?['business_name'] ?? 'Ngam Business').toString();
    if (bizId == _businessId && _sub != null) return;

    _businessId = bizId;
    _sub?.cancel();

    MerchantDisputeService.fetchBusinessDisputes(bizId).then((rows) {
      if (!mounted) return;
      _applyRows(rows);
    });

    _sub = MerchantDisputeService.watchBusinessDisputes(bizId).listen(
      (rows) {
        if (!mounted) return;
        _applyRows(rows);
      },
      onError: (_) {
        if (mounted) setState(() => _isLoading = false);
      },
    );
  }

  void _applyRows(List<MerchantDisputeCase> rows) {
    final activeCount = rows.where((d) => !d.isResolved).length;
    setState(() {
      _disputes = rows;
      _isLoading = false;
    });
    widget.onOpenCountChanged?.call(activeCount);
  }

  Future<void> _refresh() async {
    final bizId = _businessId;
    if (bizId == null || bizId.isEmpty) return;
    final rows = await MerchantDisputeService.fetchBusinessDisputes(bizId);
    if (mounted) _applyRows(rows);
  }

  List<MerchantDisputeCase> get _filtered {
    switch (_filterIndex) {
      case 0:
        return _disputes.where((d) => !d.isResolved).toList();
      case 1:
        return _disputes.where((d) => d.isResolved).toList();
      default:
        return _disputes;
    }
  }

  ({String label, Color color}) _statusMeta(String status, bool isDark) {
    switch (status) {
      case 'open':
        return (
          label: 'customers_hub.disputes_status_open'.tr(),
          color: NgamSurfaceTokens.readableAccent(const Color(0xFFF59E0B), isDark),
        );
      case 'responded':
        return (
          label: 'customers_hub.disputes_status_responded'.tr(),
          color: const Color(0xFF42A5F5),
        );
      case 'escalated':
        return (
          label: 'customers_hub.disputes_status_escalated'.tr(),
          color: const Color(0xFFEF4444),
        );
      case 'under_review':
        return (
          label: 'customers_hub.disputes_status_under_review'.tr(),
          color: NgamSurfaceTokens.readableAccent(const Color(0xFFA78BFA), isDark),
        );
      case 'resolved_refund':
        return (
          label: 'customers_hub.disputes_status_resolved_refund'.tr(),
          color: NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark),
        );
      case 'resolved_partial':
        return (
          label: 'customers_hub.disputes_status_resolved_partial'.tr(),
          color: NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark),
        );
      case 'resolved_rejected':
        return (
          label: 'customers_hub.disputes_status_resolved_rejected'.tr(),
          color: NgamSurfaceTokens.textSecondary(isDark),
        );
      case 'withdrawn':
        return (
          label: 'customers_hub.disputes_status_withdrawn'.tr(),
          color: NgamSurfaceTokens.textMuted(isDark),
        );
      default:
        return (
          label: status.toUpperCase(),
          color: NgamSurfaceTokens.textSecondary(isDark),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeCount = _disputes.where((d) => !d.isResolved).length;
    final filters = [
      ('customers_hub.disputes_filter_active'.tr(), activeCount),
      ('customers_hub.disputes_filter_resolved'.tr(), 0),
      ('customers_hub.disputes_filter_all'.tr(), 0),
    ];
    final items = _filtered;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: filters.length,
            itemBuilder: (ctx, idx) {
              final isSel = idx == _filterIndex;
              final (label, count) = filters[idx];
              return GestureDetector(
                onTap: () => setState(() => _filterIndex = idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: isSel
                        ? const LinearGradient(
                            colors: [Color(0xFF42A5F5), Color(0xFF2563EB)],
                          )
                        : null,
                    color: isSel ? null : NgamSurfaceTokens.cardBg(isDark),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSel
                          ? Colors.transparent
                          : NgamSurfaceTokens.border(isDark),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: isSel
                              ? Colors.white
                              : NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      if (idx == 0 && count > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: isSel
                                ? Colors.white.withValues(alpha: 0.25)
                                : const Color(0xFFF59E0B),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: items.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          padding: const EdgeInsets.only(top: 64, bottom: 104),
                          children: [
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981)
                                            .withValues(alpha: 0.12),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const HugeIcon(
                                        icon: HugeIcons.strokeRoundedShield01,
                                        color: Color(0xFF10B981),
                                        size: 34,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      'customers_hub.disputes_empty_title'.tr(),
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textPrimary(isDark),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'customers_hub.disputes_empty_desc'.tr(),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textMuted(isDark),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          padding: const EdgeInsets.only(bottom: 104),
                          itemCount: items.length,
                          itemBuilder: (ctx, i) => _buildDisputeCard(items[i], isDark),
                        ),
                ),
        ),
      ],
    );
  }

  Widget _buildDisputeCard(MerchantDisputeCase d, bool isDark) {
    final st = _statusMeta(d.status, isDark);
    final isBooking = d.targetType.toLowerCase() == 'booking';
    final typeLabel = isBooking
        ? 'customers_hub.disputes_type_booking'.tr()
        : 'customers_hub.disputes_type_order'.tr();
    final createdStr = DateFormat('dd MMM yyyy, HH:mm').format(d.createdAt);

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MerchantDisputeRoomPage(
              initialDispute: d,
              businessName: _businessName,
            ),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(isDark),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  ),
                  child: Text(
                    d.caseNumber,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(
                        icon: isBooking
                            ? HugeIcons.strokeRoundedCalendar03
                            : HugeIcons.strokeRoundedInvoice01,
                        color: const Color(0xFF42A5F5),
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        typeLabel,
                        style: const TextStyle(
                          color: Color(0xFF42A5F5),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: st.color.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    st.label,
                    style: TextStyle(
                      color: st.color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              d.customerName,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (d.reasonText.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                d.reasonText.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${'customers_hub.disputes_claim_label'.tr()}: RM ${d.requestedRefundAmount.toStringAsFixed(2)}',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        !d.isResolved && d.businessResponseDeadline != null
                            ? 'customers_hub.disputes_deadline_label'.tr(
                                args: [
                                  DateFormat('dd MMM, HH:mm')
                                      .format(d.businessResponseDeadline!),
                                ],
                              )
                            : createdStr,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'customers_hub.disputes_open_room'.tr(),
                        style: const TextStyle(
                          color: Color(0xFF42A5F5),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowRight01,
                        color: Color(0xFF42A5F5),
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
