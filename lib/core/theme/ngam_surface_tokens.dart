import 'package:flutter/material.dart';

/// Shared surface & text color tokens for Ngam Business (Graphite Neutral — IG/X style).
///
/// Regular content cards use pure layered surface shades with 0% outer border
/// and zero GPU blur. Floating chrome (Bottom Navbar, Floating Top Header,
/// Top Nav Buttons, Floating Action Bars) retain Ngam's signature Liquid Glass
/// (`GlassContainer`).
class NgamSurfaceTokens {
  NgamSurfaceTokens._();

  // Brand & Semantic Colors (consolidated across merchant UI)
  static const Color primary = Color(0xFF2196F3);
  static const Color accent = Color(0xFF42A5F5);
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);

  // Dark Mode (Graphite Neutral)
  static const Color darkScaffold = Color(0xFF0C0C0C);
  static const Color darkCard = Color(0xFF1E1E1E);
  static const Color darkSubCard = Color(0xFF303030);

  // Light Mode (Graphite Neutral — soft neutral grey, easy on the eyes)
  static const Color lightScaffold = Color(0xFFF2F2F7);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightSubCard = Color(0xFFEFEFF4);

  static Color scaffoldBg(bool isDark) => isDark ? darkScaffold : lightScaffold;
  static Color cardBg(bool isDark) => isDark ? darkCard : lightCard;
  static Color subCardBg(bool isDark) => isDark ? darkSubCard : lightSubCard;
  static Color dialogBg(bool isDark) => isDark ? const Color(0xFF1C1C1E) : Colors.white;
  static Color elevatedBg(bool isDark) => isDark ? const Color(0xFF252528) : Colors.white;

  // Convenient short aliases
  static Color scaffold(bool isDark) => scaffoldBg(isDark);
  static Color card(bool isDark) => cardBg(isDark);
  static Color subCard(bool isDark) => subCardBg(isDark);

  // High-contrast neutral text tokens
  static Color textPrimary(bool isDark) =>
      isDark ? Colors.white : const Color(0xFF1C1C1E);
  static Color textSecondary(bool isDark) =>
      isDark ? Colors.white.withValues(alpha: 0.68) : const Color(0xFF636366);
  static Color textMuted(bool isDark) =>
      isDark ? Colors.white.withValues(alpha: 0.45) : const Color(0xFF8E8E93);
  static Color iconMuted(bool isDark) =>
      isDark ? Colors.white.withValues(alpha: 0.58) : const Color(0xFF636366);

  static Color divider(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.07);

  static Color border(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.black.withValues(alpha: 0.08);

  static Color borderStrong(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.16)
      : Colors.black.withValues(alpha: 0.14);

  static Color subtleFill(bool isDark, {double darkAlpha = 0.06, double lightAlpha = 0.045}) =>
      isDark
          ? Colors.white.withValues(alpha: darkAlpha)
          : Colors.black.withValues(alpha: lightAlpha);

  static Color handleColor(bool isDark) =>
      isDark ? Colors.white24 : Colors.black.withValues(alpha: 0.16);

  /// Returns a WCAG-readable shade of bright dark-mode accents when rendered
  /// as text/icons on white/light surfaces in Light Mode.
  static Color readableAccent(Color color, bool isDark) {
    if (isDark) return color;
    final val = color.toARGB32();
    switch (val) {
      case 0xFFF9C80E:
      case 0xFFFBBF24:
      case 0xFFFFB74D:
        return const Color(0xFFB45309); // Deep Amber
      case 0xFF00E5FF:
      case 0xFF00F2FE:
      case 0xFF38BDF8:
        return const Color(0xFF0284C7); // Deep Sky
      case 0xFF44CF6C:
      case 0xFF00E676:
      case 0xFF34D399:
      case 0xFF2DD4BF:
        return const Color(0xFF059669); // Deep Emerald
      case 0xFFE5B9FF:
      case 0xFFA78BFA:
        return const Color(0xFF7C3AED); // Deep Violet
      case 0xFFF472B6:
        return const Color(0xFFDB2777); // Deep Pink
      default:
        return color;
    }
  }

  /// Standard borderless layered card decoration (0% outer border, no blur).
  static BoxDecoration cardDecoration({
    required bool isDark,
    double radius = 22.0,
  }) {
    return BoxDecoration(
      color: cardBg(isDark),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: isDark
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.045),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
    );
  }

  /// Standard borderless sub-card / inner tile decoration.
  static BoxDecoration subCardDecoration({
    required bool isDark,
    double radius = 14.0,
  }) {
    return BoxDecoration(
      color: subCardBg(isDark),
      borderRadius: BorderRadius.circular(radius),
    );
  }
}

extension NgamThemeContext on BuildContext {
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
  Color get ngamScaffold => NgamSurfaceTokens.scaffoldBg(isDarkMode);
  Color get ngamCard => NgamSurfaceTokens.cardBg(isDarkMode);
  Color get ngamSubCard => NgamSurfaceTokens.subCardBg(isDarkMode);
  Color get ngamDialog => NgamSurfaceTokens.dialogBg(isDarkMode);
  Color get ngamTextPrimary => NgamSurfaceTokens.textPrimary(isDarkMode);
  Color get ngamTextSecondary => NgamSurfaceTokens.textSecondary(isDarkMode);
  Color get ngamTextMuted => NgamSurfaceTokens.textMuted(isDarkMode);
  Color get ngamIconMuted => NgamSurfaceTokens.iconMuted(isDarkMode);
  Color get ngamBorder => NgamSurfaceTokens.border(isDarkMode);
  Color get ngamDivider => NgamSurfaceTokens.divider(isDarkMode);
}
