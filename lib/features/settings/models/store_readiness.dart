import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import 'business_capabilities.dart';
import 'business_type_catalog.dart';

/// Represents a single mandatory step required before a store can Go Live on Ngam.
class ReadinessStep {
  final String id;
  final String titleKey;
  final String subtitleKey;
  final dynamic icon;
  final bool isDone;
  final String? statusBadgeKey;
  final Color? statusBadgeColor;
  final String route;

  const ReadinessStep({
    required this.id,
    required this.titleKey,
    required this.subtitleKey,
    required this.icon,
    required this.isDone,
    required this.route,
    this.statusBadgeKey,
    this.statusBadgeColor,
  });
}

/// Evaluates the 6 mandatory Go-Live requirements (Ngam Soft-Launch Standard):
/// 1. Store Identity (valid name, handle, category/type)
/// 2. Logo or Cover Photo
/// 3. Address & Valid Map Pin Coordinates (non-null, non-(0,0))
/// 4. Contact Phone / WhatsApp
/// 5. At least 1 active Listing (room / court / product / service)
/// 6. Identity Verification (KYC approved by Ngam Admin)
class StoreReadinessReport {
  final bool isPublished;
  final String kycStatus;
  final int listingCount;
  final bool isStayBusiness;
  final bool isPetHotel;
  final bool isSportsCourts;
  final bool isAppointmentService;
  final String listingsRoute;
  final List<ReadinessStep> steps;

  const StoreReadinessReport({
    required this.isPublished,
    required this.kycStatus,
    required this.listingCount,
    this.isStayBusiness = false,
    this.isPetHotel = false,
    this.isSportsCourts = false,
    this.isAppointmentService = false,
    this.listingsRoute = '/product-catalogue',
    required this.steps,
  });

  int get completedCount => steps.where((s) => s.isDone).length;
  int get totalCount => steps.length;
  bool get isReadyToPublish => completedCount == totalCount && totalCount > 0;
  double get progress => totalCount == 0 ? 0.0 : completedCount / totalCount;

  static String resolveListingsRoute(Map<String, dynamic> profile) {
    return BusinessCapabilities.fromProfile(profile).primaryListingsRoute;
  }

