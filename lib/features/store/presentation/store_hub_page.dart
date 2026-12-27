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
import '../../pos/presentation/pos_page.dart';
import '../../queue/presentation/queue_page.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';
import '../../../widgets/glass_bottom_sheet.dart';

/// StoreHubPage ("Kedai" / "Store")
/// Unified, mode-adaptive operations workspace for Ngam Business.
/// Automatically surfaces only the operation modes enabled by the merchant
/// (POS Counter, Walk-In Queue, Bookings, Live Prep Board / Kitchen KDS),
/// with live real-time badge counts, zero-lag IndexedStack state preservation,
/// and a 1-tap Store Modes & Quick Tools glass control sheet.
enum _StoreMode { pos, queue, booking, kds }

class StoreHubPage extends StatefulWidget {
  const StoreHubPage({super.key});

  @override
  State<StoreHubPage> createState() => _StoreHubPageState();
}

class _StoreHubPageState extends State<StoreHubPage> {
  final BusinessService _businessService = BusinessService();

  bool _enablePos = true;
  bool _enableWalkIn = false;
  bool _enableBooking = false;
  bool _enableOrder = true;
  bool _isFnb = false;
  String? _businessId;

  _StoreMode _coreMode = _StoreMode.pos;
  _StoreMode _activeMode = _StoreMode.pos;
  final Set<_StoreMode> _activatedModes = {_StoreMode.pos};

  // Live operational badge counters
  int _waitingQueueCount = 0;
  int _pendingBookingsCount = 0;
  int _activePrepCount = 0;

  StreamSubscription<List<Map<String, dynamic>>>? _queueSub;
  StreamSubscription<List<Map<String, dynamic>>>? _bookingSub;
  StreamSubscription<List<Map<String, dynamic>>>? _prepSub;

