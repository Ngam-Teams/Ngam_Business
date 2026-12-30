import 'dart:async';
import 'dart:math';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/utils/business_industry_helper.dart';
import '../../../widgets/glass_toast.dart';
import '../../orders/data/orders_service.dart';
import '../../settings/data/business_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';

// ============================================================
// KdsPage — Live Order Board & Preparation Display Screen
// ============================================================

enum KdsStage { incoming, cooking, ready, served }

class KdsPage extends StatefulWidget {
  final bool isEmbedded;
  const KdsPage({super.key, this.isEmbedded = false});

  @override
  State<KdsPage> createState() => _KdsPageState();
}

class _KdsPageState extends State<KdsPage> {
  String _filterType = 'All'; // All, Dine In, Takeaway
  bool _soundEnabled = true;
  bool _useDemoData = false;
  bool _isLoading = true;

  StreamSubscription? _orderSub;
  Timer? _elapsedTimer;
  List<Map<String, dynamic>> _liveTickets = [];
  final Map<String, List<Map<String, dynamic>>> _orderItemsCache = {};
  final Set<String> _knownOrderIds = {};
  final Set<String> _checkedItemKeys = {};
  final Map<String, KdsStage> _ticketStagesOverride = {};

  final OrdersService _ordersService = OrdersService();

  // Demo fallback tickets for preview & testing
  final List<Map<String, dynamic>> _demoTickets = [
    {
      'rawId': 'demo-1',
      'id': '#4031',
      'table': 'Table 04',
      'type': 'Dine In',
      'minutesAgo': 4,
      'stage': KdsStage.incoming,
      'server': 'Ahmad',
      'items': [
        {'name': '2x Nasi Lemak Rendang Daging', 'notes': 'Extra sambal asing', 'done': false},
        {'name': '1x Mee Goreng Mamak Special', 'notes': 'Tanpa taugeh', 'done': false},
        {'name': '2x Teh Tarik Kaw (Ais)', 'notes': 'Kurang manis', 'done': false},
      ],
    },
    {
      'rawId': 'demo-2',
      'id': '#4030',
      'table': 'Table 09',
      'type': 'Dine In',
      'minutesAgo': 12,
      'stage': KdsStage.cooking,
      'server': 'Farid',
      'items': [
        {'name': '1x Ayam Percik Kelantan Rice Set', 'notes': '', 'done': true},
        {'name': '1x Sup Tulang Merah Melaka', 'notes': 'Pedas level 3', 'done': false},
        {'name': '1x Sirap Bandung Cincau', 'notes': '', 'done': true},
      ],
    },
    {
      'rawId': 'demo-3',
      'id': '#4029',
      'table': 'Takeaway #12',
      'type': 'Takeaway',
      'minutesAgo': 22,
      'stage': KdsStage.cooking,
      'server': 'Counter',
      'items': [
        {'name': '3x Roti Canai Banjir Special', 'notes': 'Kuah dal & kari campur', 'done': false},
        {'name': '2x Kopi O Kaw Panas', 'notes': 'Pahit sikit', 'done': false},
      ],
    },
    {
      'rawId': 'demo-4',
      'id': '#4028',
      'table': 'Table 02',
      'type': 'Dine In',
      'minutesAgo': 18,
      'stage': KdsStage.ready,
      'server': 'Farid',
      'items': [
        {'name': '1x Laksa Nyonya Melaka', 'notes': '', 'done': true},
        {'name': '1x Cendol Durian D24', 'notes': 'Extra santan', 'done': true},
      ],
    },
  ];

