import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/theme/ngam_surface_tokens.dart';

enum GlassToastType { success, error, warning, info }

OverlayEntry? _activeGlassToastEntry;
Timer? _activeGlassToastTimer;

/// Global glassmorphic toast rendered via `rootOverlay: true` so it always
/// floats cleanly above modal bottom sheets and dialogs.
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
  final resolvedType =
      type ?? (isError ? GlassToastType.error : GlassToastType.success);
  final rawColor = customColor ?? color ?? _colorForType(resolvedType);
  final resolvedColor = NgamSurfaceTokens.readableAccent(rawColor, isDark);
  final resolvedIcon = customIcon ?? icon ?? _iconForType(resolvedType);

  _activeGlassToastTimer?.cancel();
  _activeGlassToastEntry?.remove();
  _activeGlassToastEntry = null;

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (overlayCtx) {
      final bottomInset = MediaQuery.viewInsetsOf(overlayCtx).bottom;
      final bottomPad = MediaQuery.paddingOf(overlayCtx).bottom;
      return Positioned(
        left: 20,
        right: 20,
        bottom: (bottomInset > 0 ? bottomInset + 14 : bottomPad + 24),
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: GestureDetector(
                onTap: () {
                  _activeGlassToastTimer?.cancel();
                  if (_activeGlassToastEntry == entry) {
                    _activeGlassToastEntry = null;
                  }
                  if (entry.mounted) entry.remove();
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        gradient: isDark
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.alphaBlend(
                                    rawColor.withValues(alpha: 0.24),
                                    const Color(0xFF141519)
                                        .withValues(alpha: 0.88),
                                  ),
                                  Color.alphaBlend(
                                    rawColor.withValues(alpha: 0.14),
                                    const Color(0xFF141519)
                                        .withValues(alpha: 0.84),
                                  ),
                                ],
                              )
                            : LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.alphaBlend(
                                    resolvedColor.withValues(alpha: 0.12),
                                    Colors.white.withValues(alpha: 0.86),
                                  ),
                                  Color.alphaBlend(
                                    resolvedColor.withValues(alpha: 0.06),
                                    Colors.white.withValues(alpha: 0.80),
                                  ),
                                ],
                              ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: resolvedColor.withValues(
                            alpha: isDark ? 0.45 : 0.36,
                          ),
                          width: 1.3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.36 : 0.12,
                            ),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          if (showIcon) ...[
                            HugeIcon(
                              icon: resolvedIcon,
                              color: resolvedColor,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Text(
                              message,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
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
          ),
        ),
      );
    },
  );

  _activeGlassToastEntry = entry;
  overlay.insert(entry);
  _activeGlassToastTimer = Timer(duration, () {
    if (_activeGlassToastEntry == entry) {
      _activeGlassToastEntry = null;
    }
    if (entry.mounted) {
      entry.remove();
    }
  });
}

Color _colorForType(GlassToastType type) {
  switch (type) {
    case GlassToastType.success:
      return const Color(0xFF10B981);
    case GlassToastType.error:
      return const Color(0xFFEF4444);
    case GlassToastType.warning:
      return const Color(0xFFF59E0B);
    case GlassToastType.info:
      return const Color(0xFF3B82F6);
  }
}

dynamic _iconForType(GlassToastType type) {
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