  @override
  void initState() {
    super.initState();
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    _syncFromProfile(BusinessService.cachedProfile);
    _bootstrapProfile();
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    _queueSub?.cancel();
    _bookingSub?.cancel();
    _prepSub?.cancel();
    super.dispose();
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

    bool walkIn = false;
    bool booking = false;
    bool order = true;
    bool hasExplicit = false;

    String? granularType = profile['business_type']?.toString();
    final settings = profile['settings'];
    if (settings is Map) {
      final op = settings['operating_hours'];
      if (op is Map) {
        granularType ??= op['business_type']?.toString();
        if (op['service_modes'] is List) {
          hasExplicit = true;
          final modes = (op['service_modes'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList();
          walkIn = modes.contains('walkin');
          booking = modes.contains('booking');
          order = modes.contains('order');
        } else if (op.containsKey('enable_walkin') ||
            op.containsKey('enable_booking') ||
            op.containsKey('enable_order')) {
          hasExplicit = true;
          walkIn = op['enable_walkin'] == true;
          booking = op['enable_booking'] == true;
          order = op['enable_order'] == true;
        }
      }
    }

    if (!hasExplicit) {
      final rec = BusinessTypeCatalog.recommendedServiceModes(granularType);
      walkIn = rec.walkIn;
      booking = rec.booking;
      order = rec.order;
    }

    final coreMode = _resolveCoreMode(profile, granularType);
    bool pos = true;
    final rawSettings = profile['settings'];
    if (rawSettings is Map && rawSettings['operating_hours'] is Map) {
      final opMap = rawSettings['operating_hours'] as Map;
      if (opMap.containsKey('enable_pos')) {
        pos = opMap['enable_pos'] == true;
      }
    }
    if (coreMode == _StoreMode.pos) pos = true;
    if (coreMode == _StoreMode.booking) booking = true;

    final isFnb = BusinessIndustryHelper.isFnbFromProfile(profile);
    final bizId = profile['id']?.toString();

    final needsResub = bizId != null && bizId.isNotEmpty && bizId != _businessId;

    setState(() {
      _coreMode = coreMode;
      _enablePos = pos;
      _enableWalkIn = walkIn;
      _enableBooking = booking;
      _enableOrder = order;
      _isFnb = isFnb;
      _businessId = bizId;

      final available = _availableModes;
      if (!available.contains(_activeMode) || needsResub) {
        _activeMode = available.first;
        _activatedModes.add(_activeMode);
      }
    });

    if (needsResub) {
      _subscribeLiveBadges(bizId);
    }
  }

  /// Tentukan mod TERAS berdasarkan kategori induk (parent category) perniagaan.
  /// Perniagaan berasaskan tempahan/servis (Sukan, Penginapan, Salun/Spa, Klinik, Bengkel, Haiwan, Studio, dll.)
  /// menjadikan Tempahan & Temujanji sebagai TERAS; F&B dan Runcit mengekalkan POS sebagai TERAS.
  _StoreMode _resolveCoreMode(Map<String, dynamic> profile, String? granularType) {
    final blob = [
      profile['business_industry'],
      profile['category'],
      profile['business_type'],
      granularType,
    ].where((e) => e != null).map((e) => e.toString().toLowerCase()).join(' ');

    if (BusinessIndustryHelper.isFnbFromProfile(profile)) {
      return _StoreMode.pos;
    }

    const bookingParentKeywords = [
      'sport', 'futsal', 'badminton', 'court', 'gym', 'fitness', 'pickleball',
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
      if (blob.contains(kw)) return _StoreMode.booking;
    }
    return _StoreMode.pos;
  }

  List<_StoreMode> get _availableModes {
    final ordered = <_StoreMode>[
      if (_enablePos) _StoreMode.pos,
      if (_enableWalkIn) _StoreMode.queue,
      if (_enableBooking) _StoreMode.booking,
      if (_enableOrder) _StoreMode.kds,
    ];
    if (ordered.contains(_coreMode)) {
      ordered.remove(_coreMode);
      ordered.insert(0, _coreMode);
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

    // 3. Live Active Prep / Kitchen Tickets count (pending + preparing)
    _prepSub?.cancel();
    try {
      _prepSub = db
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('business_id', businessId)
          .listen((rows) {
        if (!mounted) return;
        final count = rows.where((o) {
          final st = (o['status'] ?? '').toString().toLowerCase();
          if (st != 'pending' && st != 'preparing') return false;
          final paySt = (o['payment_status'] ?? '').toString().toLowerCase();
          final src = (o['source'] ?? '').toString().toLowerCase();
          if (src != 'pos' && paySt == 'pending') return false;
          return true;
        }).length;
        if (count != _activePrepCount) {
          setState(() => _activePrepCount = count);
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  void _selectMode(_StoreMode mode) {
    if (_activeMode == mode) return;
    HapticFeedback.selectionClick();
    setState(() {
      _activeMode = mode;
      _activatedModes.add(mode);
    });
  }

  Future<bool> _persistModes({
    required bool pos,
    required bool walkIn,
    required bool booking,
    required bool order,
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
      if (order) 'order',
    ];

    final updatedOp = <String, dynamic>{
      ...existingOp,
      'service_modes': modesList,
      'enable_pos': _coreMode == _StoreMode.pos ? true : pos,
      'enable_walkin': walkIn,
      'enable_booking': _coreMode == _StoreMode.booking ? true : booking,
      'enable_order': order,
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
    bool pos = _enablePos;
    bool walkIn = _enableWalkIn;
    bool booking = _enableBooking;
    bool order = _enableOrder;
    bool saving = false;

    showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Future<void> toggleMode({
              bool? nextPos,
              bool? nextWalkIn,
              bool? nextBooking,
              bool? nextOrder,
            }) async {
              if (saving) return;
              setSheet(() {
                if (nextPos != null) pos = nextPos;
                if (nextWalkIn != null) walkIn = nextWalkIn;
                if (nextBooking != null) booking = nextBooking;
                if (nextOrder != null) order = nextOrder;
                saving = true;
              });

              final ok = await _persistModes(
                pos: pos,
                walkIn: walkIn,
                booking: booking,
                order: order,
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

                      // POS Card (TERAS for F&B/Retail; toggleable for Booking-core businesses)
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedShoppingBag01,
                        accent: const Color(0xFF42A5F5),
                        title: 'store_hub.pos_always_on_title'.tr(),
                        subtitle: 'store_hub.pos_always_on_desc'.tr(),
                        value: _coreMode == _StoreMode.pos ? true : pos,
                        lockedBadge: _coreMode == _StoreMode.pos
                            ? 'store_hub.always_on_badge'.tr()
                            : null,
                        onChanged: _coreMode == _StoreMode.pos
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
                      const SizedBox(height: 8),

                      // Bookings Card (TERAS for Sports/Stay/Salon/Clinic/Workshop/Services; toggleable for F&B/Retail)
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedCalendar03,
                        accent: const Color(0xFF10B981),
                        title: 'store_hub.booking_mode_title'.tr(),
                        subtitle: 'store_hub.booking_mode_desc'.tr(),
                        value: _coreMode == _StoreMode.booking ? true : booking,
                        lockedBadge: _coreMode == _StoreMode.booking
                            ? 'store_hub.always_on_badge'.tr()
                            : null,
                        onChanged: _coreMode == _StoreMode.booking
                            ? null
                            : (v) => toggleMode(nextBooking: v),
                      ),
                      const SizedBox(height: 8),

                      // Live Prep / KDS Toggle
                      _buildModeToggleCard(
                        isDark: isDark,
                        icon: HugeIcons.strokeRoundedTask01,
                        accent: const Color(0xFFA855F7),
                        title: 'store_hub.order_mode_title'.tr(),
                        subtitle: 'store_hub.order_mode_desc'.tr(),
                        value: order,
                        onChanged: (v) => toggleMode(nextOrder: v),
                      ),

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
                          final tools = <({dynamic icon, String label, Color color, String route})>[
                            (
                              icon: HugeIcons.strokeRoundedPackage,
                              label: 'store_hub.tool_catalogue'.tr(),
                              color: const Color(0xFF38BDF8),
                              route: '/product-catalogue',
                            ),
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
                            (
                              icon: HugeIcons.strokeRoundedMoneyBag02,
                              label: 'store_hub.tool_cash_drawer'.tr(),
                              color: const Color(0xFF10B981),
                              route: '/cash-drawer',
                            ),
                            (
                              icon: HugeIcons.strokeRoundedPackageDelivered,
                              label: 'store_hub.tool_inventory'.tr(),
                              color: const Color(0xFF8B5CF6),
                              route: '/inventory',
                            ),
                            (
                              icon: HugeIcons.strokeRoundedClock01,
                              label: 'store_hub.tool_profile'.tr(),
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
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeTrackColor: accent,
              activeThumbColor: Colors.white,
            ),
        ],
      ),
    );
  }

  String _modeLabel(_StoreMode mode) {
    switch (mode) {
      case _StoreMode.pos:
        return 'store_hub.mode_pos'.tr();
      case _StoreMode.queue:
        return 'store_hub.mode_queue'.tr();
      case _StoreMode.booking:
        return 'store_hub.mode_booking'.tr();
      case _StoreMode.kds:
        return _isFnb
            ? 'store_hub.mode_kds_fnb'.tr()
            : 'store_hub.mode_kds_board'.tr();
    }
  }

  dynamic _modeIcon(_StoreMode mode) {
    switch (mode) {
      case _StoreMode.pos:
        return HugeIcons.strokeRoundedShoppingBag01;
      case _StoreMode.queue:
        return HugeIcons.strokeRoundedTicket01;
      case _StoreMode.booking:
        return HugeIcons.strokeRoundedCalendar03;
      case _StoreMode.kds:
        return HugeIcons.strokeRoundedTask01;
    }
  }

  List<Color> _modeGradient(_StoreMode mode) {
    switch (mode) {
      case _StoreMode.pos:
        return const [Color(0xFF42A5F5), Color(0xFF3B82F6)];
      case _StoreMode.queue:
        return const [Color(0xFFF59E0B), Color(0xFFEA580C)];
      case _StoreMode.booking:
        return const [Color(0xFF10B981), Color(0xFF0D9488)];
      case _StoreMode.kds:
        return const [Color(0xFFA855F7), Color(0xFFEC4899)];
    }
  }

  int _modeBadgeCount(_StoreMode mode) {
    switch (mode) {
      case _StoreMode.pos:
        return 0;
      case _StoreMode.queue:
        return _waitingQueueCount;
      case _StoreMode.booking:
        return _pendingBookingsCount;
      case _StoreMode.kds:
        return _activePrepCount;
    }
  }

  Widget _buildModeSwitcherBar(List<_StoreMode> modes) {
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
                case _StoreMode.pos:
                  return const PosPage();
                case _StoreMode.queue:
                  return const QueuePage(isEmbedded: true);
                case _StoreMode.booking:
                  return const AppointmentsPage(isEmbedded: true);
                case _StoreMode.kds:
                  return const KdsPage(isEmbedded: true);
              }
            }).toList(),
          ),
        ),
      ],
    );
  }
}
