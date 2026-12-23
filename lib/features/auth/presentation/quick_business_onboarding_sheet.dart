import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import 'package:go_router/go_router.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/liquid_glass_compat.dart';
import '../data/auth_service.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';

/// Quick 2-step onboarding bottom sheet shown automatically when a new
/// Google / OAuth merchant lands in Ngam Business for the first time
/// with no business yet (profile == null) or an unconfigured placeholder.
class QuickBusinessOnboardingSheet extends StatefulWidget {
  final Map<String, dynamic>? profile;

  const QuickBusinessOnboardingSheet({
    super.key,
    this.profile,
  });

  static final Set<String> _shownKeys = <String>{};

  static bool needsQuickSetup(Map<String, dynamic>? profile) {
    if (profile == null) {
      return !_shownKeys.contains('__new_business__');
    }
    final role = profile['_user_role']?.toString();
    if (role != null && role.isNotEmpty && role != 'owner') return false;

    final bizId = profile['id']?.toString() ?? '';
    if (bizId.isEmpty || _shownKeys.contains(bizId)) return false;

    final name = (profile['business_name'] ?? '').toString().trim();
    final bType = (profile['business_type'] ?? '').toString().trim();
    final isPlaceholderName = name.isEmpty || name.toLowerCase() == 'my business';
    return isPlaceholderName || bType.isEmpty;
  }

  static Future<bool> showIfNeeded(
    BuildContext context,
    Map<String, dynamic>? profile,
  ) async {
    if (!needsQuickSetup(profile)) return false;
    final key = profile == null ? '__new_business__' : profile['id'].toString();
    _shownKeys.add(key);

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => QuickBusinessOnboardingSheet(profile: profile),
    );
    if (result != true && profile == null) {
      _shownKeys.remove(key);
    }
    return result == true;
  }

  @override
  State<QuickBusinessOnboardingSheet> createState() =>
      _QuickBusinessOnboardingSheetState();
}

