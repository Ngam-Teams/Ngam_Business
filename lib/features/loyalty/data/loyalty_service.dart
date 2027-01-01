import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../settings/data/business_service.dart';
import '../models/loyalty_model.dart';

class LoyaltyService {
  final SupabaseClient _client;
  final BusinessService _businessService;

  static LoyaltyProgramModel? _localProgram;
  static final List<CustomerLoyaltyCardModel> _localCards = [];

  /// Reset in-memory cached program and loyalty cards (e.g. on sign out)
  static void reset() {
    _localProgram = null;
    _localCards.clear();
  }

  LoyaltyService({SupabaseClient? client, BusinessService? businessService})
      : _client = client ?? Supabase.instance.client,
        _businessService =
            businessService ?? BusinessService(client: client ?? Supabase.instance.client);

  Future<String?> _getShopId() async {
    final profile = await _businessService.getBusinessProfile();
    return profile?['id']?.toString();
  }

  /// Fetches the active loyalty program for this business
  Future<LoyaltyProgramModel> fetchProgram() async {
    final businessId = await _getShopId() ?? 'local_shop';

    try {
      if (businessId != 'local_shop') {
        final res = await _client
            .from('loyalty_programs')
            .select()
            .eq('business_id', businessId)
            .order('created_at', ascending: true)
            .limit(1)
            .maybeSingle();

        if (res != null) {
          _localProgram = LoyaltyProgramModel.fromJson(res);
          return _localProgram!;
        }
      }
    } catch (_) {}

    if (_localProgram != null && _localProgram!.businessId == businessId) {
      return _localProgram!;
    }

    _localProgram = LoyaltyProgramModel(
      id: '',
      businessId: businessId,
      title: 'Kad Cop Kesetiaan Ngam',
      totalStamps: 5,
      rewardTitle: 'Ganjaran Percuma',
      minSpendPerStamp: 10.0,
      createdAt: DateTime.now(),
    );
    return _localProgram!;
  }

