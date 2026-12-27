import 'dart:async';
import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/audit_service.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../widgets/glass_toast.dart';
import '../../orders/data/orders_service.dart';
import '../../settings/data/business_service.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/glass_pill_tab_bar.dart';
import '../../../core/theme/ngam_surface_tokens.dart';

// ============================================================
// CashDrawerPage — Shift Management, Petty Cash & Z-Report
// ============================================================

class CashDrawerPage extends StatefulWidget {
  const CashDrawerPage({super.key});

  @override
  State<CashDrawerPage> createState() => _CashDrawerPageState();
}

class _CashDrawerPageState extends State<CashDrawerPage> {
  String _businessId = '';
  String _businessName = 'Perniagaan Ngam';
  String _cashierName = 'Juruwang';

  int _selectedTab = 0; // 0 = Current Shift, 1 = History
  String _historyFilter = 'all'; // all, today, 7d, 30d

  bool _isShiftOpen = false;
  int _dailySequence = 1;
  String _shiftName = '';
  String _shiftRef = '';
  DateTime? _shiftStartTime;
  double _openingFloat = 0.00;

  double _cashSales = 0.00;
  double _qrSales = 0.00;
  double _cardSales = 0.00;
  bool _isLoadingSales = true;
  bool _isLoadingHistory = false;
  bool _hasUserEditedCounted = false;
  Timer? _autoRefreshTimer;

  List<Map<String, dynamic>> _pettyCashEntries = [];
  List<Map<String, dynamic>> _shiftHistory = [];
  final TextEditingController _countedCashCtrl = TextEditingController(text: '0.00');

  String _k(String key) => _businessId.isEmpty ? key : '${key}_$_businessId';

