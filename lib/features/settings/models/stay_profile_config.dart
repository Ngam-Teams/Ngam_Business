import 'dart:ui' show Color;
import 'package:hugeicons/hugeicons.dart';

/// Supported unified overnight-stay business profiles.
/// All overnight businesses share ONE room/unit engine (availability, calendar,
/// pricing, weekend rates, multi-unit inventory, and modular extensions), while
/// adapting terminology, accent color, amenities, and future modules per business type.
enum StayKind {
  homestay,
  hotel,
  resort,
  chalet,
  roomstay,
  glamping,
  petHotel,
}

extension StayKindX on StayKind {
  String get id {
    switch (this) {
      case StayKind.homestay:
        return 'homestay';
      case StayKind.hotel:
        return 'hotel';
      case StayKind.resort:
        return 'resort';
      case StayKind.chalet:
        return 'chalet';
      case StayKind.roomstay:
        return 'roomstay';
      case StayKind.glamping:
        return 'glamping';
      case StayKind.petHotel:
        return 'pet_hotel';
    }
  }
}

class StayUnitModeOption {
  final String id; // 'whole_unit' | 'room' | 'pet_cabin' | 'pet_suite'
  final String labelKey;
  final String subtitleKey;
  final String hubOptionTitleKey;
  final String hubOptionDescKey;
  final String nameHintKey;
  final List<List<dynamic>> icon;

  const StayUnitModeOption({
    required this.id,
    required this.labelKey,
    required this.subtitleKey,
    required this.hubOptionTitleKey,
    required this.hubOptionDescKey,
    required this.nameHintKey,
    required this.icon,
  });
}

class StayProfileConfig {
  final StayKind kind;
  final bool isPetHotel;
  final bool prefersWholeUnit;
  final bool showBedroomsAndBathrooms;
  final Color accentColor;
  final Color accentSecondary;
  final List<List<dynamic>> primaryIcon;
  final List<StayUnitModeOption> unitModes;
  final List<String> amenityKeys;
  final Map<String, String> amenityLabelKeys;

  /// Declarative extension hooks for business-specific add-on modules stored inside
  /// `operating_hours['rooms'][i]['modules']` in future releases.
  final List<String> supportedModuleIds;

  const StayProfileConfig({
    required this.kind,
    required this.isPetHotel,
    required this.prefersWholeUnit,
    required this.showBedroomsAndBathrooms,
    required this.accentColor,
    required this.accentSecondary,
    required this.primaryIcon,
    required this.unitModes,
    required this.amenityKeys,
    required this.amenityLabelKeys,
    required this.supportedModuleIds,
  });

  String get id => kind.id;
  String get defaultUnitMode => unitModes.first.id;

