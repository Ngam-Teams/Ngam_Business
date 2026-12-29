import 'package:flutter_test/flutter_test.dart';
import 'package:ngam_business/features/settings/models/store_readiness.dart';

void main() {
  group('StoreReadinessReport Stay category support', () {
    test('marks homestay as stay business with homestay-specific listing step & route', () {
      final report = StoreReadinessReport.evaluate(
        profile: {
          'business_name': 'Homestay Saya',
          'business_handle': 'homestaysaya',
          'business_type': 'homestay',
          'category_group': 'stay',
          'booking_mode': 'overnight',
          'business_cover_url': 'https://media.ngam.dev/cover.jpg',
          'address_line': 'Changkat Jering',
          'business_city': 'Taiping',
          'latitude': 4.78,
          'longitude': 100.72,
          'business_phone': '+60123456789',
          'kyc_status': 'verified',
        },
        listingCount: 0,
      );

      expect(report.isStayBusiness, isTrue);
      expect(report.isPetHotel, isFalse);
      expect(report.listingsRoute, equals('/stay-rooms-management'));
      final listingsStep = report.steps.firstWhere((s) => s.id == 'listings');
      expect(listingsStep.isDone, isFalse);
      expect(listingsStep.titleKey, equals('store_readiness.step_listings_homestay_title'));
      expect(listingsStep.route, equals('/stay-rooms-management'));
    });

    test('marks hotel as stay business with stay room listing step', () {
      final report = StoreReadinessReport.evaluate(
        profile: {
          'business_name': 'Grand Hotel',
          'business_handle': 'grandhotel',
          'business_type': 'hotel',
          'category_group': 'stay',
          'booking_mode': 'overnight',
        },
        listingCount: 2,
      );

      expect(report.isStayBusiness, isTrue);
      expect(report.isPetHotel, isFalse);
      final listingsStep = report.steps.firstWhere((s) => s.id == 'listings');
      expect(listingsStep.isDone, isTrue);
      expect(listingsStep.titleKey, equals('store_readiness.step_listings_stay_title'));
    });

    test('marks pet_hotel as stay business with pet hotel listing step', () {
      final report = StoreReadinessReport.evaluate(
        profile: {
          'business_name': 'Purrfect Cat Hotel',
          'business_handle': 'purrfectcat',
          'business_type': 'pet_hotel',
          'category_group': 'pets',
          'booking_mode': 'overnight',
        },
        listingCount: 0,
      );

      expect(report.isStayBusiness, isTrue);
      expect(report.isPetHotel, isTrue);
      expect(report.listingsRoute, equals('/stay-rooms-management'));
      final listingsStep = report.steps.firstWhere((s) => s.id == 'listings');
      expect(listingsStep.titleKey, equals('store_readiness.step_listings_pet_hotel_title'));
    });
  });
}
