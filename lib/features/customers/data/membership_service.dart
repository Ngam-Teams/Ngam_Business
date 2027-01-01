import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../settings/data/business_service.dart';

// =============================================================================
// CustomerMember Model
// =============================================================================

class CustomerMember {
  final String id;
  final String name;
  final String phone;
  final String tier; // 'Gold VIP' | 'Silver VIP' | 'Member' | 'Regular'
  final int stamps;
  final int totalStampsRequired;
  final int points;
  final int visits;
  final double totalSpent;
  final String? lastVisit;
  final String? qrCode;

  const CustomerMember({
    required this.id,
    required this.name,
    required this.phone,
    this.tier = 'Member',
    this.stamps = 0,
    this.totalStampsRequired = 5,
    this.points = 0,
    this.visits = 1,
    this.totalSpent = 0.0,
    this.lastVisit,
    this.qrCode,
  });

  bool get isVip => tier.contains('VIP');
  bool get hasFreeRewardAvailable => stamps >= totalStampsRequired;

  String get tierBadge {
    switch (tier) {
      case 'Gold VIP':
        return 'Gold VIP';
      case 'Silver VIP':
        return '⭐ Silver VIP';
      case 'Regular':
        return 'Pelanggan Biasa';
      default:
        return 'Ahli Ngam';
    }
  }

  static String _sanitizePhone(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    final lower = s.toLowerCase();
    if (lower.isEmpty ||
        lower == 'n/a' ||
        lower == 'na' ||
        lower == 'null' ||
        lower == 'none' ||
        lower == '-' ||
        lower == 'undefined') {
      return '';
    }
    return s;
  }

  factory CustomerMember.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString() ?? '';
    final shortId = rawId.length >= 8 ? rawId.substring(0, 8) : rawId;
    final code = json['member_code']?.toString().trim();
    return CustomerMember(
      id: rawId,
      name: json['customer_name']?.toString() ?? json['name']?.toString() ?? 'Pelanggan',
      phone: _sanitizePhone(json['customer_phone'] ?? json['phone']),
      tier: json['tier']?.toString() ?? 'Member',
      stamps: (json['current_stamps'] as num?)?.toInt() ?? (json['stamps'] as num?)?.toInt() ?? 0,
      totalStampsRequired: (json['total_stamps_required'] as num?)?.toInt() ?? 5,
      points: (json['points_balance'] as num?)?.toInt() ?? (json['points'] as num?)?.toInt() ?? 0,
      visits: (json['total_visits'] as num?)?.toInt() ?? (json['visits'] as num?)?.toInt() ?? 0,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ??
          (json['totalSpent'] as num?)?.toDouble() ??
          0.0,
      lastVisit: json['lastVisit']?.toString() ?? json['last_stamped_at']?.toString(),
      qrCode: (code != null && code.isNotEmpty)
          ? code
          : (json['qr_code']?.toString() ?? 'NGAM-MEM-$shortId'),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'customer_name': name,
    'customer_phone': phone,
    'tier': tier,
    'current_stamps': stamps,
    'total_stamps_required': totalStampsRequired,
    'points_balance': points,
    'points': points,
    'total_visits': visits,
    'visits': visits,
    'total_spent': totalSpent,
    'qr_code': qrCode,
  };
}

// =============================================================================
// MembershipService
// =============================================================================

class MembershipService {
  static final MembershipService instance = MembershipService._internal();
  MembershipService._internal({SupabaseClient? client, BusinessService? businessService})
      : _client = client ?? Supabase.instance.client,
        _businessService =
            businessService ?? BusinessService(client: client ?? Supabase.instance.client);

  factory MembershipService() => instance;

  final SupabaseClient _client;
  final BusinessService _businessService;

  Future<String?> _getBusinessId() async {
    final profile = await _businessService.getBusinessProfile();
    return profile?['id']?.toString();
  }