  @override
  void initState() {
    super.initState();
    _initLiveKds();
    _elapsedTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {
        for (final t in _liveTickets) {
          final createdAt = t['createdAt'] as DateTime?;
          if (createdAt != null) {
            t['minutesAgo'] = DateTime.now().difference(createdAt).inMinutes;
          } else {
            t['minutesAgo'] = ((t['minutesAgo'] as int?) ?? 0) + 1;
          }
        }
        for (final t in _demoTickets) {
          t['minutesAgo'] = ((t['minutesAgo'] as int?) ?? 0) + 1;
        }
      });
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _orderSub?.cancel();
    super.dispose();
  }

  void _initLiveKds() async {
    final businessId = BusinessService.cachedProfile?['id'] ??
        (await BusinessService().getBusinessProfile())?['id'];

    if (businessId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    // 1. Initial snapshot fetch to avoid re-alerting on existing orders
    try {
      final initial = await Supabase.instance.client
          .from('orders')
          .select('id, source, payment_method, payment_status')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(50);
      for (final row in initial) {
        final src = (row['source'] ?? 'pos').toString().toLowerCase();
        final pm = (row['payment_method'] ?? 'cash').toString().toLowerCase();
        final ps = (row['payment_status'] ?? '').toString().toLowerCase();
        final awaitingOnline = src != 'pos' && pm != 'cash' && ps == 'pending';
        if (row['id'] != null && !awaitingOnline) {
          _knownOrderIds.add(row['id'].toString());
        }
      }
    } catch (_) {}

    // 2. Stream active orders from Supabase
    _orderSub?.cancel();
    _orderSub = Supabase.instance.client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('business_id', businessId)
        .order('created_at', ascending: true)
        .listen(
      (rows) async {
        await _processOrdersStream(rows);
      },
      onError: (err) {
        debugPrint('[KDS] Stream error: $err');
        if (mounted) {
          setState(() => _isLoading = false);
          Future.delayed(const Duration(seconds: 5), () {
            if (mounted) _initLiveKds();
          });
        }
      },
    );
  }

  Future<void> _processOrdersStream(List<Map<String, dynamic>> rows) async {
    final activeRows = rows.where((r) {
      final status = (r['status'] ?? '').toString().toLowerCase();
      final src = (r['source'] ?? 'pos').toString().toLowerCase();
      final pm = (r['payment_method'] ?? 'cash').toString().toLowerCase();
      final ps = (r['payment_status'] ?? '').toString().toLowerCase();
      // Jangan paparkan pesanan online yang masih belum selesai bayar di gerbang CHIP
      if (src != 'pos' && pm != 'cash' && ps == 'pending') {
        return false;
      }
      return status == 'pending' ||
          status == 'preparing' ||
          status == 'in_progress' ||
          status == 'cooking' ||
          status == 'ready';
    }).toList();

    // Check for newly arriving incoming orders to play chime alert
    for (final r in activeRows) {
      final id = r['id']?.toString() ?? '';
      final status = (r['status'] ?? '').toString().toLowerCase();
      if (status == 'pending' && !_knownOrderIds.contains(id)) {
        _knownOrderIds.add(id);
        if (_soundEnabled) {
          SoundService.instance.playOrderChime();
        }
      } else if (id.isNotEmpty) {
        _knownOrderIds.add(id);
      }
    }

    // Fetch order_items for active orders not yet cached
    final activeIds = activeRows.map((r) => r['id'].toString()).toList();
    final missingIds = activeIds.where((id) => !_orderItemsCache.containsKey(id)).toList();

    if (missingIds.isNotEmpty) {
      try {
        final itemsRes = await Supabase.instance.client
            .from('order_items')
            .select('order_id, product_name, quantity')
            .filter('order_id', 'in', missingIds);

        for (final item in itemsRes) {
          final oid = item['order_id'].toString();
          _orderItemsCache.putIfAbsent(oid, () => []).add(item);
        }
      } catch (e) {
        debugPrint('[KDS] Error fetching order_items: $e');
      }
    }

    // Transform database rows into UI tickets
    final List<Map<String, dynamic>> transformed = [];
    for (final r in activeRows) {
      final id = r['id'].toString();
      final shortId = id.substring(max(0, id.length - 4)).toUpperCase();
      final status = (r['status'] ?? 'pending').toString().toLowerCase();
      final source = (r['source'] ?? 'pos').toString().toLowerCase();
      final createdAt = DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now();
      final minutesAgo = DateTime.now().difference(createdAt).inMinutes;

      KdsStage stage = KdsStage.incoming;
      if (status == 'preparing' || status == 'in_progress' || status == 'cooking') {
        stage = KdsStage.cooking;
      } else if (status == 'ready') {
        stage = KdsStage.ready;
      }

      // Check if local operator stage override exists
      if (_ticketStagesOverride.containsKey(id)) {
        if (_ticketStagesOverride[id] == stage) {
          _ticketStagesOverride.remove(id);
        } else {
          stage = _ticketStagesOverride[id]!;
        }
      }

      final rawItems = _orderItemsCache[id] ?? [];
      final List<Map<String, dynamic>> itemsList = rawItems.isEmpty
          ? [
              {
                'name': (r['notes'] != null && r['notes'].toString().isNotEmpty)
                    ? r['notes'].toString()
                    : '1x Pesanan Am',
                'notes': '',
                'done': _checkedItemKeys.contains('${id}_0'),
              }
            ]
          : rawItems.asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              final qty = item['quantity'] ?? 1;
              final name = item['product_name'] ?? 'Item';
              final itemKey = '${id}_$idx';
              return {
                'key': itemKey,
                'name': '${qty}x $name',
                'notes': item['notes'] ?? '',
                'done': _checkedItemKeys.contains(itemKey),
              };
            }).toList();

      final String notesStr = (r['notes'] ?? '').toString();
      final bool isFnb = BusinessIndustryHelper.isFnbFromProfile();
      String tableLabel = 'Kaunter';
      String typeLabel = 'Dine In';

      final bool isTakeaway = source == 'takeaway' ||
          notesStr.toUpperCase().contains('TAKEAWAY') ||
          notesStr.toUpperCase().contains('PICKUP') ||
          notesStr.toUpperCase().contains('BUNGKUS') ||
          notesStr.toUpperCase().contains('AMBIL SENDIRI') ||
          notesStr.toUpperCase().contains('BAWA PULANG');
      final bool isDelivery = source == 'delivery' ||
          notesStr.toUpperCase().contains('DELIVERY') ||
          notesStr.toUpperCase().contains('HANTAR') ||
          notesStr.toUpperCase().contains('PENGHANTARAN');

      if (isDelivery) {
        typeLabel = 'Delivery';
        tableLabel = 'Hantar';
      } else if (isTakeaway) {
        typeLabel = 'Takeaway';
        tableLabel = isFnb ? 'Bungkus' : 'Ambil Sendiri';
      } else if (source == 'table' ||
          notesStr.toUpperCase().contains('DINE_IN') ||
          notesStr.toUpperCase().contains('IN_STORE') ||
          notesStr.toUpperCase().contains('DINE IN') ||
          notesStr.toUpperCase().contains('DINE-IN') ||
          notesStr.toUpperCase().contains('MAKAN SINI') ||
          notesStr.toUpperCase().contains('DI PREMIS')) {
        typeLabel = 'Dine In';
        final tableMatch = RegExp(
              r'(?:Meja|Kerusi|Kaunter|Stesen):\s*([A-Za-z0-9_-]+)',
              caseSensitive: false,
            ).firstMatch(notesStr) ??
            RegExp(r'Meja\s*#?([A-Za-z0-9_-]+)', caseSensitive: false).firstMatch(notesStr);
        final prefixWord = isFnb ? 'Meja' : 'Stesen';
        if (tableMatch != null && tableMatch.group(1) != '0') {
          tableLabel = '$prefixWord ${tableMatch.group(1)}';
        } else {
          tableLabel = isFnb ? 'Makan Sini' : 'Di Premis';
        }
      } else if (r['customer_name'] != null && r['customer_name'].toString().trim().isNotEmpty) {
        tableLabel = r['customer_name'].toString().trim();
      }

      String serverLabel = 'Kaunter';
      if (source == 'pos') {
        serverLabel = 'Kaunter';
      } else if (source == 'online') {
        serverLabel = 'Ngam App';
      } else if (source == 'table') {
        serverLabel = isFnb ? 'Imbas Meja (App)' : 'Imbas QR Premis';
      } else if (source == 'pre_order') {
        serverLabel = 'Pre-Order (App)';
      } else {
        serverLabel = 'Pesanan Online';
      }

      transformed.add({
        'rawId': id,
        'id': shortId,
        'table': tableLabel,
        'type': typeLabel,
        'createdAt': createdAt,
        'minutesAgo': minutesAgo,
        'stage': stage,
        'server': serverLabel,
        'items': itemsList,
        'notes': r['notes'] ?? '',
      });
    }

    if (mounted) {
      setState(() {
        _liveTickets = transformed;
        _isLoading = false;
      });
    }
  }

  Color _getTimerColor(int minutes) {
    if (minutes < 10) return const Color(0xFF10B981); // Green
    if (minutes < 20) return const Color(0xFFF59E0B); // Amber
    return const Color(0xFFEF4444); // Red
  }

  Future<void> _progressTicket(Map<String, dynamic> ticket) async {
    final stage = ticket['stage'] as KdsStage;
    final isDemo = _useDemoData || ticket['rawId'].toString().startsWith('demo-');
    final rawId = ticket['rawId']?.toString();
    final ticketId = ticket['id']?.toString() ?? '#';

    final prevStage = stage;
    // 1. Optimistic instant UI transition so kitchen button responds immediately
    setState(() {
      if (stage == KdsStage.incoming) {
        ticket['stage'] = KdsStage.cooking;
        if (rawId != null) _ticketStagesOverride[rawId] = KdsStage.cooking;
        showGlassToast(context, 'kds.toast_preparing'.tr(args: [ticketId]));
      } else if (stage == KdsStage.cooking) {
        ticket['stage'] = KdsStage.ready;
        if (rawId != null) _ticketStagesOverride[rawId] = KdsStage.ready;
        if (_soundEnabled) {
          SoundService.instance.playOrderChime();
        }
        showGlassToast(context, 'kds.toast_ready'.tr(args: [ticketId]));
      } else if (stage == KdsStage.ready) {
        ticket['stage'] = KdsStage.served;
        if (rawId != null) _ticketStagesOverride.remove(rawId);
        if (isDemo) {
          _demoTickets.remove(ticket);
        } else {
          _liveTickets.remove(ticket);
        }
        showGlassToast(context, 'kds.toast_completed'.tr(args: [ticketId]));
      }
    });

    if (isDemo || rawId == null) return;

    // 2. Persist order status change to Supabase
    String targetStatus = 'preparing';
    if (stage == KdsStage.cooking) {
      targetStatus = 'ready';
    } else if (stage == KdsStage.ready) {
      targetStatus = 'completed';
    }

    final success = await _ordersService.updateOrderStatus(rawId, targetStatus);
    if (!success && mounted) {
      setState(() {
        ticket['stage'] = prevStage;
        _ticketStagesOverride.remove(rawId);
        if (prevStage == KdsStage.ready && !_liveTickets.contains(ticket)) {
          _liveTickets.add(ticket);
        }
      });
      showGlassToast(context, 'kds.update_failed'.tr(), isError: true);
    }
  }

  String _filterDisplayLabel(String type) {
    final v = BusinessIndustryHelper.fromProfile();
    switch (type) {
      case 'Dine In':
        if (v == BusinessVertical.fnb) return 'pos.type_dine_in'.tr();
        if (v == BusinessVertical.retail) return 'pos.type_counter'.tr();
        return 'pos.type_in_store'.tr();
      case 'Takeaway':
        return v == BusinessVertical.fnb ? 'pos.type_takeaway'.tr() : 'pos.type_pickup'.tr();
      case 'Delivery':
        return 'pos.type_delivery'.tr();
      default:
        return 'common.all'.tr();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
    final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);
    final activeSource = _useDemoData ? _demoTickets : _liveTickets;

    final filteredTickets = activeSource.where((t) {
      if (_filterType == 'All') return true;
      return t['type'] == _filterType;
    }).toList();

    final incomingTickets = filteredTickets.where((t) => t['stage'] == KdsStage.incoming).toList();
    final cookingTickets = filteredTickets.where((t) => t['stage'] == KdsStage.cooking).toList();
    final readyTickets = filteredTickets.where((t) => t['stage'] == KdsStage.ready).toList();

    final Widget boardBody = _isLoading
        ? Center(
            child: CircularProgressIndicator(color: amberReadable),
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final isLandscape = constraints.maxWidth > constraints.maxHeight;
              final isMultiColumn = constraints.maxWidth >= 800 || isLandscape;

              if (activeSource.isEmpty) {
                return _buildEmptyState();
              }

              if (isMultiColumn) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildColumn('kds.col_new'.tr(), incomingTickets, const Color(0xFF42A5F5), KdsStage.incoming)),
                    VerticalDivider(width: 1, color: NgamSurfaceTokens.divider(isDark)),
                    Expanded(child: _buildColumn('kds.col_prep'.tr(), cookingTickets, const Color(0xFFF9C80E), KdsStage.cooking)),
                    VerticalDivider(width: 1, color: NgamSurfaceTokens.divider(isDark)),
                    Expanded(child: _buildColumn('kds.col_ready'.tr(), readyTickets, const Color(0xFF10B981), KdsStage.ready)),
                  ],
                );
              } else {
                return DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      Container(
                        height: 46,
                        margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subCardBg(isDark),
                          borderRadius: BorderRadius.circular(25),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: TabBar(
                          dividerColor: Colors.transparent,
                          indicatorSize: TabBarIndicatorSize.tab,
                          indicator: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.15) : NgamSurfaceTokens.cardBg(false),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.08),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          labelColor: NgamSurfaceTokens.textPrimary(isDark),
                          unselectedLabelColor: NgamSurfaceTokens.textMuted(isDark),
                          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          splashBorderRadius: BorderRadius.circular(20),
                          tabs: [
                            Tab(text: 'kds.tab_new'.tr(args: ['${incomingTickets.length}'])),
                            Tab(text: 'kds.tab_prep'.tr(args: ['${cookingTickets.length}'])),
                            Tab(text: 'kds.tab_ready'.tr(args: ['${readyTickets.length}'])),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildColumn('kds.col_new'.tr(), incomingTickets, const Color(0xFF42A5F5), KdsStage.incoming),
                            _buildColumn('kds.col_prep'.tr(), cookingTickets, const Color(0xFFF9C80E), KdsStage.cooking),
                            _buildColumn('kds.col_ready'.tr(), readyTickets, const Color(0xFF10B981), KdsStage.ready),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }
            },
          );

    if (widget.isEmbedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    const filters = ['All', 'Dine In', 'Takeaway', 'Delivery'];
                    final next = filters[(filters.indexOf(_filterType) + 1) % filters.length];
                    setState(() => _filterType = next);
                    showGlassToast(context, 'store_hub.kds_filter_prefix'.tr(args: [_filterDisplayLabel(next)]));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subtleFill(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedFilterHorizontal, color: amberReadable, size: 15),
                        const SizedBox(width: 6),
                        Text(
                          'store_hub.kds_filter_prefix'.tr(args: [_filterDisplayLabel(_filterType)]),
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    setState(() => _soundEnabled = !_soundEnabled);
                    if (_soundEnabled) {
                      SoundService.instance.playOrderChime();
                    }
                    showGlassToast(
                      context,
                      _soundEnabled ? 'store_hub.kds_sound_on'.tr() : 'store_hub.kds_sound_off'.tr(),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: _soundEnabled
                          ? const Color(0xFF10B981).withValues(alpha: 0.14)
                          : NgamSurfaceTokens.subtleFill(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _soundEnabled
                            ? const Color(0xFF10B981).withValues(alpha: 0.35)
                            : NgamSurfaceTokens.border(isDark),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(icon: _soundEnabled ? HugeIcons.strokeRoundedNotification03 : HugeIcons.strokeRoundedNotificationOff01,
                          color: _soundEnabled ? emeraldReadable : NgamSurfaceTokens.iconMuted(isDark),
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _soundEnabled ? 'store_hub.kds_sound_on'.tr() : 'store_hub.kds_sound_off'.tr(),
                          style: TextStyle(
                            color: _soundEnabled ? emeraldReadable : NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 84),
              child: boardBody,
            ),
          ),
        ],
      );
    }

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'kds.title'.tr(),
      subtitle: _useDemoData
          ? 'kds.subtitle_demo'.tr(args: ['${filteredTickets.length}'])
          : 'kds.subtitle_live'.tr(args: ['${filteredTickets.length}']),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedFilterHorizontal,
          tooltip: 'store_hub.kds_filter_prefix'.tr(args: [_filterDisplayLabel(_filterType)]),
          onTap: () {
            const filters = ['All', 'Dine In', 'Takeaway', 'Delivery'];
            final next = filters[(filters.indexOf(_filterType) + 1) % filters.length];
            setState(() => _filterType = next);
            showGlassToast(context, 'store_hub.kds_filter_prefix'.tr(args: [_filterDisplayLabel(next)]));
          },
        ),
        GlassNavPillItem(
          icon: _soundEnabled ? HugeIcons.strokeRoundedNotification03 : HugeIcons.strokeRoundedNotificationOff01,
          tooltip: _soundEnabled ? 'store_hub.kds_sound_on'.tr() : 'store_hub.kds_sound_off'.tr(),
          onTap: () {
            setState(() => _soundEnabled = !_soundEnabled);
            if (_soundEnabled) {
              SoundService.instance.playOrderChime();
            }
            showGlassToast(context, _soundEnabled ? 'store_hub.kds_sound_on'.tr() : 'store_hub.kds_sound_off'.tr());
          },
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.only(top: 68),
        child: boardBody,
      ),
    );
  }

  Widget _buildEmptyState() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFF9C80E).withValues(alpha: isDark ? 0.1 : 0.14),
                shape: BoxShape.circle,
                border: Border.all(
                  color: amberReadable.withValues(alpha: 0.28),
                  width: 2,
                ),
              ),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedTv01,
                color: amberReadable,
                size: 48,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'kds.empty_title'.tr(),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'kds.empty_subtitle'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF9C80E),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedPlay, size: 20),
                    label: Text('kds.load_demo'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      setState(() => _useDemoData = true);
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildColumn(String title, List<Map<String, dynamic>> tickets, Color headerColor, KdsStage stage) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readableHeader = NgamSurfaceTokens.readableAccent(headerColor, isDark);
    return Container(
      color: NgamSurfaceTokens.scaffoldBg(isDark),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Column Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: headerColor.withValues(alpha: isDark ? 0.15 : 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: readableHeader.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(color: readableHeader, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.5),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: headerColor, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    '${tickets.length}',
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Tickets List
          Expanded(
            child: tickets.isEmpty
                ? Center(
                    child: Text(
                      'kds.no_tickets_stage'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                    ),
                  )
                : ListView.builder(
                    itemCount: tickets.length,
                    itemBuilder: (ctx, idx) => _buildTicketCard(tickets[idx]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTicketCard(Map<String, dynamic> ticket) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
    final timerColor = _getTimerColor((ticket['minutesAgo'] as int?) ?? 0);
    final readableTimerColor = NgamSurfaceTokens.readableAccent(timerColor, isDark);
    final items = (ticket['items'] as List<dynamic>?) ?? [];
    final stage = ticket['stage'] as KdsStage;
    final rawId = ticket['rawId']?.toString();
    final ticketId = ticket['id']?.toString() ?? '#';
    final isTakeaway = ticket['type'] == 'Takeaway';
    final tableColor = isTakeaway
        ? const Color(0xFFEC4899)
        : (isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: timerColor.withValues(alpha: isDark ? 0.4 : 0.45), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: isDark ? timerColor.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.045),
            blurRadius: isDark ? 10 : 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Ticket Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.cardBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: NgamSurfaceTokens.divider(isDark))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      ticket['id'] as String,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: tableColor.withValues(alpha: isDark ? 0.2 : 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        ticket['table'] as String,
                        style: TextStyle(
                          color: tableColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),

                // Timer badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: timerColor.withValues(alpha: isDark ? 0.15 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: readableTimerColor),
                  ),
                  child: Row(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedTimer01, color: readableTimerColor, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        '${ticket['minutesAgo']}m',
                        style: TextStyle(color: readableTimerColor, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Items Checklist
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: items.map((item) {
                final isDone = item['done'] as bool? ?? false;
                final notes = item['notes'] as String? ?? '';
                final itemKey = item['key']?.toString();

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      item['done'] = !isDone;
                      if (itemKey != null) {
                        if (!isDone) {
                          _checkedItemKeys.add(itemKey);
                        } else {
                          _checkedItemKeys.remove(itemKey);
                        }
                      }
                    });
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        HugeIcon(icon: isDone ? HugeIcons.strokeRoundedCheckmarkSquare02 : HugeIcons.strokeRoundedSquare,
                          color: isDone ? const Color(0xFF10B981) : NgamSurfaceTokens.iconMuted(isDark),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['name'] as String,
                                style: TextStyle(
                                  color: isDone ? NgamSurfaceTokens.textMuted(isDark) : NgamSurfaceTokens.textPrimary(isDark),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  decoration: isDone ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              if (notes.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF9C80E).withValues(alpha: isDark ? 0.15 : 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    notes,
                                    style: TextStyle(color: amberReadable, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // Bottom Action Button
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 14, bottom: 14),
            child: stage == KdsStage.ready
                ? Row(
                    children: [
                      // Re-trigger TV Call Button
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: amberReadable,
                          side: BorderSide(color: amberReadable),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                        onPressed: () async {
                          if (rawId != null) {
                            await _ordersService.updateOrderStatus(rawId, 'ready');
                          }
                          if (_soundEnabled) {
                            SoundService.instance.playOrderChime();
                          }
                          if (mounted) {
                            showGlassToast(
                              context,
                              'kds.toast_tv_recalled'.tr(args: [ticketId]),
                              type: GlassToastType.success,
                              color: const Color(0xFFF9C80E),
                            );
                          }
                        },
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedMegaphone01, size: 18),
                        label: Text('kds.btn_call_tv'.tr(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                      const SizedBox(width: 8),
                      // Complete Order Button
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.black,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: () => _progressTicket(ticket),
                            child: Text(
                              'kds.btn_done'.tr(),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: stage == KdsStage.incoming
                            ? const Color(0xFF42A5F5)
                            : const Color(0xFFF9C80E),
                        foregroundColor: Colors.black,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _progressTicket(ticket),
                      child: Text(
                        stage == KdsStage.incoming
                            ? 'kds.btn_start_prep'.tr()
                            : 'kds.btn_mark_ready'.tr(),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
