import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../core/theme/ngam_surface_tokens.dart';
import 'package:hugeicons/hugeicons.dart';
enum GlassToastType { success, error, warning, info }

/// Global glassmorphic toast helper
void showGlassToast(
  BuildContext context,
  String message, {
  bool isError = false,
  GlassToastType? type,
  Color? customColor,
  Color? color,
  dynamic customIcon,
  dynamic icon,
  bool showIcon = true,
  Duration duration = const Duration(seconds: 3),
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  
  final resolvedType = type ?? (isError ? GlassToastType.error : GlassToastType.success);
  
  final rawColor = customColor ?? color ?? _colorForType(resolvedType);
  final resolvedColor = NgamSurfaceTokens.readableAccent(rawColor, isDark);
  final resolvedIcon = customIcon ?? icon ?? _iconForType(resolvedType);

  ScaffoldMessenger.of(context).removeCurrentSnackBar();

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.transparent,
      duration: duration,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      content: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isDark
                  ? Color.alphaBlend(
                      rawColor.withValues(alpha: 0.18),
                      const Color(0xFF0C0C0C).withValues(alpha: 0.45),
                    )
                  : Color.alphaBlend(
                      resolvedColor.withValues(alpha: 0.10),
                      Colors.white.withValues(alpha: 0.72),
                    ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: resolvedColor.withValues(alpha: isDark ? 0.35 : 0.28),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showIcon) ...[
                  if (resolvedIcon is IconData)
                    Icon(resolvedIcon, color: resolvedColor, size: 20)
                  else if (resolvedIcon is List<List<dynamic>>)
                    HugeIcon(icon: resolvedIcon, color: resolvedColor, size: 20)
                  else
                    HugeIcon(icon: HugeIcons.strokeRoundedInformationCircle, color: resolvedColor, size: 20),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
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

Color _colorForType(GlassToastType type) {
  switch (type) {
    case GlassToastType.success:
      return const Color(0xFF2ECC71);
    case GlassToastType.error:
      return Colors.redAccent;
    case GlassToastType.warning:
      return const Color(0xFFF39C12);
    case GlassToastType.info:
      return const Color(0xFF3498DB);
  }
}

List<List<dynamic>> _iconForType(GlassToastType type) {
  switch (type) {
    case GlassToastType.success:
      return HugeIcons.strokeRoundedCheckmarkCircle02;
    case GlassToastType.error:
      return HugeIcons.strokeRoundedAlertCircle;
    case GlassToastType.warning:
      return HugeIcons.strokeRoundedAlert02;
    case GlassToastType.info:
      return HugeIcons.strokeRoundedInformationCircle;
  }
}
