import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/theme/ngam_surface_tokens.dart';
import 'skeleton_box.dart';

// =============================================================================
// StatCard
// Borderless Graphite Neutral KPI card with honest sparkline telemetry,
// dark + light mode support, and zero-overflow metric display.
// =============================================================================

class StatCard extends StatefulWidget {
  final String label;
  final String value;
  final String? subtitle;
  final dynamic icon;
  final Color accentColor;
  final Color? badgeColor;
  final List<double>? sparklineData;
  final VoidCallback? onTap;
  final bool isLoading;

  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    required this.icon,
    this.accentColor = const Color(0xFF42A5F5),
    this.badgeColor,
    this.sparklineData,
    this.onTap,
    this.isLoading = false,
  });

  @override
  State<StatCard> createState() => _StatCardState();
}

class _StatCardState extends State<StatCard> {
  bool _isHovered = false;

  List<double> _resolveSparkline() {
    if (widget.sparklineData != null && widget.sparklineData!.length >= 2) {
      return widget.sparklineData!;
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveAccent =
        NgamSurfaceTokens.readableAccent(widget.accentColor, isDark);
    final effectiveBadgeColor = NgamSurfaceTokens.readableAccent(
      widget.badgeColor ?? widget.accentColor,
      isDark,
    );
    final sparkline = _resolveSparkline();
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final baseCardColor = NgamSurfaceTokens.card(isDark);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(18),
          splashColor: effectiveAccent.withValues(alpha: 0.12),
          highlightColor:
              (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: _isHovered
                  ? Color.alphaBlend(
                      effectiveAccent.withValues(alpha: isDark ? 0.08 : 0.05),
                      baseCardColor,
                    )
                  : baseCardColor,
              borderRadius: BorderRadius.circular(18),
              boxShadow: isDark
                  ? (_isHovered
                      ? [
                          BoxShadow(
                            color: effectiveAccent.withValues(alpha: 0.12),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null)
                  : [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: _isHovered ? 0.08 : 0.04),
                        blurRadius: _isHovered ? 16 : 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cardWidth = constraints.maxWidth;
                final double sparklineWidth =
                    (cardWidth * 0.36).clamp(58.0, 136.0);
                final double sparklineHeight =
                    (sparklineWidth * 0.35).clamp(22.0, 28.0);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Top row: Icon box on left + Status pill badge on right
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6.5),
                          decoration: BoxDecoration(
                            color: effectiveAccent
                                .withValues(alpha: isDark ? 0.15 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: widget.icon is IconData
                              ? Icon(
                                  widget.icon as IconData,
                                  color: effectiveAccent,
                                  size: 16,
                                )
                              : HugeIcon(
                                  icon: widget.icon,
                                  color: effectiveAccent,
                                  size: 16,
                                  strokeWidth: 2.1,
                                ),
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: effectiveBadgeColor
                                  .withValues(alpha: isDark ? 0.14 : 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 4.5,
                                  height: 4.5,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: effectiveBadgeColor,
                                  ),
                                ),
                                const SizedBox(width: 4.5),
                                Text(
                                  widget.subtitle!,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    color: effectiveBadgeColor,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // 2. Middle: Metric Value on left + Honest Sparkline on right
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: widget.isLoading || widget.value == '...'
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 2),
                                  child: SkeletonBox(
                                    width: 75,
                                    height: 20,
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(6)),
                                  ),
                                )
                              : FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    widget.value,
                                    style: TextStyle(
                                      fontSize: 19.5,
                                      fontWeight: FontWeight.w800,
                                      color: primaryText,
                                      letterSpacing: -0.5,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                        ),
                        if (sparkline.length >= 2) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            width: sparklineWidth,
                            height: sparklineHeight,
                            child: CustomPaint(
                              size: Size(sparklineWidth, sparklineHeight),
                              painter: _StatCardSparklinePainter(
                                data: sparkline,
                                color: effectiveAccent,
                                isHovered: _isHovered,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),

                    // 3. Bottom: Metric Label + subtle tap chevron when clickable
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: secondaryText,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        if (widget.onTap != null) ...[
                          const SizedBox(width: 4),
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedArrowRight01,
                            color: _isHovered ? effectiveAccent : secondaryText.withValues(alpha: 0.7),
                            size: 13,
                          ),
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// _StatCardSparklinePainter
// Honest cubic-bezier sparkline: flat muted baseline when all metrics are 0,
// accurate trend line when real non-zero telemetry is present.
// =============================================================================

class _StatCardSparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;
  final bool isHovered;

  _StatCardSparklinePainter({
    required this.data,
    required this.color,
    this.isHovered = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2 || size.width <= 0 || size.height <= 0) return;

    final double minVal = data.reduce(math.min);
    final double maxVal = data.reduce(math.max);
    final bool isFlat = maxVal == minVal;
    final double drawWidth = math.max(1.0, size.width - 4.0);

    // Honest flat baseline when all values are zero or identical (no fake growth wave)
    if (isFlat) {
      final y = maxVal == 0.0 ? size.height * 0.78 : size.height * 0.50;
      final linePaint = Paint()
        ..color = color.withValues(alpha: maxVal == 0.0 ? 0.25 : 0.55)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, y), Offset(drawWidth, y), linePaint);
      canvas.drawCircle(
        Offset(drawWidth, y),
        2.0,
        Paint()..color = color.withValues(alpha: maxVal == 0.0 ? 0.35 : 0.75),
      );
      return;
    }

    final double range = maxVal - minVal;
    final path = Path();
    final fillPath = Path();
    final stepX = drawWidth / (data.length - 1);

    double getY(double val) {
      final normalized = (val - minVal) / range;
      return size.height -
          (normalized * (size.height * 0.70) + (size.height * 0.15));
    }

    final pStart = Offset(0, getY(data[0]));
    path.moveTo(pStart.dx, pStart.dy);
    fillPath.moveTo(0, size.height);
    fillPath.lineTo(pStart.dx, pStart.dy);

    for (int i = 0; i < data.length - 1; i++) {
      final p0 = Offset(i * stepX, getY(data[i]));
      final p1 = Offset((i + 1) * stepX, getY(data[i + 1]));

      final controlPoint1 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p0.dy);
      final controlPoint2 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p1.dy);

      path.cubicTo(
        controlPoint1.dx,
        controlPoint1.dy,
        controlPoint2.dx,
        controlPoint2.dy,
        p1.dx,
        p1.dy,
      );
      fillPath.cubicTo(
        controlPoint1.dx,
        controlPoint1.dy,
        controlPoint2.dx,
        controlPoint2.dy,
        p1.dx,
        p1.dy,
      );
    }

    fillPath.lineTo(drawWidth, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: isHovered ? 0.24 : 0.14),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, drawWidth, size.height))
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    final double strokeWidth = size.width >= 160 ? 2.1 : 1.8;
    final linePaint = Paint()
      ..color = color.withValues(alpha: isHovered ? 0.88 : 0.68)
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, linePaint);

    final lastPoint = Offset(drawWidth, getY(data.last));
    final double dotRadius = size.width >= 160 ? 2.4 : 2.0;
    final double glowRadius = size.width >= 160 ? 4.8 : 3.8;
    canvas.drawCircle(
      lastPoint,
      glowRadius,
      Paint()..color = color.withValues(alpha: 0.30),
    );
    canvas.drawCircle(
      lastPoint,
      dotRadius,
      Paint()..color = color.withValues(alpha: isHovered ? 1.0 : 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _StatCardSparklinePainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.color != color ||
        oldDelegate.isHovered != isHovered;
  }
}
