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

/// Papar popover terapung satu lapisan glassmorphism (1:1 menu 3-titik Ngam)
/// yang berpaut terus pada butang 3-titik ([anchorContext]) dan ditutup bila tekan luar / Back.
Future<void> showGlassPopoverMenu({
  required BuildContext context,
  required BuildContext anchorContext,
  required List<GlassPopoverMenuItem> items,
  double menuWidth = 196.0,
  bool? isDark,
}) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final screenSize = MediaQuery.of(context).size;
  final double estimatedHeight = (items.length * 42.0) + 16.0;

  double left = screenSize.width - menuWidth - 16.0;
  double top = screenSize.height * 0.28;

  if (renderBox != null) {
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    left = (offset.dx + size.width - menuWidth)
        .clamp(12.0, screenSize.width - menuWidth - 12.0);
    final belowTop = offset.dy + size.height + 6.0;
    if (belowTop + estimatedHeight <= screenSize.height - 20.0) {
      top = belowTop;
    } else {
      top = (offset.dy - estimatedHeight - 6.0)
          .clamp(24.0, screenSize.height - estimatedHeight - 20.0);
    }
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, __) {
      final resolvedDark =
          isDark ?? (Theme.of(ctx).brightness == Brightness.dark);
      final defaultFg = resolvedDark ? Colors.white : const Color(0xFF0F172A);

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
                    filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: resolvedDark
                            ? const Color(0xFF141418).withValues(alpha: 0.38)
                            : Colors.white.withValues(alpha: 0.66),
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(
                          color: resolvedDark
                              ? Colors.white.withValues(alpha: 0.22)
                              : Colors.black.withValues(alpha: 0.09),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: resolvedDark ? 0.28 : 0.10),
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
                          final effectiveColor = (rawColor == null ||
                                  (!resolvedDark && rawColor == Colors.white))
                              ? defaultFg
                              : NgamSurfaceTokens.readableAccent(
                                  rawColor,
                                  resolvedDark,
                                );
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                item.onTap();
                              },
                              borderRadius: BorderRadius.circular(13),
                              hoverColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.06),
                              highlightColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : Colors.black.withValues(alpha: 0.08),
                              splashColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.06),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    HugeIcon(
                                      icon: item.icon,
                                      color: effectiveColor,
                                      size: 17,
                                    ),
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
  bool? isDark,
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
      final resolvedDark =
          isDark ?? (Theme.of(ctx).brightness == Brightness.dark);
      final primaryText = resolvedDark ? Colors.white : const Color(0xFF0F172A);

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
                    filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: resolvedDark
                            ? const Color(0xFF141418).withValues(alpha: 0.38)
                            : Colors.white.withValues(alpha: 0.66),
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(
                          color: resolvedDark
                              ? Colors.white.withValues(alpha: 0.22)
                              : Colors.black.withValues(alpha: 0.09),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: resolvedDark ? 0.28 : 0.10),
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
                                ? (resolvedDark
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : Colors.black.withValues(alpha: 0.08))
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(13),
                            child: InkWell(
                              onTap: () => Navigator.of(ctx).pop(item),
                              borderRadius: BorderRadius.circular(13),
                              hoverColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.06),
                              highlightColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : Colors.black.withValues(alpha: 0.08),
                              splashColor: resolvedDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.06),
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
                                          color: primaryText,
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
                                        color: primaryText,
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
