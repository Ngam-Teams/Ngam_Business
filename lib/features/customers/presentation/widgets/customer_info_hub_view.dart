import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../../widgets/ngam_network_image.dart';
import '../../../settings/data/business_service.dart';

/// Embedded Info, Broadcast & Engagement Hub for CustomersHubPage (`Pelanggan` -> `Info`).
class CustomerInfoHubView extends StatefulWidget {
  const CustomerInfoHubView({super.key});

  @override
  State<CustomerInfoHubView> createState() => _CustomerInfoHubViewState();
}

class _CustomerInfoHubViewState extends State<CustomerInfoHubView> {
  final _db = Supabase.instance.client;
  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _notifications = const [];
  bool _loadingNotifs = true;
  bool _markingAll = false;

  @override
  void initState() {
    super.initState();
    _profile = BusinessService.cachedProfile;
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    _refreshAll();
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (!mounted) return;
    setState(() => _profile = BusinessService.profileNotifier.value);
  }

  Future<void> _refreshAll() async {
    final profile = await BusinessService().getBusinessProfile();
    if (mounted && profile != null) {
      setState(() => _profile = profile);
    }
    await _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || uid.isEmpty) {
      if (mounted) setState(() => _loadingNotifs = false);
      return;
    }
    try {
      final rows = await _db
          .from('notifications')
          .select('id, title, message, type, is_read, created_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(20);

      if (mounted) {
        setState(() {
          _notifications = (rows as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _loadingNotifs = false;
        });
      }
    } catch (e) {
      debugPrint('[CustomerInfoHubView] load notifications error: $e');
      if (mounted) setState(() => _loadingNotifs = false);
    }
  }

  Future<void> _markAllRead() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || uid.isEmpty || _markingAll) return;
    setState(() => _markingAll = true);
    try {
      await _db
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', uid)
          .eq('is_read', false);
      if (mounted) {
        setState(() {
          for (final n in _notifications) {
            n['is_read'] = true;
          }
        });
        showGlassToast(context, 'customers_hub.info_notifications_marked'.tr());
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  void _copyStoreLink() {
    final handle = (_profile?['business_handle'] ?? '').toString().trim();
    final bizId = (_profile?['id'] ?? '').toString().trim();
    final url = AppEnvUrls.storeUrl(handle: handle, businessId: bizId);
    Clipboard.setData(ClipboardData(text: url));
    showGlassToast(context, 'business_profile.link_copied_toast'.tr(args: [url]));
  }

  dynamic _notifIcon(String type) {
    switch (type.toLowerCase()) {
      case 'booking':
      case 'tempahan':
        return HugeIcons.strokeRoundedCalendar03;
      case 'order':
      case 'pesanan':
        return HugeIcons.strokeRoundedInvoice01;
      case 'pembayaran':
      case 'payment':
      case 'payout':
        return HugeIcons.strokeRoundedMoneySend02;
      case 'chat':
      case 'message':
        return HugeIcons.strokeRoundedChatting01;
      default:
        return HugeIcons.strokeRoundedNotification02;
    }
  }

  Color _notifColor(String type) {
    switch (type.toLowerCase()) {
      case 'booking':
      case 'tempahan':
        return const Color(0xFF8B5CF6);
      case 'order':
      case 'pesanan':
        return const Color(0xFF42A5F5);
      case 'pembayaran':
      case 'payment':
      case 'payout':
        return const Color(0xFF10B981);
      case 'chat':
      case 'message':
        return const Color(0xFF38BDF8);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  String _formatRelative(String? rawIso) {
    final dt = rawIso != null ? DateTime.tryParse(rawIso)?.toLocal() : null;
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return DateFormat('HH:mm').format(dt);
    if (diff.inHours < 24) return DateFormat('HH:mm').format(dt);
    return DateFormat('dd MMM').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final profile = _profile ?? BusinessService.cachedProfile;
    final businessName = (profile?['business_name'] ??
            profile?['name'] ??
            'Ngam Business')
        .toString()
        .trim();
    final handle = (profile?['business_handle'] ?? '').toString().trim();
    final address = (profile?['address'] ?? profile?['business_address'] ?? '')
        .toString()
        .trim();
    final logoUrl =
        (profile?['business_logo_url'] ?? profile?['logo_url'])?.toString().trim();
    final isLive = profile?['is_published'] == true ||
        (profile?['status']?.toString().toLowerCase() == 'active' &&
            profile?['is_published'] != false);
    final unreadNotifs = _notifications.where((n) => n['is_read'] != true).length;

    final tools = <({
      String title,
      String subtitle,
      dynamic icon,
      Color color,
      String route,
    })>[
      (
        title: 'customers_hub.info_tool_promotions'.tr(),
        subtitle: 'customers_hub.info_tool_promotions_desc'.tr(),
        icon: HugeIcons.strokeRoundedDiscountTag02,
        color: const Color(0xFFFB923C),
        route: '/promotions',
      ),
      (
        title: 'customers_hub.info_tool_loyalty'.tr(),
        subtitle: 'customers_hub.info_tool_loyalty_desc'.tr(),
        icon: HugeIcons.strokeRoundedAward01,
        color: const Color(0xFFF59E0B),
        route: '/loyalty',
      ),
      (
        title: 'customers_hub.info_tool_feed'.tr(),
        subtitle: 'customers_hub.info_tool_feed_desc'.tr(),
        icon: HugeIcons.strokeRoundedVideo01,
        color: const Color(0xFFF43F5E),
        route: '/feed-studio',
      ),
      (
        title: 'customers_hub.info_tool_qr'.tr(),
        subtitle: 'customers_hub.info_tool_qr_desc'.tr(),
        icon: HugeIcons.strokeRoundedQrCode,
        color: const Color(0xFFA78BFA),
        route: '/qr-generator',
      ),
      (
        title: 'customers_hub.info_tool_shipping'.tr(),
        subtitle: 'customers_hub.info_tool_shipping_desc'.tr(),
        icon: HugeIcons.strokeRoundedDeliveryTruck01,
        color: const Color(0xFFEC4899),
        route: '/shipping-settings',
      ),
      (
        title: 'customers_hub.info_tool_help'.tr(),
        subtitle: 'customers_hub.info_tool_help_desc'.tr(),
        icon: HugeIcons.strokeRoundedCustomerService,
        color: const Color(0xFF38BDF8),
        route: '/help-center',
      ),
    ];

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(top: 4, bottom: 108),
        children: [
          // 1. Store Info & Quick Actions Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipOval(
                      child: (logoUrl != null && logoUrl.isNotEmpty)
                          ? NgamNetworkImage(
                              imageUrl: logoUrl,
                              width: 48,
                              height: 48,
                              cacheWidth: 160,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => _buildLogoFallback(businessName, isDark),
                            )
                          : _buildLogoFallback(businessName, isDark),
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
                                  businessName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: (isLive
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFF59E0B))
                                      .withValues(alpha: isDark ? 0.18 : 0.12),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  isLive
                                      ? 'customers_hub.info_status_live'.tr()
                                      : 'customers_hub.info_status_draft'.tr(),
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.readableAccent(
                                      isLive
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFF59E0B),
                                      isDark,
                                    ),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            handle.isNotEmpty
                                ? '@$handle'
                                : (address.isNotEmpty
                                    ? address
                                    : 'customers_hub.info_no_address'.tr()),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (handle.isNotEmpty && address.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildQuickChip(
                      isDark: isDark,
                      icon: HugeIcons.strokeRoundedCopy01,
                      label: 'customers_hub.info_copy_link'.tr(),
                      accent: const Color(0xFF42A5F5),
                      onTap: _copyStoreLink,
                    ),
                    _buildQuickChip(
                      isDark: isDark,
                      icon: HugeIcons.strokeRoundedNote01,
                      label: 'customers_hub.info_edit_profile'.tr(),
                      accent: const Color(0xFF10B981),
                      onTap: () => context.push('/business-profile'),
                    ),
                    _buildQuickChip(
                      isDark: isDark,
                      icon: HugeIcons.strokeRoundedTime02,
                      label: 'customers_hub.info_edit_hours'.tr(),
                      accent: const Color(0xFFF59E0B),
                      onTap: () => context.push('/operating-hours'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // 2. Engagement & Broadcast Tools Grid
          Text(
            'customers_hub.info_tools_section'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textMuted(isDark),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 600 ? 3 : 2;
              const spacing = 10.0;
              final rows = <Widget>[];
              for (int i = 0; i < tools.length; i += cols) {
                final rowItems = tools.sublist(
                  i,
                  (i + cols > tools.length) ? tools.length : i + cols,
                );
                rows.add(
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: (i + cols < tools.length) ? spacing : 0,
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int j = 0; j < cols; j++) ...[
                            if (j > 0) const SizedBox(width: spacing),
                            Expanded(
                              child: j < rowItems.length
                                  ? Builder(
                                      builder: (context) {
                                        final t = rowItems[j];
                                        final effColor =
                                            NgamSurfaceTokens.readableAccent(
                                          t.color,
                                          isDark,
                                        );
                                        return Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: () => context.push(t.route),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            child: Container(
                                              padding: const EdgeInsets.all(14),
                                              decoration: NgamSurfaceTokens
                                                  .cardDecoration(
                                                isDark: isDark,
                                                radius: 16,
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Container(
                                                    width: 38,
                                                    height: 38,
                                                    decoration: BoxDecoration(
                                                      color: effColor
                                                          .withValues(
                                                        alpha: isDark
                                                            ? 0.18
                                                            : 0.12,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        12,
                                                      ),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: HugeIcon(
                                                      icon: t.icon,
                                                      color: effColor,
                                                      size: 19,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Text(
                                                    t.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: NgamSurfaceTokens
                                                          .textPrimary(isDark),
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    t.subtitle,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: NgamSurfaceTokens
                                                          .textMuted(isDark),
                                                      fontSize: 11.5,
                                                      height: 1.3,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }
              return Column(children: rows);
            },
          ),

          const SizedBox(height: 22),

          // 3. Recent Store Notifications Feed
          Row(
            children: [
              Expanded(
                child: Text(
                  'customers_hub.info_notifications_section'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textMuted(isDark),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (unreadNotifs > 0)
                TextButton(
                  onPressed: _markingAll ? null : _markAllRead,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'customers_hub.info_notifications_mark_all'.tr(),
                    style: const TextStyle(
                      color: Color(0xFF42A5F5),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          if (_loadingNotifs)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
              ),
            )
          else if (_notifications.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
              child: Column(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedNotification02,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 28,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'customers_hub.info_notifications_empty'.tr(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
              child: Column(
                children: List.generate(_notifications.length, (i) {
                  final n = _notifications[i];
                  final type = (n['type'] ?? '').toString();
                  final title = (n['title'] ?? '').toString();
                  final msg = (n['message'] ?? '').toString();
                  final isUnread = n['is_read'] != true;
                  final accent = NgamSurfaceTokens.readableAccent(_notifColor(type), isDark);

                  return Column(
                    children: [
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 62,
                          color: NgamSurfaceTokens.divider(isDark),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: isDark ? 0.18 : 0.12),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              alignment: Alignment.center,
                              child: HugeIcon(
                                icon: _notifIcon(type),
                                color: accent,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: NgamSurfaceTokens.textPrimary(isDark),
                                            fontSize: 13,
                                            fontWeight: isUnread
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _formatRelative(n['created_at']?.toString()),
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textMuted(isDark),
                                          fontSize: 11,
                                        ),
                                      ),
                                      if (isUnread) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFF42A5F5),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (msg.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      msg,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textSecondary(isDark),
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuickChip({
    required bool isDark,
    required dynamic icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final eff = NgamSurfaceTokens.readableAccent(accent, isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: eff.withValues(alpha: isDark ? 0.14 : 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: eff.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HugeIcon(icon: icon, color: eff, size: 15),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: eff,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogoFallback(String name, bool isDark) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'N';
    return Container(
      width: 48,
      height: 48,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF42A5F5), Color(0xFF2563EB)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 19,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
