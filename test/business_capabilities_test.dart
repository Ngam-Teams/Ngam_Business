import 'package:flutter_test/flutter_test.dart';
import 'package:ngam_business/features/settings/models/business_capabilities.dart';

void main() {
  group('BusinessCapabilities.fromProfile', () {
    test('classifies homestay / chalet / hotel as stay with stay defaults', () {
      final homestay = BusinessCapabilities.fromProfile({
        'business_type': 'homestay',
        'category_group': 'stay',
        'booking_mode': 'overnight',
      });
      expect(homestay.kind, BusinessProfileKind.stay);
      expect(homestay.isStay, isTrue);
      expect(homestay.isStayOrPetHotel, isTrue);
      expect(homestay.isWholeUnitStay, isTrue);
      expect(homestay.isBookingCore, isTrue);
      expect(homestay.primaryListingsRoute, '/stay-rooms-management');
      expect(homestay.defaultStationType, 'bilik');
      expect(homestay.defaultShowOrdersTab, isFalse);
      expect(homestay.defaultShowKdsTab, isFalse);
      expect(homestay.showKdsModeOption, isFalse);
      expect(homestay.whatsappTemplateCategory, 'stay');

      final hotel = BusinessCapabilities.fromProfile({
        'business_type': 'hotel',
        'category_group': 'stay',
      });
      expect(hotel.kind, BusinessProfileKind.stay);
      expect(hotel.isWholeUnitStay, isFalse);
    });

    test('classifies pet_hotel and legacy cat_hotel as petHotel before generic stay', () {
      final petHotel = BusinessCapabilities.fromProfile({
        'business_type': 'pet_hotel',
        'category_group': 'pets',
        'booking_mode': 'overnight',
      });
      expect(petHotel.kind, BusinessProfileKind.petHotel);
      expect(petHotel.isPetHotel, isTrue);
      expect(petHotel.isStayOrPetHotel, isTrue);
      expect(petHotel.primaryListingsRoute, '/stay-rooms-management');
      expect(petHotel.defaultStationType, 'bilik');
      expect(petHotel.showKdsQuickAction, isFalse);
      expect(petHotel.whatsappTemplateCategory, 'pet_hotel');

      final legacyCatHotel = BusinessCapabilities.fromProfile({
        'business_type': 'cat_hotel',
      });
      expect(legacyCatHotel.kind, BusinessProfileKind.petHotel);
    });

    test('classifies pickleball, badminton, futsal, and sports_complex as sportsCourts', () {
      for (final type in ['pickleball_court', 'badminton_court', 'futsal_court', 'sports_complex']) {
        final caps = BusinessCapabilities.fromProfile({'business_type': type});
        expect(caps.kind, BusinessProfileKind.sportsCourts, reason: 'Failed for $type');
        expect(caps.isSportsCourts, isTrue);
        expect(caps.isBookingCore, isTrue);
        expect(caps.primaryListingsRoute, '/courts-management');
        expect(caps.defaultStationType, 'gelanggang');
        expect(caps.defaultShowOrdersTab, isFalse);
        expect(caps.defaultShowPosTab, isFalse);
        expect(caps.showKdsQuickAction, isFalse);
        expect(caps.showKdsModeOption, isFalse);
        expect(caps.whatsappTemplateCategory, 'sports');
      }
    });

    test('classifies fitness_gym, yoga_pilates, and swimming_academy as appointmentService (NOT sportsCourts)', () {
      for (final type in ['fitness_gym', 'yoga_pilates', 'swimming_academy']) {
        final caps = BusinessCapabilities.fromProfile({'business_type': type});
        expect(caps.kind, BusinessProfileKind.appointmentService, reason: 'Failed for $type');
        expect(caps.isSportsCourts, isFalse);
        expect(caps.isAppointmentService, isTrue);
        expect(caps.primaryListingsRoute, '/services-management');
      }
    });

    test('classifies barbershop, muslimah_salon, spa_massage, pet_grooming, carwash with smart stations', () {
      final barber = BusinessCapabilities.fromProfile({'business_type': 'barbershop'});
      expect(barber.kind, BusinessProfileKind.appointmentService);
      expect(barber.primaryListingsRoute, '/services-management');
      expect(barber.defaultStationType, 'kerusi');
      expect(barber.defaultShowWalkInQueue, isTrue);
      expect(barber.whatsappTemplateCategory, 'services');

      final muslimah = BusinessCapabilities.fromProfile({'business_type': 'muslimah_salon'});
      expect(muslimah.kind, BusinessProfileKind.appointmentService);
      expect(muslimah.defaultStationType, 'kerusi');

      final spa = BusinessCapabilities.fromProfile({'business_type': 'spa_massage'});
      expect(spa.kind, BusinessProfileKind.appointmentService);
      expect(spa.defaultStationType, 'bilik');

      final petGrooming = BusinessCapabilities.fromProfile({'business_type': 'pet_grooming'});
      expect(petGrooming.kind, BusinessProfileKind.appointmentService);
      expect(petGrooming.defaultStationType, 'kerusi');

      final carwash = BusinessCapabilities.fromProfile({'business_type': 'carwash'});
      expect(carwash.kind, BusinessProfileKind.appointmentService);
      expect(carwash.defaultStationType, 'bay');
    });

    test('classifies cafe, restaurant, and pet_cafe as fnbCafe with KDS & table QR', () {
      final cafe = BusinessCapabilities.fromProfile({
        'business_type': 'cafe',
        'category_group': 'fnb',
      });
      expect(cafe.kind, BusinessProfileKind.fnbCafe);
      expect(cafe.isFnb, isTrue);
      expect(cafe.isBookingCore, isFalse);
      expect(cafe.primaryListingsRoute, '/product-catalogue');
      expect(cafe.defaultStationType, 'meja');
      expect(cafe.defaultShowOrdersTab, isTrue);
      expect(cafe.defaultShowPosTab, isTrue);
      expect(cafe.defaultShowKdsTab, isTrue);
      expect(cafe.showKdsQuickAction, isTrue);
      expect(cafe.whatsappTemplateCategory, 'fnb');

      final petCafe = BusinessCapabilities.fromProfile({'business_type': 'pet_cafe'});
      expect(petCafe.kind, BusinessProfileKind.fnbCafe);
    });

    test('classifies retail and pet_shop as retail without KDS', () {
      final retail = BusinessCapabilities.fromProfile({
        'business_type': 'fashion_boutique',
        'category_group': 'retail',
      });
      expect(retail.kind, BusinessProfileKind.retail);
      expect(retail.isRetail, isTrue);
      expect(retail.isBookingCore, isFalse);
      expect(retail.primaryListingsRoute, '/product-catalogue');
      expect(retail.defaultStationType, 'kaunter');
      expect(retail.defaultShowOrdersTab, isTrue);
      expect(retail.defaultShowPosTab, isTrue);
      expect(retail.defaultShowKdsTab, isFalse);
      expect(retail.showKdsQuickAction, isFalse);
      expect(retail.whatsappTemplateCategory, 'retail');

      final petShop = BusinessCapabilities.fromProfile({'business_type': 'pet_shop'});
      expect(petShop.kind, BusinessProfileKind.retail);
    });

    test('reads nested settings.operating_hours fallback cleanly', () {
      final nested = BusinessCapabilities.fromProfile({
        'settings': {
          'operating_hours': {
            'business_type': 'pickleball_court',
            'category_group': 'sports',
            'booking_mode': 'time_slot',
          },
        },
      });
      expect(nested.kind, BusinessProfileKind.sportsCourts);
      expect(nested.defaultStationType, 'gelanggang');
    });
  });
}