  // ── UI L10n Keys ───────────────────────────────────────────────────────────
  String get pageTitleKey =>
      isPetHotel ? 'stay_rooms.pet_page_title' : 'stay_rooms.page_title';
  String get pageSubtitleKey =>
      isPetHotel ? 'stay_rooms.pet_page_subtitle' : 'stay_rooms.page_subtitle';
  String get addBtnKey =>
      isPetHotel ? 'stay_rooms.pet_add_btn' : 'stay_rooms.add_btn';
  String get addTitleKey =>
      isPetHotel ? 'stay_rooms.pet_add_title' : 'stay_rooms.add_title';
  String get editTitleKey =>
      isPetHotel ? 'stay_rooms.pet_edit_title' : 'stay_rooms.edit_title';
  String get emptyTitleKey =>
      isPetHotel ? 'stay_rooms.pet_empty_title' : 'stay_rooms.empty_title';
  String get emptyDescKey =>
      isPetHotel ? 'stay_rooms.pet_empty_desc' : 'stay_rooms.empty_desc';
  String get modeLabelKey =>
      isPetHotel ? 'stay_rooms.pet_mode_label' : 'stay_rooms.mode_label';
  String get photoLabelKey =>
      isPetHotel ? 'stay_rooms.pet_photo_label' : 'stay_rooms.photo_label';
  String get fieldNameKey =>
      isPetHotel ? 'stay_rooms.pet_field_name' : 'stay_rooms.field_name';
  String get fieldLayoutKey =>
      isPetHotel ? 'stay_rooms.pet_field_layout' : 'stay_rooms.field_bed_type';
  String get fieldLayoutHintKey => isPetHotel
      ? 'stay_rooms.pet_field_layout_hint'
      : 'stay_rooms.field_bed_hint';
  String get fieldMaxCapacityKey => isPetHotel
      ? 'stay_rooms.pet_field_max_capacity'
      : 'stay_rooms.field_max_guests';
  String get fieldUnitsCountKey => isPetHotel
      ? 'stay_rooms.pet_field_units_count'
      : 'stay_rooms.field_units_count';
  String get fieldAmenitiesKey => isPetHotel
      ? 'stay_rooms.pet_field_amenities'
      : 'stay_rooms.field_amenities';
  String get fieldDescHintKey => isPetHotel
      ? 'stay_rooms.pet_field_desc_hint'
      : 'stay_rooms.field_desc_hint';
  String get capacityBadgeKey =>
      isPetHotel ? 'stay_rooms.pets_badge' : 'stay_rooms.guests_badge';
  String get unitsBadgeKey =>
      isPetHotel ? 'stay_rooms.cabins_badge' : 'stay_rooms.units_badge';
  String get nameRequiredKey =>
      isPetHotel ? 'stay_rooms.pet_name_required' : 'stay_rooms.name_required';
  String get createBtnKey =>
      isPetHotel ? 'stay_rooms.pet_create_btn' : 'stay_rooms.create_btn';
  String get createdToastKey =>
      isPetHotel ? 'stay_rooms.pet_created_toast' : 'stay_rooms.created_toast';
  String get updatedToastKey =>
      isPetHotel ? 'stay_rooms.pet_updated_toast' : 'stay_rooms.updated_toast';
  String get deleteTitleKey =>
      isPetHotel ? 'stay_rooms.pet_delete_title' : 'stay_rooms.delete_title';
  String get deleteConfirmKey => isPetHotel
      ? 'stay_rooms.pet_delete_confirm'
      : 'stay_rooms.delete_confirm';
  String get deletedToastKey =>
      isPetHotel ? 'stay_rooms.pet_deleted_toast' : 'stay_rooms.deleted_toast';
  String get statusActiveToastKey => isPetHotel
      ? 'stay_rooms.pet_status_active_toast'
      : 'stay_rooms.status_active_toast';
  String get statusInactiveToastKey => isPetHotel
      ? 'stay_rooms.pet_status_inactive_toast'
      : 'stay_rooms.status_inactive_toast';
  String get saveFailedKey =>
      isPetHotel ? 'stay_rooms.pet_save_failed' : 'stay_rooms.save_failed';

  /// Translates any amenity key cleanly (supports mixed human/pet keys in DB).
  String amenityLabelKey(String key) =>
      amenityLabelKeys[key] ??
      _humanAmenityLabels[key] ??
      _petAmenityLabels[key] ??
      'stay_rooms.amenity_$key';

  StayUnitModeOption modeForId(String? rawMode) {
    final normalized = (rawMode ?? '').trim().toLowerCase();
    for (final m in unitModes) {
      if (m.id == normalized) return m;
    }
    if (isPetHotel) {
      if (normalized == 'whole_unit') {
        return unitModes.firstWhere(
          (m) => m.id == 'pet_suite',
          orElse: () => unitModes.first,
        );
      }
      return unitModes.first;
    } else {
      if (normalized == 'pet_suite') {
        return unitModes.firstWhere(
          (m) => m.id == 'whole_unit',
          orElse: () => unitModes.first,
        );
      }
      if (normalized == 'pet_cabin') {
        return unitModes.firstWhere(
          (m) => m.id == 'room',
          orElse: () => unitModes.first,
        );
      }
      return unitModes.first;
    }
  }

  static bool isWholeOrSuiteMode(String? rawMode) {
    final normalized = (rawMode ?? '').trim().toLowerCase();
    return normalized == 'whole_unit' || normalized == 'pet_suite';
  }

  // ── Shared Presets & Registries ────────────────────────────────────────────
  static const Color _stayPurple = Color(0xFF8B5CF6);
  static const Color _stayPurpleDark = Color(0xFF7C3AED);
  static const Color _petAmber = Color(0xFFF59E0B);
  static const Color _petAmberDark = Color(0xFFD97706);

  static const StayUnitModeOption _wholeUnitOption = StayUnitModeOption(
    id: 'whole_unit',
    labelKey: 'stay_rooms.mode_whole_unit',
    subtitleKey: 'stay_rooms.mode_whole_unit_sub',
    hubOptionTitleKey: 'services_hub.opt_stay_whole_unit_title',
    hubOptionDescKey: 'services_hub.opt_stay_whole_unit_desc',
    nameHintKey: 'stay_rooms.field_name_hint_unit',
    icon: HugeIcons.strokeRoundedHome11,
  );

