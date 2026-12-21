import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/r2_storage_service.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../shared/widgets/unified_block_dates_sheet.dart';
import '../../../widgets/ngam_network_image.dart';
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
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _profile.accentColor,
        foregroundColor: Colors.white,
        onPressed: () => _bodyKey.currentState?.openRoomEditor(),
        icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01),
        label: Text(
          _profile.addBtnKey.tr(),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  GlassNavButton(
                    icon: HugeIcons.strokeRoundedArrowLeft01,
                    onTap: () => context.pop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _profile.pageTitleKey.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _profile.pageSubtitleKey.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StayRoomsManagementBody(
                key: _bodyKey,
                onProfileLoaded: (p) {
                  if (mounted && p.kind != _profile.kind) {
                    setState(() => _profile = p);
                  }
                },
              ),
            ),
          ],
        ),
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
  static const Color _cardDark = Color(0xFF141422);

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

  final _client = Supabase.instance.client;
  final _businessService = BusinessService();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _businessId;
  late StayProfileConfig _profile;
  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _rooms = [];

  Color get _accent => _profile.accentColor;
  Color get _accentDark => _profile.accentSecondary;
  Color get _accentSoft =>
      _profile.isPetHotel ? const Color(0xFFFDE68A) : const Color(0xFFC4B5FD);

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile ?? StayProfileConfig.homestay;
    loadRooms();
  }

  Future<void> loadRooms() async {
    setState(() => _isLoading = true);
    try {
      final profile = await _businessService.getBusinessProfile();
      if (profile == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _businessId = profile['id']?.toString();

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
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          } else {
            _rooms = [];
          }
        } else {
          _operatingHours = {};
          _rooms = [];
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
              industry: profile['industry']?.toString(),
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

  /// Asingkan PIN, kod lockbox & kata laluan Wi-Fi daripada operating_hours
  /// supaya tidak terdedah secara awam, dan simpan dalam jadual `stay_room_secrets`.
  Future<Map<String, dynamic>> _stripAndPersistSecrets(
    Map<String, dynamic> opHours,
  ) async {
    final cleaned = Map<String, dynamic>.from(opHours);
    final checkinSec = <String, dynamic>{};
    final roomSec = <String, dynamic>{};

    if (cleaned['checkin_config'] is Map) {
      final cc = Map<String, dynamic>.from(cleaned['checkin_config'] as Map);
      for (final k in const ['access_code', 'lockbox_code', 'lockbox_location', 'wifi_password']) {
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
        final r = Map<String, dynamic>.from(item);
        final rid = (r['id'] ?? r['name'] ?? '').toString().trim();
        final rSec = <String, dynamic>{};
        for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
          final v = (r.remove(k) ?? '').toString().trim();
          if (v.isNotEmpty) rSec[k] = v;
        }
        if (r['unit_list'] is List) {
          final cleanUnits = <Map<String, dynamic>>[];
          final uSecMap = <String, dynamic>{};
          for (final uItem in (r['unit_list'] as List).whereType<Map>()) {
            final u = Map<String, dynamic>.from(uItem);
            final uno = (u['unit_no'] ?? '').toString().trim();
            final uSec = <String, dynamic>{};
            for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
              final v = (u.remove(k) ?? '').toString().trim();
              if (v.isNotEmpty) uSec[k] = v;
            }
            if (uno.isNotEmpty && uSec.isNotEmpty) uSecMap[uno] = uSec;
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

    if (_businessId != null) {
      try {
        await _client.from('stay_room_secrets').upsert({
          'business_id': _businessId!,
          'checkin_secrets': checkinSec,
          'room_secrets': roomSec,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (e) {
        debugPrint('[StayRooms] stay_room_secrets upsert notice: $e');
      }
    }
    return cleaned;
  }

  Future<void> _mergeSecretsFromDb(Map<String, dynamic> opHours) async {
    if (_businessId == null) return;
    try {
      final sec = await _client
          .from('stay_room_secrets')
          .select('checkin_secrets, room_secrets')
          .eq('business_id', _businessId!)
          .maybeSingle();
      if (sec == null) return;
      final cSec = sec['checkin_secrets'] is Map
          ? Map<String, dynamic>.from(sec['checkin_secrets'] as Map)
          : const <String, dynamic>{};
      final rSec = sec['room_secrets'] is Map
          ? Map<String, dynamic>.from(sec['room_secrets'] as Map)
          : const <String, dynamic>{};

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
          final r = Map<String, dynamic>.from(item);
          final rid = (r['id'] ?? r['name'] ?? '').toString().trim();
          final rs = rSec[rid];
          if (rs is Map) {
            for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
              if (rs[k] != null) r[k] = rs[k];
            }
            final uSecMap = rs['units'];
            if (uSecMap is Map && r['unit_list'] is List) {
              r['unit_list'] = (r['unit_list'] as List).map((uItem) {
                if (uItem is! Map) return uItem;
                final u = Map<String, dynamic>.from(uItem);
                final uno = (u['unit_no'] ?? '').toString().trim();
                final us = uSecMap[uno];
                if (us is Map) {
                  for (final k in const ['pin', 'lockbox_code', 'lockbox_location']) {
                    if (us[k] != null) u[k] = us[k];
                  }
                }
                return u;
              }).toList();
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

  Future<bool> _persistRooms(List<Map<String, dynamic>> updated) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final mergedRaw = Map<String, dynamic>.from(_operatingHours);
      mergedRaw['rooms'] = updated;
      final merged = await _stripAndPersistSecrets(mergedRaw);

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
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  Future<bool> _persistCheckinConfig(Map<String, dynamic> config) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final mergedRaw = Map<String, dynamic>.from(_operatingHours);
      mergedRaw['checkin_config'] = config;
      final merged = await _stripAndPersistSecrets(mergedRaw);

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
    String method = (cfg['method'] ?? 'reception').toString();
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

    final methods = [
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
      backgroundColor: const Color(0xFF11131F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
            final needsCode = method == 'smart_lock' || method == 'lockbox';
            final needsLockboxLoc = method == 'lockbox';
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
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'checkin_guide.section_title'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'checkin_guide.section_sub'.tr(),
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'checkin_guide.method_label'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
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
                                  ? _accent.withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: active ? _accent : Colors.white12,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                HugeIcon(
                                  icon: m.$3,
                                  size: 15,
                                  color: active ? _accentSoft : Colors.white60,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  m.$2,
                                  style: TextStyle(
                                    color: active ? Colors.white : Colors.white70,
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
                    const SizedBox(height: 14),
                    Text(
                      'checkin_guide.unlock_timing_label'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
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
                                  ? _accent.withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active ? _accent : Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: Text(
                              t.$2,
                              style: TextStyle(
                                color: active ? Colors.white : Colors.white70,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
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
                      label: 'checkin_guide.instructions_label'.tr(),
                      hint: 'checkin_guide.instructions_hint'.tr(),
                      maxLines: 3,
                    ),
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
                    const SizedBox(height: 12),
                    _checkinField(
                      controller: parkCtrl,
                      label: 'checkin_guide.parking_label'.tr(),
                      hint: 'checkin_guide.parking_hint'.tr(),
                    ),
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
                            'unlock_before_minutes': unlockBeforeMinutes,
                            'main_entrance_code': mainEntranceCtrl.text.trim(),
                            'access_code': codeCtrl.text.trim(),
                            'lockbox_code': lockboxCodeCtrl.text.trim(),
                            'lockbox_location': locCtrl.text.trim(),
                            'instructions': instCtrl.text.trim(),
                            'wifi_name': wifiNameCtrl.text.trim(),
                            'wifi_password': wifiPassCtrl.text.trim(),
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
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: const TextStyle(color: Colors.white, fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.white12),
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: gradient == null ? _cardDark : null,
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: borderColor ?? Colors.white.withValues(alpha: 0.08),
          ),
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
                      color: Colors.white.withValues(alpha: 0.45),
                      size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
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
              style: const TextStyle(
                color: Colors.white60,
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

    final card1 = _buildGridTile(
      icon: _profile.primaryIcon,
      iconColor: _accent,
      title: 'stay_rooms.summary_units_types'
          .tr(args: ['${_rooms.length}', '$totalUnits']),
      subtitle: lowestRate > 0
          ? 'stay_rooms.summary_from_night'.tr(args: [_fmtMoney(lowestRate)])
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
      icon: HugeIcons.strokeRoundedKey01,
      iconColor: const Color(0xFF10B981),
      title: 'stay_checkin.guide_title'.tr(),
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
      title: 'stay_policies.card_title'.tr(),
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

  Widget _buildCheckinGuideCard() {
    final cfg = _checkinConfig;
    final method = (cfg['method'] ?? '').toString();
    final hasConfig = method.isNotEmpty;
    final methodLabel = method == 'smart_lock'
        ? 'checkin_guide.method_smart_lock'.tr()
        : (method == 'lockbox'
            ? 'checkin_guide.method_lockbox'.tr()
            : (method == 'meet_host'
                ? 'checkin_guide.method_meet_host'.tr()
                : 'checkin_guide.method_reception'.tr()));

    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedKey01,
              color: Color(0xFF10B981),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'checkin_guide.section_title'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hasConfig
                      ? methodLabel
                      : 'checkin_guide.not_configured'.tr(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasConfig ? const Color(0xFF34D399) : Colors.white54,
                    fontSize: 11.5,
                    fontWeight: hasConfig ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _openCheckinGuideEditor,
            style: TextButton.styleFrom(
              backgroundColor: _accent.withValues(alpha: 0.18),
              foregroundColor: _accentSoft,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            child: Text(
              'checkin_guide.edit_btn'.tr(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtMoney(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<void> _toggleRoomActive(int index, bool value) async {
    final updated = _rooms.map((c) => Map<String, dynamic>.from(c)).toList();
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
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        title: Text(
          _profile.deleteTitleKey.tr(),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          _profile.deleteConfirmKey.tr(args: [roomName]),
          style: const TextStyle(color: Colors.white70, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'common.cancel'.tr(),
              style: const TextStyle(color: Colors.white54),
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
      ),
    );
    if (confirm != true) return;
    final deletedRoom = Map<String, dynamic>.from(_rooms[index]);
    final updated = _rooms.map((c) => Map<String, dynamic>.from(c)).toList()
      ..removeAt(index);
    final ok = await _persistRooms(updated);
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
        builder: (ctx, setModal) => Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
          padding: EdgeInsets.fromLTRB(
            20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFF141726),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40, height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54, size: 20),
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
                                color: Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: _accent.withValues(alpha: 0.4)),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: imageUrl.isNotEmpty
                                  ? NgamNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, cacheWidth: 200)
                                  : HugeIcon(icon: HugeIcons.strokeRoundedImageAdd01, color: _accentSoft, size: 24),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'stay_rooms.extra_photos_label'.tr(args: ['${galleryUrls.length}']),
                                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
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
                                      style: TextStyle(color: _accentSoft, fontSize: 12, fontWeight: FontWeight.w700),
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
                                color: active ? _accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(color: active ? _accent : Colors.white.withValues(alpha: 0.10)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(active ? '$c× $bt' : '+ $bt',
                                      style: TextStyle(color: active ? Colors.white : Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w700)),
                                  if (active) ...[
                                    const SizedBox(width: 4),
                                    GestureDetector(
                                      onTap: () => setModal(() {
                                        if (c <= 1) bedCounts.remove(bt); else bedCounts[bt] = c - 1;
                                        syncBeds();
                                      }),
                                      child: const HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle, size: 14, color: Colors.white70),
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
                                color: on ? _accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(color: on ? _accent : Colors.white.withValues(alpha: 0.10)),
                              ),
                              child: Text(_profile.amenityLabelKey(ak).tr(),
                                  style: TextStyle(color: on ? Colors.white : Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600)),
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
        ),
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
    String checkInTime =
        (target?['check_in_time'] ?? '15:00').toString().trim();
    String checkOutTime =
        (target?['check_out_time'] ?? '12:00').toString().trim();
    final bool isActive = target?['is_active'] ?? true;
    String imageUrl = (target?['image_url'] ?? '').toString().trim();
    final List<String> roomGalleryUrls = (target?['gallery_urls'] is List)
        ? (target!['gallery_urls'] as List)
            .map((e) => e.toString().trim())
            .where((u) => u.isNotEmpty)
            .toList()
        : <String>[];
    bool isUploadingImg = false;

    final Set<String> selectedAmenities = {
      if (target?['amenities'] is List)
        ...(target!['amenities'] as List).map((e) => e.toString())
      else if (_profile.isPetHotel)
        ...['ac', 'pet_litter', 'pet_filtered_water']
      else
        ...['wifi', 'ac', 'parking'],
    };

    final String modalTitle =
        isEdit ? _profile.editTitleKey.tr() : _profile.addTitleKey.tr();

    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final activeModeOption = _profile.modeForId(unitMode);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.92,
                ),
                decoration: BoxDecoration(
                  color: _cardDark,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.1),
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
                        color: Colors.white24,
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
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Color(0x18FFFFFF)),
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
                                      }),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 16),

                            _fieldLabel(_profile.photoLabelKey.tr()),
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
                                        final lower = picked.name.toLowerCase();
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
                                  color: Colors.white.withValues(alpha: 0.04),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: imageUrl.isNotEmpty
                                        ? _accent.withValues(alpha: 0.55)
                                        : Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (imageUrl.isNotEmpty)
                                      NgamNetworkImage(
                                        imageUrl: imageUrl,
                                        cacheWidth: 600,
                                        fit: BoxFit.cover,
                                      )
                                    else
                                      Column(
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
                                            'stay_rooms.photo_upload_hint'.tr(),
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (isUploadingImg)
                                      Container(
                                        color:
                                            Colors.black.withValues(alpha: 0.6),
                                        alignment: Alignment.center,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: _accent,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'stay_rooms.photo_uploading'.tr(),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (imageUrl.isNotEmpty)
                                      Positioned(
                                        right: 8,
                                        bottom: 8,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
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
                                            'stay_rooms.photo_change_hint'.tr(),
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
                            const SizedBox(height: 16),

                            // Tambahan foto bilik (boleh pilih banyak serentak)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'stay_rooms.extra_photos_label'
                                        .tr(args: ['${roomGalleryUrls.length}']),
                                    style: const TextStyle(
                                      color: Colors.white70,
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
                            _fieldLabel((unitMode == 'whole_unit' ? 'stay_rooms.unit_name_label' : 'stay_rooms.room_name_label').tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: nameCtrl,
                              hint: activeModeOption.nameHintKey.tr(),
                            ),
                            const SizedBox(height: 14),

                            _fieldLabel('stay_rooms.bed_layout_label'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: bedCtrl,
                              hint: _profile.fieldLayoutHintKey.tr(),
                            ),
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
                                            ? _accent.withValues(alpha: 0.22)
                                            : Colors.white.withValues(alpha: 0.05),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: active
                                              ? _accent
                                              : Colors.white.withValues(alpha: 0.10),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            active ? '$count× $bt' : '+ $bt',
                                            style: TextStyle(
                                              color: active ? Colors.white : Colors.white70,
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
                                              child: const HugeIcon(
                                                icon: HugeIcons.strokeRoundedRemoveCircle,
                                                size: 14,
                                                color: Colors.white70,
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

                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _fieldLabel(
                                          'stay_rooms.field_night_rate'.tr()),
                                      const SizedBox(height: 6),
                                      _buildDarkInput(
                                        controller: nightRateCtrl,
                                        hint: _defaultRateText(unitMode),
                                        prefixText: 'RM ',
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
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
                                          'stay_rooms.field_weekend_rate'.tr()),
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
                            const SizedBox(height: 16),

                            _fieldLabel('stay_rooms.field_checkin_time'.tr()),
                            const SizedBox(height: 8),
                            Row(
                              children: _checkInOptions.map((t) {
                                final active = checkInTime == t;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: t == _checkInOptions.last ? 0 : 8,
                                    ),
                                    child: GestureDetector(
                                      onTap: () => setModalState(
                                          () => checkInTime = t),
                                      child: Container(
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? _accent.withValues(alpha: 0.22)
                                              : Colors.white
                                                  .withValues(alpha: 0.05),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _accent
                                                : Colors.white
                                                    .withValues(alpha: 0.1),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? _accentSoft
                                                  : Colors.white70,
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

                            _fieldLabel('stay_rooms.field_checkout_time'.tr()),
                            const SizedBox(height: 8),
                            Row(
                              children: _checkOutOptions.map((t) {
                                final active = checkOutTime == t;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: t == _checkOutOptions.last ? 0 : 8,
                                    ),
                                    child: GestureDetector(
                                      onTap: () => setModalState(
                                          () => checkOutTime = t),
                                      child: Container(
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? _accent.withValues(alpha: 0.22)
                                              : Colors.white
                                                  .withValues(alpha: 0.05),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _accent
                                                : Colors.white
                                                    .withValues(alpha: 0.1),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? _accentSoft
                                                  : Colors.white70,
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
                                                    ? _accent.withValues(alpha: 0.22)
                                                    : Colors.white.withValues(alpha: 0.05),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: isStudio == m.$1
                                                      ? _accent
                                                      : Colors.white.withValues(alpha: 0.10),
                                                ),
                                              ),
                                              child: Text(
                                                m.$2,
                                                style: TextStyle(
                                                  color: isStudio == m.$1 ? Colors.white : Colors.white70,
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
                                      color: Colors.white.withValues(alpha: 0.04),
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
                                                      color: _accentSoft,
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                  Text(
                                                    'stay_rooms.bedroom_layouts_sub'.tr(),
                                                    style: const TextStyle(color: Colors.white54, fontSize: 11),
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
                                                  setModalState(() => childRooms[ci] = updated);
                                                }
                                              },
                                              child: Container(
                                                margin: const EdgeInsets.only(bottom: 8),
                                                padding: const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  color: Colors.white.withValues(alpha: 0.05),
                                                  borderRadius: BorderRadius.circular(12),
                                                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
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
                                                          : Center(child: HugeIcon(icon: HugeIcons.strokeRoundedBed, color: _accentSoft, size: 20)),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            (childRooms[ci]['name'] ?? 'Bilik ${ci + 1}').toString(),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: const TextStyle(
                                                              color: Colors.white,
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
                                                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    GestureDetector(
                                                      onTap: () => setModalState(() {
                                                        childRooms.removeAt(ci);
                                                        bedrooms = childRooms.length;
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
                                          ? _accent.withValues(alpha: 0.18)
                                          : Colors.white
                                              .withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(100),
                                      border: Border.all(
                                        color: active
                                            ? _accent
                                            : Colors.white
                                                .withValues(alpha: 0.1),
                                      ),
                                    ),
                                    child: Text(
                                      _profile.amenityLabelKey(ak).tr(),
                                      style: TextStyle(
                                        color: active
                                            ? _accentSoft
                                            : Colors.white70,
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
                                color: const Color(0xFF00E5FF)
                                    .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFF00E5FF)
                                      .withValues(alpha: 0.22),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const HugeIcon(
                                        icon: HugeIcons.strokeRoundedKey01,
                                        size: 16,
                                        color: Color(0xFF00E5FF),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'stay_rooms.unit_list_title'.tr(),
                                          style: const TextStyle(
                                            color: Color(0xFF00E5FF),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'stay_rooms.unit_list_hint'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white60,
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
                                        color:
                                            Colors.white.withValues(alpha: 0.04),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.08),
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
                                                    color: _accentSoft,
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
                                                                  alpha: 0.22,
                                                                )
                                                              : Colors.white
                                                                  .withValues(
                                                                  alpha: 0.05,
                                                                ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(8),
                                                          border: Border.all(
                                                            color: active
                                                                ? opt.$3
                                                                : Colors.white
                                                                    .withValues(
                                                                    alpha: 0.1,
                                                                  ),
                                                          ),
                                                        ),
                                                        child: Text(
                                                          opt.$2,
                                                          style: TextStyle(
                                                            color: active
                                                                ? opt.$3
                                                                : Colors
                                                                    .white60,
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
                                            'stay_rooms.unit_no_label'.tr(),
                                            style: const TextStyle(
                                              color: Colors.white60,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          _buildDarkInput(
                                            controller: draft['unit_no_ctrl']
                                                as TextEditingController,
                                            hint: 'stay_rooms.unit_no_hint'.tr(),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            checkinMethod == 'lockbox'
                                                ? 'stay_rooms.unit_lockbox_label'.tr()
                                                : 'stay_rooms.unit_pin_label'.tr(),
                                            style: const TextStyle(
                                              color: Colors.white60,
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
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            decoration: InputDecoration(
                                              hintText: checkinMethod == 'lockbox'
                                                  ? 'stay_rooms.unit_lockbox_hint'.tr()
                                                  : 'stay_rooms.unit_pin_hint'.tr(),
                                              hintStyle: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.35),
                                                fontSize: 13,
                                              ),
                                              filled: true,
                                              fillColor: Colors.white.withValues(alpha: 0.05),
                                              contentPadding: const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 11,
                                              ),
                                              border: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(12),
                                                borderSide: BorderSide(
                                                  color: Colors.white.withValues(alpha: 0.10),
                                                ),
                                              ),
                                              enabledBorder: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(12),
                                                borderSide: BorderSide(
                                                  color: Colors.white.withValues(alpha: 0.10),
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
                                                  color: Colors.white54,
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
                                  final cleanName = nameCtrl.text.trim();
                                  if (cleanName.isEmpty) {
                                    showGlassToast(
                                      ctx,
                                      _profile.nameRequiredKey.tr(),
                                      isError: true,
                                    );
                                    return;
                                  }
                                  final nightRate = double.tryParse(
                                          nightRateCtrl.text.trim()) ??
                                      0.0;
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
                                    final uPin =
                                        (d['pin_ctrl'] as TextEditingController)
                                            .text
                                            .trim();
                                    final uLb = (d['lockbox_ctrl']
                                            as TextEditingController)
                                        .text
                                        .trim();
                                    final uLbLoc = (d['lockbox_loc_ctrl']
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
                                    'check_in_time': checkInTime,
                                    'check_out_time': checkOutTime,
                                    'amenities': selectedAmenities.toList(),
                                    'modules': existingModules,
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
    final updated = _rooms.map((c) => Map<String, dynamic>.from(c)).toList();
    if (isEdit) {
      updated[editIndex] = saved;
    } else {
      updated.add(saved);
    }
    final ok = await _persistRooms(updated);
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? _accent
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? _accent : Colors.white54,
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
                      color: selected ? Colors.white : Colors.white70,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          Row(
            children: [
              IconButton(
                onPressed: value > min ? () => onChanged(value - 1) : null,
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle,
                  color: Colors.white70,
                ),
              ),
              Text(
                '$value',
                style: const TextStyle(
                  color: Colors.white,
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

  Widget _fieldLabel(String text) => Text(
        text,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      );

  Widget _buildDarkInput({
    required TextEditingController controller,
    required String hint,
    String? prefixText,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 13.5),
        prefixText: prefixText,
        prefixStyle: TextStyle(
          color: _accent,
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _accent, width: 1.4),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
      backgroundColor: _cardDark,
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
                color: _cardDark,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _profile.emptyDescKey.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white54,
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

  Future<bool> _persistOperatingHoursKey(
    String key,
    dynamic value,
    String successToastKey,
  ) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final merged = Map<String, dynamic>.from(_operatingHours);
      merged[key] = value;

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

      if (mounted) {
        setState(() => _operatingHours = merged);
        showGlassToast(context, successToastKey.tr());
      }
      return true;
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] persist $key error: $e');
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

  Widget _buildPropertyGalleryCard() {
    final photos = _propertyGallery;
    return GestureDetector(
      onTap: _openPropertyGalleryEditor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _cardDark,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: HugeIcon(
                      icon: HugeIcons.strokeRoundedImage02,
                      color: _accent,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'stay_gallery.card_title'.tr(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        photos.isEmpty
                            ? 'stay_gallery.card_subtitle_empty'.tr()
                            : 'stay_gallery.card_subtitle_count'.tr(args: ['${photos.length}']),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'stay_gallery.manage_btn'.tr(),
                    style: TextStyle(
                      color: _accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (photos.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 62,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length > 8 ? 8 : photos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final p = photos[i];
                    final url = (p['url'] ?? '').toString();
                    final label = _galleryCategoryLabel(
                      (p['category'] ?? 'custom').toString(),
                      (p['custom_label'] ?? '').toString(),
                    );
                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: NgamNetworkImage(
                            imageUrl: url,
                            width: 84,
                            height: 62,
                            fit: BoxFit.cover,
                            cacheWidth: 200,
                          ),
                        ),
                        Positioned(
                          left: 4,
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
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
          ],
        ),
      ),
    );
  }

  Future<void> _openPropertyGalleryEditor() async {
    final List<Map<String, dynamic>> draft =
        _propertyGallery.map((e) => Map<String, dynamic>.from(e)).toList();
    String selectedCat = 'living_room';
    final customCtrl = TextEditingController();
    final captionCtrl = TextEditingController();
    bool isUploading = false;

    const categories = [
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
      backgroundColor: const Color(0xFF11131F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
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
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'stay_gallery.editor_title'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'stay_gallery.category_label'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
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
                                  ? _accent.withValues(alpha: 0.24)
                                  : Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active ? _accent : Colors.white12,
                              ),
                            ),
                            child: Text(
                              'stay_gallery.cat_$c'.tr(),
                              style: TextStyle(
                                color: active ? Colors.white : Colors.white70,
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
                                  style: const TextStyle(
                                    color: Colors.white54,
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

  Widget _buildStayPoliciesCard() {
    final pol = _stayPolicies;
    final String cancel = (pol['cancellation'] ?? 'flexible').toString();
    final num dep = (pol['security_deposit'] is num)
        ? pol['security_deposit'] as num
        : (num.tryParse((pol['security_deposit'] ?? '0').toString()) ?? 0);
    final String policyLabel = 'stay_policies.policy_$cancel'.tr();
    final String depLabel = dep > 0
        ? 'stay_policies.deposit_badge'.tr(args: [dep.toStringAsFixed(0)])
        : 'stay_policies.no_deposit'.tr();

    return GestureDetector(
      onTap: _openStayPoliciesEditor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _cardDark,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedShield01,
                  color: _accent,
                  size: 19,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'stay_policies.card_title'.tr(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$policyLabel • $depLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            HugeIcon(
              icon: HugeIcons.strokeRoundedArrowRight01,
              color: Colors.white54,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openStayPoliciesEditor() async {
    final pol = _stayPolicies;
    String cancel = (pol['cancellation'] ?? 'flexible').toString();
    final depCtrl = TextEditingController(
      text: ((pol['security_deposit'] ?? 0).toString()),
    );

    const policies = ['flexible', 'moderate', 'strict'];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF11131F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModal) {
            return Padding(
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
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'stay_policies.editor_title'.tr(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'stay_policies.cancel_policy_label'.tr(),
                    style: const TextStyle(
                      color: Colors.white70,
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
                              ? _accent.withValues(alpha: 0.20)
                              : Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active ? _accent : Colors.white12,
                          ),
                        ),
                        child: Text(
                          'stay_policies.policy_$p'.tr(),
                          style: TextStyle(
                            color: active ? Colors.white : Colors.white70,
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
                        final ok = await _persistOperatingHoursKey(
                          'stay_policies',
                          {
                            'cancellation': cancel,
                            'security_deposit': depVal < 0 ? 0 : depVal,
                          },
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
            );
          },
        );
      },
    );
  }

  Widget _buildRoomCard(int index) {
    final r = _rooms[index];
    final modeOption = _profile.modeForId(r['unit_mode']?.toString());
    final String name = (r['name'] ?? '').toString();
    final String bedType = (r['bed_type'] ?? '').toString();
    final double nightRate = (r['night_rate'] as num?)?.toDouble() ?? 0.0;
    final double weekendRate = (r['weekend_rate'] as num?)?.toDouble() ?? 0.0;
    final int maxGuests = (r['max_guests'] as num?)?.toInt() ?? 2;
    final int bedrooms = (r['bedrooms'] as num?)?.toInt() ?? 0;
    final int bathrooms = (r['bathrooms'] as num?)?.toInt() ?? 0;
    final int unitsCount = (r['units_count'] as num?)?.toInt() ?? 1;
    final String imageUrl = (r['image_url'] ?? '').toString().trim();
    final bool isActive = r['is_active'] != false;
    final List<String> amenities = (r['amenities'] is List)
        ? (r['amenities'] as List).map((e) => e.toString()).toList()
        : const [];

    Widget chip(String text, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: color.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isActive
              ? _accent.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.08),
        ),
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
                  color: (isActive ? _accent : Colors.white38)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                clipBehavior: Clip.antiAlias,
                child: imageUrl.isNotEmpty
                    ? NgamNetworkImage(
                        imageUrl: imageUrl,
                        width: 50,
                        height: 50,
                        cacheWidth: 400,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Center(
                          child: HugeIcon(
                            icon: modeOption.icon,
                            color: isActive ? _accent : Colors.white38,
                            size: 22,
                          ),
                        ),
                      )
                    : Center(
                        child: HugeIcon(
                          icon: modeOption.icon,
                          color: isActive ? _accent : Colors.white38,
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
                        color: isActive ? Colors.white : Colors.white54,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (bedType.isNotEmpty)
                      Text(
                        bedType,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              Switch(
                value: isActive,
                activeThumbColor: Colors.white,
                activeTrackColor: _accent,
                onChanged: (v) => _toggleRoomActive(index, v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip(modeOption.labelKey.tr(), _accentSoft),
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
                chip(_profile.amenityLabelKey(ak).tr(), Colors.white70),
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
          if (r['unit_list'] is List && (r['unit_list'] as List).isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'stay_rooms.quick_status_hint'.tr(),
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate((r['unit_list'] as List).length, (uIdx) {
                final u = (r['unit_list'] as List)[uIdx];
                if (u is! Map) return const SizedBox.shrink();
                final uNo = (u['unit_no'] ?? '').toString().trim();
                final labelNo = uNo.isNotEmpty ? uNo : '#${uIdx + 1}';
                final st = (u['status'] ?? 'available').toString();
                final Color stColor = st == 'cleaning'
                    ? const Color(0xFFF59E0B)
                    : (st == 'maintenance'
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF22C55E));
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
                      '$labelNo • $stText',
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
          ],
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
                          color: _accentSoft,
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'common.edit'.tr(),
                          style: TextStyle(
                            color: _accentSoft,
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
        await _persistRooms(updated);
      },
    );
    return;
    // Legacy sheet below (unreachable)
    final room = _rooms[roomIndex];
    final int totalUnits = ((room['units_count'] as num?)?.toInt() ?? 1).clamp(1, 99);
    final List<Map<String, dynamic>> ranges = room['blocked_dates'] is List
        ? (room['blocked_dates'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    String fmtIso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    int blockedCountOn(String isoDate) {
      int count = 0;
      for (final r in ranges) {
        final s = (r['start'] ?? '').toString().trim();
        final e = (r['end'] ?? '').toString().trim();
        if (s.isNotEmpty && e.isNotEmpty && isoDate.compareTo(s) >= 0 && isoDate.compareTo(e) <= 0) {
          count += ((r['units'] as num?)?.toInt() ?? 1).clamp(1, 99);
        }
      }
      return count;
    }

    final icalCtrl = TextEditingController(
      text: (room['ical_url'] ?? '').toString().trim(),
    );
    bool isSyncingIcal = false;

    List<Map<String, dynamic>> parseIcalRanges(String icsBody) {
      final out = <Map<String, dynamic>>[];
      final lines = icsBody.replaceAll('\r\n', '\n').split('\n');
      String? curStart;
      String? curEnd;
      bool inEvent = false;
      String? toIso(String raw) {
        final m = RegExp(r'(\d{4})(\d{2})(\d{2})').firstMatch(raw);
        if (m == null) return null;
        return '${m.group(1)}-${m.group(2)}-${m.group(3)}';
      }
      final todayIso = fmtIso(DateTime.now());
      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line == 'BEGIN:VEVENT') {
          inEvent = true;
          curStart = null;
          curEnd = null;
        } else if (line == 'END:VEVENT') {
          if (inEvent && curStart != null) {
            final endIso = curEnd ?? curStart;
            if (endIso.compareTo(todayIso) >= 0) {
              out.add({
                'start': curStart,
                'end': endIso,
                'units': 1,
                'source': 'ical',
              });
            }
          }
          inEvent = false;
        } else if (inEvent) {
          if (line.startsWith('DTSTART')) {
            final idx = line.indexOf(':');
            if (idx > 0) curStart = toIso(line.substring(idx + 1));
          } else if (line.startsWith('DTEND')) {
            final idx = line.indexOf(':');
            if (idx > 0) curEnd = toIso(line.substring(idx + 1));
          }
        }
      }
      return out;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: _cardDark,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.1),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'stay_rooms.block_dates_title'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'stay_rooms.block_dates_hint'.tr(),
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // iCal Auto-Sync Card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'stay_rooms.ical_sync_title'.tr(),
                            style: const TextStyle(
                              color: Color(0xFF00E5FF),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _buildDarkInput(
                            controller: icalCtrl,
                            hint: 'stay_rooms.ical_url_hint'.tr(),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            height: 40,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0EA5E9),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: isSyncingIcal
                                  ? null
                                  : () async {
                                      final urlStr = icalCtrl.text.trim();
                                      final uri = Uri.tryParse(urlStr);
                                      if (uri == null || !uri.hasScheme) {
                                        showGlassToast(
                                          ctx,
                                          'stay_rooms.ical_sync_failed'.tr(),
                                          isError: true,
                                        );
                                        return;
                                      }
                                      setModal(() => isSyncingIcal = true);
                                      try {
                                        final resp = await http
                                            .get(uri)
                                            .timeout(const Duration(seconds: 12));
                                        if (resp.statusCode != 200) {
                                          throw Exception('HTTP ${resp.statusCode}');
                                        }
                                        final parsed = parseIcalRanges(resp.body);
                                        setModal(() {
                                          ranges.removeWhere((r) => r['source'] == 'ical');
                                          ranges.addAll(parsed);
                                        });
                                        final updated = _rooms
                                            .map((c) => Map<String, dynamic>.from(c))
                                            .toList();
                                        updated[roomIndex]['ical_url'] = urlStr;
                                        updated[roomIndex]['blocked_dates'] =
                                            List<Map<String, dynamic>>.from(ranges);
                                        await _persistRooms(updated);
                                        if (ctx.mounted) {
                                          showGlassToast(
                                            ctx,
                                            'stay_rooms.ical_sync_success'
                                                .tr(args: ['${parsed.length}']),
                                          );
                                        }
                                      } catch (_) {
                                        if (ctx.mounted) {
                                          showGlassToast(
                                            ctx,
                                            'stay_rooms.ical_sync_failed'.tr(),
                                            isError: true,
                                          );
                                        }
                                      } finally {
                                        if (ctx.mounted) {
                                          setModal(() => isSyncingIcal = false);
                                        }
                                      }
                                    },
                              icon: isSyncingIcal
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const HugeIcon(
                                      icon: HugeIcons.strokeRoundedRefresh,
                                      size: 16,
                                    ),
                              label: Text(
                                'stay_rooms.ical_sync_btn'.tr(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF97316),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDateRangePicker(
                            context: ctx,
                            firstDate: DateTime(now.year, now.month, now.day),
                            lastDate: now.add(const Duration(days: 365)),
                          );
                          if (picked == null) return;
                          // Validate that no date in the picked range exceeds totalUnits
                          DateTime cursor = DateTime(
                            picked.start.year,
                            picked.start.month,
                            picked.start.day,
                          );
                          final endDay = DateTime(
                            picked.end.year,
                            picked.end.month,
                            picked.end.day,
                          );
                          while (!cursor.isAfter(endDay)) {
                            final iso = fmtIso(cursor);
                            final alreadyBlocked = blockedCountOn(iso);
                            if (alreadyBlocked >= totalUnits) {
                              if (ctx.mounted) {
                                showGlassToast(
                                  ctx,
                                  'stay_rooms.block_dates_full_error'.tr(
                                    args: [iso, '$alreadyBlocked', '$totalUnits'],
                                  ),
                                  isError: true,
                                );
                              }
                              return;
                            }
                            cursor = cursor.add(const Duration(days: 1));
                          }
                          setModal(() {
                            ranges.add({
                              'start': fmtIso(picked.start),
                              'end': fmtIso(picked.end),
                              'units': 1,
                            });
                          });
                          final updated = _rooms
                              .map((c) => Map<String, dynamic>.from(c))
                              .toList();
                          updated[roomIndex]['blocked_dates'] =
                              List<Map<String, dynamic>>.from(ranges);
                          await _persistRooms(updated);
                        },
                        icon: const HugeIcon(
                          icon: HugeIcons.strokeRoundedCalendar03,
                          size: 18,
                        ),
                        label: Text(
                          'stay_rooms.block_dates_add_btn'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (ranges.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            'stay_rooms.block_dates_empty'.tr(),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: ranges.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final rMap = ranges[i];
                            final sIso = (rMap['start'] ?? '').toString().trim();
                            final blockedOnStart = blockedCountOn(sIso);
                            final remaining = (totalUnits - blockedOnStart).clamp(0, totalUnits);
                            final isFull = remaining == 0;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const HugeIcon(
                                    icon: HugeIcons.strokeRoundedCalendar03,
                                    size: 16,
                                    color: Color(0xFFF97316),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${rMap['start']} → ${rMap['end']}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isFull
                                              ? 'stay_rooms.block_dates_full_badge'.tr(
                                                  args: ['$blockedOnStart', '$totalUnits'],
                                                )
                                              : 'stay_rooms.block_dates_remaining_badge'.tr(
                                                  args: ['$remaining', '$totalUnits'],
                                                ),
                                          style: TextStyle(
                                            color: isFull
                                                ? Colors.redAccent
                                                : const Color(0xFFF59E0B),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const HugeIcon(
                                      icon: HugeIcons.strokeRoundedDelete02,
                                      size: 18,
                                      color: Colors.redAccent,
                                    ),
                                    onPressed: () async {
                                      setModal(() => ranges.removeAt(i));
                                      final updated = _rooms
                                          .map((c) =>
                                              Map<String, dynamic>.from(c))
                                          .toList();
                                      updated[roomIndex]['blocked_dates'] =
                                          List<Map<String, dynamic>>.from(
                                              ranges);
                                      await _persistRooms(updated);
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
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
    icalCtrl.dispose();
  }
}
