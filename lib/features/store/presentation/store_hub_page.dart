import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/business_industry_helper.dart';
import '../../../widgets/glass_toast.dart';
import '../../appointments/presentation/appointments_page.dart';
import '../../kds/presentation/kds_page.dart';
import '../../orders/presentation/orders_page.dart';
import '../../pos/presentation/pos_page.dart';
import '../../queue/presentation/queue_page.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_capabilities.dart';
import '../../settings/models/business_type_catalog.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_switch.dart';

/// StoreHubPage ("Kedai" / "Store")
/// Unified, mode-adaptive operations workspace for Ngam Business.
/// Consolidates Orders, Bookings, POS Counter, Walk-In Queue, and Live Prep/KDS
/// in one place with auto-smart ordering by business industry, live real-time
/// badge counts, zero-lag IndexedStack state preservation, and a 1-tap Store
/// Modes & Quick Tools glass control sheet.
enum StoreHubMode { orders, booking, pos, queue, kds }

class StoreHubPage extends StatefulWidget {
  const StoreHubPage({super.key});

  /// External navigation bridge allowing Dashboard KPI cards, push alerts,
  /// and deep links (e.g. `/orders`) to open StoreHub directly on a target mode.
  static final ValueNotifier<StoreHubMode?> requestedModeNotifier =
      ValueNotifier<StoreHubMode?>(null);

  static void requestMode(StoreHubMode mode) {
    if (requestedModeNotifier.value == mode) {
      requestedModeNotifier.value = null;
    }
    requestedModeNotifier.value = mode;
  }

  @override
  State<StoreHubPage> createState() => _StoreHubPageState();
}

class _StoreHubPageState extends State<StoreHubPage> {
  final BusinessService _businessService = BusinessService();

  BusinessCapabilities _caps =
      BusinessCapabilities.fromProfile(BusinessService.cachedProfile);
  bool _enableOrdersTab = true;
  bool _enablePos = true;
  bool _enableWalkIn = false;
  bool _enableBooking = false;
  bool _enableKds = false;
  bool _isFnb = false;
  String? _businessId;

  StoreHubMode _coreMode = StoreHubMode.pos;
  StoreHubMode _activeMode = StoreHubMode.orders;
  final Set<StoreHubMode> _activatedModes = {StoreHubMode.orders};

  // Live operational badge counters
  int _activeOrdersCount = 0;
  int _waitingQueueCount = 0;
  int _pendingBookingsCount = 0;
  int _activePrepCount = 0;

  StreamSubscription<List<Map<String, dynamic>>>? _queueSub;
  StreamSubscription<List<Map<String, dynamic>>>? _bookingSub;
  StreamSubscription<List<Map<String, dynamic>>>? _ordersSub;

  @override
  void initState() {
    super.initState();
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    StoreHubPage.requestedModeNotifier.addListener(_onExternalModeRequested);
    _syncFromProfile(BusinessService.cachedProfile);
    _bootstrapProfile();
    _consumeRequestedModeIfAny();
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    StoreHubPage.requestedModeNotifier.removeListener(_onExternalModeRequested);
    _queueSub?.cancel();
    _bookingSub?.cancel();
    _ordersSub?.cancel();
    super.dispose();
  }

  void _onExternalModeRequested() {
    if (!mounted) return;
    _consumeRequestedModeIfAny();
  }

  void _consumeRequestedModeIfAny() {
    final requested = StoreHubPage.requestedModeNotifier.value;
    if (requested == null) return;
    StoreHubPage.requestedModeNotifier.value = null;
    setState(() {
      if (requested == StoreHubMode.orders) _enableOrdersTab = true;
      if (requested == StoreHubMode.booking) _enableBooking = true;
      if (requested == StoreHubMode.pos) _enablePos = true;
      if (requested == StoreHubMode.queue) _enableWalkIn = true;
      if (requested == StoreHubMode.kds) _enableKds = true;
      _activeMode = requested;
      _activatedModes.add(requested);
    });
  }