  static const StayUnitModeOption _roomOption = StayUnitModeOption(
    id: 'room',
    labelKey: 'stay_rooms.mode_room',
    subtitleKey: 'stay_rooms.mode_room_sub',
    hubOptionTitleKey: 'services_hub.opt_stay_room_type_title',
    hubOptionDescKey: 'services_hub.opt_stay_room_type_desc',
    nameHintKey: 'stay_rooms.field_name_hint_room',
    icon: HugeIcons.strokeRoundedHotel01,
  );

  static const StayUnitModeOption _petCabinOption = StayUnitModeOption(
    id: 'pet_cabin',
    labelKey: 'stay_rooms.mode_pet_cabin',
    subtitleKey: 'stay_rooms.mode_pet_cabin_sub',
    hubOptionTitleKey: 'services_hub.opt_pet_cabin_title',
    hubOptionDescKey: 'services_hub.opt_pet_cabin_desc',
    nameHintKey: 'stay_rooms.pet_field_name_hint_cabin',
    icon: HugeIcons.strokeRoundedBedDouble,
  );

  static const StayUnitModeOption _petSuiteOption = StayUnitModeOption(
    id: 'pet_suite',
    labelKey: 'stay_rooms.mode_pet_suite',
    subtitleKey: 'stay_rooms.mode_pet_suite_sub',
    hubOptionTitleKey: 'services_hub.opt_pet_suite_title',
    hubOptionDescKey: 'services_hub.opt_pet_suite_desc',
    nameHintKey: 'stay_rooms.pet_field_name_hint_suite',
    icon: HugeIcons.strokeRoundedHome01,
  );

  static const StayUnitModeOption _petPlaypenOption = StayUnitModeOption(
    id: 'pet_playpen',
    labelKey: 'stay_rooms.mode_pet_playpen',
    subtitleKey: 'stay_rooms.mode_pet_playpen_sub',
    hubOptionTitleKey: 'services_hub.opt_pet_playpen_title',
    hubOptionDescKey: 'services_hub.opt_pet_playpen_desc',
    nameHintKey: 'stay_rooms.pet_field_name_hint_playpen',
    icon: HugeIcons.strokeRoundedSparkles,
  );

  static const List<String> _humanAmenityKeys = [
    'wifi',
    'ac',
    'water_heater',
    'tv',
    'parking',
    'breakfast',
    'kitchen',
    'pool',
    'bbq',
    'balcony',
    'washer',
    'iron',
    'workspace',
    'sejadah',
    'smart_lock',
    'ev_charger',
  ];

  static const List<String> _petAmenityKeys = [
    'ac',
    'pet_cctv',
    'pet_daily_update',
    'pet_vet_on_call',
    'pet_playtime',
    'pet_outdoor_run',
    'pet_cage_free',
    'pet_separate_species_zone',
    'pet_separate_cat_zone',
    'pet_air_purifier',
    'pet_filtered_water',
    'pet_food',
    'pet_litter',
    'pet_cat_tree',
    'pet_grooming_avail',
    'pet_taxi',
    'pet_medication_support',
  ];

  static const Map<String, String> _humanAmenityLabels = {
    'wifi': 'stay_rooms.amenity_wifi',
    'ac': 'stay_rooms.amenity_ac',
    'water_heater': 'stay_rooms.amenity_water_heater',
    'tv': 'stay_rooms.amenity_tv',
    'parking': 'stay_rooms.amenity_parking',
    'breakfast': 'stay_rooms.amenity_breakfast',
    'kitchen': 'stay_rooms.amenity_kitchen',
    'pool': 'stay_rooms.amenity_pool',
    'bbq': 'stay_rooms.amenity_bbq',
    'balcony': 'stay_rooms.amenity_balcony',
    'washer': 'stay_rooms.amenity_washer',
    'iron': 'stay_rooms.amenity_iron',
    'workspace': 'stay_rooms.amenity_workspace',
    'sejadah': 'stay_rooms.amenity_sejadah',
    'smart_lock': 'stay_rooms.amenity_smart_lock',
    'ev_charger': 'stay_rooms.amenity_ev_charger',
  };

