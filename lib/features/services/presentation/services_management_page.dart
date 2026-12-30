import 'dart:ui';
import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../pos/models/product_model.dart';
import '../../products/data/product_service.dart';
import '../../products/presentation/product_catalogue_page.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';
import '../../settings/models/stay_profile_config.dart';
import '../../settings/presentation/courts_management_page.dart';
import '../../settings/presentation/stay_rooms_management_page.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_network_image.dart';

/// Unified, industry-adaptive Services Hub (`/services-management`).
/// Keeps a consistent header ("Services" / "Perkhidmatan") across all industries
/// while rendering a tailored UI inside (e.g. Courts UI for sports/futsal venues,
/// Unified Stay UI for homestay/hotel/resort/chalet/roomstay/glamping/pet_hotel,
/// or bookable service packages for barber/spa/clinic).
class ServicesManagementPage extends StatefulWidget {
  const ServicesManagementPage({super.key});

  @override
  State<ServicesManagementPage> createState() => _ServicesManagementPageState();
}

class _ServicesManagementPageState extends State<ServicesManagementPage> {
  static const Color _emerald = Color(0xFF10B981);
  static const Color _blue = Color(0xFF42A5F5);

  final _businessService = BusinessService();
  final _productService = ProductService();
  final _courtsBodyKey = GlobalKey<CourtsManagementBodyState>();
  final _stayRoomsBodyKey = GlobalKey<StayRoomsManagementBodyState>();
  final _searchController = TextEditingController();

  bool _isCheckingType = true;
  bool _isSportsCourtBusiness = false;
  bool _isMultiSportComplex = false;
  StayProfileConfig? _stayProfile;
  bool get _isStayBusiness => _stayProfile != null;
  String _businessType = '';
  String _categoryGroup = '';
  bool _isLoadingServices = true;
  String _searchQuery = '';
  List<ProductModel> _services = [];
  StreamSubscription<List<ProductModel>>? _sub;