  /// Normalizes phone numbers (e.g. '+60 11-2345 6789' -> '01123456789')
  static String normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('60')) {
      digits = '0${digits.substring(2)}';
    }
    return digits;
  }

  /// Fetch loyalty members from database for current business
  Future<List<CustomerMember>> getLoyaltyMembers([String? explicitBusinessId]) async {
    try {
      final businessId = explicitBusinessId ?? await _getBusinessId();
      if (businessId == null || businessId.isEmpty) return [];

      final rows = await _client
          .from('customer_loyalty_cards')
          .select()
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(50);
      return (rows as List)
          .map((r) => CustomerMember.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
    } catch (e) {
      if (kDebugMode) {
        print('[MembershipService] getLoyaltyMembers error: $e');
      }
      return [];
    }
  }

  /// For backwards compatibility: returns empty list
  List<CustomerMember> getAllPresetMembers() => const [];

  /// Find member by phone, Universal Ngam QR (`NGAM-USER:<uuid>`), `NGM-` code, or member name
  Future<CustomerMember?> findMember(String input) async {
    final cleanInput = input.trim();
    if (cleanInput.isEmpty) return null;

    final upper = cleanInput.toUpperCase();
    final normPhone = normalizePhone(cleanInput);
    final isUniversalQrOrCode = upper.startsWith('NGAM-USER:') ||
        upper.startsWith('NGAM:USER:') ||
        upper.startsWith('NGAM-MEM:') ||
        upper.startsWith('NGM-');

    try {
      final businessId = await _getBusinessId();
      if (businessId == null || businessId.isEmpty) return null;

      // 1. Universal QR / NGM code -> resolve or auto-enroll via server RPC
      if (isUniversalQrOrCode) {
        try {
          final rpcRes = await _client.rpc(
            'merchant_resolve_or_enroll_member',
            params: {
              'p_business_id': businessId,
              'p_identifier': cleanInput,
            },
          );
          if (rpcRes is Map) {
            return CustomerMember.fromJson(Map<String, dynamic>.from(rpcRes));
          }
        } catch (e) {
          if (kDebugMode) {
            print('[MembershipService] RPC resolve fallback: $e');
          }
        }
      }

      // 2. Direct table lookup by phone, member_code, or name
      final filters = <String>[
        if (normPhone.isNotEmpty) 'customer_phone.eq.$normPhone',
        'customer_phone.eq.$cleanInput',
        'member_code.ilike.$cleanInput',
        'customer_name.ilike.%$cleanInput%',
      ];

      final res = await _client
          .from('customer_loyalty_cards')
          .select()
          .eq('business_id', businessId)
          .or(filters.join(','))
          .limit(1)
          .maybeSingle();

      if (res != null) {
        return CustomerMember.fromJson(Map<String, dynamic>.from(res));
      }
    } catch (e) {
      if (kDebugMode) {
        print('[MembershipService] findMember error: $e');
      }
    }

    return null;
  }

  /// Registers a walk-in customer on the spot at POS counter
  Future<CustomerMember> registerWalkInMember({
    required String name,
    required String phone,
  }) async {
    final normPhone = normalizePhone(phone);
    final cleanName = name.trim();

    final businessId = await _getBusinessId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai.');
    }

    try {
      final rpcRes = await _client.rpc(
        'merchant_resolve_or_enroll_member',
        params: {
          'p_business_id': businessId,
          'p_identifier': normPhone.isNotEmpty ? normPhone : phone.trim(),
          if (cleanName.isNotEmpty) 'p_customer_name': cleanName,
        },
      );
      if (rpcRes is Map) {
        return CustomerMember.fromJson(Map<String, dynamic>.from(rpcRes));
      }
    } catch (_) {}

    final inserted = await _client.from('customer_loyalty_cards').insert({
      'business_id': businessId,
      'customer_name': cleanName.isNotEmpty ? cleanName : 'Pelanggan Baru',
      'customer_phone': normPhone.isNotEmpty ? normPhone : phone,
      'current_stamps': 0,
      'total_stamps_required': 5,
    }).select().single();

    return CustomerMember.fromJson(Map<String, dynamic>.from(inserted));
  }

  /// Records POS visit & spend automatically honoring the merchant's loyalty mode
  /// (`stamps` -> +1 stamp if min spend met, `points` -> +RM*points_per_rm, `member_only` -> visit + VIP tier)
  Future<void> recordVisit({
    required String phone,
    required double amountSpent,
    String? memberId,
  }) async {
    final businessId = await _getBusinessId();
    if (businessId == null || businessId.isEmpty) return;

    final cleanId = (memberId ?? '').trim();
    final norm = normalizePhone(phone);
    final identifier = cleanId.isNotEmpty ? cleanId : norm;
    if (identifier.isEmpty) return;

    try {
      await _client.rpc(
        'merchant_record_member_visit',
        params: {
          'p_business_id': businessId,
          'p_identifier': identifier,
          'p_spend_rm': amountSpent,
        },
      );
    } catch (e) {
      if (kDebugMode) {
        print('[MembershipService] recordVisit error: $e');
      }
    }
  }
}
