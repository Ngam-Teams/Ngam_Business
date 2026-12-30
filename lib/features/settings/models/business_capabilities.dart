import 'business_type_catalog.dart';

/// Canonical niche classification for Ngam Business merchants.
enum BusinessProfileKind {
  stay,
  petHotel,
  sportsCourts,
  appointmentService,
  fnbCafe,
  retail,
}

/// Central capability resolver derived from a merchant's business profile.
///
/// Single source of truth for niche-adaptive routing, KPIs, Store Hub defaults,
/// Quick Actions curation, QR station labels, and WhatsApp marketing templates.
class BusinessCapabilities {
  final BusinessProfileKind kind;
  final String businessType;
  final String categoryGroup;
  final String bookingMode;

  const BusinessCapabilities({
    required this.kind,
    required this.businessType,
    required this.categoryGroup,
    required this.bookingMode,
  });

  static const Set<String> _sportsCourtTypes = {
    'futsal_court',
    'badminton_court',
    'pickleball_court',
    'sports_complex',
  };

  static const Set<String> _appointmentCategoryGroups = {
    'beauty',
    'automotive',
    'home_services',
    'health',
    'education',
    'professional',
  };

  static const Set<String> _appointmentExplicitTypes = {
    'pet_grooming',
    'pet_clinic',
    'fitness_gym',
    'yoga_pilates',
    'swimming_academy',
  };

  static const Set<String> _wholeUnitStayTypes = {
    'homestay',
    'chalet',
    'glamping',
  };

  static const Set<String> _chairTypes = {
    'barbershop',
    'muslimah_salon',
    'nail_lash',
    'pet_grooming',
  };

  static const Set<String> _roomAppointmentTypes = {
    'spa_massage',
    'aesthetic_clinic',
    'medical_clinic',
    'dental_clinic',
    'physiotherapy',
    'acupuncture_hijama',
    'pet_clinic',
    'photography_studio',
    'coworking_space',
    'event_hall',
  };

  static const Set<String> _autoBayTypes = {
    'carwash',
    'detailing',
    'workshop',
    'tyre_battery',
    'tint_accessories',
    'motorcycle_shop',
  };

