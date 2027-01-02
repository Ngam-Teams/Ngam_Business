import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Ngam-style Smooth Sliding & Finger-Draggable Pill Tab Switcher (iOS-style).
/// - Supports both tap AND horizontal finger-drag across segments with live
///   active-pill tracking and subtle haptic selection ticks.
class GlassPillTabBar extends StatefulWidget {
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
  State<GlassPillTabBar> createState() => _GlassPillTabBarState();
}

class _GlassPillTabBarState extends State<GlassPillTabBar> {
  double? _dragAlignX;
  int? _dragHighlightIndex;

  void _updateDrag(double localDx, double width) {
    final count = widget.items.length;
    if (count <= 1 || width <= 0) return;
    final segWidth = width / count;
    final clampedLeft = (localDx - segWidth / 2).clamp(0.0, width - segWidth);
    final maxTravel = width - segWidth;
    final frac = maxTravel > 0 ? (clampedLeft / maxTravel).clamp(0.0, 1.0) : 0.0;
    final alignX = -1.0 + (2.0 * frac);
    final hoverIdx = (localDx / segWidth).floor().clamp(0, count - 1);

    if (_dragHighlightIndex != hoverIdx) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _dragAlignX = alignX;
      _dragHighlightIndex = hoverIdx;
    });
  }

  void _endDrag() {
    final target = _dragHighlightIndex;
    setState(() {
      _dragAlignX = null;
      _dragHighlightIndex = null;
    });
    if (target != null && target != widget.selectedIndex) {
      widget.onTap(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final count = widget.items.length;
    final effectiveIndex = _dragHighlightIndex ?? widget.selectedIndex;

    Widget inner;
    if (widget.scrollable) {
      inner = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: List.generate(count, (i) {
            final item = widget.items[i];
            final active = i == effectiveIndex;
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTap(i);
              },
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
      final isDragging = _dragAlignX != null;
      final restAlignX =
          count <= 1 ? 0.0 : -1.0 + (2.0 * widget.selectedIndex / (count - 1));
      final alignX = _dragAlignX ?? restAlignX;

      inner = LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _updateDrag(d.localPosition.dx, width),
            onHorizontalDragUpdate: (d) => _updateDrag(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: _endDrag,
            child: Stack(
              children: [
                AnimatedAlign(
                  duration: isDragging
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(alignX, 0),
                  child: FractionallySizedBox(
                    widthFactor: count > 0 ? 1.0 / count : 1.0,
                    heightFactor: 1.0,
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 140),
                      scale: isDragging ? 0.97 : 1.0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: isDragging ? 0.20 : 0.15)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: isDark ? 0.22 : 0.06),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: List.generate(count, (i) {
                    final item = widget.items[i];
                    final active = i == effectiveIndex;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onTap(i);
                        },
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
            ),
          );
        },
      );
    }

    final container = Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: widget.frosted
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

    if (!widget.frosted) return container;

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
