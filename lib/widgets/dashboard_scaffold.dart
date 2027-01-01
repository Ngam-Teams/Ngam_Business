import 'package:easy_localization/easy_localization.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import 'bottom_nav.dart';
import 'glass_toast.dart';
import 'liquid_glass_compat.dart';
import 'ngam_network_image.dart';
import '../core/theme/ngam_surface_tokens.dart';
import '../features/auth/data/auth_service.dart';
import '../features/settings/data/business_service.dart';
import '../features/inbox/data/merchant_chat_service.dart';
import '../core/services/app_update_service.dart';

/// DashboardScaffold — master responsive layout for Ngam Business.
///
/// Desktop (≥800px): collapsible floating rail with Gemini-style Expand & Shrink modes:
/// - Shrunk mode: ultra-slim (72px) icon-only rail. Hovering over the logo transforms
///   it into the expand icon button; clicking expands the sidebar.
/// - Expanded mode: full (260px) labeled sidebar with collapse icon in top right.
/// Mobile (<800px): floating glassmorphic pill BottomNav.
class DashboardScaffold extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onNavTap;
  final Widget child;
  final String pageTitle;
  final String pageSubtitle;
  final List<({dynamic icon, String label, int badgeCount})> navItems;
  final VoidCallback? onNotificationTap;

  const DashboardScaffold({
    super.key,
    required this.selectedIndex,
    required this.onNavTap,
    required this.child,
    required this.pageTitle,
    required this.pageSubtitle,
    required this.navItems,
    this.onNotificationTap,
  });

  /// Preserves sidebar expanded/collapsed state across tab & route changes
  static final ValueNotifier<bool> isExpandedNotifier = ValueNotifier<bool>(false);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.checkOnStartup(context);
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        // Require width >= 600 so mobile virtual keyboard shrinking maxHeight never triggers sidebar
        final isLandscape = constraints.maxWidth >= 600 && constraints.maxWidth > constraints.maxHeight;
        final isShortHeight = constraints.maxHeight < 520;
        final useSidebar = constraints.maxWidth >= 768 || isLandscape;

        return Scaffold(
          backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
          extendBody: true,
          bottomNavigationBar: useSidebar
              ? null
              : BottomNav(
                  currentIndex: selectedIndex,
                  onTap: onNavTap,
                  items: navItems
                      .map((item) => NavItem(
                            icon: item.icon,
                            title: item.label,
                            badgeCount: item.badgeCount,
                          ))
                      .toList(),
                ),
          body: SafeArea(
            bottom: false,
            child: useSidebar
                ? Row(
                    children: [
                      _buildNavigationRail(
                        context,
                        isCompactHeight: isShortHeight,
                        maxAvailableWidth: constraints.maxWidth,
                      ),
                      Expanded(
                        child: _buildContent(
                          context,
                          useSidebar,
                          isCompactHeight: isShortHeight,
                        ),
                      ),
                    ],
                  )
                : _buildContent(
                    context,
                    useSidebar,
                    isCompactHeight: false,
                  ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Navigation Rail (collapsible: Gemini-style Expand and Shrink modes)
  // ---------------------------------------------------------------------------
  Widget _buildNavigationRail(
    BuildContext context, {
    bool isCompactHeight = false,
    double maxAvailableWidth = 1000,
  }) {
    return ValueListenableBuilder<bool>(
      valueListenable: isExpandedNotifier,
      builder: (context, isExpanded, _) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final double expandedWidth = (maxAvailableWidth * 0.35).clamp(180.0, 260.0);
        final double sidebarRadius = isCompactHeight ? 22.0 : 28.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            isCompactHeight ? 10 : 16,
            isCompactHeight ? 8 : 16,
            0,
            isCompactHeight ? 8 : 16,
          ),
          child: GlassContainer(
            useOwnLayer: true,
            quality: GlassQuality.standard,
            shape: LiquidRoundedSuperellipse(borderRadius: sidebarRadius),
            settings: LiquidGlassSettings(
              thickness: 0.1,
              blur: 2.0,
              refractiveIndex: 1.0,
              glassColor: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.65),
              lightAngle: 45.0,
              lightIntensity: isDark ? 0.3 : 1.0,
              ambientStrength: isDark ? 0.15 : 0.4,
              saturation: 1.0,
              chromaticAberration: 0.0,
            ),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOutCubic,
              width: isExpanded ? expandedWidth : (isCompactHeight ? 64 : 72),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(sidebarRadius),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.15)
                      : Colors.white.withValues(alpha: 0.6),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                  children: [
                    SizedBox(height: isCompactHeight ? 8 : 16),

                    // Top Bar (Logo & Expand / Shrink Interactions)
                    if (isExpanded)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset(
                                'assets/app.png',
                                width: 36,
                                height: 36,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Image.asset(
                                  'assets/splash.png',
                                  width: 36,
                                  height: 36,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF2196F3),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'N',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Ngam',
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const Text(
                                    'Business',
                                    style: TextStyle(
                                      color: Color(0xFF2196F3),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            // Collapse icon button in expanded mode
                            _CollapseSidebarButton(
                              onTap: () => isExpandedNotifier.value = false,
                            ),
                          ],
                        ),
                      )
                    else
                      // Shrunk mode: Logo swaps to expand button on hover!
                      _LogoExpandButton(
                        onTap: () => isExpandedNotifier.value = true,
                      ),

                    SizedBox(height: isCompactHeight ? 8 : 14),

                    // Store Profile Section
                    if (isExpanded)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: ValueListenableBuilder<Map<String, dynamic>?>(
                          valueListenable: BusinessService.profileNotifier,
                          builder: (context, liveProfile, _) {
                            final profile =
                                liveProfile ?? BusinessService.cachedProfile;
                            final businessName = (profile?['business_name'] ??
                                    profile?['name'] ??
                                    profile?['title'] ??
                                    '')
                                .toString()
                                .trim();
                            final handle =
                                (profile?['business_handle'] as String?)?.trim();
                            final logoUrl = (profile?['business_logo_url'] ??
                                    profile?['logo_url']) as String?;

                            if (profile == null) {
                              BusinessService().getBusinessProfile();
                            }

                            return Material(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                onTap: () => context.push('/business-profile'),
                                borderRadius: BorderRadius.circular(12),
                                hoverColor: NgamSurfaceTokens.subtleFill(isDark),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NgamSurfaceTokens.subtleFill(isDark),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: NgamSurfaceTokens.border(isDark),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      _StoreAvatar(
                                        size: 34,
                                        logoUrl: logoUrl,
                                        businessName: businessName,
                                        showStatusDot: true,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              businessName.isEmpty
                                                  ? 'dashboard_scaffold.loading'.tr()
                                                  : businessName,
                                              style: TextStyle(
                                                color: NgamSurfaceTokens.textPrimary(isDark),
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 1.5),
                                            Text(
                                              handle != null && handle.isNotEmpty
                                                  ? '@$handle'
                                                  : 'dashboard_scaffold.live_on_explore'.tr(),
                                              style: TextStyle(
                                                color: NgamSurfaceTokens.textMuted(isDark),
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      HugeIcon(
                                        icon: HugeIcons.strokeRoundedArrowRight01,
                                        size: 16,
                                        color: NgamSurfaceTokens.textMuted(isDark),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      )
                    else
                      ValueListenableBuilder<Map<String, dynamic>?>(
                        valueListenable: BusinessService.profileNotifier,
                        builder: (context, liveProfile, _) {
                          final profile =
                              liveProfile ?? BusinessService.cachedProfile;
                          final businessName = (profile?['business_name'] ??
                                  profile?['name'] ??
                                  profile?['title'] ??
                                  '')
                              .toString()
                              .trim();
                          final handle =
                              (profile?['business_handle'] as String?)?.trim();
                          final logoUrl = (profile?['business_logo_url'] ??
                                  profile?['logo_url']) as String?;

                          if (profile == null) {
                            BusinessService().getBusinessProfile();
                          }

                          final tooltipText = businessName.isEmpty
                              ? 'settings.business_profile'.tr()
                              : (handle != null && handle.isNotEmpty
                                  ? '$businessName @$handle'
                                  : businessName);

                          return Tooltip(
                            message: tooltipText,
                            waitDuration: const Duration(milliseconds: 250),
                            child: _StoreAvatar(
                              size: 38,
                              logoUrl: logoUrl,
                              businessName: businessName,
                              showStatusDot: true,
                              onTap: () => context.push('/business-profile'),
                            ),
                          );
                        },
                      ),

                    SizedBox(height: isCompactHeight ? 6 : 12),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        color: NgamSurfaceTokens.divider(isDark),
                        height: 1,
                      ),
                    ),

                    SizedBox(height: isCompactHeight ? 4 : 8),

                    // Nav items (Smoothly adapts to Expanded or Shrunk)
                    Expanded(
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        physics: const ClampingScrollPhysics(),
                        itemCount: navItems.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 4),
                        itemBuilder: (context, index) {
                          final item = navItems[index];
                          final selected = index == selectedIndex;
                          return _SidebarNavItem(
                            icon: item.icon,
                            label: item.label,
                            selected: selected,
                            isExpanded: isExpanded,
                            isCompactHeight: isCompactHeight,
                            badgeCount: item.badgeCount,
                            onTap: () => onNavTap(index),
                          );
                        },
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        color: NgamSurfaceTokens.divider(isDark),
                        height: 1,
                      ),
                    ),
                    SizedBox(height: isCompactHeight ? 4 : 6),

                    // Sign Out
                    _SidebarNavItem(
                      icon: HugeIcons.strokeRoundedLogout02,
                      label: 'settings.sign_out'.tr(),
                      selected: false,
                      isExpanded: isExpanded,
                      isCompactHeight: isCompactHeight,
                      onTap: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) {
                            final dlgDark = Theme.of(ctx).brightness == Brightness.dark;
                            return AlertDialog(
                              backgroundColor: NgamSurfaceTokens.dialogBg(dlgDark),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                                side: BorderSide(
                                  color: NgamSurfaceTokens.border(dlgDark),
                                ),
                              ),
                              title: Row(
                                children: [
                                  const HugeIcon(
                                    icon: HugeIcons.strokeRoundedLogout02,
                                    color: Colors.redAccent,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'settings.sign_out'.tr(),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(dlgDark),
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              content: Text(
                                'settings.sign_out_confirm'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(dlgDark),
                                  fontSize: 14,
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: Text(
                                    'common.cancel'.tr(),
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textMuted(dlgDark),
                                    ),
                                  ),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        Colors.redAccent.withValues(alpha: 0.88),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: Text('settings.sign_out'.tr()),
                                ),
                              ],
                            );
                          },
                        );

                        if (confirm == true && context.mounted) {
                          showGlassToast(context, 'settings.signing_out'.tr());
                          await AuthService().signOut();
                          if (context.mounted) {
                            context.go('/login');
                          }
                        }
                      },
                    ),
                    SizedBox(height: isCompactHeight ? 6 : 12),
                  ],
                ),
              ),
            ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Content Area
  // ---------------------------------------------------------------------------
  Widget _buildContent(
    BuildContext context,
    bool useSidebar, {
    bool isCompactHeight = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool hasSubtitle = pageSubtitle.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        useSidebar ? (isCompactHeight ? 14 : 20) : 16,
        useSidebar ? (isCompactHeight ? 8 : 20) : 16,
        useSidebar ? (isCompactHeight ? 14 : 20) : 16,
        useSidebar ? (isCompactHeight ? 8 : 20) : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pageTitle,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: isCompactHeight ? 20 : 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (hasSubtitle && !isCompactHeight) ...[
                      const SizedBox(height: 4),
                      Text(
                        pageSubtitle,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _TopBarActions(onNotificationTap: onNotificationTap),
            ],
          ),

          SizedBox(height: isCompactHeight ? 6 : 12),

          Expanded(child: child),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Logo / Expand Button (Gemini Style: Hover over logo transforms into expand icon)
// ---------------------------------------------------------------------------
class _LogoExpandButton extends StatefulWidget {
  final VoidCallback onTap;

  const _LogoExpandButton({required this.onTap});

  @override
  State<_LogoExpandButton> createState() => _LogoExpandButtonState();
}

class _LogoExpandButtonState extends State<_LogoExpandButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: _isHovered ? 'dashboard_scaffold.expand_sidebar'.tr() : 'Ngam Business',
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _isHovered
                  ? (isDark ? Colors.white : Colors.black).withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isHovered
                    ? (isDark ? Colors.white : Colors.black).withValues(alpha: 0.16)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: _isHovered
                  ? HugeIcon(
                      key: const ValueKey('expand_icon'),
                      icon: HugeIcons.strokeRoundedSidebarLeft01,
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      size: 20,
                      strokeWidth: 2.1,
                    )
                  : ClipRRect(
                      key: const ValueKey('logo_img'),
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/app.png',
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Image.asset(
                          'assets/splash.png',
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2196F3),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'N',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Collapse Button (Gemini Style: Top right icon button to collapse sidebar)
// ---------------------------------------------------------------------------
class _CollapseSidebarButton extends StatefulWidget {
  final VoidCallback onTap;

  const _CollapseSidebarButton({required this.onTap});

  @override
  State<_CollapseSidebarButton> createState() => _CollapseSidebarButtonState();
}

class _CollapseSidebarButtonState extends State<_CollapseSidebarButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: 'dashboard_scaffold.collapse_sidebar'.tr(),
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _isHovered
                  ? (isDark ? Colors.white : Colors.black).withValues(alpha: 0.12)
                  : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _isHovered
                    ? (isDark ? Colors.white : Colors.black).withValues(alpha: 0.18)
                    : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
                width: 1,
              ),
            ),
            child: Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedSidebarLeft,
                color: NgamSurfaceTokens.textSecondary(isDark),
                size: 18,
                strokeWidth: 2.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sidebar Nav Item (Dual Mode: Icon + Text in Expand, Icon Only in Shrink)
// ---------------------------------------------------------------------------
class _SidebarNavItem extends StatelessWidget {
  final dynamic icon;
  final String label;
  final bool selected;
  final bool isExpanded;
  final bool isCompactHeight;
  final int badgeCount;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isExpanded,
    this.isCompactHeight = false,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unselectedIconColor = isDark ? Colors.white38 : const Color(0xFF636366);
    final selectedTextColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final unselectedTextColor = isDark ? Colors.white54 : const Color(0xFF636366);

    if (!isExpanded) {
      final size = isCompactHeight ? 38.0 : 48.0;
      final iconSize = isCompactHeight ? 18.0 : 22.0;
      return Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 300),
        child: Center(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: selected
                    ? const Color(0xFF42A5F5).withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    HugeIcon(
                      icon: icon,
                      color: selected ? const Color(0xFF2196F3) : unselectedIconColor,
                      size: iconSize,
                      strokeWidth: selected ? 2.3 : 1.9,
                    ),
                    if (badgeCount > 0)
                      Positioned(
                        top: -5,
                        right: -7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFF42A5F5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            badgeCount > 99 ? '99+' : '$badgeCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: EdgeInsets.symmetric(
          horizontal: isCompactHeight ? 8 : 12,
          vertical: isCompactHeight ? 1.5 : 3,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: isCompactHeight ? 10 : 14,
          vertical: isCompactHeight ? 7 : 11,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? const Color(0xFF42A5F5).withValues(alpha: 0.16)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
                : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            HugeIcon(
              icon: icon,
              color: selected ? const Color(0xFF2196F3) : unselectedIconColor,
              size: isCompactHeight ? 17 : 20,
              strokeWidth: selected ? 2.3 : 1.9,
            ),
            SizedBox(width: isCompactHeight ? 8 : 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? selectedTextColor : unselectedTextColor,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.normal,
                  fontSize: 14,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (badgeCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badgeCount > 99 ? '99+' : '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top Bar Actions
// ---------------------------------------------------------------------------
class _TopBarActions extends StatelessWidget {
  final VoidCallback? onNotificationTap;

  const _TopBarActions({this.onNotificationTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<int>(
          valueListenable: MerchantChatService.totalUnreadNotifier,
          builder: (context, unreadCount, _) {
            return IconButton(
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedNotification02,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 20,
                    strokeWidth: 2.1,
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      top: -4,
                      right: -5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5),
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF42A5F5).withValues(alpha: 0.6),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              tooltip: 'nav.notifications'.tr(),
              onPressed: onNotificationTap ?? () => context.push('/merchant-inbox'),
            );
          },
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<Map<String, dynamic>?>(
          valueListenable: BusinessService.profileNotifier,
          builder: (context, liveProfile, _) {
            final profile = liveProfile ?? BusinessService.cachedProfile;
            final businessName = (profile?['business_name'] ??
                    profile?['name'] ??
                    profile?['title'] ??
                    '')
                .toString()
                .trim();
            final logoUrl = (profile?['business_logo_url'] ??
                    profile?['logo_url']) as String?;

            return Tooltip(
              message: 'settings.business_profile'.tr(),
              child: _StoreAvatar(
                size: 34,
                logoUrl: logoUrl,
                businessName: businessName,
                showStatusDot: false,
                onTap: () => context.push('/business-profile'),
              ),
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Store Avatar (Displays business logo with graceful initial-fallback)
// ---------------------------------------------------------------------------
class _StoreAvatar extends StatelessWidget {
  final double size;
  final String? logoUrl;
  final String businessName;
  final bool showStatusDot;
  final VoidCallback? onTap;

  const _StoreAvatar({
    this.size = 36,
    this.logoUrl,
    required this.businessName,
    this.showStatusDot = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final initial = businessName.trim().isNotEmpty
        ? businessName.trim()[0].toUpperCase()
        : 'N';

    final hasLogo = logoUrl != null && logoUrl!.trim().isNotEmpty;

    final avatarContent = ClipOval(
      child: hasLogo
          ? NgamNetworkImage(
              imageUrl: logoUrl!.trim(),
              width: size,
              height: size,
              cacheWidth: 160,
              fit: BoxFit.cover,
              errorBuilder: (_) => _buildFallback(initial, isDark),
            )
          : _buildFallback(initial, isDark),
    );

    final avatarCircle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: NgamSurfaceTokens.cardBg(isDark),
        border: Border.all(
          color: NgamSurfaceTokens.borderStrong(isDark),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: avatarContent,
    );

    Widget result = avatarCircle;

    if (showStatusDot) {
      final dotSize = (size * 0.26).clamp(8.0, 11.0);
      result = Stack(
        clipBehavior: Clip.none,
        children: [
          avatarCircle,
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: dotSize,
              height: dotSize,
              decoration: BoxDecoration(
                color: const Color(0xFF10B981),
                shape: BoxShape.circle,
                border: Border.all(
                  color: NgamSurfaceTokens.scaffoldBg(isDark),
                  width: 1.5,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (onTap != null) {
      result = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: result,
        ),
      );
    }

    return result;
  }

  Widget _buildFallback(String initial, bool isDark) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF2A2B3D), Color(0xFF1E1E1E)]
              : const [Color(0xFF2196F3), Color(0xFF1976D2)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}