  factory StoreReadinessReport.evaluate({
    required Map<String, dynamic> profile,
    required int listingCount,
  }) {
    final name = (profile['business_name'] ?? '').toString().trim();
    final handle = (profile['business_handle'] ?? '').toString().trim();
    final settings = profile['settings'];
    final opHours = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;
    final bType = (profile['business_type'] ?? opHours?['business_type'] ?? '')
        .toString()
        .trim();
    final catalogMatch = BusinessTypeCatalog.findById(bType);
    final caps = BusinessCapabilities.fromProfile(profile);

    final isStayBusiness = caps.isStayOrPetHotel;
    final isPetHotel = caps.isPetHotel;
    final isSportsCourts = caps.isSportsCourts;
    final isAppointmentService = caps.isAppointmentService;
    final isWholeUnitStay = caps.isWholeUnitStay;

    final hasIdentity = name.isNotEmpty &&
        name.toLowerCase() != 'my business' &&
        handle.isNotEmpty &&
        (bType.isNotEmpty || catalogMatch != null);

    final logoUrl = (profile['business_logo_url'] ?? '').toString().trim();
    final coverUrl = (profile['business_cover_url'] ?? '').toString().trim();
    final hasVisual = logoUrl.isNotEmpty || coverUrl.isNotEmpty;

    final address = (profile['address_line'] ?? '').toString().trim();
    final city = (profile['business_city'] ?? '').toString().trim();
    final lat = (profile['latitude'] as num?)?.toDouble();
    final lng = (profile['longitude'] as num?)?.toDouble();
    final hasValidCoords = lat != null &&
        lng != null &&
        !(lat == 0.0 && lng == 0.0);
    final hasLocation = (address.isNotEmpty || city.isNotEmpty) && hasValidCoords;

    final phone = (profile['business_phone'] ?? '').toString().trim();
    final hasPhone = phone.isNotEmpty;

    final hasListings = listingCount > 0;

    final kycStatus = (profile['kyc_status'] ?? 'unverified')
        .toString()
        .toLowerCase()
        .trim();
    final isKycVerified = kycStatus == 'verified';

    String? kycBadgeKey;
    Color? kycBadgeColor;
    if (kycStatus == 'pending') {
      kycBadgeKey = 'store_readiness.kyc_pending_badge';
      kycBadgeColor = const Color(0xFFF59E0B);
    } else if (kycStatus == 'rejected') {
      kycBadgeKey = 'store_readiness.kyc_rejected_badge';
      kycBadgeColor = const Color(0xFFEF4444);
    }

    final listingsRoute = caps.primaryListingsRoute;
    final String listingsTitleKey;
    final String listingsSubKey;
    final dynamic listingsIcon;

    if (isPetHotel) {
      listingsTitleKey = 'store_readiness.step_listings_pet_hotel_title';
      listingsSubKey = 'store_readiness.step_listings_pet_hotel_sub';
      listingsIcon = HugeIcons.strokeRoundedHome01;
    } else if (isStayBusiness) {
      listingsTitleKey = isWholeUnitStay
          ? 'store_readiness.step_listings_homestay_title'
          : 'store_readiness.step_listings_stay_title';
      listingsSubKey = isWholeUnitStay
          ? 'store_readiness.step_listings_homestay_sub'
          : 'store_readiness.step_listings_stay_sub';
      listingsIcon = isWholeUnitStay
          ? HugeIcons.strokeRoundedHome01
          : HugeIcons.strokeRoundedHotel01;
    } else if (isSportsCourts) {
      listingsTitleKey = 'store_readiness.step_listings_courts_title';
      listingsSubKey = 'store_readiness.step_listings_courts_sub';
      listingsIcon = HugeIcons.strokeRoundedFootballPitch;
    } else if (isAppointmentService) {
      listingsTitleKey = 'store_readiness.step_listings_services_title';
      listingsSubKey = 'store_readiness.step_listings_services_sub';
      listingsIcon = HugeIcons.strokeRoundedCalendarCheckIn01;
    } else {
      listingsTitleKey = 'store_readiness.step_listings_item_title';
      listingsSubKey = 'store_readiness.step_listings_item_sub';
      listingsIcon = HugeIcons.strokeRoundedPackage;
    }

    final steps = <ReadinessStep>[
      ReadinessStep(
        id: 'identity',
        titleKey: 'store_readiness.step_identity_title',
        subtitleKey: 'store_readiness.step_identity_sub',
        icon: HugeIcons.strokeRoundedStore01,
        isDone: hasIdentity,
        route: '/business-profile',
      ),
      ReadinessStep(
        id: 'media',
        titleKey: 'store_readiness.step_media_title',
        subtitleKey: 'store_readiness.step_media_sub',
        icon: HugeIcons.strokeRoundedImage01,
        isDone: hasVisual,
        route: '/business-profile',
      ),
      ReadinessStep(
        id: 'location',
        titleKey: 'store_readiness.step_location_title',
        subtitleKey: 'store_readiness.step_location_sub',
        icon: HugeIcons.strokeRoundedLocation01,
        isDone: hasLocation,
        route: '/business-profile',
      ),
      ReadinessStep(
        id: 'phone',
        titleKey: 'store_readiness.step_phone_title',
        subtitleKey: 'store_readiness.step_phone_sub',
        icon: HugeIcons.strokeRoundedCall,
        isDone: hasPhone,
        route: '/business-profile',
      ),
      ReadinessStep(
        id: 'listings',
        titleKey: listingsTitleKey,
        subtitleKey: listingsSubKey,
        icon: listingsIcon,
        isDone: hasListings,
        route: listingsRoute,
      ),
      ReadinessStep(
        id: 'kyc',
        titleKey: 'store_readiness.step_kyc_title',
        subtitleKey: 'store_readiness.step_kyc_sub',
        icon: HugeIcons.strokeRoundedShieldEnergy,
        isDone: isKycVerified,
        statusBadgeKey: kycBadgeKey,
        statusBadgeColor: kycBadgeColor,
        route: '__kyc__',
      ),
    ];

    return StoreReadinessReport(
      isPublished: profile['is_published'] == true,
      kycStatus: kycStatus,
      listingCount: listingCount,
      isStayBusiness: isStayBusiness,
      isPetHotel: isPetHotel,
      isSportsCourts: isSportsCourts,
      isAppointmentService: isAppointmentService,
      listingsRoute: listingsRoute,
      steps: steps,
    );
  }
}