  Future<void> _bootstrapProfile() async {
    final cached = BusinessService.cachedProfile ?? await BusinessService.loadCachedProfile();
    if (mounted && cached != null) {
      _syncFromProfile(cached);
    }
    final live = await _businessService.getBusinessProfile();
    if (mounted && live != null) {
      _syncFromProfile(live);
    }
  }

  void _onProfileChanged() {
    if (!mounted) return;
    _syncFromProfile(BusinessService.profileNotifier.value);
  }

  void _syncFromProfile(Map<String, dynamic>? profile) {
    if (profile == null) return;

    final caps = BusinessCapabilities.fromProfile(profile);
    bool walkIn = false;
    bool booking = false;
    bool legacyOrder = caps.defaultShowOrdersTab;
    bool hasExplicit = false;
    bool? explicitOrdersTab;
    bool? explicitPos;
    bool? explicitKds;

    String? granularType = profile['business_type']?.toString();
    final settings = profile['settings'];
    if (settings is Map) {
      final op = settings['operating_hours'];
      if (op is Map) {
        granularType ??= op['business_type']?.toString();
        if (op.containsKey('enable_orders_tab')) {
          explicitOrdersTab = op['enable_orders_tab'] == true;
        }
        if (op.containsKey('enable_pos')) {
          explicitPos = op['enable_pos'] == true;
        }
        if (op.containsKey('enable_kds')) {
          explicitKds = op['enable_kds'] == true;
        }
        if (op['service_modes'] is List) {
          hasExplicit = true;
          final modes = (op['service_modes'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList();
          walkIn = modes.contains('walkin');
          booking = modes.contains('booking');
          legacyOrder = modes.contains('order');
        } else if (op.containsKey('enable_walkin') ||
            op.containsKey('enable_booking') ||
            op.containsKey('enable_order')) {
          hasExplicit = true;
          walkIn = op['enable_walkin'] == true;
          booking = op['enable_booking'] == true;
          legacyOrder = op['enable_order'] == true;
        }
      }
    }

    final rec = BusinessTypeCatalog.recommendedServiceModes(
      granularType ?? (caps.businessType.isNotEmpty ? caps.businessType : null),
    );
    if (!hasExplicit) {
      walkIn = rec.walkIn && caps.defaultShowWalkInQueue;
      booking = rec.booking || caps.isBookingCore;
      legacyOrder = rec.order && caps.defaultShowOrdersTab;
    }

    final coreMode = _resolveCoreMode(profile, granularType, caps);

    // POS is core for F&B/Retail; for Booking-core niches (Stay, Pet Hotel,
    // Sports Courts, Barbershop/Services), default OFF unless explicitly enabled.
    bool pos = explicitPos ?? (coreMode == StoreHubMode.pos || caps.defaultShowPosTab);
    if (coreMode == StoreHubMode.pos) pos = true;
    if (coreMode == StoreHubMode.booking) booking = true;

    final isFnb = caps.isFnb || BusinessIndustryHelper.isFnbFromProfile(profile);
    // Orders tab defaults ON only for POS-core / order-recommended businesses
    // unless explicitly toggled in settings.
    final ordersTab = explicitOrdersTab ??
        (coreMode == StoreHubMode.pos ||
            (hasExplicit ? legacyOrder : (rec.order && caps.defaultShowOrdersTab)));
    // KDS / Live Prep Board defaults ON for F&B (or explicit KDS override)
    final kdsTab = explicitKds ?? (caps.defaultShowKdsTab && ordersTab);
    final bizId = profile['id']?.toString();

    final needsResub = bizId != null && bizId.isNotEmpty && bizId != _businessId;
    final pendingReq = StoreHubPage.requestedModeNotifier.value;

    setState(() {
      _caps = caps;
      _coreMode = coreMode;
      _enableOrdersTab = ordersTab;
      _enablePos = pos;
      _enableWalkIn = walkIn;
      _enableBooking = booking;
      _enableKds = kdsTab;
      _isFnb = isFnb;
      _businessId = bizId;

      if (pendingReq != null) {
        if (pendingReq == StoreHubMode.orders) _enableOrdersTab = true;
        if (pendingReq == StoreHubMode.booking) _enableBooking = true;
        if (pendingReq == StoreHubMode.pos) _enablePos = true;
        if (pendingReq == StoreHubMode.queue) _enableWalkIn = true;
        if (pendingReq == StoreHubMode.kds) _enableKds = true;
        _activeMode = pendingReq;
        _activatedModes.add(pendingReq);
        StoreHubPage.requestedModeNotifier.value = null;
      } else {
        final available = _availableModes;
        if (!available.contains(_activeMode) || needsResub) {
          _activeMode = available.first;
          _activatedModes.add(_activeMode);
        }
      }
    });

    if (needsResub) {
      _subscribeLiveBadges(bizId);
    }
  }

  /// Tentukan mod TERAS berdasarkan kategori induk (parent category) perniagaan.
  /// Perniagaan berasaskan tempahan/servis (Sukan, Penginapan, Salun/Spa, Klinik, Bengkel, Haiwan, Studio, dll.)
  /// menjadikan Tempahan sebagai TERAS; F&B dan Runcit mengekalkan POS & Pesanan sebagai TERAS.
  StoreHubMode _resolveCoreMode(
    Map<String, dynamic> profile,
    String? granularType,
    BusinessCapabilities caps,
  ) {
    if (caps.businessType.isNotEmpty || caps.categoryGroup.isNotEmpty) {
      return caps.isBookingCore ? StoreHubMode.booking : StoreHubMode.pos;
    }

    final blob = [
      profile['business_industry'],
      profile['category'],
      profile['business_type'],
      granularType,
    ].where((e) => e != null).map((e) => e.toString().toLowerCase()).join(' ');

    if (BusinessIndustryHelper.isFnbFromProfile(profile)) {
      return StoreHubMode.pos;
    }

    const bookingParentKeywords = [
      'sport', 'futsal', 'badminton', 'court', 'gym', 'fitness', 'pickleball',
      'padel', 'tennis', 'squash', 'gelanggang', 'sukan', 'padang', 'arena',
      'stay', 'hotel', 'homestay', 'resort', 'chalet', 'hospitality', 'penginapan',
      'salon', 'salun', 'spa', 'beauty', 'barber', 'gunting', 'wellness', 'kecantikan',
      'clinic', 'klinik', 'dental', 'pergigian', 'medical', 'health', 'kesihatan', 'physio',
      'auto', 'workshop', 'bengkel', 'carwash', 'cuci kereta', 'detailing', 'tayar',
      'pet', 'haiwan', 'groom', 'vet', 'kucing',
      'studio', 'photo', 'fotografi', 'event', 'acara', 'dewan',
      'education', 'pendidikan', 'tuition', 'tuisyen', 'kelas', 'academy',
      'service', 'servis', 'perkhidmatan', 'repair', 'baiki', 'cleaning', 'cuci',
    ];
    for (final kw in bookingParentKeywords) {
      if (blob.contains(kw)) return StoreHubMode.booking;
    }
    return StoreHubMode.pos;
  }

  /// Auto-smart tab ordering by industry:
  /// - Booking-core (Stay/Pet/Sports/Salon/Clinic/Services): Tempahan, Pesanan, POS, Giliran, Papan Live
  /// - F&B / Retail: Pesanan, POS, Dapur/Papan Live, Giliran, Tempahan
  List<StoreHubMode> get _availableModes {
    final List<StoreHubMode> ordered;
    if (_coreMode == StoreHubMode.booking) {
      ordered = <StoreHubMode>[
        if (_enableBooking) StoreHubMode.booking,
        if (_enableOrdersTab) StoreHubMode.orders,
        if (_enablePos) StoreHubMode.pos,
        if (_enableWalkIn) StoreHubMode.queue,
        if (_enableKds) StoreHubMode.kds,
      ];
    } else {
      ordered = <StoreHubMode>[
        if (_enableOrdersTab) StoreHubMode.orders,
        if (_enablePos) StoreHubMode.pos,
        if (_enableKds) StoreHubMode.kds,
        if (_enableWalkIn) StoreHubMode.queue,
        if (_enableBooking) StoreHubMode.booking,
      ];
    }
    return ordered.isEmpty ? [_coreMode] : ordered;
  }

  void _subscribeLiveBadges(String businessId) {
    final db = Supabase.instance.client;

    // 1. Live Walk-In Queue count (waiting + calling)
    _queueSub?.cancel();
    try {
      _queueSub = db
          .from('queue_tickets')
          .stream(primaryKey: ['id'])
          .eq('business_id', businessId)
          .listen((rows) {
        if (!mounted) return;
        final count = rows.where((r) {
          final st = (r['status'] ?? '').toString().toLowerCase();
          return st == 'waiting' || st == 'calling';
        }).length;
        if (count != _waitingQueueCount) {
          setState(() => _waitingQueueCount = count);
        }
      }, onError: (_) {});
    } catch (_) {}

    // 2. Live Pending Bookings count (HTTP fallback + Realtime stream + sertakan holding yang sudah paid!)
    int countActiveBookings(List<dynamic> rows) {
      return rows.where((b) {
        if (b is! Map) return false;
        final st = (b['status'] ?? '').toString().toLowerCase();
        final meta = b['booking_metadata'] is Map ? b['booking_metadata'] as Map : const {};
        final paySt = (meta['payment_status'] ?? '').toString().toLowerCase();
        if (paySt == 'paid' && st != 'completed' && st != 'cancelled') return true;
        if (st != 'pending' && st != 'confirmed' && st != 'in_progress') return false;
        return paySt != 'pending';
      }).length;
    }

    db
        .from('bookings')
        .select('id, status, booking_metadata')
        .eq('business_id', businessId)
        .limit(120)
        .then((rows) {
      if (!mounted) return;
      final count = countActiveBookings(rows as List);
      if (count != _pendingBookingsCount) {
        setState(() => _pendingBookingsCount = count);
      }
    }).catchError((_) {});

    _bookingSub?.cancel();
    try {
      _bookingSub = db
          .from('bookings')
          .stream(primaryKey: ['id'])
          .eq('business_id', businessId)
          .listen((rows) {
        if (!mounted) return;
        final count = countActiveBookings(rows);
        if (count != _pendingBookingsCount) {
          setState(() => _pendingBookingsCount = count);
        }
      }, onError: (_) {});
    } catch (_) {}

    // 3. Live Active Orders & Kitchen/Prep Tickets counts
    _ordersSub?.cancel();
    try {
      _ordersSub = db
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('business_id', businessId)
          .listen((rows) {
        if (!mounted) return;
        int activeOrders = 0;
        int activePrep = 0;
        for (final o in rows) {
          final st = (o['status'] ?? '').toString().toLowerCase();
          final paySt = (o['payment_status'] ?? '').toString().toLowerCase();
          final src = (o['source'] ?? '').toString().toLowerCase();
          if (src != 'pos' && paySt == 'pending') continue;
          if (st == 'pending' ||
              st == 'preparing' ||
              st == 'in_progress' ||
              st == 'ready' ||
              st == 'disputed') {
            activeOrders++;
          }
          if (st == 'pending' || st == 'preparing') {
            activePrep++;
          }
        }
        if (activeOrders != _activeOrdersCount || activePrep != _activePrepCount) {
          setState(() {
            _activeOrdersCount = activeOrders;
            _activePrepCount = activePrep;
          });
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  void _selectMode(StoreHubMode mode) {
    if (_activeMode == mode) return;
    HapticFeedback.selectionClick();
    setState(() {
      _activeMode = mode;
      _activatedModes.add(mode);
    });
  }

  Future<bool> _persistModes({
    required bool ordersTab,
    required bool pos,
    required bool walkIn,
    required bool booking,
    required bool kds,
  }) async {
    final profile = BusinessService.cachedProfile;
    final bizId = _businessId ?? profile?['id']?.toString();
    if (bizId == null || bizId.isEmpty) return false;

    final existingSettings = profile?['settings'] is Map
        ? Map<String, dynamic>.from(profile!['settings'] as Map)
        : <String, dynamic>{};
    final existingOp = existingSettings['operating_hours'] is Map
        ? Map<String, dynamic>.from(existingSettings['operating_hours'] as Map)
        : <String, dynamic>{};

    final modesList = <String>[
      if (walkIn) 'walkin',
      if (booking) 'booking',
      if (ordersTab || kds) 'order',
    ];

    final updatedOp = <String, dynamic>{
      ...existingOp,
      'service_modes': modesList,
      'enable_orders_tab': ordersTab,
      'enable_pos': _coreMode == StoreHubMode.pos ? true : pos,
      'enable_walkin': walkIn,
      'enable_booking': _coreMode == StoreHubMode.booking ? true : booking,
      'enable_kds': kds,
      'enable_order': ordersTab || kds,
    };

    try {
      await _businessService.saveBusinessSettings(bizId, {
        'operating_hours': updatedOp,
      });
      await _businessService.getBusinessProfile(forceRefresh: true);
      return true;
    } catch (e) {
      debugPrint('[StoreHubPage] Failed updating modes: $e');
      return false;
    }
  }

  void _openStoreModesSheet() {
    HapticFeedback.lightImpact();
    bool ordersTab = _enableOrdersTab;
    bool pos = _enablePos;
    bool walkIn = _enableWalkIn;
    bool booking = _enableBooking;
    bool kds = _enableKds;
    bool saving = false;

    showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Future<void> toggleMode({
              bool? nextOrdersTab,
              bool? nextPos,
              bool? nextWalkIn,
              bool? nextBooking,
              bool? nextKds,
            }) async {
              if (saving) return;
              setSheet(() {
                if (nextOrdersTab != null) ordersTab = nextOrdersTab;
                if (nextPos != null) pos = nextPos;
                if (nextWalkIn != null) walkIn = nextWalkIn;
                if (nextBooking != null) booking = nextBooking;
                if (nextKds != null) kds = nextKds;
                saving = true;
              });

              final ok = await _persistModes(
                ordersTab: ordersTab,
                pos: pos,
                walkIn: walkIn,
                booking: booking,
                kds: kds,
              );

              if (!ctx.mounted) return;
              setSheet(() => saving = false);
              if (ok) {
                showGlassToast(
                  ctx,
                  'store_hub.mode_updated_toast'.tr(),
                  customColor: const Color(0xFF10B981),
                );
              } else {
                showGlassToast(
                  ctx,
                  'store_hub.mode_update_error'.tr(),
                  isError: true,
                );
              }
            }

            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final bottomInset = MediaQuery.paddingOf(ctx).bottom;
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
              ),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
                    blurRadius: 32,
                    offset: const Offset(0, -8),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset > 0 ? 18 : 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Drag handle
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.handleColor(isDark),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Header
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF42A5F5), Color(0xFF6366F1)],
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            alignment: Alignment.center,
                            child: const HugeIcon(
                              icon: HugeIcons.strokeRoundedStore01,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'store_hub.sheet_title'.tr(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'store_hub.sheet_subtitle'.tr(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (saving)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF42A5F5),
                              ),
                            )
                          else
                            IconButton(
                              onPressed: () => Navigator.pop(ctx),
                              icon: HugeIcon(
                                icon: HugeIcons.strokeRoundedCancel01,
                                color: NgamSurfaceTokens.iconMuted(isDark),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Section 1: Active Operation Modes
                      Text(
                        'store_hub.active_modes_section'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Orders Tab Toggle
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedInvoice01,
                        accent: const Color(0xFF3B82F6),
                        title: 'store_hub.orders_mode_title'.tr(),
                        subtitle: 'store_hub.orders_mode_desc'.tr(),
                        value: ordersTab,
                        onChanged: (v) => toggleMode(nextOrdersTab: v),
                      ),
                      const SizedBox(height: 8),

                      // Bookings Card (TERAS for Sports/Stay/Salon/Clinic/Workshop/Services; toggleable for F&B/Retail)
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedCalendar03,
                        accent: const Color(0xFF10B981),
                        title: 'store_hub.booking_mode_title'.tr(),
                        subtitle: 'store_hub.booking_mode_desc'.tr(),
                        value: _coreMode == StoreHubMode.booking ? true : booking,
                        lockedBadge: _coreMode == StoreHubMode.booking
                            ? 'store_hub.always_on_badge'.tr()
                            : null,
                        onChanged: _coreMode == StoreHubMode.booking
                            ? null
                            : (v) => toggleMode(nextBooking: v),
                      ),
                      const SizedBox(height: 8),

                      // POS Card (TERAS for F&B/Retail; toggleable for Booking-core businesses)
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedShoppingBag01,
                        accent: const Color(0xFF42A5F5),
                        title: 'store_hub.pos_always_on_title'.tr(),
                        subtitle: 'store_hub.pos_always_on_desc'.tr(),
                        value: _coreMode == StoreHubMode.pos ? true : pos,
                        lockedBadge: _coreMode == StoreHubMode.pos
                            ? 'store_hub.always_on_badge'.tr()
                            : null,
                        onChanged: _coreMode == StoreHubMode.pos
                            ? null
                            : (v) => toggleMode(nextPos: v),
                      ),
                      const SizedBox(height: 8),

                      // Walk-In Queue Toggle
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedTicket01,
                        accent: const Color(0xFFF59E0B),
                        title: 'store_hub.walkin_mode_title'.tr(),
                        subtitle: 'store_hub.walkin_mode_desc'.tr(),
                        value: walkIn,
                        onChanged: (v) => toggleMode(nextWalkIn: v),
                      ),
                      // Live Prep / KDS Toggle (hidden for Stay/Pet Hotel/Sports Courts unless already enabled)
                      if (_caps.showKdsModeOption || kds) ...[
                        const SizedBox(height: 8),
                        _buildModeToggleCard(
                          isDark: isDark,
                          icon: HugeIcons.strokeRoundedTask01,
                          accent: const Color(0xFFA855F7),
                          title: 'store_hub.kds_mode_title'.tr(),
                          subtitle: 'store_hub.kds_mode_desc'.tr(),
                          value: kds,
                          onChanged: (v) => toggleMode(nextKds: v),
                        ),
                      ],

                      const SizedBox(height: 20),

                      // Section 2: Quick Store Tools
                      Text(
                        'store_hub.quick_tools_section'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 10),

                      LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth >= 480 ? 3 : 2;
                          const spacing = 10.0;
                          final itemW = (c.maxWidth - (spacing * (cols - 1))) / cols;
                          final primaryTool = _caps.isPetHotel
                              ? (
                                  icon: HugeIcons.strokeRoundedHome01,
                                  label: 'store_hub.tool_pet_cabins'.tr(),
                                  color: const Color(0xFF8B5CF6),
                                  route: '/stay-rooms-management',
                                )
                              : _caps.isStayOrPetHotel
                                  ? (
                                      icon: _caps.isWholeUnitStay
                                          ? HugeIcons.strokeRoundedHome01
                                          : HugeIcons.strokeRoundedHotel01,
                                      label: _caps.isWholeUnitStay
                                          ? 'store_hub.tool_stay_units'.tr()
                                          : 'store_hub.tool_stay_rooms'.tr(),
                                      color: const Color(0xFF8B5CF6),
                                      route: '/stay-rooms-management',
                                    )
                                  : _caps.isSportsCourts
                                      ? (
                                          icon: HugeIcons.strokeRoundedFootballPitch,
                                          label: 'store_hub.tool_courts'.tr(),
                                          color: const Color(0xFF10B981),
                                          route: '/courts-management',
                                        )
                                      : _caps.isAppointmentService
                                          ? (
                                              icon: HugeIcons.strokeRoundedSparkles,
                                              label: 'store_hub.tool_services'.tr(),
                                              color: const Color(0xFF38BDF8),
                                              route: '/services-management',
                                            )
                                          : (
                                              icon: HugeIcons.strokeRoundedPackage,
                                              label: 'store_hub.tool_catalogue'.tr(),
                                              color: const Color(0xFF38BDF8),
                                              route: '/product-catalogue',
                                            );

                          final tools = <({dynamic icon, String label, Color color, String route})>[
                            primaryTool,
                            (
                              icon: HugeIcons.strokeRoundedQrCode,
                              label: 'store_hub.tool_qr'.tr(),
                              color: const Color(0xFFEC4899),
                              route: '/qr-generator',
                            ),
                            if (walkIn)
                              (
                                icon: HugeIcons.strokeRoundedTv01,
                                label: 'store_hub.tool_tv'.tr(),
                                color: const Color(0xFFF59E0B),
                                route: '/queue/tv',
                              ),
                            if (_caps.showCashDrawerQuickAction || pos)
                              (
                                icon: HugeIcons.strokeRoundedMoneyBag02,
                                label: 'store_hub.tool_cash_drawer'.tr(),
                                color: const Color(0xFF10B981),
                                route: '/cash-drawer',
                              ),
                            if (_caps.isFnb || _caps.isRetail || ordersTab || pos)
                              (
                                icon: HugeIcons.strokeRoundedPackageDelivered,
                                label: 'store_hub.tool_inventory'.tr(),
                                color: const Color(0xFF8B5CF6),
                                route: '/inventory',
                              ),
                            if (_caps.isBookingCore)
                              (
                                icon: HugeIcons.strokeRoundedClock01,
                                label: 'store_hub.tool_hours'.tr(),
                                color: const Color(0xFF26C6DA),
                                route: '/operating-hours',
                              ),
                            (
                              icon: HugeIcons.strokeRoundedStore01,
                              label: 'store_hub.tool_store_profile'.tr(),
                              color: const Color(0xFF6366F1),
                              route: '/business-profile',
                            ),
                          ];

                          return Wrap(
                            spacing: spacing,
                            runSpacing: spacing,
                            children: tools.map((t) {
                              final toolColor = NgamSurfaceTokens.readableAccent(t.color, isDark);
                              return SizedBox(
                                width: itemW,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      context.push(t.route);
                                    },
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: NgamSurfaceTokens.subCardBg(isDark),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: NgamSurfaceTokens.border(isDark),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              color: toolColor.withValues(alpha: isDark ? 0.16 : 0.12),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            alignment: Alignment.center,
                                            child: HugeIcon(
                                              icon: t.icon,
                                              color: toolColor,
                                              size: 17,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              t.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: NgamSurfaceTokens.textPrimary(isDark),
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModeToggleCard({
    required bool isDark,
    required dynamic icon,
    required Color accent,
    required String title,
    required String subtitle,
    required bool value,
    String? lockedBadge,
    ValueChanged<bool>? onChanged,
  }) {
    final effAccent = NgamSurfaceTokens.readableAccent(accent, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: value
            ? effAccent.withValues(alpha: isDark ? 0.09 : 0.07)
            : NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: value
              ? effAccent.withValues(alpha: isDark ? 0.35 : 0.28)
              : NgamSurfaceTokens.border(isDark),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: effAccent.withValues(alpha: value ? (isDark ? 0.22 : 0.14) : 0.09),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: HugeIcon(
              icon: icon,
              color: value ? effAccent : NgamSurfaceTokens.iconMuted(isDark),
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (lockedBadge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: effAccent.withValues(alpha: isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: effAccent.withValues(alpha: 0.35)),
              ),
              child: Text(
                lockedBadge,
                style: TextStyle(
                  color: effAccent,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            )
          else
            NgamSwitch(
              value: value,
              onChanged: onChanged,
              activeColor: accent,
            ),
        ],
      ),
    );
  }

  String _modeLabel(StoreHubMode mode) {
    switch (mode) {
      case StoreHubMode.orders:
        return 'store_hub.mode_orders'.tr();
      case StoreHubMode.pos:
        return 'store_hub.mode_pos'.tr();
      case StoreHubMode.queue:
        return 'store_hub.mode_queue'.tr();
      case StoreHubMode.booking:
        return 'store_hub.mode_booking'.tr();
      case StoreHubMode.kds:
        return _isFnb
            ? 'store_hub.mode_kds_fnb'.tr()
            : 'store_hub.mode_kds_board'.tr();
    }
  }

  int _modeBadgeCount(StoreHubMode mode) {
    switch (mode) {
      case StoreHubMode.orders:
        return _activeOrdersCount;
      case StoreHubMode.pos:
        return 0;
      case StoreHubMode.queue:
        return _waitingQueueCount;
      case StoreHubMode.booking:
        return _pendingBookingsCount;
      case StoreHubMode.kds:
        return _activePrepCount;
    }
  }

  Widget _buildModeSwitcherBar(List<StoreHubMode> modes) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? const Color(0xFF42A5F5) : const Color(0xFF2196F3);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: NgamSurfaceTokens.divider(isDark),
            width: 1.0,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: modes.map((mode) {
                  final isSelected = mode == _activeMode;
                  final badge = _modeBadgeCount(mode);

                  return Padding(
                    padding: const EdgeInsets.only(right: 20),
                    child: GestureDetector(
                      onTap: () => _selectMode(mode),
                      behavior: HitTestBehavior.opaque,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.only(top: 6, bottom: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: isSelected
                                  ? activeColor
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _modeLabel(mode),
                              style: TextStyle(
                                color: isSelected
                                    ? activeColor
                                    : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 13.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            if (badge > 0) ...[
                              const SizedBox(width: 5),
                              Text(
                                badge > 99 ? '99+' : '$badge',
                                style: TextStyle(
                                  color: isSelected
                                      ? activeColor.withValues(alpha: 0.85)
                                      : NgamSurfaceTokens.textMuted(isDark),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Compact Store Modes & Quick Tools trigger button
          Tooltip(
            message: 'store_hub.configure_modes'.tr(),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _openStoreModesSheet,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedSlidersHorizontal,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modes = _availableModes;
    final currentIndex = modes.indexOf(_activeMode).clamp(0, modes.length - 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildModeSwitcherBar(modes),
        const SizedBox(height: 10),
        Expanded(
          child: IndexedStack(
            index: currentIndex,
            children: modes.map((mode) {
              if (!_activatedModes.contains(mode)) {
                return const SizedBox.shrink();
              }
              switch (mode) {
                case StoreHubMode.orders:
                  return const OrdersPage(isEmbedded: true);
                case StoreHubMode.pos:
                  return const PosPage();
                case StoreHubMode.queue:
                  return const QueuePage(isEmbedded: true);
                case StoreHubMode.booking:
                  return const AppointmentsPage(isEmbedded: true);
                case StoreHubMode.kds:
                  return const KdsPage(isEmbedded: true);
              }
            }).toList(),
          ),
        ),
      ],
    );
  }
}
