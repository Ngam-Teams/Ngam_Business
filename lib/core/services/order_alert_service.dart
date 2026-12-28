import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../router/app_router.dart';
import '../theme/ngam_surface_tokens.dart';
import '../utils/ngam_ref.dart';
import '../../features/store/presentation/store_hub_page.dart';
import 'sound_service.dart';
import 'notification_bridge.dart';

// =============================================================================
// OrderAlertService
// Global real-time listener for incoming customer orders across Ngam Business.
// Plays audio ringtone alerts and displays an actionable modal popup.
// =============================================================================

class OrderAlertService {
  static final OrderAlertService instance = OrderAlertService._internal();

  OrderAlertService._internal();

  RealtimeChannel? _channel;
  StreamSubscription? _streamSub;
  String? _businessId;
  final Set<String> _knownOrderIds = {};
  bool _isPlayingSound = false;
  bool _isModalShowing = false;
  void Function(int index)? onSwitchTab;

  bool _isAwaitingOnlinePayment(Map<String, dynamic> order) {
    final source = (order['source'] ?? 'pos').toString().toLowerCase();
    final payMethod = (order['payment_method'] ?? 'cash').toString().toLowerCase();
    final payStatus = (order['payment_status'] ?? '').toString().toLowerCase();
    return source != 'pos' && payMethod != 'cash' && payStatus == 'pending';
  }

