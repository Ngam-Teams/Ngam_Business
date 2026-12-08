import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../settings/data/business_service.dart';
import '../models/voucher_model.dart';
import '../data/voucher_service.dart';
import 'voucher_detail_page.dart';

// =============================================================================
// PromotionsPage — Pusat Kawalan E-Commerce Vouchers & Promotions
// =============================================================================

class PromotionsPage extends StatefulWidget {
  const PromotionsPage({super.key});

  @override
  State<PromotionsPage> createState() => _PromotionsPageState();
}

class _PromotionsPageState extends State<PromotionsPage> {
  final VoucherService _voucherService = VoucherService();
  final NumberFormat _currencyFmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

  int _selectedFilterIndex = 0;
  final List<String> _filters = [
    'Semua',
    'Aktif',
    'Akan Datang',
    'Tamat / Habis',
    'Dinyahaktifkan',
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  List<VoucherModel> _vouchers = [];
  VoucherStats _stats = const VoucherStats();
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _loadData();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _loadData(silent: true);
    });
    _searchCtrl.addListener(() {
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final vouchers = await _voucherService.fetchVouchers();
      final stats = await _voucherService.getVoucherStats();

      if (mounted) {
        setState(() {
          _vouchers = vouchers;
          _stats = stats;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  List<VoucherModel> get _filteredVouchers {
    return _vouchers.where((v) {
      // 1. Search Query
      if (_searchQuery.isNotEmpty) {
        final matchesCode = v.code.toLowerCase().contains(_searchQuery);
        final matchesTitle = v.title.toLowerCase().contains(_searchQuery);
        if (!matchesCode && !matchesTitle) return false;
      }

      // 2. Filter Status
      switch (_selectedFilterIndex) {
        case 1: // Aktif
          return v.isCurrentlyValid;
        case 2: // Akan Datang
          return v.isActive && v.isScheduled;
        case 3: // Tamat / Habis
          return v.isExpired || v.isFullyRedeemed;
        case 4: // Dinyahaktifkan
          return !v.isActive;
        case 0: // Semua
        default:
          return true;
      }
    }).toList();
  }

  Future<void> _toggleVoucher(VoucherModel voucher, bool newVal) async {
    final oldState = voucher.isActive;
    setState(() {
      final idx = _vouchers.indexWhere((item) => item.id == voucher.id);
      if (idx != -1) {
        _vouchers[idx] = voucher.copyWith(isActive: newVal);
      }
    });

    try {
      await _voucherService.toggleVoucherStatus(voucher.id, newVal, voucher.code);
      if (!mounted) return;
      showGlassToast(
        context,
        newVal ? 'Baucar "${voucher.code}" diaktifkan' : 'Baucar "${voucher.code}" dijeda / dinyahaktifkan',
        customColor: newVal ? const Color(0xFF44CF6C) : const Color(0xFFFFA726),
      );
      _loadData();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final idx = _vouchers.indexWhere((item) => item.id == voucher.id);
        if (idx != -1) {
          _vouchers[idx] = voucher.copyWith(isActive: oldState);
        }
      });
      showGlassToast(context, 'Gagal mengemas kini status: $e', isError: true);
    }
  }

  Future<void> _confirmDelete(VoucherModel voucher) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141722),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        title: const Text(
          'Padam Baucar Promosi?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Adakah anda pasti ingin memadam baucar "${voucher.code}"? '
          'Tindakan ini kekal dan tidak boleh diundur.',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF5350),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Padam Baucar', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await _voucherService.deleteVoucher(voucher.id, voucher.code);
        if (!mounted) return;
        showGlassToast(context, 'Baucar "${voucher.code}" berjaya dipadam.');
        _loadData();
      } catch (e) {
        if (!mounted) return;
        showGlassToast(context, 'Gagal memadam baucar: $e', isError: true);
      }
    }
  }

  void _openVoucherEditor({VoucherModel? initialVoucher}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VoucherEditorModal(
        initialVoucher: initialVoucher,
        onSaved: () {
          _loadData();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      title: 'Baucar & Promosi',
      subtitle: 'Pengurusan kod diskaun',
      backgroundColor: const Color(0xFF0A0A14),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedAdd01,
          tooltip: 'Cipta Baucar Baru',
          onTap: () => _openVoucherEditor(),
        ),
      ],
      body: RefreshIndicator(
          onRefresh: _loadData,
          color: const Color(0xFF42A5F5),
          backgroundColor: const Color(0xFF141722),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              const SliverToBoxAdapter(
                child: SizedBox(height: 68),
              ),
              // Metrics Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: _buildMetricsBar(),
                ),
              ),

              // Search Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.only(left: 16, right: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Row(
                      children: [
                        const HugeIcon(icon: HugeIcons.strokeRoundedSearch01, color: Colors.white54, size: 19),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            style: const TextStyle(color: Colors.white, fontSize: 13.5),
                            decoration: InputDecoration(
                              hintText: 'Cari mengikut kod atau tajuk baucar...',
                              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 13.5),
                              filled: false,
                              fillColor: Colors.transparent,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              focusedErrorBorder: InputBorder.none,
                            ),
                          ),
                        ),
                        if (_searchQuery.isNotEmpty)
                          IconButton(
                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54, size: 18),
                            onPressed: () => _searchCtrl.clear(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // Filter Chips
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 38,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: _filters.length,
                    itemBuilder: (context, idx) {
                      final isSelected = _selectedFilterIndex == idx;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedFilterIndex = idx),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF42A5F5)
                                : Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF42A5F5)
                                  : Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              _filters[idx],
                              style: TextStyle(
                                color: isSelected ? Colors.white : Colors.white70,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 14)),

              // Vouchers List
              if (_isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
                  ),
                )
              else if (_errorMessage != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedAlertCircle, color: Color(0xFFEF5350), size: 48),
                          const SizedBox(height: 12),
                          Text(
                            'Ralat memuatkan baucar:\n$_errorMessage',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF42A5F5)),
                            onPressed: _loadData,
                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedRefresh, size: 16),
                            label: const Text('Cuba Semula'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_filteredVouchers.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.03),
                            shape: BoxShape.circle,
                          ),
                          child: HugeIcon(icon: HugeIcons.strokeRoundedTicket01,
                            size: 48,
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _searchQuery.isNotEmpty
                              ? 'Tiada baucar sepadan dengan "$_searchQuery"'
                              : 'Tiada baucar dalam kategori ini',
                          style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Cipta kod promosi untuk menarik lebih ramai pelanggan',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                        const SizedBox(height: 18),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF42A5F5),
                            side: const BorderSide(color: Color(0xFF42A5F5)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => _openVoucherEditor(),
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 18),
                          label: const Text('Cipta Baucar Pertama'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 90),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final voucher = _filteredVouchers[index];
                        return _buildVoucherTicketCard(voucher);
                      },
                      childCount: _filteredVouchers.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
    );
  }

  Widget _buildMetricsBar() {
    return Row(
      children: [
        Expanded(
          child: _buildMetricTile(
            title: 'Baucar Aktif',
            value: '${_stats.activeCount}',
            color: const Color(0xFF44CF6C),
            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            title: 'Penebusan',
            value: '${_stats.totalRedemptions}',
            color: const Color(0xFF42A5F5),
            icon: HugeIcons.strokeRoundedFlash,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            title: 'Jimat',
            value: _currencyFmt.format(_stats.totalDiscountGiven),
            color: const Color(0xFF8B5CF6),
            icon: HugeIcons.strokeRoundedPiggyBank,
            isCurrency: true,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required Color color,
    required List<List<dynamic>> icon,
    bool isCurrency = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(icon: icon, size: 13, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: isCurrency ? 13 : 16,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherTicketCard(VoucherModel voucher) {
    final statusColor = voucher.isCurrentlyValid
        ? const Color(0xFF44CF6C)
        : voucher.isScheduled
            ? const Color(0xFFFFA726)
            : voucher.isExpired || voucher.isFullyRedeemed
                ? const Color(0xFFEF5350)
                : Colors.white38;

    return GestureDetector(
      onTap: () => _openVoucherDetail(voucher),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF141722),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: voucher.isCurrentlyValid
                ? const Color(0xFF42A5F5).withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left Ticket Notch & Discount Stub
                Container(
                  width: 78,
                decoration: BoxDecoration(
                  color: voucher.isPercentage
                      ? const Color(0xFF42A5F5).withValues(alpha: 0.12)
                      : (voucher.isFreeItem
                          ? const Color(0xFFFF9800).withValues(alpha: 0.15)
                          : (voucher.isBuyXGetY
                              ? const Color(0xFFAB47BC).withValues(alpha: 0.15)
                              : (voucher.isPointsMultiplier
                                  ? Colors.amber.withValues(alpha: 0.15)
                                  : const Color(0xFF44CF6C).withValues(alpha: 0.12)))),
                  border: Border(
                    right: BorderSide(
                      color: Colors.white.withValues(alpha: 0.1),
                      width: 1.5,
                      style: BorderStyle.solid,
                    ),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    HugeIcon(
                      icon: voucher.isPercentage
                          ? HugeIcons.strokeRoundedPercent
                          : (voucher.isFreeItem
                              ? HugeIcons.strokeRoundedGift
                              : (voucher.isBuyXGetY
                                  ? HugeIcons.strokeRoundedShoppingCart01
                                  : (voucher.isPointsMultiplier
                                      ? HugeIcons.strokeRoundedSparkles
                                      : (voucher.isFreeShipping
                                          ? HugeIcons.strokeRoundedDeliveryTruck01
                                          : HugeIcons.strokeRoundedDollarCircle)))),
                      size: 22,
                      color: voucher.isPercentage
                          ? const Color(0xFF42A5F5)
                          : (voucher.isFreeItem
                              ? const Color(0xFFFF9800)
                              : (voucher.isBuyXGetY
                                  ? const Color(0xFFAB47BC)
                                  : (voucher.isPointsMultiplier
                                      ? Colors.amber
                                      : const Color(0xFF44CF6C)))),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      voucher.shortDiscountBadge,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: voucher.isPercentage
                            ? const Color(0xFF42A5F5)
                            : (voucher.isFreeItem
                                ? const Color(0xFFFF9800)
                                : (voucher.isBuyXGetY
                                    ? const Color(0xFFAB47BC)
                                    : (voucher.isPointsMultiplier
                                        ? Colors.amber
                                        : const Color(0xFF44CF6C)))),
                        fontSize: voucher.isFreeItem ? 11 : 14,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      voucher.isFreeItem
                          ? 'HADIAH'
                          : (voucher.isPointsMultiplier
                              ? 'POIN'
                              : (voucher.isBuyXGetY ? 'B1F1' : 'POTONGAN')),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.4),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),

              // Right Ticket Body
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row: Code Chip + Status + Switch + More (Responsive Wrap)
                      Row(
                        children: [
                          Flexible(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                // Copyable Code Chip
                                GestureDetector(
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: voucher.code));
                                    showGlassToast(context, 'Kod "${voucher.code}" disalin!');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: const Color(0xFF42A5F5).withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, color: Color(0xFF42A5F5), size: 12),
                                        const SizedBox(width: 5),
                                        Text(
                                          voucher.code,
                                          style: const TextStyle(
                                            color: Color(0xFF42A5F5),
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.8,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Status Pill
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    voucher.statusLabel,
                                    style: TextStyle(
                                      color: statusColor,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),

                          // Quick Toggle Switch
                          Transform.scale(
                            scale: 0.85,
                            child: Switch(
                              value: voucher.isActive,
                              activeColor: const Color(0xFF42A5F5),
                              onChanged: (val) => _toggleVoucher(voucher, val),
                            ),
                          ),

                          // More Popup (Logout-style glassmorphism)
                          IconButton(
                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedMoreVertical, color: Colors.white54, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            onPressed: () => _showVoucherActionsPopup(voucher),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      // Title
                      Text(
                        voucher.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 4),

                      // Full Discount Description & Conditions
                      Text(
                        '${voucher.formattedDiscount} · ${voucher.formattedMinSpend}',
                        style: const TextStyle(
                          color: Color(0xFF44CF6C),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 10),

                      // Tags: Eligibility & Validity
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildTagChip(
                            icon: HugeIcons.strokeRoundedUserGroup,
                            label: voucher.formattedEligibility,
                          ),
                          _buildTagChip(
                            icon: HugeIcons.strokeRoundedCalendar03,
                            label: voucher.formattedValidity,
                          ),
                          if (voucher.usageLimitPerUser > 1)
                            _buildTagChip(
                              icon: HugeIcons.strokeRoundedRepeat,
                              label: 'Maks ${voucher.usageLimitPerUser}x / pelanggan',
                            ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // Quota Progress Bar
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            voucher.totalUsageLimit != null
                                ? 'Ditebus: ${voucher.timesUsed} / ${voucher.totalUsageLimit}'
                                : 'Ditebus: ${voucher.timesUsed} kali (Tanpa had kuota)',
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                          if (voucher.totalUsageLimit != null)
                            Text(
                              '${((voucher.quotaProgress) * 100).toInt()}%',
                              style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                        ],
                      ),
                      if (voucher.totalUsageLimit != null) ...[
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: voucher.quotaProgress,
                            minHeight: 5,
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              voucher.isFullyRedeemed ? const Color(0xFFEF5350) : const Color(0xFF42A5F5),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Future<void> _openVoucherDetail(VoucherModel voucher, {bool startInEditMode = false}) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VoucherDetailPage(
          voucher: voucher,
          startInEditMode: startInEditMode,
        ),
      ),
    );
    if (changed == true && mounted) {
      _loadData();
    }
  }

  void _showVoucherActionsPopup(VoucherModel voucher) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28.0),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B0E1A).withValues(alpha: 0.40),
                    borderRadius: BorderRadius.circular(28.0),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.20),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.30),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF42A5F5).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
                            ),
                            child: const HugeIcon(
                              icon: HugeIcons.strokeRoundedTicket02,
                              color: Color(0xFF42A5F5),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  voucher.code,
                                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  voucher.title,
                                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildGlassActionTile(
                        icon: HugeIcons.strokeRoundedQrCode,
                        label: 'Lihat Butiran & QR',
                        color: Colors.white,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _openVoucherDetail(voucher);
                        },
                      ),
                      const SizedBox(height: 6),
                      _buildGlassActionTile(
                        icon: HugeIcons.strokeRoundedCopy01,
                        label: 'Salin Kod',
                        color: Colors.white,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          Clipboard.setData(ClipboardData(text: voucher.code));
                          showGlassToast(context, 'Kod "${voucher.code}" disalin!');
                        },
                      ),
                      const SizedBox(height: 6),
                      _buildGlassActionTile(
                        icon: HugeIcons.strokeRoundedEdit02,
                        label: 'Sunting Baucar',
                        color: const Color(0xFF42A5F5),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _openVoucherDetail(voucher, startInEditMode: true);
                        },
                      ),
                      const SizedBox(height: 6),
                      _buildGlassActionTile(
                        icon: HugeIcons.strokeRoundedDelete02,
                        label: 'Padam Baucar',
                        color: const Color(0xFFEF5350),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _confirmDelete(voucher);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGlassActionTile({
    required List<List<dynamic>> icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            HugeIcon(icon: icon, color: color, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagChip({required List<List<dynamic>> icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(icon: icon, size: 10, color: Colors.white54),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Comprehensive E-Commerce Voucher Editor Modal (Create / Edit)
// =============================================================================

class _VoucherEditorModal extends StatefulWidget {
  final VoucherModel? initialVoucher;
  final VoidCallback onSaved;

  const _VoucherEditorModal({
    this.initialVoucher,
    required this.onSaved,
  });

  @override
  State<_VoucherEditorModal> createState() => _VoucherEditorModalState();
}

class _VoucherEditorModalState extends State<_VoucherEditorModal> {
  final _formKey = GlobalKey<FormState>();
  final VoucherService _voucherService = VoucherService();

  late TextEditingController _codeCtrl;
  late TextEditingController _titleCtrl;
  late TextEditingController _descriptionCtrl;
  late TextEditingController _discountValCtrl;
  late TextEditingController _maxCapCtrl;
  late TextEditingController _minSpendCtrl;
  late TextEditingController _totalQuotaCtrl;
  late TextEditingController _limitPerUserCtrl;
  late TextEditingController _rewardItemCtrl;

  String _discountType = 'percentage'; // 'percentage' | 'fixed_amount' | 'free_item' | 'buy_x_get_y' | 'points_multiplier' | 'free_shipping'
  bool _hasMaxCap = false;
  bool _hasTotalQuota = false;
  bool _hasExpiry = true;
  DateTime _startDate = DateTime.now();
  DateTime? _endDate = DateTime.now().add(const Duration(days: 30));
  String _customerEligibility = 'all'; // 'all' | 'new_customers' | 'members_only'
  bool _isActive = true;

  bool _isSaving = false;
  List<String> _storeProductNames = [];

  Future<void> _loadStoreProducts() async {
    try {
      final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
      final bizId = profile?['id']?.toString();
      if (bizId == null || bizId.isEmpty) return;
      final res = await Supabase.instance.client
          .from('products')
          .select('name')
          .eq('business_id', bizId)
          .order('name')
          .limit(20);
      final names = (res as List)
          .map((r) => (r['name'] ?? '').toString().trim())
          .where((n) => n.isNotEmpty)
          .toList();
      if (mounted) setState(() => _storeProductNames = names);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    final v = widget.initialVoucher;
    _codeCtrl = TextEditingController(text: v?.code ?? _generateAutoCode());
    _titleCtrl = TextEditingController(text: v?.title ?? '');
    _descriptionCtrl = TextEditingController(text: v?.description ?? '');
    _rewardItemCtrl = TextEditingController(text: v?.rewardItemName ?? '');
    _discountValCtrl = TextEditingController(
      text: v != null ? (v.discountValue % 1 == 0 ? v.discountValue.toInt().toString() : v.discountValue.toString()) : '10',
    );
    _maxCapCtrl = TextEditingController(
      text: v?.maxDiscountAmount != null ? v!.maxDiscountAmount!.toStringAsFixed(2) : '15.00',
    );
    _minSpendCtrl = TextEditingController(
      text: v != null ? v.minSpend.toStringAsFixed(2) : '0.00',
    );
    _totalQuotaCtrl = TextEditingController(
      text: v?.totalUsageLimit != null ? v!.totalUsageLimit.toString() : '100',
    );
    _limitPerUserCtrl = TextEditingController(
      text: v != null ? v.usageLimitPerUser.toString() : '1',
    );

    if (v != null) {
      _discountType = v.discountType;
      _hasMaxCap = v.maxDiscountAmount != null && v.maxDiscountAmount! > 0;
      _hasTotalQuota = v.totalUsageLimit != null;
      _hasExpiry = v.endDate != null;
      _startDate = v.startDate;
      _endDate = v.endDate;
      _customerEligibility = v.customerEligibility;
      _isActive = v.isActive;
    }

    _discountValCtrl.addListener(() => setState(() {}));
    _codeCtrl.addListener(() => setState(() {}));
    _titleCtrl.addListener(() => setState(() {}));
    _loadStoreProducts();
    _minSpendCtrl.addListener(() => setState(() {}));
    _maxCapCtrl.addListener(() => setState(() {}));
    _rewardItemCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _titleCtrl.dispose();
    _descriptionCtrl.dispose();
    _discountValCtrl.dispose();
    _maxCapCtrl.dispose();
    _minSpendCtrl.dispose();
    _totalQuotaCtrl.dispose();
    _limitPerUserCtrl.dispose();
    _rewardItemCtrl.dispose();
    super.dispose();
  }

  String _generateAutoCode() {
    const prefixes = ['SAVE', 'NGAM', 'DEAL', 'MEGA', 'SUPER', 'DISKAUN', 'SPECIAL'];
    final prefix = prefixes[Random().nextInt(prefixes.length)];
    final num = (Random().nextInt(8) + 2) * 5; // 10, 15, 20, 25, 30...
    return '$prefix$num';
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart ? _startDate : (_endDate ?? DateTime.now().add(const Duration(days: 30)));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2025),
      lastDate: DateTime(2035),
      builder: (ctx, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF42A5F5),
              surface: Color(0xFF141722),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
          if (_endDate != null && _endDate!.isBefore(_startDate)) {
            _endDate = _startDate.add(const Duration(days: 7));
          }
        } else {
          _endDate = picked;
        }
      });
    }
  }

  Future<void> _saveVoucher() async {
    if (!_formKey.currentState!.validate()) return;

    final code = _codeCtrl.text.trim().toUpperCase();
    final title = _titleCtrl.text.trim().isEmpty ? '$code Special' : _titleCtrl.text.trim();
    final discountVal = double.tryParse(_discountValCtrl.text.trim()) ?? 0.0;
    final minSpend = double.tryParse(_minSpendCtrl.text.trim()) ?? 0.0;
    final maxCap = (_discountType == 'percentage' && _hasMaxCap)
        ? double.tryParse(_maxCapCtrl.text.trim())
        : null;
    final totalQuota = _hasTotalQuota ? int.tryParse(_totalQuotaCtrl.text.trim()) : null;
    final limitPerUser = int.tryParse(_limitPerUserCtrl.text.trim()) ?? 1;

    final rewardName = _discountType == 'free_item' ? _rewardItemCtrl.text.trim() : null;
    String? descToSave = _descriptionCtrl.text.trim().isEmpty ? null : _descriptionCtrl.text.trim();
    if (rewardName != null && rewardName.isNotEmpty) {
      final tag = '[Reward: $rewardName]';
      descToSave = (descToSave == null || descToSave.isEmpty) ? tag : '$tag $descToSave';
    }

    setState(() => _isSaving = true);

    try {
      if (widget.initialVoucher == null) {
        await _voucherService.createVoucher(
          code: code,
          title: title,
          description: descToSave,
          discountType: _discountType,
          discountValue: _discountType == 'free_item' ? 0.0 : discountVal,
          maxDiscountAmount: maxCap,
          minSpend: minSpend,
          totalUsageLimit: totalQuota,
          usageLimitPerUser: limitPerUser,
          startDate: _startDate,
          endDate: _hasExpiry ? _endDate : null,
          customerEligibility: _customerEligibility,
          isActive: _isActive,
          rewardItemName: rewardName,
        );
        if (!mounted) return;
        showGlassToast(context, 'Baucar "$code" berjaya dicipta!');
      } else {
        await _voucherService.updateVoucher(widget.initialVoucher!.id, {
          'code': code,
          'title': title,
          'description': descToSave,
          'discount_type': _discountType,
          'discount_value': _discountType == 'free_item' ? 0.0 : discountVal,
          'max_discount_amount': maxCap,
          'min_spend': minSpend,
          'total_usage_limit': totalQuota,
          'usage_limit_per_user': limitPerUser,
          'start_date': _startDate.toUtc().toIso8601String(),
          'end_date': _hasExpiry && _endDate != null ? _endDate!.toUtc().toIso8601String() : null,
          'customer_eligibility': _customerEligibility,
          'is_active': _isActive,
        });
        if (!mounted) return;
        showGlassToast(context, 'Baucar "$code" berjaya dikemas kini!');
      }

      widget.onSaved();
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final errStr = e.toString();
      String friendlyMsg = 'Ralat: $errStr';
      if (errStr.contains('42501') || errStr.contains('permission denied')) {
        friendlyMsg = 'Ralat 42501: Kebenaran terhad pada pangkalan data Supabase. Sila jalankan skrip "fix_vouchers_permissions.sql" di Supabase SQL Editor.';
      }
      showGlassToast(context, friendlyMsg, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.initialVoucher != null;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF10131E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Drag Handle
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEdit ? 'Sunting Baucar Promosi' : 'Cipta Baucar Promosi',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Konfigurasi jenis diskaun, had siling, kuota & kelayakan',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          const Divider(color: Colors.white12, height: 16),

          // Scrollable Content
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // LIVE PREVIEW CARD
                    _buildLivePreviewCard(),

                    const SizedBox(height: 22),

                    // SECTION 1: KOD & TAJUK
                    _buildSectionHeader('1. Maklumat Baucar', HugeIcons.strokeRoundedTag01),
                    const SizedBox(height: 12),

                    // Code with auto generator
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _codeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Kod Baucar (cth: RAYA20)',
                              labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.05),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              prefixIcon: const HugeIcon(icon: HugeIcons.strokeRoundedTicket01, color: Color(0xFF42A5F5), size: 18),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) return 'Kod baucar wajib diisi';
                              if (val.trim().length < 3) return 'Minimum 3 aksara';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            foregroundColor: const Color(0xFF42A5F5),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () {
                            setState(() {
                              _codeCtrl.text = _generateAutoCode();
                            });
                          },
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedSparkles, size: 16),
                          label: const Text('Jana Kod', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    TextFormField(
                      controller: _titleCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Nama / Tajuk Promosi (cth: Diskaun Khas Hujung Minggu)',
                        labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Tajuk baucar diperlukan';
                        return null;
                      },
                    ),

                    const SizedBox(height: 22),

                    // SECTION 2: PERATURAN & JENIS PROMOSI
                    _buildSectionHeader('2. Jenis Promosi & Ganjaran', HugeIcons.strokeRoundedGift),
                    const SizedBox(height: 12),

                    // Multi-Type Selector Wrap
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildTypeChip('percentage', 'Diskaun %', HugeIcons.strokeRoundedPercent, const Color(0xFF42A5F5)),
                        _buildTypeChip('fixed_amount', 'Potongan Tunai (RM)', HugeIcons.strokeRoundedMoney03, const Color(0xFF44CF6C)),
                        _buildTypeChip('free_item', 'Item / Servis Percuma', HugeIcons.strokeRoundedGift, const Color(0xFFFF9800)),
                        _buildTypeChip('buy_x_get_y', 'Beli 1 Percuma 1 (B1F1)', HugeIcons.strokeRoundedShoppingCart01, const Color(0xFFAB47BC)),
                        _buildTypeChip('points_multiplier', 'Poin Ahli (2x / 3x)', HugeIcons.strokeRoundedStar, Colors.amber),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // If Free Item / Service reward is selected
                    if (_discountType == 'free_item') ...[
                      TextFormField(
                        controller: _rewardItemCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                        decoration: InputDecoration(
                          labelText: 'Nama Item / Servis Ganjaran *',
                          labelStyle: const TextStyle(color: Color(0xFFFF9800), fontSize: 12),
                          hintText: 'Pilih dari produk kedai atau taip ganjaran tersuai',
                          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                          prefixIcon: const Padding(
                            padding: EdgeInsets.all(12),
                            child: HugeIcon(icon: HugeIcons.strokeRoundedGift, color: Color(0xFFFF9800), size: 18),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFFF9800).withValues(alpha: 0.08),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        validator: (val) {
                          if (_discountType == 'free_item' && (val == null || val.trim().isEmpty)) {
                            return 'Sila masukkan nama item atau servis ganjaran';
                          }
                          return null;
                        },
                      ),
                      if (_storeProductNames.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _storeProductNames.map((prodName) => GestureDetector(
                            onTap: () => setState(() => _rewardItemCtrl.text = prodName),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _rewardItemCtrl.text.trim() == prodName
                                      ? const Color(0xFFFF9800)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Text(
                                '+ $prodName',
                                style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 10.5, fontWeight: FontWeight.w500),
                              ),
                            ),
                          )).toList(),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],

                    // Discount value and Min Spend in Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_discountType != 'free_item') ...[
                          Expanded(
                            child: TextFormField(
                              controller: _discountValCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                labelText: _discountType == 'percentage'
                                    ? 'Nilai Diskaun (%)'
                                    : (_discountType == 'points_multiplier' ? 'Gandaan Poin (cth: 2x)' : 'Potongan (RM)'),
                                labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                                prefixText: _discountType == 'fixed_amount' ? 'RM ' : null,
                                suffixText: _discountType == 'percentage'
                                    ? '%'
                                    : (_discountType == 'points_multiplier' ? 'x' : null),
                                prefixStyle: const TextStyle(color: Color(0xFF44CF6C), fontWeight: FontWeight.bold),
                                suffixStyle: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.05),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              ),
                              validator: (val) {
                                final num = double.tryParse(val ?? '');
                                if (num == null || num <= 0) return 'Masukkan nilai > 0';
                                if (_discountType == 'percentage' && num > 100) return 'Maksimum 100%';
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: TextFormField(
                            controller: _minSpendCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            decoration: InputDecoration(
                              labelText: 'Belanja Min. (RM)',
                              labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                              prefixText: 'RM ',
                              prefixStyle: const TextStyle(color: Colors.white54),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.05),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            ),
                            validator: (val) {
                              final num = double.tryParse(val ?? '');
                              if (num == null || num < 0) return 'Nilai tidak sah';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),

                    // Max Discount Capping (Percentage only)
                    if (_discountType == 'percentage') ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Had Siling Diskaun (Max Cap)',
                                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                      Text(
                                        'Cth: 10% diskaun tetapi dihadkan maks RM 15.00',
                                        style: TextStyle(color: Colors.white54, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _hasMaxCap,
                                  activeColor: const Color(0xFF42A5F5),
                                  onChanged: (val) => setState(() => _hasMaxCap = val),
                                ),
                              ],
                            ),
                            if (_hasMaxCap) ...[
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _maxCapCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Had Diskaun Maksimum (RM)',
                                  labelStyle: const TextStyle(color: Colors.white54, fontSize: 11),
                                  prefixText: 'RM ',
                                  prefixStyle: const TextStyle(color: Color(0xFF42A5F5)),
                                  filled: true,
                                  fillColor: Colors.white.withValues(alpha: 0.04),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // SECTION 3: HAD PENGGUNAAN & KUOTA
                    _buildSectionHeader('3. Had Penebusan & Kuota', HugeIcons.strokeRoundedFilterHorizontal),
                    const SizedBox(height: 12),

                    // Total Quota limit
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Hadkan Jumlah Kuota Keseluruhan',
                                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      'Bila kuota habis, baucar ditutup secara automatik',
                                      style: TextStyle(color: Colors.white54, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: _hasTotalQuota,
                                activeColor: const Color(0xFF42A5F5),
                                onChanged: (val) => setState(() => _hasTotalQuota = val),
                              ),
                            ],
                          ),
                          if (_hasTotalQuota) ...[
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _totalQuotaCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'Jumlah Kuota Penebusan (cth: 100 unit)',
                                labelStyle: const TextStyle(color: Colors.white54, fontSize: 11),
                                suffixText: 'unit',
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.04),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Per-User Limit
                    TextFormField(
                      controller: _limitPerUserCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Had Penebusan Setiap Pelanggan (cth: 1 kali guna)',
                        labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                        suffixText: 'kali / pelanggan',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      validator: (val) {
                        final num = int.tryParse(val ?? '');
                        if (num == null || num < 1) return 'Sekurang-kurangnya 1 kali';
                        return null;
                      },
                    ),

                    const SizedBox(height: 22),

                    // SECTION 4: TEMPOH SAH
                    _buildSectionHeader('4. Tempoh Sah Kempen', HugeIcons.strokeRoundedCalendar03),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _pickDate(isStart: true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Tarikh Mula', style: TextStyle(color: Colors.white54, fontSize: 11)),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat('d MMM yyyy').format(_startDate),
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: _hasExpiry ? () => _pickDate(isStart: false) : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              decoration: BoxDecoration(
                                color: _hasExpiry ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.02),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Tarikh Luput', style: TextStyle(color: Colors.white54, fontSize: 11)),
                                  const SizedBox(height: 4),
                                  Text(
                                    _hasExpiry && _endDate != null
                                        ? DateFormat('d MMM yyyy').format(_endDate!)
                                        : 'Tiada Luput',
                                    style: TextStyle(
                                      color: _hasExpiry ? Colors.white : Colors.white38,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Tetapkan Tarikh Luput Kempen',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        Switch(
                          value: _hasExpiry,
                          activeColor: const Color(0xFF42A5F5),
                          onChanged: (val) {
                            setState(() {
                              _hasExpiry = val;
                              if (val && _endDate == null) {
                                _endDate = _startDate.add(const Duration(days: 30));
                              }
                            });
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 22),

                    // SECTION 5: KELAYAKAN SASARAN
                    _buildSectionHeader('5. Kelayakan Sasaran Pelanggan', HugeIcons.strokeRoundedUserGroup),
                    const SizedBox(height: 10),

                    Wrap(
                      spacing: 8,
                      children: [
                        _buildChoiceChip('Semua Pelanggan', 'all'),
                        _buildChoiceChip('Pelanggan Baru', 'new_customers'),
                        _buildChoiceChip('Ahli Sahaja', 'members_only'),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Active Toggle
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Aktifkan Baucar Serta-Merta',
                          style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                        Switch(
                          value: _isActive,
                          activeColor: const Color(0xFF44CF6C),
                          onChanged: (val) => setState(() => _isActive = val),
                        ),
                      ],
                    ),

                    const SizedBox(height: 26),

                    // Save Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          elevation: 4,
                        ),
                        onPressed: _isSaving ? null : _saveVoucher,
                        child: _isSaving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : Text(
                                isEdit ? 'Simpan Perubahan Baucar' : 'Lancarkan Kempen Baucar',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.3),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, List<List<dynamic>> icon) {
    return Row(
      children: [
        HugeIcon(icon: icon, size: 16, color: const Color(0xFF42A5F5)),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildChoiceChip(String label, String value) {
    final isSelected = _customerEligibility == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: const Color(0xFF42A5F5).withValues(alpha: 0.25),
      backgroundColor: Colors.white.withValues(alpha: 0.04),
      side: BorderSide(
        color: isSelected ? const Color(0xFF42A5F5) : Colors.white.withValues(alpha: 0.08),
      ),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.white70,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (val) {
        if (val) setState(() => _customerEligibility = value);
      },
    );
  }

  Widget _buildTypeChip(String type, String label, dynamic icon, Color color) {
    final isSel = _discountType == type;
    return GestureDetector(
      onTap: () {
        setState(() {
          _discountType = type;
          if (type == 'free_item' && _discountValCtrl.text.isEmpty) {
            _discountValCtrl.text = '1';
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? color.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? color : Colors.white.withValues(alpha: 0.08),
            width: isSel ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(icon: icon, size: 15, color: isSel ? color : Colors.white60),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isSel ? Colors.white : Colors.white70,
                fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLivePreviewCard() {
    final code = _codeCtrl.text.trim().isEmpty ? 'CONTOH20' : _codeCtrl.text.trim().toUpperCase();
    final title = _titleCtrl.text.trim().isEmpty ? 'Baucar Diskaun Hebat' : _titleCtrl.text.trim();
    final discountVal = double.tryParse(_discountValCtrl.text.trim()) ?? 10.0;
    final minSpend = double.tryParse(_minSpendCtrl.text.trim()) ?? 0.0;
    final maxCap = double.tryParse(_maxCapCtrl.text.trim());

    String discountText;
    String badgeText;
    Color badgeColor;

    if (_discountType == 'percentage') {
      discountText = '${discountVal % 1 == 0 ? discountVal.toInt() : discountVal.toStringAsFixed(1)}% OFF';
      if (_hasMaxCap && maxCap != null && maxCap > 0) {
        discountText += ' (Maks RM ${maxCap.toStringAsFixed(2)})';
      }
      badgeText = '${discountVal % 1 == 0 ? discountVal.toInt() : discountVal.toStringAsFixed(1)}%';
      badgeColor = const Color(0xFF42A5F5);
    } else if (_discountType == 'fixed_amount') {
      discountText = 'RM ${discountVal.toStringAsFixed(2)} OFF';
      badgeText = 'RM ${discountVal.toStringAsFixed(0)}';
      badgeColor = const Color(0xFF44CF6C);
    } else if (_discountType == 'free_item') {
      final reward = _rewardItemCtrl.text.trim().isEmpty ? 'Item Ganjaran' : _rewardItemCtrl.text.trim();
      discountText = 'Percuma: $reward';
      badgeText = 'HADIAH';
      badgeColor = const Color(0xFFFF9800);
    } else if (_discountType == 'buy_x_get_y') {
      discountText = 'Beli 1 Percuma 1 (B1F1)';
      badgeText = 'B1F1';
      badgeColor = const Color(0xFFAB47BC);
    } else if (_discountType == 'points_multiplier') {
      discountText = '${discountVal.toInt()}x Poin Ganjaran Ahli';
      badgeText = '${discountVal.toInt()}X POIN';
      badgeColor = Colors.amber;
    } else {
      discountText = 'RM ${discountVal.toStringAsFixed(2)} OFF';
      badgeText = 'PROMO';
      badgeColor = const Color(0xFF42A5F5);
    }

    final minSpendText = minSpend > 0 ? 'Min. Belanja RM ${minSpend.toStringAsFixed(2)}' : 'Tanpa Belanja Min.';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141722),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedView, size: 14, color: badgeColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'PREVIEW TIKET BAUCAR PELANGGAN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      color: badgeColor,
                      fontWeight: FontWeight.w900,
                      fontSize: badgeText.length > 4 ? 12 : 16,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        code,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 1.0,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$discountText · $minSpendText',
                        style: const TextStyle(color: Color(0xFF44CF6C), fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
