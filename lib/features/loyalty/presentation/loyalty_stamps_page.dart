import 'package:easy_localization/easy_localization.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../data/loyalty_service.dart';
import '../models/loyalty_model.dart';
import '../../settings/data/business_service.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_switch.dart';

class LoyaltyStampsPage extends StatefulWidget {
  const LoyaltyStampsPage({super.key});

  @override
  State<LoyaltyStampsPage> createState() => _LoyaltyStampsPageState();
}

class _LoyaltyStampsPageState extends State<LoyaltyStampsPage> {
  final LoyaltyService _service = LoyaltyService();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();

  LoyaltyProgramModel? _program;
  List<CustomerLoyaltyCardModel> _cards = [];
  bool _loading = true;
  String _filter = 'all'; // 'all' | 'ready' | 'active'

  // Tetapan Keahlian & Mod Ganjaran (disimpan dalam businesses.operating_hours)
  String? _businessId;
  Map<String, dynamic> _operatingHours = {};
  bool _enableMembership = false;
  String _membershipMode = 'stamps'; // 'member_only' | 'stamps' | 'points'
  bool _savingMembership = false;
  final TextEditingController _pointsPerRmCtrl = TextEditingController(text: '1');
  final TextEditingController _pointsRedeemCtrl = TextEditingController(text: '20');

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _pointsPerRmCtrl.dispose();
    _pointsRedeemCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final prog = await _service.fetchProgram();
    final cards = await _service.fetchCustomerCards();

