import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/services/r2_storage_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/ngam_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../data/business_service.dart';

/// Standalone route wrapper for `/courts-management`.
class CourtsManagementPage extends StatefulWidget {
  const CourtsManagementPage({super.key});

  @override
  State<CourtsManagementPage> createState() => _CourtsManagementPageState();
}

class _CourtsManagementPageState extends State<CourtsManagementPage> {
  final _bodyKey = GlobalKey<CourtsManagementBodyState>();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF10B981),
        foregroundColor: Colors.white,
        onPressed: () => _bodyKey.currentState?.openCourtEditor(),
        icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01),
        label: Text(
          'courts.add_court_btn'.tr(),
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
                          'courts.page_title'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'courts.page_subtitle'.tr(),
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
                ],
              ),
            ),
            Expanded(
              child: CourtsManagementBody(key: _bodyKey),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable Sports / Futsal Court Management body — embedded directly inside
/// `ProductCataloguePage` (Items & Services → Courts tab) for sports venues.
class CourtsManagementBody extends StatefulWidget {
  final ValueChanged<int>? onCourtsCountChanged;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const CourtsManagementBody({
    super.key,
    this.onCourtsCountChanged,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 96),
    this.footer,
  });

  @override
  State<CourtsManagementBody> createState() => CourtsManagementBodyState();
}

class CourtsManagementBodyState extends State<CourtsManagementBody> {
  static const Color _emerald = Color(0xFF10B981);
  static const Color _emeraldDark = Color(0xFF059669);

  final _client = Supabase.instance.client;
  final _businessService = BusinessService();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _businessId;
  String _businessType = 'futsal_court';
  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _courts = [];

  @override
  void initState() {
    super.initState();
    loadCourts();
  }

  Future<void> loadCourts() async {
    setState(() => _isLoading = true);
    try {
      final profile = await _businessService.getBusinessProfile();
      if (profile == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _businessId = profile['id']?.toString();
      _businessType = (profile['business_type'] ?? 'futsal_court').toString().toLowerCase();

      if (_businessId != null) {
        final row = await _client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', _businessId!)
            .maybeSingle();

        if (row != null && row['operating_hours'] is Map) {
          _operatingHours = Map<String, dynamic>.from(row['operating_hours'] as Map);
          final rawCourts = _operatingHours['courts'];
          if (rawCourts is List) {
            _courts = rawCourts
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          } else {
            _courts = [];
          }
        } else {
          _operatingHours = {};
          _courts = [];
        }
        widget.onCourtsCountChanged?.call(_courts.length);
      }
    } catch (e) {
      debugPrint('[CourtsManagementBody] load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<bool> _persistCourts(List<Map<String, dynamic>> updated) async {
    if (_businessId == null) return false;
    setState(() => _isSaving = true);
    try {
      final merged = Map<String, dynamic>.from(_operatingHours);
      merged['courts'] = updated;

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
          _courts = updated;
        });
        widget.onCourtsCountChanged?.call(_courts.length);
      }
      return true;
    } catch (e) {
      debugPrint('[CourtsManagementBody] save error: $e');
      if (mounted) {
        showGlassToast(context, 'courts.save_failed'.tr(), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _fmtMoney(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<void> _toggleCourtActive(int index, bool value) async {
    final updated = _courts.map((c) => Map<String, dynamic>.from(c)).toList();
    updated[index]['is_active'] = value;
    final ok = await _persistCourts(updated);
    if (ok && mounted) {
      showGlassToast(
        context,
        value ? 'courts.status_active_toast'.tr() : 'courts.status_maintenance_toast'.tr(),
      );
    }
  }

  Future<void> _deleteCourt(int index) async {
    final courtName = (_courts[index]['name'] ?? '').toString();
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
            'courts.delete_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            'courts.delete_confirm'.tr(args: [courtName]),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 14,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('courts.delete_btn'.tr()),
            ),
          ],
        );
      },
    );
    if (confirm != true) return;
    final updated = _courts.map((c) => Map<String, dynamic>.from(c)).toList()
      ..removeAt(index);
    final ok = await _persistCourts(updated);
    if (ok && mounted) {
      showGlassToast(context, 'courts.deleted_toast'.tr());
    }
  }

