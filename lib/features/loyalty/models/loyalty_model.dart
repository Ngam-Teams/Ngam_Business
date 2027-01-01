// =============================================================================
// LoyaltyModel — Digital Loyalty Stamp, Points & Member Club Models
// =============================================================================

class LoyaltyProgramModel {
  final String id;
  final String businessId;
  final String title; // e.g. "Kad Cop Gunting Rambut VIP"
  final int totalStamps; // e.g. 5, 8, 10
  final String rewardTitle; // e.g. "Percuma 1x Haircut & Cuci"
  final double minSpendPerStamp; // e.g. RM 20.00
  final bool isActive;
  final DateTime createdAt;

  const LoyaltyProgramModel({
    required this.id,
    required this.businessId,
    required this.title,
    this.totalStamps = 5,
    required this.rewardTitle,
    this.minSpendPerStamp = 0.0,
    this.isActive = true,
    required this.createdAt,
  });

  factory LoyaltyProgramModel.fromJson(Map<String, dynamic> json) {
    return LoyaltyProgramModel(
      id: json['id']?.toString() ?? '',
      businessId: json['business_id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Kad Cop Kesetiaan',
      totalStamps: (json['total_stamps'] as num?)?.toInt() ??
          (json['stamps_required'] as num?)?.toInt() ??
          5,
      rewardTitle: (json['reward_title']?.toString().trim().isNotEmpty == true)
          ? json['reward_title'].toString()
          : (json['reward_description']?.toString() ?? 'Ganjaran Percuma'),
      minSpendPerStamp: (json['min_spend_per_stamp'] as num?)?.toDouble() ?? 0.0,
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'business_id': businessId,
    'title': title,
    'total_stamps': totalStamps,
    'stamps_required': totalStamps,
    'reward_title': rewardTitle,
    'reward_description': rewardTitle,
    'min_spend_per_stamp': minSpendPerStamp,
    'is_active': isActive,
    'created_at': createdAt.toIso8601String(),
  };

  LoyaltyProgramModel copyWith({
    String? title,
    int? totalStamps,
    String? rewardTitle,
    double? minSpendPerStamp,
    bool? isActive,
  }) {
    return LoyaltyProgramModel(
      id: id,
      businessId: businessId,
      title: title ?? this.title,
      totalStamps: totalStamps ?? this.totalStamps,
      rewardTitle: rewardTitle ?? this.rewardTitle,
      minSpendPerStamp: minSpendPerStamp ?? this.minSpendPerStamp,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
    );
  }
}

class CustomerLoyaltyCardModel {
  final String id;
  final String? programId;
  final String businessId;
  final String? userId;
  final String customerName;
  final String customerPhone;
  final int currentStamps;
  final int totalStampsRequired;
  final int totalRewardsRedeemed;
  final int pointsBalance;
  final int lifetimePoints;
  final String tier; // 'Member' | 'Silver VIP' | 'Gold VIP'
  final int totalVisits;
  final double totalSpent;
  final String memberCode;
  final DateTime lastStampedAt;
  final DateTime createdAt;

  const CustomerLoyaltyCardModel({
    required this.id,
    this.programId,
    required this.businessId,
    this.userId,
    required this.customerName,
    required this.customerPhone,
    this.currentStamps = 0,
    this.totalStampsRequired = 5,
    this.totalRewardsRedeemed = 0,
    this.pointsBalance = 0,
    this.lifetimePoints = 0,
    this.tier = 'Member',
    this.totalVisits = 0,
    this.totalSpent = 0.0,
    this.memberCode = '',
    required this.lastStampedAt,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? lastStampedAt;

  bool get isRewardReady => currentStamps >= totalStampsRequired;

  bool get isVip => tier.toLowerCase().contains('vip');

  int get stampsRemaining =>
      (totalStampsRequired - currentStamps).clamp(0, totalStampsRequired);

  String get displayCode {
    if (memberCode.trim().isNotEmpty) return memberCode.trim();
    final raw = (userId?.isNotEmpty == true ? userId! : id).replaceAll('-', '').toUpperCase();
    if (raw.length >= 6) return 'NGM-${raw.substring(0, 6)}';
    return 'NGM-MEMBER';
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

  factory CustomerLoyaltyCardModel.fromJson(Map<String, dynamic> json) {
    final last = json['last_stamped_at'] != null
        ? (DateTime.tryParse(json['last_stamped_at'].toString()) ?? DateTime.now())
        : DateTime.now();
    final created = json['created_at'] != null
        ? (DateTime.tryParse(json['created_at'].toString()) ?? last)
        : last;

    return CustomerLoyaltyCardModel(
      id: json['id']?.toString() ?? '',
      programId: json['program_id']?.toString(),
      businessId: json['business_id']?.toString() ?? '',
      userId: json['user_id']?.toString(),
      customerName: (json['customer_name']?.toString().trim().isNotEmpty == true)
          ? json['customer_name'].toString().trim()
          : 'Pelanggan Ngam',
      customerPhone: _sanitizePhone(json['customer_phone']),
      currentStamps: (json['current_stamps'] as num?)?.toInt() ?? 0,
      totalStampsRequired: (json['total_stamps_required'] as num?)?.toInt() ?? 5,
      totalRewardsRedeemed: (json['total_rewards_redeemed'] as num?)?.toInt() ?? 0,
      pointsBalance: (json['points_balance'] as num?)?.toInt() ??
          (json['points'] as num?)?.toInt() ??
          0,
      lifetimePoints: (json['lifetime_points'] as num?)?.toInt() ?? 0,
      tier: (json['tier']?.toString().trim().isNotEmpty == true)
          ? json['tier'].toString().trim()
          : 'Member',
      totalVisits: (json['total_visits'] as num?)?.toInt() ??
          (json['visits'] as num?)?.toInt() ??
          0,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ?? 0.0,
      memberCode: json['member_code']?.toString().trim() ?? '',
      lastStampedAt: last,
      createdAt: created,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (programId != null) 'program_id': programId,
    'business_id': businessId,
    if (userId != null) 'user_id': userId,
    'customer_name': customerName,
    'customer_phone': customerPhone,
    'current_stamps': currentStamps,
    'total_stamps_required': totalStampsRequired,
    'total_rewards_redeemed': totalRewardsRedeemed,
    'points_balance': pointsBalance,
    'lifetime_points': lifetimePoints,
    'tier': tier,
    'total_visits': totalVisits,
    'total_spent': totalSpent,
    'member_code': displayCode,
    'last_stamped_at': lastStampedAt.toIso8601String(),
  };

  CustomerLoyaltyCardModel copyWith({
    int? currentStamps,
    int? totalRewardsRedeemed,
    int? pointsBalance,
    int? lifetimePoints,
    String? tier,
    int? totalVisits,
    double? totalSpent,
    DateTime? lastStampedAt,
  }) {
    return CustomerLoyaltyCardModel(
      id: id,
      programId: programId,
      businessId: businessId,
      userId: userId,
      customerName: customerName,
      customerPhone: customerPhone,
      currentStamps: currentStamps ?? this.currentStamps,
      totalStampsRequired: totalStampsRequired,
      totalRewardsRedeemed: totalRewardsRedeemed ?? this.totalRewardsRedeemed,
      pointsBalance: pointsBalance ?? this.pointsBalance,
      lifetimePoints: lifetimePoints ?? this.lifetimePoints,
      tier: tier ?? this.tier,
      totalVisits: totalVisits ?? this.totalVisits,
      totalSpent: totalSpent ?? this.totalSpent,
      memberCode: memberCode,
      lastStampedAt: lastStampedAt ?? this.lastStampedAt,
      createdAt: createdAt,
    );
  }
}