  /// Updates or saves the loyalty program settings
  Future<void> saveProgram(LoyaltyProgramModel program) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      _localProgram = program;
      return;
    }

    final payload = <String, dynamic>{
      'business_id': businessId,
      'title': program.title,
      'total_stamps': program.totalStamps,
      'stamps_required': program.totalStamps,
      'reward_title': program.rewardTitle,
      'reward_description': program.rewardTitle,
      'min_spend_per_stamp': program.minSpendPerStamp,
      'is_active': program.isActive,
    };

    try {
      if (program.id.isNotEmpty && program.id != 'prog_default') {
        final updated = await _client
            .from('loyalty_programs')
            .update(payload)
            .eq('id', program.id)
            .eq('business_id', businessId)
            .select()
            .maybeSingle();
        if (updated != null) {
          _localProgram = LoyaltyProgramModel.fromJson(updated);
          return;
        }
      }

      final inserted = await _client
          .from('loyalty_programs')
          .insert(payload)
          .select()
          .single();
      _localProgram = LoyaltyProgramModel.fromJson(inserted);
    } catch (_) {
      _localProgram = program;
    }
  }

  /// Fetches real customer loyalty cards from database
  Future<List<CustomerLoyaltyCardModel>> fetchCustomerCards() async {
    try {
      final businessId = await _getShopId();
      if (businessId == null || businessId.isEmpty) return [];

      final res = await _client
          .from('customer_loyalty_cards')
          .select()
          .eq('business_id', businessId)
          .order('last_stamped_at', ascending: false)
          .limit(200);

      final loaded = (res as List)
          .map((j) => CustomerLoyaltyCardModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();
      _localCards
        ..clear()
        ..addAll(loaded);
      return loaded;
    } catch (_) {
      return List.from(_localCards);
    }
  }

  /// Resolves an existing member or auto-enrolls from Universal QR / phone / NGM code
  Future<CustomerLoyaltyCardModel> resolveOrEnrollMember({
    required String identifier,
    String? customerName,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final res = await _client.rpc(
      'merchant_resolve_or_enroll_member',
      params: {
        'p_business_id': businessId,
        'p_identifier': identifier.trim(),
        if (customerName != null && customerName.trim().isNotEmpty)
          'p_customer_name': customerName.trim(),
      },
    );

    if (res is Map) {
      return CustomerLoyaltyCardModel.fromJson(Map<String, dynamic>.from(res));
    }
    throw Exception('Pelanggan tidak dijumpai');
  }

  /// Chops stamp(s) for a customer by phone number, Universal QR (`NGAM-USER:...`), or member code (`NGM-...`)
  Future<CustomerLoyaltyCardModel> chopStamp({
    required String customerPhone,
    String? customerName,
    int stampsToAdd = 1,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final cleanIdentifier = customerPhone.trim();
    if (cleanIdentifier.isEmpty) {
      throw Exception('Sila masukkan nombor telefon atau imbas QR pelanggan');
    }

    final resolved = await resolveOrEnrollMember(
      identifier: cleanIdentifier,
      customerName: customerName,
    );

    final nextStamps = resolved.currentStamps + stampsToAdd;
    final nextVisits = resolved.totalVisits + 1;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updatedRow = await _client
        .from('customer_loyalty_cards')
        .update({
          'current_stamps': nextStamps,
          'total_visits': nextVisits,
          'last_stamped_at': nowIso,
        })
        .eq('id', resolved.id)
        .eq('business_id', businessId)
        .select()
        .single();

    final updated = CustomerLoyaltyCardModel.fromJson(
      Map<String, dynamic>.from(updatedRow),
    );
    _upsertLocalCard(updated);
    return updated;
  }

  /// Redeems the stamp reward once customer has collected required stamps
  Future<CustomerLoyaltyCardModel> redeemReward(String cardId) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final idx = _localCards.indexWhere((c) => c.id == cardId);
    if (idx == -1) throw Exception('Kad cop tidak ditemui');

    final old = _localCards[idx];
    if (old.currentStamps < old.totalStampsRequired) {
      throw Exception('Cop belum cukup untuk tebus ganjaran');
    }

    final updatedRow = await _client
        .from('customer_loyalty_cards')
        .update({
          'current_stamps': old.currentStamps - old.totalStampsRequired,
          'total_rewards_redeemed': old.totalRewardsRedeemed + 1,
          'last_stamped_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', cardId)
        .eq('business_id', businessId)
        .select()
        .single();

    final updated = CustomerLoyaltyCardModel.fromJson(
      Map<String, dynamic>.from(updatedRow),
    );
    _upsertLocalCard(updated);
    return updated;
  }

  /// Awards store points via RM spend (using merchant points_per_rm) OR direct points
  Future<({CustomerLoyaltyCardModel card, int pointsAwarded})> awardPoints({
    required String identifier,
    int? points,
    double spendRm = 0.0,
    String? customerName,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final res = await _client.rpc(
      'merchant_award_loyalty_points',
      params: {
        'p_business_id': businessId,
        'p_identifier': identifier.trim(),
        if (points != null && points > 0) 'p_points': points,
        'p_spend_rm': spendRm,
        if (customerName != null && customerName.trim().isNotEmpty)
          'p_customer_name': customerName.trim(),
      },
    );

    if (res is Map && res['card'] is Map) {
      final card = CustomerLoyaltyCardModel.fromJson(
        Map<String, dynamic>.from(res['card'] as Map),
      );
      final awarded = (res['points_awarded'] as num?)?.toInt() ?? (points ?? 0);
      _upsertLocalCard(card);
      return (card: card, pointsAwarded: awarded);
    }

    throw Exception('Gagal memberi mata ganjaran');
  }

  /// Redeems store points atomically from a customer card
  Future<CustomerLoyaltyCardModel> redeemPoints({
    required String cardId,
    required int points,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final res = await _client.rpc(
      'merchant_redeem_loyalty_points',
      params: {
        'p_business_id': businessId,
        'p_card_id': cardId,
        'p_points': points,
      },
    );

    if (res is Map) {
      final updated = CustomerLoyaltyCardModel.fromJson(Map<String, dynamic>.from(res));
      _upsertLocalCard(updated);
      return updated;
    }

    throw Exception('Gagal menebus mata ganjaran');
  }

  /// Records a Member Club visit (and optional spend for auto-VIP tier upgrade)
  Future<CustomerLoyaltyCardModel> recordMemberVisit({
    required String identifier,
    double spendRm = 0.0,
    String? customerName,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final res = await _client.rpc(
      'merchant_record_member_visit',
      params: {
        'p_business_id': businessId,
        'p_identifier': identifier.trim(),
        'p_spend_rm': spendRm,
        if (customerName != null && customerName.trim().isNotEmpty)
          'p_customer_name': customerName.trim(),
      },
    );

    if (res is Map && res['card'] is Map) {
      final card = CustomerLoyaltyCardModel.fromJson(
        Map<String, dynamic>.from(res['card'] as Map),
      );
      _upsertLocalCard(card);
      return card;
    }

    throw Exception('Gagal merekod lawatan ahli');
  }

  /// Manually updates a member's tier ('Member' | 'Silver VIP' | 'Gold VIP')
  Future<CustomerLoyaltyCardModel> updateMemberTier({
    required String cardId,
    required String tier,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Profil perniagaan tidak dijumpai');
    }

    final res = await _client.rpc(
      'merchant_update_member_tier',
      params: {
        'p_business_id': businessId,
        'p_card_id': cardId,
        'p_tier': tier,
      },
    );

    if (res is Map) {
      final updated = CustomerLoyaltyCardModel.fromJson(Map<String, dynamic>.from(res));
      _upsertLocalCard(updated);
      return updated;
    }

    throw Exception('Gagal mengemas kini tahap ahli');
  }

  void _upsertLocalCard(CustomerLoyaltyCardModel card) {
    final idx = _localCards.indexWhere((c) => c.id == card.id);
    if (idx != -1) {
      _localCards[idx] = card;
    } else {
      _localCards.insert(0, card);
    }
  }
}
