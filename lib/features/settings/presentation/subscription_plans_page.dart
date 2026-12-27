import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_bottom_sheet.dart';

// ============================================================
// SubscriptionPlansPage — Plan Details, Comparison & Upgrading
// ============================================================

enum SubscriptionTier {
  starter,
  pro,
  enterprise,
}

class SubscriptionPlansPage extends StatefulWidget {
  const SubscriptionPlansPage({super.key});

  @override
  State<SubscriptionPlansPage> createState() => _SubscriptionPlansPageState();
}

class _SubscriptionPlansPageState extends State<SubscriptionPlansPage> {
  SubscriptionTier _currentTier = SubscriptionTier.starter;
  bool _isAnnual = false;

  void _confirmPlanChange(SubscriptionTier newTier) {
    if (newTier == _currentTier) {
      showGlassToast(context, 'subscription.already_active'.tr());
      return;
    }

    final isUpgrade = newTier.index > _currentTier.index;
    final planName = _getPlanName(newTier);
    final price = _isAnnual ? _getAnnualMonthlyPrice(newTier) : _getMonthlyPrice(newTier);
    final totalBilled = _isAnnual
        ? 'subscription.per_year'.tr(args: [newTier == SubscriptionTier.pro ? 'RM 468.00' : 'RM 1,236.00'])
        : 'subscription.per_month'.tr(args: [price]);

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        String paymentMethod = 'fpx';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const HugeIcon(icon: HugeIcons.strokeRoundedDiamond, color: Color(0xFF42A5F5), size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isUpgrade
                                    ? 'subscription.upgrade_to'.tr(args: [planName])
                                    : 'subscription.switch_to'.tr(args: [planName]),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _isAnnual
                                    ? 'subscription.billed_annually'.tr(args: [totalBilled])
                                    : 'subscription.billed_monthly'.tr(args: [totalBilled]),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Payment Method selector
                    Text(
                      'subscription.select_payment_method'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildPaymentOption(
                      id: 'fpx',
                      title: 'subscription.pay_fpx_title'.tr(),
                      subtitle: 'subscription.pay_fpx_sub'.tr(),
                      icon: HugeIcons.strokeRoundedBuilding03,
                      selected: paymentMethod == 'fpx',
                      isDark: isDark,
                      onTap: () => setModalState(() => paymentMethod = 'fpx'),
                    ),
                    const SizedBox(height: 8),
                    _buildPaymentOption(
                      id: 'duitnow',
                      title: 'subscription.pay_duitnow_title'.tr(),
                      subtitle: 'subscription.pay_duitnow_sub'.tr(),
                      icon: HugeIcons.strokeRoundedQrCode,
                      selected: paymentMethod == 'duitnow',
                      isDark: isDark,
                      onTap: () => setModalState(() => paymentMethod = 'duitnow'),
                    ),
                    const SizedBox(height: 8),
                    _buildPaymentOption(
                      id: 'card',
                      title: 'subscription.pay_card_title'.tr(),
                      subtitle: 'subscription.pay_card_sub'.tr(),
                      icon: HugeIcons.strokeRoundedCreditCard,
                      selected: paymentMethod == 'card',
                      isDark: isDark,
                      onTap: () => setModalState(() => paymentMethod = 'card'),
                    ),
                    const SizedBox(height: 24),

                    // Confirm Action Button
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          setState(() {
                            _currentTier = newTier;
                          });
                          Navigator.pop(ctx);
                          showGlassToast(
                            context,
                            isUpgrade
                                ? 'subscription.subscribed_success'.tr(args: [planName])
                                : 'subscription.switched_success'.tr(args: [planName]),
                            customColor: const Color(0xFF44CF6C),
                          );
                        },
                        child: Text(
                          isUpgrade
                              ? 'subscription.confirm_upgrade_btn'.tr()
                              : 'subscription.confirm_switch_btn'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        'subscription.cancel_anytime_note'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPaymentOption({
    required String id,
    required String title,
    required String subtitle,
    required List<List<dynamic>> icon,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF42A5F5).withValues(alpha: 0.12)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                  ),
                ],
              ),
            ),
            HugeIcon(
              icon: selected ? HugeIcons.strokeRoundedRadioButton : HugeIcons.strokeRoundedCircle,
              color: selected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.textMuted(isDark),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  String _getPlanName(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.starter:
        return 'subscription.plan_starter_name'.tr();
      case SubscriptionTier.pro:
        return 'subscription.plan_pro'.tr();
      case SubscriptionTier.enterprise:
        return 'subscription.plan_enterprise_name'.tr();
    }
  }