    try {
      final profile = await BusinessService().getBusinessProfile();
      if (profile != null) {
        _businessId = profile['id']?.toString();
        final rawOh = profile['operating_hours'];
        if (rawOh is Map) {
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
      final updatedOh = Map<String, dynamic>.from(_operatingHours)
        ..['enable_membership'] = _enableMembership
        ..['membership_mode'] = _membershipMode
        ..['points_per_rm'] = (int.tryParse(_pointsPerRmCtrl.text.trim()) ?? 1).clamp(1, 100)
        ..['points_redeem_rate'] = (int.tryParse(_pointsRedeemCtrl.text.trim()) ?? 20).clamp(1, 1000);

      await Supabase.instance.client
          .from('businesses')
          .update({'operating_hours': updatedOh})
          .eq('id', _businessId!);

      _operatingHours = updatedOh;
      await BusinessService().getBusinessProfile(forceRefresh: true);
      if (mounted && showToast) {
        showGlassToast(context, 'Tetapan keahlian & ganjaran disimpan!');
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal simpan tetapan: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _savingMembership = false);
    }
  }

  List<CustomerLoyaltyCardModel> get _filteredCards {
    if (_filter == 'ready') {
      return _cards.where((c) => c.isRewardReady).toList();
    }
    if (_filter == 'active') {
      return _cards.where((c) => !c.isRewardReady).toList();
    }
    return _cards;
  }

  Future<void> _chopStampQuick() async {
    final phone = _phoneCtrl.text.trim();
    if (phone.isEmpty) {
      showGlassToast(context, 'Sila masukkan nombor telefon pelanggan', isError: true);
      return;
    }

    FocusScope.of(context).unfocus();
    final name = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : null;
    _phoneCtrl.clear();
    _nameCtrl.clear();

    try {
      final updated = await _service.chopStamp(
        customerPhone: phone,
        customerName: name,
      );

      await _loadData();

      if (!mounted) return;
      if (updated.isRewardReady) {
        showGlassToast(
          context,
          'Tahniah! ${updated.customerName} telah capai ${updated.totalStampsRequired} cop & layak tebus ganjaran!',
          customColor: const Color(0xFF10B981),
        );
      } else {
        showGlassToast(
          context,
          '1 Cop Berjaya Diberikan kepada ${updated.customerName}! (${updated.currentStamps}/${updated.totalStampsRequired})',
          customColor: const Color(0xFF42A5F5),
        );
      }
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Ralat: $e', isError: true);
    }
  }

  Future<void> _redeemReward(CustomerLoyaltyCardModel card) async {
    try {
      await _service.redeemReward(card.id);
      await _loadData();
      if (!mounted) return;
      showGlassToast(
        context,
        'Ganjaran ${card.customerName} berjaya ditebus!',
        customColor: const Color(0xFF44CF6C),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Ralat: $e', isError: true);
    }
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
                      'Tetapan Program Kad Cop Digital',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'loyalty.modal_subtitle'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 16),

                    _buildField('Nama Program Kad Cop', titleCtrl, isDark),
                    const SizedBox(height: 12),

                    Text(
                      'Jumlah Cop Untuk Tebus Ganjaran',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [5, 8, 10].map((count) {
                        final isSel = totalStamps == count;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              '$count Cop',
                              style: TextStyle(
                                color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            selected: isSel,
                            selectedColor: const Color(0xFF42A5F5),
                            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            side: BorderSide(
                              color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                            ),
                            onSelected: (val) {
                              if (val) setMState(() => totalStamps = count);
                            },
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),

                    _buildField('Ganjaran Bila Penuh Cop', rewardCtrl, isDark, hint: 'cth: Percuma 1x Haircut'),
                    const SizedBox(height: 12),
                    _buildField('Min. Belanja Bagi Setiap Cop (RM)', minSpendCtrl, isDark),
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
                            minSpendPerStamp: double.tryParse(minSpendCtrl.text) ?? _program!.minSpendPerStamp,
                          );

                          await _service.saveProgram(updated);
                          setState(() => _program = updated);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) showGlassToast(context, 'Program Kad Cop dikemas kini');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Simpan Tetapan Program', style: TextStyle(fontWeight: FontWeight.bold)),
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
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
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
      title: 'Keahlian & Ganjaran',
      subtitle: 'Keahlian kedai, kad cop & mata ganjaran',
      actionItems: [
        if (_enableMembership && _membershipMode == 'stamps')
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedSettings01,
            tooltip: 'Tetapan Program Cop',
            onTap: _openProgramSettingsModal,
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)))
          : SingleChildScrollView(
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
                  ] else if (_membershipMode == 'points') ...[
                    _buildPointsConfigCard(isDark),
                  ] else ...[
                    // Mod Kad Cop (Stamps)
                    _buildProgramHero(isDark),
                    const SizedBox(height: 16),
                    _buildQuickChopSection(isDark),
                    const SizedBox(height: 20),
                    _buildFilterChips(isDark),
                    const SizedBox(height: 14),
                    if (_filteredCards.isEmpty)
                      _buildEmptyState(isDark)
                    else
                      ..._filteredCards.map((c) => _buildCustomerCard(c, isDark)),
                  ],
                ],
              ),
            ),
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
                      'Aktifkan Keahlian Kedai',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Papar butang Sertai Ahli pada halaman kedai',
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
              'Pilih Mod Ganjaran Kedai',
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _buildModeOption(
                    value: 'member_only',
                    title: 'Ahli Sahaja',
                    subtitle: 'Baucar khas',
                    icon: HugeIcons.strokeRoundedTicket02,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeOption(
                    value: 'stamps',
                    title: 'Kad Cop',
                    subtitle: 'Ikut kunjungan',
                    icon: HugeIcons.strokeRoundedGift,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeOption(
                    value: 'points',
                    title: 'Mata Poin',
                    subtitle: 'Ikut belanja',
                    icon: HugeIcons.strokeRoundedCoins01,
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeOption({
    required String value,
    required String title,
    required String subtitle,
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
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
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
              size: 19,
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? (isDark ? Colors.white : const Color(0xFF1D4ED8))
                    : NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? NgamSurfaceTokens.textSecondary(isDark)
                    : NgamSurfaceTokens.textMuted(isDark),
                fontSize: 9.5,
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
          HugeIcon(icon: HugeIcons.strokeRoundedCrown02, color: NgamSurfaceTokens.iconMuted(isDark), size: 32),
          const SizedBox(height: 10),
          Text(
            'Keahlian Kedai Tidak Aktif',
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hidupkan suis di atas untuk membenarkan pelanggan mendaftar ahli di halaman kedai anda.',
            textAlign: TextAlign.center,
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberOnlyInfoCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: Color(0xFF10B981), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mod Keahlian Sahaja Aktif',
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
            'Pelanggan boleh daftar jadi ahli kedai anda secara 1-klik untuk menebus Baucar "Ahli Sahaja" & direkod dalam Wawasan Pelanggan tanpa perlu kad cop atau mata poin.',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5, height: 1.45),
          ),
          const SizedBox(height: 12),
          Text(
            'Jumlah Ahli Berdaftar: ${_cards.length}',
            style: const TextStyle(color: Color(0xFF42A5F5), fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildPointsConfigCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedCoins01, color: Color(0xFFF59E0B), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tetapan Mata Ganjaran Kedai (Points)',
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
            'Sesuai untuk kedai runcit, farmasi & F&B. Pelanggan kumpul poin mengikut jumlah perbelanjaan.',
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildPointsInput('Poin Setiap RM 1', _pointsPerRmCtrl, '1', isDark),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildPointsInput('Poin = RM 1 Diskaun', _pointsRedeemCtrl, '20', isDark),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _savingMembership ? null : () => _saveMembershipSettings(),
              child: Text(
                _savingMembership ? 'Menyimpan...' : 'Simpan Kadar Mata Ganjaran',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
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
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
      ],
    );
  }

  Widget _buildProgramHero(bool isDark) {
    if (_program == null) return const SizedBox.shrink();
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  const Color(0xFF6366F1).withValues(alpha: 0.25),
                  const Color(0xFF1E1E1E),
                ]
              : [
                  const Color(0xFF6366F1).withValues(alpha: 0.12),
                  Colors.white,
                ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.4 : 0.25)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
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
                  Text(
                    _program!.title,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'PROGRAM AKTIF',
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
                    'Kumpul ${_program!.totalStamps} Cop = ${_program!.rewardTitle}',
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Min. Belanja: RM ${_program!.minSpendPerStamp.toStringAsFixed(2)} / cop',
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
              ),
              Text(
                '${_cards.length} Kad Dikeluarkan',
                style: const TextStyle(color: Color(0xFF42A5F5), fontSize: 12, fontWeight: FontWeight.bold),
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
              Text(
                'Beri Cop Pelanggan di Kaunter',
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'No. Telefon Pelanggan',
                    hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    prefixIcon: HugeIcon(
                      icon: HugeIcons.strokeRoundedCall,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 18,
                    ),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _nameCtrl,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Nama (Pilihan)',
                    hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _chopStampQuick,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedTaskAdd01, size: 18),
              label: const Text('+ Beri 1 Cop Sekarang', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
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
    final readyCount = _cards.where((c) => c.isRewardReady).length;

    return Row(
      children: [
        _buildFilterChip('all', 'Semua (${_cards.length})', isDark),
        const SizedBox(width: 8),
        _buildFilterChip('ready', 'Sedia Ditebus ($readyCount)', isDark, highlight: readyCount > 0),
        const SizedBox(width: 8),
        _buildFilterChip('active', 'Sedang Kumpul', isDark),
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
          color: isSel ? Colors.white : (highlight ? emeraldAccent : NgamSurfaceTokens.textSecondary(isDark)),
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
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.customerName,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    card.customerPhone,
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                  ),
                ],
              ),
              if (card.isRewardReady)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF10B981)),
                  ),
                  child: Text(
                    'SEDIA DITEBUS',
                    style: TextStyle(color: emeraldAccent, fontSize: 11, fontWeight: FontWeight.w900),
                  ),
                )
              else
                Text(
                  'Lagi ${card.stampsRemaining} cop',
                  style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.bold),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // Visual Stamp Circles Row!
          _buildStampCirclesRow(card, isDark),
          const SizedBox(height: 14),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Terakhir dicop: ${DateFormat("d MMM yyyy").format(card.lastStampedAt)} • Ditebus: ${card.totalRewardsRedeemed}x',
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
              ),

              if (card.isRewardReady)
                ElevatedButton.icon(
                  onPressed: () => _redeemReward(card),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedGift, size: 16),
                  label: const Text('Tebus Ganjaran', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: () async {
                    await _service.chopStamp(customerPhone: card.customerPhone);
                    await _loadData();
                    if (mounted) showGlassToast(context, '+1 Cop ditambahkan!');
                  },
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 14),
                  label: const Text('+1 Cop', style: TextStyle(fontSize: 11)),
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
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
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
                    )
                  ]
                : null,
          ),
          child: Center(
            child: isStamped
                ? HugeIcon(
                    icon: isRewardSlot ? HugeIcons.strokeRoundedGift : HugeIcons.strokeRoundedTick01,
                    color: Colors.white,
                    size: 22,
                  )
                : Text(
                    '${index + 1}',
                    style: TextStyle(
                      color: isRewardSlot ? const Color(0xFFF59E0B) : NgamSurfaceTokens.textMuted(isDark),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
          ),
        );
      }),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedSparkles, color: NgamSurfaceTokens.iconMuted(isDark), size: 56),
          const SizedBox(height: 12),
          Text(
            'Tiada Kad Cop Pelanggan',
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Gunakan borang di atas untuk beri cop pertama kepada pelanggan',
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
          ),
        ],
      ),
    );
  }
}