  static const Map<String, String> _petAmenityLabels = {
    'ac': 'stay_rooms.amenity_ac',
    'pet_cctv': 'stay_rooms.amenity_pet_cctv',
    'pet_daily_update': 'stay_rooms.amenity_pet_daily_update',
    'pet_vet_on_call': 'stay_rooms.amenity_pet_vet_on_call',
    'pet_playtime': 'stay_rooms.amenity_pet_playtime',
    'pet_outdoor_run': 'stay_rooms.amenity_pet_outdoor_run',
    'pet_cage_free': 'stay_rooms.amenity_pet_cage_free',
    'pet_separate_species_zone': 'stay_rooms.amenity_pet_separate_species_zone',
    'pet_separate_cat_zone': 'stay_rooms.amenity_pet_separate_cat_zone',
    'pet_air_purifier': 'stay_rooms.amenity_pet_air_purifier',
    'pet_filtered_water': 'stay_rooms.amenity_pet_filtered_water',
    'pet_food': 'stay_rooms.amenity_pet_food',
    'pet_litter': 'stay_rooms.amenity_pet_litter',
    'pet_cat_tree': 'stay_rooms.amenity_pet_cat_tree',
    'pet_grooming_avail': 'stay_rooms.amenity_pet_grooming_avail',
    'pet_taxi': 'stay_rooms.amenity_pet_taxi',
    'pet_medication_support': 'stay_rooms.amenity_pet_medication_support',
  };

  static const StayProfileConfig homestay = StayProfileConfig(
    kind: StayKind.homestay,
    isPetHotel: false,
    prefersWholeUnit: true,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedHome11,
    unitModes: [_wholeUnitOption, _roomOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'smart_lock_pin',
      'extra_mattress',
      'house_rules',
      'bbq_addon',
    ],
  );

  static const StayProfileConfig chalet = StayProfileConfig(
    kind: StayKind.chalet,
    isPetHotel: false,
    prefersWholeUnit: true,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedHome11,
    unitModes: [_wholeUnitOption, _roomOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'bbq_addon',
      'extra_mattress',
      'house_rules',
    ],
  );

  static const StayProfileConfig glamping = StayProfileConfig(
    kind: StayKind.glamping,
    isPetHotel: false,
    prefersWholeUnit: true,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedSparkles,
    unitModes: [_wholeUnitOption, _roomOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'bbq_addon',
      'camp_activity',
      'breakfast_addon',
    ],
  );

  static const StayProfileConfig hotel = StayProfileConfig(
    kind: StayKind.hotel,
    isPetHotel: false,
    prefersWholeUnit: false,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedHotel01,
    unitModes: [_roomOption, _wholeUnitOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'late_checkout',
      'extra_bed',
      'breakfast_addon',
      'housekeeping_notes',
    ],
  );

  static const StayProfileConfig resort = StayProfileConfig(
    kind: StayKind.resort,
    isPetHotel: false,
    prefersWholeUnit: false,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedHotel01,
    unitModes: [_roomOption, _wholeUnitOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'late_checkout',
      'extra_bed',
      'breakfast_addon',
      'resort_pass',
    ],
  );

  static const StayProfileConfig roomstay = StayProfileConfig(
    kind: StayKind.roomstay,
    isPetHotel: false,
    prefersWholeUnit: false,
    showBedroomsAndBathrooms: true,
    accentColor: _stayPurple,
    accentSecondary: _stayPurpleDark,
    primaryIcon: HugeIcons.strokeRoundedBedDouble,
    unitModes: [_roomOption, _wholeUnitOption],
    amenityKeys: _humanAmenityKeys,
    amenityLabelKeys: _humanAmenityLabels,
    supportedModuleIds: [
      'security_deposit',
      'late_checkout',
      'smart_lock_pin',
    ],
  );

  static const StayProfileConfig petHotel = StayProfileConfig(
    kind: StayKind.petHotel,
    isPetHotel: true,
    prefersWholeUnit: false,
    showBedroomsAndBathrooms: false,
    accentColor: _petAmber,
    accentSecondary: _petAmberDark,
    primaryIcon: HugeIcons.strokeRoundedBedDouble,
    unitModes: [_petCabinOption, _petSuiteOption, _petPlaypenOption],
    amenityKeys: _petAmenityKeys,
    amenityLabelKeys: _petAmenityLabels,
    supportedModuleIds: [
      'vaccination_check',
      'feeding_schedule',
      'daily_photo_update',
      'medication_notes',
      'multi_pet_discount',
    ],
  );

  static const List<StayProfileConfig> allProfiles = [
    homestay,
    hotel,
    resort,
    chalet,
    roomstay,
    glamping,
    petHotel,
  ];

  static StayProfileConfig? fromKindId(String? id) {
    final normalized = (id ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'homestay':
      case 'stay':
        return homestay;
      case 'hotel':
      case 'hospitality':
        return hotel;
      case 'resort':
        return resort;
      case 'chalet':
        return chalet;
      case 'roomstay':
        return roomstay;
      case 'glamping':
        return glamping;
      case 'pet_hotel':
      case 'cat_hotel':
        return petHotel;
      default:
        return null;
    }
  }