class _QuickBusinessOnboardingSheetState
    extends State<QuickBusinessOnboardingSheet> {
  late final TextEditingController _nameController;
  String? _selectedCategory;
  String? _selectedTypeId;
  BusinessTypeItem? _suggestedType;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initialName = (widget.profile?['business_name'] ?? '').toString().trim();
    _nameController = TextEditingController(
      text: initialName.toLowerCase() == 'my business' ? '' : initialName,
    );
    final existingType = (widget.profile?['business_type'] ?? '').toString().trim();
    if (existingType.isNotEmpty) {
      final found = BusinessTypeCatalog.findById(existingType);
      if (found != null) {
        _selectedCategory = found.categoryGroup;
        _selectedTypeId = found.id;
      }
    }
    _nameController.addListener(_onNameChanged);
  }

  @override
  void dispose() {
    _nameController.removeListener(_onNameChanged);
    _nameController.dispose();
    super.dispose();
  }

  void _onNameChanged() {
    final text = _nameController.text.trim();
    BusinessTypeItem? suggestion;
    if (text.length >= 3) {
      final ranked = BusinessTypeCatalog.searchRanked(text);
      if (ranked.isNotEmpty && ranked.length < BusinessTypeCatalog.allTypes.length) {
        suggestion = ranked.first;
      }
    }
    if (mounted) {
      setState(() => _suggestedType = suggestion);
    }
  }

  Future<void> _saveSetup() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      showGlassToast(context, 'quick_setup.error_name'.tr(), isError: true);
      return;
    }
    if (_selectedTypeId == null || _selectedTypeId!.isEmpty) {
      showGlassToast(context, 'quick_setup.error_type'.tr(), isError: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final bizService = BusinessService();
      final selectedItem = BusinessTypeCatalog.findById(_selectedTypeId!);
      final dbIndustry = BusinessTypeCatalog.toDbIndustry(_selectedTypeId!);
      final categoryGroup = selectedItem?.categoryGroup ?? _selectedCategory ?? 'services';
      final bookingMode = selectedItem?.bookingMode ?? 'none';

      String bizId;
      final existingBizId = widget.profile?['id']?.toString();

      final candidateHandle = BusinessService.generateHandleFromName(name);
      String finalHandle = candidateHandle;
      try {
        final available = await bizService.isHandleAvailable(
          candidateHandle,
          excludeBusinessId: existingBizId,
        );
        if (!available) {
          final suffix = (existingBizId != null && existingBizId.length >= 4)
              ? existingBizId.substring(0, 4)
              : DateTime.now().millisecondsSinceEpoch.toString().substring(9);
          finalHandle = '$candidateHandle$suffix';
        }
      } catch (_) {}

      if (existingBizId == null || existingBizId.isEmpty) {
        final created = await bizService.createBusinessProfile(
          businessName: name,
          businessHandle: finalHandle,
          businessIndustry: dbIndustry,
        );
        bizId = created['id'].toString();
      } else {
        bizId = existingBizId;
      }

      await bizService.updateBusinessProfile(bizId, {
        'business_name': name,
        'business_handle': finalHandle,
        'business_industry': dbIndustry,
        'category_group': categoryGroup,
        'business_type': _selectedTypeId!,
        'booking_mode': bookingMode,
      });

      final existingSettings = widget.profile?['settings'];
      final opHours = (existingSettings is Map &&
              existingSettings['operating_hours'] is Map)
          ? Map<String, dynamic>.from(existingSettings['operating_hours'] as Map)
          : <String, dynamic>{};
      opHours['business_type'] = _selectedTypeId!;
      opHours['category_group'] = categoryGroup;
      opHours['booking_mode'] = bookingMode;
      final rec = BusinessTypeCatalog.recommendedServiceModes(_selectedTypeId!);
      opHours['service_modes'] =
          BusinessTypeCatalog.recommendedServiceModeList(_selectedTypeId!);
      opHours['enable_walkin'] = rec.walkIn;
      opHours['enable_booking'] = rec.booking;
      opHours['enable_order'] = rec.order;
      await bizService.saveBusinessSettings(bizId, {'operating_hours': opHours});

      await bizService.getBusinessProfile(forceRefresh: true);

      if (mounted) {
        showGlassToast(context, 'quick_setup.success'.tr());
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'quick_setup.error_save'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final previewHandle = _nameController.text.trim().isEmpty
        ? 'namakedai'
        : BusinessService.generateHandleFromName(_nameController.text.trim());
    final subTypes = _selectedCategory == null
        ? const <BusinessTypeItem>[]
        : BusinessTypeCatalog.searchRanked('', categoryGroup: _selectedCategory!);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
          maxWidth: 540,
        ),
        child: GlassContainer(
          shape: const LiquidRoundedSuperellipse(borderRadius: 28.0),
          settings: LiquidGlassSettings(
            thickness: 0.1,
            blur: 14.0,
            glassColor: const Color(0xFF141418).withValues(alpha: 0.86),
            lightIntensity: 0.3,
            ambientStrength: 0.15,
            saturation: 1.0,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.darkCard.withValues(alpha: 0.92),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.8,
              ),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2196F3).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: const HugeIcon(
                            icon: HugeIcons.strokeRoundedStore01,
                            color: Color(0xFF38BDF8),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'quick_setup.title'.tr(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'quick_setup.subtitle'.tr(),
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ── 1. Business Name ─────────────────────────────
                    Text(
                      'quick_setup.name_label'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nameController,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: 'quick_setup.name_hint'.tr(),
                        hintStyle: const TextStyle(color: Colors.white30),
                        filled: true,
                        fillColor: NgamSurfaceTokens.darkSubCard,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'quick_setup.link_preview'
                          .tr(args: ['ngam.dev/$previewHandle']),
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    // Smart suggestion chip based on typed name
                    if (_suggestedType != null &&
                        _selectedTypeId != _suggestedType!.id) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCategory = _suggestedType!.categoryGroup;
                            _selectedTypeId = _suggestedType!.id;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const HugeIcon(
                                icon: HugeIcons.strokeRoundedSparkles,
                                color: Color(0xFF34D399),
                                size: 15,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${'quick_setup.suggested'.tr()}: ${_suggestedType!.nameKey.tr()}',
                                style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),

                    // ── 2. Category Grid (3D Clay Icons) ──────────────
                    Text(
                      'quick_setup.category_label'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: BusinessTypeCatalog.mainCategories.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 1.22,
                      ),
                      itemBuilder: (context, idx) {
                        final cat = BusinessTypeCatalog.mainCategories[idx];
                        final isSelected = _selectedCategory == cat;
                        final catColor = BusinessTypeCatalog.categoryColor(cat);
                        return GestureDetector(
                          onTap: () {
                            final catTypes = BusinessTypeCatalog.searchRanked(
                              '',
                              categoryGroup: cat,
                            );
                            setState(() {
                              _selectedCategory = cat;
                              if (catTypes.length == 1) {
                                _selectedTypeId = catTypes.first.id;
                              } else if (_selectedTypeId != null) {
                                final current =
                                    BusinessTypeCatalog.findById(_selectedTypeId!);
                                if (current?.categoryGroup != cat) {
                                  _selectedTypeId = null;
                                }
                              }
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? catColor.withValues(alpha: 0.22)
                                  : NgamSurfaceTokens.darkSubCard,
                              borderRadius: BorderRadius.circular(14),
                              border: isSelected
                                  ? Border.all(color: catColor, width: 1.4)
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Image.asset(
                                  BusinessTypeCatalog.categoryClayAsset(cat),
                                  width: 28,
                                  height: 28,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'business_type.categories.$cat'.tr(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

                    // ── 3. Specific Type Chips ───────────────────────
                    if (subTypes.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'quick_setup.type_label'.tr(),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: subTypes.map((item) {
                          final selected = _selectedTypeId == item.id;
                          final color = BusinessTypeCatalog.categoryColor(
                            item.categoryGroup,
                          );
                          return GestureDetector(
                            onTap: () =>
                                setState(() => _selectedTypeId = item.id),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? color
                                    : NgamSurfaceTokens.darkSubCard,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                item.nameKey.tr(),
                                style: TextStyle(
                                  color: selected ? Colors.white : Colors.white70,
                                  fontSize: 12.5,
                                  fontWeight: selected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // ── Primary CTA ──────────────────────────────────
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _saveSetup,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2196F3),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'quick_setup.save_btn'.tr(),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: TextButton(
                        onPressed: _isSaving
                            ? null
                            : () async {
                                if (widget.profile == null) {
                                  await AuthService().signOut();
                                  if (context.mounted) {
                                    Navigator.of(context).pop(false);
                                    context.go('/login');
                                  }
                                } else {
                                  Navigator.of(context).pop(false);
                                }
                              },
                        child: Text(
                          widget.profile == null
                              ? 'settings.sign_out'.tr()
                              : 'quick_setup.skip_btn'.tr(),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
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
    );
  }
}
