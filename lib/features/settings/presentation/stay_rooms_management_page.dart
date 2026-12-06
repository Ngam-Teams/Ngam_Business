import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/r2_storage_service.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_network_image.dart';
import '../data/business_service.dart';

/// Standalone route wrapper for `/stay-rooms-management`.
class StayRoomsManagementPage extends StatefulWidget {
  const StayRoomsManagementPage({super.key});

  @override
  State<StayRoomsManagementPage> createState() =>
      _StayRoomsManagementPageState();
}

class _StayRoomsManagementPageState extends State<StayRoomsManagementPage> {
  final _bodyKey = GlobalKey<StayRoomsManagementBodyState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF8B5CF6),
        foregroundColor: Colors.white,
        onPressed: () => _bodyKey.currentState?.openRoomEditor(),
        icon: const Icon(Icons.add_rounded),
        label: Text(
          'stay_rooms.add_btn'.tr(),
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
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: () => context.pop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'stay_rooms.page_title'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'stay_rooms.page_subtitle'.tr(),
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
              child: StayRoomsManagementBody(key: _bodyKey),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable Stay Rooms & Units manager — embedded inside `ServicesManagementPage`
/// for hospitality / accommodation businesses (`hotel`, `homestay`, `chalet`,
/// `roomstay`, `resort`, `glamping`).
class StayRoomsManagementBody extends StatefulWidget {
  final ValueChanged<int>? onRoomsCountChanged;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const StayRoomsManagementBody({
    super.key,
    this.onRoomsCountChanged,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 96),
    this.footer,
  });

  @override
  State<StayRoomsManagementBody> createState() =>
      StayRoomsManagementBodyState();
}

class StayRoomsManagementBodyState extends State<StayRoomsManagementBody> {
  static const Color _cardDark = Color(0xFF141422);
  static const Color _purple = Color(0xFF8B5CF6);
  static const Color _purpleDark = Color(0xFF7C3AED);

  static const List<String> _amenityKeys = [
    'wifi',
    'ac',
    'parking',
    'pool',
    'breakfast',
    'kitchen',
    'bbq',
    'tv',
    'water_heater',
    'balcony',
  ];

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
  String _businessType = 'homestay';
  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _rooms = [];