  /// Resolves the appropriate [StayProfileConfig] from taxonomy fields and legacy
  /// category labels. Non-stay businesses (especially `pet_shop`, `pet_grooming`,
  /// `pet_clinic`, `pet_cafe`, or sports venues) strictly return `null`.
  static StayProfileConfig? resolve({
    String? businessType,
    String? categoryGroup,
    String? bookingMode,
    String? category,
    String? industry,
    bool hasRooms = false,
  }) {
    final bType = (businessType ?? '').trim().toLowerCase();
    final cGroup = (categoryGroup ?? '').trim().toLowerCase();
    final bMode = (bookingMode ?? '').trim().toLowerCase();
    final cat = (category ?? '').trim().toLowerCase();
    final ind = (industry ?? '').trim().toLowerCase();

    // 1. Explicit non-stay exclusions (never absorb pet retail/grooming/vet/cafe or sports)
    const nonStayPetTypes = {
      'pet_shop',
      'pet_grooming',
      'pet_clinic',
      'pet_cafe',
    };
    if (nonStayPetTypes.contains(bType)) return null;

    const sportsTypes = {
      'futsal_court',
      'badminton_court',
      'pickleball_court',
      'sports_complex',
      'fitness_gym',
      'yoga_pilates',
      'swimming_academy',
    };
    if (cGroup == 'sports' || sportsTypes.contains(bType)) return null;

    // 2. Direct taxonomy business_type match
    final direct = fromKindId(bType);
    if (direct != null) return direct;

    // 3. Pets category group: only pet hotels / overnight boarding qualify
    if (cGroup == 'pets') {
      final combined = '$cat $ind';
      final isBoardingText = combined.contains('hotel') ||
          combined.contains('boarding') ||
          combined.contains('asrama') ||
          combined.contains('inap');
      if (bMode == 'overnight' || hasRooms || isBoardingText) {
        return petHotel;
      }
      return null;
    }

    // 4. Stay category group or explicit overnight booking mode
    final combined = '$cat $ind';
    if (cGroup == 'stay' || bMode == 'overnight') {
      if (combined.contains('pet') ||
          combined.contains('kucing') ||
          combined.contains('haiwan') ||
          combined.contains('cat hotel')) {
        return petHotel;
      }
      return _inferHumanStayFromText(combined) ?? homestay;
    }

    // 5. Fallback heuristics for legacy accounts lacking taxonomy columns
    final looksLikePet = combined.contains('pet') ||
        combined.contains('kucing') ||
        combined.contains('haiwan') ||
        combined.contains('cat');
    if (looksLikePet) {
      final isNonHotelPet = combined.contains('shop') ||
          combined.contains('kedai') ||
          combined.contains('groom') ||
          combined.contains('clinic') ||
          combined.contains('klinik') ||
          combined.contains('vet') ||
          combined.contains('cafe') ||
          combined.contains('kafe');
      final isBoardingPet = combined.contains('hotel') ||
          combined.contains('boarding') ||
          combined.contains('asrama') ||
          combined.contains('inap');
      if (!isNonHotelPet && (isBoardingPet || hasRooms)) {
        return petHotel;
      }
      return null;
    }

    final inferredHuman = _inferHumanStayFromText(combined);
    if (inferredHuman != null) return inferredHuman;

    if (hasRooms) return homestay;
    return null;
  }

  static StayProfileConfig? _inferHumanStayFromText(String combined) {
    if (combined.contains('glamping')) return glamping;
    if (combined.contains('chalet')) return chalet;
    if (combined.contains('resort')) return resort;
    if (combined.contains('roomstay')) return roomstay;
    if (combined.contains('homestay') ||
        combined.contains('villa') ||
        combined.contains('vila')) {
      return homestay;
    }
    if (combined.contains('hotel') || combined.contains('penginapan')) {
      return hotel;
    }
    return null;
  }

  /// Synchronously resolve a StayProfileConfig from an already-cached
  /// `BusinessService.cachedProfile` map so screens render the right accent
  /// color and title on frame 1 with zero homestay/purple flash.
  static StayProfileConfig? fromBusinessMap(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    final settings = profile['settings'];
    final opHours = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;
    final rawRooms = opHours?['rooms'];
    final hasRooms = rawRooms is List && rawRooms.isNotEmpty;
    return resolve(
      businessType:
          (opHours?['business_type'] ?? profile['business_type'])?.toString(),
      categoryGroup:
          (opHours?['category_group'] ?? profile['category_group'])?.toString(),
      bookingMode:
          (opHours?['booking_mode'] ?? profile['booking_mode'])?.toString(),
      category:
          (profile['category'] ?? profile['business_category'])?.toString(),
      industry:
          (profile['business_industry'] ?? profile['industry'])?.toString(),
      hasRooms: hasRooms,
    );
  }
}
