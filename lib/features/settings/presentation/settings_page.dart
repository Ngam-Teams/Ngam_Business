import 'package:easy_localization/easy_localization.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../../widgets/glass_toast.dart';
import '../../auth/data/auth_service.dart';
import '../../home/presentation/widgets/store_readiness_card.dart';
import '../data/business_service.dart';
import '../models/store_readiness.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/web_image_recovery.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../../widgets/password_setup_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _client = Supabase.instance.client;
  final _businessService = BusinessService();
  bool _signingOut = false;
  bool _loadingBusiness = true;
  Map<String, dynamic>? _businessProfile;
  StoreReadinessReport? _readinessReport;

  String get _userEmail =>
      _client.auth.currentUser?.email ?? 'Unknown';

  String get _userId =>
      _client.auth.currentUser?.id.substring(0, 8) ?? '—';

  @override
  void initState() {
    super.initState();
    _businessProfile = BusinessService.cachedProfile;
    _loadingBusiness = _businessProfile == null;
    if (_businessProfile != null && _businessProfile!['is_published'] != true) {
      _readinessReport =
          BusinessService.evaluateStoreReadinessSync(_businessProfile!);
    }
    BusinessService.profileNotifier.addListener(_onProfileUpdated);
    _loadBusiness();
  }

  void _onProfileUpdated() {
    if (mounted) {
      final updated = BusinessService.profileNotifier.value;
      setState(() {
        _businessProfile = updated;
        if (_businessProfile != null) {
          _loadingBusiness = false;
        }
      });
      if (updated != null && updated['is_published'] != true) {
        _refreshReadiness(updated);
      } else if (updated != null && updated['is_published'] == true) {
        setState(() => _readinessReport = null);
      }
    }
  }

  Future<void> _refreshReadiness(Map<String, dynamic> profile) async {
    try {
      final report = await _businessService.evaluateStoreReadiness(profile);
      if (mounted) {
        setState(() => _readinessReport = report);
      }
    } catch (_) {}
  }

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileUpdated);
    super.dispose();
  }

  Future<void> _loadBusiness() async {
    final profile = await _businessService.getBusinessProfile(forceRefresh: true);
    if (mounted) {
      setState(() {
        _businessProfile = profile;
        _loadingBusiness = false;
      });
      if (profile != null && profile['is_published'] != true) {
        await _refreshReadiness(profile);
      } else {
        setState(() => _readinessReport = null);
      }
    }
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28.0),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1C1C1E).withValues(alpha: 0.94)
                          : Colors.white.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(28.0),
                      border: Border.all(
                        color: NgamSurfaceTokens.borderStrong(isDark),
                        width: 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: isDark ? 0.16 : 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.redAccent.withValues(alpha: 0.32),
                                ),
                              ),
                              child: const HugeIcon(
                                icon: HugeIcons.strokeRoundedLogout02,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'settings.sign_out'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'settings.sign_out_confirm'.tr(),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                                  side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                child: Text(
                                  'common.cancel'.tr(),
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.redAccent.withValues(alpha: 0.9),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: Text(
                                  'settings.sign_out'.tr(),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    if (confirm != true) return;

    setState(() => _signingOut = true);
    try {
      await AuthService().signOut();
      if (mounted) {
        showGlassToast(context, 'settings.sign_out_success'.tr());
        context.go('/login');
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Sign out failed: $e', isError: true);
        setState(() => _signingOut = false);
      }
    }
  }

  String _formatIndustry(String? industry) {
    switch (industry?.toLowerCase()) {
      case 'barber':
        return 'settings.ind_barbershop'.tr();
      case 'fnb':
      case 'restaurant':
        return 'settings.ind_restaurant'.tr();
      case 'carwash':
      case 'auto':
        return 'settings.ind_carwash'.tr();
      case 'retail':
        return 'settings.ind_retail'.tr();
      case 'beauty':
      case 'spa':
        return 'settings.ind_spa'.tr();
      case 'clinic':
        return 'settings.ind_clinic'.tr();
      case 'motorcycle':
        return 'settings.ind_motorcycle'.tr();
      case 'services':
      default:
        return 'settings.ind_other'.tr();
    }
  }

  @override
  Widget build(BuildContext context) {
    final businessName = _businessProfile?['business_name'] ?? 'Add Your Business Details';
    final industry = _formatIndustry(_businessProfile?['business_industry']);
    final city = _businessProfile?['business_city'] ?? '';
    final state = _businessProfile?['state'] ?? '';
    final logoUrl = _businessProfile?['business_logo_url'] as String?;
    final coverUrl = _businessProfile?['business_cover_url'] as String?;
    final hasLocation = _businessProfile?['latitude'] != null && _businessProfile?['longitude'] != null;

    final locationText = [city, state].where((s) => s.isNotEmpty).join(', ');

    final profileHeroCard = _buildProfileHeroCard(
      businessName: businessName,
      industry: industry,
      locationText: locationText,
      hasLocation: hasLocation,
      logoUrl: logoUrl,
      coverUrl: coverUrl,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Jangan bandingkan maxWidth > maxHeight kerana papan kekunci mudah alih
        // mengecilkan maxHeight dan menyebabkan susun atur melompat ke mod 2-kolum (unmount TextField).
        final isWide = constraints.maxWidth >= 850;

        if (isWide) {
          final leftWidth = (constraints.maxWidth * 0.32).clamp(280.0, 440.0);

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Fixed Left Column: Profile Hero Card + Account Card
              SizedBox(
                width: leftWidth,
                height: constraints.maxHeight,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 40),
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      profileHeroCard,
                      const SizedBox(height: 16),
                      if (_businessProfile != null) ...[
                        _buildStoreVisibilityPanel(),
                        const SizedBox(height: 20),
                      ],
                      _buildAccountPanel(),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 24),

              // Scrollable Right Column: All other settings
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 120),
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildSecurityPanel(),
                      const SizedBox(height: 24),
                      _buildBusinessManagementPanel(),
                      const SizedBox(height: 24),
                      _buildSubscriptionCard(),
                      const SizedBox(height: 24),
                      _buildAppInfoPanel(),
                      const SizedBox(height: 16),
                      _buildVersionFooter(),
                      const SizedBox(height: 28),
                      _buildSignOutButton(),
                      const SizedBox(height: 12),
                      _buildDeleteAccountButton(),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        // Mobile / Portrait Single-column scrollable
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              profileHeroCard,
              const SizedBox(height: 16),
              if (_businessProfile != null) ...[
                _buildStoreVisibilityPanel(),
                const SizedBox(height: 24),
              ],
              _buildAccountPanel(),
              const SizedBox(height: 24),
              _buildSecurityPanel(),
              const SizedBox(height: 24),
              _buildBusinessManagementPanel(),
              const SizedBox(height: 24),
              _buildSubscriptionCard(),
              const SizedBox(height: 24),
              _buildAppInfoPanel(),
              const SizedBox(height: 16),
              _buildVersionFooter(),
              const SizedBox(height: 28),
              _buildSignOutButton(),
              const SizedBox(height: 12),
              _buildDeleteAccountButton(),
            ],
          ),
        );
      },
    );
  }

  bool _togglingPublish = false;

  Widget _buildStoreVisibilityPanel() {
    final profile = _businessProfile;
    if (profile == null) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bizId = profile['id']?.toString() ?? '';
    final isLive = profile['is_published'] == true;

    if (!isLive) {
      final report =
          _readinessReport ?? BusinessService.evaluateStoreReadinessSync(profile);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: Text(
              'store_readiness.visibility_title'.tr().toUpperCase(),
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
          ),
          StoreReadinessCard(
            profile: profile,
            report: report,
            onRefreshNeeded: _loadBusiness,
            compactDefault: true,
            margin: EdgeInsets.zero,
          ),
        ],
      );
    }

    final statusColor = NgamSurfaceTokens.readableAccent(
      isLive ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
      isDark,
    );

    return _buildPanel(
      title: 'store_readiness.visibility_title'.tr(),
      icon: HugeIcons.strokeRoundedGlobe02,
      isTileList: false,
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLive
                      ? 'store_readiness.live_badge'.tr()
                      : 'store_readiness.draft_badge'.tr(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isLive
                      ? 'store_readiness.visibility_live_desc'.tr()
                      : 'store_readiness.visibility_draft_desc'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: (_togglingPublish || bizId.isEmpty)
                ? null
                : () async {
                    setState(() => _togglingPublish = true);
                    try {
                      if (!isLive) {
                        final report =
                            await _businessService.evaluateStoreReadiness(profile);
                        if (!report.isReadyToPublish) {
                          if (mounted) {
                            showGlassToast(
                              context,
                              'store_readiness.locked_hint'.tr(),
                              isError: true,
                            );
                          }
                          return;
                        }
                      }
                      await _businessService.setBusinessPublished(bizId, !isLive);
                      if (mounted) {
                        showGlassToast(
                          context,
                          !isLive
                              ? 'store_readiness.launch_success'.tr()
                              : 'store_readiness.unpublish_success'.tr(),
                        );
                      }
                    } catch (_) {
                      if (mounted) {
                        showGlassToast(
                          context,
                          'store_readiness.publish_error'.tr(),
                          isError: true,
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _togglingPublish = false);
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: isLive
                  ? NgamSurfaceTokens.darkSubCard
                  : const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _togglingPublish
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    isLive
                        ? 'store_readiness.unpublish_btn'.tr()
                        : 'store_readiness.publish_btn'.tr(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountPanel() {
    final isOwner = _businessProfile?['owner_user_id'] == Supabase.instance.client.auth.currentUser?.id;
    final roleDisplay = isOwner
        ? 'settings.role_tenant_admin'.tr()
        : (_businessProfile?['_user_role']?.toString().toUpperCase() ?? 'STAFF');

    return _buildPanel(
      title: 'settings.section_account'.tr(),
      icon: HugeIcons.strokeRoundedUser,
      child: Column(
        children: [
          _buildInfoRow(
            label: 'settings.email'.tr(),
            value: _userEmail,
            icon: HugeIcons.strokeRoundedMail01,
          ),
          _buildInfoRow(
            label: 'settings.user_id'.tr(),
            value: '$_userId...',
            icon: HugeIcons.strokeRoundedIdentification,
          ),
          _buildInfoRow(
            label: 'settings.role_label'.tr(),
            value: roleDisplay,
            icon: HugeIcons.strokeRoundedShield01,
            valueColor: const Color(0xFF42A5F5),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityPanel() {
    return _buildPanel(
      title: 'settings.section_security'.tr(),
      icon: HugeIcons.strokeRoundedShield01,
      child: Column(
        children: [
          _buildNavRow(
            label: 'settings.two_factor_auth'.tr(),
            icon: HugeIcons.strokeRoundedShield02,
            onTap: () => context.push('/mfa-setup'),
          ),
          _buildNavRow(
            label: 'settings.audit_logs'.tr(),
            icon: HugeIcons.strokeRoundedTask01,
            onTap: () => context.push('/audit-logs'),
          ),
        ],
      ),
    );
  }

  Widget _buildBusinessManagementPanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final q = _searchQuery.trim().toLowerCase();

    final storeItems = [
      (label: 'settings.business_profile'.tr(), icon: HugeIcons.strokeRoundedNote01, color: const Color(0xFF38BDF8), onTap: () async { await context.push('/business-profile'); _loadBusiness(); }),
      (label: 'settings.business_type'.tr(), icon: HugeIcons.strokeRoundedStore03, color: const Color(0xFF818CF8), onTap: () async { await context.push('/business-type'); _loadBusiness(); }),
      (label: 'settings.products_stock'.tr(), icon: HugeIcons.strokeRoundedPackageDelivered, color: const Color(0xFF34D399), onTap: () => context.push('/product-catalogue')),
      (label: 'settings.services_management'.tr(), icon: HugeIcons.strokeRoundedSparkles, color: const Color(0xFFC084FC), onTap: () => context.push('/services-management')),
      (label: 'settings.operating_hours'.tr(), icon: HugeIcons.strokeRoundedTime02, color: const Color(0xFFFBBF24), onTap: () => context.push('/operating-hours')),
    ];

    final marketingItems = [
      (label: 'settings.feed_studio'.tr(), icon: HugeIcons.strokeRoundedVideo01, color: const Color(0xFFF43F5E), onTap: () => context.push('/feed-studio')),
      (label: 'settings.promotions'.tr(), icon: HugeIcons.strokeRoundedDiscountTag02, color: const Color(0xFFFB923C), onTap: () => context.push('/promotions')),
      (label: 'settings.customer_reviews'.tr(), icon: HugeIcons.strokeRoundedStar, color: const Color(0xFFFACC15), onTap: () => context.push('/customer-reviews')),
      (label: 'settings.customer_insights'.tr(), icon: HugeIcons.strokeRoundedUserGroup, color: const Color(0xFF2DD4BF), onTap: () => context.push('/customers')),
      (label: 'settings.inbox'.tr(), icon: HugeIcons.strokeRoundedChatting01, color: const Color(0xFF60A5FA), onTap: () => context.push('/merchant-inbox')),
      (label: 'settings.qr_generator'.tr(), icon: HugeIcons.strokeRoundedQrCode, color: const Color(0xFFA78BFA), onTap: () => context.push('/qr-generator')),
    ];

    final opsItems = [
      (label: 'dashboard.action_bookings'.tr(), icon: HugeIcons.strokeRoundedCalendar03, color: const Color(0xFF38BDF8), onTap: () => context.push('/appointments')),
      (label: 'settings.kds_board'.tr(), icon: HugeIcons.strokeRoundedTv01, color: const Color(0xFFF97316), onTap: () => context.push('/kds')),
      (label: 'settings.payouts'.tr(), icon: HugeIcons.strokeRoundedMoneySend02, color: const Color(0xFF10B981), onTap: () => context.push('/payouts')),
      (label: 'settings.cash_drawer'.tr(), icon: HugeIcons.strokeRoundedMoney01, color: const Color(0xFF22C55E), onTap: () => context.push('/cash-drawer')),
      (label: 'settings.receipts'.tr(), icon: HugeIcons.strokeRoundedPrinter, color: const Color(0xFF94A3B8), onTap: () => context.push('/receipt-settings')),
      (label: 'settings.staff_management'.tr(), icon: HugeIcons.strokeRoundedUserGroup, color: const Color(0xFF6366F1), onTap: () => context.push('/staff-management')),
      (label: 'dashboard.action_integrations'.tr(), icon: HugeIcons.strokeRoundedPlugSocket, color: const Color(0xFF06B6D4), onTap: () => context.push('/integrations')),
    ];

    List<({String label, dynamic icon, Color color, VoidCallback onTap})> filter(
      List<({String label, dynamic icon, Color color, VoidCallback onTap})> items,
    ) {
      if (q.isEmpty) return items;
      return items.where((it) => it.label.toLowerCase().contains(q)).toList();
    }

    final fStore = filter(storeItems);
    final fMkt = filter(marketingItems);
    final fOps = filter(opsItems);

    Widget buildGridGroup(
      String groupTitle,
      List<({String label, dynamic icon, Color color, VoidCallback onTap})> items,
    ) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              groupTitle,
              style: TextStyle(
                color: isDark ? Colors.white60 : const Color(0xFF64748B),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 600 ? 4 : 3;
              const spacing = 8.0;
              final tileWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: items.map((item) {
                  return SizedBox(
                    width: tileWidth,
                    height: 102.0,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: item.onTap,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.04)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.07)
                                  : Colors.black.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: item.color.withValues(alpha: isDark ? 0.16 : 0.12),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: HugeIcon(icon: item.icon, color: item.color, size: 19),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 28,
                                child: Center(
                                  child: Text(
                                    item.label,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isDark ? Colors.white.withValues(alpha: 0.92) : const Color(0xFF0F172A),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      height: 1.22,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      );
    }

    return _buildPanel(
      title: 'settings.section_business'.tr(),
      icon: HugeIcons.strokeRoundedBuilding03,
      isTileList: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Quick Search Bar
          SizedBox(
            height: 44,
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v),
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontSize: 13,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'settings.search_hint'.tr(),
                hintStyle: TextStyle(
                  color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                  fontSize: 12.5,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                prefixIcon: Center(
                  widthFactor: 1.0,
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedSearch01,
                    color: isDark ? Colors.white54 : const Color(0xFF64748B),
                    size: 17,
                  ),
                ),
                suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        padding: EdgeInsets.zero,
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01,
                          size: 16,
                          color: isDark ? Colors.white54 : const Color(0xFF64748B),
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : const Color(0xFFF1F5F9),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          buildGridGroup('settings.group_store'.tr(), fStore),
          if (fStore.isNotEmpty && fMkt.isNotEmpty) const SizedBox(height: 16),
          buildGridGroup('settings.group_marketing'.tr(), fMkt),
          if ((fStore.isNotEmpty || fMkt.isNotEmpty) && fOps.isNotEmpty) const SizedBox(height: 16),
          buildGridGroup('settings.group_operations'.tr(), fOps),
        ],
      ),
    );
  }

  Widget _buildAppInfoPanel() {
    final currentLangLabel = context.locale.languageCode == 'ms'
        ? 'settings.lang_ms'.tr()
        : 'settings.lang_en'.tr();

    return _buildPanel(
      title: 'settings.section_app'.tr(),
      icon: HugeIcons.strokeRoundedInformationCircle,
      child: Column(
        children: [
          _buildNavRow(
            label: 'settings.help_support'.tr(),
            subtitle: 'settings.help_support_desc'.tr(),
            icon: HugeIcons.strokeRoundedCustomerService,
            onTap: () => context.push('/help-center'),
          ),
          _buildNavRow(
            label: 'settings.report_feedback'.tr(),
            subtitle: 'settings.report_feedback_desc'.tr(),
            icon: HugeIcons.strokeRoundedAlert02,
            onTap: () => context.push('/help-center?tab=report'),
          ),
          Builder(
            builder: (context) {
              final hasPass = hasEmailPasswordIdentity();
              return _buildNavRow(
                label: hasPass
                    ? 'password_setup.change_password_title'.tr()
                    : 'password_setup.set_password_title'.tr(),
                subtitle: hasPass
                    ? 'password_setup.change_password_subtitle'.tr()
                    : 'password_setup.set_password_subtitle'.tr(),
                icon: HugeIcons.strokeRoundedLockPassword,
                onTap: () async {
                  final updated = await showPasswordSetupSheet(context);
                  if (updated && mounted) setState(() {});
                },
              );
            },
          ),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: BusinessThemeController.instance,
            builder: (context, mode, _) {
              final themeLabel = mode == ThemeMode.light
                  ? 'settings.theme_light'.tr()
                  : (mode == ThemeMode.system
                      ? 'settings.theme_system'.tr()
                      : 'settings.theme_dark'.tr());
              return _buildNavRow(
                label: 'settings.appearance'.tr(),
                subtitle: themeLabel,
                icon: mode == ThemeMode.light
                    ? HugeIcons.strokeRoundedSun03
                    : HugeIcons.strokeRoundedMoon02,
                onTap: () => _showThemeModal(context),
              );
            },
          ),
          _buildNavRow(
            label: 'settings.language'.tr(),
            subtitle: currentLangLabel,
            icon: HugeIcons.strokeRoundedGlobe02,
            onTap: () => _showLanguageModal(context),
          ),
          ValueListenableBuilder<AppReleaseInfo?>(
            valueListenable: AppUpdateService.availableUpdateNotifier,
            builder: (context, update, _) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return InkWell(
                onTap: () => _showAppUpdateSheet(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  child: Row(
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCloudDownload,
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        size: 20,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'settings.check_updates'.tr(),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (update != null) ...[
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.amber,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      const HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowRight01,
                        color: Colors.grey,
                        size: 17,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildVersionFooter() {
    return Center(
      child: ValueListenableBuilder<String>(
        valueListenable: AppUpdateService.versionNotifier,
        builder: (context, ver, _) {
          return Text(
            'app_update.version_footer'.tr(args: [ver]),
            style: TextStyle(
              color: Colors.grey.withValues(alpha: 0.55),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          );
        },
      ),
    );
  }

  void _showAppUpdateSheet(BuildContext parentContext) {
    final isDark = Theme.of(parentContext).brightness == Brightness.dark;
    bool checking = false;

    showModalBottomSheet(
      context: parentContext,
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
              child: ValueListenableBuilder<String>(
                valueListenable: AppUpdateService.versionNotifier,
                builder: (_, ver, __) {
                  return ValueListenableBuilder<AppReleaseInfo?>(
                    valueListenable: AppUpdateService.availableUpdateNotifier,
                    builder: (_, update, __) {
                      final hasUpdate = update != null;
                      final accent = hasUpdate
                          ? Colors.amber
                          : const Color(0xFF10B981);

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.18)
                                  : Colors.black.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 20),
                          HugeIcon(
                            icon: hasUpdate
                                ? HugeIcons.strokeRoundedCloudDownload
                                : HugeIcons.strokeRoundedCheckmarkCircle02,
                            color: accent,
                            size: 38,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            hasUpdate
                                ? 'app_update.update_available'.tr()
                                : 'settings.check_updates'.tr(),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            hasUpdate
                                ? 'app_update.update_pill'.tr(args: [update.version])
                                : 'app_update.latest_version'.tr(args: ['v$ver']),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: NgamSurfaceTokens.subCardDecoration(
                              isDark: isDark,
                              radius: 14,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'app_update.current_version_label'
                                      .tr(args: [ver]),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.black87,
                                  ),
                                ),
                                Text(
                                  hasUpdate
                                      ? 'v${update.version}'
                                      : 'app_update.latest_badge'.tr(),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: hasUpdate
                                        ? (isDark
                                            ? Colors.amberAccent
                                            : Colors.amber.shade800)
                                        : (isDark
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFF059669)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              onPressed: checking
                                  ? null
                                  : () async {
                                      if (hasUpdate) {
                                        Navigator.pop(sheetCtx);
                                        if (parentContext.mounted) {
                                          await AppUpdateService.showUpdateDialog(
                                            parentContext,
                                            update,
                                          );
                                        }
                                        return;
                                      }
                                      setSheetState(() => checking = true);
                                      try {
                                        final found = await AppUpdateService.checkForUpdate();
                                        if (found != null) {
                                          if (sheetCtx.mounted) {
                                            Navigator.pop(sheetCtx);
                                          }
                                          if (parentContext.mounted) {
                                            await AppUpdateService.showUpdateDialog(
                                              parentContext,
                                              found,
                                            );
                                          }
                                        } else if (parentContext.mounted) {
                                          showGlassToast(
                                            parentContext,
                                            'app_update.latest_version'.tr(args: ['v$ver']),
                                          );
                                        }
                                      } finally {
                                        if (sheetCtx.mounted) {
                                          setSheetState(() => checking = false);
                                        }
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2196F3),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: EdgeInsets.zero,
                                alignment: Alignment.center,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: checking
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      hasUpdate
                                          ? 'app_update.update_now'.tr()
                                          : 'settings.check_updates'.tr(),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.0,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSignOutButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _signingOut ? null : _signOut,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.redAccent.withValues(alpha: 0.15),
          foregroundColor: Colors.redAccent,
          disabledBackgroundColor:
              Colors.redAccent.withValues(alpha: 0.08),
          side: BorderSide(
            color: Colors.redAccent.withValues(alpha: 0.3),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
        ),
        child: _signingOut
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  color: Colors.redAccent,
                  strokeWidth: 2,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const HugeIcon(
                    icon: HugeIcons.strokeRoundedLogout02,
                    color: Colors.redAccent,
                    size: 18,
                    strokeWidth: 2.1,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'settings.sign_out'.tr(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  String _mapDeleteAccountError(String? code) {
    switch (code) {
      case 'active_balance':
        return 'settings.delete_error_active_balance'.tr();
      case 'active_bookings':
        return 'settings.delete_error_active_bookings'.tr();
      case 'active_orders':
        return 'settings.delete_error_active_orders'.tr();
      default:
        return 'settings.delete_error_generic'.tr();
    }
  }

  Widget _buildDeleteAccountButton() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: TextButton.icon(
        onPressed: _signingOut ? null : _showDeleteAccountDialog,
        style: TextButton.styleFrom(
          foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: const HugeIcon(
          icon: HugeIcons.strokeRoundedUserRemove02,
          color: Colors.redAccent,
          size: 16,
          strokeWidth: 2.0,
        ),
        label: Text(
          'settings.delete_account'.tr(),
          style: const TextStyle(
            color: Colors.redAccent,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  void _showDeleteAccountDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    bool isDeleting = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => PopScope(
          canPop: !isDeleting,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: NgamSurfaceTokens.cardDecoration(
                  isDark: isDark,
                  radius: 26,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedUserRemove02,
                        color: Colors.redAccent,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'settings.delete_confirm_title'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: NgamSurfaceTokens.textPrimary(isDark),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'settings.delete_confirm_desc'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: NgamSurfaceTokens.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            ),
                            onPressed: isDeleting ? null : () => Navigator.pop(dialogCtx),
                            child: Text(
                              'common.cancel'.tr(),
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              backgroundColor: Colors.redAccent,
                              disabledBackgroundColor:
                                  Colors.redAccent.withValues(alpha: 0.5),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: isDeleting
                                ? null
                                : () async {
                                    setDialogState(() => isDeleting = true);
                                    try {
                                      final res = await _client.functions
                                          .invoke('delete-account');
                                      final data = res.data is Map
                                          ? Map<String, dynamic>.from(res.data as Map)
                                          : <String, dynamic>{};

                                      if (data['ok'] != true) {
                                        final code = data['code']?.toString();
                                        if (dialogCtx.mounted) {
                                          setDialogState(() => isDeleting = false);
                                        }
                                        if (mounted) {
                                          showGlassToast(
                                            context,
                                            _mapDeleteAccountError(code),
                                            isError: true,
                                          );
                                        }
                                        return;
                                      }

                                      await AuthService.cleanSessionData();
                                      try {
                                        await AuthService().signOut();
                                      } catch (_) {}

                                      if (dialogCtx.mounted) {
                                        Navigator.pop(dialogCtx);
                                      }
                                      if (mounted) {
                                        showGlassToast(
                                          context,
                                          'settings.delete_success'.tr(),
                                        );
                                        context.go('/login');
                                      }
                                    } on FunctionException catch (e) {
                                      String? code;
                                      if (e.details is Map) {
                                        code = (e.details as Map)['code']?.toString();
                                      }
                                      if (dialogCtx.mounted) {
                                        setDialogState(() => isDeleting = false);
                                      }
                                      if (mounted) {
                                        showGlassToast(
                                          context,
                                          _mapDeleteAccountError(code),
                                          isError: true,
                                        );
                                      }
                                    } catch (_) {
                                      if (dialogCtx.mounted) {
                                        setDialogState(() => isDeleting = false);
                                      }
                                      if (mounted) {
                                        showGlassToast(
                                          context,
                                          'settings.delete_error_generic'.tr(),
                                          isError: true,
                                        );
                                      }
                                    }
                                  },
                            child: isDeleting
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    'settings.delete_confirm_btn'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow({
    required String label,
    required String value,
    required dynamic icon,
    Color? valueColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        children: [
          HugeIcon(
            icon: icon,
            color: primaryText,
            size: 20,
          ),
          const SizedBox(width: 14),
          Text(
            label,
            style: TextStyle(
              color: primaryText,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: valueColor ?? secondaryText,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeroCard({
    required String businessName,
    required String industry,
    required String locationText,
    required bool hasLocation,
    required String? logoUrl,
    required String? coverUrl,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = NgamSurfaceTokens.cardBg(isDark);
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          await context.push('/business-profile');
          _loadBusiness();
        },
        borderRadius: BorderRadius.circular(24),
        splashColor: Colors.transparent,
        highlightColor: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Container(
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 22.0,
            ),
            child: Column(
              children: [
                // Banner & Centered Avatar Stack (Twitter cover style with centered logo)
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    // Top Banner / Cover Image
                    Container(
                      height: 120,
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 42),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? const [Color(0xFF28282A), Color(0xFF1A1A1C)]
                              : const [Color(0xFFDBEAFE), Color(0xFFE0E7FF)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (coverUrl != null && coverUrl.isNotEmpty)
                            NgamNetworkImage(
                              imageUrl: coverUrl,
                              cacheWidth: 900,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => const SizedBox.shrink(),
                            ),
                          // Contrast overlay gradient
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.black.withValues(alpha: 0.25),
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.55),
                                ],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                            ),
                          ),
                          // Top Right Edit Profile badge
                          Positioned(
                            top: 12,
                            right: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const HugeIcon(
                                    icon: HugeIcons.strokeRoundedEdit02,
                                    color: Colors.white,
                                    size: 13,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'common.edit'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Centered Circular Avatar (cutout border overlapping banner, middle aligned)
                    Positioned(
                      bottom: 0,
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: cardBg,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: cardBg,
                            width: 4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.subCardBg(isDark),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF42A5F5).withValues(alpha: 0.7),
                              width: 1.8,
                            ),
                          ),
                          child: ClipOval(
                            child: (logoUrl != null && logoUrl.isNotEmpty)
                                ? NgamNetworkImage(
                                    imageUrl: logoUrl,
                                    width: 84,
                                    height: 84,
                                    cacheWidth: 240,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_) => const Center(
                                      child: HugeIcon(
                                        icon: HugeIcons.strokeRoundedStore01,
                                        color: Color(0xFF42A5F5),
                                        size: 34,
                                      ),
                                    ),
                                  )
                                : const Center(
                                    child: HugeIcon(
                                      icon: HugeIcons.strokeRoundedStore01,
                                      color: Color(0xFF42A5F5),
                                      size: 34,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Business Details below centered avatar (Ngam profile style)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                  child: Column(
                    children: [
                      // Store Name
                      Text(
                        _loadingBusiness ? 'common.loading'.tr() : businessName,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: primaryText,
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                          letterSpacing: -0.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),

                      // Industry Category Pill
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF42A5F5).withValues(alpha: 0.35),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          industry.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xFF42A5F5),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Location & Status
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedLocation01,
                            color: hasLocation || locationText.isNotEmpty
                                ? secondaryText
                                : NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark),
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              locationText.isNotEmpty
                                  ? locationText
                                  : (hasLocation ? 'settings.location_pinned'.tr() : 'settings.location_not_set'.tr()),
                              style: TextStyle(
                                color: hasLocation || locationText.isNotEmpty
                                    ? secondaryText
                                    : NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark),
                                fontSize: 12.5,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubscriptionCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final statusGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);

    final tierRaw = (_businessProfile?['business_subscription_tier'] as String?)?.toLowerCase() ?? 'free';
    final isPro = tierRaw == 'pro';
    final isEnterprise = tierRaw == 'enterprise';

    final planTitle = isEnterprise
        ? 'subscription.plan_enterprise'.tr()
        : (isPro ? 'subscription.plan_pro'.tr() : 'subscription.plan_free'.tr());
    final planPrice = isEnterprise
        ? 'subscription.price_enterprise'.tr()
        : (isPro ? 'subscription.price_pro'.tr() : 'subscription.price_free'.tr());
    final planStatus = isEnterprise || isPro
        ? 'subscription.status_active'.tr()
        : 'subscription.status_free'.tr();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.push('/subscription-plans'),
        borderRadius: BorderRadius.circular(24),
        splashColor: Colors.transparent,
        highlightColor: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? const [Color(0xFF1A1A32), Color(0xFF101020)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF4F6FF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFF6C5CE7).withValues(alpha: isDark ? 0.35 : 0.22),
                width: 1.2,
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF6C5CE7).withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF6C5CE7), Color(0xFF42A5F5)],
                              ),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF6C5CE7).withValues(alpha: 0.35),
                                  blurRadius: 10,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const HugeIcon(
                              icon: HugeIcons.strokeRoundedDiamond,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  planTitle,
                                  style: TextStyle(
                                    color: primaryText,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15.5,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      planPrice,
                                      style: TextStyle(
                                        color: secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: statusGreen.withValues(alpha: isDark ? 0.18 : 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: statusGreen.withValues(alpha: 0.38),
                                        ),
                                      ),
                                      child: Text(
                                        planStatus,
                                        style: TextStyle(
                                          color: statusGreen,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF42A5F5), Color(0xFF6C5CE7)],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF42A5F5).withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'subscription.upgrade'.tr(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01, size: 10, color: Colors.white),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildFeaturePill('subscription.feat_pos'.tr(), isDark: isDark),
                          _buildFeaturePill('subscription.feat_menu'.tr(), isDark: isDark),
                          _buildFeaturePill('subscription.feat_staff'.tr(), isDark: isDark),
                          _buildFeaturePill('subscription.feat_duitnow'.tr(), isDark: isDark),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.03)
                        : const Color(0xFF6C5CE7).withValues(alpha: 0.05),
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? const Color(0x18FFFFFF)
                            : const Color(0xFF6C5CE7).withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'subscription.compare_footer'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowRight01,
                        color: secondaryText,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturePill(String label, {required bool isDark}) {
    final tickColor = isDark ? const Color(0xFF42A5F5) : const Color(0xFF2563EB);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.1)
              : const Color(0xFF6C5CE7).withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedTick01, color: tickColor, size: 13),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: isDark ? Colors.white70 : const Color(0xFF374151),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavRow({
    required String label,
    required dynamic icon,
    required VoidCallback onTap,
    String? subtitle,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: primaryText,
              size: 20,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const HugeIcon(
              icon: HugeIcons.strokeRoundedArrowRight01,
              color: Colors.grey,
              size: 17,
            ),
          ],
        ),
      ),
    );
  }

  void _showThemeModal(BuildContext context) {
    final currentMode = BusinessThemeController.instance.value;
    showGlassModalBottomSheet(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText = NgamSurfaceTokens.textPrimary(isDark);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'settings.select_theme'.tr(),
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                _buildThemeOption(
                  ctx: ctx,
                  mode: ThemeMode.dark,
                  icon: HugeIcons.strokeRoundedMoon02,
                  title: 'settings.theme_dark'.tr(),
                  isSelected: currentMode == ThemeMode.dark,
                ),
                const SizedBox(height: 10),
                _buildThemeOption(
                  ctx: ctx,
                  mode: ThemeMode.light,
                  icon: HugeIcons.strokeRoundedSun03,
                  title: 'settings.theme_light'.tr(),
                  isSelected: currentMode == ThemeMode.light,
                ),
                const SizedBox(height: 10),
                _buildThemeOption(
                  ctx: ctx,
                  mode: ThemeMode.system,
                  icon: HugeIcons.strokeRoundedSmartPhone01,
                  title: 'settings.theme_system'.tr(),
                  isSelected: currentMode == ThemeMode.system,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThemeOption({
    required BuildContext ctx,
    required ThemeMode mode,
    required dynamic icon,
    required String title,
    required bool isSelected,
  }) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await BusinessThemeController.instance.setThemeMode(mode);
          if (ctx.mounted) Navigator.pop(ctx);
          if (mounted) {
            showGlassToast(
              context,
              'settings.theme_changed'.tr(args: [title]),
            );
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF2196F3).withValues(alpha: 0.12)
                : NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF2196F3)
                  : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF2196F3).withValues(alpha: 0.16)
                      : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: HugeIcon(
                  icon: icon,
                  color: isSelected ? const Color(0xFF2196F3) : primaryText,
                  size: 18,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: isSelected ? const Color(0xFF2196F3) : primaryText,
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
              if (isSelected)
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedTick01,
                  color: Color(0xFF2196F3),
                  size: 20,
                  strokeWidth: 2.5,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLanguageModal(BuildContext context) {
    final currentLang = context.locale.languageCode;
    showGlassModalBottomSheet(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText = NgamSurfaceTokens.textPrimary(isDark);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'settings.select_language'.tr(),
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                _buildLanguageOption(
                  ctx: ctx,
                  code: 'ms',
                  title: 'settings.lang_ms'.tr(),
                  isSelected: currentLang == 'ms',
                ),
                const SizedBox(height: 10),
                _buildLanguageOption(
                  ctx: ctx,
                  code: 'en',
                  title: 'settings.lang_en'.tr(),
                  isSelected: currentLang == 'en',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLanguageOption({
    required BuildContext ctx,
    required String code,
    required String title,
    required bool isSelected,
  }) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await context.setLocale(Locale(code));
          if (ctx.mounted) Navigator.pop(ctx);
          if (mounted) {
            showGlassToast(
              context,
              'settings.language_changed'.tr(args: [title]),
            );
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF42A5F5).withValues(alpha: 0.12)
                : NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF42A5F5)
                  : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF42A5F5).withValues(alpha: 0.18)
                      : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  code == 'ms' ? 'BM' : 'EN',
                  style: TextStyle(
                    color: isSelected ? const Color(0xFF42A5F5) : primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: isSelected ? const Color(0xFF42A5F5) : primaryText,
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
              if (isSelected)
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedTick01,
                  color: Color(0xFF42A5F5),
                  size: 20,
                  strokeWidth: 2.5,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPanel({
    required String title,
    required dynamic icon,
    required Widget child,
    bool isTileList = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: isTileList
              ? const EdgeInsets.symmetric(vertical: 6)
              : const EdgeInsets.fromLTRB(20, 16, 20, 16),
          decoration: NgamSurfaceTokens.cardDecoration(
            isDark: isDark,
            radius: 22.0,
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ],
    );
  }
}