  @override
  void initState() {
    super.initState();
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
      _businessType =
          (profile['business_type'] ?? 'homestay').toString().toLowerCase();

      if (_businessId != null) {
        final row = await _client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', _businessId!)
            .maybeSingle();

        if (row != null && row['operating_hours'] is Map) {
          _operatingHours =
              Map<String, dynamic>.from(row['operating_hours'] as Map);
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
        widget.onRoomsCountChanged?.call(_rooms.length);
      }
    } catch (e) {
      debugPrint('[StayRoomsManagementBody] load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<bool> _persistRooms(List<Map<String, dynamic>> updated) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final merged = Map<String, dynamic>.from(_operatingHours);
      merged['rooms'] = updated;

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
        showGlassToast(context, 'stay_rooms.save_failed'.tr(), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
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
            ? 'stay_rooms.status_active_toast'.tr()
            : 'stay_rooms.status_inactive_toast'.tr(),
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
          'stay_rooms.delete_title'.tr(),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'stay_rooms.delete_confirm'.tr(args: [roomName]),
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
    final updated = _rooms.map((c) => Map<String, dynamic>.from(c)).toList()
      ..removeAt(index);
    final ok = await _persistRooms(updated);
    if (ok && mounted) {
      showGlassToast(context, 'stay_rooms.deleted_toast'.tr());
    }
  }

  Future<void> openRoomEditor({
    Map<String, dynamic>? existing,
    int? editIndex,
    String? unitPreset,
  }) async {
    if (_isSaving) return;
    final Map<String, dynamic>? target =
        existing ?? (editIndex != null && editIndex < _rooms.length ? _rooms[editIndex] : null);
    final bool isEdit = target != null && editIndex != null;

    final bool defaultWhole = _businessType == 'homestay' ||
        _businessType == 'chalet' ||
        _businessType == 'glamping';
    String unitMode = (unitPreset ??
            target?['unit_mode']?.toString() ??
            (defaultWhole ? 'whole_unit' : 'room')) ==
        'whole_unit'
        ? 'whole_unit'
        : 'room';

    final nameCtrl = TextEditingController(
      text: target?['name']?.toString() ?? '',
    );
    final bedCtrl = TextEditingController(
      text: target?['bed_type']?.toString() ??
          (unitMode == 'whole_unit' ? '2 Queen, 2 Single' : '1 Queen Bed'),
    );
    final nightRateCtrl = TextEditingController(
      text: target != null && target['night_rate'] != null
          ? _fmtMoney((target['night_rate'] as num?) ?? 150)
          : (unitMode == 'whole_unit' ? '280' : '150'),
    );
    final weekendRateCtrl = TextEditingController(
      text: target != null &&
              target['weekend_rate'] != null &&
              ((target['weekend_rate'] as num?) ?? 0) > 0
          ? _fmtMoney(target['weekend_rate'] as num)
          : '',
    );
    final descCtrl = TextEditingController(
      text: (target?['description'] ?? '').toString(),
    );

    int maxGuests = (target?['max_guests'] as num?)?.toInt() ??
        (unitMode == 'whole_unit' ? 8 : 2);
    int bedrooms = (target?['bedrooms'] as num?)?.toInt() ??
        (unitMode == 'whole_unit' ? 3 : 1);
    int bathrooms = (target?['bathrooms'] as num?)?.toInt() ??
        (unitMode == 'whole_unit' ? 2 : 1);
    int unitsCount = (target?['units_count'] as num?)?.toInt() ??
        (unitMode == 'whole_unit' ? 1 : 4);
    String checkInTime =
        (target?['check_in_time'] ?? '15:00').toString().trim();
    String checkOutTime =
        (target?['check_out_time'] ?? '12:00').toString().trim();
    bool isActive = target?['is_active'] ?? true;
    String imageUrl = (target?['image_url'] ?? '').toString().trim();
    bool isUploadingImg = false;

    final Set<String> selectedAmenities = {
      if (target?['amenities'] is List)
        ...(target!['amenities'] as List).map((e) => e.toString())
      else ...['wifi', 'ac', 'parking'],
    };

    final String modalTitle =
        isEdit ? 'stay_rooms.edit_title'.tr() : 'stay_rooms.add_title'.tr();

    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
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
                              color: _purple.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: HugeIcon(
                              icon: unitMode == 'whole_unit'
                                  ? HugeIcons.strokeRoundedHome11
                                  : HugeIcons.strokeRoundedBedDouble,
                              color: _purple,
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
                            icon: const Icon(
                              Icons.close_rounded,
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
                            _fieldLabel('stay_rooms.mode_label'.tr()),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildModeChip(
                                    title: 'stay_rooms.mode_whole_unit'.tr(),
                                    subtitle:
                                        'stay_rooms.mode_whole_unit_sub'.tr(),
                                    icon: HugeIcons.strokeRoundedHome11,
                                    selected: unitMode == 'whole_unit',
                                    onTap: () => setModalState(() {
                                      unitMode = 'whole_unit';
                                      if (!isEdit && target == null) {
                                        if (bedrooms < 2) bedrooms = 3;
                                        if (maxGuests < 4) maxGuests = 8;
                                        unitsCount = 1;
                                      }
                                    }),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildModeChip(
                                    title: 'stay_rooms.mode_room'.tr(),
                                    subtitle: 'stay_rooms.mode_room_sub'.tr(),
                                    icon: HugeIcons.strokeRoundedBedDouble,
                                    selected: unitMode == 'room',
                                    onTap: () => setModalState(() {
                                      unitMode = 'room';
                                      if (!isEdit && target == null) {
                                        bedrooms = 1;
                                        maxGuests = 2;
                                      }
                                    }),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            _fieldLabel('stay_rooms.photo_label'.tr()),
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
                                        ? _purple.withValues(alpha: 0.55)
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
                                          const HugeIcon(
                                            icon: HugeIcons
                                                .strokeRoundedImageAdd01,
                                            color: _purple,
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
                                            const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: _purple,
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

                            _fieldLabel('stay_rooms.field_name'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: nameCtrl,
                              hint: unitMode == 'whole_unit'
                                  ? 'stay_rooms.field_name_hint_unit'.tr()
                                  : 'stay_rooms.field_name_hint_room'.tr(),
                            ),
                            const SizedBox(height: 14),

                            _fieldLabel('stay_rooms.field_bed_type'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: bedCtrl,
                              hint: 'stay_rooms.field_bed_hint'.tr(),
                            ),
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
                                        hint: '180',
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
                                        hint: '220',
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
                                              ? _purple.withValues(alpha: 0.22)
                                              : Colors.white
                                                  .withValues(alpha: 0.05),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _purple
                                                : Colors.white
                                                    .withValues(alpha: 0.1),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? const Color(0xFFC4B5FD)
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
                                              ? _purple.withValues(alpha: 0.22)
                                              : Colors.white
                                                  .withValues(alpha: 0.05),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: active
                                                ? _purple
                                                : Colors.white
                                                    .withValues(alpha: 0.1),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            t,
                                            style: TextStyle(
                                              color: active
                                                  ? const Color(0xFFC4B5FD)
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
                              label: 'stay_rooms.field_max_guests'.tr(),
                              value: maxGuests,
                              min: 1,
                              max: 30,
                              onChanged: (v) =>
                                  setModalState(() => maxGuests = v),
                            ),
                            const SizedBox(height: 8),
                            _buildStepperTile(
                              label: 'stay_rooms.field_bedrooms'.tr(),
                              value: bedrooms,
                              min: 1,
                              max: 15,
                              onChanged: (v) =>
                                  setModalState(() => bedrooms = v),
                            ),
                            const SizedBox(height: 8),
                            _buildStepperTile(
                              label: 'stay_rooms.field_bathrooms'.tr(),
                              value: bathrooms,
                              min: 1,
                              max: 15,
                              onChanged: (v) =>
                                  setModalState(() => bathrooms = v),
                            ),
                            const SizedBox(height: 8),
                            _buildStepperTile(
                              label: 'stay_rooms.field_units_count'.tr(),
                              value: unitsCount,
                              min: 1,
                              max: 99,
                              onChanged: (v) =>
                                  setModalState(() => unitsCount = v),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel('stay_rooms.field_amenities'.tr()),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _amenityKeys.map((ak) {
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
                                          ? _purple.withValues(alpha: 0.18)
                                          : Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(100),
                                      border: Border.all(
                                        color: active
                                            ? _purple
                                            : Colors.white
                                                .withValues(alpha: 0.1),
                                      ),
                                    ),
                                    child: Text(
                                      'stay_rooms.amenity_$ak'.tr(),
                                      style: TextStyle(
                                        color: active
                                            ? const Color(0xFFC4B5FD)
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

                            _fieldLabel('stay_rooms.field_desc'.tr()),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: descCtrl,
                              hint: 'stay_rooms.field_desc_hint'.tr(),
                            ),
                            const SizedBox(height: 20),

                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _purple,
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
                                      'stay_rooms.name_required'.tr(),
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
                                  Navigator.pop(ctx, {
                                    'id': target?['id']?.toString() ??
                                        'room_${DateTime.now().millisecondsSinceEpoch}',
                                    'unit_mode': unitMode,
                                    'name': cleanName,
                                    'bed_type': bedCtrl.text.trim(),
                                    'night_rate': nightRate,
                                    'weekend_rate':
                                        weekendRate > 0 ? weekendRate : 0.0,
                                    'max_guests': maxGuests,
                                    'bedrooms': bedrooms,
                                    'bathrooms': bathrooms,
                                    'units_count': unitsCount,
                                    'check_in_time': checkInTime,
                                    'check_out_time': checkOutTime,
                                    'amenities': selectedAmenities.toList(),
                                    if (imageUrl.isNotEmpty)
                                      'image_url': imageUrl,
                                    if (descCtrl.text.trim().isNotEmpty)
                                      'description': descCtrl.text.trim(),
                                    'is_active': isActive,
                                  });
                                },
                                child: Text(
                                  isEdit
                                      ? 'stay_rooms.save_changes_btn'.tr()
                                      : 'stay_rooms.create_btn'.tr(),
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
    nightRateCtrl.dispose();
    weekendRateCtrl.dispose();
    descCtrl.dispose();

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
            ? 'stay_rooms.updated_toast'.tr()
            : 'stay_rooms.created_toast'.tr(),
      );
    }
  }

  Widget _buildModeChip({
    required String title,
    required String subtitle,
    required dynamic icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected
              ? _purple.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? _purple
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? _purple : Colors.white54,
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
                icon: const Icon(
                  Icons.remove_circle_outline,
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
                icon: const Icon(Icons.add_circle_rounded, color: _purple),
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
        prefixStyle: const TextStyle(
          color: _purple,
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
          borderSide: const BorderSide(color: _purple, width: 1.4),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: _purple));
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
      color: _purple,
      backgroundColor: _cardDark,
      onRefresh: loadRooms,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: widget.padding,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  _purple.withValues(alpha: 0.18),
                  _purpleDark.withValues(alpha: 0.06),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _purple.withValues(alpha: 0.34)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _purple.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedHotel01,
                    color: _purple,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'stay_rooms.summary_units_types'.tr(
                          args: ['${_rooms.length}', '$totalUnits'],
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lowestRate > 0
                            ? 'stay_rooms.summary_from_night'
                                .tr(args: [_fmtMoney(lowestRate)])
                            : 'stay_rooms.page_subtitle'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isSaving)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _purple,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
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
                      color: _purple.withValues(alpha: 0.14),
                    ),
                    child: const Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedBedDouble,
                        color: _purple,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'stay_rooms.empty_title'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'stay_rooms.empty_desc'.tr(),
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

  Widget _buildRoomCard(int index) {
    final r = _rooms[index];
    final String unitMode = (r['unit_mode'] ?? 'room').toString();
    final String name = (r['name'] ?? '').toString();
    final String bedType = (r['bed_type'] ?? '').toString();
    final double nightRate = (r['night_rate'] as num?)?.toDouble() ?? 0.0;
    final double weekendRate = (r['weekend_rate'] as num?)?.toDouble() ?? 0.0;
    final int maxGuests = (r['max_guests'] as num?)?.toInt() ?? 2;
    final int bedrooms = (r['bedrooms'] as num?)?.toInt() ?? 1;
    final int bathrooms = (r['bathrooms'] as num?)?.toInt() ?? 1;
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
              ? _purple.withValues(alpha: 0.28)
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
                  color: (isActive ? _purple : Colors.white38)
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
                            icon: unitMode == 'whole_unit'
                                ? HugeIcons.strokeRoundedHome11
                                : HugeIcons.strokeRoundedBedDouble,
                            color: isActive ? _purple : Colors.white38,
                            size: 22,
                          ),
                        ),
                      )
                    : Center(
                        child: HugeIcon(
                          icon: unitMode == 'whole_unit'
                              ? HugeIcons.strokeRoundedHome11
                              : HugeIcons.strokeRoundedBedDouble,
                          color: isActive ? _purple : Colors.white38,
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
                activeTrackColor: _purple,
                onChanged: (v) => _toggleRoomActive(index, v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip(
                unitMode == 'whole_unit'
                    ? 'stay_rooms.mode_whole_unit'.tr()
                    : 'stay_rooms.mode_room'.tr(),
                const Color(0xFFC4B5FD),
              ),
              chip(
                'RM${_fmtMoney(nightRate)} ${'stay_rooms.per_night'.tr()}',
                _purple,
              ),
              if (weekendRate > 0)
                chip(
                  'stay_rooms.weekend_badge'.tr(args: [_fmtMoney(weekendRate)]),
                  const Color(0xFFF59E0B),
                ),
              chip(
                'stay_rooms.guests_badge'.tr(args: ['$maxGuests']),
                const Color(0xFF38BDF8),
              ),
              chip(
                'stay_rooms.bedrooms_badge'.tr(args: ['$bedrooms']),
                const Color(0xFF34D399),
              ),
              chip(
                'stay_rooms.bathrooms_badge'.tr(args: ['$bathrooms']),
                const Color(0xFF60A5FA),
              ),
              if (unitsCount > 1)
                chip(
                  'stay_rooms.units_badge'.tr(args: ['$unitsCount']),
                  const Color(0xFFF472B6),
                ),
              for (final ak in amenities.take(3))
                chip('stay_rooms.amenity_$ak'.tr(), Colors.white70),
              if (!isActive)
                chip('stay_rooms.badge_maintenance'.tr(), Colors.redAccent),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => openRoomEditor(editIndex: index),
                icon: const Icon(Icons.edit_rounded, size: 16),
                label: Text('common.edit'.tr()),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFC4B5FD),
                ),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _deleteRoom(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: Text('common.delete'.tr()),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