  String _getMonthlyPrice(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.starter:
        return 'RM 0';
      case SubscriptionTier.pro:
        return 'RM 49';
      case SubscriptionTier.enterprise:
        return 'RM 129';
    }
  }

  String _getAnnualMonthlyPrice(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.starter:
        return 'RM 0';
      case SubscriptionTier.pro:
        return 'RM 39';
      case SubscriptionTier.enterprise:
        return 'RM 103';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'subscription.page_title'.tr(),
      subtitle: 'subscription.page_subtitle'.tr(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 68, 20, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Current Plan Overview Hero Card
            _buildCurrentPlanHero(isDark),
            const SizedBox(height: 28),

            // Billing Cycle Toggle (Monthly vs Annual)
            Center(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.045),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => setState(() => _isAnnual = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: !_isAnnual ? const Color(0xFF42A5F5) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'subscription.billing_monthly'.tr(),
                          style: TextStyle(
                            color: !_isAnnual ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _isAnnual = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: _isAnnual ? const Color(0xFF42A5F5) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'subscription.billing_annual'.tr(),
                              style: TextStyle(
                                color: _isAnnual ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF44CF6C),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'subscription.save_20'.tr(),
                                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 9),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // 3 Subscription Cards
            _buildPlanCard(
              isDark: isDark,
              tier: SubscriptionTier.starter,
              badge: 'subscription.badge_free_forever'.tr(),
              badgeColor: NgamSurfaceTokens.textSecondary(isDark),
              price: 'RM 0',
              billingNote: 'subscription.starter_billing_note'.tr(),
              tagline: 'subscription.starter_tagline'.tr(),
              features: [
                'subscription.f_starter_hybrid_fee'.tr(),
                'subscription.f_starter_1'.tr(),
                'subscription.f_starter_2'.tr(),
                'subscription.f_starter_3'.tr(),
                'subscription.f_starter_4'.tr(),
                'subscription.f_starter_5'.tr(),
                'subscription.f_starter_6'.tr(),
              ],
              lockedFeatures: [
                'subscription.f_lock_1'.tr(),
                'subscription.f_lock_2'.tr(),
                'subscription.f_lock_3'.tr(),
                'subscription.f_lock_4'.tr(),
              ],
            ),
            const SizedBox(height: 18),

            _buildPlanCard(
              isDark: isDark,
              tier: SubscriptionTier.pro,
              badge: 'subscription.badge_popular'.tr(),
              badgeColor: const Color(0xFF42A5F5),
              price: _isAnnual ? 'RM 39' : 'RM 49',
              billingNote: _isAnnual
                  ? 'subscription.pro_billing_annual'.tr()
                  : 'subscription.pro_billing_monthly'.tr(),
              tagline: 'subscription.pro_tagline'.tr(),
              isHighlighted: true,
              features: [
                'subscription.f_pro_hybrid_fee'.tr(),
                'subscription.f_pro_1'.tr(),
                'subscription.f_pro_2'.tr(),
                'subscription.f_pro_3'.tr(),
                'subscription.f_pro_4'.tr(),
                'subscription.f_pro_5'.tr(),
                'subscription.f_pro_6'.tr(),
                'subscription.f_pro_7'.tr(),
                'subscription.f_pro_8'.tr(),
              ],
              lockedFeatures: [
                'subscription.f_lock_4'.tr(),
                'subscription.f_lock_pro_2'.tr(),
              ],
            ),
            const SizedBox(height: 18),

            _buildPlanCard(
              isDark: isDark,
              tier: SubscriptionTier.enterprise,
              badge: 'subscription.badge_enterprise'.tr(),
              badgeColor: const Color(0xFFAB47BC),
              price: _isAnnual ? 'RM 103' : 'RM 129',
              billingNote: _isAnnual
                  ? 'subscription.ent_billing_annual'.tr()
                  : 'subscription.ent_billing_monthly'.tr(),
              tagline: 'subscription.ent_tagline'.tr(),
              features: [
                'subscription.f_ent_1'.tr(),
                'subscription.f_ent_2'.tr(),
                'subscription.f_ent_3'.tr(),
                'subscription.f_ent_4'.tr(),
                'subscription.f_ent_5'.tr(),
                'subscription.f_ent_6'.tr(),
                'subscription.f_ent_7'.tr(),
              ],
              lockedFeatures: [],
            ),
            const SizedBox(height: 32),

            // FAQ Accordion Section
            Text(
              'subscription.faq_title'.tr(),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _buildFaqTile(
              isDark: isDark,
              question: 'subscription.faq_q1'.tr(),
              answer: 'subscription.faq_a1'.tr(),
            ),
            const SizedBox(height: 10),
            _buildFaqTile(
              isDark: isDark,
              question: 'subscription.faq_q2'.tr(),
              answer: 'subscription.faq_a2'.tr(),
            ),
            const SizedBox(height: 10),
            _buildFaqTile(
              isDark: isDark,
              question: 'subscription.faq_q3'.tr(),
              answer: 'subscription.faq_a3'.tr(),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentPlanHero(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.18 : 0.12),
            NgamSurfaceTokens.cardBg(isDark),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.4 : 0.3),
          width: 1.2,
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
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const HugeIcon(icon: HugeIcons.strokeRoundedDiamond, color: Color(0xFF42A5F5), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _getPlanName(_currentTier),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF44CF6C),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'subscription.status_active'.tr(),
                            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 10),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _currentTier == SubscriptionTier.starter
                          ? 'subscription.hero_free_desc'.tr()
                          : 'subscription.hero_paid_desc'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Divider(height: 28, color: NgamSurfaceTokens.divider(isDark)),

          // Quota & Resource Usage
          Text(
            'subscription.quota_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          _buildUsageBar(
            'subscription.quota_menu'.tr(),
            15,
            _currentTier == SubscriptionTier.starter ? 50 : 999,
            'subscription.quota_items_fmt'.tr(args: ['15', '50']),
            isDark,
          ),
          const SizedBox(height: 8),
          _buildUsageBar(
            'subscription.quota_staff'.tr(),
            2,
            _currentTier == SubscriptionTier.starter ? 2 : 999,
            'subscription.quota_accounts_fmt'.tr(args: ['2', '2']),
            isDark,
          ),
          const SizedBox(height: 8),
          _buildUsageBar(
            'subscription.quota_orders'.tr(),
            480,
            _currentTier == SubscriptionTier.starter ? 1000 : 9999,
            'subscription.quota_orders_fmt'.tr(args: ['480', '1,000']),
            isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildUsageBar(String label, int used, int limit, String display, bool isDark) {
    final double fraction = limit >= 999 ? 0.2 : (used / limit).clamp(0.0, 1.0);
    final isFull = fraction >= 1.0 && limit < 999;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
            Text(
              limit >= 999 ? 'subscription.quota_unlimited'.tr(args: ['$used']) : display,
              style: TextStyle(
                color: isFull ? const Color(0xFFEF4444) : NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 5,
            backgroundColor: NgamSurfaceTokens.divider(isDark),
            valueColor: AlwaysStoppedAnimation<Color>(isFull ? const Color(0xFFEF4444) : const Color(0xFF42A5F5)),
          ),
        ),
      ],
    );
  }

  Widget _buildPlanCard({
    required bool isDark,
    required SubscriptionTier tier,
    required String badge,
    required Color badgeColor,
    required String price,
    required String billingNote,
    required String tagline,
    required List<String> features,
    required List<String> lockedFeatures,
    bool isHighlighted = false,
  }) {
    final isCurrent = _currentTier == tier;
    final checkGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);

    return Container(
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isHighlighted
              ? const Color(0xFF42A5F5)
              : (isCurrent ? checkGreen.withValues(alpha: 0.6) : NgamSurfaceTokens.border(isDark)),
          width: isHighlighted ? 1.8 : 1.0,
        ),
        boxShadow: isHighlighted
            ? [
                BoxShadow(
                  color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.15 : 0.14),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ]
            : (isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.045),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                  ),
                ),
              ),
              if (isCurrent) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF44CF6C),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const HugeIcon(icon: HugeIcons.strokeRoundedTick01, size: 12, color: Colors.black),
                      const SizedBox(width: 4),
                      Text(
                        'subscription.badge_current'.tr(),
                        style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),

          // Price row
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 6,
            runSpacing: 2,
            children: [
              Text(
                price,
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  billingNote,
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tagline,
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
          ),
          Divider(height: 28, color: NgamSurfaceTokens.divider(isDark)),

          // Included features
          ...features.map((feat) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: checkGreen, size: 16),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        feat,
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                    ),
                  ],
                ),
              )),

          // Locked features
          ...lockedFeatures.map((feat) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedRemoveCircle,
                      color: NgamSurfaceTokens.textMuted(isDark).withValues(alpha: 0.65),
                      size: 16,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        feat,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 13,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                  ],
                ),
              )),

          const SizedBox(height: 16),

          // Action Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isCurrent
                    ? NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.08, lightAlpha: 0.06)
                    : (isHighlighted ? const Color(0xFF42A5F5) : NgamSurfaceTokens.subCardBg(isDark)),
                disabledBackgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.08, lightAlpha: 0.06),
                disabledForegroundColor: NgamSurfaceTokens.textMuted(isDark),
                foregroundColor: isCurrent
                    ? NgamSurfaceTokens.textMuted(isDark)
                    : (isHighlighted ? Colors.white : NgamSurfaceTokens.textPrimary(isDark)),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: isCurrent
                      ? BorderSide.none
                      : BorderSide(
                          color: isHighlighted ? Colors.transparent : NgamSurfaceTokens.borderStrong(isDark),
                        ),
                ),
              ),
              onPressed: isCurrent ? null : () => _confirmPlanChange(tier),
              child: Text(
                isCurrent
                    ? 'subscription.btn_current_active'.tr()
                    : (tier.index > _currentTier.index
                        ? 'subscription.upgrade_to'.tr(args: [_getPlanName(tier)])
                        : 'subscription.switch_to'.tr(args: [_getPlanName(tier)])),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFaqTile({
    required bool isDark,
    required String question,
    required String answer,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            childrenPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            iconColor: const Color(0xFF42A5F5),
            collapsedIconColor: NgamSurfaceTokens.iconMuted(isDark),
            title: Text(
              question,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  answer,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
