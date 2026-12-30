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

  final scaffoldMessenger = ScaffoldMessenger.of(context);
  scaffoldMessenger.removeCurrentSnackBar();

  scaffoldMessenger.showSnackBar(
    SnackBar(
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      duration: duration,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      content: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              gradient: isDark
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        rawColor.withValues(alpha: 0.22),
                        rawColor.withValues(alpha: 0.12),
                      ],
                    )
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(
                          resolvedColor.withValues(alpha: 0.12),
                          Colors.white.withValues(alpha: 0.66),
                        ),
                        Color.alphaBlend(
                          resolvedColor.withValues(alpha: 0.06),
                          Colors.white.withValues(alpha: 0.54),
                        ),
                      ],
                    ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: resolvedColor.withValues(alpha: isDark ? 0.42 : 0.34),
                width: 1.3,
              ),
              boxShadow: [
                BoxShadow(
                  color: rawColor.withValues(alpha: isDark ? 0.14 : 0.08),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => scaffoldMessenger.hideCurrentSnackBar(),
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
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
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