  /// Initializes the listener for incoming orders
  Future<void> initialize({
    required String businessId,
    void Function(int index)? onTabSwitch,
  }) async {
    if (_businessId == businessId && (_channel != null || _streamSub != null)) {
      return; // Already initialized for this business
    }

    _businessId = businessId;
    if (onTabSwitch != null) {
      onSwitchTab = onTabSwitch;
    }

    // 1. Seed existing order IDs to avoid alerting on app startup (kecuali pesanan yang masih menunggu bayaran online)
    try {
      final existing = await Supabase.instance.client
          .from('orders')
          .select('id, source, payment_method, payment_status, status')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(60);

      for (final item in existing) {
        if (item['id'] != null && !_isAwaitingOnlinePayment(item)) {
          _knownOrderIds.add(item['id'].toString());
        }
      }
    } catch (e) {
      debugPrint('[OrderAlertService] Error prefetching orders: $e');
    }

    // 2. Realtime Postgres Changes Subscription (INSERT + UPDATE apabila bayaran online selesai!)
    try {
      _channel?.unsubscribe();
      _channel = Supabase.instance.client
          .channel('public:orders:biz_$businessId')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'business_id',
              value: businessId,
            ),
            callback: (payload) {
              final newRecord = payload.newRecord;
              if (newRecord.isNotEmpty) {
                _onNewOrderReceived(newRecord);
              }
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'business_id',
              value: businessId,
            ),
            callback: (payload) {
              final updatedRecord = payload.newRecord;
              if (updatedRecord.isNotEmpty) {
                _onNewOrderReceived(updatedRecord);
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[OrderAlertService] Realtime channel subscription error: $e');
    }

    // 3. Fallback Stream listener using Supabase Stream
    _streamSub?.cancel();
    _streamSub = Supabase.instance.client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('business_id', businessId)
        .order('created_at', ascending: false)
        .listen(
      (rows) {
        for (final row in rows) {
          final id = row['id']?.toString();
          if (id != null && !_knownOrderIds.contains(id)) {
            _onNewOrderReceived(row);
          }
        }
      },
      onError: (err) {
        debugPrint('[OrderAlertService] Stream error: $err');
      },
    );
  }

  void _onNewOrderReceived(Map<String, dynamic> order) {
    final id = order['id']?.toString() ?? '';
    if (id.isEmpty) return;

    if (_knownOrderIds.contains(id)) return;

    final status = order['status']?.toString().toLowerCase();
    // Hanya beri alert untuk pesanan berstatus 'pending'
    if (status != 'pending') return;

    // JANGAN beri alert jika pelanggan masih di skrin gerbang pembayaran online & belum selesai bayar!
    if (_isAwaitingOnlinePayment(order)) return;

    _knownOrderIds.add(id);

    final String source = order['source']?.toString().toLowerCase() ?? 'pos';
    // PENTING: Hanya pesanan dari pelanggan luar (Ngam App: online, pre_order, table, delivery) yang mencetuskan alert.
    // Pesanan yang dibuat oleh cashier/juruwang di kaunter POS (source == 'pos') TIDAK BOLEH hantar alert/ringtone.
    final bool isFromCustomerApp = source != 'pos' &&
        (source == 'online' || source == 'pre_order' || source == 'table' || source == 'delivery');
    if (!isFromCustomerApp) return;

    // Dispatch Native Browser / OS Push Notification
    final rawNum = order['order_number']?.toString();
    final createdDt = DateTime.tryParse((order['created_at'] ?? '').toString());
    final orderNum = (rawNum != null && NgamRef.isValid(rawNum))
        ? rawNum.toUpperCase()
        : NgamRef.order(id, createdAt: createdDt);
    final total = (order['total'] as num?)?.toDouble() ?? 0.0;
    final customer = order['customer_name']?.toString() ?? 'Pelanggan';
    showWebNotification(
      title: 'Pesanan Baharu $orderNum',
      body: '$customer telah membuat pesanan RM ${total.toStringAsFixed(2)}.',
      tag: 'order_$id',
      url: '/orders',
    );

    // Start Ringtone Audio
    _playAlertSound();

    // Show Interactive Alert Dialog / Sheet
    _showIncomingOrderAlert(order);
  }

  Future<void> _playAlertSound() async {
    if (_isPlayingSound) return;
    _isPlayingSound = true;
    try {
      await SoundService.instance.playOrderChime();
    } catch (_) {}
    try {
      FlutterRingtonePlayer().play(
        android: AndroidSounds.ringtone,
        ios: IosSounds.electronic,
        looping: true,
        volume: 1.0,
        asAlarm: false,
      );
    } catch (e) {
      try {
        FlutterRingtonePlayer().playNotification();
      } catch (_) {}
    }
  }

  void stopAlertSound() {
    _isPlayingSound = false;
    SoundService.instance.stop();
    try {
      FlutterRingtonePlayer().stop();
    } catch (e) {
      debugPrint('[OrderAlertService] Error stopping ringtone: $e');
    }
  }

  void _showIncomingOrderAlert(Map<String, dynamic> order) {
    final navContext = rootNavigatorKey.currentContext;
    if (navContext == null) return;

    if (_isModalShowing) {
      // If another alert is already active, don't overlap modals
      return;
    }
    _isModalShowing = true;

    final String orderId = order['id']?.toString() ?? '';
    final String customerName = order['customer_name']?.toString() ?? 'Pelanggan Ngam';
    final double total = (order['total'] as num?)?.toDouble() ?? 0.0;
    final String source = order['source']?.toString().toLowerCase() ?? 'online';
    final bool isPreOrder = source == 'pre_order';
    final bool isTable = source == 'table';
    final String? rawNotes = order['notes']?.toString();

    // Parse structured shipping/courier tags out of raw notes so merchant sees clean info
    String? parsedCourier;
    String? parsedAddress;
    String? cleanNote;
    if (rawNotes != null && rawNotes.trim().isNotEmpty) {
      String working = rawNotes.trim();
      final kurierMatch = RegExp(r'\[Kurier:\s*([^|\]]+)').firstMatch(working);
      if (kurierMatch != null) {
        parsedCourier = kurierMatch.group(1)?.trim();
      }
      final courierBlockMatch =
          RegExp(r'\[Courier:\s*([^(\]]+?)(?:\s*\(Alamat:\s*([^)]+)\))?\]').firstMatch(working);
      if (courierBlockMatch != null) {
        parsedCourier ??= courierBlockMatch.group(1)?.trim();
        parsedAddress = courierBlockMatch.group(2)?.trim();
      }
      // Strip bracketed system metadata tags for clean customer note display
      final stripped = working
          .replaceAll(RegExp(r'\[[^\]]*\]'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (stripped.isNotEmpty) {
        cleanNote = stripped;
      }
    }

    final Color accentColor = isPreOrder
        ? const Color(0xFFA78BFA)
        : (isTable ? const Color(0xFF10B981) : const Color(0xFF10B981));

    final String badgeText = isPreOrder
        ? 'PESANAN AWAL (PRE-ORDER)'
        : (isTable ? 'PESANAN IMBAS MEJA' : 'PESANAN ONLINE BARU');

    final dynamic headerIcon = isPreOrder
        ? HugeIcons.strokeRoundedCalendar03
        : (isTable ? HugeIcons.strokeRoundedQrCode : HugeIcons.strokeRoundedShoppingBag02);

    showDialog(
      context: navContext,
      barrierDismissible: false, // Force interaction so order isn't ignored
      barrierColor: Colors.black.withValues(alpha: 0.58),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText = NgamSurfaceTokens.textPrimary(isDark);
        final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
        final mutedText = NgamSurfaceTokens.textMuted(isDark);
        final readableAccent = NgamSurfaceTokens.readableAccent(accentColor, isDark);
        final truckAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF38BDF8), isDark);

        return PopScope(
          canPop: true,
          onPopInvokedWithResult: (didPop, result) {
            stopAlertSound();
            _isModalShowing = false;
          },
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 400,
                  minWidth: 280,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E1E1E).withValues(alpha: 0.96)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.12)
                              : Colors.black.withValues(alpha: 0.08),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.16),
                            blurRadius: 36,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Glowing circular emblem (clean shopping bag / QR / calendar — no double bell)
                            Container(
                              width: 66,
                              height: 66,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: readableAccent.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: readableAccent.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: readableAccent.withValues(alpha: isDark ? 0.22 : 0.14),
                                    blurRadius: 20,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: HugeIcon(
                                  icon: headerIcon,
                                  color: readableAccent,
                                  size: 28,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Sleek live status pill (colored dot + clean text, no emoji)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: readableAccent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(
                                  color: readableAccent.withValues(alpha: 0.3),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: readableAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    badgeText,
                                    style: TextStyle(
                                      color: readableAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Total Amount
                            Text(
                              'RM ${total.toStringAsFixed(2)}',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 34,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 4),

                            // Customer Name
                            Text(
                              customerName,
                              style: TextStyle(
                                color: secondaryText,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),

                            // Clean parsed Delivery / Note card
                            if (parsedCourier != null ||
                                parsedAddress != null ||
                                cleanNote != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.04)
                                      : NgamSurfaceTokens.subCardBg(false),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: NgamSurfaceTokens.border(isDark),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (parsedCourier != null && parsedCourier.isNotEmpty)
                                      Row(
                                        children: [
                                          HugeIcon(
                                            icon: HugeIcons.strokeRoundedDeliveryTruck01,
                                            color: truckAccent,
                                            size: 15,
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              parsedCourier,
                                              style: TextStyle(
                                                color: primaryText,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (parsedAddress != null && parsedAddress.isNotEmpty) ...[
                                      if (parsedCourier != null) const SizedBox(height: 6),
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(top: 1),
                                            child: HugeIcon(
                                              icon: HugeIcons.strokeRoundedLocation01,
                                              color: secondaryText,
                                              size: 14,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              parsedAddress,
                                              style: TextStyle(
                                                color: secondaryText,
                                                fontSize: 12,
                                                height: 1.3,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    if (cleanNote != null && cleanNote.isNotEmpty) ...[
                                      if (parsedCourier != null || parsedAddress != null)
                                        const SizedBox(height: 6),
                                      Text(
                                        'Nota: $cleanNote',
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 20),

                            // Primary & Secondary Action Buttons
                            Row(
                              children: [
                                Expanded(
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () async {
                                        stopAlertSound();
                                        _isModalShowing = false;
                                        Navigator.of(ctx, rootNavigator: true).pop();

                                        try {
                                          await Supabase.instance.client
                                              .from('orders')
                                              .update({'status': 'preparing'})
                                              .eq('id', orderId);
                                        } catch (e) {
                                          debugPrint('[OrderAlertService] Error accepting order: $e');
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(14),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 13),
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [Color(0xFF10B981), Color(0xFF059669)],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          ),
                                          borderRadius: BorderRadius.circular(14),
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF10B981).withValues(alpha: 0.28),
                                              blurRadius: 12,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: const Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            HugeIcon(
                                              icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              'Terima',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () {
                                        stopAlertSound();
                                        _isModalShowing = false;
                                        Navigator.of(ctx, rootNavigator: true).pop();
                                        try {
                                          navContext.go('/store');
                                        } catch (_) {}
                                        switchToStoreMode(StoreHubMode.orders);
                                      },
                                      borderRadius: BorderRadius.circular(14),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 13),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? Colors.white.withValues(alpha: 0.08)
                                              : NgamSurfaceTokens.subCardBg(false),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: NgamSurfaceTokens.borderStrong(isDark),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            HugeIcon(
                                              icon: HugeIcons.strokeRoundedInvoice01,
                                              color: primaryText,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Buka Order',
                                              style: TextStyle(
                                                color: primaryText,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            TextButton(
                              onPressed: () {
                                stopAlertSound();
                                _isModalShowing = false;
                                Navigator.of(ctx, rootNavigator: true).pop();
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                'Senyapkan / Tutup',
                                style: TextStyle(
                                  color: mutedText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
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
      },
    ).then((_) {
      stopAlertSound();
      _isModalShowing = false;
    });
  }

  void dispose() {
    stopAlertSound();
    _channel?.unsubscribe();
    _channel = null;
    _streamSub?.cancel();
    _streamSub = null;
    _businessId = null;
    _knownOrderIds.clear();
  }
}
