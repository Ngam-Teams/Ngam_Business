import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/ngam_ref.dart';
import '../../orders/data/orders_service.dart';
import '../../settings/data/business_service.dart';
import '../models/analytics_models.dart';

class AnalyticsService {
  final SupabaseClient _client;
  final BusinessService _businessService;

  static String? _cachedBusinessId;
  static Map<String, dynamic>? _cachedOverviewStats;
  static Map<String, dynamic>? get cachedOverviewStats => _cachedOverviewStats;

  static Map<String, dynamic>? getCachedOverviewStatsForBusiness(
      String? businessId) {
    if (businessId != null &&
        businessId.isNotEmpty &&
        _cachedBusinessId != businessId) {
      return null;
    }
    return _cachedOverviewStats;
  }

  static final Map<AnalyticsPeriod, AnalyticsPeriodData> _cachedPeriodData = {};
  static AnalyticsPeriodData? getCachedPeriodData(
    AnalyticsPeriod period, {
    String? businessId,
  }) {
    if (businessId != null &&
        businessId.isNotEmpty &&
        _cachedBusinessId != businessId) {
      return null;
    }
    return _cachedPeriodData[period];
  }

  /// Increments whenever orders or bookings change in real time for the active business.
  static final ValueNotifier<int> liveUpdateNotifier = ValueNotifier<int>(0);

  static RealtimeChannel? _realtimeChannel;
  static String? _realtimeBusinessId;
  static Timer? _realtimeDebounce;

  static void _ensureCacheForBusiness(String businessId) {
    if (_cachedBusinessId != businessId) {
      _cachedBusinessId = businessId;
      _cachedOverviewStats = null;
      _cachedPeriodData.clear();
    }
  }

  static void invalidateCache() {
    _cachedOverviewStats = null;
    _cachedPeriodData.clear();
  }

