import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

class GlassPillTabItem {
  final String label;
  final dynamic icon;
  final int badgeCount;

  const GlassPillTabItem({
    required this.label,
    this.icon,
    this.badgeCount = 0,
  });
}

/// Ngam-style Smooth Sliding Pill Tab Switcher (matches Ngam Booking page Active/History pill).
/// - Uses smooth sliding pill (`AnimatedAlign`) when [scrollable] is false.
/// - Uses horizontal scrolling pill chips inside the same outer capsule when [scrollable] is true.
class GlassPillTabBar extends StatelessWidget {
  final List<GlassPillTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onTap;
  final bool scrollable;
  final bool frosted;

  const GlassPillTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onTap,
    this.scrollable = false,
    this.frosted = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final count = items.length;

    Widget inner;
    if (scrollable) {
      inner = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: List.generate(count, (i) {
            final item = items[i];
            final active = i == selectedIndex;
            return GestureDetector(
              onTap: () => onTap(i),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                height: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: active
                      ? (isDark ? Colors.white.withValues(alpha: 0.15) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: _buildItemContent(item, active, isDark),
              ),
            );
          }),
        ),
      );
    } else {
      final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * selectedIndex / (count - 1));
      inner = Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment(alignX, 0),
            child: FractionallySizedBox(
              widthFactor: count > 0 ? 1.0 / count : 1.0,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.15) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: List.generate(count, (i) {
              final item = items[i];
              final active = i == selectedIndex;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onTap(i),
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: _buildItemContent(item, active, isDark),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      );
    }

    final container = Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: frosted
            ? (isDark
                ? const Color(0xFF0C0C0C).withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.85))
            : (isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.05)),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: inner,
    );

    if (!frosted) return container;

    return ClipRRect(
      borderRadius: BorderRadius.circular(25),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: container,
      ),
    );
  }

  Widget _buildItemContent(GlassPillTabItem item, bool active, bool isDark) {
    final activeColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.55)
        : const Color(0xFF64748B);
    final color = active ? activeColor : inactiveColor;

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (item.icon != null) ...[
          HugeIcon(icon: item.icon, size: 15, color: color),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
        if (item.badgeCount > 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: active ? 0.22 : 0.12)
                  : Colors.black.withValues(alpha: active ? 0.08 : 0.06),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              item.badgeCount > 99 ? '99+' : '${item.badgeCount}',
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