  /// Resolves [BusinessCapabilities] from a merchant [profile] map.
  ///
  /// Reads `business_type`, `category_group`, and `booking_mode` from the top-level
  /// profile first, then falls back to `profile['settings']['operating_hours']`,
  /// then to [BusinessTypeCatalog.findById], and finally to legacy industry hints.
  factory BusinessCapabilities.fromProfile(Map<String, dynamic>? profile) {
    if (profile == null) {
      return const BusinessCapabilities(
        kind: BusinessProfileKind.retail,
        businessType: '',
        categoryGroup: '',
        bookingMode: '',
      );
    }

    final settings = profile['settings'];
    final opHours = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;

    final rawType = (profile['business_type'] ?? opHours?['business_type'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final rawCategoryGroup =
        (profile['category_group'] ?? opHours?['category_group'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final rawBookingMode =
        (profile['booking_mode'] ?? opHours?['booking_mode'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final rawIndustry = (profile['business_industry'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final rawCategory = (profile['category'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    final catalogItem = BusinessTypeCatalog.findById(
      rawType.isNotEmpty
          ? rawType
          : (rawCategory.isNotEmpty ? rawCategory : null),
    );

    final resolvedType = catalogItem?.id ?? rawType;
    String resolvedGroup = rawCategoryGroup.isNotEmpty
        ? rawCategoryGroup
        : (catalogItem?.categoryGroup ?? '');
    final resolvedBookingMode = rawBookingMode.isNotEmpty
        ? rawBookingMode
        : (catalogItem?.bookingMode ?? '');

    // 1. Pet Hotel (must be checked before generic overnight/stay)
    if (resolvedType == 'pet_hotel' ||
        rawType == 'pet_hotel' ||
        rawType == 'cat_hotel') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.petHotel,
        businessType: resolvedType.isNotEmpty ? resolvedType : 'pet_hotel',
        categoryGroup: resolvedGroup.isNotEmpty ? resolvedGroup : 'pets',
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'overnight',
      );
    }

    // 2. Accommodation & Overnight Stays
    if (resolvedGroup == 'stay' || resolvedBookingMode == 'overnight') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.stay,
        businessType: resolvedType,
        categoryGroup: resolvedGroup.isNotEmpty ? resolvedGroup : 'stay',
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'overnight',
      );
    }

    // 3. Sports Courts
    if (_sportsCourtTypes.contains(resolvedType) ||
        _sportsCourtTypes.contains(rawType)) {
      return BusinessCapabilities(
        kind: BusinessProfileKind.sportsCourts,
        businessType: resolvedType,
        categoryGroup: resolvedGroup.isNotEmpty ? resolvedGroup : 'sports',
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'time_slot',
      );
    }

    // 4. F&B & Pet Cafe
    if (resolvedGroup == 'fnb' ||
        resolvedType == 'pet_cafe' ||
        rawType == 'pet_cafe') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.fnbCafe,
        businessType: resolvedType,
        categoryGroup: resolvedGroup.isNotEmpty ? resolvedGroup : 'fnb',
        bookingMode: resolvedBookingMode,
      );
    }

    // 5. Retail & Pet Shop
    if (resolvedGroup == 'retail' ||
        resolvedType == 'pet_shop' ||
        rawType == 'pet_shop') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.retail,
        businessType: resolvedType,
        categoryGroup: resolvedGroup.isNotEmpty ? resolvedGroup : 'retail',
        bookingMode: resolvedBookingMode,
      );
    }

    // 6. Appointment & Time-Slot Services
    if (_appointmentCategoryGroups.contains(resolvedGroup) ||
        _appointmentExplicitTypes.contains(resolvedType) ||
        _appointmentExplicitTypes.contains(rawType)) {
      return BusinessCapabilities(
        kind: BusinessProfileKind.appointmentService,
        businessType: resolvedType,
        categoryGroup: resolvedGroup,
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'time_slot',
      );
    }

    // 7. Generic category_group fallbacks
    if (resolvedGroup == 'sports') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.sportsCourts,
        businessType: resolvedType,
        categoryGroup: 'sports',
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'time_slot',
      );
    }
    if (resolvedGroup == 'pets') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.appointmentService,
        businessType: resolvedType,
        categoryGroup: 'pets',
        bookingMode:
            resolvedBookingMode.isNotEmpty ? resolvedBookingMode : 'time_slot',
      );
    }

    // 8. Legacy profile heuristics when business_type & category_group are unset
    final blob = [
      rawType,
      rawCategory,
      rawIndustry,
      (profile['business_name'] ?? profile['name'] ?? '')
          .toString()
          .toLowerCase(),
    ].where((s) => s.isNotEmpty).join(' ');

    if (blob.contains('pet hotel') ||
        blob.contains('cat hotel') ||
        blob.contains('hotel kucing') ||
        blob.contains('asrama kucing')) {
      return BusinessCapabilities(
        kind: BusinessProfileKind.petHotel,
        businessType: resolvedType,
        categoryGroup: 'pets',
        bookingMode: 'overnight',
      );
    }
    if (blob.contains('homestay') ||
        blob.contains('roomstay') ||
        blob.contains('chalet') ||
        blob.contains('resort') ||
        blob.contains('glamping') ||
        blob.contains('hotel') ||
        blob.contains('penginapan')) {
      return BusinessCapabilities(
        kind: BusinessProfileKind.stay,
        businessType: resolvedType,
        categoryGroup: 'stay',
        bookingMode: 'overnight',
      );
    }
    if (blob.contains('futsal') ||
        blob.contains('badminton') ||
        blob.contains('pickleball') ||
        blob.contains('padel') ||
        blob.contains('tennis') ||
        blob.contains('squash') ||
        blob.contains('gelanggang') ||
        blob.contains('padang') ||
        blob.contains('arena') ||
        blob.contains('sukan') ||
        blob.contains('court')) {
      return BusinessCapabilities(
        kind: BusinessProfileKind.sportsCourts,
        businessType: resolvedType,
        categoryGroup: 'sports',
        bookingMode: 'time_slot',
      );
    }

    if (rawIndustry == 'fnb') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.fnbCafe,
        businessType: resolvedType,
        categoryGroup: 'fnb',
        bookingMode: resolvedBookingMode,
      );
    }
    if (rawIndustry == 'retail') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.retail,
        businessType: resolvedType,
        categoryGroup: 'retail',
        bookingMode: resolvedBookingMode,
      );
    }
    if (rawIndustry == 'barber' || rawIndustry == 'beauty') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.appointmentService,
        businessType: resolvedType,
        categoryGroup: 'beauty',
        bookingMode: 'time_slot',
      );
    }
    if (blob.contains('carwash') ||
        blob.contains('cuci kereta') ||
        blob.contains('bengkel') ||
        blob.contains('workshop') ||
        blob.contains('detailing') ||
        blob.contains('auto')) {
      resolvedGroup = 'automotive';
      return BusinessCapabilities(
        kind: BusinessProfileKind.appointmentService,
        businessType: resolvedType,
        categoryGroup: resolvedGroup,
        bookingMode: 'time_slot',
      );
    }
    if (rawIndustry == 'services' || resolvedBookingMode == 'time_slot') {
      return BusinessCapabilities(
        kind: BusinessProfileKind.appointmentService,
        businessType: resolvedType,
        categoryGroup: resolvedGroup,
        bookingMode: 'time_slot',
      );
    }

    return BusinessCapabilities(
      kind: BusinessProfileKind.retail,
      businessType: resolvedType,
      categoryGroup: resolvedGroup,
      bookingMode: resolvedBookingMode,
    );
  }

  bool get isBookingCore =>
      isStayOrPetHotel || isSportsCourts || isAppointmentService;

  bool get isStay => kind == BusinessProfileKind.stay;
  bool get isPetHotel => kind == BusinessProfileKind.petHotel;
  bool get isStayOrPetHotel => isStay || isPetHotel;
  bool get isWholeUnitStay => _wholeUnitStayTypes.contains(businessType);
  bool get isSportsCourts => kind == BusinessProfileKind.sportsCourts;
  bool get isAppointmentService =>
      kind == BusinessProfileKind.appointmentService;
  bool get isFnb => kind == BusinessProfileKind.fnbCafe;
  bool get isRetail => kind == BusinessProfileKind.retail;

  /// Primary catalog management route for this merchant niche.
  String get primaryListingsRoute {
    switch (kind) {
      case BusinessProfileKind.stay:
      case BusinessProfileKind.petHotel:
        return '/stay-rooms-management';
      case BusinessProfileKind.sportsCourts:
        return '/courts-management';
      case BusinessProfileKind.appointmentService:
        return '/services-management';
      case BusinessProfileKind.fnbCafe:
      case BusinessProfileKind.retail:
        return '/product-catalogue';
    }
  }

  /// Default QR station label type matching `QrGeneratorPage._stationLabelOptions`.
  String get defaultStationType {
    switch (kind) {
      case BusinessProfileKind.stay:
      case BusinessProfileKind.petHotel:
        return 'bilik';
      case BusinessProfileKind.sportsCourts:
        return 'gelanggang';
      case BusinessProfileKind.fnbCafe:
        return 'meja';
      case BusinessProfileKind.retail:
        return 'kaunter';
      case BusinessProfileKind.appointmentService:
        if (categoryGroup == 'automotive' ||
            _autoBayTypes.contains(businessType)) {
          return 'bay';
        }
        if (_chairTypes.contains(businessType) ||
            (categoryGroup == 'beauty' &&
                !_roomAppointmentTypes.contains(businessType))) {
          return 'kerusi';
        }
        if (_roomAppointmentTypes.contains(businessType) ||
            categoryGroup == 'health') {
          return 'bilik';
        }
        return 'kaunter';
    }
  }

  bool get defaultShowOrdersTab => isFnb || isRetail;

  bool get defaultShowPosTab => isFnb || isRetail;

  bool get defaultShowKdsTab => isFnb;

  bool get defaultShowWalkInQueue => isAppointmentService;

  bool get showCashDrawerQuickAction =>
      isFnb || isRetail || isAppointmentService;

  bool get showReceiptPrinterQuickAction =>
      isFnb || isRetail || isAppointmentService;

  bool get showKdsQuickAction => isFnb;

  bool get showQueueQuickAction => isFnb || isRetail || isAppointmentService;

  /// Whether KDS toggle should be visible by default in Store Hub Mode Settings.
  bool get showKdsModeOption => !isStayOrPetHotel && !isSportsCourts;

  /// Category key for niche-adapted WhatsApp marketing broadcast templates.
  String get whatsappTemplateCategory {
    switch (kind) {
      case BusinessProfileKind.stay:
        return 'stay';
      case BusinessProfileKind.petHotel:
        return 'pet_hotel';
      case BusinessProfileKind.sportsCourts:
        return 'sports';
      case BusinessProfileKind.appointmentService:
        return 'services';
      case BusinessProfileKind.fnbCafe:
        return 'fnb';
      case BusinessProfileKind.retail:
        return 'retail';
    }
  }
}