  Future<void> openCourtEditor({int? editIndex, String? facilityPreset}) async {
    if (_isSaving) return;
    final bool isEdit = editIndex != null;
    final existing = isEdit ? _courts[editIndex] : null;

    final String resolvedPreset = facilityPreset ??
        existing?['facility_type']?.toString() ??
        (_businessType.contains('badminton')
            ? 'badminton'
            : _businessType.contains('pickleball')
                ? 'pickleball'
                : 'futsal');

    final String facilityType = (resolvedPreset == 'field' || resolvedPreset == 'table')
        ? resolvedPreset
        : 'court';

    late final String defaultPrefix;
    late final String defaultSurface;
    late final String defaultRate;
    late final int defaultPlayers;
    late final bool defaultIndoor;
    late final List<String> surfacePresets;
    late final String modalTitle;

    switch (resolvedPreset) {
      case 'badminton':
        defaultPrefix = 'Court';
        defaultSurface = 'courts.surface_rubber'.tr();
        defaultRate = '25';
        defaultPlayers = 4;
        defaultIndoor = true;
        surfacePresets = [
          'courts.surface_rubber'.tr(),
          'courts.surface_parquet'.tr(),
          'courts.surface_cement'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_court_title'.tr() : 'courts.add_court_title'.tr();
        break;
      case 'pickleball':
        defaultPrefix = 'Court';
        defaultSurface = 'courts.surface_acrylic'.tr();
        defaultRate = '40';
        defaultPlayers = 4;
        defaultIndoor = false;
        surfacePresets = [
          'courts.surface_acrylic'.tr(),
          'courts.surface_interlocking'.tr(),
          'courts.surface_asphalt'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_court_title'.tr() : 'courts.add_court_title'.tr();
        break;
      case 'field':
        defaultPrefix = 'Field';
        defaultSurface = 'courts.surface_turf_7v7'.tr();
        defaultRate = '180';
        defaultPlayers = 14;
        defaultIndoor = false;
        surfacePresets = [
          'courts.surface_turf_7v7'.tr(),
          'courts.surface_grass_11v11'.tr(),
          'courts.surface_outdoor'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_facility_title'.tr() : 'courts.add_field_title'.tr();
        break;
      case 'table':
        defaultPrefix = 'Table';
        defaultSurface = 'courts.surface_snooker'.tr();
        defaultRate = '20';
        defaultPlayers = 2;
        defaultIndoor = true;
        surfacePresets = [
          'courts.surface_snooker'.tr(),
          'courts.surface_pool'.tr(),
          'courts.surface_pingpong'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_facility_title'.tr() : 'courts.add_table_title'.tr();
        break;
      case 'court':
        defaultPrefix = 'Court';
        defaultSurface = 'courts.surface_synthetic'.tr();
        defaultRate = '60';
        defaultPlayers = 8;
        defaultIndoor = true;
        surfacePresets = [
          'courts.surface_synthetic'.tr(),
          'courts.surface_interlocking'.tr(),
          'courts.surface_rubber'.tr(),
          'courts.surface_acrylic'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_court_title'.tr() : 'courts.add_court_title'.tr();
        break;
      case 'futsal':
      default:
        defaultPrefix = 'Court';
        defaultSurface = 'courts.surface_synthetic'.tr();
        defaultRate = '80';
        defaultPlayers = 10;
        defaultIndoor = true;
        surfacePresets = [
          'courts.surface_synthetic'.tr(),
          'courts.surface_interlocking'.tr(),
          'courts.surface_outdoor'.tr(),
        ];
        modalTitle = isEdit ? 'courts.edit_court_title'.tr() : 'courts.add_court_title'.tr();
        break;
    }

    final nameCtrl = TextEditingController(
      text: existing?['name']?.toString() ?? '$defaultPrefix ${_courts.length + 1}',
    );
    final surfaceCtrl = TextEditingController(
      text: existing?['surface']?.toString() ?? defaultSurface,
    );
    final dayRateCtrl = TextEditingController(
      text: existing != null && existing['hourly_rate'] != null
          ? _fmtMoney((existing['hourly_rate'] as num?) ?? 80)
          : defaultRate,
    );
    final nightRateCtrl = TextEditingController(
      text: existing != null &&
              existing['night_rate'] != null &&
              ((existing['night_rate'] as num?) ?? 0) > 0
          ? _fmtMoney(existing['night_rate'] as num)
          : '',
    );

    int nightStartHour = (existing?['night_start_hour'] as num?)?.toInt() ?? 19;
    int maxPlayers = (existing?['max_players'] as num?)?.toInt() ?? defaultPlayers;
    bool isIndoor = existing?['is_indoor'] ?? defaultIndoor;
    bool hasLed = existing?['has_led'] ?? true;
    bool isActive = existing?['is_active'] ?? true;
    String imageUrl = (existing?['image_url'] ?? '').toString().trim();
    bool isUploadingImg = false;
    final descCtrl = TextEditingController(
      text: (existing?['description'] ?? '').toString(),
    );
    final Set<String> selectedFeatures = {
      if (existing?['features'] is List)
        ...(existing!['features'] as List).map((e) => e.toString()),
    };
    const featureKeys = [
      'feat_aircond',
      'feat_parking',
      'feat_surau',
      'feat_shower',
      'feat_rental',
      'feat_cafe',
      'feat_wifi',
      'feat_locker',
    ];

    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.9,
                ),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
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
                              color: _emerald.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const HugeIcon(
                              icon: HugeIcons.strokeRoundedFootballPitch,
                              color: _emerald,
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
                            icon: HugeIcon(
                              icon: HugeIcons.strokeRoundedCancel01,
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
                            _fieldLabel('courts.photo_label'.tr(), isDark),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: isUploadingImg
                                  ? null
                                  : () async {
                                      try {
                                        final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
                                        if (picked == null) return;
                                        final bytes = await picked.readAsBytes();
                                        setModalState(() => isUploadingImg = true);
                                        final lower = picked.name.toLowerCase();
                                        final mime = lower.endsWith('.png')
                                            ? 'image/png'
                                            : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
                                        final url = await R2StorageService().uploadMedia(
                                          bytes: bytes,
                                          fileName: picked.name,
                                          folder: 'courts',
                                          mimeType: mime,
                                        );
                                        setModalState(() {
                                          imageUrl = url;
                                          isUploadingImg = false;
                                        });
                                      } catch (_) {
                                        setModalState(() => isUploadingImg = false);
                                        if (ctx.mounted) {
                                          showGlassToast(ctx, 'courts.photo_upload_failed'.tr(), isError: true);
                                        }
                                      }
                                    },
                              child: Container(
                                width: double.infinity,
                                height: 140,
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.subCardBg(isDark),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: imageUrl.isNotEmpty
                                        ? _emerald.withValues(alpha: 0.5)
                                        : NgamSurfaceTokens.border(isDark),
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
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          const HugeIcon(
                                            icon: HugeIcons.strokeRoundedImageAdd01,
                                            color: _emerald,
                                            size: 28,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            'courts.photo_upload_btn'.tr(),
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (isUploadingImg)
                                      Container(
                                        color: Colors.black.withValues(alpha: 0.6),
                                        alignment: Alignment.center,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: _emerald),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'courts.photo_uploading'.tr(),
                                              style: const TextStyle(color: Colors.white, fontSize: 12),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (imageUrl.isNotEmpty)
                                      Positioned(
                                        right: 8,
                                        bottom: 8,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.65),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            'courts.photo_change_btn'.tr(),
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
                            _fieldLabel('courts.field_name'.tr(), isDark),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: nameCtrl,
                              hint: 'courts.field_name_hint'.tr(),
                              isDark: isDark,
                            ),
                            const SizedBox(height: 16),

                            _fieldLabel('courts.field_surface'.tr(), isDark),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: surfaceCtrl,
                              hint: 'courts.field_surface_hint'.tr(),
                              isDark: isDark,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: surfacePresets.map((preset) {
                                final selected = surfaceCtrl.text.trim() == preset;
                                return GestureDetector(
                                  onTap: () => setModalState(() => surfaceCtrl.text = preset),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? _emerald.withValues(alpha: isDark ? 0.2 : 0.14)
                                          : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                                      borderRadius: BorderRadius.circular(100),
                                      border: Border.all(
                                        color: selected
                                            ? _emerald
                                            : NgamSurfaceTokens.border(isDark),
                                      ),
                                    ),
                                    child: Text(
                                      preset,
                                      style: TextStyle(
                                        color: selected
                                            ? (isDark ? const Color(0xFF6EE7B7) : _emeraldDark)
                                            : NgamSurfaceTokens.textSecondary(isDark),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 18),

                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _fieldLabel('courts.field_day_rate'.tr(), isDark),
                                      const SizedBox(height: 6),
                                      _buildDarkInput(
                                        controller: dayRateCtrl,
                                        hint: '80',
                                        prefixText: 'RM ',
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        isDark: isDark,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _fieldLabel('courts.field_night_rate'.tr(), isDark),
                                      const SizedBox(height: 6),
                                      _buildDarkInput(
                                        controller: nightRateCtrl,
                                        hint: 'courts.optional_hint'.tr(),
                                        prefixText: 'RM ',
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        isDark: isDark,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            _fieldLabel('courts.field_night_start'.tr(), isDark),
                            const SizedBox(height: 8),
                            Row(
                              children: [18, 19, 20, 21].map((hr) {
                                final active = nightStartHour == hr;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(right: hr < 21 ? 8 : 0),
                                    child: GestureDetector(
                                      onTap: () => setModalState(() => nightStartHour = hr),
                                      child: Container(
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.2 : 0.14)
                                              : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: active
                                                ? const Color(0xFFF59E0B)
                                                : NgamSurfaceTokens.border(isDark),
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            '$hr:00',
                                            style: TextStyle(
                                              color: active
                                                  ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309))
                                                  : NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 12.5,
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
                            const SizedBox(height: 18),

                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'courts.field_max_players'.tr(),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      IconButton(
                                        onPressed: maxPlayers > 2
                                            ? () => setModalState(() => maxPlayers--)
                                            : null,
                                        icon: HugeIcon(
                                          icon: HugeIcons.strokeRoundedRemoveCircle,
                                          color: NgamSurfaceTokens.iconMuted(isDark),
                                        ),
                                      ),
                                      Text(
                                        '$maxPlayers',
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textPrimary(isDark),
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: maxPlayers < 30
                                            ? () => setModalState(() => maxPlayers++)
                                            : null,
                                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedAddCircle, color: _emerald),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            _buildToggleTile(
                              title: 'courts.toggle_indoor'.tr(),
                              value: isIndoor,
                              onChanged: (v) => setModalState(() => isIndoor = v),
                              isDark: isDark,
                            ),
                            const SizedBox(height: 8),
                            _buildToggleTile(
                              title: 'courts.toggle_led'.tr(),
                              value: hasLed,
                              onChanged: (v) => setModalState(() => hasLed = v),
                              isDark: isDark,
                            ),
                            const SizedBox(height: 22),

                            _fieldLabel('courts.features_label'.tr(), isDark),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: featureKeys.map((fk) {
                                final active = selectedFeatures.contains(fk);
                                return GestureDetector(
                                  onTap: () {
                                    setModalState(() {
                                      if (active) {
                                        selectedFeatures.remove(fk);
                                      } else {
                                        selectedFeatures.add(fk);
                                      }
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? _emerald.withValues(alpha: isDark ? 0.18 : 0.14)
                                          : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: active ? _emerald : NgamSurfaceTokens.border(isDark),
                                      ),
                                    ),
                                    child: Text(
                                      'courts.$fk'.tr(),
                                      style: TextStyle(
                                        color: active
                                            ? (isDark ? _emerald : _emeraldDark)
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
                            _fieldLabel('courts.desc_label'.tr(), isDark),
                            const SizedBox(height: 6),
                            _buildDarkInput(
                              controller: descCtrl,
                              hint: 'courts.desc_hint'.tr(),
                              isDark: isDark,
                            ),
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _emerald,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: () {
                                  final cleanName = nameCtrl.text.trim();
                                  if (cleanName.isEmpty) {
                                    showGlassToast(ctx, 'courts.name_required'.tr(), isError: true);
                                    return;
                                  }
                                  final dayRate = double.tryParse(dayRateCtrl.text.trim()) ?? 0.0;
                                  final nightRate = double.tryParse(nightRateCtrl.text.trim()) ?? 0.0;
                                  Navigator.pop(ctx, {
                                    'id': existing?['id']?.toString() ??
                                        'court_${DateTime.now().millisecondsSinceEpoch}',
                                    'facility_type': facilityType,
                                    'name': cleanName,
                                    'surface': surfaceCtrl.text.trim(),
                                    'hourly_rate': dayRate,
                                    'night_rate': nightRate > 0 ? nightRate : 0.0,
                                    'night_start_hour': nightStartHour,
                                    'max_players': maxPlayers,
                                    'is_indoor': isIndoor,
                                    'has_led': hasLed,
                                    'is_active': isActive,
                                    if (imageUrl.isNotEmpty) 'image_url': imageUrl,
                                    'features': selectedFeatures.toList(),
                                    if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
                                  });
                                },
                                child: Text(
                                  isEdit ? 'courts.save_changes_btn'.tr() : 'courts.create_court_btn'.tr(),
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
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
    surfaceCtrl.dispose();
    dayRateCtrl.dispose();
    nightRateCtrl.dispose();
    descCtrl.dispose();

    if (saved == null) return;
    final updated = _courts.map((c) => Map<String, dynamic>.from(c)).toList();
    if (isEdit) {
      updated[editIndex] = saved;
    } else {
      updated.add(saved);
    }
    final ok = await _persistCourts(updated);
    if (ok && mounted) {
      HapticFeedback.mediumImpact();
      showGlassToast(
        context,
        isEdit ? 'courts.updated_toast'.tr() : 'courts.created_toast'.tr(),
      );
    }
  }

  Widget _fieldLabel(String text, bool isDark) => Text(
        text,
        style: TextStyle(
          color: NgamSurfaceTokens.textSecondary(isDark),
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      );

  Widget _buildDarkInput({
    required TextEditingController controller,
    required String hint,
    String? prefixText,
    TextInputType? keyboardType,
    required bool isDark,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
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
          color: isDark ? _emerald : _emeraldDark,
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
        filled: true,
        fillColor: NgamSurfaceTokens.subCardBg(isDark),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
          borderSide: const BorderSide(color: _emerald, width: 1.4),
        ),
      ),
    );
  }

  Widget _buildToggleTile({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: _emerald,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeCount = _courts.where((c) => c['is_active'] != false).length;
    final openStr = _operatingHours['open_time']?.toString() ?? '09:00';
    final closeStr = _operatingHours['close_time']?.toString() ?? '23:00';

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: _emerald));
    }

    return RefreshIndicator(
      color: _emerald,
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      onRefresh: loadCourts,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: widget.padding,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  _emerald.withValues(alpha: isDark ? 0.16 : 0.12),
                  _emeraldDark.withValues(alpha: isDark ? 0.06 : 0.04),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _emerald.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _emerald.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedFootballPitch,
                    color: _emerald,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'courts.active_summary'.tr(args: ['$activeCount', '${_courts.length}']),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'courts.slot_hours_summary'.tr(args: [openStr, closeStr]),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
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
                    child: CircularProgressIndicator(strokeWidth: 2, color: _emerald),
                  )
                else
                  TextButton(
                    onPressed: () async {
                      await context.push('/operating-hours');
                      loadCourts();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: isDark ? const Color(0xFF6EE7B7) : _emeraldDark,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    child: Text(
                      'courts.edit_hours_btn'.tr(),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_courts.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.045),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
              ),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _emerald.withValues(alpha: 0.14),
                    ),
                    child: const Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedFootballPitch,
                        color: _emerald,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'courts.empty_title'.tr(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'courts.empty_desc'.tr(),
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
            ...List.generate(_courts.length, (i) => _buildCourtCard(i, isDark)),
          if (widget.footer != null) widget.footer!,
        ],
      ),
    );
  }

  Widget _buildCourtCard(int index, bool isDark) {
    final c = _courts[index];
    final String facilityType = (c['facility_type'] ?? 'court').toString();
    final String name = (c['name'] ?? 'Court ${index + 1}').toString();
    final String surface = (c['surface'] ?? '').toString();
    final double dayRate = (c['hourly_rate'] as num?)?.toDouble() ?? 0.0;
    final double nightRate = (c['night_rate'] as num?)?.toDouble() ?? 0.0;
    final int nightStart = (c['night_start_hour'] as num?)?.toInt() ?? 19;
    final int maxPlayers = (c['max_players'] as num?)?.toInt() ?? 10;
    final bool isActive = c['is_active'] != false;
    final bool isIndoor = c['is_indoor'] == true;
    final bool hasLed = c['has_led'] == true;

    Widget chip(String text, Color color) {
      final readable = color == _emerald
          ? (isDark ? _emerald : _emeraldDark)
          : NgamSurfaceTokens.readableAccent(color, isDark);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.14 : 0.11),
          borderRadius: BorderRadius.circular(100),
          border: Border.all(color: color.withValues(alpha: 0.35), width: 0.8),
        ),
        child: Text(
          text,
          style: TextStyle(color: readable, fontSize: 11, fontWeight: FontWeight.w700),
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
              ? _emerald.withValues(alpha: 0.28)
              : NgamSurfaceTokens.border(isDark),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (isActive ? _emerald : NgamSurfaceTokens.iconMuted(isDark)).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Center(
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedFootballPitch,
                    color: isActive ? _emerald : NgamSurfaceTokens.iconMuted(isDark),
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
                        color: isActive
                            ? NgamSurfaceTokens.textPrimary(isDark)
                            : NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (surface.isNotEmpty)
                      Text(
                        surface,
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
              Switch(
                value: isActive,
                activeThumbColor: Colors.white,
                activeTrackColor: _emerald,
                onChanged: (v) => _toggleCourtActive(index, v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (facilityType == 'field')
                chip('courts.facility_badge_field'.tr(), const Color(0xFF34D399)),
              if (facilityType == 'table')
                chip('courts.facility_badge_table'.tr(), const Color(0xFFF472B6)),
              chip('RM${_fmtMoney(dayRate)} / ${'courts.per_hour'.tr()}', _emerald),
              if (nightRate > 0)
                chip(
                  'RM${_fmtMoney(nightRate)} • $nightStart:00+ LED',
                  const Color(0xFFF59E0B),
                ),
              chip('courts.players_badge'.tr(args: ['$maxPlayers']), const Color(0xFF38BDF8)),
              if (isIndoor) chip('courts.badge_indoor'.tr(), const Color(0xFFA78BFA)),
              if (hasLed) chip('courts.badge_led'.tr(), const Color(0xFFFBBF24)),
              if (!isActive) chip('courts.badge_maintenance'.tr(), Colors.redAccent),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => openCourtEditor(editIndex: index),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedPencilEdit02, size: 16),
                label: Text('courts.edit_btn'.tr()),
                style: TextButton.styleFrom(
                  foregroundColor: isDark ? const Color(0xFF6EE7B7) : _emeraldDark,
                ),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _deleteCourt(index),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, size: 16),
                label: Text('courts.delete_btn'.tr()),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