  static void _scheduleRealtimeRefresh() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 350), () {
      invalidateCache();
      liveUpdateNotifier.value++;
    });
  }

  /// Ensures a single shared Realtime channel is listening to `orders` and `bookings`
  /// for [businessId], so Home & Analytics stay synced live without duplicate sockets.
  static void ensureRealtimeSync(String? businessId) {
    final bizId = businessId?.trim() ?? '';
    if (bizId.isEmpty) return;
    if (_realtimeBusinessId == bizId && _realtimeChannel != null) return;

    stopRealtimeSync();
    _realtimeBusinessId = bizId;
    try {
      final client = Supabase.instance.client;
      _realtimeChannel = client
          .channel('analytics_live_$bizId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'business_id',
              value: bizId,
            ),
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'bookings',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'business_id',
              value: bizId,
            ),
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[AnalyticsService] ensureRealtimeSync error: $e');
    }
  }

  static void stopRealtimeSync() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = null;
    final ch = _realtimeChannel;
    _realtimeChannel = null;
    _realtimeBusinessId = null;
    if (ch != null) {
      try {
        Supabase.instance.client.removeChannel(ch);
      } catch (_) {}
    }
  }

  static void reset() {
    stopRealtimeSync();
    _cachedBusinessId = null;
    _cachedOverviewStats = null;
    _cachedPeriodData.clear();
  }

  static const Map<String, dynamic> fallbackOverviewStats = {
    'todayRevenue': 0.0,
    'todayOrders': 0,
    'monthlyRevenue': 0.0,
    'productCount': 0,
    'avgOrderValue': 0.0,
    'pendingOrders': 0,
  };

  AnalyticsService({SupabaseClient? client, BusinessService? businessService})
      : _client = client ?? Supabase.instance.client,
        _businessService = businessService ??
            BusinessService(client: client ?? Supabase.instance.client);

  Future<Map<String, dynamic>?> _getBusinessProfileSafe() async {
    try {
      return await _businessService.getBusinessProfile().timeout(
            const Duration(seconds: 4),
            onTimeout: () => BusinessService.cachedProfile,
          );
    } catch (_) {
      return BusinessService.cachedProfile;
    }
  }

  Future<String?> _getBusinessId() async {
    final profile = await _getBusinessProfileSafe();
    return profile?['id']?.toString();
  }

  // ---------------------------------------------------------------------------
  // Shared row parsing & business-logic helpers (orders + bookings)
  // ---------------------------------------------------------------------------

  static bool _isOrderCancelledOrRefunded(Map<String, dynamic> row) {
    final st = (row['status'] ?? '').toString().toLowerCase().trim();
    final paySt = (row['payment_status'] ?? 'paid').toString().toLowerCase().trim();
    return st == 'cancelled' ||
        st == 'rejected' ||
        st == 'refunded' ||
        st == 'refund_pending' ||
        paySt == 'refunded' ||
        paySt == 'refund_pending';
  }

  static bool _isBookingReadyForMerchant(Map<String, dynamic> row) {
    final rawSt = (row['status'] ?? 'pending').toString().toLowerCase().trim();
    final meta = row['booking_metadata'] is Map
        ? Map<String, dynamic>.from(row['booking_metadata'] as Map)
        : const <String, dynamic>{};
    final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();
    // Hide abandoned unpaid checkout holds
    if (rawSt == 'holding' && paySt != 'paid') return false;
    return true;
  }

  static String _effectiveBookingStatus(Map<String, dynamic> row) {
    final rawSt = (row['status'] ?? 'pending').toString().toLowerCase().trim();
    final meta = row['booking_metadata'] is Map
        ? Map<String, dynamic>.from(row['booking_metadata'] as Map)
        : const <String, dynamic>{};
    final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();
    if (rawSt == 'holding' && paySt == 'paid') return 'pending';
    return rawSt;
  }

  static bool _isBookingCancelledOrRefunded(Map<String, dynamic> row) {
    final st = _effectiveBookingStatus(row);
    final meta = row['booking_metadata'] is Map
        ? Map<String, dynamic>.from(row['booking_metadata'] as Map)
        : const <String, dynamic>{};
    final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();
    return st == 'cancelled' ||
        st == 'rejected' ||
        st == 'no_show' ||
        st == 'refunded' ||
        st == 'refund_pending' ||
        paySt == 'refunded' ||
        paySt == 'refund_pending';
  }

  static double _parseNum(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is num) return raw.toDouble();
    final cleaned = raw.toString().replaceAll(RegExp(r'[^0-9.\-]'), '');
    return double.tryParse(cleaned) ?? 0.0;
  }

  static double _bookingTotalPrice(Map<String, dynamic> row) {
    final direct = _parseNum(row['total_price']);
    if (direct > 0) return direct;
    final meta = row['booking_metadata'] is Map
        ? row['booking_metadata'] as Map
        : const <String, dynamic>{};
    return _parseNum(meta['total_price'] ?? meta['amount'] ?? meta['price']);
  }

  static double _orderDiscountAmount(Map<String, dynamic> row) {
    double d = _parseNum(row['discount_amount']) +
        _parseNum(row['voucher_discount']) +
        _parseNum(row['manual_discount']);
    if (d > 0) return d;
    final notes = (row['notes'] ?? '').toString();
    if (notes.isNotEmpty) {
      final matches = RegExp(r'-RM\s*([0-9]+(?:\.[0-9]+)?)').allMatches(notes);
      for (final m in matches) {
        d += double.tryParse(m.group(1) ?? '') ?? 0.0;
      }
    }
    return d;
  }

  static double _bookingDiscountAmount(Map<String, dynamic> row) {
    final meta = row['booking_metadata'] is Map
        ? row['booking_metadata'] as Map
        : const <String, dynamic>{};
    return _parseNum(meta['discount_amount'] ?? meta['voucher_discount']);
  }

  static String _normalizePaymentKey(String rawMethod) {
    final m = rawMethod.toLowerCase().trim();
    if (m.isEmpty) return 'other';
    if (m.contains('cash') ||
        m.contains('tunai') ||
        m.contains('kaunter') ||
        m.contains('walk-in') ||
        m.contains('walk in') ||
        m.contains('counter') ||
        m == 'cod') {
      return 'cash';
    }
    if (m.contains('duitnow') ||
        m.contains('qr') ||
        m.contains('tng') ||
        m.contains('ewallet') ||
        m.contains('e-wallet') ||
        m.contains('grabpay') ||
        m.contains('boost') ||
        m.contains('shopee')) {
      return 'duitnow_qr';
    }
    if (m.contains('fpx') ||
        m.contains('obw') ||
        m.contains('bank') ||
        m.contains('transfer') ||
        m.contains('online') ||
        m.contains('chip')) {
      return 'fpx';
    }
    if (m.contains('card') ||
        m.contains('kad') ||
        m.contains('credit') ||
        m.contains('debit') ||
        m.contains('visa') ||
        m.contains('master') ||
        m.contains('terminal') ||
        m.contains('apple') ||
        m.contains('google')) {
      return 'card';
    }
    return 'other';
  }

  static String _normalizeOrderChannelKey(Map<String, dynamic> row) {
    final src = (row['source'] ?? 'pos').toString().toLowerCase().trim();
    final fulfill = (row['fulfillment_type'] ?? '').toString().toLowerCase().trim();
    if (src == 'pos' || src == 'counter' || src == 'walk_in') {
      return 'pos';
    }
    if (src.contains('qr') ||
        src.contains('table') ||
        src.contains('dine') ||
        fulfill == 'dine_in') {
      return 'qr';
    }
    if (fulfill == 'pickup' || fulfill == 'self_pickup' || fulfill == 'takeaway') {
      return 'pickup';
    }
    return 'online';
  }

  static String? _customerIdentityKey(Map<String, dynamic> row) {
    final cid = (row['customer_id'] ?? '').toString().trim();
    if (cid.isNotEmpty) return 'id:$cid';
    final phone = (row['customer_phone'] ?? '')
        .toString()
        .replaceAll(RegExp(r'[\s\-\+]'), '')
        .trim();
    if (phone.length >= 7) return 'ph:$phone';
    final name = (row['customer_name'] ?? '').toString().trim().toLowerCase();
    if (name.isEmpty ||
        name == 'walk-in' ||
        name == 'walk in' ||
        name == 'walk-in customer' ||
        name == 'pelanggan' ||
        name == 'pelanggan walk-in' ||
        name == 'guest' ||
        name == 'customer') {
      return null;
    }
    return 'nm:$name';
  }

  static double? _computeGrowthPercent(double current, double previous) {
    if (previous <= 0.0001) return null;
    return ((current - previous) / previous) * 100.0;
  }

  // ---------------------------------------------------------------------------
  // Backward-compatible Overview Stats (used by HomeDashboard)
  // Now accurately combines BOTH valid Orders AND valid Bookings!
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> fetchOverviewStats({bool forceRefresh = false}) async {
    try {
      final businessId = await _getBusinessId();
      if (businessId == null) {
        return _cachedOverviewStats ?? fallbackOverviewStats;
      }

      final today = DateTime.now();
      final startOfDay = DateTime(today.year, today.month, today.day);
      final startOfMonth = DateTime(today.year, today.month, 1);

      Future<List<dynamic>> fetchOrdersSafe(String cols, String sinceIso) async {
        try {
          return await _client
              .from('orders')
              .select('$cols, shipping_fee')
              .eq('business_id', businessId)
              .gte('created_at', sinceIso);
        } catch (_) {
          return await _client
              .from('orders')
              .select(cols)
              .eq('business_id', businessId)
              .gte('created_at', sinceIso);
        }
      }

      Future<List<dynamic>> fetchBookingsSafe(String sinceIso) async {
        try {
          return await _client
              .from('bookings')
              .select('id, service_name, customer_name, status, total_price, created_at, booking_metadata')
              .eq('business_id', businessId)
              .gte('created_at', sinceIso);
        } catch (_) {
          try {
            return await _client
                .from('bookings')
                .select('id, service_name, customer_name, status, created_at, booking_metadata')
                .eq('business_id', businessId)
                .gte('created_at', sinceIso);
          } catch (_) {
            return const [];
          }
        }
      }

      final responses = await Future.wait([
        fetchOrdersSafe(
          'total, created_at, status, payment_status, payment_method, source',
          startOfMonth.toIso8601String(),
        ),
        fetchBookingsSafe(startOfMonth.toIso8601String()),
        _client
            .from('business_products')
            .select('id')
            .eq('shop_id', businessId)
            .eq('is_active', true),
        _client
            .from('orders')
            .select('id, total, status, source, payment_status, payment_method, customer_name, created_at')
            .eq('business_id', businessId)
            .order('created_at', ascending: false)
            .limit(20),
        _client
            .from('bookings')
            .select('id, service_name, customer_name, status, created_at, booking_metadata')
            .eq('business_id', businessId)
            .order('created_at', ascending: false)
            .limit(8),
      ]).timeout(const Duration(seconds: 8));

      final monthlyOrders = (responses[0] as List?) ?? [];
      final monthlyBookings = (responses[1] as List?) ?? [];
      final products = (responses[2] as List?) ?? [];
      final recentOrders = (responses[3] as List?) ?? [];
      final recentBookings = (responses[4] as List?) ?? [];

      double todayRevenue = 0.0;
      double monthlyRevenue = 0.0;
      int pendingOrders = 0;
      int validTodayCount = 0;

      final List<double> hourlyRevSlots = List.filled(8, 0.0);
      final List<double> hourlyOrdSlots = List.filled(8, 0.0);
      final List<double> hourlyPendingSlots = List.filled(4, 0.0);

      for (final o in monthlyOrders) {
        final row = Map<String, dynamic>.from(o as Map);
        if (!OrdersService.isOrderReadyForMerchant(row)) continue;
        if (_isOrderCancelledOrRefunded(row)) continue;
        final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
        final orderTotal = _parseNum(row['total']);
        final shipFee = _parseNum(row['shipping_fee']);
        final net = (orderTotal - shipFee).clamp(0.0, double.infinity);
        monthlyRevenue += net;

        if (dt != null && !dt.isBefore(startOfDay)) {
          validTodayCount++;
          todayRevenue += net;
          final slot = ((dt.hour - 8) / 2).floor().clamp(0, 7);
          hourlyRevSlots[slot] += net;
          hourlyOrdSlots[slot] += 1.0;

          final st = (row['status'] ?? '').toString().toLowerCase();
          if (st == 'pending') {
            pendingOrders++;
            final pSlot = (dt.hour / 6).floor().clamp(0, 3);
            hourlyPendingSlots[pSlot] += 1.0;
          }
        }
      }

      for (final b in monthlyBookings) {
        final row = Map<String, dynamic>.from(b as Map);
        if (!_isBookingReadyForMerchant(row)) continue;
        if (_isBookingCancelledOrRefunded(row)) continue;
        final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
        final amt = _bookingTotalPrice(row).clamp(0.0, double.infinity);
        monthlyRevenue += amt;

        if (dt != null && !dt.isBefore(startOfDay)) {
          validTodayCount++;
          todayRevenue += amt;
          final slot = ((dt.hour - 8) / 2).floor().clamp(0, 7);
          hourlyRevSlots[slot] += amt;
          hourlyOrdSlots[slot] += 1.0;

          final st = _effectiveBookingStatus(row);
          if (st == 'pending') {
            pendingOrders++;
            final pSlot = (dt.hour / 6).floor().clamp(0, 3);
            hourlyPendingSlots[pSlot] += 1.0;
          }
        }
      }

      final List<Map<String, dynamic>> recentActivities = [];
      for (final ro in recentOrders) {
        final row = Map<String, dynamic>.from(ro as Map);
        if (!OrdersService.isOrderReadyForMerchant(row)) continue;
        final rawId = (row['id'] ?? '').toString();
        final createdDt = DateTime.tryParse((row['created_at'] ?? '').toString());
        final isPos = (row['source'] ?? '').toString().toLowerCase() == 'pos';
        final shortId = isPos
            ? NgamRef.pos(rawId, createdDt)
            : NgamRef.order(rawId, createdAt: createdDt);
        final amt = _parseNum(row['total']).toStringAsFixed(2);
        final st = (row['status'] ?? 'pending').toString().toLowerCase();
        recentActivities.add({
          'type': 'order',
          'status': st,
          'ref_code': shortId,
          'amount': amt,
          'created_at': (row['created_at'] ?? '').toString(),
        });
      }
      for (final rb in recentBookings) {
        final row = Map<String, dynamic>.from(rb as Map);
        if (!_isBookingReadyForMerchant(row)) continue;
        final st = _effectiveBookingStatus(row);
        final svc = (row['service_name'] ?? '').toString().trim();
        final cust = (row['customer_name'] ?? '').toString().trim();
        recentActivities.add({
          'type': 'booking',
          'status': st,
          'service_name': svc,
          'customer_name': cust,
          'created_at': (row['created_at'] ?? '').toString(),
        });
      }
      recentActivities.sort(
        (a, b) => (b['created_at'] as String).compareTo(a['created_at'] as String),
      );

      double cumRev = 0.0;
      final List<double> todayRevenueSparkline = [];
      double cumOrd = 0.0;
      final List<double> todayOrdersSparkline = [];
      for (int i = 0; i < 8; i++) {
        cumRev += hourlyRevSlots[i];
        todayRevenueSparkline.add(cumRev);
        cumOrd += hourlyOrdSlots[i];
        todayOrdersSparkline.add(cumOrd);
      }

      List<double> effectiveRevenueSparkline = todayRevenueSparkline;
      List<double> effectiveOrdersSparkline = todayOrdersSparkline;

      if (cumRev == 0.0 && (monthlyOrders.isNotEmpty || monthlyBookings.isNotEmpty)) {
        final List<double> last7DaysRev = List.filled(7, 0.0);
        final List<double> last7DaysOrd = List.filled(7, 0.0);
        final todayDate = DateTime(today.year, today.month, today.day);

        for (final mo in monthlyOrders) {
          final row = Map<String, dynamic>.from(mo as Map);
          if (!OrdersService.isOrderReadyForMerchant(row)) continue;
          if (_isOrderCancelledOrRefunded(row)) continue;
          final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
          if (dt != null) {
            final diff = todayDate.difference(DateTime(dt.year, dt.month, dt.day)).inDays;
            if (diff >= 0 && diff < 7) {
              final net = (_parseNum(row['total']) - _parseNum(row['shipping_fee']))
                  .clamp(0.0, double.infinity);
              last7DaysRev[6 - diff] += net;
              last7DaysOrd[6 - diff] += 1.0;
            }
          }
        }
        for (final mb in monthlyBookings) {
          final row = Map<String, dynamic>.from(mb as Map);
          if (!_isBookingReadyForMerchant(row)) continue;
          if (_isBookingCancelledOrRefunded(row)) continue;
          final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
          if (dt != null) {
            final diff = todayDate.difference(DateTime(dt.year, dt.month, dt.day)).inDays;
            if (diff >= 0 && diff < 7) {
              last7DaysRev[6 - diff] += _bookingTotalPrice(row).clamp(0.0, double.infinity);
              last7DaysOrd[6 - diff] += 1.0;
            }
          }
        }
        effectiveRevenueSparkline = last7DaysRev;
        effectiveOrdersSparkline = last7DaysOrd;
      }

      final int currentDay = today.day;
      final int samples = currentDay <= 8 ? math.max(2, currentDay) : 8;
      final double step = currentDay / (samples > 1 ? samples - 1 : 1);
      final List<double> monthlyRevenueSparkline = [];
      for (int i = 0; i < samples; i++) {
        final targetDay = (1 + i * step).round().clamp(1, currentDay);
        double sum = 0.0;
        for (final mo in monthlyOrders) {
          final row = Map<String, dynamic>.from(mo as Map);
          if (!OrdersService.isOrderReadyForMerchant(row)) continue;
          if (_isOrderCancelledOrRefunded(row)) continue;
          final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
          if (dt != null && dt.day <= targetDay) {
            sum += (_parseNum(row['total']) - _parseNum(row['shipping_fee']))
                .clamp(0.0, double.infinity);
          }
        }
        for (final mb in monthlyBookings) {
          final row = Map<String, dynamic>.from(mb as Map);
          if (!_isBookingReadyForMerchant(row)) continue;
          if (_isBookingCancelledOrRefunded(row)) continue;
          final dt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
          if (dt != null && dt.day <= targetDay) {
            sum += _bookingTotalPrice(row).clamp(0.0, double.infinity);
          }
        }
        monthlyRevenueSparkline.add(sum);
      }

      // Honest pending sparkline (zero flatline when 0 pending — never fake!)
      double cumPend = 0.0;
      final List<double> pendingOrdersSparkline = [];
      for (int i = 0; i < 4; i++) {
        cumPend += hourlyPendingSlots[i];
        pendingOrdersSparkline.add(cumPend);
      }

      final stats = {
        'todayRevenue': todayRevenue,
        'todayOrders': validTodayCount,
        'monthlyRevenue': monthlyRevenue,
        'productCount': products.length,
        'avgOrderValue': validTodayCount == 0 ? 0.0 : todayRevenue / validTodayCount,
        'pendingOrders': pendingOrders,
        'recentActivities': recentActivities.take(8).toList(),
        'todayRevenueSparkline': effectiveRevenueSparkline,
        'todayOrdersSparkline': effectiveOrdersSparkline,
        'monthlyRevenueSparkline': monthlyRevenueSparkline,
        'pendingOrdersSparkline': pendingOrdersSparkline,
      };

      if (_cachedBusinessId == null || _cachedBusinessId == businessId) {
        _cachedBusinessId = businessId;
        _cachedOverviewStats = stats;
      }
      return stats;
    } catch (e) {
      debugPrint('[AnalyticsService] fetchOverviewStats error: $e');
      return _cachedOverviewStats ?? fallbackOverviewStats;
    }
  }

  // ---------------------------------------------------------------------------
  // Comprehensive Real-Time Period Analytics (Orders + Bookings + Stock + CRM)
  // ---------------------------------------------------------------------------

  Future<AnalyticsPeriodData> fetchPeriodAnalytics(
    AnalyticsPeriod period, {
    bool forceRefresh = false,
  }) async {
    final activeBizId = BusinessService.cachedProfile?['id']?.toString();
    if (activeBizId != null && activeBizId.isNotEmpty) {
      _ensureCacheForBusiness(activeBizId);
    }
    if (!forceRefresh && _cachedPeriodData.containsKey(period)) {
      final cached = _cachedPeriodData[period]!;
      if (DateTime.now().difference(cached.fetchedAt).inSeconds < 25) {
        return cached;
      }
    }

    try {
      final profile = await _getBusinessProfileSafe();
      final businessId = profile?['id']?.toString();
      final businessName = (profile?['business_name'] ?? 'Ngam Business').toString();
      if (businessId == null || businessId.isEmpty) {
        return _cachedPeriodData[period] ??
            AnalyticsPeriodData.empty(period, businessName: businessName);
      }
      _ensureCacheForBusiness(businessId);

      final now = DateTime.now();
      final currentRange = period.currentRange(now);
      final previousRange = period.previousRange(now);
      final earliestIso = previousRange.start.toUtc().toIso8601String();
      final todayIsoDate =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      Future<List<Map<String, dynamic>>> safeList(Future<dynamic> future) async {
        try {
          final res = await future;
          if (res is List) {
            return res
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
          }
          return const [];
        } catch (e) {
          debugPrint('[AnalyticsService] non-fatal query fallback: $e');
          return const [];
        }
      }

      final responses = await Future.wait<List<Map<String, dynamic>>>([
        // 0: All orders covering previous + current period
        safeList(
          _client
              .from('orders')
              .select('*')
              .eq('business_id', businessId)
              .gte('created_at', earliestIso)
              .order('created_at', ascending: false),
        ),
        // 1: All bookings covering previous + current period
        safeList(
          _client
              .from('bookings')
              .select('*')
              .eq('business_id', businessId)
              .gte('created_at', earliestIso)
              .order('created_at', ascending: false),
        ),
        // 2: Upcoming bookings (booking_date >= today)
        safeList(
          _client
              .from('bookings')
              .select('id, status, total_price, booking_date, booking_metadata')
              .eq('business_id', businessId)
              .gte('booking_date', todayIsoDate),
        ),
        // 3: Catalogue products & inventory health
        safeList(
          _client
              .from('business_products')
              .select('*')
              .eq('shop_id', businessId),
        ),
        // 4: Reviews & ratings
        safeList(
          _client
              .from('reviews')
              .select('id, rating, merchant_reply, created_at')
              .eq('business_id', businessId)
              .limit(200),
        ),
        // 5: Vouchers & redemptions
        safeList(
          _client
              .from('vouchers')
              .select('id, is_active, times_used')
              .eq('business_id', businessId),
        ),
      ]).timeout(const Duration(seconds: 12));

      final allOrders = responses[0];
      final allBookings = responses[1];
      final upcomingBookingsRaw = responses[2];
      final productsRaw = responses[3];
      final reviewsRaw = responses[4];
      final vouchersRaw = responses[5];

      // -----------------------------------------------------------------------
      // 1. Catalogue, Stock Alerts & Product Cost Map
      // -----------------------------------------------------------------------
      int activeCatalogueCount = 0;
      int outOfStockCount = 0;
      int lowStockCount = 0;
      double totalInventoryValue = 0.0;
      final List<StockAlertItem> stockAlerts = [];
      final Map<String, double> productCostById = {};
      final Map<String, double> productCostByName = {};

      for (final p in productsRaw) {
        final isActive = p['is_active'] != false;
        if (!isActive) continue;
        activeCatalogueCount++;

        final id = (p['id'] ?? '').toString();
        final name = (p['name'] ?? '').toString().trim();
        final price = _parseNum(p['price']);
        final costPrice = p['cost_price'] != null ? _parseNum(p['cost_price']) : 0.0;
        if (costPrice > 0) {
          if (id.isNotEmpty) productCostById[id] = costPrice;
          if (name.isNotEmpty) productCostByName[name.toLowerCase()] = costPrice;
        }

        final itemType = (p['item_type'] ?? 'product').toString().toLowerCase();
        final trackInv = p['track_inventory'] == true;
        final stock = (p['stock'] as num?)?.toInt() ?? 0;
        final threshold = ((p['low_stock_threshold'] as num?)?.toInt() ?? 5).clamp(1, 999);

        if (itemType != 'service' && trackInv) {
          if (stock > 0 && price > 0) {
            totalInventoryValue += stock * (costPrice > 0 ? costPrice : price);
          }
          if (stock <= 0) {
            outOfStockCount++;
            stockAlerts.add(
              StockAlertItem(
                id: id,
                name: name.isEmpty ? 'Item' : name,
                stock: stock,
                threshold: threshold,
                price: price,
                unit: (p['unit'] ?? 'pcs').toString(),
                imageUrl: p['image_url']?.toString(),
              ),
            );
          } else if (stock <= threshold) {
            lowStockCount++;
            stockAlerts.add(
              StockAlertItem(
                id: id,
                name: name.isEmpty ? 'Item' : name,
                stock: stock,
                threshold: threshold,
                price: price,
                unit: (p['unit'] ?? 'pcs').toString(),
                imageUrl: p['image_url']?.toString(),
              ),
            );
          }
        }
      }
      stockAlerts.sort((a, b) => a.stock.compareTo(b.stock));

      // -----------------------------------------------------------------------
      // 2. Partition Orders & Bookings into Current vs Previous Window
      // -----------------------------------------------------------------------
      double ordersNetRevenue = 0.0;
      double bookingsRevenue = 0.0;
      double grossSales = 0.0;
      double shippingFeesTotal = 0.0;
      double discountsTotal = 0.0;
      double cancelledRefundedValue = 0.0;
      int cancelledRefundedCount = 0;

      double previousTotalRevenue = 0.0;
      int previousTotalTransactions = 0;

      int validOrdersCount = 0;
      int validBookingsCount = 0;
      int pendingOrdersCount = 0;
      int pendingBookingsCount = 0;
      int completedOrdersCount = 0;
      int completedBookingsCount = 0;
      int cancelledOrdersCount = 0;
      int cancelledBookingsCount = 0;
      int noShowBookingsCount = 0;

      double cashRevenue = 0.0;
      double onlineRevenue = 0.0;

      final List<String> validCurrentOrderIds = [];
      final Map<String, int> channelCounts = {};
      final Map<String, double> channelAmounts = {};
      final Map<String, int> payCounts = {};
      final Map<String, double> payAmounts = {};

      final List<int> hourlyCounts = List.filled(8, 0);
      final List<double> hourlyRevenues = List.filled(8, 0.0);
      final List<int> weekdayCounts = List.filled(7, 0);
      final List<double> weekdayRevenues = List.filled(7, 0.0);

      final Set<String> previousCustomers = {};
      final Map<String, _CustomerAccum> currentCustomers = {};
      final Map<String, _ItemAccum> serviceAccum = {};
      final List<AnalyticsTransactionItem> transactions = [];

      // Time-series bucket setup
      final _SeriesBuilder seriesBuilder = _SeriesBuilder.forPeriod(period, now);

      void recordChannel(String key, double amount) {
        channelCounts[key] = (channelCounts[key] ?? 0) + 1;
        channelAmounts[key] = (channelAmounts[key] ?? 0.0) + amount;
      }

      void recordPayment(String key, double amount, {bool incrementCount = true}) {
        if (incrementCount) {
          payCounts[key] = (payCounts[key] ?? 0) + 1;
        }
        payAmounts[key] = (payAmounts[key] ?? 0.0) + amount;
        if (key == 'cash') {
          cashRevenue += amount;
        } else {
          onlineRevenue += amount;
        }
      }

      void recordTraffic(DateTime localDt, double amount, {required bool isBooking}) {
        final hSlot = ((localDt.hour - 8) / 2).floor().clamp(0, 7);
        hourlyCounts[hSlot]++;
        hourlyRevenues[hSlot] += amount;

        final wdIdx = (localDt.weekday - 1).clamp(0, 6);
        weekdayCounts[wdIdx]++;
        weekdayRevenues[wdIdx] += amount;

        seriesBuilder.add(localDt, amount, isBooking: isBooking);
      }

      void recordCustomer(
        Map<String, dynamic> row,
        double amount, {
        required bool isCurrent,
      }) {
        final key = _customerIdentityKey(row);
        if (key == null) return;
        if (!isCurrent) {
          previousCustomers.add(key);
          return;
        }
        final name = (row['customer_name'] ?? '').toString().trim();
        final phone = (row['customer_phone'] ?? '').toString().trim();
        final acc = currentCustomers.putIfAbsent(
          key,
          () => _CustomerAccum(
            name: name.isNotEmpty ? name : (phone.isNotEmpty ? phone : 'Customer'),
            phone: phone.isNotEmpty ? phone : null,
          ),
        );
        acc.visits++;
        acc.totalSpent += amount;
        if (acc.name == 'Customer' && name.isNotEmpty) acc.name = name;
        if (acc.phone == null && phone.isNotEmpty) acc.phone = phone;
      }

      // ---- Process Orders ----
      for (final row in allOrders) {
        if (!OrdersService.isOrderReadyForMerchant(row)) continue;
        final createdAt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
        if (createdAt == null) continue;

        final inCurrent = !createdAt.isBefore(currentRange.start) &&
            createdAt.isBefore(currentRange.end);
        final inPrevious = !createdAt.isBefore(previousRange.start) &&
            createdAt.isBefore(previousRange.end);
        if (!inCurrent && !inPrevious) continue;

        final total = _parseNum(row['total']);
        final shipFee = _parseNum(row['shipping_fee']);
        final discount = _orderDiscountAmount(row);
        final net = (total - shipFee).clamp(0.0, double.infinity);
        final isCancelled = _isOrderCancelledOrRefunded(row);
        final st = (row['status'] ?? 'pending').toString().toLowerCase().trim();

        if (inPrevious) {
          if (!isCancelled) {
            previousTotalRevenue += net;
            previousTotalTransactions++;
            recordCustomer(row, net, isCurrent: false);
          }
          continue;
        }

        // Current period order
        final id = (row['id'] ?? '').toString();
        final isPos = (row['source'] ?? '').toString().toLowerCase() == 'pos';
        final refCode = isPos
            ? NgamRef.pos(id, createdAt)
            : NgamRef.order(id, createdAt: createdAt);
        final channelKey = _normalizeOrderChannelKey(row);
        final rawPayMethod = (row['payment_method'] ?? (isPos ? 'cash' : 'online')).toString();

        transactions.add(
          AnalyticsTransactionItem(
            id: id,
            refCode: refCode,
            isBooking: false,
            title: isPos ? 'POS' : refCode,
            customerName: (row['customer_name'] ?? '').toString().trim(),
            customerPhone: row['customer_phone']?.toString(),
            grossAmount: total,
            netAmount: net,
            shippingFee: shipFee,
            discountAmount: discount,
            status: st,
            paymentMethod: _normalizePaymentKey(rawPayMethod),
            channelKey: channelKey,
            createdAt: createdAt,
            isCancelledOrRefunded: isCancelled,
          ),
        );

        if (isCancelled) {
          cancelledOrdersCount++;
          cancelledRefundedCount++;
          cancelledRefundedValue += net;
          continue;
        }

        validOrdersCount++;
        if (id.isNotEmpty) validCurrentOrderIds.add(id);
        ordersNetRevenue += net;
        grossSales += total + discount;
        shippingFeesTotal += shipFee;
        discountsTotal += discount;

        if (st == 'completed' || st == 'delivered') {
          completedOrdersCount++;
        } else if (st == 'pending' || st == 'preparing' || st == 'confirmed' || st == 'ready') {
          pendingOrdersCount++;
        }

        recordChannel(channelKey, net);
        recordTraffic(createdAt, net, isBooking: false);
        recordCustomer(row, net, isCurrent: true);

        // Payment breakdown (supports POS split payments cleanly!)
        final splits = row['payment_splits'];
        if (splits is List && splits.isNotEmpty) {
          double remainingShip = shipFee;
          final Set<String> seenKeysInOrder = {};
          for (final s in splits) {
            if (s is Map) {
              final k = _normalizePaymentKey((s['method'] ?? '').toString());
              var amt = _parseNum(s['amount']);
              if (remainingShip > 0) {
                final deduct = math.min(amt, remainingShip);
                amt -= deduct;
                remainingShip -= deduct;
              }
              if (amt > 0) {
                final firstForKey = seenKeysInOrder.add(k);
                recordPayment(k, amt, incrementCount: firstForKey);
              }
            }
          }
        } else {
          final payKey = _normalizePaymentKey(rawPayMethod);
          recordPayment(payKey, net);
        }
      }

      // ---- Process Bookings ----
      for (final row in allBookings) {
        if (!_isBookingReadyForMerchant(row)) continue;
        final createdAt = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
        if (createdAt == null) continue;

        final inCurrent = !createdAt.isBefore(currentRange.start) &&
            createdAt.isBefore(currentRange.end);
        final inPrevious = !createdAt.isBefore(previousRange.start) &&
            createdAt.isBefore(previousRange.end);
        if (!inCurrent && !inPrevious) continue;

        final amt = _bookingTotalPrice(row).clamp(0.0, double.infinity);
        final discount = _bookingDiscountAmount(row);
        final st = _effectiveBookingStatus(row);
        final isCancelled = _isBookingCancelledOrRefunded(row);

        if (inPrevious) {
          if (!isCancelled) {
            previousTotalRevenue += amt;
            previousTotalTransactions++;
            recordCustomer(row, amt, isCurrent: false);
          }
          continue;
        }

        final id = (row['id'] ?? '').toString();
        final meta = row['booking_metadata'] is Map
            ? Map<String, dynamic>.from(row['booking_metadata'] as Map)
            : const <String, dynamic>{};
        final roomOrSvc = (meta['room_name'] ?? row['service_name'] ?? 'Booking')
            .toString()
            .trim();
        final rawPayMethod = (meta['payment_method'] ??
                (meta['payment_status'] == 'paid' ? 'online' : 'cash'))
            .toString();
        final payKey = _normalizePaymentKey(rawPayMethod);

        transactions.add(
          AnalyticsTransactionItem(
            id: id,
            refCode: NgamRef.booking(id, createdAt),
            isBooking: true,
            title: roomOrSvc.isNotEmpty ? roomOrSvc : 'Booking',
            customerName: (row['customer_name'] ?? '').toString().trim(),
            customerPhone: row['customer_phone']?.toString(),
            grossAmount: amt + discount,
            netAmount: amt,
            shippingFee: 0.0,
            discountAmount: discount,
            status: st,
            paymentMethod: payKey,
            channelKey: 'booking',
            createdAt: createdAt,
            isCancelledOrRefunded: isCancelled,
          ),
        );

        if (isCancelled) {
          cancelledBookingsCount++;
          if (st == 'no_show') noShowBookingsCount++;
          cancelledRefundedCount++;
          cancelledRefundedValue += amt;
          continue;
        }

        validBookingsCount++;
        bookingsRevenue += amt;
        grossSales += amt + discount;
        discountsTotal += discount;

        if (st == 'completed') {
          completedBookingsCount++;
        } else if (st == 'pending') {
          pendingBookingsCount++;
        }

        recordChannel('booking', amt);
        recordPayment(payKey, amt);
        recordTraffic(createdAt, amt, isBooking: true);
        recordCustomer(row, amt, isCurrent: true);

        final svcKey = roomOrSvc.isNotEmpty ? roomOrSvc : 'Booking';
        final acc = serviceAccum.putIfAbsent(svcKey, () => _ItemAccum(name: svcKey));
        acc.quantity++;
        acc.revenue += amt;
      }

      // ---- Process Upcoming Bookings (Forward-Looking Pipeline) ----
      int upcomingBookingsCount = 0;
      double upcomingBookingsValue = 0.0;
      for (final row in upcomingBookingsRaw) {
        if (!_isBookingReadyForMerchant(row)) continue;
        if (_isBookingCancelledOrRefunded(row)) continue;
        final st = _effectiveBookingStatus(row);
        if (st == 'completed') continue;
        upcomingBookingsCount++;
        upcomingBookingsValue += _bookingTotalPrice(row).clamp(0.0, double.infinity);
      }

      // -----------------------------------------------------------------------
      // 3. Fetch order_items in safe chunks for Top Products & Real COGS Margin
      // -----------------------------------------------------------------------
      final Map<String, _ItemAccum> productAccum = {};
      double estimatedCostOfGoods = 0.0;
      double costTrackedRevenue = 0.0;
      int costTrackedSalesCount = 0;

      if (validCurrentOrderIds.isNotEmpty) {
        const chunkSize = 80;
        final List<Future<List<Map<String, dynamic>>>> itemFutures = [];
        for (int i = 0; i < validCurrentOrderIds.length; i += chunkSize) {
          final chunk = validCurrentOrderIds.sublist(
            i,
            math.min(i + chunkSize, validCurrentOrderIds.length),
          );
          itemFutures.add(
            safeList(
              _client
                  .from('order_items')
                  .select('order_id, product_id, product_name, quantity, unit_price, subtotal')
                  .filter('order_id', 'in', chunk),
            ),
          );
        }
        final itemChunks = await Future.wait(itemFutures);
        for (final chunk in itemChunks) {
          for (final item in chunk) {
            final name = (item['product_name'] ?? 'Item').toString().trim();
            final prodId = item['product_id']?.toString();
            final qty = ((item['quantity'] as num?)?.toInt() ?? 1).clamp(1, 99999);
            final unitPrice = _parseNum(item['unit_price']);
            final subtotal = _parseNum(item['subtotal']);
            final lineRev = subtotal > 0 ? subtotal : (unitPrice * qty);

            final key = name.isEmpty ? 'Item' : name;
            final acc = productAccum.putIfAbsent(
              key,
              () => _ItemAccum(name: key, itemId: prodId),
            );
            acc.quantity += qty;
            acc.revenue += lineRev;

            final unitCost = (prodId != null ? productCostById[prodId] : null) ??
                productCostByName[key.toLowerCase()];
            if (unitCost != null && unitCost > 0) {
              final lineCost = unitCost * qty;
              acc.estimatedCost = (acc.estimatedCost ?? 0.0) + lineCost;
              estimatedCostOfGoods += lineCost;
              costTrackedRevenue += lineRev;
              costTrackedSalesCount += qty;
            }
          }
        }
      }

      final topProducts = productAccum.values
          .map(
            (e) => TopItemStat(
              name: e.name,
              itemId: e.itemId,
              quantity: e.quantity,
              revenue: e.revenue,
              estimatedCost: e.estimatedCost,
              isBookingService: false,
            ),
          )
          .toList()
        ..sort((a, b) {
          final revCmp = b.revenue.compareTo(a.revenue);
          return revCmp != 0 ? revCmp : b.quantity.compareTo(a.quantity);
        });

      final topServices = serviceAccum.values
          .map(
            (e) => TopItemStat(
              name: e.name,
              quantity: e.quantity,
              revenue: e.revenue,
              isBookingService: true,
            ),
          )
          .toList()
        ..sort((a, b) {
          final revCmp = b.revenue.compareTo(a.revenue);
          return revCmp != 0 ? revCmp : b.quantity.compareTo(a.quantity);
        });

      // -----------------------------------------------------------------------
      // 4. Reviews & Vouchers Health
      // -----------------------------------------------------------------------
      double ratingSum = 0.0;
      int totalReviewsCount = 0;
      int unrepliedReviewsCount = 0;
      for (final r in reviewsRaw) {
        final rating = _parseNum(r['rating']);
        if (rating > 0) {
          ratingSum += rating;
          totalReviewsCount++;
        }
        final reply = (r['merchant_reply'] ?? '').toString().trim();
        if (reply.isEmpty) unrepliedReviewsCount++;
      }
      final averageRating = totalReviewsCount > 0 ? ratingSum / totalReviewsCount : 0.0;

      int activeVouchersCount = 0;
      int totalVoucherRedemptions = 0;
      for (final v in vouchersRaw) {
        if (v['is_active'] == true) activeVouchersCount++;
        totalVoucherRedemptions += (v['times_used'] as num?)?.toInt() ?? 0;
      }

      // -----------------------------------------------------------------------
      // 5. Aggregates, Growth Deltas, Channels, Payments, Traffic, Retention
      // -----------------------------------------------------------------------
      final totalRevenue = ordersNetRevenue + bookingsRevenue;
      final totalTransactions = validOrdersCount + validBookingsCount;
      final avgOrderValue =
          totalTransactions > 0 ? totalRevenue / totalTransactions : 0.0;
      final previousAvgOrderValue = previousTotalTransactions > 0
          ? previousTotalRevenue / previousTotalTransactions
          : 0.0;

      final totalAttempted = totalTransactions + cancelledRefundedCount;
      final cancellationRatePercent =
          totalAttempted > 0 ? (cancelledRefundedCount / totalAttempted) * 100.0 : 0.0;

      final estimatedGrossProfit =
          costTrackedSalesCount > 0 ? (costTrackedRevenue - estimatedCostOfGoods) : 0.0;
      final estimatedMarginPercent = costTrackedRevenue > 0
          ? ((costTrackedRevenue - estimatedCostOfGoods) / costTrackedRevenue) * 100.0
          : null;

      // Customer Retention
      int returningCustomersCount = 0;
      int newCustomersCount = 0;
      for (final entry in currentCustomers.entries) {
        if (previousCustomers.contains(entry.key) || entry.value.visits >= 2) {
          returningCustomersCount++;
        } else {
          newCustomersCount++;
        }
      }
      final uniqueCustomersCount = currentCustomers.length;
      final repeatRatePercent = uniqueCustomersCount > 0
          ? (returningCustomersCount / uniqueCustomersCount) * 100.0
          : 0.0;

      final topCustomers = currentCustomers.values
          .map(
            (c) => TopCustomerStat(
              name: c.name,
              phone: c.phone,
              visits: c.visits,
              totalSpent: c.totalSpent,
            ),
          )
          .toList()
        ..sort((a, b) => b.totalSpent.compareTo(a.totalSpent));

      // Peak Hours & Busiest Weekday
      const slotLabels = ['8AM', '10AM', '12PM', '2PM', '4PM', '6PM', '8PM', '10PM'];
      const slotWindows = [
        '8:00 AM – 10:00 AM',
        '10:00 AM – 12:00 PM',
        '12:00 PM – 2:00 PM',
        '2:00 PM – 4:00 PM',
        '4:00 PM – 6:00 PM',
        '6:00 PM – 8:00 PM',
        '8:00 PM – 10:00 PM',
        '10:00 PM – 12:00 AM',
      ];
      final peakHours = List.generate(
        8,
        (i) => HourlyTrafficSlot(
          startHour: 8 + i * 2,
          label: slotLabels[i],
          count: hourlyCounts[i],
          revenue: hourlyRevenues[i],
        ),
      );
      int bestHourIdx = -1;
      int bestHourCount = 0;
      for (int i = 0; i < 8; i++) {
        if (hourlyCounts[i] > bestHourCount) {
          bestHourCount = hourlyCounts[i];
          bestHourIdx = i;
        }
      }

      final weekdayTraffic = List.generate(
        7,
        (i) => WeekdayTrafficSlot(
          weekday: i + 1,
          count: weekdayCounts[i],
          revenue: weekdayRevenues[i],
        ),
      );
      int? busiestWeekday;
      double busiestWeekdayRev = 0.0;
      for (int i = 0; i < 7; i++) {
        if (weekdayRevenues[i] > busiestWeekdayRev ||
            (busiestWeekdayRev == 0 && weekdayCounts[i] > 0 && busiestWeekday == null)) {
          busiestWeekdayRev = weekdayRevenues[i];
          busiestWeekday = i + 1;
        }
      }

      // Sales Channels Breakdown
      const channelMeta = <String, ({String labelKey, Color color})>{
        'pos': (labelKey: 'analytics.channel_pos', color: Color(0xFF42A5F5)),
        'online': (labelKey: 'analytics.channel_online', color: Color(0xFF44CF6C)),
        'qr': (labelKey: 'analytics.channel_qr', color: Color(0xFFAB47BC)),
        'pickup': (labelKey: 'analytics.channel_pickup', color: Color(0xFFF9C80E)),
        'booking': (labelKey: 'analytics.channel_bookings', color: Color(0xFFFF7043)),
      };
      final salesChannels = <BreakdownItem>[];
      for (final entry in channelCounts.entries) {
        final meta = channelMeta[entry.key] ??
            (labelKey: 'analytics.channel_other', color: const Color(0xFF78909C));
        final amt = channelAmounts[entry.key] ?? 0.0;
        final pct = totalRevenue > 0
            ? (amt / totalRevenue) * 100.0
            : (totalTransactions > 0 ? (entry.value / totalTransactions) * 100.0 : 0.0);
        salesChannels.add(
          BreakdownItem(
            key: entry.key,
            labelKey: meta.labelKey,
            count: entry.value,
            amount: amt,
            percentage: pct,
            color: meta.color,
          ),
        );
      }
      salesChannels.sort((a, b) => b.amount.compareTo(a.amount));

      // Payment Methods Breakdown
      const payMeta = <String, ({String labelKey, Color color})>{
        'duitnow_qr': (labelKey: 'analytics.pay_duitnow_qr_short', color: Color(0xFFAB47BC)),
        'fpx': (labelKey: 'analytics.pay_fpx_short', color: Color(0xFF42A5F5)),
        'card': (labelKey: 'analytics.pay_card_short', color: Color(0xFF26C6DA)),
        'cash': (labelKey: 'analytics.pay_cash_short', color: Color(0xFF44CF6C)),
        'other': (labelKey: 'analytics.pay_other_short', color: Color(0xFFF9C80E)),
      };
      final totalPayAmt = payAmounts.values.fold(0.0, (a, b) => a + b);
      final paymentMethods = <BreakdownItem>[];
      for (final entry in payAmounts.entries) {
        final meta = payMeta[entry.key] ??
            (labelKey: 'analytics.pay_other_short', color: const Color(0xFF78909C));
        final pct = totalPayAmt > 0 ? (entry.value / totalPayAmt) * 100.0 : 0.0;
        paymentMethods.add(
          BreakdownItem(
            key: entry.key,
            labelKey: meta.labelKey,
            count: payCounts[entry.key] ?? 0,
            amount: entry.value,
            percentage: pct,
            color: meta.color,
          ),
        );
      }
      paymentMethods.sort((a, b) => b.amount.compareTo(a.amount));

      final revenueSeries = seriesBuilder.build();
      final revenueSparkline = revenueSeries.map((b) => b.totalRevenue).toList();
      final transactionsSparkline =
          revenueSeries.map((b) => b.transactionCount.toDouble()).toList();

      transactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final revenueGrowth = _computeGrowthPercent(totalRevenue, previousTotalRevenue);
      final txGrowth = _computeGrowthPercent(
        totalTransactions.toDouble(),
        previousTotalTransactions.toDouble(),
      );
      final aovGrowth = _computeGrowthPercent(avgOrderValue, previousAvgOrderValue);

      // -----------------------------------------------------------------------
      // 6. Generate 100% Real Data-Driven Smart Business Insights
      // -----------------------------------------------------------------------
      final insights = _buildSmartInsights(
        period: period,
        totalRevenue: totalRevenue,
        previousTotalRevenue: previousTotalRevenue,
        revenueGrowth: revenueGrowth,
        totalTransactions: totalTransactions,
        topProducts: topProducts,
        topServices: topServices,
        peakHourWindow: bestHourIdx >= 0 ? slotWindows[bestHourIdx] : null,
        peakHourCount: bestHourCount,
        outOfStockCount: outOfStockCount,
        lowStockCount: lowStockCount,
        cancelledRefundedCount: cancelledRefundedCount,
        cancelledRefundedValue: cancelledRefundedValue,
        cancellationRatePercent: cancellationRatePercent,
        unrepliedReviewsCount: unrepliedReviewsCount,
        uniqueCustomersCount: uniqueCustomersCount,
        repeatRatePercent: repeatRatePercent,
      );

      final result = AnalyticsPeriodData(
        period: period,
        fetchedAt: now,
        businessName: businessName,
        totalRevenue: totalRevenue,
        previousTotalRevenue: previousTotalRevenue,
        revenueGrowthPercent: revenueGrowth,
        grossSales: grossSales,
        ordersNetRevenue: ordersNetRevenue,
        bookingsRevenue: bookingsRevenue,
        shippingFeesTotal: shippingFeesTotal,
        discountsTotal: discountsTotal,
        cancelledRefundedValue: cancelledRefundedValue,
        cancelledRefundedCount: cancelledRefundedCount,
        estimatedCostOfGoods: estimatedCostOfGoods,
        estimatedGrossProfit: estimatedGrossProfit,
        estimatedMarginPercent: estimatedMarginPercent,
        costTrackedSalesCount: costTrackedSalesCount,
        cashRevenue: cashRevenue,
        onlineRevenue: onlineRevenue,
        totalTransactions: totalTransactions,
        previousTotalTransactions: previousTotalTransactions,
        transactionsGrowthPercent: txGrowth,
        validOrdersCount: validOrdersCount,
        validBookingsCount: validBookingsCount,
        pendingOrdersCount: pendingOrdersCount,
        pendingBookingsCount: pendingBookingsCount,
        completedOrdersCount: completedOrdersCount,
        completedBookingsCount: completedBookingsCount,
        cancelledOrdersCount: cancelledOrdersCount,
        cancelledBookingsCount: cancelledBookingsCount,
        noShowBookingsCount: noShowBookingsCount,
        cancellationRatePercent: cancellationRatePercent,
        avgOrderValue: avgOrderValue,
        previousAvgOrderValue: previousAvgOrderValue,
        aovGrowthPercent: aovGrowth,
        upcomingBookingsCount: upcomingBookingsCount,
        upcomingBookingsValue: upcomingBookingsValue,
        activeCatalogueCount: activeCatalogueCount,
        outOfStockCount: outOfStockCount,
        lowStockCount: lowStockCount,
        totalInventoryValue: totalInventoryValue,
        stockAlerts: stockAlerts,
        uniqueCustomersCount: uniqueCustomersCount,
        previousUniqueCustomersCount: previousCustomers.length,
        newCustomersCount: newCustomersCount,
        returningCustomersCount: returningCustomersCount,
        repeatRatePercent: repeatRatePercent,
        topCustomers: topCustomers,
        averageRating: averageRating,
        totalReviewsCount: totalReviewsCount,
        unrepliedReviewsCount: unrepliedReviewsCount,
        activeVouchersCount: activeVouchersCount,
        totalVoucherRedemptions: totalVoucherRedemptions,
        revenueSeries: revenueSeries,
        revenueSparkline:
            revenueSparkline.length >= 2 ? revenueSparkline : const [0.0, 0.0, 0.0, 0.0],
        transactionsSparkline: transactionsSparkline.length >= 2
            ? transactionsSparkline
            : const [0.0, 0.0, 0.0, 0.0],
        peakHours: peakHours,
        weekdayTraffic: weekdayTraffic,
        peakHourLabel: bestHourIdx >= 0 ? slotWindows[bestHourIdx] : null,
        peakHourCount: bestHourCount,
        busiestWeekday: busiestWeekday,
        busiestWeekdayRevenue: busiestWeekdayRev,
        salesChannels: salesChannels,
        paymentMethods: paymentMethods,
        topProducts: topProducts,
        topServices: topServices,
        transactions: transactions,
        insights: insights,
      );

      if (_cachedBusinessId == businessId) {
        _cachedPeriodData[period] = result;
      }
      return result;
    } catch (e) {
      debugPrint('[AnalyticsService] fetchPeriodAnalytics error: $e');
      return _cachedPeriodData[period] ?? AnalyticsPeriodData.empty(period);
    }
  }

  List<AnalyticsSmartInsight> _buildSmartInsights({
    required AnalyticsPeriod period,
    required double totalRevenue,
    required double previousTotalRevenue,
    required double? revenueGrowth,
    required int totalTransactions,
    required List<TopItemStat> topProducts,
    required List<TopItemStat> topServices,
    required String? peakHourWindow,
    required int peakHourCount,
    required int outOfStockCount,
    required int lowStockCount,
    required int cancelledRefundedCount,
    required double cancelledRefundedValue,
    required double cancellationRatePercent,
    required int unrepliedReviewsCount,
    required int uniqueCustomersCount,
    required double repeatRatePercent,
  }) {
    final List<AnalyticsSmartInsight> list = [];

    // 1. Revenue momentum insight
    if (revenueGrowth != null && (totalRevenue > 0 || previousTotalRevenue > 0)) {
      if (revenueGrowth >= 0) {
        list.add(
          AnalyticsSmartInsight(
            id: 'growth_up',
            severity: InsightSeverity.positive,
            titleKey: 'analytics.insight_growth_up_title',
            titleArgs: ['+${revenueGrowth.toStringAsFixed(1)}%'],
            descKey: 'analytics.insight_growth_up_desc',
            descArgs: [
              'RM ${totalRevenue.toStringAsFixed(2)}',
              'RM ${previousTotalRevenue.toStringAsFixed(2)}',
            ],
            actionRoute: '/analytics/revenue?period=${period.queryValue}',
            actionLabelKey: 'analytics.view_revenue_breakdown',
          ),
        );
      } else {
        list.add(
          AnalyticsSmartInsight(
            id: 'growth_down',
            severity: InsightSeverity.warning,
            titleKey: 'analytics.insight_growth_down_title',
            titleArgs: ['${revenueGrowth.toStringAsFixed(1)}%'],
            descKey: 'analytics.insight_growth_down_desc',
            descArgs: [
              'RM ${totalRevenue.toStringAsFixed(2)}',
              'RM ${previousTotalRevenue.toStringAsFixed(2)}',
            ],
            actionRoute: '/promotions',
            actionLabelKey: 'analytics.action_create_promo',
          ),
        );
      }
    }

    // 2. Low-stock / Out-of-stock urgent owner alert
    if (outOfStockCount > 0 || lowStockCount > 0) {
      list.add(
        AnalyticsSmartInsight(
          id: 'stock_alert',
          severity: outOfStockCount > 0 ? InsightSeverity.alert : InsightSeverity.warning,
          titleKey: 'analytics.insight_stock_title',
          titleArgs: ['${outOfStockCount + lowStockCount}'],
          descKey: 'analytics.insight_stock_desc',
          descArgs: ['$outOfStockCount', '$lowStockCount'],
          actionRoute: '/inventory',
          actionLabelKey: 'analytics.action_restock_now',
        ),
      );
    }

    // 3. Top revenue driver (product or service/room)
    final TopItemStat? topDriver = () {
      if (topProducts.isEmpty && topServices.isEmpty) return null;
      if (topProducts.isEmpty) return topServices.first;
      if (topServices.isEmpty) return topProducts.first;
      return topProducts.first.revenue >= topServices.first.revenue
          ? topProducts.first
          : topServices.first;
    }();
    if (topDriver != null) {
      list.add(
        AnalyticsSmartInsight(
          id: 'top_driver',
          severity: InsightSeverity.info,
          titleKey: 'analytics.insight_top_driver_title',
          titleArgs: [topDriver.name],
          descKey: 'analytics.insight_top_driver_desc',
          descArgs: [
            '${topDriver.quantity}',
            'RM ${topDriver.revenue.toStringAsFixed(2)}',
          ],
          actionRoute: '/analytics/products?period=${period.queryValue}',
          actionLabelKey: 'analytics.view_products_report',
        ),
      );
    }

    // 4. Peak traffic staffing window
    if (peakHourWindow != null && peakHourCount > 0) {
      list.add(
        AnalyticsSmartInsight(
          id: 'peak_hour',
          severity: InsightSeverity.info,
          titleKey: 'analytics.insight_peak_title',
          titleArgs: [peakHourWindow],
          descKey: 'analytics.insight_peak_desc',
          descArgs: ['$peakHourCount'],
          actionRoute: '/analytics/channels?period=${period.queryValue}',
          actionLabelKey: 'analytics.view_peak_channels',
        ),
      );
    }

    // 5. Cancellation / refund leakage alert
    if (cancelledRefundedCount > 0 && (cancelledRefundedValue > 0 || cancellationRatePercent >= 10)) {
      list.add(
        AnalyticsSmartInsight(
          id: 'cancellations',
          severity: InsightSeverity.alert,
          titleKey: 'analytics.insight_cancel_title',
          titleArgs: ['${cancellationRatePercent.toStringAsFixed(1)}%'],
          descKey: 'analytics.insight_cancel_desc',
          descArgs: [
            '$cancelledRefundedCount',
            'RM ${cancelledRefundedValue.toStringAsFixed(2)}',
          ],
          actionRoute: '/analytics/transactions?period=${period.queryValue}&filter=cancelled',
          actionLabelKey: 'analytics.view_cancelled_list',
        ),
      );
    }

    // 6. Unreplied customer reviews reminder
    if (unrepliedReviewsCount > 0) {
      list.add(
        AnalyticsSmartInsight(
          id: 'reviews',
          severity: InsightSeverity.warning,
          titleKey: 'analytics.insight_reviews_title',
          titleArgs: ['$unrepliedReviewsCount'],
          descKey: 'analytics.insight_reviews_desc',
          actionRoute: '/customer-reviews',
          actionLabelKey: 'analytics.action_reply_reviews',
        ),
      );
    }

    // 7. Customer retention insight
    if (uniqueCustomersCount >= 2 && list.length < 5) {
      list.add(
        AnalyticsSmartInsight(
          id: 'retention',
          severity: repeatRatePercent >= 30 ? InsightSeverity.positive : InsightSeverity.info,
          titleKey: 'analytics.insight_repeat_title',
          titleArgs: ['${repeatRatePercent.toStringAsFixed(0)}%'],
          descKey: 'analytics.insight_repeat_desc',
          descArgs: ['$uniqueCustomersCount'],
          actionRoute: '/customers',
          actionLabelKey: 'analytics.action_open_customers',
        ),
      );
    }

    // Empty-period helpful onboarding nudge (real state, never fake numbers)
    if (list.isEmpty && totalTransactions == 0) {
      list.add(
        const AnalyticsSmartInsight(
          id: 'no_sales_yet',
          severity: InsightSeverity.info,
          titleKey: 'analytics.insight_empty_title',
          descKey: 'analytics.insight_empty_desc',
          actionRoute: '/promotions',
          actionLabelKey: 'analytics.action_create_promo',
        ),
      );
    }

    return list.take(5).toList();
  }

  // ---------------------------------------------------------------------------
  // Legacy helpers kept for backward compatibility (now filtered properly)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchWeeklyRevenue() async {
    try {
      final businessId = await _getBusinessId();
      if (businessId == null) return [];

      final today = DateTime.now();
      final weekAgo = today.subtract(const Duration(days: 7));

      final res = await _client
          .from('orders')
          .select('total, shipping_fee, status, source, payment_method, payment_status, created_at')
          .eq('business_id', businessId)
          .gte('created_at', weekAgo.toIso8601String())
          .order('created_at')
          .timeout(const Duration(seconds: 8));

      return (res as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((o) =>
              OrdersService.isOrderReadyForMerchant(o) &&
              !_isOrderCancelledOrRefunded(o))
          .toList();
    } catch (e) {
      debugPrint('[AnalyticsService] fetchWeeklyRevenue error: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchTopProducts({int limit = 5}) async {
    final data = await fetchPeriodAnalytics(AnalyticsPeriod.thirtyDays);
    return data.topProducts
        .take(limit)
        .map((e) => {
              'product_name': e.name,
              'quantity': e.quantity,
              'revenue': e.revenue,
            })
        .toList();
  }
}

// -----------------------------------------------------------------------------
// Internal accumulators & series bucket builder
// -----------------------------------------------------------------------------

class _CustomerAccum {
  String name;
  String? phone;
  int visits = 0;
  double totalSpent = 0.0;

  _CustomerAccum({required this.name, this.phone});
}

class _ItemAccum {
  final String name;
  final String? itemId;
  int quantity = 0;
  double revenue = 0.0;
  double? estimatedCost;

  _ItemAccum({required this.name, this.itemId});
}

class _SeriesBuilder {
  final AnalyticsPeriod period;
  final DateTime now;
  final List<String> labels;
  final List<double> ordersRev;
  final List<double> bookingsRev;
  final List<int> txCount;
  final int currentIdx;

  _SeriesBuilder._({
    required this.period,
    required this.now,
    required this.labels,
    required this.ordersRev,
    required this.bookingsRev,
    required this.txCount,
    required this.currentIdx,
  });

  factory _SeriesBuilder.forPeriod(AnalyticsPeriod period, DateTime now) {
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    switch (period) {
      case AnalyticsPeriod.today:
        const labels = ['8A', '10A', '12P', '2P', '4P', '6P', '8P', '10P'];
        final curIdx = ((now.hour - 8) / 2).floor().clamp(0, 7);
        return _SeriesBuilder._(
          period: period,
          now: now,
          labels: labels,
          ordersRev: List.filled(8, 0.0),
          bookingsRev: List.filled(8, 0.0),
          txCount: List.filled(8, 0),
          currentIdx: curIdx,
        );

      case AnalyticsPeriod.sevenDays:
        final todayStart = DateTime(now.year, now.month, now.day);
        final labels = List.generate(7, (i) {
          final d = todayStart.subtract(Duration(days: 6 - i));
          return dayNames[d.weekday - 1];
        });
        return _SeriesBuilder._(
          period: period,
          now: now,
          labels: labels,
          ordersRev: List.filled(7, 0.0),
          bookingsRev: List.filled(7, 0.0),
          txCount: List.filled(7, 0),
          currentIdx: 6,
        );

      case AnalyticsPeriod.thirtyDays:
        // 10 clean 3-day buckets covering the last 30 days
        final todayStart = DateTime(now.year, now.month, now.day);
        final rangeStart = todayStart.subtract(const Duration(days: 29));
        final labels = List.generate(10, (i) {
          final bucketEnd = rangeStart.add(Duration(days: (i * 3) + 2));
          final clamped = bucketEnd.isAfter(todayStart) ? todayStart : bucketEnd;
          return '${clamped.day}/${clamped.month}';
        });
        return _SeriesBuilder._(
          period: period,
          now: now,
          labels: labels,
          ordersRev: List.filled(10, 0.0),
          bookingsRev: List.filled(10, 0.0),
          txCount: List.filled(10, 0),
          currentIdx: 9,
        );

      case AnalyticsPeriod.thisYear:
        return _SeriesBuilder._(
          period: period,
          now: now,
          labels: monthNames,
          ordersRev: List.filled(12, 0.0),
          bookingsRev: List.filled(12, 0.0),
          txCount: List.filled(12, 0),
          currentIdx: (now.month - 1).clamp(0, 11),
        );
    }
  }

  void add(DateTime localDt, double amount, {required bool isBooking}) {
    final todayStart = DateTime(now.year, now.month, now.day);
    int idx = -1;
    switch (period) {
      case AnalyticsPeriod.today:
        idx = ((localDt.hour - 8) / 2).floor().clamp(0, 7);
        break;
      case AnalyticsPeriod.sevenDays:
        final diff = todayStart
            .difference(DateTime(localDt.year, localDt.month, localDt.day))
            .inDays;
        if (diff >= 0 && diff < 7) idx = 6 - diff;
        break;
      case AnalyticsPeriod.thirtyDays:
        final rangeStart = todayStart.subtract(const Duration(days: 29));
        final dayOffset = DateTime(localDt.year, localDt.month, localDt.day)
            .difference(rangeStart)
            .inDays;
        if (dayOffset >= 0 && dayOffset < 30) {
          idx = (dayOffset / 3).floor().clamp(0, 9);
        }
        break;
      case AnalyticsPeriod.thisYear:
        if (localDt.year == now.year) {
          idx = (localDt.month - 1).clamp(0, 11);
        }
        break;
    }

    if (idx < 0 || idx >= labels.length) return;
    if (isBooking) {
      bookingsRev[idx] += amount;
    } else {
      ordersRev[idx] += amount;
    }
    txCount[idx]++;
  }

  List<RevenueBucket> build() {
    return List.generate(
      labels.length,
      (i) => RevenueBucket(
        label: labels[i],
        ordersRevenue: ordersRev[i],
        bookingsRevenue: bookingsRev[i],
        transactionCount: txCount[i],
        isCurrent: i == currentIdx,
      ),
    );
  }
}
