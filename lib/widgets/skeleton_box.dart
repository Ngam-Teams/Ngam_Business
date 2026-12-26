import 'package:flutter/material.dart';
import '../core/theme/ngam_surface_tokens.dart';

/// SkeletonBox provides a smooth, animated shimmer loading placeholder
/// supporting both Dark Mode and Light Mode (Graphite Neutral).
class SkeletonBox extends StatefulWidget {
  final double? width;
  final double? height;
  final BorderRadiusGeometry? borderRadius;
  final Color? baseColor;
  final Color? highlightColor;

  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius,
    this.baseColor,
    this.highlightColor,
  });

  /// Reusable vertical card list skeleton (for Orders, Appointments, Customers, etc.).
  static Widget cardList({
    int count = 5,
    double cardHeight = 104,
    EdgeInsetsGeometry? padding,
  }) {
    return Builder(
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding ?? const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, __) => Container(
            height: cardHeight,
            padding: const EdgeInsets.all(14),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 20,
            ),
            child: Row(
              children: [
                const SkeletonBox(
                  width: 56,
                  height: 56,
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SkeletonBox(width: 160, height: 14),
                      const SizedBox(height: 8),
                      const SkeletonBox(width: 110, height: 11),
                      const SizedBox(height: 8),
                      Row(
                        children: const [
                          SkeletonBox(width: 68, height: 10),
                          SizedBox(width: 10),
                          SkeletonBox(width: 54, height: 10),
                        ],
                      ),
                    ],
                  ),
                ),
                const SkeletonBox(
                  width: 64,
                  height: 24,
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Reusable responsive product grid skeleton (for Product Catalogue / POS).
  static Widget productGrid({
    int count = 8,
    EdgeInsetsGeometry? padding,
  }) {
    return Builder(
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding ?? const EdgeInsets.fromLTRB(16, 76, 16, 96),
          itemCount: count,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: 0.72,
          ),
          itemBuilder: (_, __) => Container(
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: isDark,
              radius: 18,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  flex: 4,
                  child: SkeletonBox(
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: BorderRadius.zero,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: const [
                        SkeletonBox(width: 120, height: 13),
                        SkeletonBox(width: 80, height: 11),
                        SkeletonBox(width: 64, height: 15),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveBorderRadius =
        widget.borderRadius ?? BorderRadius.circular(8);
    final base = widget.baseColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.black.withValues(alpha: 0.06));
    final highlight = widget.highlightColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.18)
            : Colors.black.withValues(alpha: 0.13));

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final progress = _controller.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: effectiveBorderRadius,
            gradient: LinearGradient(
              begin: Alignment(-2.0 + (progress * 4.0), -0.2),
              end: Alignment(-0.5 + (progress * 4.0), 0.2),
              colors: [
                base,
                highlight,
                base,
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}