  String _suggestedShiftName() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'cash_drawer.shift_morning'.tr();
    if (hour >= 12 && hour < 18) return 'cash_drawer.shift_afternoon'.tr();
    return 'cash_drawer.shift_night'.tr();
  }

  String _generateShiftRef(DateTime date, int seq) {
    final yymmdd = DateFormat('yyMMdd').format(date);
    final seqStr = seq.toString().padLeft(2, '0');
    return 'SHF$yymmdd-$seqStr';
  }

  int _computeNextDailySequence() {
    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    int maxSeq = 0;
    for (final h in _shiftHistory) {
      final d = (h['shift_date'] ?? '').toString();
      if (d == todayKey) {
        final seq = (h['daily_sequence'] as num?)?.toInt() ?? 0;
        if (seq > maxSeq) maxSeq = seq;
      }
    }
    return maxSeq + 1;
  }

  @override
  void initState() {
    super.initState();
    _initCashDrawer();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _isShiftOpen) {
        _loadLiveShiftSales(silent: true);
      }
    });
  }

  Future<void> _initCashDrawer() async {
    setState(() => _isLoadingSales = true);
    try {
      final user = Supabase.instance.client.auth.currentUser;
      final metaName = user?.userMetadata?['full_name']?.toString().trim();
      if (metaName != null && metaName.isNotEmpty) {
        _cashierName = metaName;
      }

      final profile = await BusinessService().getBusinessProfile();
      if (profile != null) {
        _businessId = profile['id']?.toString() ?? '';
        final name = profile['business_name']?.toString().trim();
        if (name != null && name.isNotEmpty) {
          _businessName = name;
        }
      }

      await _loadPersistedShift();
      await _loadShiftHistory();
      if (_isShiftOpen) {
        await _loadLiveShiftSales(silent: true);
      }
    } catch (e) {
      debugPrint('[CashDrawer] Init error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingSales = false);
      }
    }
  }

  Future<void> _loadPersistedShift() async {
    final prefs = await SharedPreferences.getInstance();
    final isOpen = prefs.getBool(_k('cd_shift_open')) ?? false;
    final dailySeq = prefs.getInt(_k('cd_daily_seq')) ?? 1;
    final savedName = prefs.getString(_k('cd_shift_name')) ?? '';
    final savedRef = prefs.getString(_k('cd_shift_ref')) ?? '';
    final startIso = prefs.getString(_k('cd_shift_start_iso'));
    final openingFloat = prefs.getDouble(_k('cd_opening_float')) ?? 0.0;
    final entriesRaw = prefs.getString(_k('cd_petty_cash_entries'));

    List<Map<String, dynamic>> parsedEntries = [];
    if (entriesRaw != null && entriesRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(entriesRaw) as List<dynamic>;
        parsedEntries = decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      } catch (_) {}
    }

    final parsedStart = startIso != null ? DateTime.tryParse(startIso) : null;

    if (mounted) {
      setState(() {
        _isShiftOpen = isOpen;
        _dailySequence = dailySeq;
        _shiftName = savedName;
        _shiftRef = savedRef.isNotEmpty
            ? savedRef
            : (isOpen && parsedStart != null
                ? _generateShiftRef(parsedStart, dailySeq)
                : '');
        _shiftStartTime = parsedStart;
        _openingFloat = openingFloat;
        _pettyCashEntries = parsedEntries;
        if (!_hasUserEditedCounted) {
          _countedCashCtrl.text = _expectedCashInDrawer.toStringAsFixed(2);
        }
      });
    }
  }

  Future<void> _persistShift() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_k('cd_shift_open'), _isShiftOpen);
    await prefs.setInt(_k('cd_daily_seq'), _dailySequence);
    await prefs.setString(_k('cd_shift_name'), _shiftName);
    await prefs.setString(_k('cd_shift_ref'), _shiftRef);
    if (_shiftStartTime != null) {
      await prefs.setString(_k('cd_shift_start_iso'), _shiftStartTime!.toIso8601String());
    } else {
      await prefs.remove(_k('cd_shift_start_iso'));
    }
    await prefs.setDouble(_k('cd_opening_float'), _openingFloat);
    await prefs.setString(_k('cd_petty_cash_entries'), jsonEncode(_pettyCashEntries));
  }

  Future<void> _loadShiftHistory() async {
    if (mounted) setState(() => _isLoadingHistory = true);
    final Map<String, Map<String, dynamic>> merged = {};

    // 1. Load local cache immediately
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_k('cd_shift_history'));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        for (final item in decoded.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final ref = (m['shift_ref'] ?? m['id'] ?? '').toString();
          if (ref.isNotEmpty) merged[ref] = m;
        }
      }
    } catch (e) {
      debugPrint('[CashDrawer] Local history load error: $e');
    }

    // 2. Sync from Supabase cash_drawer_shifts if available
    if (_businessId.isNotEmpty) {
      try {
        final rows = await Supabase.instance.client
            .from('cash_drawer_shifts')
            .select()
            .eq('business_id', _businessId)
            .eq('status', 'closed')
            .order('opened_at', ascending: false)
            .limit(100);
        for (final row in (rows as List)) {
          final m = Map<String, dynamic>.from(row as Map);
          final ref = (m['shift_ref'] ?? m['id'] ?? '').toString();
          if (ref.isNotEmpty) merged[ref] = m;
        }
      } catch (e) {
        debugPrint('[CashDrawer] Cloud history sync skipped: $e');
      }
    }

    final sorted = merged.values.toList()
      ..sort((a, b) {
        final aDate = DateTime.tryParse((a['closed_at'] ?? a['opened_at'] ?? '').toString()) ?? DateTime(2000);
        final bDate = DateTime.tryParse((b['closed_at'] ?? b['opened_at'] ?? '').toString()) ?? DateTime(2000);
        return bDate.compareTo(aDate);
      });

    if (mounted) {
      setState(() {
        _shiftHistory = sorted;
        if (!_isShiftOpen) {
          _dailySequence = _computeNextDailySequence();
        }
        _isLoadingHistory = false;
      });
    }
  }

  Future<void> _saveClosedShiftToHistory(Map<String, dynamic> record) async {
    setState(() {
      _shiftHistory.removeWhere((e) => e['shift_ref'] == record['shift_ref']);
      _shiftHistory.insert(0, record);
    });

    // 1. Always persist locally so history works immediately & offline
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_k('cd_shift_history'), jsonEncode(_shiftHistory.take(100).toList()));
    } catch (e) {
      debugPrint('[CashDrawer] Local history save error: $e');
    }

    // 2. Sync to Supabase cash_drawer_shifts for multi-device history
    if (_businessId.isNotEmpty) {
      try {
        final userId = Supabase.instance.client.auth.currentUser?.id;
        await Supabase.instance.client.from('cash_drawer_shifts').upsert({
          'business_id': _businessId,
          'shift_ref': record['shift_ref'],
          'shift_name': record['shift_name'],
          'daily_sequence': record['daily_sequence'],
          'shift_date': record['shift_date'],
          'cashier_name': record['cashier_name'],
          'cashier_user_id': userId,
          'opened_at': record['opened_at'],
          'closed_at': record['closed_at'],
          'status': 'closed',
          'opening_float': record['opening_float'],
          'cash_sales': record['cash_sales'],
          'qr_sales': record['qr_sales'],
          'card_sales': record['card_sales'],
          'total_revenue': record['total_revenue'],
          'petty_cash_in': record['petty_cash_in'],
          'petty_cash_out': record['petty_cash_out'],
          'expected_cash': record['expected_cash'],
          'counted_cash': record['counted_cash'],
          'discrepancy': record['discrepancy'],
          'petty_cash_entries': record['petty_cash_entries'] ?? [],
        }, onConflict: 'business_id,shift_ref');
      } catch (e) {
        debugPrint('[CashDrawer] Cloud shift save skipped: $e');
      }
    }
  }

  Future<void> _loadLiveShiftSales({bool silent = false}) async {
    if (!_isShiftOpen || _businessId.isEmpty) {
      if (mounted && !silent) setState(() => _isLoadingSales = false);
      return;
    }
    if (!silent) {
      setState(() => _isLoadingSales = true);
    }
    try {
      final now = DateTime.now();
      final since = (_shiftStartTime ?? DateTime(now.year, now.month, now.day)).toIso8601String();

      final orders = await Supabase.instance.client
          .from('orders')
          .select('id, total, payment_method, payment_splits, status, payment_status, source, created_at')
          .eq('business_id', _businessId)
          .gte('created_at', since);

      double cash = 0.0;
      double qr = 0.0;
      double card = 0.0;

      for (final order in orders) {
        final orderStatus = (order['status'] as String?)?.toLowerCase() ?? 'pending';
        final payStatus = (order['payment_status'] as String?)?.toLowerCase() ?? 'paid';
        final source = (order['source'] as String?)?.toLowerCase() ?? 'pos';
        if (orderStatus == 'cancelled' ||
            orderStatus == 'refund_pending' ||
            orderStatus == 'refunded' ||
            payStatus == 'refund_pending' ||
            payStatus == 'refunded') {
          continue;
        }
        // Jangan kira pesanan dalam talian yang masih 'unpaid' sebelum pelanggan selesai membayar
        if (payStatus == 'unpaid' && orderStatus != 'completed' && source != 'pos') {
          continue;
        }
        final total = (order['total'] as num?)?.toDouble() ?? 0.0;
        final method = (order['payment_method'] as String?)?.toLowerCase() ?? 'cash';
        final splits = order['payment_splits'] as List<dynamic>?;

        if (splits != null && splits.isNotEmpty) {
          for (final s in splits) {
            final splitMethod = (s['method'] as String?)?.toLowerCase() ?? 'cash';
            final splitAmt = (s['amount'] as num?)?.toDouble() ?? 0.0;
            if (splitMethod == 'duitnow' || splitMethod == 'qr' || splitMethod == 'ewallet') {
              qr += splitAmt;
            } else if (splitMethod == 'card') {
              card += splitAmt;
            } else {
              cash += splitAmt;
            }
          }
        } else {
          if (method == 'duitnow' || method == 'qr' || method == 'ewallet') {
            qr += total;
          } else if (method == 'card') {
            card += total;
          } else {
            cash += total;
          }
        }
      }

      if (mounted) {
        setState(() {
          _cashSales = cash;
          _qrSales = qr;
          _cardSales = card;
          _isLoadingSales = false;
          if (!_hasUserEditedCounted) {
            _countedCashCtrl.text = _expectedCashInDrawer.toStringAsFixed(2);
          }
        });
      }
    } catch (e) {
      debugPrint('[CashDrawer] Error loading live sales: $e');
      if (mounted) {
        setState(() => _isLoadingSales = false);
      }
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _countedCashCtrl.dispose();
    super.dispose();
  }

  String get _formattedShiftStart {
    if (_shiftStartTime == null) return '-';
    final now = DateTime.now();
    final isToday = _shiftStartTime!.year == now.year &&
        _shiftStartTime!.month == now.month &&
        _shiftStartTime!.day == now.day;
    final timeStr = DateFormat('hh:mm a').format(_shiftStartTime!);
    if (isToday) return 'Hari Ini, $timeStr';
    return DateFormat('dd MMM, hh:mm a').format(_shiftStartTime!);
  }

  double get _totalPettyCashOut {
    return _pettyCashEntries
        .where((e) => e['type'] == 'out')
        .fold(0.0, (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0.0));
  }

  double get _totalPettyCashIn {
    return _pettyCashEntries
        .where((e) => e['type'] == 'in')
        .fold(0.0, (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0.0));
  }

  double get _expectedCashInDrawer {
    return _openingFloat + _cashSales - _totalPettyCashOut + _totalPettyCashIn;
  }

  double get _totalShiftRevenue {
    return _cashSales + _qrSales + _cardSales;
  }

  double get _cashDiscrepancy {
    final counted = double.tryParse(_countedCashCtrl.text.trim()) ?? 0.0;
    return counted - _expectedCashInDrawer;
  }

  void _openStartShiftDialog() {
    final now = DateTime.now();
    final nextSeq = _computeNextDailySequence();
    final previewRef = _generateShiftRef(now, nextSeq);
    final todayLabel = DateFormat('EEE, dd MMM yyyy').format(now);
    final presets = [
      'cash_drawer.shift_morning'.tr(),
      'cash_drawer.shift_afternoon'.tr(),
      'cash_drawer.shift_night'.tr(),
      'cash_drawer.shift_full_day'.tr(),
    ];
    final nameCtrl = TextEditingController(text: _suggestedShiftName());
    final floatCtrl = TextEditingController(
      text: _openingFloat > 0 ? _openingFloat.toStringAsFixed(2) : '200.00',
    );

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final greenAccent = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: HugeIcon(
                            icon: HugeIcons.strokeRoundedStore01,
                            color: greenAccent,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'cash_drawer.open_shift_modal_title'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '$todayLabel • $previewRef',
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Quick Shift Name Preset Chips
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: presets.map((preset) {
                        final selected = nameCtrl.text.trim() == preset;
                        return GestureDetector(
                          onTap: () => setModalState(() => nameCtrl.text = preset),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.14)
                                  : NgamSurfaceTokens.subCardBg(isDark),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: selected
                                    ? greenAccent
                                    : NgamSurfaceTokens.border(isDark),
                              ),
                            ),
                            child: Text(
                              preset,
                              style: TextStyle(
                                color: selected ? greenAccent : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 12,
                                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    TextField(
                      controller: nameCtrl,
                      onChanged: (_) => setModalState(() {}),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: 'cash_drawer.shift_name_label'.tr(),
                        hintText: 'cash_drawer.shift_name_hint'.tr(),
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: greenAccent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    TextField(
                      controller: floatCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        prefixText: 'RM ',
                        prefixStyle: TextStyle(color: greenAccent, fontWeight: FontWeight.bold, fontSize: 18),
                        labelText: 'cash_drawer.opening_float_label'.tr(),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: greenAccent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () async {
                          final parsed = double.tryParse(floatCtrl.text.trim());
                          if (parsed == null || parsed < 0) {
                            showGlassToast(context, 'cash_drawer.invalid_float'.tr(), isError: true);
                            return;
                          }
                          final openTime = DateTime.now();
                          final seq = _computeNextDailySequence();
                          final ref = _generateShiftRef(openTime, seq);
                          final finalName = nameCtrl.text.trim().isNotEmpty
                              ? nameCtrl.text.trim()
                              : _suggestedShiftName();

                          setState(() {
                            _isShiftOpen = true;
                            _dailySequence = seq;
                            _shiftName = finalName;
                            _shiftRef = ref;
                            _shiftStartTime = openTime;
                            _openingFloat = parsed;
                            _cashSales = 0.0;
                            _qrSales = 0.0;
                            _cardSales = 0.0;
                            _pettyCashEntries = [];
                            _hasUserEditedCounted = false;
                            _countedCashCtrl.text = parsed.toStringAsFixed(2);
                            _selectedTab = 0;
                          });
                          await _persistShift();
                          AuditService.log(
                            action: 'SHIFT_OPENED',
                            severity: 'info',
                            targetType: 'cash_drawer',
                            description: '$finalName ($ref) dibuka oleh $_cashierName dengan float awal RM ${parsed.toStringAsFixed(2)}.',
                            metadata: {
                              'target_label': '$finalName • $ref',
                              'details': {
                                'shift_ref': ref,
                                'shift_name': finalName,
                                'opening_float': parsed,
                                'cashier': _cashierName,
                              },
                            },
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            showGlassToast(
                              context,
                              'cash_drawer.shift_opened_toast'.tr(args: [finalName, ref]),
                            );
                            _loadLiveShiftSales();
                          }
                        },
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: Colors.black, size: 18),
                        label: Text(
                          'cash_drawer.start_shift_now'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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

  void _openAddPettyCashDialog() {
    if (!_isShiftOpen) {
      showGlassToast(context, 'Sila buka syif terlebih dahulu sebelum rekod aliran tunai.', isError: true);
      return;
    }

    final reasonCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    String type = 'out';

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final greenAccent = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                    const SizedBox(height: 18),
                    Text(
                      'Rekod Aliran Tunai Laci',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Catat perbelanjaan wang runcit atau tambah float manual.',
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                    ),
                    const SizedBox(height: 18),

                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => type = 'out'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                              decoration: BoxDecoration(
                                color: type == 'out'
                                    ? Colors.redAccent.withValues(alpha: isDark ? 0.2 : 0.14)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: type == 'out' ? Colors.redAccent : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Tunai Keluar',
                                    style: TextStyle(
                                      color: type == 'out'
                                          ? (isDark ? Colors.white : Colors.red.shade700)
                                          : NgamSurfaceTokens.textSecondary(isDark),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => type = 'in'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                              decoration: BoxDecoration(
                                color: type == 'in'
                                    ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.2 : 0.14)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: type == 'in' ? greenAccent : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Tunai Masuk (Float)',
                                    style: TextStyle(
                                      color: type == 'in'
                                          ? (isDark ? Colors.white : greenAccent)
                                          : NgamSurfaceTokens.textSecondary(isDark),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    TextField(
                      controller: reasonCtrl,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
                      decoration: InputDecoration(
                        labelText: 'Sebab / Butiran Item',
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: amtCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        prefixText: 'RM ',
                        prefixStyle: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold),
                        labelText: 'Jumlah (RM)',
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),

                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                        ),
                        onPressed: () async {
                          final amt = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
                          if (reasonCtrl.text.trim().isEmpty || amt <= 0) {
                            showGlassToast(context, 'Sila masukkan sebab dan jumlah yang sah', isError: true);
                            return;
                          }

                          final timeLabel = DateFormat('hh:mm a').format(DateTime.now());
                          setState(() {
                            _pettyCashEntries.insert(0, {
                              'id': 'PC-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}',
                              'type': type,
                              'reason': reasonCtrl.text.trim(),
                              'amount': amt,
                              'time': timeLabel,
                              'author': _cashierName,
                            });
                            if (!_hasUserEditedCounted) {
                              _countedCashCtrl.text = _expectedCashInDrawer.toStringAsFixed(2);
                            }
                          });
                          await _persistShift();

                          AuditService.log(
                            action: type == 'in' ? 'CASH_DRAWER_IN' : 'CASH_DRAWER_OUT',
                            severity: amt >= 100 ? 'warning' : 'info',
                            targetType: 'cash_drawer',
                            description: 'Pergerakan tunai RM ${amt.toStringAsFixed(2)} (${type == 'in' ? 'Masuk' : 'Keluar'}): ${reasonCtrl.text.trim()}.',
                            metadata: {
                              'target_label': type == 'in' ? 'Masuk Tunai' : 'Keluar Tunai',
                              'details': {
                                'amount': amt,
                                'reason': reasonCtrl.text.trim(),
                                'cashier': _cashierName,
                              },
                            },
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) showGlassToast(context, 'Aliran tunai berjaya direkod!');
                        },
                        child: const Text('Simpan Rekod', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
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

  Future<void> _deletePettyCashEntry(String id) async {
    setState(() {
      _pettyCashEntries.removeWhere((e) => e['id'] == id);
      if (!_hasUserEditedCounted) {
        _countedCashCtrl.text = _expectedCashInDrawer.toStringAsFixed(2);
      }
    });
    await _persistShift();
    if (mounted) {
      showGlassToast(context, 'Rekod wang runcit dipadam.');
    }
  }

  void _openDenominationCounter() {
    int c100 = 0, c50 = 0, c20 = 0, c10 = 0, c5 = 0, c1 = 0;
    final coinsCtrl = TextEditingController(text: '0.00');

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final greenAccent = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
        final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final coins = double.tryParse(coinsCtrl.text.trim()) ?? 0.0;
            final total = (c100 * 100.0) +
                (c50 * 50.0) +
                (c20 * 20.0) +
                (c10 * 10.0) +
                (c5 * 5.0) +
                (c1 * 1.0) +
                coins;

            Widget buildDenomRow(String label, double value, int count, Function(int) onChanged) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 64,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: blueAccent, fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: count > 0 ? () => setModalState(() => onChanged(count - 1)) : null,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subtleFill(
                            isDark,
                            darkAlpha: count > 0 ? 0.08 : 0.03,
                            lightAlpha: count > 0 ? 0.07 : 0.03,
                          ),
                          border: Border.all(
                            color: count > 0
                                ? NgamSurfaceTokens.borderStrong(isDark)
                                : NgamSurfaceTokens.border(isDark),
                          ),
                        ),
                        child: Text(
                          '−',
                          style: TextStyle(
                            color: count > 0
                                ? NgamSurfaceTokens.textPrimary(isDark)
                                : NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setModalState(() => onChanged(count + 1)),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5).withValues(alpha: 0.16),
                          border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.45)),
                        ),
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedAdd01,
                          color: blueAccent,
                          size: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'RM ${(count * value).toStringAsFixed(2)}',
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 24,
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
                    Row(
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedCoinsSwap, color: greenAccent, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Kiraan Wang Kertas & Syiling',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Kira kepingan wang tunai fizikal dalam laci untuk mengelakkan ralat manual.',
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    buildDenomRow('RM 100', 100, c100, (v) => c100 = v),
                    buildDenomRow('RM 50', 50, c50, (v) => c50 = v),
                    buildDenomRow('RM 20', 20, c20, (v) => c20 = v),
                    buildDenomRow('RM 10', 10, c10, (v) => c10 = v),
                    buildDenomRow('RM 5', 5, c5, (v) => c5 = v),
                    buildDenomRow('RM 1', 1, c1, (v) => c1 = v),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Jumlah Syiling (RM)',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: TextField(
                            controller: coinsCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            onChanged: (_) => setModalState(() {}),
                            decoration: InputDecoration(
                              prefixText: 'RM ',
                              prefixStyle: TextStyle(color: blueAccent, fontSize: 12, fontWeight: FontWeight.bold),
                              filled: true,
                              fillColor: NgamSurfaceTokens.subCardBg(isDark),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Divider(color: NgamSurfaceTokens.divider(isDark), height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'Jumlah Nilai Tunai:',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'RM ${total.toStringAsFixed(2)}',
                          style: TextStyle(color: greenAccent, fontWeight: FontWeight.w900, fontSize: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          foregroundColor: Colors.black,
                        ),
                        onPressed: () {
                          setState(() {
                            _hasUserEditedCounted = true;
                            _countedCashCtrl.text = total.toStringAsFixed(2);
                          });
                          Navigator.pop(modalCtx);
                          showGlassToast(context, 'Jumlah kiraan RM ${total.toStringAsFixed(2)} dimasukkan!');
                        },
                        child: const Text('Gunakan Jumlah Kiraan Ini', style: TextStyle(fontWeight: FontWeight.bold)),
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

  void _shareZReportWhatsApp({Map<String, dynamic>? shift}) async {
    final bool isHist = shift != null;
    final String sName = isHist
        ? (shift['shift_name'] ?? 'Syif Harian').toString()
        : (_shiftName.isNotEmpty ? _shiftName : _suggestedShiftName());
    final String sRef = isHist
        ? (shift['shift_ref'] ?? '').toString()
        : _shiftRef;
    final String cashier = isHist
        ? (shift['cashier_name'] ?? _cashierName).toString()
        : _cashierName;
    final double openingFloat = isHist
        ? ((shift['opening_float'] as num?)?.toDouble() ?? 0.0)
        : _openingFloat;
    final double cashSales = isHist
        ? ((shift['cash_sales'] as num?)?.toDouble() ?? 0.0)
        : _cashSales;
    final double qrSales = isHist
        ? ((shift['qr_sales'] as num?)?.toDouble() ?? 0.0)
        : _qrSales;
    final double cardSales = isHist
        ? ((shift['card_sales'] as num?)?.toDouble() ?? 0.0)
        : _cardSales;
    final double pettyIn = isHist
        ? ((shift['petty_cash_in'] as num?)?.toDouble() ?? 0.0)
        : _totalPettyCashIn;
    final double pettyOut = isHist
        ? ((shift['petty_cash_out'] as num?)?.toDouble() ?? 0.0)
        : _totalPettyCashOut;
    final double expectedCash = isHist
        ? ((shift['expected_cash'] as num?)?.toDouble() ?? 0.0)
        : _expectedCashInDrawer;
    final double counted = isHist
        ? ((shift['counted_cash'] as num?)?.toDouble() ?? 0.0)
        : (double.tryParse(_countedCashCtrl.text.trim()) ?? 0.0);
    final double discrepancy = isHist
        ? ((shift['discrepancy'] as num?)?.toDouble() ?? 0.0)
        : _cashDiscrepancy;
    final double totalRev = isHist
        ? ((shift['total_revenue'] as num?)?.toDouble() ?? (cashSales + qrSales + cardSales))
        : _totalShiftRevenue;

    final DateTime reportDate = isHist
        ? (DateTime.tryParse((shift['closed_at'] ?? shift['opened_at'] ?? '').toString()) ?? DateTime.now())
        : DateTime.now();
    final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(reportDate);
    final statusText = discrepancy.abs() < 0.005
        ? 'Tepat (RM 0.00)'
        : discrepancy > 0
            ? 'Lebihan (+RM ${discrepancy.toStringAsFixed(2)})'
            : 'Kurangan (-RM ${discrepancy.abs().toStringAsFixed(2)})';

    final message = '''
*PENYATA TUTUP KAUNTER (Z-REPORT)*
Premis: $_businessName
Tarikh: $dateStr
Syif: $sName ($sRef) | Juruwang: $cashier
--------------------------------
Jualan Tunai: RM ${cashSales.toStringAsFixed(2)}
DuitNow QR / E-Wallet: RM ${qrSales.toStringAsFixed(2)}
Kad Kredit / Debit: RM ${cardSales.toStringAsFixed(2)}
--------------------------------
*JUMLAH HASIL SYIF: RM ${totalRev.toStringAsFixed(2)}*
--------------------------------
Float Permulaan: RM ${openingFloat.toStringAsFixed(2)}
Wang Runcit Masuk: +RM ${pettyIn.toStringAsFixed(2)}
Wang Runcit Keluar: -RM ${pettyOut.toStringAsFixed(2)}
Jangkaan Tunai Laci: RM ${expectedCash.toStringAsFixed(2)}
Kiraan Tunai Sebenar: RM ${counted.toStringAsFixed(2)}
Selisih Tunai: $statusText
--------------------------------
Status: Syif Ditutup & Disahkan ke Cloud
''';

    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) showGlassToast(context, 'Tidak dapat membuka WhatsApp', isError: true);
    }
  }

  Future<void> _downloadZReportReceipt({Map<String, dynamic>? shift}) async {
    showGlassToast(context, 'export.preparing'.tr());
    try {
      final bool isHist = shift != null;
      final String sName = isHist
          ? (shift['shift_name'] ?? 'Syif Harian').toString()
          : (_shiftName.isNotEmpty ? _shiftName : _suggestedShiftName());
      final String sRef = isHist
          ? (shift['shift_ref'] ?? 'SHF').toString()
          : (_shiftRef.isNotEmpty ? _shiftRef : 'SHF');
      final String cashier = isHist
          ? (shift['cashier_name'] ?? _cashierName).toString()
          : _cashierName;
      final double openingFloat = isHist
          ? ((shift['opening_float'] as num?)?.toDouble() ?? 0.0)
          : _openingFloat;
      final double cashSales = isHist
          ? ((shift['cash_sales'] as num?)?.toDouble() ?? 0.0)
          : _cashSales;
      final double qrSales = isHist
          ? ((shift['qr_sales'] as num?)?.toDouble() ?? 0.0)
          : _qrSales;
      final double cardSales = isHist
          ? ((shift['card_sales'] as num?)?.toDouble() ?? 0.0)
          : _cardSales;
      final double pettyIn = isHist
          ? ((shift['petty_cash_in'] as num?)?.toDouble() ?? 0.0)
          : _totalPettyCashIn;
      final double pettyOut = isHist
          ? ((shift['petty_cash_out'] as num?)?.toDouble() ?? 0.0)
          : _totalPettyCashOut;
      final double expectedCash = isHist
          ? ((shift['expected_cash'] as num?)?.toDouble() ?? 0.0)
          : _expectedCashInDrawer;
      final double counted = isHist
          ? ((shift['counted_cash'] as num?)?.toDouble() ?? 0.0)
          : (double.tryParse(_countedCashCtrl.text.trim()) ?? 0.0);
      final double discrepancy = isHist
          ? ((shift['discrepancy'] as num?)?.toDouble() ?? 0.0)
          : _cashDiscrepancy;
      final double totalRev = isHist
          ? ((shift['total_revenue'] as num?)?.toDouble() ?? (cashSales + qrSales + cardSales))
          : _totalShiftRevenue;

      final DateTime? openDt = isHist
          ? DateTime.tryParse((shift['opened_at'] ?? '').toString())
          : _shiftStartTime;
      final DateTime closeDt = isHist
          ? (DateTime.tryParse((shift['closed_at'] ?? '').toString()) ?? DateTime.now())
          : DateTime.now();
      final openLabel = openDt != null
          ? DateFormat('dd/MM/yyyy hh:mm a').format(openDt)
          : _formattedShiftStart;
      final closeLabel = DateFormat('dd/MM/yyyy hh:mm a').format(closeDt);

      final buffer = StringBuffer();
      buffer.writeln('========================================');
      buffer.writeln('       LAPORAN Z-REPORT PENUTUPAN SYIF  ');
      buffer.writeln('========================================');
      buffer.writeln('Perniagaan : $_businessName');
      buffer.writeln('Nama Syif  : $sName');
      buffer.writeln('Rujukan    : $sRef');
      buffer.writeln('Juruwang   : $cashier');
      buffer.writeln('Masa Mula  : $openLabel');
      buffer.writeln('Masa Tamat : $closeLabel');
      buffer.writeln('----------------------------------------');
      buffer.writeln('RINGKASAN TUNAI LACI (DRAWER):');
      buffer.writeln('- Baki Awal Float     : RM ${openingFloat.toStringAsFixed(2)}');
      buffer.writeln('- Jualan Tunai        : RM ${cashSales.toStringAsFixed(2)}');
      buffer.writeln('- Wang Runcit Masuk   : + RM ${pettyIn.toStringAsFixed(2)}');
      buffer.writeln('- Wang Runcit Keluar  : - RM ${pettyOut.toStringAsFixed(2)}');
      buffer.writeln('----------------------------------------');
      buffer.writeln('Tunai Dijangka        : RM ${expectedCash.toStringAsFixed(2)}');
      buffer.writeln('Tunai Sebenar Dikira  : RM ${counted.toStringAsFixed(2)}');
      buffer.writeln('Perbezaan (Variance)  : RM ${discrepancy.toStringAsFixed(2)} (${discrepancy >= 0 ? "Tepat/Lebihan" : "Kurangan"})');
      buffer.writeln('----------------------------------------');
      buffer.writeln('SALURAN PEMBAYARAN BUKAN TUNAI:');
      buffer.writeln('- DuitNow QR E-Wallet : RM ${qrSales.toStringAsFixed(2)}');
      buffer.writeln('- Kad Debit / Kredit  : RM ${cardSales.toStringAsFixed(2)}');
      buffer.writeln('========================================');
      buffer.writeln('JUMLAH HASIL KESELURUHAN: RM ${totalRev.toStringAsFixed(2)}');
      buffer.writeln('========================================');
      buffer.writeln('Dijana oleh Sistem POS Ngam Business.');

      await saveAndDownloadText(
        textContent: buffer.toString(),
        fileName: 'Z_Report_$sRef.txt',
      );

      final csvBuffer = StringBuffer();
      csvBuffer.writeln('Kategori,Butiran,Jumlah_RM');
      csvBuffer.writeln('Maklumat,Perniagaan,$_businessName');
      csvBuffer.writeln('Maklumat,Nama_Syif,$sName');
      csvBuffer.writeln('Maklumat,Rujukan_Syif,$sRef');
      csvBuffer.writeln('Maklumat,Juruwang,$cashier');
      csvBuffer.writeln('Tunai,Baki_Awal_Float,${openingFloat.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Jualan_Tunai,${cashSales.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Wang_Runcit_Masuk,${pettyIn.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Wang_Runcit_Keluar,-${pettyOut.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Tunai_Dijangka,${expectedCash.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Tunai_Dikira,${counted.toStringAsFixed(2)}');
      csvBuffer.writeln('Tunai,Perbezaan_Variance,${discrepancy.toStringAsFixed(2)}');
      csvBuffer.writeln('Digital,DuitNow_QR,${qrSales.toStringAsFixed(2)}');
      csvBuffer.writeln('Digital,Kad_Bank,${cardSales.toStringAsFixed(2)}');
      csvBuffer.writeln('Ringkasan,JUMLAH_HASIL,${totalRev.toStringAsFixed(2)}');

      await saveAndDownloadCsv(
        csvContent: csvBuffer.toString(),
        fileName: 'Z_Report_$sRef.csv',
      );

      if (mounted) {
        showGlassToast(context, 'export.report_success'.tr());
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'export.export_failed'.tr(), isError: true);
      }
    }
  }

  void _showZReportDialog() {
    final isBalanced = _cashDiscrepancy.abs() < 0.005;
    final activeName = _shiftName.isNotEmpty ? _shiftName : _suggestedShiftName();
    final activeRef = _shiftRef.isNotEmpty
        ? _shiftRef
        : _generateShiftRef(_shiftStartTime ?? DateTime.now(), _dailySequence);

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final greenReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
        final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);
        final waReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF25D366), isDark);

        return Container(
          padding: EdgeInsets.fromLTRB(22, 20, 22, MediaQuery.of(ctx).viewPadding.bottom + 24),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
          ),
          child: SingleChildScrollView(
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
                const SizedBox(height: 18),
                HugeIcon(icon: HugeIcons.strokeRoundedInvoice02, color: greenReadable, size: 34),
                const SizedBox(height: 10),
                Text(
                  'Tutup Syif & Audit Z-Report',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  '$activeName ($activeRef) • $_cashierName',
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  ),
                  child: Column(
                    children: [
                      _buildZRow('Baki Awal Float', 'RM ${_openingFloat.toStringAsFixed(2)}', isDark: isDark),
                      _buildZRow('Jualan Tunai', 'RM ${_cashSales.toStringAsFixed(2)}', isDark: isDark),
                      if (_totalPettyCashIn > 0)
                        _buildZRow('Wang Runcit Masuk', '+ RM ${_totalPettyCashIn.toStringAsFixed(2)}', color: emeraldReadable, isDark: isDark),
                      if (_totalPettyCashOut > 0)
                        _buildZRow('Wang Runcit Keluar', '- RM ${_totalPettyCashOut.toStringAsFixed(2)}', color: Colors.redAccent, isDark: isDark),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('Jangkaan Tunai Laci', 'RM ${_expectedCashInDrawer.toStringAsFixed(2)}', isBold: true, isDark: isDark),
                      _buildZRow('Kiraan Tunai Sebenar', 'RM ${(double.tryParse(_countedCashCtrl.text.trim()) ?? 0).toStringAsFixed(2)}', isBold: true, isDark: isDark),
                      _buildZRow(
                        'Selisih Tunai',
                        isBalanced
                            ? 'cash_drawer.status_exact'.tr()
                            : '${_cashDiscrepancy > 0 ? "+" : "-"}RM ${_cashDiscrepancy.abs().toStringAsFixed(2)} (${_cashDiscrepancy > 0 ? 'cash_drawer.status_surplus'.tr() : 'cash_drawer.status_shortage'.tr()})',
                        color: isBalanced ? emeraldReadable : (_cashDiscrepancy > 0 ? const Color(0xFF42A5F5) : Colors.redAccent),
                        isBold: true,
                        isDark: isDark,
                      ),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('DuitNow / E-Wallet', 'RM ${_qrSales.toStringAsFixed(2)}', isDark: isDark),
                      _buildZRow('Kad Kredit / Debit', 'RM ${_cardSales.toStringAsFixed(2)}', isDark: isDark),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('JUMLAH HASIL SYIF', 'RM ${_totalShiftRevenue.toStringAsFixed(2)}', color: greenReadable, isBold: true, fontSize: 14.5, isDark: isDark),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NgamSurfaceTokens.textPrimary(isDark),
                          side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        ),
                        onPressed: () => _downloadZReportReceipt(),
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedPrinter, color: NgamSurfaceTokens.textPrimary(isDark), size: 16),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('cash_drawer.download_report'.tr(), style: const TextStyle(fontSize: 12))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: waReadable,
                          side: BorderSide(color: waReadable),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        ),
                        onPressed: () => _shareZReportWhatsApp(),
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedMessage01, color: waReadable, size: 16),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('cash_drawer.share_whatsapp'.tr(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () async {
                      final now = DateTime.now();
                      final openedAt = _shiftStartTime ?? now;
                      final counted = double.tryParse(_countedCashCtrl.text.trim()) ?? 0.0;
                      final discrepancy = _cashDiscrepancy;
                      final totalRev = _totalShiftRevenue;

                      final closedRecord = <String, dynamic>{
                        'shift_ref': activeRef,
                        'shift_name': activeName,
                        'daily_sequence': _dailySequence,
                        'shift_date': DateFormat('yyyy-MM-dd').format(openedAt),
                        'cashier_name': _cashierName,
                        'opened_at': openedAt.toIso8601String(),
                        'closed_at': now.toIso8601String(),
                        'status': 'closed',
                        'opening_float': _openingFloat,
                        'cash_sales': _cashSales,
                        'qr_sales': _qrSales,
                        'card_sales': _cardSales,
                        'total_revenue': totalRev,
                        'petty_cash_in': _totalPettyCashIn,
                        'petty_cash_out': _totalPettyCashOut,
                        'expected_cash': _expectedCashInDrawer,
                        'counted_cash': counted,
                        'discrepancy': discrepancy,
                        'petty_cash_entries': List<Map<String, dynamic>>.from(_pettyCashEntries),
                      };

                      await _saveClosedShiftToHistory(closedRecord);

                      AuditService.log(
                        action: 'SHIFT_CLOSED',
                        severity: discrepancy.abs() >= 10 ? 'warning' : 'info',
                        targetType: 'cash_drawer',
                        description: '$activeName ($activeRef) ditutup oleh $_cashierName. Jumlah hasil: RM ${totalRev.toStringAsFixed(2)}, Selisih tunai: RM ${discrepancy.toStringAsFixed(2)}.',
                        metadata: {
                          'target_label': 'Z-Report $activeName • $activeRef',
                          'details': {
                            'shift_ref': activeRef,
                            'shift_name': activeName,
                            'opening_float': _openingFloat,
                            'cash_sales': _cashSales,
                            'qr_sales': _qrSales,
                            'card_sales': _cardSales,
                            'expected_cash': _expectedCashInDrawer,
                            'counted_cash': counted,
                            'discrepancy': discrepancy,
                          },
                        },
                      );

                      setState(() {
                        _isShiftOpen = false;
                        _dailySequence = _computeNextDailySequence();
                        _shiftName = '';
                        _shiftRef = '';
                        _shiftStartTime = null;
                        _cashSales = 0.0;
                        _qrSales = 0.0;
                        _cardSales = 0.0;
                        _pettyCashEntries = [];
                        _hasUserEditedCounted = false;
                        _countedCashCtrl.text = '0.00';
                      });
                      await _persistShift();

                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        showGlassToast(
                          context,
                          'cash_drawer.shift_closed_toast'.tr(args: [activeName, activeRef]),
                        );
                      }
                    },
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedLockPassword, color: Colors.black, size: 18),
                    label: const Text('Tutup Syif & Kunci Laci', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildZRow(
    String label,
    String value, {
    bool isBold = false,
    Color? color,
    double fontSize = 13,
    bool isDark = true,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: fontSize,
                fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: color ?? NgamSurfaceTokens.textPrimary(isDark),
                fontSize: fontSize,
                fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openDailyReportExport() {
    final storeName = _businessName.trim().isNotEmpty ? _businessName.trim() : 'Kedai Kami';
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
    final dateStr = DateFormat('dd MMMM yyyy').format(DateTime.now());

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
        final greenReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
        return FutureBuilder<List<OrderModel>>(
          future: OrdersService().fetchOrders(),
          builder: (context, snapshot) {
            final orders = snapshot.data ?? [];
            final today = DateTime.now();
            final todayOrders = orders.where((o) =>
                o.createdAt.year == today.year &&
                o.createdAt.month == today.month &&
                o.createdAt.day == today.day).toList();

            final totalRev = todayOrders
                .where((o) => o.status != 'cancelled')
                .fold<double>(0.0, (sum, o) => sum + o.total);
            final completedCount = todayOrders.where((o) => o.status == 'completed').length;
            final pendingCount = todayOrders.where((o) => o.status == 'pending').length;

            return Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9C80E).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedDownload04,
                          color: amberReadable,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ringkasan Jualan Harian (Z-Reading)',
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '$storeName • $dateStr',
                              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subCardBg(isDark),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Jumlah Jualan Hari Ini', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
                            Text(fmt.format(totalRev), style: TextStyle(color: greenReadable, fontSize: 18, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        Divider(height: 20, color: NgamSurfaceTokens.divider(isDark)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Jumlah Pesanan', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
                            Text('${todayOrders.length} Pesanan', style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14, fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Selesai / Menunggu', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12)),
                            Text('$completedCount Selesai • $pendingCount Menunggu', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NgamSurfaceTokens.textPrimary(isDark),
                            side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedShare08, size: 18),
                          label: Text('dashboard.copy_summary'.tr()),
                          onPressed: () {
                            final reportText = '''
RINGKASAN JUALAN (Z-REPORT)
Kedai: $storeName
Tarikh: $dateStr
Jumlah Jualan: ${fmt.format(totalRev)}
Jumlah Pesanan: ${todayOrders.length}
Selesai: $completedCount
Menunggu: $pendingCount
— Dijana oleh Ngam Business
''';
                            Clipboard.setData(ClipboardData(text: reportText));
                            Navigator.pop(ctx);
                            showGlassToast(context, 'dashboard.summary_copied'.tr());
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedDownload01, size: 18),
                          label: Text('dashboard.export_csv'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: () async {
                            String sanitizeCsv(dynamic value) {
                              if (value == null) return '';
                              var s = value.toString();
                              if (s.startsWith('=') || s.startsWith('+') || s.startsWith('-') || s.startsWith('@') || s.startsWith('\t') || s.startsWith('\r')) {
                                s = "'$s";
                              }
                              if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
                                s = '"${s.replaceAll('"', '""')}"';
                              }
                              return s;
                            }

                            final buffer = StringBuffer();
                            buffer.writeln('ID_Pesanan,Tarikh,Pelanggan,Jumlah_RM,Status,Sumber');
                            for (final o in todayOrders) {
                              buffer.writeln('${sanitizeCsv(o.id)},${sanitizeCsv(o.createdAt.toIso8601String())},${sanitizeCsv(o.customerName ?? "Pelanggan")},${o.total.toStringAsFixed(2)},${sanitizeCsv(o.status)},${sanitizeCsv(o.source)}');
                            }
                            final safeDate = DateFormat('yyyy-MM-dd').format(today);
                            await saveAndDownloadCsv(
                              csvContent: buffer.toString(),
                              fileName: 'Z_Report_$safeDate.csv',
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              showGlassToast(context, 'dashboard.csv_downloaded'.tr());
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBalanced = _cashDiscrepancy.abs() < 0.005;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'cash_drawer.title'.tr(),
      subtitle: 'cash_drawer.subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedDownload04,
          tooltip: 'dashboard.export_daily_z'.tr(),
          onTap: _openDailyReportExport,
        ),
        if (_isShiftOpen)
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedMoneyAdd02,
            tooltip: 'Rekod Wang Runcit',
            onTap: _openAddPettyCashDialog,
          ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          if (_selectedTab == 0) {
            await _loadLiveShiftSales();
          } else {
            await _loadShiftHistory();
          }
        },
        color: emeraldReadable,
        backgroundColor: NgamSurfaceTokens.cardBg(isDark),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 68, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Frosted Pill Tab Switcher (Syif Semasa | Sejarah)
              GlassPillTabBar(
                frosted: true,
                selectedIndex: _selectedTab,
                onTap: (idx) => setState(() => _selectedTab = idx),
                items: [
                  GlassPillTabItem(
                    label: 'cash_drawer.tab_current'.tr(),
                    icon: HugeIcons.strokeRoundedStore01,
                  ),
                  GlassPillTabItem(
                    label: 'cash_drawer.tab_history'.tr(),
                    icon: HugeIcons.strokeRoundedClock01,
                    badgeCount: _shiftHistory.length,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (_selectedTab == 1) ...[
                _buildHistoryTab(isDark),
              ] else ...[
                // Shift Status Card (Open vs Closed)
                _buildShiftStatusCard(isDark),
                const SizedBox(height: 12),

                if (!_isShiftOpen) ...[
                  _buildClosedShiftPlaceholder(isDark),
                ] else ...[
                // Revenue Metrics 2x2 Grid (Compact)
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricTile(
                        isDark: isDark,
                        label: 'Tunai Dalam Laci',
                        value: 'RM ${_expectedCashInDrawer.toStringAsFixed(2)}',
                        color: const Color(0xFF44CF6C),
                        icon: HugeIcons.strokeRoundedMoney01,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMetricTile(
                        isDark: isDark,
                        label: 'DuitNow / E-Wallet',
                        value: 'RM ${_qrSales.toStringAsFixed(2)}',
                        color: const Color(0xFF42A5F5),
                        icon: HugeIcons.strokeRoundedQrCode,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricTile(
                        isDark: isDark,
                        label: 'Terminal Kad',
                        value: 'RM ${_cardSales.toStringAsFixed(2)}',
                        color: const Color(0xFFAB47BC),
                        icon: HugeIcons.strokeRoundedCreditCard,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMetricTile(
                        isDark: isDark,
                        label: 'Jumlah Jualan Syif',
                        value: 'RM ${_totalShiftRevenue.toStringAsFixed(2)}',
                        color: const Color(0xFFF9C80E),
                        icon: HugeIcons.strokeRoundedCoins01,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Drawer Reconciliation Section (overflow-safe layout)
                Text(
                  'Kiraan Tunai & Penyesuaian Laci',
                  style: TextStyle(color: primaryText, fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSummaryLine('Baki Awal Float', 'RM ${_openingFloat.toStringAsFixed(2)}', muted: true, isDark: isDark),
                      const SizedBox(height: 6),
                      _buildSummaryLine('Jualan Tunai Syif', 'RM ${_cashSales.toStringAsFixed(2)}', muted: true, isDark: isDark),
                      const SizedBox(height: 6),
                      _buildSummaryLine('Jangkaan Tunai Laci', 'RM ${_expectedCashInDrawer.toStringAsFixed(2)}', isBold: true, isDark: isDark),
                      const SizedBox(height: 14),
                      Text(
                        'Kiraan Tunai Fizikal Sebenar:',
                        style: TextStyle(color: secondaryText, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _countedCashCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: primaryText, fontWeight: FontWeight.bold, fontSize: 16),
                              onChanged: (_) => setState(() => _hasUserEditedCounted = true),
                              decoration: InputDecoration(
                                prefixText: 'RM ',
                                prefixStyle: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold, fontSize: 15),
                                filled: true,
                                fillColor: NgamSurfaceTokens.subCardBg(isDark),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFF42A5F5)),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          InkWell(
                            onTap: _openDenominationCounter,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              height: 48,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: emeraldReadable.withValues(alpha: isDark ? 0.16 : 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: emeraldReadable.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  HugeIcon(icon: HugeIcons.strokeRoundedCoinsSwap, color: emeraldReadable, size: 18),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Kira',
                                    style: TextStyle(color: emeraldReadable, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 24, color: NgamSurfaceTokens.divider(isDark)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text('Selisih Audit', style: TextStyle(color: secondaryText, fontSize: 13.5), overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: isBalanced
                                    ? emeraldReadable.withValues(alpha: isDark ? 0.18 : 0.12)
                                    : (_cashDiscrepancy > 0 ? const Color(0xFF42A5F5).withValues(alpha: 0.15) : Colors.redAccent.withValues(alpha: 0.15)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isBalanced
                                      ? 'RM 0.00 Tepat'
                                      : '${_cashDiscrepancy > 0 ? "+" : "-"}RM ${_cashDiscrepancy.abs().toStringAsFixed(2)} (${_cashDiscrepancy > 0 ? "Lebihan" : "Kurangan"})',
                                  style: TextStyle(
                                    color: isBalanced
                                        ? emeraldReadable
                                        : (_cashDiscrepancy > 0 ? const Color(0xFF2563EB) : Colors.redAccent),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Petty Cash Entries Ledger
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Log Wang Runcit (Petty Cash)',
                        style: TextStyle(color: primaryText, fontSize: 15.5, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openAddPettyCashDialog,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 15, color: Color(0xFF42A5F5)),
                      label: const Text('Tambah', style: TextStyle(color: Color(0xFF42A5F5), fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_pettyCashEntries.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                    decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
                    child: Column(
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedMoneyBag02, color: mutedText, size: 28),
                        const SizedBox(height: 8),
                        Text(
                          'Tiada rekod wang runcit untuk syif ini.',
                          style: TextStyle(color: secondaryText, fontSize: 12.5),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  ..._pettyCashEntries.map((e) {
                    final isOut = e['type'] == 'out';
                    final amount = (e['amount'] as num?)?.toDouble() ?? 0.0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isOut ? Colors.redAccent.withValues(alpha: 0.14) : emeraldReadable.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: HugeIcon(
                              icon: isOut ? HugeIcons.strokeRoundedMoneySend02 : HugeIcons.strokeRoundedMoneyAdd02,
                              color: isOut ? Colors.redAccent : emeraldReadable,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (e['reason'] ?? '').toString(),
                                  style: TextStyle(color: primaryText, fontWeight: FontWeight.bold, fontSize: 13),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${e['time'] ?? ''} • ${e['author'] ?? _cashierName}',
                                  style: TextStyle(color: secondaryText, fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${isOut ? "-" : "+"}RM ${amount.toStringAsFixed(2)}',
                                style: TextStyle(
                                  color: isOut ? Colors.redAccent : emeraldReadable,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              GestureDetector(
                                onTap: () => _deletePettyCashEntry((e['id'] ?? '').toString()),
                                child: Text(
                                  'Padam',
                                  style: TextStyle(color: mutedText, fontSize: 10.5),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 28),

                // End Shift & Z-Report Button
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _showZReportDialog,
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedLockPassword, color: Colors.white, size: 19),
                    label: const Text('Tutup Syif & Lihat Z-Report', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // SHIFT HISTORY TAB — Complete Shift Cards, Date Filters & Full Z-Report Sheet
  // ===========================================================================

  List<Map<String, dynamic>> get _filteredHistory {
    if (_historyFilter == 'all') return _shiftHistory;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return _shiftHistory.where((item) {
      final dt = DateTime.tryParse((item['closed_at'] ?? item['opened_at'] ?? '').toString());
      if (dt == null) return false;
      if (_historyFilter == 'today') {
        return !dt.isBefore(todayStart);
      }
      if (_historyFilter == '7d') {
        return dt.isAfter(now.subtract(const Duration(days: 7)));
      }
      if (_historyFilter == '30d') {
        return dt.isAfter(now.subtract(const Duration(days: 30)));
      }
      return true;
    }).toList();
  }

  Widget _buildHistoryTab(bool isDark) {
    final items = _filteredHistory;
    final totalRevenue = items.fold<double>(
      0.0,
      (sum, e) => sum + ((e['total_revenue'] as num?)?.toDouble() ?? 0.0),
    );
    final balancedCount = items.where((e) {
      final diff = (e['discrepancy'] as num?)?.toDouble() ?? 0.0;
      return diff.abs() < 0.005;
    }).length;

    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);
    final greenReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);

    final filters = [
      ('all', 'cash_drawer.filter_all'.tr()),
      ('today', 'cash_drawer.filter_today'.tr()),
      ('7d', 'cash_drawer.filter_7d'.tr()),
      ('30d', 'cash_drawer.filter_30d'.tr()),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Filter chips strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filters.map((f) {
              final active = _historyFilter == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _historyFilter = f.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active
                          ? emeraldReadable.withValues(alpha: isDark ? 0.2 : 0.12)
                          : NgamSurfaceTokens.cardBg(isDark),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: active ? emeraldReadable : NgamSurfaceTokens.borderStrong(isDark),
                      ),
                    ),
                    child: Text(
                      f.$2,
                      style: TextStyle(
                        color: active ? emeraldReadable : secondaryText,
                        fontSize: 12,
                        fontWeight: active ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),

        // Compact 3-Metric Summary Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'cash_drawer.summary_shifts'.tr(),
                      style: TextStyle(color: secondaryText, fontSize: 11),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${items.length}',
                      style: TextStyle(color: primaryText, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 28, color: NgamSurfaceTokens.divider(isDark)),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'cash_drawer.summary_total_sales'.tr(),
                        style: TextStyle(color: secondaryText, fontSize: 11),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'RM ${totalRevenue.toStringAsFixed(2)}',
                          style: TextStyle(color: greenReadable, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(width: 1, height: 28, color: NgamSurfaceTokens.divider(isDark)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'cash_drawer.summary_balanced'.tr(),
                        style: TextStyle(color: secondaryText, fontSize: 11),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        items.isEmpty ? '0' : '$balancedCount/${items.length}',
                        style: TextStyle(color: emeraldReadable, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (_isLoadingHistory && items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: emeraldReadable),
            ),
          )
        else if (items.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 22),
            decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(isDark),
                    shape: BoxShape.circle,
                  ),
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedClock01,
                    color: NgamSurfaceTokens.textMuted(isDark),
                    size: 28,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'cash_drawer.history_empty_title'.tr(),
                  style: TextStyle(color: primaryText, fontSize: 15.5, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'cash_drawer.history_empty_desc'.tr(),
                  style: TextStyle(color: secondaryText, fontSize: 12.5, height: 1.4),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          ...items.map((shift) => _buildShiftHistoryCard(shift, isDark)),
      ],
    );
  }

  Widget _buildShiftHistoryCard(Map<String, dynamic> shift, bool isDark) {
    final sName = (shift['shift_name'] ?? 'Syif Harian').toString();
    final sRef = (shift['shift_ref'] ?? '').toString();
    final cashier = (shift['cashier_name'] ?? _cashierName).toString();
    final openingFloat = (shift['opening_float'] as num?)?.toDouble() ?? 0.0;
    final cashSales = (shift['cash_sales'] as num?)?.toDouble() ?? 0.0;
    final qrSales = (shift['qr_sales'] as num?)?.toDouble() ?? 0.0;
    final cardSales = (shift['card_sales'] as num?)?.toDouble() ?? 0.0;
    final totalRev = (shift['total_revenue'] as num?)?.toDouble() ?? (cashSales + qrSales + cardSales);
    final pettyIn = (shift['petty_cash_in'] as num?)?.toDouble() ?? 0.0;
    final pettyOut = (shift['petty_cash_out'] as num?)?.toDouble() ?? 0.0;
    final expectedCash = (shift['expected_cash'] as num?)?.toDouble() ?? 0.0;
    final countedCash = (shift['counted_cash'] as num?)?.toDouble() ?? 0.0;
    final discrepancy = (shift['discrepancy'] as num?)?.toDouble() ?? 0.0;

    final openDt = DateTime.tryParse((shift['opened_at'] ?? '').toString());
    final closeDt = DateTime.tryParse((shift['closed_at'] ?? '').toString());

    String dateTimeRange = '-';
    if (openDt != null && closeDt != null) {
      final sameDay = openDt.year == closeDt.year &&
          openDt.month == closeDt.month &&
          openDt.day == closeDt.day;
      if (sameDay) {
        dateTimeRange =
            '${DateFormat('dd MMM yyyy').format(openDt)} • ${DateFormat('hh:mm a').format(openDt)} – ${DateFormat('hh:mm a').format(closeDt)}';
      } else {
        dateTimeRange =
            '${DateFormat('dd MMM, hh:mm a').format(openDt)} – ${DateFormat('dd MMM, hh:mm a').format(closeDt)}';
      }
    } else if (openDt != null) {
      dateTimeRange = DateFormat('dd MMM yyyy • hh:mm a').format(openDt);
    }

    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    final greenReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final isBalanced = discrepancy.abs() < 0.005;
    final statusColor = NgamSurfaceTokens.readableAccent(
      isBalanced
          ? const Color(0xFF10B981)
          : (discrepancy > 0 ? const Color(0xFF42A5F5) : Colors.redAccent),
      isDark,
    );
    final statusLabel = isBalanced
        ? 'cash_drawer.status_exact'.tr()
        : '${discrepancy > 0 ? "+" : "-"}RM ${discrepancy.abs().toStringAsFixed(2)}';

    return GestureDetector(
      onTap: () => _showHistoryShiftDetailSheet(shift),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Shift Name + Ref Badge + Variance Pill
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          sName,
                          style: TextStyle(color: primaryText, fontWeight: FontWeight.bold, fontSize: 15),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (sRef.isNotEmpty) ...[
                        const SizedBox(width: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.subCardBg(isDark),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            sRef,
                            style: TextStyle(
                              color: secondaryText,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: isDark ? 0.16 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Row 2: Fixed Date/Time & Cashier
            Row(
              children: [
                HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, color: mutedText, size: 13),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '$dateTimeRange • $cashier',
                    style: TextStyle(color: secondaryText, fontSize: 11.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Row 3: 3-Column Financial Strip (Total Sales | Cash In/Out | Counted Cash)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'cash_drawer.label_total_sales'.tr(),
                          style: TextStyle(color: secondaryText, fontSize: 10.5),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'RM ${totalRev.toStringAsFixed(2)}',
                            style: TextStyle(color: greenReadable, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 30, color: NgamSurfaceTokens.divider(isDark)),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'cash_drawer.label_cash_flow'.tr(),
                            style: TextStyle(color: secondaryText, fontSize: 10.5),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+${(openingFloat + pettyIn).toStringAsFixed(0)} / -${pettyOut.toStringAsFixed(0)}',
                              style: TextStyle(color: primaryText, fontWeight: FontWeight.w600, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(width: 1, height: 30, color: NgamSurfaceTokens.divider(isDark)),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'cash_drawer.label_counted_cash'.tr(),
                            style: TextStyle(color: secondaryText, fontSize: 10.5),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'RM ${countedCash.toStringAsFixed(2)}',
                              style: TextStyle(color: primaryText, fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Row 4: Payment Channel Chips & Z-Report CTA
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _miniChannelChip('${'cash_drawer.label_cash'.tr()} RM ${cashSales.toStringAsFixed(0)}', greenReadable),
                      _miniChannelChip('${'cash_drawer.label_qr'.tr()} RM ${qrSales.toStringAsFixed(0)}', NgamSurfaceTokens.readableAccent(const Color(0xFF42A5F5), isDark)),
                      if (cardSales > 0)
                        _miniChannelChip('${'cash_drawer.label_card'.tr()} RM ${cardSales.toStringAsFixed(0)}', NgamSurfaceTokens.readableAccent(const Color(0xFFAB47BC), isDark)),
                      _miniChannelChip('${'cash_drawer.label_expected_cash'.tr()} RM ${expectedCash.toStringAsFixed(0)}', secondaryText),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: mutedText,
                  size: 16,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniChannelChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600),
      ),
    );
  }

  void _showHistoryShiftDetailSheet(Map<String, dynamic> shift) {
    final sName = (shift['shift_name'] ?? 'Syif Harian').toString();
    final sRef = (shift['shift_ref'] ?? '').toString();
    final cashier = (shift['cashier_name'] ?? _cashierName).toString();
    final openingFloat = (shift['opening_float'] as num?)?.toDouble() ?? 0.0;
    final cashSales = (shift['cash_sales'] as num?)?.toDouble() ?? 0.0;
    final qrSales = (shift['qr_sales'] as num?)?.toDouble() ?? 0.0;
    final cardSales = (shift['card_sales'] as num?)?.toDouble() ?? 0.0;
    final totalRev = (shift['total_revenue'] as num?)?.toDouble() ?? (cashSales + qrSales + cardSales);
    final pettyIn = (shift['petty_cash_in'] as num?)?.toDouble() ?? 0.0;
    final pettyOut = (shift['petty_cash_out'] as num?)?.toDouble() ?? 0.0;
    final expectedCash = (shift['expected_cash'] as num?)?.toDouble() ?? 0.0;
    final countedCash = (shift['counted_cash'] as num?)?.toDouble() ?? 0.0;
    final discrepancy = (shift['discrepancy'] as num?)?.toDouble() ?? 0.0;
    final isBalanced = discrepancy.abs() < 0.005;
    final rawPetty = shift['petty_cash_entries'];
    final List<Map<String, dynamic>> pettyList = rawPetty is List
        ? rawPetty.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : [];

    final openDt = DateTime.tryParse((shift['opened_at'] ?? '').toString());
    final closeDt = DateTime.tryParse((shift['closed_at'] ?? '').toString());
    final dateStr = openDt != null ? DateFormat('dd MMM yyyy').format(openDt) : '-';
    final timeRange = (openDt != null && closeDt != null)
        ? '${DateFormat('hh:mm a').format(openDt)} – ${DateFormat('hh:mm a').format(closeDt)}'
        : '-';

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText = NgamSurfaceTokens.textPrimary(isDark);
        final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
        final greenReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
        final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);
        final waReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF25D366), isDark);

        return Container(
          padding: EdgeInsets.fromLTRB(22, 20, 22, MediaQuery.of(ctx).viewPadding.bottom + 24),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                Center(
                  child: Column(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedInvoice02, color: greenReadable, size: 32),
                      const SizedBox(height: 8),
                      Text(
                        '$sName • $sRef',
                        style: TextStyle(color: primaryText, fontSize: 18, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$dateStr ($timeRange) • $cashier',
                        style: TextStyle(color: secondaryText, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  ),
                  child: Column(
                    children: [
                      _buildZRow('Baki Awal Float', 'RM ${openingFloat.toStringAsFixed(2)}', isDark: isDark),
                      _buildZRow('Jualan Tunai', 'RM ${cashSales.toStringAsFixed(2)}', isDark: isDark),
                      if (pettyIn > 0)
                        _buildZRow('Wang Runcit Masuk', '+ RM ${pettyIn.toStringAsFixed(2)}', color: emeraldReadable, isDark: isDark),
                      if (pettyOut > 0)
                        _buildZRow('Wang Runcit Keluar', '- RM ${pettyOut.toStringAsFixed(2)}', color: Colors.redAccent, isDark: isDark),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('Jangkaan Tunai Laci', 'RM ${expectedCash.toStringAsFixed(2)}', isBold: true, isDark: isDark),
                      _buildZRow('Kiraan Tunai Sebenar', 'RM ${countedCash.toStringAsFixed(2)}', isBold: true, isDark: isDark),
                      _buildZRow(
                        'Selisih Tunai',
                        isBalanced
                            ? 'cash_drawer.status_exact'.tr()
                            : '${discrepancy > 0 ? "+" : "-"}RM ${discrepancy.abs().toStringAsFixed(2)} (${discrepancy > 0 ? 'cash_drawer.status_surplus'.tr() : 'cash_drawer.status_shortage'.tr()})',
                        color: isBalanced ? emeraldReadable : (discrepancy > 0 ? const Color(0xFF42A5F5) : Colors.redAccent),
                        isBold: true,
                        isDark: isDark,
                      ),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('DuitNow / E-Wallet', 'RM ${qrSales.toStringAsFixed(2)}', isDark: isDark),
                      _buildZRow('Kad Kredit / Debit', 'RM ${cardSales.toStringAsFixed(2)}', isDark: isDark),
                      Divider(color: NgamSurfaceTokens.divider(isDark)),
                      _buildZRow('JUMLAH HASIL SYIF', 'RM ${totalRev.toStringAsFixed(2)}', color: greenReadable, isBold: true, fontSize: 14.5, isDark: isDark),
                    ],
                  ),
                ),

                if (pettyList.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    '${'cash_drawer.label_petty_cash'.tr()} (${pettyList.length})',
                    style: TextStyle(color: primaryText, fontSize: 13.5, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...pettyList.map((e) {
                    final isOut = e['type'] == 'out';
                    final amt = (e['amount'] as num?)?.toDouble() ?? 0.0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${e['reason'] ?? '-'} (${e['time'] ?? ''})',
                              style: TextStyle(color: secondaryText, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${isOut ? "-" : "+"}RM ${amt.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: isOut ? Colors.redAccent : emeraldReadable,
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],

                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryText,
                          side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        ),
                        onPressed: () => _downloadZReportReceipt(shift: shift),
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedPrinter, color: primaryText, size: 16),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('cash_drawer.download_report'.tr(), style: const TextStyle(fontSize: 12))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: waReadable,
                          side: BorderSide(color: waReadable),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        ),
                        onPressed: () => _shareZReportWhatsApp(shift: shift),
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedMessage01, color: waReadable, size: 16),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('cash_drawer.share_whatsapp'.tr(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildShiftStatusCard(bool isDark) {
    final rawAccent = _isShiftOpen ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    final accent = NgamSurfaceTokens.readableAccent(rawAccent, isDark);
    final activeTitle = _shiftName.isNotEmpty ? _shiftName : _suggestedShiftName();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            rawAccent.withValues(alpha: isDark ? 0.16 : 0.12),
            NgamSurfaceTokens.cardBg(isDark),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.2 : 0.14),
              shape: BoxShape.circle,
            ),
            child: HugeIcon(
              icon: _isShiftOpen ? HugeIcons.strokeRoundedStore01 : HugeIcons.strokeRoundedLockPassword,
              color: accent,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _isShiftOpen ? '$activeTitle • $_shiftRef' : 'cash_drawer.no_active_shift'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: rawAccent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _isShiftOpen ? 'cash_drawer.status_open'.tr() : 'cash_drawer.status_closed'.tr(),
                        style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _isShiftOpen
                      ? '$_cashierName • ${'cash_drawer.started_at'.tr(args: [_formattedShiftStart])}'
                      : 'cash_drawer.open_shift_hint'.tr(),
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (_isLoadingSales && _isShiftOpen)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: accent),
            ),
        ],
      ),
    );
  }

  Widget _buildClosedShiftPlaceholder(bool isDark) {
    final now = DateTime.now();
    final suggested = _suggestedShiftName();
    final todayLabel = DateFormat('EEE, dd MMM yyyy').format(now);
    final previewRef = _generateShiftRef(now, _computeNextDailySequence());
    final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: HugeIcon(icon: HugeIcons.strokeRoundedMoney03, color: emeraldReadable, size: 32),
          ),
          const SizedBox(height: 14),
          Text(
            'cash_drawer.ready_for_shift'.tr(args: [suggested]),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.subCardBg(isDark),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$todayLabel • $previewRef',
              style: TextStyle(color: emeraldReadable, fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'cash_drawer.ready_desc'.tr(args: [todayLabel]),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, height: 1.4),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _openStartShiftDialog,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: Colors.black, size: 18),
              label: Text(
                'cash_drawer.open_shift_btn'.tr(args: [suggested]),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryLine(String label, String value, {bool isBold = false, bool muted = false, bool isDark = true}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: muted ? NgamSurfaceTokens.textMuted(isDark) : NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13.5,
              fontWeight: isBold ? FontWeight.w600 : FontWeight.normal,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            color: muted ? NgamSurfaceTokens.textSecondary(isDark) : NgamSurfaceTokens.textPrimary(isDark),
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            fontSize: isBold ? 15 : 13.5,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricTile({
    required bool isDark,
    required String label,
    required String value,
    required Color color,
    required List<List<dynamic>> icon,
  }) {
    final readableColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(icon: icon, color: readableColor, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontWeight: FontWeight.bold,
                fontSize: 15.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
