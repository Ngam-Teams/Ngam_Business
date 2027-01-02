import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/camera_cleanup.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_switch.dart';
import '../../settings/data/business_service.dart';
import '../data/loyalty_service.dart';
import '../models/loyalty_model.dart';

class LoyaltyStampsPage extends StatefulWidget {
  const LoyaltyStampsPage({super.key});

  @override
  State<LoyaltyStampsPage> createState() => _LoyaltyStampsPageState();
}

class _LoyaltyStampsPageState extends State<LoyaltyStampsPage> {
  final LoyaltyService _service = LoyaltyService();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  // Points counter controllers
  final TextEditingController _pointsIdentifierCtrl = TextEditingController();
  final TextEditingController _pointsAmountCtrl = TextEditingController();
  bool _pointsBySpend = true; // true = By Spend (RM), false = Direct Points

  // Member Club check-in controllers
  final TextEditingController _checkinIdentifierCtrl = TextEditingController();
  final TextEditingController _checkinSpendCtrl = TextEditingController();

  LoyaltyProgramModel? _program;
  List<CustomerLoyaltyCardModel> _cards = [];
  bool _loading = true;
  bool _busyAction = false;
  String _filter = 'all'; // 'all' | 'ready' | 'active'
  String _searchQuery = '';

  // Membership & reward mode settings (stored inside business_settings.operating_hours)
  String? _businessId;
  Map<String, dynamic> _operatingHours = {};
  bool _enableMembership = false;
  String _membershipMode = 'stamps'; // 'member_only' | 'stamps' | 'points'
  bool _savingMembership = false;
  final TextEditingController _pointsPerRmCtrl = TextEditingController(text: '1');
  final TextEditingController _pointsRedeemCtrl = TextEditingController(text: '20');

