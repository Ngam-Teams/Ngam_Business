import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../core/theme/ngam_surface_tokens.dart';

class GlassPopoverMenuItem {
  final List<List<dynamic>> icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  const GlassPopoverMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
}

/// Papar popover terapung satu lapisan glassmorphism (edgeless + highlight hover/tekan)
/// yang berpaut terus pada butang 3-titik ([anchorContext]) dan ditutup bila tekan luar / Back.
Future<void> showGlassPopoverMenu({
  required BuildContext context,
  required BuildContext anchorContext,
  required List<GlassPopoverMenuItem> items,
  double menuWidth = 196.0,
}) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final screenSize = MediaQuery.of(context).size;
  final double estimatedHeight = (items.length * 42.0) + 16.0;

  double left = screenSize.width - menuWidth - 16.0;
  double top = screenSize.height * 0.28;

  if (renderBox != null) {
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    left = (offset.dx + size.width - menuWidth).clamp(12.0, screenSize.width - menuWidth - 12.0);
    final belowTop = offset.dy + size.height + 6.0;
    if (belowTop + estimatedHeight <= screenSize.height - 20.0) {
      top = belowTop;
    } else {
      top = (offset.dy - estimatedHeight - 6.0).clamp(24.0, screenSize.height - estimatedHeight - 20.0);
    }
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, __) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final defaultFg = NgamSurfaceTokens.textPrimary(isDark);
      final menuBg = isDark
          ? const Color(0xFF141416).withValues(alpha: 0.90)
          : Colors.white.withValues(alpha: 0.94);
      final menuBorder = isDark
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.black.withValues(alpha: 0.08);
      final hoverFg = isDark ? Colors.white : Colors.black;

      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            child: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: menuWidth,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20.0),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: menuBg,
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(color: menuBorder, width: 1.0),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: items.map((item) {
                          final rawColor = item.color;
                          final effectiveColor =
                              (rawColor == null || (!isDark && rawColor == Colors.white))
                                  ? defaultFg
                                  : NgamSurfaceTokens.readableAccent(rawColor, isDark);
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                item.onTap();
                              },
                              borderRadius: BorderRadius.circular(13),
                              hoverColor: hoverFg.withValues(alpha: 0.08),
                              highlightColor: hoverFg.withValues(alpha: 0.10),
                              splashColor: hoverFg.withValues(alpha: 0.06),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                child: Row(
                                  children: [
                                    HugeIcon(icon: item.icon, color: effectiveColor, size: 17),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: effectiveColor,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: Alignment.topRight,
          child: child,
        ),
      );
    },
  );
}

/// Papar dropdown terapung gaya glassmorphism (1:1 menu 3-titik Ngam) dengan had tinggi
/// dan sokongan tatalan (scrolling) untuk senarai panjang seperti Negeri, Bandar, atau Kod Negara.
Future<T?> showGlassDropdownMenu<T>({
  required BuildContext context,
  required BuildContext anchorContext,
  required List<T> items,
  required String Function(T item) labelBuilder,
  T? selectedValue,
  double? menuWidth,
  double maxHeight = 250.0,
}) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final screenSize = MediaQuery.of(context).size;

  double width = menuWidth ?? 200.0;
  double left = (screenSize.width - width) / 2;
  double top = screenSize.height * 0.3;

  final double estimatedHeight =
      ((items.length * 42.0) + 12.0).clamp(56.0, maxHeight);

  if (renderBox != null) {
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    width = (menuWidth ?? size.width).clamp(160.0, screenSize.width - 24.0);
    left = offset.dx.clamp(12.0, screenSize.width - width - 12.0);
    final belowTop = offset.dy + size.height + 6.0;
    if (belowTop + estimatedHeight <= screenSize.height - 20.0) {
      top = belowTop;
    } else {
      top = (offset.dy - estimatedHeight - 6.0)
          .clamp(24.0, screenSize.height - estimatedHeight - 20.0);
    }
  }

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup pilihan',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, __) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final primaryText = NgamSurfaceTokens.textPrimary(isDark);
      final menuBg = isDark
          ? const Color(0xFF141416).withValues(alpha: 0.92)
          : Colors.white.withValues(alpha: 0.95);
      final menuBorder = isDark
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.black.withValues(alpha: 0.08);
      final hoverFg = isDark ? Colors.white : Colors.black;

      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: width,
                  maxWidth: width,
                  maxHeight: maxHeight,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20.0),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: menuBg,
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(color: menuBorder, width: 1.0),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (_, idx) {
                          final item = items[idx];
                          final isSelected = item == selectedValue;
                          return Material(
                            color: isSelected
                                ? (isDark
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : NgamSurfaceTokens.primary.withValues(alpha: 0.10))
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(13),
                            child: InkWell(
                              onTap: () => Navigator.of(ctx).pop(item),
                              borderRadius: BorderRadius.circular(13),
                              hoverColor: hoverFg.withValues(alpha: 0.08),
                              highlightColor: hoverFg.withValues(alpha: 0.10),
                              splashColor: hoverFg.withValues(alpha: 0.06),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        labelBuilder(item),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isSelected && !isDark
                                              ? NgamSurfaceTokens.primary
                                              : primaryText,
                                          fontSize: 13.5,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (isSelected) ...[
                                      const SizedBox(width: 8),
                                      HugeIcon(
                                        icon: HugeIcons.strokeRoundedTick02,
                                        color: isDark ? Colors.white : NgamSurfaceTokens.primary,
                                        size: 15,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}
