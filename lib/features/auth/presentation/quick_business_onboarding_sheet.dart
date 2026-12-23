import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_toast.dart';
import '../data/auth_service.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';

/// Mandatory full-screen onboarding page shown when a new Google / OAuth
/// merchant enters Ngam Business with no business yet (`profile == null`) or
/// an unconfigured placeholder ("My Business" / no category).
///
/// Uses Graphite Neutral (`NgamSurfaceTokens`, 0% border, zero glassmorphism)
/// and mirrors the 2-column 3D Clay Category Picker + Search from Sign-Up.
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

    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => QuickBusinessOnboardingSheet(profile: profile),
      ),
    );
    if (result != true) {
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
  final TextEditingController _searchController = TextEditingController();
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
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _nameController.removeListener(_onNameChanged);
    _nameController.dispose();
    _searchController.dispose();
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
      final categoryGroup =
          selectedItem?.categoryGroup ?? _selectedCategory ?? 'services';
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

  Future<void> _signOut() async {
    if (_isSaving) return;
    await AuthService().signOut();
    if (mounted) {
      Navigator.of(context).pop(false);
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewHandle = _nameController.text.trim().isEmpty
        ? 'namakedai'
        : BusinessService.generateHandleFromName(_nameController.text.trim());
    final query = _searchController.text.trim();
    final showCategoryGrid = query.isEmpty && _selectedCategory == null;
    final items = query.isNotEmpty
        ? BusinessTypeCatalog.searchRanked(query, categoryGroup: 'all')
        : (_selectedCategory != null
            ? BusinessTypeCatalog.searchRanked('', categoryGroup: _selectedCategory!)
            : const <BusinessTypeItem>[]);
    final selectedItem = _selectedTypeId != null
        ? BusinessTypeCatalog.findById(_selectedTypeId!)
        : null;
    const brandBlue = Color(0xFF2196F3);
    const brandGreen = Color(0xFF10B981);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: NgamSurfaceTokens.darkScaffold,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  // ── Top Bar ──────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: NgamSurfaceTokens.cardDecoration(
                            isDark: true,
                            radius: 13,
                          ),
                          alignment: Alignment.center,
                          child: const HugeIcon(
                            icon: HugeIcons.strokeRoundedStore01,
                            color: Color(0xFF38BDF8),
                            size: 20,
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
                                maxLines: 2,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _isSaving ? null : _signOut,
                          child: Text(
                            'settings.sign_out'.tr(),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Main Scrollable Content ──────────────────────────
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Business Name Card (Graphite Neutral, 0% border)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: NgamSurfaceTokens.cardDecoration(
                              isDark: true,
                              radius: 20,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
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
                                    hintStyle:
                                        const TextStyle(color: Colors.white30),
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
                                const SizedBox(height: 8),
                                Text(
                                  'quick_setup.link_preview'
                                      .tr(args: ['ngam.dev/$previewHandle']),
                                  style: const TextStyle(
                                    color: Color(0xFF38BDF8),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (_suggestedType != null &&
                                    _selectedTypeId != _suggestedType!.id) ...[
                                  const SizedBox(height: 10),
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _selectedCategory =
                                            _suggestedType!.categoryGroup;
                                        _selectedTypeId = _suggestedType!.id;
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            brandGreen.withValues(alpha: 0.14),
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
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // 2. Category Picker Section (1:1 Sign-Up style in Graphite Neutral)
                          Row(
                            children: [
                              if (!showCategoryGrid && query.isEmpty) ...[
                                GestureDetector(
                                  onTap: () =>
                                      setState(() => _selectedCategory = null),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration:
                                        NgamSurfaceTokens.cardDecoration(
                                      isDark: true,
                                      radius: 10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const HugeIcon(
                                          icon:
                                              HugeIcons.strokeRoundedArrowLeft01,
                                          color: Colors.white70,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'quick_setup.back_to_categories'.tr(),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Text(
                                  (!showCategoryGrid &&
                                          query.isEmpty &&
                                          _selectedCategory != null)
                                      ? 'business_type.categories.$_selectedCategory'
                                          .tr()
                                      : 'quick_setup.category_label'.tr(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (selectedItem != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: brandGreen.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    selectedItem.nameKey.tr(),
                                    style: const TextStyle(
                                      color: Color(0xFF34D399),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Search Bar (Graphite Neutral, 0% border)
                          TextField(
                            controller: _searchController,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText: 'quick_setup.search_hint'.tr(),
                              hintStyle: const TextStyle(color: Colors.white38),
                              prefixIcon: const Padding(
                                padding: EdgeInsets.all(12),
                                child: HugeIcon(
                                  icon: HugeIcons.strokeRoundedSearch01,
                                  color: Colors.white38,
                                  size: 18,
                                ),
                              ),
                              suffixIcon: query.isNotEmpty
                                  ? IconButton(
                                      onPressed: () => _searchController.clear(),
                                      icon: const HugeIcon(
                                        icon: HugeIcons.strokeRoundedCancel01,
                                        color: Colors.white54,
                                        size: 16,
                                      ),
                                    )
                                  : null,
                              filled: true,
                              fillColor: NgamSurfaceTokens.darkCard,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          if (showCategoryGrid)
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: 1.48,
                              ),
                              itemCount:
                                  BusinessTypeCatalog.mainCategories.length,
                              itemBuilder: (_, idx) {
                                final cat =
                                    BusinessTypeCatalog.mainCategories[idx];
                                final count =
                                    BusinessTypeCatalog.countForCategory(cat);
                                final hasActive =
                                    selectedItem?.categoryGroup == cat;
                                return Material(
                                  color: hasActive
                                      ? brandGreen.withValues(alpha: 0.16)
                                      : NgamSurfaceTokens.darkCard,
                                  borderRadius: BorderRadius.circular(18),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () => setState(
                                      () => _selectedCategory = cat,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              Image.asset(
                                                BusinessTypeCatalog
                                                    .categoryClayAsset(cat),
                                                width: 36,
                                                height: 36,
                                                fit: BoxFit.contain,
                                              ),
                                              const Spacer(),
                                              HugeIcon(
                                                icon: hasActive
                                                    ? HugeIcons
                                                        .strokeRoundedCheckmarkCircle02
                                                    : HugeIcons
                                                        .strokeRoundedArrowRight01,
                                                color: hasActive
                                                    ? brandGreen
                                                    : Colors.white
                                                        .withValues(alpha: 0.35),
                                                size: 18,
                                              ),
                                            ],
                                          ),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'business_type.categories.$cat'
                                                    .tr(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'business_type.types_count'
                                                    .tr(args: ['$count']),
                                                style: const TextStyle(
                                                  color: Colors.white54,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            )
                          else if (items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text(
                                  'business_type.no_results_title'.tr(),
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final item = items[idx];
                                final selected = _selectedTypeId == item.id;
                                final catColor =
                                    BusinessTypeCatalog.categoryColor(
                                  item.categoryGroup,
                                );
                                return Material(
                                  color: selected
                                      ? brandGreen.withValues(alpha: 0.16)
                                      : NgamSurfaceTokens.darkCard,
                                  borderRadius: BorderRadius.circular(16),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () {
                                      setState(() {
                                        _selectedTypeId = item.id;
                                        _selectedCategory = item.categoryGroup;
                                      });
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(13),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? brandGreen
                                                      .withValues(alpha: 0.22)
                                                  : catColor
                                                      .withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                            alignment: Alignment.center,
                                            child: HugeIcon(
                                              icon: item.icon,
                                              color: selected
                                                  ? brandGreen
                                                  : catColor,
                                              size: 19,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.nameKey.tr(),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  item.descKey.tr(),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white54,
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          HugeIcon(
                                            icon: selected
                                                ? HugeIcons
                                                    .strokeRoundedCheckmarkCircle02
                                                : HugeIcons
                                                    .strokeRoundedCircle,
                                            color: selected
                                                ? brandGreen
                                                : Colors.white24,
                                            size: 20,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),

                  // ── Sticky Bottom Primary CTA (No Skip!) ─────────────
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                    color: NgamSurfaceTokens.darkScaffold,
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _saveSetup,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandBlue,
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
