import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/r2_storage_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../shared/widgets/unified_block_dates_sheet.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../../widgets/ngam_switch.dart';
import '../data/business_service.dart';
import '../models/stay_profile_config.dart';

/// Standalone route wrapper for `/stay-rooms-management`.
class StayRoomsManagementPage extends StatefulWidget {
  const StayRoomsManagementPage({super.key});

  @override
  State<StayRoomsManagementPage> createState() =>
      _StayRoomsManagementPageState();
}

class _StayRoomsManagementPageState extends State<StayRoomsManagementPage> {
  final _bodyKey = GlobalKey<StayRoomsManagementBodyState>();
  StayProfileConfig _profile = StayProfileConfig.homestay;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final scaffoldBg = NgamSurfaceTokens.scaffoldBg(isDark);
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: scaffoldBg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _profile.accentColor,
        foregroundColor: Colors.white,
        elevation: 4,
        onPressed: () => _bodyKey.currentState?.openRoomEditor(),
        icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01),
        label: Text(
          _profile.addBtnKey.tr(),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: StayRoomsManagementBody(
              key: _bodyKey,
              padding: EdgeInsets.fromLTRB(
                16,
                topInset + 72,
                16,
                104 + bottomInset,
              ),
              onProfileLoaded: (p) {
                if (mounted && p.kind != _profile.kind) {
                  setState(() => _profile = p);
                }
              },
            ),
          ),
          // Soft top scrim so scrolling room cards dissolve cleanly under the floating glass header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + 72,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.58, 1.0],
                    colors: [
                      scaffoldBg.withValues(alpha: 0.94),
                      scaffoldBg.withValues(alpha: 0.65),
                      scaffoldBg.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Floating Ngam Glassmorphism Top Bar
          Positioned(
            top: topInset + 10,
            left: 16,
            right: 16,
            child: Row(
              children: [
                GlassNavButton.back(
                  context: context,
                  onBack: () => context.pop(),
                  isDark: isDark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassTitlePill(
                    title: _profile.pageTitleKey.tr(),
                    subtitle: _profile.pageSubtitleKey.tr(),
                    isDark: isDark,
                    centerTitle: false,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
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

/// Unified Stay Units / Rooms / Cabins manager — embedded inside `ServicesManagementPage`
/// for all overnight accommodation businesses (`homestay`, `hotel`, `resort`,
/// `chalet`, `roomstay`, `glamping`, `pet_hotel`).
class StayRoomsManagementBody extends StatefulWidget {
  final ValueChanged<int>? onRoomsCountChanged;
  final ValueChanged<StayProfileConfig>? onProfileLoaded;
  final StayProfileConfig? initialProfile;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const StayRoomsManagementBody({
    super.key,
    this.onRoomsCountChanged,
    this.onProfileLoaded,
    this.initialProfile,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 96),
    this.footer,
  });

  @override
  State<StayRoomsManagementBody> createState() =>
      StayRoomsManagementBodyState();
}

class StayRoomsManagementBodyState extends State<StayRoomsManagementBody> {
  static const List<String> _checkInOptions = [
    '13:00',
    '14:00',
    '15:00',
    '16:00',
  ];

  static const List<String> _checkOutOptions = [
    '11:00',
    '12:00',
    '13:00',
    '14:00',
  ];

  static const List<String> _petDropOffOptions = [
    '09:00',
    '10:00',
    '11:00',
    '14:00',
  ];

  static const List<String> _petPickUpOptions = [
    '12:00',
    '17:00',
    '18:00',
    '19:00',
  ];

  final _client = Supabase.instance.client;
  final _businessService = BusinessService();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _businessId;
  String _businessName = '';
  String _businessCoverUrl = '';
  late StayProfileConfig _profile;
  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _rooms = [];
  Map<String, dynamic> _cachedCheckinSecrets = {};
  Map<String, dynamic> _cachedRoomSecrets = {};

  Color get _accent => _profile.accentColor;
  Color get _accentDark => _profile.accentSecondary;
  Color get _accentSoft =>
      _profile.isPetHotel ? const Color(0xFFFDE68A) : const Color(0xFFC4B5FD);
  Color _accentText(bool isDark) => isDark ? _accentSoft : _accent;

  bool _isRenderablePhotoUrl(String url) {
    final s = url.trim();
    return s.isNotEmpty &&
        !s.toLowerCase().contains('.r2.cloudflarestorage.com');
  }

  String get _propertyFallbackPhoto {
    if (_isRenderablePhotoUrl(_businessCoverUrl)) return _businessCoverUrl;
    for (final item in _propertyGallery) {
      final url = (item['url'] ?? '').toString().trim();
      if (_isRenderablePhotoUrl(url)) return url;
    }
    return '';
  }

  String _effectiveRoomPhoto(Map<String, dynamic> room) {
    final direct = (room['image_url'] ?? '').toString().trim();
    if (_isRenderablePhotoUrl(direct)) return direct;
    if (room['gallery_urls'] is List) {
      for (final raw in (room['gallery_urls'] as List)) {
        final u = raw.toString().trim();
        if (_isRenderablePhotoUrl(u)) return u;
      }
    }
    return _propertyFallbackPhoto;
  }

  String _displayRoomTitle(Map<String, dynamic> room) {
    final rawName = (room['name'] ?? '').toString().trim();
    final isCustom = room['is_custom_name'] != false;
    final unitMode = (room['unit_mode'] ?? 'room').toString();
    if (!isCustom && unitMode == 'whole_unit') {
      if (_businessName.isNotEmpty) return _businessName;
      return _profile.modeForId(unitMode).labelKey.tr();
    }
    if (rawName.isNotEmpty) return rawName;
    if (_businessName.isNotEmpty) return _businessName;
    return _profile.modeForId(unitMode).labelKey.tr();
  }

  Map<String, dynamic> _deepCopyMap(Map<dynamic, dynamic> src) {
    final out = <String, dynamic>{};
    src.forEach((k, v) {
      final key = k.toString();
      if (v is Map) {
        out[key] = _deepCopyMap(v);
      } else if (v is List) {
        out[key] = v
            .map((e) => e is Map ? _deepCopyMap(e) : e)
            .toList();
      } else {
        out[key] = v;
      }
    });
    return out;
  }

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile ?? StayProfileConfig.homestay;
    loadRooms();
  }

  Future<void> loadRooms() async {
    setState(() => _isLoading = true);
    try {
      final profile = await _businessService.getBusinessProfile(forceRefresh: true);
      if (profile == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _businessId = profile['id']?.toString();
      _businessName = (profile['business_name'] ?? '').toString().trim();
      _businessCoverUrl = (profile['business_cover_url'] ?? '').toString().trim();

      if (_businessId != null) {
        final row = await _client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', _businessId!)
            .maybeSingle();

        if (row != null && row['operating_hours'] is Map) {
          _operatingHours =
              Map<String, dynamic>.from(row['operating_hours'] as Map);
          await _mergeSecretsFromDb(_operatingHours);
          final rawRooms = _operatingHours['rooms'];
          if (rawRooms is List) {
            _rooms = rawRooms
                .whereType<Map>()
                .map((e) => _deepCopyMap(e))
                .toList();
          } else {
            _rooms = [];
          }
        } else {
          _operatingHours = {};
          _rooms = [];
          _cachedCheckinSecrets = {};
          _cachedRoomSecrets = {};
        }

        final resolved = StayProfileConfig.resolve(
              businessType: (_operatingHours['business_type'] ??
                      profile['business_type'])
                  ?.toString(),
              categoryGroup: (_operatingHours['category_group'] ??
                      profile['category_group'])
                  ?.toString(),
              bookingMode: (_operatingHours['booking_mode'] ??
                      profile['booking_mode'])
                  ?.toString(),
              category:
                  (profile['category'] ?? profile['business_category'])
                      ?.toString(),
              industry: (profile['business_industry'] ?? profile['industry'])
                  ?.toString(),
              hasRooms: _rooms.isNotEmpty,
            ) ??
            widget.initialProfile ??
            StayProfileConfig.homestay;

        _profile = resolved;
        widget.onProfileLoaded?.call(resolved);
        widget.onRoomsCountChanged?.call(_rooms.length);
      }
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Strips ALL secret keys (PIN, access_code, main_entrance_code, lockbox, Wi-Fi password)
  /// out of [opHours] without mutating the input map.
  ({
    Map<String, dynamic> cleaned,
    Map<String, dynamic> checkinSecrets,
    Map<String, dynamic> roomSecrets,
  }) _extractAndStripSecrets(Map<String, dynamic> opHours) {
    final cleaned = _deepCopyMap(opHours);
    final checkinSec = <String, dynamic>{};
    final roomSec = <String, dynamic>{};

    if (cleaned['checkin_config'] is Map) {
      final cc = Map<String, dynamic>.from(cleaned['checkin_config'] as Map);
      for (final k in const [
        'main_entrance_code',
        'access_code',
        'lockbox_code',
        'lockbox_location',
        'wifi_password',
      ]) {
        final v = (cc.remove(k) ?? '').toString().trim();
        if (v.isNotEmpty) checkinSec[k] = v;
      }
      if (cc['unlock_before_minutes'] != null) {
        checkinSec['unlock_before_minutes'] = cc['unlock_before_minutes'];
      }
      cleaned['checkin_config'] = cc;
    }

    if (cleaned['rooms'] is List) {
      final cleanRooms = <Map<String, dynamic>>[];
      for (final item in (cleaned['rooms'] as List).whereType<Map>()) {
        final r = _deepCopyMap(item);
        final rid = (r['id'] ?? r['name'] ?? '').toString().trim();
        final rSec = <String, dynamic>{};

        final rawPin = (r.remove('pin') ?? '').toString().trim();
        final rawAccessCode = (r.remove('access_code') ?? '').toString().trim();
        if (rawPin.isNotEmpty) {
          rSec['pin'] = rawPin;
        } else if (rawAccessCode.isNotEmpty) {
          rSec['pin'] = rawAccessCode;
        }
        for (final k in const ['lockbox_code', 'lockbox_location']) {
          final v = (r.remove(k) ?? '').toString().trim();
          if (v.isNotEmpty) rSec[k] = v;
        }

        if (r['unit_list'] is List) {
          final rawUnits = (r['unit_list'] as List).whereType<Map>().toList();
          final cleanUnits = <Map<String, dynamic>>[];
          final uSecMap = <String, dynamic>{};
          for (int idx = 0; idx < rawUnits.length; idx++) {
            final u = _deepCopyMap(rawUnits[idx]);
            final uno = (u['unit_no'] ?? '').toString().trim();
            final unitKey = uno.isNotEmpty ? uno : 'unit_${idx + 1}';
            final uSec = <String, dynamic>{};
            final uPin = (u.remove('pin') ?? '').toString().trim();
            final uAccess = (u.remove('access_code') ?? '').toString().trim();
            if (uPin.isNotEmpty) {
              uSec['pin'] = uPin;
            } else if (uAccess.isNotEmpty) {
              uSec['pin'] = uAccess;
            }
            for (final k in const ['lockbox_code', 'lockbox_location']) {
              final v = (u.remove(k) ?? '').toString().trim();
              if (v.isNotEmpty) uSec[k] = v;
            }
            if (uSec.isNotEmpty) uSecMap[unitKey] = uSec;
            cleanUnits.add(u);
          }
          r['unit_list'] = cleanUnits;
          if (uSecMap.isNotEmpty) rSec['units'] = uSecMap;
        }
        if (rid.isNotEmpty && rSec.isNotEmpty) roomSec[rid] = rSec;
        cleanRooms.add(r);
      }
      cleaned['rooms'] = cleanRooms;
    }

    return (
      cleaned: cleaned,
      checkinSecrets: checkinSec,
      roomSecrets: roomSec,
    );
  }

  /// Asingkan PIN, kod pintu masuk, kod lockbox & kata laluan Wi-Fi daripada operating_hours
  /// supaya tidak terdedah secara awam, dan gabungkan dengan cache rahsia sebelum simpan
  /// dalam jadual `stay_room_secrets` (tanpa memadam rahsia sedia ada semasa simpanan separa).
  Future<Map<String, dynamic>> _stripAndPersistSecrets(
    Map<String, dynamic> opHours, {
    bool replaceCheckinSecrets = false,
    String? replacedRoomId,
    String? removedRoomId,
    bool persistSecrets = true,
  }) async {
    final extracted = _extractAndStripSecrets(opHours);

    if (persistSecrets && _businessId != null) {
      final finalCheckinSec = replaceCheckinSecrets
          ? _deepCopyMap(extracted.checkinSecrets)
          : (<String, dynamic>{
              ..._deepCopyMap(_cachedCheckinSecrets),
              ..._deepCopyMap(extracted.checkinSecrets),
            });

      final finalRoomSec = _deepCopyMap(_cachedRoomSecrets);
      if (removedRoomId != null && removedRoomId.isNotEmpty) {
        finalRoomSec.remove(removedRoomId);
      }
      if (replacedRoomId != null && replacedRoomId.isNotEmpty) {
        if (extracted.roomSecrets.containsKey(replacedRoomId)) {
          finalRoomSec[replacedRoomId] =
              _deepCopyMap(extracted.roomSecrets[replacedRoomId] as Map);
        } else {
          finalRoomSec.remove(replacedRoomId);
        }
      }
      extracted.roomSecrets.forEach((rid, val) {
        if (rid != replacedRoomId && val is Map) {
          finalRoomSec[rid] = _deepCopyMap(val);
        }
      });

      try {
        await _client.from('stay_room_secrets').upsert({
          'business_id': _businessId!,
          'checkin_secrets': finalCheckinSec,
          'room_secrets': finalRoomSec,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
        _cachedCheckinSecrets = finalCheckinSec;
        _cachedRoomSecrets = finalRoomSec;
      } catch (e) {
        debugPrint('[StayRooms] stay_room_secrets upsert notice: $e');
      }
    }
    return extracted.cleaned;
  }

  Future<void> _mergeSecretsFromDb(Map<String, dynamic> opHours) async {
    if (_businessId == null) return;
    _cachedCheckinSecrets = {};
    _cachedRoomSecrets = {};
    try {
      final sec = await _client
          .from('stay_room_secrets')
          .select('checkin_secrets, room_secrets')
          .eq('business_id', _businessId!)
          .maybeSingle();
      if (sec == null) return;
      final cSec = sec['checkin_secrets'] is Map
          ? _deepCopyMap(sec['checkin_secrets'] as Map)
          : <String, dynamic>{};
      final rSec = sec['room_secrets'] is Map
          ? _deepCopyMap(sec['room_secrets'] as Map)
          : <String, dynamic>{};

      _cachedCheckinSecrets = _deepCopyMap(cSec);
      _cachedRoomSecrets = _deepCopyMap(rSec);

      if (cSec.isNotEmpty) {
        final cc = opHours['checkin_config'] is Map
            ? Map<String, dynamic>.from(opHours['checkin_config'] as Map)
            : <String, dynamic>{};
        cc.addAll(cSec);
        opHours['checkin_config'] = cc;
      }

      if (rSec.isNotEmpty && opHours['rooms'] is List) {
        final mergedRooms = <Map<String, dynamic>>[];
        for (final item in (opHours['rooms'] as List).whereType<Map>()) {
          final r = _deepCopyMap(item);
          final rid = (r['id'] ?? r['name'] ?? '').toString().trim();
          final rs = rSec[rid];
          if (rs is Map) {
            for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
              if (rs[k] != null) r[k] = rs[k];
            }
            if (rs['pin'] != null &&
                (r['access_code'] ?? '').toString().trim().isEmpty) {
              r['access_code'] = rs['pin'];
            }
            final uSecMap = rs['units'];
            if (uSecMap is Map && r['unit_list'] is List) {
              final rawUnits = r['unit_list'] as List;
              final mergedUnits = <dynamic>[];
              for (int idx = 0; idx < rawUnits.length; idx++) {
                final uItem = rawUnits[idx];
                if (uItem is! Map) {
                  mergedUnits.add(uItem);
                  continue;
                }
                final u = _deepCopyMap(uItem);
                final uno = (u['unit_no'] ?? '').toString().trim();
                final fallbackKey = 'unit_${idx + 1}';
                final us = (uno.isNotEmpty ? uSecMap[uno] : null) ??
                    uSecMap[fallbackKey];
                if (us is Map) {
                  for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
                    if (us[k] != null) u[k] = us[k];
                  }
                }
                mergedUnits.add(u);
              }
              r['unit_list'] = mergedUnits;
            }
          }
          mergedRooms.add(r);
        }
        opHours['rooms'] = mergedRooms;
      }
    } catch (e) {
      debugPrint('[StayRooms] stay_room_secrets load notice: $e');
    }
  }

  Future<bool> _persistRooms(
    List<Map<String, dynamic>> updated, {
    String? replacedRoomId,
    String? removedRoomId,
  }) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final mergedRaw = _deepCopyMap(_operatingHours);
      mergedRaw['rooms'] = updated.map((e) => _deepCopyMap(e)).toList();
      final merged = await _stripAndPersistSecrets(
        mergedRaw,
        replacedRoomId: replacedRoomId,
        removedRoomId: removedRoomId,
        persistSecrets: true,
      );

      final existing = await _client
          .from('business_settings')
          .select('business_id')
          .eq('business_id', _businessId!)
          .maybeSingle();

      if (existing != null) {
        await _client
            .from('business_settings')
            .update({'operating_hours': merged})
            .eq('business_id', _businessId!);
      } else {
        await _client.from('business_settings').insert({
          'business_id': _businessId!,
          'operating_hours': merged,
        });
      }
      BusinessService.invalidateCache();

      if (mounted) {
        setState(() {
          _operatingHours = merged;
          _rooms = updated;
        });
        widget.onRoomsCountChanged?.call(_rooms.length);
      }
      return true;
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] save error: $e');
      if (mounted) {
        showGlassToast(context, _profile.saveFailedKey.tr(), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Map<String, dynamic> get _checkinConfig {
    final raw = _operatingHours['checkin_config'];
    final base = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    if (_cachedCheckinSecrets.isNotEmpty) {
      base.addAll(_cachedCheckinSecrets);
    }
    return base;
  }

  Future<bool> _persistCheckinConfig(Map<String, dynamic> config) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final mergedRaw = _deepCopyMap(_operatingHours);
      mergedRaw['checkin_config'] = Map<String, dynamic>.from(config);
      final merged = await _stripAndPersistSecrets(
        mergedRaw,
        replaceCheckinSecrets: true,
        persistSecrets: true,
      );

      final existing = await _client
          .from('business_settings')
          .select('business_id')
          .eq('business_id', _businessId!)
          .maybeSingle();

      if (existing != null) {
        await _client
            .from('business_settings')
            .update({'operating_hours': merged})
            .eq('business_id', _businessId!);
      } else {
        await _client.from('business_settings').insert({
          'business_id': _businessId!,
          'operating_hours': merged,
        });
      }
      BusinessService.invalidateCache();

      if (mounted) {
        setState(() => _operatingHours = merged);
        showGlassToast(context, 'checkin_guide.saved_toast'.tr());
      }
      return true;
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] checkin config save error: $e');
      if (mounted) {
        showGlassToast(context, _profile.saveFailedKey.tr(), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openCheckinGuideEditor() async {
    final cfg = _checkinConfig;
    final bool isPet = _profile.isPetHotel;
    String method = (cfg['method'] ?? 'reception').toString();
    if (isPet && method != 'reception' && method != 'meet_host') {
      method = 'reception';
    }
    int unlockBeforeMinutes =
        int.tryParse((cfg['unlock_before_minutes'] ?? '30').toString()) ?? 30;
    final mainEntranceCtrl = TextEditingController(
      text: (cfg['main_entrance_code'] ?? '').toString(),
    );
    final codeCtrl = TextEditingController(text: (cfg['access_code'] ?? '').toString());
    final lockboxCodeCtrl = TextEditingController(
      text: (cfg['lockbox_code'] ?? '').toString(),
    );
    final locCtrl = TextEditingController(text: (cfg['lockbox_location'] ?? '').toString());
    final instCtrl = TextEditingController(text: (cfg['instructions'] ?? '').toString());
    final wifiNameCtrl = TextEditingController(text: (cfg['wifi_name'] ?? '').toString());
    final wifiPassCtrl = TextEditingController(text: (cfg['wifi_password'] ?? '').toString());
    final parkCtrl = TextEditingController(text: (cfg['parking_info'] ?? '').toString());
    final vetContactCtrl = TextEditingController(
      text: (cfg['emergency_vet_info'] ?? '').toString(),
    );

    final methods = isPet
        ? [
            ('reception', 'checkin_guide.pet_method_reception'.tr(), HugeIcons.strokeRoundedStore01),
            ('meet_host', 'checkin_guide.pet_method_curbside'.tr(), HugeIcons.strokeRoundedUserGroup),
          ]
        : [
            ('reception', 'checkin_guide.method_reception'.tr(), HugeIcons.strokeRoundedStore01),
            ('smart_lock', 'checkin_guide.method_smart_lock'.tr(), HugeIcons.strokeRoundedLockPassword),
            ('lockbox', 'checkin_guide.method_lockbox'.tr(), HugeIcons.strokeRoundedKey01),
            ('meet_host', 'checkin_guide.method_meet_host'.tr(), HugeIcons.strokeRoundedUserGroup),
          ];
    final unlockTimings = [
      (0, 'checkin_guide.unlock_immediate'.tr()),
      (30, 'checkin_guide.unlock_30m'.tr()),
      (60, 'checkin_guide.unlock_60m'.tr()),
      (120, 'checkin_guide.unlock_120m'.tr()),
      (1440, 'checkin_guide.unlock_24h'.tr()),
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NgamSurfaceTokens.dialogBg(context.isDarkMode),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
            final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
            final needsCode = !isPet && (method == 'smart_lock' || method == 'lockbox');
            final needsLockboxLoc = !isPet && method == 'lockbox';
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(modalCtx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isPet
                          ? 'checkin_guide.pet_section_title'.tr()
                          : 'checkin_guide.section_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isPet
                          ? 'checkin_guide.pet_section_sub'.tr()
                          : 'checkin_guide.section_sub'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isPet
                          ? 'checkin_guide.pet_method_label'.tr()
                          : 'checkin_guide.method_label'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: methods.map((m) {
                        final active = method == m.$1;
                        return GestureDetector(
                          onTap: () => setModal(() => method = m.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                  : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: active ? _accent : NgamSurfaceTokens.border(isDark),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                HugeIcon(
                                  icon: m.$3,
                                  size: 15,
                                  color: active ? _accentText(isDark) : NgamSurfaceTokens.iconMuted(isDark),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  m.$2,
                                  style: TextStyle(
                                    color: active ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (needsCode) ...[
                      const SizedBox(height: 14),
                      _checkinField(
                        controller: mainEntranceCtrl,
                        label: 'checkin_guide.main_entrance_code_label'.tr(),
                        hint: 'checkin_guide.main_entrance_code_hint'.tr(),
                      ),
                      if (method == 'smart_lock') ...[
                        const SizedBox(height: 12),
                        _checkinField(
                          controller: codeCtrl,
                          label: 'checkin_guide.access_code_label'.tr(),
                          hint: 'checkin_guide.access_code_hint'.tr(),
                        ),
                      ],
                      if (method == 'lockbox') ...[
                        const SizedBox(height: 12),
                        _checkinField(
                          controller: lockboxCodeCtrl,
                          label: 'checkin_guide.lockbox_code_label'.tr(),
                          hint: 'checkin_guide.lockbox_code_hint'.tr(),
                        ),
                      ],
                    ],
                    if (!isPet) ...[
                      const SizedBox(height: 14),
                      Text(
                        'checkin_guide.unlock_timing_label'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: unlockTimings.map((t) {
                          final active = unlockBeforeMinutes == t.$1;
                          return GestureDetector(
                            onTap: () => setModal(() => unlockBeforeMinutes = t.$1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                              decoration: BoxDecoration(
                                color: active
                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active ? _accent : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                t.$2,
                                style: TextStyle(
                                  color: active ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    if (needsLockboxLoc) ...[
                      const SizedBox(height: 12),
                      _checkinField(
                        controller: locCtrl,
                        label: 'checkin_guide.lockbox_loc_label'.tr(),
                        hint: 'checkin_guide.lockbox_loc_hint'.tr(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _checkinField(
                      controller: instCtrl,
                      label: isPet
                          ? 'checkin_guide.pet_instructions_label'.tr()
                          : 'checkin_guide.instructions_label'.tr(),
                      hint: isPet
                          ? 'checkin_guide.pet_instructions_hint'.tr()
                          : 'checkin_guide.instructions_hint'.tr(),
                      maxLines: 3,
                    ),
                    if (!isPet) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _checkinField(
                              controller: wifiNameCtrl,
                              label: 'checkin_guide.wifi_name_label'.tr(),
                              hint: 'Homestay_5G',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _checkinField(
                              controller: wifiPassCtrl,
                              label: 'checkin_guide.wifi_pass_label'.tr(),
                              hint: '••••••••',
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    _checkinField(
                      controller: parkCtrl,
                      label: isPet
                          ? 'checkin_guide.pet_parking_label'.tr()
                          : 'checkin_guide.parking_label'.tr(),
                      hint: isPet
                          ? 'checkin_guide.pet_parking_hint'.tr()
                          : 'checkin_guide.parking_hint'.tr(),
                    ),
                    if (isPet) ...[
                      const SizedBox(height: 12),
                      _checkinField(
                        controller: vetContactCtrl,
                        label: 'checkin_guide.pet_vet_partner_label'.tr(),
                        hint: 'checkin_guide.pet_vet_partner_hint'.tr(),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final payload = <String, dynamic>{
                            'method': method,
                            if (!isPet) ...{
                              'unlock_before_minutes': unlockBeforeMinutes,
                              'main_entrance_code': mainEntranceCtrl.text.trim(),
                              'access_code': codeCtrl.text.trim(),
                              'lockbox_code': lockboxCodeCtrl.text.trim(),
                              'lockbox_location': locCtrl.text.trim(),
                              'wifi_name': wifiNameCtrl.text.trim(),
                              'wifi_password': wifiPassCtrl.text.trim(),
                            } else ...{
                              'emergency_vet_info': vetContactCtrl.text.trim(),
                            },
                            'instructions': instCtrl.text.trim(),
                            'parking_info': parkCtrl.text.trim(),
                            'updated_at': DateTime.now().toIso8601String(),
                          };
                          final ok = await _persistCheckinConfig(payload);
                          if (ok && modalCtx.mounted) {
                            Navigator.of(modalCtx).pop();
                          }
                        },
                        child: Text(
                          'checkin_guide.save_btn'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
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

  Widget _checkinField({
    required TextEditingController controller,
    required String label,
    required String hint,
    int maxLines = 1,
  }) {
    final isDark = context.isDarkMode;
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
        filled: true,
        fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: _accent),
        ),
      ),
    );
  }


  Widget _buildGridTile({
    required dynamic icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
    Gradient? gradient,
    Color? borderColor,
    Widget? trailing,
  }) {
    final isDark = context.isDarkMode;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: gradient == null ? NgamSurfaceTokens.cardBg(isDark) : null,
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: borderColor ?? NgamSurfaceTokens.border(isDark),
          ),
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
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: HugeIcon(icon: icon, color: iconColor, size: 17),
                  ),
                ),
                const Spacer(),
                if (trailing != null)
                  trailing
                else if (onTap != null)
                  HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowRight01,
                      color: NgamSurfaceTokens.textMuted(isDark),
                      size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 13,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopOverviewGrid(int totalUnits, double lowestRate) {
    final photos = _propertyGallery;
    final checkinConfigured =
        (_checkinConfig['method'] ?? '').toString().trim().isNotEmpty;
    final cancelKey =
        (_stayPolicies['cancellation'] ?? 'flexible').toString();

    final bool isSingleWholeUnit = _rooms.length == 1 &&
        totalUnits == 1 &&
        (_rooms.first['unit_mode'] ?? 'room').toString() == 'whole_unit';

    final card1 = _buildGridTile(
      icon: _profile.primaryIcon,
      iconColor: _accent,
      title: isSingleWholeUnit
          ? 'stay_rooms.summary_single_whole_unit'.tr()
          : 'stay_rooms.summary_units_types'
              .tr(args: ['${_rooms.length}', '$totalUnits']),
      subtitle: lowestRate > 0
          ? (isSingleWholeUnit
              ? 'stay_rooms.summary_single_night_rate'
                  .tr(args: [_fmtMoney(lowestRate)])
              : 'stay_rooms.summary_from_night'
                  .tr(args: [_fmtMoney(lowestRate)]))
          : _profile.pageSubtitleKey.tr(),
      gradient: LinearGradient(
        colors: [
          _accent.withValues(alpha: 0.18),
          _accentDark.withValues(alpha: 0.06),
        ],
      ),
      borderColor: _accent.withValues(alpha: 0.34),
      trailing: _isSaving
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _accent,
              ),
            )
          : null,
    );

    final card2 = _buildGridTile(
      icon: _profile.isPetHotel
          ? HugeIcons.strokeRoundedStore01
          : HugeIcons.strokeRoundedKey01,
      iconColor: const Color(0xFF10B981),
      title: _profile.isPetHotel
          ? 'stay_checkin.pet_guide_title'.tr()
          : 'stay_checkin.guide_title'.tr(),
      subtitle: checkinConfigured
          ? 'stay_checkin.edit_btn'.tr()
          : 'stay_checkin.setup_btn'.tr(),
      onTap: _openCheckinGuideEditor,
    );

    final card3 = _buildGridTile(
      icon: HugeIcons.strokeRoundedImage01,
      iconColor: _accent,
      title: 'stay_gallery.card_title'.tr(),
      subtitle: photos.isEmpty
          ? 'stay_gallery.card_subtitle_empty'.tr()
          : 'stay_gallery.card_subtitle_count'.tr(args: ['${photos.length}']),
      onTap: _openPropertyGalleryEditor,
    );

    final card4 = _buildGridTile(
      icon: HugeIcons.strokeRoundedShield01,
      iconColor: _accent,
      title: _profile.isPetHotel
          ? 'stay_policies.pet_card_title'.tr()
          : 'stay_policies.card_title'.tr(),
      subtitle: 'stay_policies.cancel_${cancelKey}_short'.tr(),
      onTap: _openStayPoliciesEditor,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isLandscape = constraints.maxWidth >= 700 ||
              MediaQuery.orientationOf(context) == Orientation.landscape;
          if (isLandscape) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 10),
                  Expanded(child: card2),
                  const SizedBox(width: 10),
                  Expanded(child: card3),
                  const SizedBox(width: 10),
                  Expanded(child: card4),
                ],
              ),
            );
          }
          return Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: card1),
                    const SizedBox(width: 10),
                    Expanded(child: card2),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: card3),
                    const SizedBox(width: 10),
                    Expanded(child: card4),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _fmtMoney(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<void> _toggleRoomActive(int index, bool value) async {
    final updated = _rooms.map((c) => _deepCopyMap(c)).toList();
    updated[index]['is_active'] = value;
    final ok = await _persistRooms(updated);
    if (ok && mounted) {
      showGlassToast(
        context,
        value
            ? _profile.statusActiveToastKey.tr()
            : _profile.statusInactiveToastKey.tr(),
      );
    }
  }

  Future<void> _deleteRoom(int index) async {
    final roomName = (_rooms[index]['name'] ?? '').toString();
    final confirm = await showDialog<bool>(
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
            _profile.deleteTitleKey.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            _profile.deleteConfirmKey.tr(args: [roomName]),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('common.delete'.tr()),
            ),
          ],
        );
      },
    );
    if (confirm != true) return;
    final deletedRoom = _deepCopyMap(_rooms[index]);
    final deletedRoomId = (deletedRoom['id'] ?? deletedRoom['name'] ?? '').toString().trim();
    final updated = _rooms.map((c) => _deepCopyMap(c)).toList()
      ..removeAt(index);
    final ok = await _persistRooms(updated, removedRoomId: deletedRoomId);
    if (ok) {
      // Bersihkan gambar unit & bilik anak di Cloudflare R2 secara latar belakang
      final urls = <String>[];
      void collectFromMap(Map<String, dynamic> m) {
        for (final k in const ['image_url', 'cover_url', 'photo_url']) {
          final v = m[k]?.toString() ?? '';
          if (v.isNotEmpty) urls.add(v);
        }
        for (final k in const ['photos', 'gallery', 'gallery_urls', 'image_urls', 'extra_photos']) {
          final list = m[k];
          if (list is List) {
            for (final item in list) {
              if (item is String && item.isNotEmpty) urls.add(item);
              if (item is Map && item['url'] != null) urls.add(item['url'].toString());
            }
          }
        }
      }

      collectFromMap(deletedRoom);
      final childRooms = deletedRoom['child_rooms'] ?? deletedRoom['bedrooms_list'];
      if (childRooms is List) {
        for (final cr in childRooms.whereType<Map>()) {
          collectFromMap(Map<String, dynamic>.from(cr));
        }
      }
      if (urls.isNotEmpty) {
        R2StorageService().deleteMediaBatch(urls);
      }

      if (mounted) {
        showGlassToast(context, _profile.deletedToastKey.tr());
      }
    }
  }

  String _defaultRateText(String mode) {
    switch (mode) {
      case 'whole_unit':
        return '280';
      case 'pet_suite':
        return '120';
      case 'pet_cabin':
        return '55';
      default:
        return '150';
    }
  }

  int _defaultCapacity(String mode) {
    switch (mode) {
      case 'whole_unit':
        return 8;
      case 'pet_suite':
        return 4;
      case 'pet_cabin':
        return 2;
      default:
        return 2;
    }
  }

  int _defaultUnitsCount(String mode) {
    switch (mode) {
      case 'whole_unit':
        return 1;
      case 'pet_suite':
        return 2;
      case 'pet_cabin':
        return 4;
      default:
        return 4;
    }
  }

  /// Editor penuh untuk anak bilik dalam Unit Penuh (semua atribut bilik tanpa harga & PIN)
  Future<Map<String, dynamic>?> _openChildRoomEditor({
    Map<String, dynamic>? existing,
    required int defaultIndex,
  }) async {
    final nameCtrl = TextEditingController(
      text: (existing?['name'] ?? '').toString().trim().isNotEmpty
          ? existing!['name'].toString()
          : 'stay_rooms.bedroom_item_label'.tr(args: ['$defaultIndex']),
    );
    final bedCtrl = TextEditingController(
      text: (existing?['bed_type'] ?? existing?['beds'] ?? '').toString(),
    );
    final descCtrl = TextEditingController(
      text: (existing?['description'] ?? '').toString(),
    );
    String imageUrl = (existing?['image_url'] ?? '').toString().trim();
    final List<String> galleryUrls = (existing?['gallery_urls'] is List)
        ? (existing!['gallery_urls'] as List)
            .map((e) => e.toString().trim())
            .where((u) => u.isNotEmpty)
            .toList()
        : <String>[];
    int maxGuests = (existing?['max_guests'] as num?)?.toInt() ?? 2;
    int bathrooms = (existing?['bathrooms'] as num?)?.toInt() ?? 0;
    final Set<String> amenities = (existing?['amenities'] is List)
        ? (existing!['amenities'] as List).map((e) => e.toString()).toSet()
        : <String>{'ac'};

    const List<String> stdBeds = [
      'Single', 'Super Single', 'Double', 'Queen', 'King',
      'Super King', 'Double Decker', 'Sofa Bed', 'Floor Mattress',
    ];
    final Map<String, int> bedCounts = {};
    if (existing?['bed_counts'] is Map) {
      (existing!['bed_counts'] as Map).forEach((k, v) {
        final n = (v as num?)?.toInt() ?? 0;
        if (n > 0) bedCounts[k.toString()] = n;
      });
    }
    void syncBeds() {
      final parts = <String>[];
      for (final bt in stdBeds) {
        final c = bedCounts[bt] ?? 0;
        if (c > 0) parts.add('$c $bt');
      }
      bedCtrl.text = parts.join(', ');
    }

    bool isUploading = false;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
            padding: EdgeInsets.fromLTRB(
              20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40, height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.handleColor(isDark),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        existing == null
                            ? 'stay_rooms.child_room_add_title'.tr()
                            : 'stay_rooms.child_room_edit_title'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: NgamSurfaceTokens.iconMuted(isDark), size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: isUploading ? null : () async {
                                final f = await ImagePicker().pickImage(source: ImageSource.gallery);
                                if (f == null) return;
                                setModal(() => isUploading = true);
                                try {
                                  final bytes = await f.readAsBytes();
                                  final l = f.name.toLowerCase();
                                  final mime = l.endsWith('.png') ? 'image/png' : (l.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
                                  final url = await R2StorageService().uploadMedia(
                                    bytes: bytes, fileName: f.name, folder: 'stay_rooms', mimeType: mime,
                                  );
                                  if (url.isNotEmpty) imageUrl = url;
                                } finally {
                                  if (ctx.mounted) setModal(() => isUploading = false);
                                }
                              },
                              child: Container(
                                width: 76, height: 76,
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.06, lightAlpha: 0.05),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: _accent.withValues(alpha: 0.4)),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: imageUrl.isNotEmpty
                                    ? NgamNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, cacheWidth: 200)
                                    : HugeIcon(icon: HugeIcons.strokeRoundedImageAdd01, color: _accentText(isDark), size: 24),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'stay_rooms.extra_photos_label'.tr(args: ['${galleryUrls.length}']),
                                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 6),
                                  GestureDetector(
                                    onTap: isUploading ? null : () async {
                                      final picked = await ImagePicker().pickMultiImage();
                                      if (picked.isEmpty) return;
                                      setModal(() => isUploading = true);
                                      try {
                                        for (final f in picked) {
                                          final bytes = await f.readAsBytes();
                                          final l = f.name.toLowerCase();
                                          final mime = l.endsWith('.png') ? 'image/png' : (l.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
                                          final url = await R2StorageService().uploadMedia(
                                            bytes: bytes, fileName: f.name, folder: 'stay_rooms', mimeType: mime,
                                          );
                                          if (url.isNotEmpty) galleryUrls.add(url);
                                        }
                                      } finally {
                                        if (ctx.mounted) setModal(() => isUploading = false);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: _accent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        isUploading ? '...' : 'stay_rooms.add_multi_photos'.tr(),
                                        style: TextStyle(color: _accentText(isDark), fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (galleryUrls.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 60,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: galleryUrls.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 6),
                              itemBuilder: (_, idx) => Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: NgamNetworkImage(imageUrl: galleryUrls[idx], width: 60, height: 60, cacheWidth: 160, fit: BoxFit.cover),
                                  ),
                                  Positioned(
                                    top: 2, right: 2,
                                    child: GestureDetector(
                                      onTap: () => setModal(() => galleryUrls.removeAt(idx)),
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
                                        child: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 11, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        _fieldLabel('stay_rooms.child_room_name_label'.tr()),
                        const SizedBox(height: 6),
                        _buildDarkInput(controller: nameCtrl, hint: 'stay_rooms.child_room_name_hint'.tr()),
                        const SizedBox(height: 14),
                        _fieldLabel('stay_rooms.bed_layout_label'.tr()),
                        const SizedBox(height: 6),
                        _buildDarkInput(controller: bedCtrl, hint: 'stay_rooms.bedroom_beds_hint'.tr()),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6, runSpacing: 6,
                          children: stdBeds.map((bt) {
                            final c = bedCounts[bt] ?? 0;
                            final active = c > 0;
                            return GestureDetector(
                              onTap: () => setModal(() { bedCounts[bt] = c + 1; syncBeds(); }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: active
                                      ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                      : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                  borderRadius: BorderRadius.circular(100),
                                  border: Border.all(color: active ? _accent : NgamSurfaceTokens.border(isDark)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(active ? '$c× $bt' : '+ $bt',
                                        style: TextStyle(color: active ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5, fontWeight: FontWeight.w700)),
                                    if (active) ...[
                                      const SizedBox(width: 4),
                                      GestureDetector(
                                        onTap: () => setModal(() {
                                          if (c <= 1) bedCounts.remove(bt); else bedCounts[bt] = c - 1;
                                          syncBeds();
                                        }),
                                        child: HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle, size: 14, color: isDark ? Colors.white70 : _accent),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        _buildStepperTile(
                          label: _profile.fieldMaxCapacityKey.tr(),
                          value: maxGuests, min: 1, max: 15,
                          onChanged: (v) => setModal(() => maxGuests = v),
                        ),
                        const SizedBox(height: 8),
                        _buildStepperTile(
                          label: 'stay_rooms.field_bathrooms'.tr(),
                          value: bathrooms, min: 0, max: 5,
                          onChanged: (v) => setModal(() => bathrooms = v),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('stay_rooms.amenities_title'.tr()),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6, runSpacing: 6,
                          children: _profile.amenityKeys.map((ak) {
                            final on = amenities.contains(ak);
                            return GestureDetector(
                              onTap: () => setModal(() {
                                if (on) amenities.remove(ak); else amenities.add(ak);
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: on
                                      ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                      : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                  borderRadius: BorderRadius.circular(100),
                                  border: Border.all(color: on ? _accent : NgamSurfaceTokens.border(isDark)),
                                ),
                                child: Text(_profile.amenityLabelKey(ak).tr(),
                                    style: TextStyle(color: on ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5, fontWeight: FontWeight.w600)),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('stay_rooms.field_description'.tr()),
                        const SizedBox(height: 6),
                        _buildDarkInput(controller: descCtrl, hint: 'stay_rooms.field_description_hint'.tr()),
                        const SizedBox(height: 18),
                        GestureDetector(
                          onTap: () {
                            Navigator.of(ctx).pop({
                              'name': nameCtrl.text.trim().isNotEmpty
                                  ? nameCtrl.text.trim()
                                  : 'stay_rooms.bedroom_item_label'.tr(args: ['$defaultIndex']),
                              'bed_type': bedCtrl.text.trim(),
                              'beds': bedCtrl.text.trim(),
                              if (bedCounts.isNotEmpty) 'bed_counts': Map<String, int>.from(bedCounts),
                              if (imageUrl.isNotEmpty) 'image_url': imageUrl,
                              if (galleryUrls.isNotEmpty) 'gallery_urls': List<String>.from(galleryUrls),
                              'max_guests': maxGuests,
                              'bathrooms': bathrooms,
                              'amenities': amenities.toList(),
                              if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
                            });
                          },
                          child: Container(
                            width: double.infinity, height: 48,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _accent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'common.save'.tr(),
                              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    bedCtrl.dispose();
    descCtrl.dispose();
    return result;
  }

  Future<void> openRoomEditor({
    Map<String, dynamic>? existing,
    int? editIndex,
    String? unitPreset,
  }) async {
    if (_isSaving) return;
    final Map<String, dynamic>? target = existing ??
        (editIndex != null && editIndex < _rooms.length
            ? _rooms[editIndex]
            : null);
    final bool isEdit = target != null && editIndex != null;

    final resolvedMode = _profile.modeForId(
      unitPreset ?? target?['unit_mode']?.toString() ?? _profile.defaultUnitMode,
    );
    String unitMode = resolvedMode.id;

    final nameCtrl = TextEditingController(
      text: target?['name']?.toString() ?? '',
    );
    final bedCtrl = TextEditingController(
      text: target?['bed_type']?.toString() ?? '',
    );
    // Pilihan jenis katil piawai (seragam untuk semua hos & pelanggan)
    const List<String> standardBedTypes = [
      'Single',
      'Super Single',
      'Double',
      'Queen',
      'King',
      'Super King',
      'Double Decker',
      'Sofa Bed',
      'Floor Mattress',
    ];
    final Map<String, int> bedCounts = {};
    if (target?['bed_counts'] is Map) {
      (target!['bed_counts'] as Map).forEach((k, v) {
        final n = (v as num?)?.toInt() ?? 0;
        if (n > 0) bedCounts[k.toString()] = n;
      });
    }
    void syncBedText() {
      final parts = <String>[];
      for (final bt in standardBedTypes) {
        final c = bedCounts[bt] ?? 0;
        if (c > 0) parts.add('$c $bt');
      }
      bedCtrl.text = parts.join(', ');
    }
    // Susunan Bilik Tidur untuk mod Unit Penuh (tanpa harga per bilik)
    final List<TextEditingController> bedroomLayoutCtrls = [];
    final List<String> bedroomLayoutImgs = [];
    bool isStudio = target?['is_studio'] == true;
    final List<Map<String, dynamic>> childRooms = (target?['child_rooms'] is List)
        ? (target!['child_rooms'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : (target?['bedroom_layouts'] is List
            ? (target!['bedroom_layouts'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[]);
    final List<Map<String, dynamic>> existingBedroomLayouts =
        target?['bedroom_layouts'] is List
            ? (target!['bedroom_layouts'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];
    void syncBedroomLayoutCtrls(int count) {
      final safe = count.clamp(0, 15);
      while (bedroomLayoutCtrls.length < safe) {
        final i = bedroomLayoutCtrls.length;
        final initText = i < existingBedroomLayouts.length
            ? (existingBedroomLayouts[i]['beds'] ?? '').toString()
            : '';
        final initImg = i < existingBedroomLayouts.length
            ? (existingBedroomLayouts[i]['image_url'] ?? '').toString()
            : '';
        bedroomLayoutCtrls.add(TextEditingController(text: initText));
        bedroomLayoutImgs.add(initImg);
      }
      while (bedroomLayoutCtrls.length > safe) {
        bedroomLayoutCtrls.removeLast().dispose();
        if (bedroomLayoutImgs.isNotEmpty) bedroomLayoutImgs.removeLast();
      }
    }

    final nightRateCtrl = TextEditingController(
      text: target != null && target['night_rate'] != null
          ? _fmtMoney((target['night_rate'] as num?) ?? 150)
          : _defaultRateText(unitMode),
    );
    final weekendRateCtrl = TextEditingController(
      text: target != null &&
              target['weekend_rate'] != null &&
              ((target['weekend_rate'] as num?) ?? 0) > 0
          ? _fmtMoney(target['weekend_rate'] as num)
          : '',
    );
    final securityDepositCtrl = TextEditingController(
      text: target != null &&
              target['security_deposit'] != null &&
              ((target['security_deposit'] as num?) ?? 0) > 0
          ? _fmtMoney(target['security_deposit'] as num)
          : '',
    );
    final descCtrl = TextEditingController(
      text: (target?['description'] ?? '').toString(),
    );
    final dimensionsCtrl = TextEditingController(
      text: (target?['dimensions'] ?? '').toString(),
    );
    final checkinMethod =
        (_checkinConfig['method'] ?? 'reception').toString().toLowerCase();

    int maxGuests =
        (target?['max_guests'] as num?)?.toInt() ?? _defaultCapacity(unitMode);
    int bedrooms = _profile.showBedroomsAndBathrooms
        ? ((target?['bedrooms'] as num?)?.toInt() ??
            (unitMode == 'whole_unit' ? 3 : 1))
        : 0;
    if (unitMode == 'whole_unit' && _profile.showBedroomsAndBathrooms) {
      syncBedroomLayoutCtrls(bedrooms);
    }
    int bathrooms = _profile.showBedroomsAndBathrooms
        ? ((target?['bathrooms'] as num?)?.toInt() ??
            (unitMode == 'whole_unit' ? 2 : 0))
        : 0;
    int unitsCount =
        (target?['units_count'] as num?)?.toInt() ?? _defaultUnitsCount(unitMode);

    final List<Map<String, dynamic>> rawExistingUnits =
        target?['unit_list'] is List
            ? (target!['unit_list'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> unitDrafts = [];
    final Set<int> revealedUnitPins = {};
    void syncUnitDrafts(int count) {
      final safeCount = count.clamp(1, 99);
      while (unitDrafts.length < safeCount) {
        final idx = unitDrafts.length;
        final existing = idx < rawExistingUnits.length ? rawExistingUnits[idx] : null;
        final legacyPin = idx == 0 ? (target?['access_code'] ?? '').toString() : '';
        final legacyLockbox = idx == 0 ? (target?['lockbox_code'] ?? '').toString() : '';
        final legacyLockboxLoc = idx == 0 ? (target?['lockbox_location'] ?? '').toString() : '';
        unitDrafts.add({
          'unit_no_ctrl': TextEditingController(
            text: (existing?['unit_no'] ?? '').toString(),
          ),
          'pin_ctrl': TextEditingController(
            text: (existing?['pin'] ?? legacyPin).toString(),
          ),
          'lockbox_ctrl': TextEditingController(
            text: (existing?['lockbox_code'] ?? legacyLockbox).toString(),
          ),
          'lockbox_loc_ctrl': TextEditingController(
            text: (existing?['lockbox_location'] ?? legacyLockboxLoc).toString(),
          ),
          'status': (existing?['status'] ?? 'available').toString(),
        });
      }
      while (unitDrafts.length > safeCount) {
        final removed = unitDrafts.removeLast();
        (removed['unit_no_ctrl'] as TextEditingController).dispose();
        (removed['pin_ctrl'] as TextEditingController).dispose();
        (removed['lockbox_ctrl'] as TextEditingController).dispose();
        (removed['lockbox_loc_ctrl'] as TextEditingController).dispose();
      }
    }
    syncUnitDrafts(unitsCount);
    String checkInTime = (target?['check_in_time'] ??
            (_profile.isPetHotel ? '10:00' : '15:00'))
        .toString()
        .trim();
    String checkOutTime = (target?['check_out_time'] ??
            (_profile.isPetHotel ? '18:00' : '12:00'))
        .toString()
        .trim();
    final Set<String> roomAcceptedSpecies = target?['accepted_species'] is List
        ? (target!['accepted_species'] as List)
            .map((e) => e.toString().trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet()
        : <String>{};
    String roomMaxPetSize =
        (target?['max_pet_size'] ?? '').toString().trim().toLowerCase();
    final bool isActive = target?['is_active'] ?? true;
    final rawImgUrl = (target?['image_url'] ?? '').toString().trim();
    String imageUrl = _isRenderablePhotoUrl(rawImgUrl) ? rawImgUrl : '';
    final List<String> roomGalleryUrls = (target?['gallery_urls'] is List)
        ? (target!['gallery_urls'] as List)
            .map((e) => e.toString().trim())
            .where(_isRenderablePhotoUrl)
            .toList()
        : <String>[];
    bool isUploadingImg = false;

    final Set<String> selectedAmenities = {
      if (target?['amenities'] is List)
        ...(target!['amenities'] as List).map((e) => e.toString())
      else if (_profile.isPetHotel)
        ...['ac', 'pet_cctv', 'pet_daily_update', 'pet_filtered_water']
      else
        ...['wifi', 'ac', 'parking'],
    };

    void syncBedsFromChildRooms() {
      if (childRooms.isEmpty) return;
      final aggregated = <String, int>{};
      final fallbackTexts = <String>[];
      for (final cr in childRooms) {
        final rawCounts = cr['bed_counts'];
        if (rawCounts is Map && rawCounts.isNotEmpty) {
          rawCounts.forEach((k, v) {
            final n = (v as num?)?.toInt() ?? 0;
            if (n > 0) {
              final key = k.toString();
              aggregated[key] = (aggregated[key] ?? 0) + n;
            }
          });
        } else {
          final txt = (cr['bed_type'] ?? cr['beds'] ?? '').toString().trim();
          if (txt.isNotEmpty) fallbackTexts.add(txt);
        }
      }
      if (aggregated.isNotEmpty) {
        bedCounts
          ..clear()
          ..addAll(aggregated);
        syncBedText();
      } else if (fallbackTexts.isNotEmpty) {
        bedCtrl.text = fallbackTexts.join(', ');
      }
    }

    final int otherListingsCount =
        isEdit ? (_rooms.length - 1).clamp(0, 999) : _rooms.length;
    bool isOptionalSingleWholeUnit() =>
        !_profile.isPetHotel &&
        unitMode == 'whole_unit' &&
        otherListingsCount == 0 &&
        unitsCount <= 1;

    final String savedName = (target?['name'] ?? '').toString().trim();
    final bool explicitlyNotCustom = target?['is_custom_name'] == false;
    final bool matchesBusinessName = _businessName.isNotEmpty &&
        savedName.toLowerCase() == _businessName.toLowerCase();
    bool showCustomUnitName = target != null &&
        !explicitlyNotCustom &&
        savedName.isNotEmpty &&
        !matchesBusinessName;
    if (isOptionalSingleWholeUnit() && !showCustomUnitName) {
      nameCtrl.clear();
    }

    String? photoError;
    String? nameError;
    String? rateError;
    final photoSectionKey = GlobalKey();
    final nameSectionKey = GlobalKey();
    final rateSectionKey = GlobalKey();

    void scrollToKey(GlobalKey key) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final targetCtx = key.currentContext;
        if (targetCtx != null) {
          Scrollable.ensureVisible(
            targetCtx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: 0.15,
          );
        }
      });
    }

    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final cyanAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF00E5FF), isDark);
            final activeModeOption = _profile.modeForId(unitMode);
            final String modalTitle = _profile.isPetHotel
                ? (isEdit
                    ? (unitMode == 'pet_suite'
                        ? 'stay_rooms.pet_edit_suite_title'.tr()
                        : 'stay_rooms.pet_edit_cabin_title'.tr())
                    : (unitMode == 'pet_suite'
                        ? 'stay_rooms.pet_add_suite_title'.tr()
                        : 'stay_rooms.pet_add_cabin_title'.tr()))
                : (isEdit
                    ? (unitMode == 'whole_unit'
                        ? 'stay_rooms.edit_unit_title'.tr()
                        : 'stay_rooms.edit_room_title'.tr())
                    : (unitMode == 'whole_unit'
                        ? 'stay_rooms.add_unit_title'.tr()
                        : 'stay_rooms.add_room_title'.tr()));
            final String photoLabel = _profile.isPetHotel
                ? (unitMode == 'pet_suite'
                    ? 'stay_rooms.pet_suite_photo_label'.tr()
                    : 'stay_rooms.pet_cabin_photo_label'.tr())
                : (unitMode == 'whole_unit'
                    ? 'stay_rooms.unit_photo_label'.tr()
                    : 'stay_rooms.room_photo_label'.tr());
            final String displayPhoto = imageUrl;
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.92,
                ),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.dialogBg(isDark),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  border: Border.all(
                    color: NgamSurfaceTokens.border(isDark),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.handleColor(isDark),
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: _accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: HugeIcon(
                              icon: activeModeOption.icon,
                              color: _accent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              modalTitle,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01,
                              color: NgamSurfaceTokens.iconMuted(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel(_profile.modeLabelKey.tr()),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (int i = 0;
                                    i < _profile.unitModes.length;
                                    i++) ...[
                                  if (i > 0) const SizedBox(width: 10),
                                  Expanded(
                                    child: _buildModeChip(
                                      title: _profile.unitModes[i].labelKey.tr(),
                                      subtitle:
                                          _profile.unitModes[i].subtitleKey.tr(),
                                      icon: _profile.unitModes[i].icon,
                                      selected:
                                          unitMode == _profile.unitModes[i].id,
                                      onTap: () => setModalState(() {
                                        final newMode =
                                            _profile.unitModes[i].id;
                                        unitMode = newMode;
                                        if (!isEdit && target == null) {
                                          maxGuests = _defaultCapacity(newMode);
                                          unitsCount =
                                              _defaultUnitsCount(newMode);
                                          if (_profile.showBedroomsAndBathrooms) {
                                            bedrooms =
                                                newMode == 'whole_unit' ? 3 : 1;
                                            bathrooms =
                                                newMode == 'whole_unit' ? 2 : 0;
                                          }
                                          nightRateCtrl.text =
                                              _defaultRateText(newMode);
                                        }
                                        if (_profile.showBedroomsAndBathrooms &&
                                            newMode == 'whole_unit') {
                                          syncBedroomLayoutCtrls(bedrooms);
                                        }
                                        syncUnitDrafts(unitsCount);
                                      }),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 16),

                            KeyedSubtree(
                              key: photoSectionKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('$photoLabel *'),
                                  const SizedBox(height: 8),
                                  GestureDetector(
                                    onTap: isUploadingImg
                                        ? null
                                        : () async {
                                            try {
                                              final picked = await ImagePicker()
                                                  .pickImage(
                                                source: ImageSource.gallery,
                                              );
                                              if (picked == null) return;
                                              final bytes =
                                                  await picked.readAsBytes();
                                              setModalState(
                                                  () => isUploadingImg = true);
                                              final lower =
                                                  picked.name.toLowerCase();
                                              final mime = lower.endsWith('.png')
                                                  ? 'image/png'
                                                  : (lower.endsWith('.webp')
                                                      ? 'image/webp'
                                                      : 'image/jpeg');
                                              final url =
                                                  await R2StorageService()
                                                      .uploadMedia(
                                                bytes: bytes,
                                                fileName: picked.name,
                                                folder: 'stay_rooms',
                                                mimeType: mime,
                                              );
                                              setModalState(() {
                                                imageUrl = url;
                                                if (url.isNotEmpty) {
                                                  photoError = null;
                                                }
                                                isUploadingImg = false;
                                              });
                                            } catch (_) {
                                              setModalState(
                                                  () => isUploadingImg = false);
                                              if (ctx.mounted) {
                                                showGlassToast(
                                                  ctx,
                                                  'stay_rooms.photo_upload_failed'
                                                      .tr(),
                                                  isError: true,
                                                );
                                              }
                                            }
                                          },
                                    child: Container(
                                      width: double.infinity,
                                      height: 140,
                                      decoration: BoxDecoration(
                                        color: photoError != null
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: isDark ? 0.08 : 0.05)
                                            : NgamSurfaceTokens.subtleFill(
                                                isDark,
                                                darkAlpha: 0.04,
                                                lightAlpha: 0.04,
                                              ),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: photoError != null
                                              ? const Color(0xFFEF4444)
                                              : (displayPhoto.isNotEmpty
                                                  ? _accent.withValues(alpha: 0.55)
                                                  : NgamSurfaceTokens.border(isDark)),
                                          width: photoError != null ? 1.4 : 1.0,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (displayPhoto.isNotEmpty)
                                            NgamNetworkImage(
                                              imageUrl: displayPhoto,
                                              cacheWidth: 600,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_) => Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  HugeIcon(
                                                    icon: HugeIcons
                                                        .strokeRoundedImageAdd01,
                                                    color: _accent,
                                                    size: 28,
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Text(
                                                    'stay_rooms.photo_upload_hint'
                                                        .tr(),
                                                    style: TextStyle(
                                                      color: NgamSurfaceTokens
                                                          .textSecondary(isDark),
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          else
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                HugeIcon(
                                                  icon: HugeIcons
                                                      .strokeRoundedImageAdd01,
                                                  color: photoError != null
                                                      ? const Color(0xFFEF4444)
                                                      : _accent,
                                                  size: 28,
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  'stay_rooms.photo_upload_hint'
                                                      .tr(),
                                                  style: TextStyle(
                                                    color: NgamSurfaceTokens
                                                        .textSecondary(isDark),
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          if (imageUrl.isNotEmpty && !isUploadingImg)
                                            Positioned(
                                              right: 8,
                                              top: 8,
                                              child: GestureDetector(
                                                onTap: () => setModalState(
                                                  () => imageUrl = '',
                                                ),
                                                child: Container(
                                                  padding: const EdgeInsets.all(5),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black
                                                        .withValues(alpha: 0.68),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const HugeIcon(
                                                    icon: HugeIcons
                                                        .strokeRoundedCancel01,
                                                    color: Colors.white,
                                                    size: 14,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (isUploadingImg)
                                            Container(
                                              color: Colors.black
                                                  .withValues(alpha: 0.6),
                                              alignment: Alignment.center,
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  SizedBox(
                                                    width: 22,
                                                    height: 22,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: _accent,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Text(
                                                    'stay_rooms.photo_uploading'
                                                        .tr(),
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          else if (displayPhoto.isNotEmpty)
                                            Positioned(
                                              right: 8,
                                              bottom: 8,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.65),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  'stay_rooms.photo_change_hint'
                                                      .tr(),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (photoError != null) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        const HugeIcon(
                                          icon: HugeIcons.strokeRoundedAlertCircle,
                                          color: Color(0xFFEF4444),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            photoError!,
                                            style: const TextStyle(
                                              color: Color(0xFFEF4444),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Tambahan foto bilik/unit (boleh pilih banyak serentak)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (unitMode == 'whole_unit'
                                            ? 'stay_rooms.extra_unit_photos_label'
                                            : 'stay_rooms.extra_photos_label')
                                        .tr(args: ['${roomGalleryUrls.length}']),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textSecondary(isDark),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: isUploadingImg
                                      ? null
                                      : () async {
                                          final picked = await ImagePicker()
                                              .pickMultiImage();
                                          if (picked.isEmpty) return;
                                          setModalState(
                                              () => isUploadingImg = true);
                                          try {
                                            for (final f in picked) {
                                              final bytes =
                                                  await f.readAsBytes();
                                              final lower =
                                                  f.name.toLowerCase();
                                              final mime = lower.endsWith('.png')
                                                  ? 'image/png'
                                                  : (lower.endsWith('.webp')
                                                      ? 'image/webp'
                                                      : 'image/jpeg');
                                              final url = await R2StorageService()
                                                  .uploadMedia(
                                                bytes: bytes,
                                                fileName: f.name,
                                                folder: 'stay_rooms',
                                                mimeType: mime,
                                              );
                                              if (url.isNotEmpty) {
                                                roomGalleryUrls.add(url);
                                              }
                                            }
                                          } finally {
                                            if (ctx.mounted) {
                                              setModalState(
                                                  () => isUploadingImg = false);
                                            }
                                          }
                                        },
                                  icon: HugeIcon(
                                      icon: HugeIcons.strokeRoundedImageAdd01,
                                      size: 16,
                                      color: _accent),
                                  label: Text(
                                    'stay_rooms.add_multi_photos'.tr(),
                                    style: TextStyle(
                                      color: _accent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (roomGalleryUrls.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 74,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: roomGalleryUrls.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (_, idx) => Stack(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: NgamNetworkImage(
                                          imageUrl: roomGalleryUrls[idx],
                                          width: 74,
                                          height: 74,
                                          cacheWidth: 200,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      Positioned(
                                        top: 3,
                                        right: 3,
                                        child: GestureDetector(
                                          onTap: () => setModalState(() =>
                                              roomGalleryUrls.removeAt(idx)),
                                          child: Container(
                                            padding: const EdgeInsets.all(3),
                                            decoration: const BoxDecoration(
                                              color: Colors.black87,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const HugeIcon(
                                                icon: HugeIcons.strokeRoundedCancel01,
                                                size: 12,
                                                color: Colors.white),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (isOptionalSingleWholeUnit()) ...[
                              if (!showCustomUnitName)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NgamSurfaceTokens.subtleFill(
                                      isDark,
                                      darkAlpha: 0.04,
                                      lightAlpha: 0.04,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: NgamSurfaceTokens.border(isDark),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          HugeIcon(
                                            icon: HugeIcons.strokeRoundedHome01,
                                            color: _accent,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              _businessName.isNotEmpty
                                                  ? _businessName
                                                  : activeModeOption.labelKey
                                                      .tr(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: NgamSurfaceTokens
                                                    .textPrimary(isDark),
                                                fontSize: 14,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'stay_rooms.auto_property_name_desc'
                                            .tr(),
                                        style: TextStyle(
                                          color:
                                              NgamSurfaceTokens.textSecondary(
                                                  isDark),
                                          fontSize: 11.5,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      GestureDetector(
                                        onTap: () => setModalState(
                                          () => showCustomUnitName = true,
                                        ),
                                        child: Text(
                                          'stay_rooms.add_custom_unit_label_btn'
                                              .tr(),
                                          style: TextStyle(
                                            color: _accentText(isDark),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: _fieldLabel(
                                        'stay_rooms.unit_name_optional_label'
                                            .tr(),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => setModalState(() {
                                        nameCtrl.clear();
                                        showCustomUnitName = false;
                                      }),
                                      child: Text(
                                        'stay_rooms.use_property_name_btn'.tr(),
                                        style: TextStyle(
                                          color: _accentText(isDark),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                _buildDarkInput(
                                  controller: nameCtrl,
                                  hint:
                                      'stay_rooms.unit_name_optional_hint'.tr(),
                                ),
                              ],
                            ] else ...[
                              KeyedSubtree(
                                key: nameSectionKey,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _fieldLabel(
                                      '${(_profile.isPetHotel
                                              ? _profile.fieldNameKey
                                              : (unitMode == 'whole_unit'
                                                  ? 'stay_rooms.unit_name_label'
                                                  : 'stay_rooms.room_name_label'))
                                          .tr()} *',
                                    ),
                                    const SizedBox(height: 6),
                                    _buildDarkInput(
                                      controller: nameCtrl,
                                      hint: activeModeOption.nameHintKey.tr(),
                                      errorText: nameError,
                                      onChanged: (v) {
                                        if (nameError != null &&
                                            v.trim().isNotEmpty) {
                                          setModalState(() => nameError = null);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),

                            _fieldLabel(_profile.isPetHotel
                                ? _profile.fieldLayoutKey.tr()
                                : 'stay_rooms.bed_layout_label'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: bedCtrl,
                              hint: _profile.fieldLayoutHintKey.tr(),
                            ),
                            if (!_profile.isPetHotel &&
                                unitMode == 'whole_unit' &&
                                !isStudio &&
                                childRooms.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                'stay_rooms.bed_auto_synced_hint'.tr(),
                                style: TextStyle(
                                  color: _accentText(isDark),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (!_profile.isPetHotel) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: standardBedTypes.map((bt) {
                                  final count = bedCounts[bt] ?? 0;
                                  final active = count > 0;
                                  return GestureDetector(
                                    onTap: () => setModalState(() {
                                      bedCounts[bt] = count + 1;
                                      syncBedText();
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                            : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: active
                                              ? _accent
                                              : NgamSurfaceTokens.border(isDark),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            active ? '$count× $bt' : '+ $bt',
                                            style: TextStyle(
                                              color: active ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 11.5,
                                              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                            ),
                                          ),
                                          if (active) ...[
                                            const SizedBox(width: 5),
                                            GestureDetector(
                                              onTap: () => setModalState(() {
                                                if (count <= 1) {
                                                  bedCounts.remove(bt);
                                                } else {
                                                  bedCounts[bt] = count - 1;
                                                }
                                                syncBedText();
                                              }),
                                              child: HugeIcon(
                                                icon: HugeIcons.strokeRoundedRemoveCircle,
                                                size: 14,
                                                color: isDark ? Colors.white70 : _accent,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                            const SizedBox(height: 16),

                            KeyedSubtree(
                              key: rateSectionKey,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _fieldLabel(
                                          '${'stay_rooms.field_night_rate'.tr()} *',
                                        ),
                                        const SizedBox(height: 6),
                                        _buildDarkInput(
                                          controller: nightRateCtrl,
                                          hint: _defaultRateText(unitMode),
                                          prefixText: 'RM ',
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          errorText: rateError,
                                          onChanged: (v) {
                                            final parsed =
                                                double.tryParse(v.trim()) ?? 0;
                                            if (rateError != null &&
                                                parsed > 0) {
                                              setModalState(
                                                  () => rateError = null);
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _fieldLabel(
                                            'stay_rooms.field_weekend_rate'
                                                .tr()),
                                        const SizedBox(height: 6),
                                        _buildDarkInput(
                                          controller: weekendRateCtrl,
                                          hint: _profile.isPetHotel
                                              ? '80'
                                              : '220',
                                          prefixText: 'RM ',
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            _fieldLabel(
                              _profile.isPetHotel
                                  ? 'stay_rooms.pet_field_dropoff_time'.tr()
                                  : 'stay_rooms.field_checkin_time'.tr(),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: (_profile.isPetHotel
                                      ? _petDropOffOptions
                                      : _checkInOptions)
                                  .map((t) {
                                final opts = _profile.isPetHotel
                                    ? _petDropOffOptions
                                    : _checkInOptions;
                                final active = checkInTime == t;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: t == opts.last ? 0 : 8,
                                    ),
                                    child: GestureDetector(
                                      onTap: () => setModalState(
                                          () => checkInTime = t),
                                      child: Container(
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                              : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _accent
                                                : NgamSurfaceTokens.border(isDark),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? _accentText(isDark)
                                                  : NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 14),

                            _fieldLabel(
                              _profile.isPetHotel
                                  ? 'stay_rooms.pet_field_pickup_time'.tr()
                                  : 'stay_rooms.field_checkout_time'.tr(),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: (_profile.isPetHotel
                                      ? _petPickUpOptions
                                      : _checkOutOptions)
                                  .map((t) {
                                final opts = _profile.isPetHotel
                                    ? _petPickUpOptions
                                    : _checkOutOptions;
                                final active = checkOutTime == t;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: t == opts.last ? 0 : 8,
                                    ),
                                    child: GestureDetector(
                                      onTap: () => setModalState(
                                          () => checkOutTime = t),
                                      child: Container(
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                              : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _accent
                                                : NgamSurfaceTokens.border(isDark),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? _accentText(isDark)
                                                  : NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 16),

                            _buildStepperTile(
                              label: _profile.fieldMaxCapacityKey.tr(),
                              value: maxGuests,
                              min: 1,
                              max: 30,
                              onChanged: (v) =>
                                  setModalState(() => maxGuests = v),
                            ),
                            if (_profile.showBedroomsAndBathrooms) ...[
                              if (unitMode == 'whole_unit') ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    for (final m in [
                                      (true, 'stay_rooms.whole_unit_studio'.tr()),
                                      (false, 'stay_rooms.whole_unit_multi_bedroom'.tr()),
                                    ])
                                      Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(right: m.$1 ? 8 : 0),
                                          child: GestureDetector(
                                            onTap: () => setModalState(() => isStudio = m.$1),
                                            child: Container(
                                              height: 40,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isStudio == m.$1
                                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                                    : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: isStudio == m.$1
                                                      ? _accent
                                                      : NgamSurfaceTokens.border(isDark),
                                                ),
                                              ),
                                              child: Text(
                                                m.$2,
                                                style: TextStyle(
                                                  color: isStudio == m.$1 ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (!isStudio) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: _accent.withValues(alpha: 0.25)),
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
                                                    'stay_rooms.bedroom_layouts_title'.tr(),
                                                    style: TextStyle(
                                                      color: _accentText(isDark),
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                  Text(
                                                    'stay_rooms.bedroom_layouts_sub'.tr(),
                                                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            GestureDetector(
                                              onTap: () async {
                                                final created = await _openChildRoomEditor(
                                                  defaultIndex: childRooms.length + 1,
                                                );
                                                if (created != null && ctx.mounted) {
                                                  setModalState(() {
                                                    childRooms.add(created);
                                                    bedrooms = childRooms.length;
                                                    syncBedsFromChildRooms();
                                                  });
                                                }
                                              },
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                                decoration: BoxDecoration(
                                                  color: _accent,
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 15, color: Colors.white),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      'stay_rooms.add_child_room_btn'.tr(),
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (childRooms.isNotEmpty) ...[
                                          const SizedBox(height: 10),
                                          for (int ci = 0; ci < childRooms.length; ci++)
                                            GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () async {
                                                final updated = await _openChildRoomEditor(
                                                  existing: childRooms[ci],
                                                  defaultIndex: ci + 1,
                                                );
                                                if (updated != null && ctx.mounted) {
                                                  setModalState(() {
                                                    childRooms[ci] = updated;
                                                    syncBedsFromChildRooms();
                                                  });
                                                }
                                              },
                                              child: Container(
                                                margin: const EdgeInsets.only(bottom: 8),
                                                padding: const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                                  borderRadius: BorderRadius.circular(12),
                                                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 44, height: 44,
                                                      decoration: BoxDecoration(
                                                        color: _accent.withValues(alpha: 0.14),
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                      clipBehavior: Clip.antiAlias,
                                                      child: (childRooms[ci]['image_url'] ?? '').toString().isNotEmpty
                                                          ? NgamNetworkImage(
                                                              imageUrl: childRooms[ci]['image_url'].toString(),
                                                              fit: BoxFit.cover,
                                                              cacheWidth: 140,
                                                            )
                                                          : Center(child: HugeIcon(icon: HugeIcons.strokeRoundedBed, color: _accentText(isDark), size: 20)),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            (childRooms[ci]['name'] ?? 'stay_rooms.bedroom_item_label'.tr(args: ['${ci + 1}'])).toString(),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              color: NgamSurfaceTokens.textPrimary(isDark),
                                                              fontSize: 13,
                                                              fontWeight: FontWeight.w700,
                                                            ),
                                                          ),
                                                          Text(
                                                            [
                                                              if ((childRooms[ci]['bed_type'] ?? childRooms[ci]['beds'] ?? '').toString().isNotEmpty)
                                                                (childRooms[ci]['bed_type'] ?? childRooms[ci]['beds']).toString(),
                                                              if (((childRooms[ci]['bathrooms'] as num?)?.toInt() ?? 0) > 0)
                                                                'stay_rooms.private_bath_badge'.tr(),
                                                            ].join(' • '),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    GestureDetector(
                                                      onTap: () => setModalState(() {
                                                        childRooms.removeAt(ci);
                                                        bedrooms = childRooms.length;
                                                        syncBedsFromChildRooms();
                                                      }),
                                                      child: Container(
                                                        padding: const EdgeInsets.all(7),
                                                        decoration: BoxDecoration(
                                                          color: Colors.redAccent.withValues(alpha: 0.12),
                                                          borderRadius: BorderRadius.circular(8),
                                                        ),
                                                        child: const HugeIcon(
                                                          icon: HugeIcons.strokeRoundedDelete02,
                                                          color: Colors.redAccent,
                                                          size: 16,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                              const SizedBox(height: 8),
                              _buildStepperTile(
                                label: 'stay_rooms.field_bathrooms'.tr(),
                                value: bathrooms,
                                min: 0,
                                max: 15,
                                onChanged: (v) =>
                                    setModalState(() => bathrooms = v),
                              ),
                            ],
                            const SizedBox(height: 8),
                            _buildStepperTile(
                              label: _profile.fieldUnitsCountKey.tr(),
                              value: unitsCount,
                              min: 1,
                              max: 99,
                              onChanged: (v) => setModalState(() {
                                unitsCount = v;
                                syncUnitDrafts(v);
                              }),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(_profile.fieldAmenitiesKey.tr()),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _profile.amenityKeys.map((ak) {
                                final active = selectedAmenities.contains(ak);
                                return GestureDetector(
                                  onTap: () {
                                    setModalState(() {
                                      if (active) {
                                        selectedAmenities.remove(ak);
                                      } else {
                                        selectedAmenities.add(ak);
                                      }
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? _accent.withValues(alpha: isDark ? 0.18 : 0.14)
                                          : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                      borderRadius: BorderRadius.circular(100),
                                      border: Border.all(
                                        color: active
                                            ? _accent
                                            : NgamSurfaceTokens.border(isDark),
                                      ),
                                    ),
                                    child: Text(
                                      _profile.amenityLabelKey(ak).tr(),
                                      style: TextStyle(
                                        color: active
                                            ? _accentText(isDark)
                                            : NgamSurfaceTokens.textSecondary(isDark),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 16),

                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cyanAccent.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: cyanAccent.withValues(alpha: 0.22),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      HugeIcon(
                                        icon: _profile.isPetHotel
                                            ? HugeIcons.strokeRoundedHome01
                                            : HugeIcons.strokeRoundedKey01,
                                        size: 16,
                                        color: cyanAccent,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _profile.isPetHotel
                                              ? 'stay_rooms.pet_unit_list_title'.tr()
                                              : 'stay_rooms.unit_list_title'.tr(),
                                          style: TextStyle(
                                            color: cyanAccent,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _profile.isPetHotel
                                        ? 'stay_rooms.pet_unit_list_hint'.tr()
                                        : 'stay_rooms.unit_list_hint'.tr(),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textSecondary(isDark),
                                      fontSize: 11,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  ...List.generate(unitDrafts.length, (uIdx) {
                                    final draft = unitDrafts[uIdx];
                                    final uStatus =
                                        (draft['status'] ?? 'available')
                                            .toString();
                                    final statusOptions = <(String, String, Color)>[
                                      (
                                        'available',
                                        'stay_rooms.unit_status_available'.tr(),
                                        const Color(0xFF22C55E),
                                      ),
                                      (
                                        'cleaning',
                                        'stay_rooms.unit_status_cleaning'.tr(),
                                        const Color(0xFFF59E0B),
                                      ),
                                      (
                                        'maintenance',
                                        'stay_rooms.unit_status_maintenance'
                                            .tr(),
                                        const Color(0xFFEF4444),
                                      ),
                                    ];
                                    return Container(
                                      margin: EdgeInsets.only(
                                        bottom:
                                            uIdx < unitDrafts.length - 1 ? 10 : 0,
                                      ),
                                      padding: const EdgeInsets.all(11),
                                      decoration: BoxDecoration(
                                        color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: NgamSurfaceTokens.border(isDark),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: _accent
                                                      .withValues(alpha: 0.18),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  '#${uIdx + 1}',
                                                  style: TextStyle(
                                                    color: _accentText(isDark),
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Wrap(
                                                  spacing: 5,
                                                  runSpacing: 5,
                                                  alignment: WrapAlignment.end,
                                                  children:
                                                      statusOptions.map((opt) {
                                                    final active =
                                                        uStatus == opt.$1;
                                                    return GestureDetector(
                                                      onTap: () =>
                                                          setModalState(() {
                                                        draft['status'] = opt.$1;
                                                      }),
                                                      child: Container(
                                                        padding: const EdgeInsets
                                                            .symmetric(
                                                          horizontal: 8,
                                                          vertical: 4,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: active
                                                              ? opt.$3.withValues(
                                                                  alpha: isDark ? 0.22 : 0.14,
                                                                )
                                                              : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(8),
                                                          border: Border.all(
                                                            color: active
                                                                ? opt.$3
                                                                : NgamSurfaceTokens.border(isDark),
                                                          ),
                                                        ),
                                                        child: Text(
                                                          opt.$2,
                                                          style: TextStyle(
                                                            color: active
                                                                ? opt.$3
                                                                : NgamSurfaceTokens.textSecondary(isDark),
                                                            fontSize: 10.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                      ),
                                                    );
                                                  }).toList(),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            _profile.isPetHotel
                                                ? 'stay_rooms.pet_unit_no_label'.tr()
                                                : 'stay_rooms.unit_no_label'.tr(),
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          _buildDarkInput(
                                            controller: draft['unit_no_ctrl']
                                                as TextEditingController,
                                            hint: _profile.isPetHotel
                                                ? 'stay_rooms.pet_unit_no_hint'.tr()
                                                : 'stay_rooms.unit_no_hint'.tr(),
                                          ),
                                          if (!_profile.isPetHotel) ...[
                                            const SizedBox(height: 8),
                                            Text(
                                              checkinMethod == 'lockbox'
                                                  ? 'stay_rooms.unit_lockbox_label'.tr()
                                                  : 'stay_rooms.unit_pin_label'.tr(),
                                              style: TextStyle(
                                                color: NgamSurfaceTokens.textSecondary(isDark),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            TextField(
                                              controller: (checkinMethod == 'lockbox'
                                                  ? draft['lockbox_ctrl']
                                                  : draft['pin_ctrl']) as TextEditingController,
                                              obscureText: !revealedUnitPins.contains(uIdx),
                                              style: TextStyle(
                                                color: NgamSurfaceTokens.textPrimary(isDark),
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                              decoration: InputDecoration(
                                                hintText: checkinMethod == 'lockbox'
                                                    ? 'stay_rooms.unit_lockbox_hint'.tr()
                                                    : 'stay_rooms.unit_pin_hint'.tr(),
                                                hintStyle: TextStyle(
                                                  color: NgamSurfaceTokens.textMuted(isDark),
                                                  fontSize: 13,
                                                ),
                                                filled: true,
                                                fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                                contentPadding: const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 11,
                                                ),
                                                border: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                  borderSide: BorderSide(
                                                    color: NgamSurfaceTokens.border(isDark),
                                                  ),
                                                ),
                                                enabledBorder: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                  borderSide: BorderSide(
                                                    color: NgamSurfaceTokens.border(isDark),
                                                  ),
                                                ),
                                                suffixIcon: IconButton(
                                                  onPressed: () => setModalState(() {
                                                    if (revealedUnitPins.contains(uIdx)) {
                                                      revealedUnitPins.remove(uIdx);
                                                    } else {
                                                      revealedUnitPins.add(uIdx);
                                                    }
                                                  }),
                                                  icon: HugeIcon(
                                                    icon: revealedUnitPins.contains(uIdx)
                                                        ? HugeIcons.strokeRoundedViewOff
                                                        : HugeIcons.strokeRoundedView,
                                                    color: NgamSurfaceTokens.iconMuted(isDark),
                                                    size: 18,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (checkinMethod == 'lockbox') ...[
                                              const SizedBox(height: 8),
                                              _buildDarkInput(
                                                controller:
                                                    draft['lockbox_loc_ctrl']
                                                        as TextEditingController,
                                                hint:
                                                    'stay_rooms.unit_lockbox_loc_hint'
                                                        .tr(),
                                              ),
                                            ],
                                          ],
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            _fieldLabel('stay_rooms.field_security_deposit'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: securityDepositCtrl,
                              hint: 'stay_rooms.field_security_deposit_hint'.tr(),
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                            ),
                            const SizedBox(height: 16),

                            if (_profile.isPetHotel) ...[
                              _fieldLabel('stay_rooms.pet_field_dimensions'.tr()),
                              const SizedBox(height: 6),
                              _buildDarkInput(
                                controller: dimensionsCtrl,
                                hint: 'stay_rooms.pet_field_dimensions_hint'.tr(),
                              ),
                              const SizedBox(height: 16),
                              _fieldLabel('stay_rooms.pet_room_species_label'.tr()),
                              const SizedBox(height: 4),
                              Text(
                                'stay_rooms.pet_room_species_hint'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 11,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: const [
                                  'cat',
                                  'dog',
                                  'rabbit',
                                  'bird',
                                  'small_pet',
                                  'reptile',
                                  'other',
                                ].map((sp) {
                                  final active = roomAcceptedSpecies.contains(sp);
                                  return GestureDetector(
                                    onTap: () => setModalState(() {
                                      if (active) {
                                        roomAcceptedSpecies.remove(sp);
                                      } else {
                                        roomAcceptedSpecies.add(sp);
                                      }
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                            : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: active
                                              ? _accent
                                              : NgamSurfaceTokens.border(isDark),
                                        ),
                                      ),
                                      child: Text(
                                        'pet_stay.species_$sp'.tr(),
                                        style: TextStyle(
                                          color: active
                                              ? _accentText(isDark)
                                              : NgamSurfaceTokens.textSecondary(isDark),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 14),
                              _fieldLabel('stay_rooms.pet_room_max_size_label'.tr()),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: const ['', 'small', 'medium', 'large', 'giant'].map((sz) {
                                  final active = roomMaxPetSize == sz;
                                  final label = sz.isEmpty
                                      ? 'stay_rooms.pet_size_any'.tr()
                                      : 'pet_stay.size_$sz'.tr();
                                  return GestureDetector(
                                    onTap: () => setModalState(() => roomMaxPetSize = sz),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                            : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: active
                                              ? _accent
                                              : NgamSurfaceTokens.border(isDark),
                                        ),
                                      ),
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          color: active
                                              ? _accentText(isDark)
                                              : NgamSurfaceTokens.textSecondary(isDark),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                            ],

                            _fieldLabel('stay_rooms.field_desc'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: descCtrl,
                              hint: _profile.fieldDescHintKey.tr(),
                            ),
                            const SizedBox(height: 20),

                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _accent,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: () {
                                  final bool optionalWholeUnit =
                                      isOptionalSingleWholeUnit();
                                  final rawTypedName =
                                      (optionalWholeUnit && !showCustomUnitName)
                                          ? ''
                                          : nameCtrl.text.trim();
                                  final nightRate = double.tryParse(
                                          nightRateCtrl.text.trim()) ??
                                      0.0;

                                  final String? nextPhotoErr =
                                      imageUrl.trim().isEmpty
                                          ? 'stay_rooms.err_photo_required'.tr()
                                          : null;
                                  final String? nextNameErr =
                                      (!optionalWholeUnit &&
                                              rawTypedName.isEmpty)
                                          ? _profile.nameRequiredKey.tr()
                                          : null;
                                  final String? nextRateErr = nightRate <= 0
                                      ? 'stay_rooms.err_rate_required'.tr()
                                      : null;

                                  if (nextPhotoErr != null ||
                                      nextNameErr != null ||
                                      nextRateErr != null) {
                                    setModalState(() {
                                      photoError = nextPhotoErr;
                                      nameError = nextNameErr;
                                      rateError = nextRateErr;
                                    });
                                    HapticFeedback.lightImpact();
                                    if (nextPhotoErr != null) {
                                      scrollToKey(photoSectionKey);
                                    } else if (nextNameErr != null) {
                                      scrollToKey(nameSectionKey);
                                    } else {
                                      scrollToKey(rateSectionKey);
                                    }
                                    return;
                                  }

                                  final String fallbackName =
                                      _businessName.isNotEmpty
                                          ? _businessName
                                          : activeModeOption.labelKey.tr();
                                  final String cleanName =
                                      rawTypedName.isNotEmpty
                                          ? rawTypedName
                                          : fallbackName;
                                  final bool isCustomName = optionalWholeUnit
                                      ? (rawTypedName.isNotEmpty &&
                                          (_businessName.isEmpty ||
                                              rawTypedName.toLowerCase() !=
                                                  _businessName.toLowerCase()))
                                      : true;
                                  if (unitMode == 'whole_unit' &&
                                      !isStudio &&
                                      childRooms.isNotEmpty &&
                                      bedCtrl.text.trim().isEmpty) {
                                    syncBedsFromChildRooms();
                                  }
                                  final weekendRate = double.tryParse(
                                          weekendRateCtrl.text.trim()) ??
                                      0.0;
                                  final securityDeposit = double.tryParse(
                                          securityDepositCtrl.text.trim()) ??
                                      0.0;
                                  final existingModules =
                                      target?['modules'] is Map
                                          ? Map<String, dynamic>.from(
                                              target!['modules'] as Map,
                                            )
                                          : <String, dynamic>{};
                                  final existingBlockedDates =
                                      target?['blocked_dates'] is List
                                          ? List<dynamic>.from(
                                              target!['blocked_dates'] as List,
                                            )
                                          : const <dynamic>[];
                                  final builtUnitList = unitDrafts.map((d) {
                                    final uNo =
                                        (d['unit_no_ctrl'] as TextEditingController)
                                            .text
                                            .trim();
                                    final uPin = _profile.isPetHotel
                                        ? ''
                                        : (d['pin_ctrl'] as TextEditingController)
                                            .text
                                            .trim();
                                    final uLb = _profile.isPetHotel
                                        ? ''
                                        : (d['lockbox_ctrl']
                                                as TextEditingController)
                                            .text
                                            .trim();
                                    final uLbLoc = _profile.isPetHotel
                                        ? ''
                                        : (d['lockbox_loc_ctrl']
                                                as TextEditingController)
                                            .text
                                            .trim();
                                    return <String, dynamic>{
                                      'unit_no': uNo,
                                      'status': (d['status'] ?? 'available')
                                          .toString(),
                                      if (uPin.isNotEmpty) 'pin': uPin,
                                      if (uLb.isNotEmpty) 'lockbox_code': uLb,
                                      if (uLbLoc.isNotEmpty)
                                        'lockbox_location': uLbLoc,
                                    };
                                  }).toList();
                                  final firstUnit = builtUnitList.isNotEmpty
                                      ? builtUnitList.first
                                      : const <String, dynamic>{};
                                  final firstPin =
                                      (firstUnit['pin'] ?? '').toString().trim();
                                  final firstLb =
                                      (firstUnit['lockbox_code'] ?? '')
                                          .toString()
                                          .trim();
                                  final firstLbLoc =
                                      (firstUnit['lockbox_location'] ?? '')
                                          .toString()
                                          .trim();
                                  Navigator.pop(ctx, {
                                    'id': target?['id']?.toString() ??
                                        'room_${DateTime.now().millisecondsSinceEpoch}',
                                    'stay_kind': _profile.id,
                                    'unit_mode': unitMode,
                                    if (unitMode == 'whole_unit') 'is_studio': isStudio,
                                    if (unitMode == 'whole_unit' && !isStudio && childRooms.isNotEmpty)
                                      'child_rooms': childRooms,
                                    'name': cleanName,
                                    'is_custom_name': isCustomName,
                                    'bed_type': bedCtrl.text.trim(),
                                    if (bedCounts.isNotEmpty) 'bed_counts': bedCounts,
                                    if (unitMode == 'whole_unit' && bedroomLayoutCtrls.isNotEmpty)
                                      'bedroom_layouts': [
                                        for (int bi = 0; bi < bedroomLayoutCtrls.length; bi++)
                                          if (bedroomLayoutCtrls[bi].text.trim().isNotEmpty ||
                                              (bi < bedroomLayoutImgs.length && bedroomLayoutImgs[bi].isNotEmpty))
                                            {
                                              'name': 'stay_rooms.bedroom_item_label'.tr(args: ['${bi + 1}']),
                                              'beds': bedroomLayoutCtrls[bi].text.trim(),
                                              if (bi < bedroomLayoutImgs.length && bedroomLayoutImgs[bi].isNotEmpty)
                                                'image_url': bedroomLayoutImgs[bi],
                                            },
                                      ],
                                    'night_rate': nightRate,
                                    'weekend_rate':
                                        weekendRate > 0 ? weekendRate : 0.0,
                                    if (securityDeposit > 0)
                                      'security_deposit': securityDeposit,
                                    'max_guests': maxGuests,
                                    'bedrooms': _profile.showBedroomsAndBathrooms
                                        ? bedrooms
                                        : 0,
                                    'bathrooms':
                                        _profile.showBedroomsAndBathrooms
                                            ? bathrooms
                                            : 0,
                                    'units_count': unitsCount,
                                    'unit_list': builtUnitList,
                                    if (existingBlockedDates.isNotEmpty)
                                      'blocked_dates': existingBlockedDates,
                                    if (target?['ical_url'] != null &&
                                        target!['ical_url'].toString().trim().isNotEmpty)
                                      'ical_url': target['ical_url'].toString().trim(),
                                    'check_in_time': checkInTime,
                                    'check_out_time': checkOutTime,
                                    'amenities': selectedAmenities.toList(),
                                    'modules': existingModules,
                                    if (_profile.isPetHotel &&
                                        roomAcceptedSpecies.isNotEmpty)
                                      'accepted_species':
                                          roomAcceptedSpecies.toList(),
                                    if (_profile.isPetHotel &&
                                        roomMaxPetSize.isNotEmpty)
                                      'max_pet_size': roomMaxPetSize,
                                    if (firstPin.isNotEmpty)
                                      'access_code': firstPin,
                                    if (firstLb.isNotEmpty)
                                      'lockbox_code': firstLb,
                                    if (firstLbLoc.isNotEmpty)
                                      'lockbox_location': firstLbLoc,
                                    if (imageUrl.isNotEmpty)
                                      'image_url': imageUrl,
                                    if (roomGalleryUrls.isNotEmpty)
                                      'gallery_urls': roomGalleryUrls,
                                    if (dimensionsCtrl.text.trim().isNotEmpty)
                                      'dimensions': dimensionsCtrl.text.trim(),
                                    if (descCtrl.text.trim().isNotEmpty)
                                      'description': descCtrl.text.trim(),
                                    'is_active': isActive,
                                  });
                                },
                                child: Text(
                                  isEdit
                                      ? 'stay_rooms.save_changes_btn'.tr()
                                      : _profile.createBtnKey.tr(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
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
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    bedCtrl.dispose();
    for (final c in bedroomLayoutCtrls) { c.dispose(); }
    nightRateCtrl.dispose();
    weekendRateCtrl.dispose();
    securityDepositCtrl.dispose();
    descCtrl.dispose();
    for (final d in unitDrafts) {
      (d['unit_no_ctrl'] as TextEditingController).dispose();
      (d['pin_ctrl'] as TextEditingController).dispose();
      (d['lockbox_ctrl'] as TextEditingController).dispose();
      (d['lockbox_loc_ctrl'] as TextEditingController).dispose();
    }

    if (saved == null) return;
    final updated = _rooms.map((c) => _deepCopyMap(c)).toList();
    if (isEdit) {
      updated[editIndex] = saved;
    } else {
      updated.add(saved);
    }
    final savedRoomId = (saved['id'] ?? saved['name'] ?? '').toString().trim();
    final ok = await _persistRooms(updated, replacedRoomId: savedRoomId);
    if (ok && mounted) {
      HapticFeedback.mediumImpact();
      showGlassToast(
        context,
        isEdit
            ? _profile.updatedToastKey.tr()
            : _profile.createdToastKey.tr(),
      );
    }
  }

  Widget _buildModeChip({
    required String title,
    required String subtitle,
    required List<List<dynamic>> icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final isDark = context.isDarkMode;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: isDark ? 0.18 : 0.12)
              : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? _accent
                : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? _accent : NgamSurfaceTokens.iconMuted(isDark),
              size: 18,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepperTile({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    final isDark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          Row(
            children: [
              IconButton(
                onPressed: value > min ? () => onChanged(value - 1) : null,
                icon: HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                ),
              ),
              Text(
                '$value',
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                onPressed: value < max ? () => onChanged(value + 1) : null,
                icon: HugeIcon(icon: HugeIcons.strokeRoundedAddCircle, color: _accent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(String text) {
    final isDark = context.isDarkMode;
    return Text(
      text,
      style: TextStyle(
        color: NgamSurfaceTokens.textSecondary(isDark),
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildDarkInput({
    required TextEditingController controller,
    required String hint,
    String? prefixText,
    TextInputType? keyboardType,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final isDark = context.isDarkMode;
    final hasError = errorText != null && errorText.trim().isNotEmpty;
    const errColor = Color(0xFFEF4444);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          onChanged: onChanged,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: NgamSurfaceTokens.textMuted(isDark),
              fontSize: 13.5,
            ),
            prefixText: prefixText,
            prefixStyle: TextStyle(
              color: _accent,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
            filled: true,
            fillColor: hasError
                ? errColor.withValues(alpha: isDark ? 0.08 : 0.05)
                : NgamSurfaceTokens.subtleFill(
                    isDark,
                    darkAlpha: 0.05,
                    lightAlpha: 0.045,
                  ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: hasError ? errColor : NgamSurfaceTokens.border(isDark),
                width: hasError ? 1.4 : 1.0,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: hasError ? errColor : NgamSurfaceTokens.border(isDark),
                width: hasError ? 1.4 : 1.0,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: hasError ? errColor : _accent,
                width: 1.5,
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedAlertCircle,
                color: errColor,
                size: 14,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  errorText,
                  style: const TextStyle(
                    color: errColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: _accent));
    }

    int totalUnits = 0;
    double lowestRate = 0.0;
    for (final r in _rooms) {
      if (r['is_active'] == false) continue;
      final u = (r['units_count'] as num?)?.toInt() ?? 1;
      totalUnits += u > 0 ? u : 1;
      final rate = (r['night_rate'] as num?)?.toDouble() ?? 0.0;
      if (rate > 0 && (lowestRate == 0.0 || rate < lowestRate)) {
        lowestRate = rate;
      }
    }

    return RefreshIndicator(
      color: _accent,
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      onRefresh: loadRooms,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: widget.padding,
        children: [
          _buildTopOverviewGrid(totalUnits, lowestRate),
          if (_rooms.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _accent.withValues(alpha: 0.14),
                    ),
                    child: Center(
                      child: HugeIcon(
                        icon: _profile.primaryIcon,
                        color: _accent,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _profile.emptyTitleKey.tr(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _profile.emptyDescKey.tr(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            )
          else
            ...List.generate(_rooms.length, (i) => _buildRoomCard(i)),
          if (widget.footer != null) widget.footer!,
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get _propertyGallery {
    final raw = _operatingHours['property_gallery'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Map<String, dynamic> get _stayPolicies {
    final raw = _operatingHours['stay_policies'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {'cancellation': 'flexible', 'security_deposit': 0};
  }

  Map<String, dynamic> get _petPolicies {
    final raw = _operatingHours['pet_policies'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {
      'accepted_species': ['cat', 'dog', 'rabbit', 'bird', 'small_pet', 'reptile'],
      'accepted_sizes': ['small', 'medium', 'large'],
      'facility_environment': 'all_pets_zoned',
      'require_vaccination': true,
      'require_flea_free': true,
      'require_neutered': false,
      'food_policy': 'both',
      'emergency_vet_policy': true,
      'boarding_notes': '',
    };
  }

  Future<bool> _persistOperatingHoursKey(
    String key,
    dynamic value,
    String successToastKey,
  ) =>
      _persistOperatingHoursKeys({key: value}, successToastKey);

  Future<bool> _persistOperatingHoursKeys(
    Map<String, dynamic> updates,
    String successToastKey,
  ) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final mergedRaw = _deepCopyMap(_operatingHours);
      updates.forEach((k, v) => mergedRaw[k] = v);
      // Strip secrets so public business_settings never leaks merged secrets,
      // while leaving stay_room_secrets intact.
      final merged = await _stripAndPersistSecrets(
        mergedRaw,
        persistSecrets: false,
      );

      final existing = await _client
          .from('business_settings')
          .select('business_id')
          .eq('business_id', _businessId!)
          .maybeSingle();

      if (existing != null) {
        await _client
            .from('business_settings')
            .update({'operating_hours': merged})
            .eq('business_id', _businessId!);
      } else {
        await _client.from('business_settings').insert({
          'business_id': _businessId!,
          'operating_hours': merged,
        });
      }
      BusinessService.invalidateCache();

      if (mounted) {
        setState(() => _operatingHours = merged);
        showGlassToast(context, successToastKey.tr());
      }
      return true;
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] persist ${updates.keys.join(",")} error: $e');
      if (mounted) {
        showGlassToast(context, _profile.saveFailedKey.tr(), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _galleryCategoryLabel(String catKey, String customLabel) {
    if (catKey == 'custom' && customLabel.trim().isNotEmpty) {
      return customLabel.trim();
    }
    return 'stay_gallery.cat_$catKey'.tr();
  }

  Future<void> _openPropertyGalleryEditor() async {
    final List<Map<String, dynamic>> draft =
        _propertyGallery.map((e) => Map<String, dynamic>.from(e)).toList();
    String selectedCat =
        _profile.isPetHotel ? 'pet_enclosures' : 'living_room';
    final customCtrl = TextEditingController();
    final captionCtrl = TextEditingController();
    bool isUploading = false;

    final categories = _profile.isPetHotel
        ? const [
            'pet_exterior',
            'pet_reception',
            'pet_enclosures',
            'pet_play_area',
            'pet_outdoor_yard',
            'pet_grooming_spa',
            'pet_feeding_zone',
            'pet_cctv_safety',
            'custom',
          ]
        : const [
            'exterior',
            'living_room',
            'bedroom',
            'bathroom',
            'kitchen',
            'dining',
            'balcony_view',
            'pool_outdoor',
            'parking',
            'custom',
          ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NgamSurfaceTokens.dialogBg(context.isDarkMode),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
            final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(modalCtx).viewInsets.bottom + 24,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(modalCtx).size.height * 0.85,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _profile.isPetHotel
                          ? 'stay_gallery.pet_editor_title'.tr()
                          : 'stay_gallery.editor_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'stay_gallery.category_label'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: categories.map((c) {
                        final active = selectedCat == c;
                        return GestureDetector(
                          onTap: () => setModal(() => selectedCat = c),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: active
                                  ? _accent.withValues(alpha: isDark ? 0.24 : 0.14)
                                  : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.045),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active ? _accent : NgamSurfaceTokens.border(isDark),
                              ),
                            ),
                            child: Text(
                              'stay_gallery.cat_$c'.tr(),
                              style: TextStyle(
                                color: active ? (isDark ? Colors.white : _accent) : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (selectedCat == 'custom') ...[
                      const SizedBox(height: 10),
                      _checkinField(
                        controller: customCtrl,
                        label: 'stay_gallery.cat_custom'.tr(),
                        hint: 'stay_gallery.custom_label_hint'.tr(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _checkinField(
                            controller: captionCtrl,
                            label: 'stay_gallery.caption_hint'.tr(),
                            hint: 'stay_gallery.caption_hint'.tr(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: isUploading
                                ? null
                                : () async {
                                    final pickedList = await ImagePicker().pickMultiImage();
                                    if (pickedList.isEmpty) return;
                                    setModal(() => isUploading = true);
                                    try {
                                      bool addedAny = false;
                                      for (final picked in pickedList) {
                                        final bytes = await picked.readAsBytes();
                                        final lower = picked.name.toLowerCase();
                                        final mime = lower.endsWith('.png')
                                            ? 'image/png'
                                            : (lower.endsWith('.webp')
                                                ? 'image/webp'
                                                : 'image/jpeg');
                                        final url = await R2StorageService().uploadMedia(
                                          bytes: bytes,
                                          fileName: picked.name,
                                          folder: 'stay_gallery',
                                          mimeType: mime,
                                        );
                                        if (url.isNotEmpty) {
                                          draft.add({
                                            'id': '${DateTime.now().microsecondsSinceEpoch}',
                                            'url': url,
                                            'category': selectedCat,
                                            'custom_label': selectedCat == 'custom'
                                                ? customCtrl.text.trim()
                                                : '',
                                            'caption': captionCtrl.text.trim(),
                                          });
                                          addedAny = true;
                                        }
                                      }
                                      if (addedAny) {
                                        captionCtrl.clear();
                                        await _persistOperatingHoursKey(
                                          'property_gallery',
                                          draft,
                                          'stay_gallery.saved_toast',
                                        );
                                      }
                                    } finally {
                                      if (modalCtx.mounted) {
                                        setModal(() => isUploading = false);
                                      }
                                    }
                                  },
                            icon: isUploading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const HugeIcon(
                                    icon: HugeIcons.strokeRoundedImageAdd02,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                            label: Text(
                              isUploading
                                  ? 'stay_gallery.uploading'.tr()
                                  : 'stay_gallery.add_photo_btn'.tr(),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: draft.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: Text(
                                  'stay_gallery.empty_state'.tr(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            )
                          : GridView.builder(
                              shrinkWrap: true,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 1.15,
                              ),
                              itemCount: draft.length,
                              itemBuilder: (_, idx) {
                                final item = draft[idx];
                                final lbl = _galleryCategoryLabel(
                                  (item['category'] ?? 'custom').toString(),
                                  (item['custom_label'] ?? '').toString(),
                                );
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: NgamNetworkImage(
                                        imageUrl: (item['url'] ?? '').toString(),
                                        fit: BoxFit.cover,
                                        cacheWidth: 240,
                                      ),
                                    ),
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: GestureDetector(
                                        onTap: () async {
                                          setModal(() => draft.removeAt(idx));
                                          await _persistOperatingHoursKey(
                                            'property_gallery',
                                            draft,
                                            'stay_gallery.saved_toast',
                                          );
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.72),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const HugeIcon(
                                            icon: HugeIcons.strokeRoundedDelete02,
                                            color: Colors.redAccent,
                                            size: 13,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 4,
                                      right: 4,
                                      bottom: 4,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.68),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          lbl,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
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

  Future<void> _openStayPoliciesEditor() async {
    final pol = _stayPolicies;
    final petPol = _petPolicies;
    String cancel = (pol['cancellation'] ?? 'flexible').toString();
    final depCtrl = TextEditingController(
      text: ((pol['security_deposit'] ?? 0).toString()),
    );

    // Human Stay House Rules fields
    final quietCtrl = TextEditingController(
      text: (pol['quiet_hours'] ?? '').toString(),
    );
    final rulesCtrl = TextEditingController(
      text: (pol['house_rules'] ?? '').toString(),
    );
    bool noSmoking = pol['no_smoking'] == true;
    bool noParties = pol['no_parties'] == true;
    bool petsAllowedHuman = pol['pets_allowed_human_stay'] == true;

    // Pet Hotel Boarding Policies fields (inclusive across all companion animals)
    final rawSpecies = petPol['accepted_species'];
    final Set<String> acceptedSpecies = (rawSpecies is List && rawSpecies.isNotEmpty)
        ? rawSpecies.map((e) => e.toString().trim().toLowerCase()).toSet()
        : <String>{'cat', 'dog', 'rabbit', 'bird', 'small_pet', 'reptile'};
    final rawSizes = petPol['accepted_sizes'];
    final Set<String> acceptedSizes = (rawSizes is List && rawSizes.isNotEmpty)
        ? rawSizes.map((e) => e.toString().trim().toLowerCase()).toSet()
        : <String>{'small', 'medium', 'large'};
    String facilityEnv =
        (petPol['facility_environment'] ?? 'all_pets_zoned').toString().trim();
    bool reqVacc = petPol['require_vaccination'] != false;
    bool reqFlea = petPol['require_flea_free'] != false;
    bool reqNeutered = petPol['require_neutered'] == true;
    String foodPolicy = (petPol['food_policy'] ?? 'both').toString();
    bool vetConsent = petPol['emergency_vet_policy'] != false;
    final boardingNotesCtrl = TextEditingController(
      text: (petPol['boarding_notes'] ?? '').toString(),
    );

    const policies = ['flexible', 'moderate', 'strict'];
    const speciesChoices = [
      'cat',
      'dog',
      'rabbit',
      'bird',
      'small_pet',
      'reptile',
      'other',
    ];
    const sizeChoices = ['small', 'medium', 'large', 'giant'];
    const envChoices = [
      'all_pets_zoned',
      'cat_only_muslim_friendly',
      'dog_friendly_resort',
      'cage_free_home',
    ];
    const foodChoices = ['bring_own', 'hotel_provided', 'both'];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NgamSurfaceTokens.dialogBg(context.isDarkMode),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
            final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
            final maxH = MediaQuery.sizeOf(modalCtx).height * 0.86;
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(modalCtx).viewInsets.bottom + 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _profile.isPetHotel
                          ? 'stay_policies.pet_card_title'.tr()
                          : 'stay_policies.editor_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'stay_policies.cancel_policy_label'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...policies.map((p) {
                      final active = cancel == p;
                      return GestureDetector(
                        onTap: () => setModal(() => cancel = p),
                        child: Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? _accent.withValues(alpha: isDark ? 0.20 : 0.14)
                                : NgamSurfaceTokens.subtleFill(
                                    isDark,
                                    darkAlpha: 0.04,
                                    lightAlpha: 0.04,
                                  ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: active ? _accent : NgamSurfaceTokens.border(isDark),
                            ),
                          ),
                          child: Text(
                            'stay_policies.policy_$p'.tr(),
                            style: TextStyle(
                              color: active
                                  ? (isDark ? Colors.white : _accent)
                                  : NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    _checkinField(
                      controller: depCtrl,
                      label: 'stay_policies.deposit_label'.tr(),
                      hint: 'stay_policies.deposit_hint'.tr(),
                    ),
                    const SizedBox(height: 16),

                    if (_profile.isPetHotel) ...[
                      Text(
                        'stay_policies.pet_policies_section_title'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'stay_policies.pet_facility_env_label'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: envChoices.map((env) {
                          final active = facilityEnv == env;
                          return GestureDetector(
                            onTap: () => setModal(() => facilityEnv = env),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(
                                        isDark,
                                        darkAlpha: 0.04,
                                        lightAlpha: 0.04,
                                      ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active
                                      ? _accent
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                'stay_policies.pet_env_$env'.tr(),
                                style: TextStyle(
                                  color: active
                                      ? (isDark ? Colors.white : _accent)
                                      : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'stay_policies.pet_accepted_species_label'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: speciesChoices.map((sp) {
                          final active = acceptedSpecies.contains(sp);
                          return GestureDetector(
                            onTap: () => setModal(() {
                              if (active && acceptedSpecies.length > 1) {
                                acceptedSpecies.remove(sp);
                              } else {
                                acceptedSpecies.add(sp);
                              }
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(
                                        isDark,
                                        darkAlpha: 0.04,
                                        lightAlpha: 0.04,
                                      ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active
                                      ? _accent
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                'pet_stay.species_$sp'.tr(),
                                style: TextStyle(
                                  color: active
                                      ? (isDark ? Colors.white : _accent)
                                      : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'stay_policies.pet_accepted_sizes_label'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: sizeChoices.map((sz) {
                          final active = acceptedSizes.contains(sz);
                          return GestureDetector(
                            onTap: () => setModal(() {
                              if (active && acceptedSizes.length > 1) {
                                acceptedSizes.remove(sz);
                              } else {
                                acceptedSizes.add(sz);
                              }
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(
                                        isDark,
                                        darkAlpha: 0.04,
                                        lightAlpha: 0.04,
                                      ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active
                                      ? _accent
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                'pet_stay.size_$sz'.tr(),
                                style: TextStyle(
                                  color: active
                                      ? (isDark ? Colors.white : _accent)
                                      : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.pet_require_vaccine_label'.tr(),
                        subtitle: 'stay_policies.pet_require_vaccine_sub'.tr(),
                        value: reqVacc,
                        onChanged: (v) => setModal(() => reqVacc = v),
                      ),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.pet_require_flea_free_label'.tr(),
                        value: reqFlea,
                        onChanged: (v) => setModal(() => reqFlea = v),
                      ),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.pet_require_neutered_label'.tr(),
                        subtitle: 'stay_policies.pet_require_neutered_sub'.tr(),
                        value: reqNeutered,
                        onChanged: (v) => setModal(() => reqNeutered = v),
                      ),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.pet_vet_consent_label'.tr(),
                        value: vetConsent,
                        onChanged: (v) => setModal(() => vetConsent = v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'stay_policies.pet_food_policy_label'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: foodChoices.map((fc) {
                          final active = foodPolicy == fc;
                          return GestureDetector(
                            onTap: () => setModal(() => foodPolicy = fc),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? _accent.withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(
                                        isDark,
                                        darkAlpha: 0.04,
                                        lightAlpha: 0.04,
                                      ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active
                                      ? _accent
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Text(
                                'stay_policies.pet_food_$fc'.tr(),
                                style: TextStyle(
                                  color: active
                                      ? (isDark ? Colors.white : _accent)
                                      : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      _checkinField(
                        controller: boardingNotesCtrl,
                        label: 'stay_policies.pet_boarding_notes_label'.tr(),
                        hint: 'stay_policies.pet_boarding_notes_hint'.tr(),
                      ),
                    ] else ...[
                      Text(
                        'stay_policies.house_rules_section_title'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _checkinField(
                        controller: quietCtrl,
                        label: 'stay_policies.quiet_hours_label'.tr(),
                        hint: 'stay_policies.quiet_hours_hint'.tr(),
                      ),
                      const SizedBox(height: 8),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.no_smoking_label'.tr(),
                        value: noSmoking,
                        onChanged: (v) => setModal(() => noSmoking = v),
                      ),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.no_parties_label'.tr(),
                        value: noParties,
                        onChanged: (v) => setModal(() => noParties = v),
                      ),
                      NgamSwitchTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        activeColor: _accent,
                        title: 'stay_policies.pets_allowed_label'.tr(),
                        value: petsAllowedHuman,
                        onChanged: (v) => setModal(() => petsAllowedHuman = v),
                      ),
                      const SizedBox(height: 8),
                      _checkinField(
                        controller: rulesCtrl,
                        label: 'stay_policies.house_rules_label'.tr(),
                        hint: 'stay_policies.house_rules_hint'.tr(),
                      ),
                    ],

                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final depVal = double.tryParse(depCtrl.text.trim()) ?? 0;
                          final updates = <String, dynamic>{
                            'stay_policies': {
                              'cancellation': cancel,
                              'security_deposit': depVal < 0 ? 0 : depVal,
                              if (!_profile.isPetHotel) ...{
                                'quiet_hours': quietCtrl.text.trim(),
                                'house_rules': rulesCtrl.text.trim(),
                                'no_smoking': noSmoking,
                                'no_parties': noParties,
                                'pets_allowed_human_stay': petsAllowedHuman,
                              },
                            },
                            if (_profile.isPetHotel)
                              'pet_policies': {
                                'accepted_species': acceptedSpecies.toList(),
                                'accepted_sizes': acceptedSizes.toList(),
                                'facility_environment': facilityEnv,
                                'require_vaccination': reqVacc,
                                'require_flea_free': reqFlea,
                                'require_neutered': reqNeutered,
                                'food_policy': foodPolicy,
                                'emergency_vet_policy': vetConsent,
                                'boarding_notes': boardingNotesCtrl.text.trim(),
                              },
                          };
                          final ok = await _persistOperatingHoursKeys(
                            updates,
                            'stay_policies.saved_toast',
                          );
                          if (ok && modalCtx.mounted) {
                            Navigator.of(modalCtx).pop();
                          }
                        },
                        child: Text(
                          'stay_policies.save_btn'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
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

  Widget _buildRoomCard(int index) {
    final isDark = context.isDarkMode;
    final r = _rooms[index];
    final modeOption = _profile.modeForId(r['unit_mode']?.toString());
    final String name = _displayRoomTitle(r);
    final String bedType = (r['bed_type'] ?? '').toString();
    final double nightRate = (r['night_rate'] as num?)?.toDouble() ?? 0.0;
    final double weekendRate = (r['weekend_rate'] as num?)?.toDouble() ?? 0.0;
    final int maxGuests = (r['max_guests'] as num?)?.toInt() ?? 2;
    final int bedrooms = (r['bedrooms'] as num?)?.toInt() ?? 0;
    final int bathrooms = (r['bathrooms'] as num?)?.toInt() ?? 0;
    final int unitsCount = (r['units_count'] as num?)?.toInt() ?? 1;
    final String imageUrl = _effectiveRoomPhoto(r);
    final bool isActive = r['is_active'] != false;
    final List<String> amenities = (r['amenities'] is List)
        ? (r['amenities'] as List).map((e) => e.toString()).toList()
        : const [];
    final List<String> roomSpecies = (r['accepted_species'] is List)
        ? (r['accepted_species'] as List)
            .map((e) => e.toString().trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toList()
        : const [];
    final String roomMaxSize =
        (r['max_pet_size'] ?? '').toString().trim().toLowerCase();

    Widget chip(String text, Color color) {
      final effective = NgamSurfaceTokens.readableAccent(color, isDark);
      return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: effective.withValues(alpha: isDark ? 0.14 : 0.12),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: effective.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: effective,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isActive
              ? _accent.withValues(alpha: 0.28)
              : NgamSurfaceTokens.border(isDark),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: (isActive ? _accent : NgamSurfaceTokens.textMuted(isDark))
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                clipBehavior: Clip.antiAlias,
                child: imageUrl.isNotEmpty
                    ? NgamNetworkImage(
                        imageUrl: imageUrl,
                        width: 50,
                        height: 50,
                        cacheWidth: 200,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Center(
                          child: HugeIcon(
                            icon: modeOption.icon,
                            color: isActive ? _accent : NgamSurfaceTokens.textMuted(isDark),
                            size: 22,
                          ),
                        ),
                      )
                    : Center(
                        child: HugeIcon(
                          icon: modeOption.icon,
                          color: isActive ? _accent : NgamSurfaceTokens.textMuted(isDark),
                          size: 22,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isActive ? NgamSurfaceTokens.textPrimary(isDark) : NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (bedType.isNotEmpty)
                      Text(
                        bedType,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              NgamSwitch(
                value: isActive,
                activeColor: _accent,
                onChanged: (v) => _toggleRoomActive(index, v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip(modeOption.labelKey.tr(), _accentText(isDark)),
              chip(
                'RM${_fmtMoney(nightRate)} ${'stay_rooms.per_night'.tr()}',
                _accent,
              ),
              if (weekendRate > 0)
                chip(
                  'stay_rooms.weekend_badge'.tr(args: [_fmtMoney(weekendRate)]),
                  _profile.isPetHotel
                      ? const Color(0xFFFB7185)
                      : const Color(0xFFF59E0B),
                ),
              chip(
                _profile.capacityBadgeKey.tr(args: ['$maxGuests']),
                const Color(0xFF38BDF8),
              ),
              if (_profile.isPetHotel && roomSpecies.isNotEmpty)
                chip(
                  roomSpecies.map((s) => 'pet_stay.species_$s'.tr()).join(', '),
                  const Color(0xFF10B981),
                ),
              if (_profile.isPetHotel && roomMaxSize.isNotEmpty)
                chip(
                  'pet_stay.size_$roomMaxSize'.tr(),
                  const Color(0xFF818CF8),
                ),
              if (_profile.showBedroomsAndBathrooms && bedrooms > 0)
                chip(
                  'stay_rooms.bedrooms_badge'.tr(args: ['$bedrooms']),
                  const Color(0xFF34D399),
                ),
              if (_profile.showBedroomsAndBathrooms && bathrooms > 0)
                chip(
                  'stay_rooms.bathrooms_badge'.tr(args: ['$bathrooms']),
                  const Color(0xFF60A5FA),
                ),
              if (unitsCount > 1)
                chip(
                  _profile.unitsBadgeKey.tr(args: ['$unitsCount']),
                  const Color(0xFFF472B6),
                ),
              for (final ak in amenities.take(3))
                chip(_profile.amenityLabelKey(ak).tr(), NgamSurfaceTokens.textSecondary(isDark)),
              if (r['unit_list'] is List) ...() {
                final uList = (r['unit_list'] as List).whereType<Map>().toList();
                final cleaningCnt = uList
                    .where((u) => (u['status'] ?? 'available') == 'cleaning')
                    .length;
                final maintCnt = uList
                    .where((u) => (u['status'] ?? 'available') == 'maintenance')
                    .length;
                final availCnt = uList.length - cleaningCnt - maintCnt;
                return <Widget>[
                  if (cleaningCnt > 0 || maintCnt > 0)
                    chip(
                      'stay_rooms.units_available_badge'
                          .tr(args: ['$availCnt', '${uList.length}']),
                      const Color(0xFF22C55E),
                    ),
                  if (cleaningCnt > 0)
                    chip(
                      'stay_rooms.units_cleaning_badge'.tr(args: ['$cleaningCnt']),
                      const Color(0xFFF59E0B),
                    ),
                  if (maintCnt > 0)
                    chip(
                      'stay_rooms.units_maintenance_badge'.tr(args: ['$maintCnt']),
                      const Color(0xFFEF4444),
                    ),
                ];
              }(),
              if (((r['security_deposit'] as num?)?.toDouble() ?? 0.0) > 0)
                chip(
                  'stay_rooms.deposit_badge'.tr(
                    args: [_fmtMoney((r['security_deposit'] as num).toDouble())],
                  ),
                  const Color(0xFFA78BFA),
                ),
              if (r['blocked_dates'] is List &&
                  (r['blocked_dates'] as List).isNotEmpty)
                chip(
                  'stay_rooms.block_dates_badge'.tr(
                    args: ['${(r['blocked_dates'] as List).length}'],
                  ),
                  const Color(0xFFF97316),
                ),
              if ((r['access_code']?.toString().trim().isNotEmpty ?? false) ||
                  (r['lockbox_code']?.toString().trim().isNotEmpty ?? false))
                chip('stay_rooms.custom_pin_badge'.tr(), const Color(0xFF00E5FF)),
              if (!isActive)
                chip('stay_rooms.badge_maintenance'.tr(), Colors.redAccent),
            ],
          ),
          if (r['unit_list'] is List && (r['unit_list'] as List).isNotEmpty) ...() {
            final uList = (r['unit_list'] as List).whereType<Map>().toList();
            final bool isSingleUnnumberedUnit = uList.length == 1 &&
                (uList.first['unit_no'] ?? '').toString().trim().isEmpty;
            return <Widget>[
              const SizedBox(height: 10),
              Text(
                isSingleUnnumberedUnit
                    ? 'stay_rooms.quick_status_single_hint'.tr()
                    : 'stay_rooms.quick_status_hint'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(uList.length, (uIdx) {
                  final u = uList[uIdx];
                  final uNo = (u['unit_no'] ?? '').toString().trim();
                  final labelNo = uNo.isNotEmpty ? uNo : '#${uIdx + 1}';
                  final st = (u['status'] ?? 'available').toString();
                  final Color stColor = st == 'cleaning'
                      ? (isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309))
                      : (st == 'maintenance'
                          ? const Color(0xFFEF4444)
                          : (isDark ? const Color(0xFF22C55E) : const Color(0xFF059669)));
                  final String stText = st == 'cleaning'
                      ? 'stay_rooms.unit_status_cleaning'.tr()
                      : (st == 'maintenance'
                          ? 'stay_rooms.unit_status_maintenance'.tr()
                          : 'stay_rooms.unit_status_available'.tr());
                  return GestureDetector(
                    onTap: () => _cycleUnitStatus(index, uIdx),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: stColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: stColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        isSingleUnnumberedUnit ? stText : '$labelNo • $stText',
                        style: TextStyle(
                          color: stColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ];
          }(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _openBlockDatesSheet(index),
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF97316).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: const Color(0xFFF97316).withValues(alpha: 0.32),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const HugeIcon(
                          icon: HugeIcons.strokeRoundedCalendar03,
                          color: Color(0xFFF97316),
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'stay_rooms.block_dates_btn'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFF97316),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () => openRoomEditor(editIndex: index),
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedPencilEdit02,
                          color: _accentText(isDark),
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'common.edit'.tr(),
                          style: TextStyle(
                            color: _accentText(isDark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () => _deleteRoom(index),
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.32),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const HugeIcon(
                          icon: HugeIcons.strokeRoundedDelete02,
                          color: Color(0xFFEF4444),
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'common.delete'.tr(),
                          style: const TextStyle(
                            color: Color(0xFFEF4444),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _cycleUnitStatus(int roomIndex, int unitIndex) async {
    if (roomIndex < 0 || roomIndex >= _rooms.length) return;
    final updated = _rooms.map((c) => Map<String, dynamic>.from(c)).toList();
    final room = updated[roomIndex];
    if (room['unit_list'] is! List) return;
    final uList = (room['unit_list'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    if (unitIndex < 0 || unitIndex >= uList.length) return;
    final curr = (uList[unitIndex]['status'] ?? 'available').toString();
    final next = curr == 'available'
        ? 'cleaning'
        : (curr == 'cleaning' ? 'maintenance' : 'available');
    uList[unitIndex]['status'] = next;
    room['unit_list'] = uList;
    HapticFeedback.lightImpact();
    await _persistRooms(updated);
  }

  Future<void> _openBlockDatesSheet(int roomIndex) async {
    if (roomIndex < 0 || roomIndex >= _rooms.length) return;
    await showUnifiedBlockDatesSheet(
      context,
      businessId: _businessId,
      initialRooms: _rooms,
      initialRoomIndex: roomIndex,
      onRoomsUpdated: (updated) async {
        // Hanya kemas kini blocked_dates & ical_url supaya rahsia PIN/lockbox kekal selamat
        final merged = _rooms.map((c) => Map<String, dynamic>.from(c)).toList();
        for (int i = 0; i < merged.length && i < updated.length; i++) {
          merged[i]['blocked_dates'] = updated[i]['blocked_dates'];
          if (updated[i]['ical_url'] != null) {
            merged[i]['ical_url'] = updated[i]['ical_url'];
          }
        }
        await _persistRooms(merged);
      },
    );
  }
}
