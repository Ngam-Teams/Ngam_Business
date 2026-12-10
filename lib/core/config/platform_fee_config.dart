/// Hybrid Revenue Model configuration for Ngam Business:
/// - Starter (Free RM0/mo): 3.5% platform commission deducted from merchant payout (customers see RM0 hidden fees).
/// - Pro (Monthly Subscription): 0% platform commission.
/// - Enterprise: 0% platform commission.
class PlatformFeeConfig {
  static const double starterCommissionRate = 0.035; // 3.5%
  static const double proCommissionRate = 0.0; // 0%
  static const double enterpriseCommissionRate = 0.0; // 0%

  static double commissionRateForTier(String? planTier) {
    final t = (planTier ?? 'starter').toLowerCase().trim();
    if (t == 'pro' || t == 'enterprise') return 0.0;
    return starterCommissionRate;
  }

  static double computePayoutFee(double grossAmount, String? planTier) {
    if (grossAmount <= 0) return 0.0;
    final rate = commissionRateForTier(planTier);
    return double.parse((grossAmount * rate).toStringAsFixed(2));
  }

  static String rateLabel(String? planTier) {
    final pct = commissionRateForTier(planTier) * 100;
    return pct == 0 ? '0%' : '${pct.toStringAsFixed(1)}%';
  }
}
