import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../settings/data/business_service.dart';
import '../models/voucher_model.dart';
import '../data/voucher_service.dart';
import 'voucher_detail_page.dart';
import '../../../widgets/glass_bottom_sheet.dart';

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
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Text(
            'Padam Baucar Promosi?',
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold),
          ),
          content: Text(
            'Adakah anda pasti ingin memadam baucar "${voucher.code}"? '
            'Tindakan ini kekal dan tidak boleh diundur.',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark))),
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
        );
      },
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
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassScaffold(
      title: 'Baucar & Promosi',
      subtitle: 'Pengurusan kod diskaun',
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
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
          backgroundColor: NgamSurfaceTokens.cardBg(isDark),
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
                  child: _buildMetricsBar(isDark),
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
                      color: NgamSurfaceTokens.cardBg(isDark),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      boxShadow: isDark
                          ? null
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                    ),
                    child: Row(
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedSearch01,
                          color: NgamSurfaceTokens.iconMuted(isDark),
                          size: 19,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
                            decoration: InputDecoration(
                              hintText: 'Cari mengikut kod atau tajuk baucar...',
                              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13.5),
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
                            icon: HugeIcon(
                              icon: HugeIcons.strokeRoundedCancel01,
                              color: NgamSurfaceTokens.iconMuted(isDark),
                              size: 18,
                            ),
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
                                : NgamSurfaceTokens.cardBg(isDark),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF42A5F5)
                                  : NgamSurfaceTokens.border(isDark),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              _filters[idx],
                              style: TextStyle(
                                color: isSelected ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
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
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF42A5F5),
                              foregroundColor: Colors.white,
                            ),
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
                            color: NgamSurfaceTokens.subtleFill(isDark),
                            shape: BoxShape.circle,
                          ),
                          child: HugeIcon(
                            icon: HugeIcons.strokeRoundedTicket01,
                            size: 48,
                            color: NgamSurfaceTokens.iconMuted(isDark),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _searchQuery.isNotEmpty
                              ? 'Tiada baucar sepadan dengan "$_searchQuery"'
                              : 'Tiada baucar dalam kategori ini',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Cipta kod promosi untuk menarik lebih ramai pelanggan',
                          style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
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
                        return _buildVoucherTicketCard(voucher, isDark);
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

  Widget _buildMetricsBar(bool isDark) {
    return Row(
      children: [
        Expanded(
          child: _buildMetricTile(
            title: 'Baucar Aktif',
            value: '${_stats.activeCount}',
            color: const Color(0xFF44CF6C),
            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            title: 'Penebusan',
            value: '${_stats.totalRedemptions}',
            color: const Color(0xFF42A5F5),
            icon: HugeIcons.strokeRoundedFlash,
            isDark: isDark,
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
            isDark: isDark,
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
    required bool isDark,
    bool isCurrency = false,
  }) {
    final displayColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(icon: icon, size: 13, color: displayColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textMuted(isDark),
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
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
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: isCurrency ? 13 : 16,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherTicketCard(VoucherModel voucher, bool isDark) {
    final statusColor = voucher.isCurrentlyValid
        ? NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark)
        : voucher.isScheduled
            ? const Color(0xFFD97706)
            : voucher.isExpired || voucher.isFullyRedeemed
                ? const Color(0xFFEF5350)
                : NgamSurfaceTokens.textMuted(isDark);

    final accentColor = NgamSurfaceTokens.readableAccent(
      voucher.isPercentage
          ? const Color(0xFF42A5F5)
          : (voucher.isFreeItem
              ? const Color(0xFFFF9800)
              : (voucher.isBuyXGetY
                  ? const Color(0xFFAB47BC)
                  : (voucher.isPointsMultiplier
                      ? const Color(0xFFFBBF24)
                      : const Color(0xFF44CF6C)))),
      isDark,
    );

    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);

    final stubIcon = voucher.isPercentage
        ? HugeIcons.strokeRoundedPercent
        : (voucher.isFreeItem
            ? HugeIcons.strokeRoundedGift
            : (voucher.isBuyXGetY
                ? HugeIcons.strokeRoundedShoppingCart01
                : (voucher.isPointsMultiplier
                    ? HugeIcons.strokeRoundedStar
                    : HugeIcons.strokeRoundedMoney03)));

    final subLabel = voucher.isFreeItem
        ? 'HADIAH'
        : (voucher.isPointsMultiplier
            ? 'POIN'
            : (voucher.isBuyXGetY ? 'B1F1' : 'DISKAUN'));
    final showSubLabel = voucher.shortDiscountBadge.toUpperCase() != subLabel;

    return GestureDetector(
      onTap: () => _openVoucherDetail(voucher),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: voucher.isCurrentlyValid
                ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.22 : 0.30)
                : NgamSurfaceTokens.border(isDark),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.045),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left Compact Discount Stub
                Container(
                  width: 68,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: isDark ? 0.13 : 0.10),
                    border: Border(
                      right: BorderSide(
                        color: NgamSurfaceTokens.divider(isDark),
                        width: 1.0,
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      HugeIcon(icon: stubIcon, size: 19, color: accentColor),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          voucher.shortDiscountBadge,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: accentColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      if (showSubLabel) ...[
                        const SizedBox(height: 1),
                        Text(
                          subLabel,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Right Compact Ticket Body
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header Row: Code + Status on left, Switch + 3-dot flush right
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: GestureDetector(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: voucher.code));
                                        showGlassToast(context, 'Kod "${voucher.code}" disalin!');
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(7),
                                          border: Border.all(
                                            color: const Color(0xFF42A5F5).withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, color: Color(0xFF42A5F5), size: 11),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                voucher.code,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Color(0xFF42A5F5),
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.5,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      voucher.statusLabel,
                                      style: TextStyle(
                                        color: statusColor,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              height: 26,
                              child: Transform.scale(
                                scale: 0.76,
                                child: Switch(
                                  value: voucher.isActive,
                                  activeThumbColor: const Color(0xFF42A5F5),
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (val) => _toggleVoucher(voucher, val),
                                ),
                              ),
                            ),
                            Builder(
                              builder: (btnCtx) => Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _showVoucherActionsPopup(btnCtx, voucher),
                                  child: SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: Center(
                                      child: HugeIcon(
                                        icon: HugeIcons.strokeRoundedMoreVertical,
                                        color: NgamSurfaceTokens.iconMuted(isDark),
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 5),

                        // Title + Discount inline/compact
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                voucher.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${voucher.formattedDiscount} · ${voucher.formattedMinSpend}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: greenAccent,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '${voucher.formattedEligibility} · ${voucher.formattedValidity}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textMuted(isDark),
                                  fontSize: 10,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    voucher.totalUsageLimit != null
                                        ? 'Ditebus: ${voucher.timesUsed}/${voucher.totalUsageLimit}'
                                        : 'Ditebus: ${voucher.timesUsed}x (Tanpa had)',
                                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10),
                                  ),
                                  if (voucher.totalUsageLimit != null)
                                    Text(
                                      '${((voucher.quotaProgress) * 100).toInt()}%',
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textSecondary(isDark),
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                ],
                              ),
                              if (voucher.totalUsageLimit != null) ...[
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: LinearProgressIndicator(
                                    value: voucher.quotaProgress,
                                    minHeight: 3.5,
                                    backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.08, lightAlpha: 0.08),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      voucher.isFullyRedeemed ? const Color(0xFFEF5350) : const Color(0xFF42A5F5),
                                    ),
                                  ),
                                ),
                              ],
                            ],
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

  void _showVoucherActionsPopup(BuildContext anchorContext, VoucherModel voucher) {
    final renderBox = anchorContext.findRenderObject() as RenderBox?;
    final screenSize = MediaQuery.of(context).size;
    const double menuWidth = 188.0;
    const double estimatedHeight = 196.0;

    double left = screenSize.width - menuWidth - 16.0;
    double top = screenSize.height * 0.3;

    if (renderBox != null) {
      final offset = renderBox.localToGlobal(Offset.zero);
      final size = renderBox.size;
      left = (offset.dx + size.width - menuWidth).clamp(12.0, screenSize.width - menuWidth - 12.0);
      final belowTop = offset.dy + size.height + 6.0;
      if (belowTop + estimatedHeight <= screenSize.height - 20.0) {
        top = belowTop;
      } else {
        top = (offset.dy - estimatedHeight - 6.0).clamp(24.0, screenSize.height - estimatedHeight - 20.0);
      }
    }

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup menu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (ctx, _, __) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: Material(
                color: Colors.transparent,
                child: SizedBox(
                  width: menuWidth,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20.0),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1C1C1E).withValues(alpha: 0.92)
                              : Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(20.0),
                          border: Border.all(
                            color: NgamSurfaceTokens.border(isDark),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildGlassActionTile(
                              icon: HugeIcons.strokeRoundedQrCode,
                              label: 'Butiran & QR',
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              isDark: isDark,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _openVoucherDetail(voucher);
                              },
                            ),
                            _buildGlassActionTile(
                              icon: HugeIcons.strokeRoundedCopy01,
                              label: 'Salin Kod',
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              isDark: isDark,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                Clipboard.setData(ClipboardData(text: voucher.code));
                                showGlassToast(context, 'Kod "${voucher.code}" disalin!');
                              },
                            ),
                            _buildGlassActionTile(
                              icon: HugeIcons.strokeRoundedEdit02,
                              label: 'Sunting',
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              isDark: isDark,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _openVoucherDetail(voucher, startInEditMode: true);
                              },
                            ),
                            _buildGlassActionTile(
                              icon: HugeIcons.strokeRoundedDelete02,
                              label: 'Padam',
                              color: const Color(0xFFEF5350),
                              isDark: isDark,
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
          ],
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildGlassActionTile({
    required List<List<dynamic>> icon,
    required String label,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        hoverColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.14, lightAlpha: 0.06),
        highlightColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.16, lightAlpha: 0.08),
        splashColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              HugeIcon(icon: icon, color: color, size: 17),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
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
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Theme(
          data: isDark
              ? ThemeData.dark().copyWith(
                  colorScheme: const ColorScheme.dark(
                    primary: Color(0xFF42A5F5),
                    surface: Color(0xFF1C1C1E),
                  ),
                )
              : ThemeData.light().copyWith(
                  colorScheme: const ColorScheme.light(
                    primary: Color(0xFF42A5F5),
                    surface: Colors.white,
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
    final rawDesc = _descriptionCtrl.text
        .trim()
        .replaceFirst(RegExp(r'^\[Reward:\s*.*?\]\s*'), '')
        .trim();
    String? descToSave = rawDesc.isEmpty ? null : rawDesc;
    if (rewardName != null && rewardName.isNotEmpty) {
      final tag = '[Reward: $rewardName]';
      descToSave = (descToSave == null || descToSave.isEmpty) ? tag : '$tag $descToSave';
    }
    final isNonCashReward = _discountType == 'free_item' ||
        _discountType == 'free_shipping' ||
        _discountType == 'buy_x_get_y';
    final effectiveDiscountVal = isNonCashReward
        ? (discountVal > 0 ? discountVal : 1.0)
        : discountVal;

    setState(() => _isSaving = true);

    try {
      if (widget.initialVoucher == null) {
        await _voucherService.createVoucher(
          code: code,
          title: title,
          description: descToSave,
          discountType: _discountType,
          discountValue: effectiveDiscountVal,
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
          'discount_value': effectiveDiscountVal,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.initialVoucher != null;
    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final amberChipText = NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.dialogBg(isDark),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                color: NgamSurfaceTokens.handleColor(isDark),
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
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Konfigurasi jenis diskaun, had siling, kuota & kelayakan',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          Divider(color: NgamSurfaceTokens.divider(isDark), height: 16),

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
                    _buildLivePreviewCard(isDark),

                    const SizedBox(height: 22),

                    // SECTION 1: KOD & TAJUK
                    _buildSectionHeader('1. Maklumat Baucar', HugeIcons.strokeRoundedTag01, isDark),
                    const SizedBox(height: 12),

                    // Code with auto generator
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _codeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Kod Baucar (cth: RAYA20)',
                              labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                              filled: true,
                              fillColor: NgamSurfaceTokens.subCardBg(isDark),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              prefixIcon: const Padding(
                                padding: EdgeInsets.all(14),
                                child: HugeIcon(icon: HugeIcons.strokeRoundedTicket01, color: Color(0xFF42A5F5), size: 18),
                              ),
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
                            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            foregroundColor: const Color(0xFF42A5F5),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                            ),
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
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Nama / Tajuk Promosi (cth: Diskaun Khas Hujung Minggu)',
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Tajuk baucar diperlukan';
                        return null;
                      },
                    ),

                    const SizedBox(height: 22),

                    // SECTION 2: PERATURAN & JENIS PROMOSI
                    _buildSectionHeader('2. Jenis Promosi & Ganjaran', HugeIcons.strokeRoundedGift, isDark),
                    const SizedBox(height: 12),

                    // Multi-Type Selector Wrap
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildTypeChip('percentage', 'Diskaun %', HugeIcons.strokeRoundedPercent, const Color(0xFF42A5F5), isDark),
                        _buildTypeChip('fixed_amount', 'Potongan Tunai (RM)', HugeIcons.strokeRoundedMoney03, const Color(0xFF44CF6C), isDark),
                        _buildTypeChip('free_item', 'Item / Servis Percuma', HugeIcons.strokeRoundedGift, const Color(0xFFFF9800), isDark),
                        _buildTypeChip('buy_x_get_y', 'Beli 1 Percuma 1 (B1F1)', HugeIcons.strokeRoundedShoppingCart01, const Color(0xFFAB47BC), isDark),
                        _buildTypeChip('points_multiplier', 'Poin Ahli (2x / 3x)', HugeIcons.strokeRoundedStar, const Color(0xFFFBBF24), isDark),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // If Free Item / Service reward is selected
                    if (_discountType == 'free_item') ...[
                      TextFormField(
                        controller: _rewardItemCtrl,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Nama Item / Servis Ganjaran *',
                          labelStyle: const TextStyle(color: Color(0xFFD97706), fontSize: 12),
                          hintText: 'Pilih dari produk kedai atau taip ganjaran tersuai',
                          hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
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
                                color: NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _rewardItemCtrl.text.trim() == prodName
                                      ? const Color(0xFFFF9800)
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                '+ $prodName',
                                style: TextStyle(color: amberChipText, fontSize: 10.5, fontWeight: FontWeight.w500),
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
                        if (_discountType != 'free_item' && _discountType != 'buy_x_get_y') ...[
                          Expanded(
                            child: TextFormField(
                              controller: _discountValCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText: _discountType == 'percentage'
                                    ? 'Nilai Diskaun (%)'
                                    : (_discountType == 'points_multiplier' ? 'Gandaan Poin (cth: 2x)' : 'Potongan (RM)'),
                                labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                                prefixText: _discountType == 'fixed_amount' ? 'RM ' : null,
                                suffixText: _discountType == 'percentage'
                                    ? '%'
                                    : (_discountType == 'points_multiplier' ? 'x' : null),
                                prefixStyle: TextStyle(color: greenAccent, fontWeight: FontWeight.bold),
                                suffixStyle: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold),
                                filled: true,
                                fillColor: NgamSurfaceTokens.subCardBg(isDark),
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
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                            decoration: InputDecoration(
                              labelText: 'Belanja Min. (RM)',
                              labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                              prefixText: 'RM ',
                              prefixStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                              filled: true,
                              fillColor: NgamSurfaceTokens.subCardBg(isDark),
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
                          color: NgamSurfaceTokens.subCardBg(isDark),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Had Siling Diskaun (Max Cap)',
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textPrimary(isDark),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Cth: 10% diskaun tetapi dihadkan maks RM 15.00',
                                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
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
                                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Had Diskaun Maksimum (RM)',
                                  labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                                  prefixText: 'RM ',
                                  prefixStyle: const TextStyle(color: Color(0xFF42A5F5)),
                                  filled: true,
                                  fillColor: NgamSurfaceTokens.cardBg(isDark),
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
                    _buildSectionHeader('3. Had Penebusan & Kuota', HugeIcons.strokeRoundedFilterHorizontal, isDark),
                    const SizedBox(height: 12),

                    // Total Quota limit
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Hadkan Jumlah Kuota Keseluruhan',
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textPrimary(isDark),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Bila kuota habis, baucar ditutup secara automatik',
                                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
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
                              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'Jumlah Kuota Penebusan (cth: 100 unit)',
                                labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                                suffixText: 'unit',
                                filled: true,
                                fillColor: NgamSurfaceTokens.cardBg(isDark),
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
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Had Penebusan Setiap Pelanggan (cth: 1 kali guna)',
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                        suffixText: 'kali / pelanggan',
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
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
                    _buildSectionHeader('4. Tempoh Sah Kempen', HugeIcons.strokeRoundedCalendar03, isDark),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _pickDate(isStart: true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Tarikh Mula', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11)),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat('d MMM yyyy').format(_startDate),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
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
                                color: _hasExpiry
                                    ? NgamSurfaceTokens.subCardBg(isDark)
                                    : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.03, lightAlpha: 0.03),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Tarikh Luput', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11)),
                                  const SizedBox(height: 4),
                                  Text(
                                    _hasExpiry && _endDate != null
                                        ? DateFormat('d MMM yyyy').format(_endDate!)
                                        : 'Tiada Luput',
                                    style: TextStyle(
                                      color: _hasExpiry
                                          ? NgamSurfaceTokens.textPrimary(isDark)
                                          : NgamSurfaceTokens.textMuted(isDark),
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
                        Text(
                          'Tetapkan Tarikh Luput Kempen',
                          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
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
                    _buildSectionHeader('5. Kelayakan Sasaran Pelanggan', HugeIcons.strokeRoundedUserGroup, isDark),
                    const SizedBox(height: 10),

                    Wrap(
                      spacing: 8,
                      children: [
                        _buildChoiceChip('Semua Pelanggan', 'all', isDark),
                        _buildChoiceChip('Pelanggan Baru', 'new_customers', isDark),
                        _buildChoiceChip('Ahli Sahaja', 'members_only', isDark),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Active Toggle
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Aktifkan Baucar Serta-Merta',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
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

  Widget _buildSectionHeader(String title, List<List<dynamic>> icon, bool isDark) {
    return Row(
      children: [
        HugeIcon(icon: icon, size: 16, color: const Color(0xFF42A5F5)),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildChoiceChip(String label, String value, bool isDark) {
    final isSelected = _customerEligibility == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.25 : 0.14),
      backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
      side: BorderSide(
        color: isSelected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
      ),
      labelStyle: TextStyle(
        color: isSelected
            ? (isDark ? Colors.white : const Color(0xFF1D4ED8))
            : NgamSurfaceTokens.textSecondary(isDark),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (val) {
        if (val) setState(() => _customerEligibility = value);
      },
    );
  }

  Widget _buildTypeChip(String type, String label, dynamic icon, Color color, bool isDark) {
    final isSel = _discountType == type;
    final displayColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return GestureDetector(
      onTap: () {
        setState(() {
          _discountType = type;
          if ((type == 'free_item' || type == 'buy_x_get_y') &&
              _discountValCtrl.text.isEmpty) {
            _discountValCtrl.text = '1';
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: isSel
              ? displayColor.withValues(alpha: isDark ? 0.2 : 0.12)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? displayColor : NgamSurfaceTokens.border(isDark),
            width: isSel ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(icon: icon, size: 15, color: isSel ? displayColor : NgamSurfaceTokens.iconMuted(isDark)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isSel
                    ? (isDark ? Colors.white : displayColor)
                    : NgamSurfaceTokens.textSecondary(isDark),
                fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLivePreviewCard(bool isDark) {
    final code = _codeCtrl.text.trim().isEmpty ? 'CONTOH20' : _codeCtrl.text.trim().toUpperCase();
    final title = _titleCtrl.text.trim().isEmpty ? 'Baucar Diskaun Hebat' : _titleCtrl.text.trim();
    final discountVal = double.tryParse(_discountValCtrl.text.trim()) ?? 10.0;
    final minSpend = double.tryParse(_minSpendCtrl.text.trim()) ?? 0.0;
    final maxCap = double.tryParse(_maxCapCtrl.text.trim());
    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);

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
      badgeColor = const Color(0xFFFBBF24);
    } else {
      discountText = 'RM ${discountVal.toStringAsFixed(2)} OFF';
      badgeText = 'PROMO';
      badgeColor = const Color(0xFF42A5F5);
    }

    final displayBadgeColor = NgamSurfaceTokens.readableAccent(badgeColor, isDark);
    final minSpendText = minSpend > 0 ? 'Min. Belanja RM ${minSpend.toStringAsFixed(2)}' : 'Tanpa Belanja Min.';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: displayBadgeColor.withValues(alpha: 0.35)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedView, size: 14, color: displayBadgeColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'PREVIEW TIKET BAUCAR PELANGGAN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: displayBadgeColor,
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
              color: NgamSurfaceTokens.subCardBg(isDark),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: displayBadgeColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      color: displayBadgeColor,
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
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 1.0,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$discountText · $minSpendText',
                        style: TextStyle(color: greenAccent, fontSize: 11, fontWeight: FontWeight.bold),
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