  @override
  void initState() {
    super.initState();
    _detectBusinessAndLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _detectBusinessAndLoad() async {
    try {
      final p = await _businessService.getBusinessProfile();
      if (p != null) {
        String bType = (p['business_type'] ?? '').toString().toLowerCase().trim();
        String cGroup = (p['category_group'] ?? '').toString().toLowerCase().trim();
        final settings = p['settings'];
        final opHours = (settings is Map && settings['operating_hours'] is Map)
            ? settings['operating_hours'] as Map
            : null;
        if (bType.isEmpty && opHours != null) {
          bType = (opHours['business_type'] ?? '').toString().toLowerCase().trim();
        }
        final ind = (p['business_industry'] ?? '').toString().toLowerCase().trim();
        if (bType.isEmpty && ind.isNotEmpty) {
          bType = BusinessTypeCatalog.findById(ind)?.id ?? '';
        }
        if (cGroup.isEmpty && opHours != null) {
          cGroup = (opHours['category_group'] ?? '').toString().toLowerCase().trim();
        }
        if (cGroup.isEmpty && bType.isNotEmpty) {
          cGroup = BusinessTypeCatalog.findById(bType)?.categoryGroup ?? '';
        }
        final name = (p['business_name'] ?? '').toString().toLowerCase();
        _businessType = bType;
        _categoryGroup = cGroup;

        final isSpecificCourt = bType == 'futsal_court' ||
            bType == 'badminton_court' ||
            bType == 'pickleball_court';
        final isNonCourtSport = bType == 'fitness_gym' ||
            bType == 'yoga_pilates' ||
            bType == 'swimming_academy';

        _isMultiSportComplex = bType == 'sports_complex' ||
            (!isSpecificCourt &&
                !isNonCourtSport &&
                (cGroup == 'sports' || ind.contains('sports')) &&
                !name.contains('futsal') &&
                !name.contains('badminton') &&
                !name.contains('pickleball'));

        _isSportsCourtBusiness = isSpecificCourt ||
            _isMultiSportComplex ||
            (!isNonCourtSport &&
                (cGroup == 'sports' ||
                    name.contains('futsal') ||
                    name.contains('badminton') ||
                    name.contains('pickleball') ||
                    name.contains('gelanggang') ||
                    ind.contains('futsal') ||
                    ind.contains('sports')));

        final hasRooms = opHours?['rooms'] is List &&
            (opHours!['rooms'] as List).isNotEmpty;
        _stayProfile = _isSportsCourtBusiness
            ? null
            : StayProfileConfig.resolve(
                businessType: bType,
                categoryGroup: cGroup,
                bookingMode: (opHours?['booking_mode'] ?? p['booking_mode'])
                    ?.toString(),
                category: (p['category'] ?? p['business_category'])?.toString(),
                industry: ind,
                hasRooms: hasRooms,
              );
      }
    } catch (e) {
      debugPrint('[ServicesManagementPage] detect error: $e');
    } finally {
      if (mounted) {
        setState(() => _isCheckingType = false);
      }
    }

    // Always stream bookable services so even sports venues see their extra services
    _initServiceStream();
  }

  void _initServiceStream() {
    _sub?.cancel();
    _sub = _productService.streamAllProducts().listen((all) {
      if (!mounted) return;
      setState(() {
        _services = all.where((p) => p.isService).toList();
        _isLoadingServices = false;
      });
    }, onError: (_) {
      if (mounted) setState(() => _isLoadingServices = false);
    });
  }

  Future<void> _reloadServices() async {
    final all = await _productService.fetchAllProducts();
    if (mounted) {
      setState(() {
        _services = all.where((p) => p.isService).toList();
        _isLoadingServices = false;
      });
    }
  }

  List<ProductModel> get _filteredServices {
    if (_searchQuery.isEmpty) return _services;
    final q = _searchQuery.toLowerCase();
    return _services.where((s) {
      return s.name.toLowerCase().contains(q) ||
          (s.category ?? '').toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openAddOrEditService({
    ProductModel? service,
    String? initialCategory,
    String? initialSubCategory,
  }) async {
    final changed = await showAddProductOrServiceModal(
      context,
      product: service,
      initialItemType: 'service',
      initialCategory: initialCategory,
      initialSubCategory: initialSubCategory,
    );
    if (changed == true) {
      _reloadServices();
    }
  }

  Future<void> _toggleServiceActive(ProductModel service) async {
    final ok = await _productService.updateProduct(
      service.id,
      {'is_active': !service.isAvailable},
    );
    if (ok) {
      _reloadServices();
    }
  }

  Future<void> _deleteService(ProductModel service) async {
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
            'services_hub.delete_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            'services_hub.delete_confirm'.tr(args: [service.name]),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('courts.delete_btn'.tr(), style: const TextStyle(color: Colors.redAccent)),
            ),
          ],
        );
      },
    );
    if (confirm != true) return;
    final ok = await _productService.deleteProduct(service.id);
    if (ok) {
      _reloadServices();
      if (mounted) {
        showGlassToast(context, 'services_hub.deleted_toast'.tr());
      }
    }
  }

  String _fmtMoney(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Widget _buildServiceCard(ProductModel s, bool isDark) {
    final active = s.isAvailable;
    final readableBlue = isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB);
    final readableGreen = isDark ? _emerald : const Color(0xFF059669);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active
              ? _blue.withValues(alpha: 0.25)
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
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: _blue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                clipBehavior: Clip.antiAlias,
                child: s.imageUrl != null && s.imageUrl!.isNotEmpty
                    ? NgamNetworkImage(
                        imageUrl: s.imageUrl!,
                        cacheWidth: 160,
                        fit: BoxFit.cover,
                        preserveTransparentCutout: true,
                        errorBuilder: (_) => const Center(
                          child: HugeIcon(
                            icon: HugeIcons.strokeRoundedSparkles,
                            color: _blue,
                            size: 22,
                          ),
                        ),
                      )
                    : const Center(
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedSparkles,
                          color: _blue,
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
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active
                            ? NgamSurfaceTokens.textPrimary(isDark)
                            : NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          'RM${_fmtMoney(s.price)}',
                          style: TextStyle(
                            color: readableGreen,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: _blue.withValues(alpha: isDark ? 0.16 : 0.12),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Text(
                            'services_hub.duration_mins'.tr(args: ['${s.durationMinutes}']),
                            style: TextStyle(
                              color: readableBlue,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Switch(
                value: active,
                activeThumbColor: Colors.white,
                activeTrackColor: _emerald,
                onChanged: (_) => _toggleServiceActive(s),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _openAddOrEditService(service: s),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedPencilEdit02, size: 16),
                label: Text('courts.edit_btn'.tr()),
                style: TextButton.styleFrom(foregroundColor: readableBlue),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _deleteService(s),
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

  void _onAddPressed() {
    if (_isCheckingType) return;

    final BusinessTypeItem? currentItem = BusinessTypeCatalog.findById(_businessType);
    final String parentGroup = (currentItem?.categoryGroup ?? _categoryGroup).trim().toLowerCase();
    final String? parentLabel =
        parentGroup.isNotEmpty ? 'business_type.categories.$parentGroup'.tr() : null;
    final Color parentColor =
        parentGroup.isNotEmpty ? BusinessTypeCatalog.categoryColor(parentGroup) : _blue;

    // Sibling sub-categories under the SAME parent category roof
    final List<BusinessTypeItem> siblings = parentGroup.isEmpty
        ? const <BusinessTypeItem>[]
        : BusinessTypeCatalog.allTypes
            .where((item) => item.categoryGroup == parentGroup && item.id != currentItem?.id)
            .toList();

    final List<_AddOption> primaryOptions = [];

    // 1. Multi-Sport Complex: Court / Field / Table primary options
    if (_isMultiSportComplex) {
      primaryOptions.addAll([
        _AddOption(
          title: 'services_hub.opt_sports_court_title'.tr(),
          subtitle: 'services_hub.opt_sports_court_desc'.tr(),
          icon: HugeIcons.strokeRoundedFootballPitch,
          color: _emerald,
          isPrimary: true,
          onTap: () => _courtsBodyKey.currentState?.openCourtEditor(facilityPreset: 'court'),
        ),
        _AddOption(
          title: 'services_hub.opt_sports_field_title'.tr(),
          subtitle: 'services_hub.opt_sports_field_desc'.tr(),
          icon: HugeIcons.strokeRoundedChampion,
          color: const Color(0xFF34D399),
          onTap: () => _courtsBodyKey.currentState?.openCourtEditor(facilityPreset: 'field'),
        ),
        _AddOption(
          title: 'services_hub.opt_sports_table_title'.tr(),
          subtitle: 'services_hub.opt_sports_table_desc'.tr(),
          icon: HugeIcons.strokeRoundedGameController02,
          color: const Color(0xFFF472B6),
          onTap: () => _courtsBodyKey.currentState?.openCourtEditor(facilityPreset: 'table'),
        ),
      ]);
    } else if (_isSportsCourtBusiness) {
      // 2. Specific Sports Court Venue (Futsal / Badminton / Pickleball)
      final bool isBadminton = _businessType.contains('badminton');
      final bool isPickleball = _businessType.contains('pickleball');
      final String preset = isBadminton
          ? 'badminton'
          : (isPickleball ? 'pickleball' : 'futsal');
      final String primaryTitle = isBadminton
          ? 'services_hub.opt_badminton_court_title'.tr()
          : (isPickleball
              ? 'services_hub.opt_pickleball_court_title'.tr()
              : 'services_hub.opt_futsal_court_title'.tr());
      final String primaryDesc = isBadminton
          ? 'services_hub.opt_badminton_court_desc'.tr()
          : (isPickleball
              ? 'services_hub.opt_pickleball_court_desc'.tr()
              : 'services_hub.opt_futsal_court_desc'.tr());
      final dynamic primaryIcon = isBadminton
          ? HugeIcons.strokeRoundedBadminton
          : (isPickleball
              ? HugeIcons.strokeRoundedTennisRacket
              : HugeIcons.strokeRoundedFootballPitch);

      primaryOptions.add(
        _AddOption(
          title: primaryTitle,
          subtitle: primaryDesc,
          icon: primaryIcon,
          color: _emerald,
          isPrimary: true,
          onTap: () => _courtsBodyKey.currentState?.openCourtEditor(facilityPreset: preset),
        ),
      );
    } else if (_isStayBusiness) {
      final profile = _stayProfile!;
      for (int i = 0; i < profile.unitModes.length; i++) {
        final mode = profile.unitModes[i];
        primaryOptions.add(
          _AddOption(
            title: mode.hubOptionTitleKey.tr(),
            subtitle: mode.hubOptionDescKey.tr(),
            icon: mode.icon,
            color: profile.accentColor,
            isPrimary: i == 0,
            onTap: () => _stayRoomsBodyKey.currentState?.openRoomEditor(
              unitPreset: mode.id,
            ),
          ),
        );
      }
    } else if (parentGroup == 'fnb' &&
        (currentItem == null || currentItem.bookingMode == 'time_slot')) {
      // 3. F&B Table-Booking venues (e.g. Restaurant): Bookable Space / VIP Table
      primaryOptions.add(
        _AddOption(
          title: 'services_hub.opt_fnb_space_title'.tr(),
          subtitle: 'services_hub.opt_fnb_space_desc'.tr(),
          icon: HugeIcons.strokeRoundedRestaurant01,
          color: const Color(0xFFF59E0B),
          isPrimary: true,
          onTap: () => _openAddOrEditService(
            initialCategory: parentLabel,
            initialSubCategory: currentItem?.nameKey.tr(),
          ),
        ),
      );
    } else if (currentItem != null) {
      // 4. All other sub-categories (e.g. Pet Shop, Pet Grooming, Barbershop, Clinic, etc.)
      primaryOptions.add(
        _AddOption(
          title: currentItem.nameKey.tr(),
          subtitle: currentItem.descKey.tr(),
          icon: currentItem.icon,
          color: parentColor,
          isPrimary: true,
          onTap: () => _openAddOrEditService(
            initialCategory: parentLabel,
            initialSubCategory: currentItem.nameKey.tr(),
          ),
        ),
      );
    } else {
      // Fallback if business_type hasn't been configured yet
      _openAddOrEditService(initialCategory: parentLabel);
      return;
    }

    // Sibling sub-categories under the SAME parent category (e.g. Pet Shop can add
    // Pet Grooming, Pet Hotel / Boarding, Vet Clinic, or Pet Cafe under 'Pets' roof!)
    final List<_AddOption> siblingOptions = siblings.map((sib) {
      final bool isCourtSibling = _isSportsCourtBusiness &&
          (sib.id == 'futsal_court' ||
              sib.id == 'badminton_court' ||
              sib.id == 'pickleball_court');
      final String? courtPreset = sib.id == 'badminton_court'
          ? 'badminton'
          : (sib.id == 'pickleball_court'
              ? 'pickleball'
              : (sib.id == 'futsal_court' ? 'futsal' : null));
      final bool isStaySibling = _isStayBusiness &&
          (sib.categoryGroup == 'stay' || sib.id == 'pet_hotel');
      final siblingStayProfile = StayProfileConfig.fromKindId(sib.id);
      final String stayPreset = isStaySibling && siblingStayProfile != null
          ? _stayProfile!.modeForId(siblingStayProfile.defaultUnitMode).id
          : (_stayProfile?.defaultUnitMode ?? 'room');

      return _AddOption(
        title: sib.nameKey.tr(),
        subtitle: sib.descKey.tr(),
        icon: sib.icon,
        color: parentColor,
        onTap: () {
          if (isCourtSibling && courtPreset != null) {
            _courtsBodyKey.currentState?.openCourtEditor(facilityPreset: courtPreset);
          } else if (isStaySibling) {
            _stayRoomsBodyKey.currentState?.openRoomEditor(unitPreset: stayPreset);
          } else {
            _openAddOrEditService(
              initialCategory: parentLabel,
              initialSubCategory: sib.nameKey.tr(),
            );
          }
        },
      );
    }).toList();

    final _AddOption escapeOption = _AddOption(
      title: _isStayBusiness
          ? 'services_hub.opt_stay_addon_title'.tr()
          : 'services_hub.opt_other_service_title'.tr(),
      subtitle: _isStayBusiness
          ? 'services_hub.opt_stay_addon_desc'.tr()
          : 'services_hub.opt_other_service_desc'.tr(),
      icon: HugeIcons.strokeRoundedSparkles,
      color: _stayProfile?.accentColor ?? _blue,
      onTap: () => _openAddOrEditService(initialCategory: parentLabel),
    );

    _showSmartAddPicker(
      primaryOptions: primaryOptions,
      siblingOptions: siblingOptions,
      parentLabel: parentLabel,
      escapeOption: escapeOption,
    );
  }

  Widget _buildAddOptionTile(BuildContext ctx, _AddOption opt) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    final accentColor = NgamSurfaceTokens.readableAccent(opt.color, isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: opt.isPrimary
            ? opt.color.withValues(alpha: 0.1)
            : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: opt.isPrimary
              ? opt.color.withValues(alpha: 0.38)
              : NgamSurfaceTokens.border(isDark),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            Navigator.pop(ctx);
            opt.onTap();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: opt.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Center(
                    child: HugeIcon(
                      icon: opt.icon,
                      color: accentColor,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              opt.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (opt.isPrimary) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: opt.color.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                'services_hub.primary_badge'.tr(),
                                style: TextStyle(
                                  color: accentColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        opt.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: opt.isPrimary ? accentColor : NgamSurfaceTokens.iconMuted(isDark),
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSmartAddPicker({
    required List<_AddOption> primaryOptions,
    required List<_AddOption> siblingOptions,
    required String? parentLabel,
    required _AddOption escapeOption,
  }) async {
    await showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final maxH = MediaQuery.of(ctx).size.height * 0.78;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Container(
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.cardBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).padding.bottom + 20,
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
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'services_hub.picker_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'services_hub.picker_subtitle'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: Builder(builder: (_) {
                    final allOpts = [
                      ...primaryOptions,
                      ...siblingOptions,
                      escapeOption,
                    ];
                    String cleanLabel(String raw) {
                      var t = raw.split('&').first.split('(').first.trim();
                      return t.isEmpty ? raw : t;
                    }
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.55,
                      ),
                      itemCount: allOpts.length,
                      itemBuilder: (_, idx) {
                        final opt = allOpts[idx];
                        final accentColor = NgamSurfaceTokens.readableAccent(opt.color, isDark);
                        return GestureDetector(
                          onTap: () {
                            Navigator.of(ctx).pop();
                            opt.onTap();
                          },
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: NgamSurfaceTokens.subCardBg(isDark),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: opt.isPrimary
                                    ? opt.color.withValues(alpha: 0.45)
                                    : NgamSurfaceTokens.border(isDark),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: opt.color.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      child: Center(
                                        child: HugeIcon(
                                          icon: opt.icon,
                                          color: accentColor,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    HugeIcon(
                                      icon: HugeIcons.strokeRoundedArrowRight01,
                                      color: NgamSurfaceTokens.iconMuted(isDark),
                                      size: 18,
                                    ),
                                  ],
                                ),
                                Text(
                                  cleanLabel(opt.title),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget? _buildOtherServicesFooter(bool isDark) {
    if (_services.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            'services_hub.other_services_section'.tr(args: ['${_services.length}']),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ),
        ..._services.map((s) => _buildServiceCard(s, isDark)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stayProfile = _stayProfile;
    final accent = _isSportsCourtBusiness
        ? _emerald
        : (stayProfile?.accentColor ?? _blue);
    final filtered = _filteredServices;

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: _isSportsCourtBusiness
          ? 'courts.page_title'.tr()
          : (stayProfile != null
              ? stayProfile.pageTitleKey.tr()
              : 'services_hub.page_title'.tr()),
      subtitle: _isSportsCourtBusiness
          ? 'courts.page_subtitle'.tr()
          : (stayProfile != null
              ? stayProfile.pageSubtitleKey.tr()
              : 'services_hub.page_subtitle'.tr()),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedAdd01,
          tooltip: _isSportsCourtBusiness
              ? 'courts.add_court_btn'.tr()
              : (stayProfile != null
                  ? stayProfile.addBtnKey.tr()
                  : 'services_hub.add_btn'.tr()),
          onTap: _onAddPressed,
        ),
      ],
      body: _isCheckingType
          ? Center(child: CircularProgressIndicator(color: accent))
          : _isSportsCourtBusiness
              ? CourtsManagementBody(
                  key: _courtsBodyKey,
                  padding: const EdgeInsets.fromLTRB(16, 76, 16, 48),
                  footer: _buildOtherServicesFooter(isDark),
                )
              : stayProfile != null
                  ? StayRoomsManagementBody(
                      key: _stayRoomsBodyKey,
                      initialProfile: stayProfile,
                      onProfileLoaded: (p) {
                        if (mounted && _stayProfile?.kind != p.kind) {
                          setState(() => _stayProfile = p);
                        }
                      },
                      padding: const EdgeInsets.fromLTRB(16, 76, 16, 48),
                      footer: _buildOtherServicesFooter(isDark),
                    )
                  : _isLoadingServices
                  ? Center(child: CircularProgressIndicator(color: accent))
                  : RefreshIndicator(
                      color: accent,
                      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
                      onRefresh: _reloadServices,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        padding: const EdgeInsets.fromLTRB(16, 72, 16, 100),
                        children: [
                          Container(
                            height: 48,
                            padding: const EdgeInsets.only(left: 16, right: 6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? NgamSurfaceTokens.subtleFill(isDark)
                                  : NgamSurfaceTokens.cardBg(isDark),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                            ),
                            child: Row(
                              children: [
                                HugeIcon(
                                  icon: HugeIcons.strokeRoundedSearch01,
                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                  size: 19,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _searchController,
                                    onChanged: (val) => setState(() => _searchQuery = val.trim()),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontSize: 13.5,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'services_hub.search_hint'.tr(),
                                      hintStyle: TextStyle(
                                        color: NgamSurfaceTokens.textMuted(isDark),
                                        fontSize: 13.5,
                                      ),
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                                if (_searchQuery.isNotEmpty)
                                  IconButton(
                                    icon: HugeIcon(
                                      icon: HugeIcons.strokeRoundedCancel01,
                                      color: NgamSurfaceTokens.iconMuted(isDark),
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (filtered.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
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
                                      color: _blue.withValues(alpha: 0.14),
                                    ),
                                    child: const Center(
                                      child: HugeIcon(
                                        icon: HugeIcons.strokeRoundedSparkles,
                                        color: _blue,
                                        size: 30,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'services_hub.empty_title'.tr(),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'services_hub.empty_desc'.tr(),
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
                            ...filtered.map((s) => _buildServiceCard(s, isDark)),
                        ],
                      ),
                    ),
    );
  }
}

class _AddOption {
  final String title;
  final String subtitle;
  final dynamic icon;
  final Color color;
  final bool isPrimary;
  final VoidCallback onTap;

  const _AddOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.isPrimary = false,
  });
}