  int get _pointsPerRm => (int.tryParse(_pointsPerRmCtrl.text.trim()) ?? 1).clamp(1, 100);
  int get _pointsRedeemRate => (int.tryParse(_pointsRedeemCtrl.text.trim()) ?? 20).clamp(1, 1000);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    _pointsIdentifierCtrl.dispose();
    _pointsAmountCtrl.dispose();
    _checkinIdentifierCtrl.dispose();
    _checkinSpendCtrl.dispose();
    _pointsPerRmCtrl.dispose();
    _pointsRedeemCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _loading = true);
    final prog = await _service.fetchProgram();
    final cards = await _service.fetchCustomerCards();

    try {
      final profile = await BusinessService().getBusinessProfile();
      if (profile != null) {
        _businessId = profile['id']?.toString();
        final settings = profile['settings'];
        final rawOh = (settings is Map && settings['operating_hours'] is Map)
            ? settings['operating_hours'] as Map
            : null;
        if (rawOh != null) {
          _operatingHours = Map<String, dynamic>.from(rawOh);
        }
        _enableMembership = _operatingHours['enable_membership'] == true;
        final mode = (_operatingHours['membership_mode'] ?? 'stamps').toString();
        _membershipMode = ['member_only', 'stamps', 'points'].contains(mode) ? mode : 'stamps';
        final ppr = (_operatingHours['points_per_rm'] as num?)?.toInt() ?? 1;
        final prr = (_operatingHours['points_redeem_rate'] as num?)?.toInt() ?? 20;
        _pointsPerRmCtrl.text = '$ppr';
        _pointsRedeemCtrl.text = '$prr';
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _program = prog;
        _cards = cards;
        _loading = false;
      });
    }
  }

  Future<void> _saveMembershipSettings({bool showToast = true}) async {
    if (_businessId == null || _businessId!.isEmpty || _savingMembership) return;
    setState(() => _savingMembership = true);
    try {
      final latestSettings = BusinessService.cachedProfile?['settings'];
      final baseOh = (latestSettings is Map && latestSettings['operating_hours'] is Map)
          ? Map<String, dynamic>.from(latestSettings['operating_hours'] as Map)
          : Map<String, dynamic>.from(_operatingHours);

      final updatedOh = <String, dynamic>{
        ...baseOh,
        'enable_membership': _enableMembership,
        'membership_mode': _membershipMode,
        'points_per_rm': _pointsPerRm,
        'points_redeem_rate': _pointsRedeemRate,
      };

      await BusinessService().saveBusinessSettings(_businessId!, {
        'operating_hours': updatedOh,
      });

      _operatingHours = updatedOh;
      await BusinessService().getBusinessProfile(forceRefresh: true);
      if (mounted && showToast) {
        showGlassToast(context, 'loyalty.settings_saved'.tr());
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(
          context,
          'loyalty.settings_save_failed'.tr(args: [e.toString()]),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _savingMembership = false);
    }
  }

  List<CustomerLoyaltyCardModel> get _searchedCards {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _cards;
    return _cards.where((c) {
      return c.customerName.toLowerCase().contains(q) ||
          c.customerPhone.toLowerCase().contains(q) ||
          c.displayCode.toLowerCase().contains(q);
    }).toList();
  }

  List<CustomerLoyaltyCardModel> get _filteredStampCards {
    final base = _searchedCards;
    if (_filter == 'ready') return base.where((c) => c.isRewardReady).toList();
    if (_filter == 'active') return base.where((c) => !c.isRewardReady).toList();
    return base;
  }

  /// Opens camera scanner sheet to capture the customer's Universal Ngam Pass QR
  Future<void> _openCustomerQrScanner(TextEditingController targetCtrl) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scannerCtrl = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
    );
    bool handled = false;

    String? scanned;
    try {
      scanned = await showGlassModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) {
          return PopScope(
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) {
                scannerCtrl.stop().catchError((_) {});
                stopAllWebCameraStreams(scheduleDelayedSweep: true);
              }
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'loyalty.scan_qr_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'loyalty.scan_qr_subtitle'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox(
                        height: 280,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MobileScanner(
                              controller: scannerCtrl,
                              onDetect: (capture) async {
                                if (handled) return;
                                for (final barcode in capture.barcodes) {
                                  final val = barcode.rawValue?.trim();
                                  if (val != null && val.isNotEmpty) {
                                    handled = true;
                                    try {
                                      await scannerCtrl.stop();
                                    } catch (_) {}
                                    stopAllWebCameraStreams(scheduleDelayedSweep: true);
                                    if (ctx.mounted) Navigator.of(ctx).pop(val);
                                    break;
                                  }
                                }
                              },
                            ),
                            Center(
                              child: Container(
                                width: 190,
                                height: 190,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: const Color(0xFF42A5F5), width: 2.5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } finally {
      try {
        await scannerCtrl.stop();
      } catch (_) {}
      try {
        await scannerCtrl.dispose();
      } catch (_) {}
      stopAllWebCameraStreams(scheduleDelayedSweep: true);
    }

    if (scanned != null && scanned.isNotEmpty && mounted) {
      targetCtrl.text = scanned;
      showGlassToast(
        context,
        'loyalty.qr_scanned_toast'.tr(),
        customColor: const Color(0xFF42A5F5),
      );
      setState(() {});
    }
  }

  Future<void> _chopStampQuick() async {
    final identifier = _phoneCtrl.text.trim();
    if (identifier.isEmpty) {
      showGlassToast(context, 'loyalty.phone_required'.tr(), isError: true);
      return;
    }
    if (_busyAction) return;

    FocusScope.of(context).unfocus();
    final name = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : null;
    setState(() => _busyAction = true);

    try {
      final updated = await _service.chopStamp(
        customerPhone: identifier,
        customerName: name,
      );
      _phoneCtrl.clear();
      _nameCtrl.clear();
      await _loadData();

      if (!mounted) return;
      if (updated.isRewardReady) {
        showGlassToast(
          context,
          'loyalty.reward_unlocked_toast'.tr(
            args: [updated.customerName, updated.totalStampsRequired.toString()],
          ),
          customColor: const Color(0xFF10B981),
        );
      } else {
        showGlassToast(
          context,
          'loyalty.stamp_given_toast'.tr(
            args: [
              updated.customerName,
              updated.currentStamps.toString(),
              updated.totalStampsRequired.toString(),
            ],
          ),
          customColor: const Color(0xFF42A5F5),
        );
      }
    } catch (e) {
      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.error_toast'.tr(args: [e.toString()]),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _redeemReward(CustomerLoyaltyCardModel card) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      await _service.redeemReward(card.id);
      await _loadData();
      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.reward_redeemed_toast'.tr(args: [card.customerName]),
        customColor: const Color(0xFF44CF6C),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.error_toast'.tr(args: [e.toString()]),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _awardPointsQuick() async {
    final identifier = _pointsIdentifierCtrl.text.trim();
    if (identifier.isEmpty) {
      showGlassToast(context, 'loyalty.phone_required'.tr(), isError: true);
      return;
    }

    final rawVal = double.tryParse(_pointsAmountCtrl.text.trim()) ?? 0.0;
    if (rawVal <= 0) {
      showGlassToast(context, 'loyalty.points_amount_required'.tr(), isError: true);
      return;
    }
    if (_busyAction) return;

    FocusScope.of(context).unfocus();
    setState(() => _busyAction = true);

    try {
      final result = await _service.awardPoints(
        identifier: identifier,
        spendRm: _pointsBySpend ? rawVal : 0.0,
        points: _pointsBySpend ? null : rawVal.floor(),
      );
      _pointsIdentifierCtrl.clear();
      _pointsAmountCtrl.clear();
      await _loadData();

      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.points_awarded_toast'.tr(
          args: [
            result.pointsAwarded.toString(),
            result.card.customerName,
            result.card.pointsBalance.toString(),
          ],
        ),
        customColor: const Color(0xFFF59E0B),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.error_toast'.tr(args: [e.toString()]),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  void _openRedeemPointsModal(CustomerLoyaltyCardModel card) {
    final ptsCtrl = TextEditingController(
      text: card.pointsBalance >= _pointsRedeemRate
          ? _pointsRedeemRate.toString()
          : card.pointsBalance.toString(),
    );
    final estAvailRm = (card.pointsBalance / _pointsRedeemRate).toStringAsFixed(2);

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setMState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final typedPts = int.tryParse(ptsCtrl.text.trim()) ?? 0;
            final discountRm = (typedPts / _pointsRedeemRate).toStringAsFixed(2);

            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 18,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 22,
              ),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.handleColor(isDark),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'loyalty.redeem_points_title'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${card.customerName} · ${'loyalty.redeem_points_available'.tr(args: [card.pointsBalance.toString(), estAvailRm])}',
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'loyalty.redeem_points_input_label'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: ptsCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setMState(() {}),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: NgamSurfaceTokens.subCardBg(isDark),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mult in [1, 2, 5])
                        if (_pointsRedeemRate * mult <= card.pointsBalance)
                          ActionChip(
                            label: Text(
                              '${_pointsRedeemRate * mult} pts (RM ${mult.toStringAsFixed(0)})',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            onPressed: () {
                              ptsCtrl.text = '${_pointsRedeemRate * mult}';
                              setMState(() {});
                            },
                          ),
                      if (card.pointsBalance > 0)
                        ActionChip(
                          label: Text(
                            'Max (${card.pointsBalance})',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          onPressed: () {
                            ptsCtrl.text = '${card.pointsBalance}';
                            setMState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'loyalty.redeem_points_discount_preview'.tr(args: [discountRm]),
                      style: const TextStyle(
                        color: Color(0xFFF59E0B),
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () async {
                        final pts = int.tryParse(ptsCtrl.text.trim()) ?? 0;
                        if (pts <= 0 || pts > card.pointsBalance) {
                          showGlassToast(
                            ctx,
                            'loyalty.redeem_points_invalid'.tr(
                              args: [card.pointsBalance.toString()],
                            ),
                            isError: true,
                          );
                          return;
                        }
                        try {
                          await _service.redeemPoints(cardId: card.id, points: pts);
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadData();
                          if (mounted) {
                            showGlassToast(
                              context,
                              'loyalty.points_redeemed_toast'.tr(
                                args: [
                                  pts.toString(),
                                  (pts / _pointsRedeemRate).toStringAsFixed(2),
                                  card.customerName,
                                ],
                              ),
                              customColor: const Color(0xFF10B981),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            showGlassToast(
                              ctx,
                              'loyalty.error_toast'.tr(args: [e.toString()]),
                              isError: true,
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        'loyalty.redeem_points_confirm_btn'.tr(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _recordVisitQuick() async {
    final identifier = _checkinIdentifierCtrl.text.trim();
    if (identifier.isEmpty) {
      showGlassToast(context, 'loyalty.phone_required'.tr(), isError: true);
      return;
    }
    if (_busyAction) return;

    FocusScope.of(context).unfocus();
    final spend = double.tryParse(_checkinSpendCtrl.text.trim()) ?? 0.0;
    setState(() => _busyAction = true);

    try {
      final updated = await _service.recordMemberVisit(
        identifier: identifier,
        spendRm: spend,
      );
      _checkinIdentifierCtrl.clear();
      _checkinSpendCtrl.clear();
      await _loadData();

      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.visit_recorded_toast'.tr(
          args: [updated.customerName, updated.totalVisits.toString()],
        ),
        customColor: const Color(0xFF10B981),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(
        context,
        'loyalty.error_toast'.tr(args: [e.toString()]),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  void _openTierPickerModal(CustomerLoyaltyCardModel card) {
    final tiers = [
      ('Member', 'loyalty.tier_member'.tr(), const Color(0xFF42A5F5)),
      ('Silver VIP', 'loyalty.tier_silver_vip'.tr(), const Color(0xFF94A3B8)),
      ('Gold VIP', 'loyalty.tier_gold_vip'.tr(), const Color(0xFFF59E0B)),
    ];

    showGlassModalBottomSheet(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.handleColor(isDark),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '${'loyalty.change_tier_title'.tr()} · ${card.customerName}',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                for (final (value, label, color) in tiers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: card.tier == value ? color : NgamSurfaceTokens.border(isDark),
                          width: card.tier == value ? 1.5 : 1,
                        ),
                      ),
                      tileColor: card.tier == value
                          ? color.withValues(alpha: 0.12)
                          : NgamSurfaceTokens.subCardBg(isDark),
                      leading: HugeIcon(
                        icon: HugeIcons.strokeRoundedCrown02,
                        color: color,
                        size: 20,
                      ),
                      title: Text(
                        label,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      trailing: card.tier == value
                          ? HugeIcon(
                              icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                              color: color,
                              size: 20,
                            )
                          : null,
                      onTap: () async {
                        try {
                          await _service.updateMemberTier(cardId: card.id, tier: value);
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadData();
                          if (mounted) {
                            showGlassToast(
                              context,
                              'loyalty.tier_updated_toast'.tr(args: [card.customerName, label]),
                              customColor: color,
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            showGlassToast(
                              ctx,
                              'loyalty.error_toast'.tr(args: [e.toString()]),
                              isError: true,
                            );
                          }
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openProgramSettingsModal() {
    if (_program == null) return;
    final titleCtrl = TextEditingController(text: _program!.title);
    final rewardCtrl = TextEditingController(text: _program!.rewardTitle);
    final minSpendCtrl = TextEditingController(text: _program!.minSpendPerStamp.toStringAsFixed(2));
    int totalStamps = _program!.totalStamps;

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setMState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'loyalty.program_settings_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'loyalty.modal_subtitle'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 18),
                    _buildField('loyalty.card_title'.tr(), titleCtrl, isDark),
                    const SizedBox(height: 12),
                    _buildField(
                      'loyalty.reward_item'.tr(),
                      rewardCtrl,
                      isDark,
                      hint: 'loyalty.reward_hint'.tr(),
                    ),
                    const SizedBox(height: 12),
                    _buildField('loyalty.min_spend_label'.tr(), minSpendCtrl, isDark),
                    const SizedBox(height: 14),
                    Text(
                      'loyalty.stamps_target'.tr(),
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
                      children: [5, 6, 8, 10].map((val) {
                        final isSel = totalStamps == val;
                        return ChoiceChip(
                          label: Text(
                            'loyalty.stamps_count_chip'.tr(args: [val.toString()]),
                            style: TextStyle(
                              color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 12,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFF42A5F5),
                          backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                          onSelected: (_) => setMState(() => totalStamps = val),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        onPressed: () async {
                          final updated = _program!.copyWith(
                            title: titleCtrl.text.trim(),
                            rewardTitle: rewardCtrl.text.trim(),
                            totalStamps: totalStamps,
                            minSpendPerStamp:
                                double.tryParse(minSpendCtrl.text) ?? _program!.minSpendPerStamp,
                          );

                          await _service.saveProgram(updated);
                          setState(() => _program = updated);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) showGlassToast(context, 'loyalty.program_updated'.tr());
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          'loyalty.save_program_btn'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildField(String label, TextEditingController ctrl, bool isDark, {String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'loyalty.page_title'.tr(),
      subtitle: 'loyalty.page_subtitle'.tr(),
      actionItems: [
        if (_enableMembership)
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedQrCode,
            tooltip: 'loyalty.scan_customer_qr_btn'.tr(),
            onTap: () {
              final target = _membershipMode == 'points'
                  ? _pointsIdentifierCtrl
                  : (_membershipMode == 'member_only' ? _checkinIdentifierCtrl : _phoneCtrl);
              _openCustomerQrScanner(target);
            },
          ),
        if (_enableMembership && _membershipMode == 'stamps')
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedSettings01,
            tooltip: 'loyalty.program_settings_tooltip'.tr(),
            onTap: _openProgramSettingsModal,
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)))
          : RefreshIndicator(
              onRefresh: _loadData,
              color: const Color(0xFF42A5F5),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 68, 16, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Master Membership Toggle + 3-Mode Selector
                    _buildMembershipModeCard(isDark),
                    const SizedBox(height: 16),

                    if (!_enableMembership) ...[
                      _buildMembershipDisabledNotice(isDark),
                    ] else if (_membershipMode == 'member_only') ...[
                      _buildMemberOnlyInfoCard(isDark),
                      const SizedBox(height: 16),
                      _buildQuickCheckInCard(isDark),
                      const SizedBox(height: 20),
                      _buildMemberSearchBar(isDark),
                      const SizedBox(height: 12),
                      Text(
                        'loyalty.members_directory_title'.tr(
                          args: [_searchedCards.length.toString()],
                        ),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_searchedCards.isEmpty)
                        _buildEmptyState(isDark, isSearch: _searchQuery.trim().isNotEmpty)
                      else
                        ..._searchedCards.map((c) => _buildMemberClubRow(c, isDark)),
                    ] else if (_membershipMode == 'points') ...[
                      _buildPointsConfigCard(isDark),
                      const SizedBox(height: 16),
                      _buildQuickAwardPointsCard(isDark),
                      const SizedBox(height: 20),
                      _buildMemberSearchBar(isDark),
                      const SizedBox(height: 12),
                      Text(
                        'loyalty.points_members_title'.tr(
                          args: [_searchedCards.length.toString()],
                        ),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_searchedCards.isEmpty)
                        _buildEmptyState(isDark, isSearch: _searchQuery.trim().isNotEmpty)
                      else
                        ..._searchedCards.map((c) => _buildPointsMemberCard(c, isDark)),
                    ] else ...[
                      // Digital Stamp Card Mode
                      _buildProgramHero(isDark),
                      const SizedBox(height: 16),
                      _buildQuickChopSection(isDark),
                      const SizedBox(height: 20),
                      _buildMemberSearchBar(isDark),
                      const SizedBox(height: 12),
                      _buildFilterChips(isDark),
                      const SizedBox(height: 14),
                      if (_filteredStampCards.isEmpty)
                        _buildEmptyState(isDark, isSearch: _searchQuery.trim().isNotEmpty)
                      else
                        ..._filteredStampCards.map((c) => _buildCustomerCard(c, isDark)),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildMemberSearchBar(bool isDark) {
    return Container(
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 14),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (val) => setState(() => _searchQuery = val),
        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
        decoration: InputDecoration(
          hintText: 'loyalty.search_member_hint'.tr(),
          hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
          prefixIcon: Padding(
            padding: const EdgeInsets.all(12),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedSearch01,
              color: NgamSurfaceTokens.iconMuted(isDark),
              size: 18,
            ),
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 16,
                  ),
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
      ),
    );
  }

  Widget _buildIdentifierInputWithQr({
    required TextEditingController controller,
    required bool isDark,
    Color accentColor = const Color(0xFF42A5F5),
  }) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'loyalty.identifier_hint'.tr(),
              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
              prefixIcon: Padding(
                padding: const EdgeInsets.all(11),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedCall,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                  size: 17,
                ),
              ),
              filled: true,
              fillColor: NgamSurfaceTokens.subCardBg(isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'loyalty.scan_customer_qr_btn'.tr(),
          child: Material(
            color: accentColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: () => _openCustomerQrScanner(controller),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accentColor.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedQrCode,
                      color: accentColor,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'loyalty.scan_customer_qr_btn'.tr(),
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMembershipModeCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const HugeIcon(
                  icon: HugeIcons.strokeRoundedCrown02,
                  color: Color(0xFFF59E0B),
                  size: 19,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'loyalty.enable_membership_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'loyalty.enable_membership_sub'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              NgamSwitch(
                value: _enableMembership,
                activeColor: const Color(0xFF10B981),
                onChanged: (val) {
                  setState(() => _enableMembership = val);
                  _saveMembershipSettings();
                },
              ),
            ],
          ),
          if (_enableMembership) ...[
            Divider(height: 24, color: NgamSurfaceTokens.divider(isDark)),
            Text(
              'loyalty.choose_mode_label'.tr(),
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildModeOption(
                      value: 'member_only',
                      title: 'loyalty.mode_member_only_title'.tr(),
                      icon: HugeIcons.strokeRoundedTicket02,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildModeOption(
                      value: 'stamps',
                      title: 'loyalty.mode_stamps_title'.tr(),
                      icon: HugeIcons.strokeRoundedGift,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildModeOption(
                      value: 'points',
                      title: 'loyalty.mode_points_title'.tr(),
                      icon: HugeIcons.strokeRoundedCoins01,
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeOption({
    required String value,
    required String title,
    required List<List<dynamic>> icon,
    required bool isDark,
  }) {
    final selected = _membershipMode == value;
    return GestureDetector(
      onTap: () {
        if (_membershipMode == value) return;
        setState(() => _membershipMode = value);
        _saveMembershipSettings();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.16 : 0.12)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
              size: 20,
            ),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? (isDark ? Colors.white : const Color(0xFF1D4ED8))
                    : NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMembershipDisabledNotice(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedCrown02,
            color: NgamSurfaceTokens.iconMuted(isDark),
            size: 32,
          ),
          const SizedBox(height: 10),
          Text(
            'loyalty.disabled_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'loyalty.disabled_sub'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // MEMBER CLUB MODE UI
  // ===========================================================================
  Widget _buildMemberOnlyInfoCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: Color(0xFF10B981),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'loyalty.member_only_active_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'loyalty.member_only_active_desc'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'loyalty.registered_members_count'.tr(args: [_cards.length.toString()]),
            style: const TextStyle(
              color: Color(0xFF42A5F5),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickCheckInCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedCrown02,
                color: Color(0xFF10B981),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'loyalty.quick_checkin_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildIdentifierInputWithQr(
            controller: _checkinIdentifierCtrl,
            isDark: isDark,
            accentColor: const Color(0xFF10B981),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _checkinSpendCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'loyalty.checkin_spend_optional_hint'.tr(),
              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
              filled: true,
              fillColor: NgamSurfaceTokens.subCardBg(isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _busyAction ? null : _recordVisitQuick,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
              label: Text(
                'loyalty.record_visit_btn'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberClubRow(CustomerLoyaltyCardModel card, bool isDark) {
    final tierColor = card.tier == 'Gold VIP'
        ? const Color(0xFFF59E0B)
        : (card.tier == 'Silver VIP' ? const Color(0xFF94A3B8) : const Color(0xFF42A5F5));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      card.customerPhone.isNotEmpty
                          ? '${card.customerPhone} · ${card.displayCode}'
                          : card.displayCode,
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => _openTierPickerModal(card),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: tierColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tierColor.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedCrown02, color: tierColor, size: 13),
                      const SizedBox(width: 4),
                      Text(
                        card.tier,
                        style: TextStyle(
                          color: tierColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'loyalty.member_visits_meta'.tr(
                    args: [card.totalVisits.toString(), card.totalSpent.toStringAsFixed(2)],
                  ),
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _busyAction
                    ? null
                    : () async {
                        setState(() => _busyAction = true);
                        try {
                          final updated = await _service.recordMemberVisit(
                            identifier: card.id,
                            spendRm: 0,
                          );
                          await _loadData();
                          if (mounted) {
                            showGlassToast(
                              context,
                              'loyalty.visit_recorded_toast'.tr(
                                args: [updated.customerName, updated.totalVisits.toString()],
                              ),
                              customColor: const Color(0xFF10B981),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            showGlassToast(
                              context,
                              'loyalty.error_toast'.tr(args: [e.toString()]),
                              isError: true,
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _busyAction = false);
                        }
                      },
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 14),
                label: Text(
                  'loyalty.plus_one_visit_btn'.tr(),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF10B981),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // POINTS REWARDS MODE UI
  // ===========================================================================
  Widget _buildPointsConfigCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedCoins01,
                color: Color(0xFFF59E0B),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'loyalty.points_config_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'loyalty.points_config_desc'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildPointsInput(
                  'loyalty.points_per_rm_label'.tr(),
                  _pointsPerRmCtrl,
                  '1',
                  isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildPointsInput(
                  'loyalty.points_redeem_label'.tr(),
                  _pointsRedeemCtrl,
                  '20',
                  isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _savingMembership ? null : () => _saveMembershipSettings(),
              child: Text(
                _savingMembership ? 'loyalty.saving'.tr() : 'loyalty.save_points_btn'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAwardPointsCard(bool isDark) {
    final typedVal = double.tryParse(_pointsAmountCtrl.text.trim()) ?? 0.0;
    final previewPts = _pointsBySpend ? (typedVal * _pointsPerRm).floor() : typedVal.floor();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedCoins01,
                color: Color(0xFFF59E0B),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'loyalty.quick_points_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildIdentifierInputWithQr(
            controller: _pointsIdentifierCtrl,
            isDark: isDark,
            accentColor: const Color(0xFFF59E0B),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ChoiceChip(
                label: Text(
                  'loyalty.quick_points_mode_spend'.tr(),
                  style: TextStyle(
                    color: _pointsBySpend ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                selected: _pointsBySpend,
                selectedColor: const Color(0xFFD97706),
                backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                onSelected: (_) => setState(() => _pointsBySpend = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(
                  'loyalty.quick_points_mode_direct'.tr(),
                  style: TextStyle(
                    color: !_pointsBySpend ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                selected: !_pointsBySpend,
                selectedColor: const Color(0xFFD97706),
                backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                onSelected: (_) => setState(() => _pointsBySpend = false),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _pointsAmountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 14.5,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              hintText: _pointsBySpend
                  ? 'loyalty.spend_amount_hint'.tr()
                  : 'loyalty.direct_points_hint'.tr(),
              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
              filled: true,
              fillColor: NgamSurfaceTokens.subCardBg(isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          if (previewPts > 0) ...[
            const SizedBox(height: 8),
            Text(
              'loyalty.points_preview_label'.tr(args: [previewPts.toString()]),
              style: const TextStyle(
                color: Color(0xFFF59E0B),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _busyAction ? null : _awardPointsQuick,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 18),
              label: Text(
                'loyalty.award_points_btn'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPointsMemberCard(CustomerLoyaltyCardModel card, bool isDark) {
    final estRm = (card.pointsBalance / _pointsRedeemRate).toStringAsFixed(2);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      card.customerPhone.isNotEmpty
                          ? '${card.customerPhone} · ${card.displayCode}'
                          : card.displayCode,
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'loyalty.points_balance_label'.tr(args: [card.pointsBalance.toString()]),
                    style: const TextStyle(
                      color: Color(0xFFF59E0B),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'loyalty.points_est_rm_label'.tr(args: [estRm]),
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    _pointsIdentifierCtrl.text =
                        card.customerPhone.isNotEmpty ? card.customerPhone : card.displayCode;
                    setState(() {});
                  },
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 14),
                  label: Text(
                    'loyalty.add_points_btn'.tr(),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFF59E0B),
                    side: const BorderSide(color: Color(0xFFF59E0B)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: card.pointsBalance > 0 ? () => _openRedeemPointsModal(card) : null,
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedGift, size: 15),
                  label: Text(
                    'loyalty.redeem_points_btn'.tr(),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPointsInput(String label, TextEditingController ctrl, String hint, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // DIGITAL STAMP CARD MODE UI
  // ===========================================================================
  Widget _buildProgramHero(bool isDark) {
    if (_program == null) return const SizedBox.shrink();
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF6366F1).withValues(alpha: 0.25), const Color(0xFF1E1E1E)]
              : [const Color(0xFF6366F1).withValues(alpha: 0.12), Colors.white],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.4 : 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.3 : 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedSparkles,
                        color: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _program!.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'loyalty.program_active_badge'.tr(),
                  style: TextStyle(color: emeraldAccent, fontSize: 10, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.subtleFill(isDark),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedGift, color: Color(0xFFF59E0B), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'loyalty.collect_stamps_banner'.tr(
                      args: [_program!.totalStamps.toString(), _program!.rewardTitle],
                    ),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'loyalty.min_spend_per_stamp_value'.tr(
                    args: [_program!.minSpendPerStamp.toStringAsFixed(2)],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'loyalty.cards_issued_count'.tr(args: [_cards.length.toString()]),
                style: const TextStyle(
                  color: Color(0xFF42A5F5),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickChopSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedTap01, color: Color(0xFF42A5F5), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'loyalty.quick_chop_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildIdentifierInputWithQr(
            controller: _phoneCtrl,
            isDark: isDark,
            accentColor: const Color(0xFF42A5F5),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameCtrl,
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'loyalty.customer_name_hint'.tr(),
              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
              filled: true,
              fillColor: NgamSurfaceTokens.subCardBg(isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _busyAction ? null : _chopStampQuick,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedTaskAdd01, size: 18),
              label: Text(
                'loyalty.award_stamp_btn'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips(bool isDark) {
    final readyCount = _searchedCards.where((c) => c.isRewardReady).length;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _buildFilterChip(
          'all',
          'loyalty.filter_all'.tr(args: [_searchedCards.length.toString()]),
          isDark,
        ),
        _buildFilterChip(
          'ready',
          'loyalty.filter_ready'.tr(args: [readyCount.toString()]),
          isDark,
          highlight: readyCount > 0,
        ),
        _buildFilterChip('active', 'loyalty.filter_active'.tr(), isDark),
      ],
    );
  }

  Widget _buildFilterChip(String key, String label, bool isDark, {bool highlight = false}) {
    final isSel = _filter == key;
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: isSel
              ? Colors.white
              : (highlight ? emeraldAccent : NgamSurfaceTokens.textSecondary(isDark)),
          fontSize: 12,
          fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      selected: isSel,
      selectedColor: highlight ? const Color(0xFF10B981) : const Color(0xFF42A5F5),
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      side: BorderSide(
        color: isSel
            ? Colors.transparent
            : (highlight ? const Color(0xFF10B981) : NgamSurfaceTokens.border(isDark)),
      ),
      onSelected: (val) {
        if (val) setState(() => _filter = key);
      },
    );
  }

  Widget _buildCustomerCard(CustomerLoyaltyCardModel card, bool isDark) {
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: card.isRewardReady
              ? const Color(0xFF10B981).withValues(alpha: 0.6)
              : NgamSurfaceTokens.border(isDark),
          width: card.isRewardReady ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      card.customerPhone.isNotEmpty
                          ? '${card.customerPhone} · ${card.displayCode}'
                          : card.displayCode,
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (card.isRewardReady)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF10B981)),
                  ),
                  child: Text(
                    'loyalty.ready_to_redeem_badge'.tr(),
                    style: TextStyle(color: emeraldAccent, fontSize: 11, fontWeight: FontWeight.w900),
                  ),
                )
              else
                Text(
                  'loyalty.stamps_remaining'.tr(args: [card.stampsRemaining.toString()]),
                  style: const TextStyle(
                    color: Color(0xFFF59E0B),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _buildStampCirclesRow(card, isDark),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'loyalty.last_stamped_meta'.tr(
                    args: [
                      DateFormat('d MMM yyyy').format(card.lastStampedAt),
                      card.totalRewardsRedeemed.toString(),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                ),
              ),
              const SizedBox(width: 8),
              if (card.isRewardReady)
                ElevatedButton.icon(
                  onPressed: _busyAction ? null : () => _redeemReward(card),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedGift, size: 16),
                  label: Text(
                    'loyalty.redeem_reward_btn'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: _busyAction
                      ? null
                      : () async {
                          setState(() => _busyAction = true);
                          try {
                            await _service.chopStamp(customerPhone: card.id);
                            await _loadData();
                            if (mounted) showGlassToast(context, 'loyalty.stamp_added_toast'.tr());
                          } catch (e) {
                            if (mounted) {
                              showGlassToast(
                                context,
                                'loyalty.error_toast'.tr(args: [e.toString()]),
                                isError: true,
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _busyAction = false);
                          }
                        },
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 14),
                  label: Text(
                    'loyalty.plus_one_stamp_btn'.tr(),
                    style: const TextStyle(fontSize: 11),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF42A5F5),
                    side: const BorderSide(color: Color(0xFF42A5F5)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStampCirclesRow(CustomerLoyaltyCardModel card, bool isDark) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: List.generate(card.totalStampsRequired, (index) {
          final isStamped = index < card.currentStamps;
          final isRewardSlot = index == card.totalStampsRequired - 1;

          return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isStamped
                  ? (isRewardSlot ? const Color(0xFFF59E0B) : const Color(0xFF42A5F5))
                  : NgamSurfaceTokens.subCardBg(isDark),
              shape: BoxShape.circle,
              border: Border.all(
                color: isStamped
                    ? Colors.white
                    : (isRewardSlot
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.5)
                        : NgamSurfaceTokens.borderStrong(isDark)),
                width: 1.5,
              ),
              boxShadow: isStamped
                  ? [
                      BoxShadow(
                        color: (isRewardSlot ? const Color(0xFFF59E0B) : const Color(0xFF42A5F5))
                            .withValues(alpha: 0.4),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: isStamped
                  ? HugeIcon(
                      icon: isRewardSlot
                          ? HugeIcons.strokeRoundedGift
                          : HugeIcons.strokeRoundedTick01,
                      color: Colors.white,
                      size: 22,
                    )
                  : Text(
                      '${index + 1}',
                      style: TextStyle(
                        color: isRewardSlot
                            ? const Color(0xFFF59E0B)
                            : NgamSurfaceTokens.textMuted(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark, {bool isSearch = false}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      alignment: Alignment.center,
      child: Column(
        children: [
          HugeIcon(
            icon: isSearch ? HugeIcons.strokeRoundedSearch01 : HugeIcons.strokeRoundedSparkles,
            color: NgamSurfaceTokens.iconMuted(isDark),
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            isSearch ? 'loyalty.no_matching_members'.tr() : 'loyalty.empty_cards_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (!isSearch) ...[
            const SizedBox(height: 4),
            Text(
              'loyalty.empty_cards_sub'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
