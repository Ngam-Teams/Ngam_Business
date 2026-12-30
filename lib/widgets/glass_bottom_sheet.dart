import 'dart:ui';
import 'package:flutter/material.dart';
import '../core/theme/ngam_surface_tokens.dart';

/// Liquid Glassmorphism bottom sheet shell for Ngam Business
/// (translucent BackdropFilter blur + luminous rim, full Dark + Light Mode support).
class GlassBottomSheetShell extends StatelessWidget {
  final Widget child;
  final double radius;

  const GlassBottomSheetShell({
    super.key,
    required this.child,
    this.radius = 28.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderRadius = BorderRadius.vertical(top: Radius.circular(radius));
    final baseTheme = Theme.of(context);
    final surfaceFill = isDark
        ? const Color(0xFF141418).withValues(alpha: 0.72)
        : Colors.white.withValues(alpha: 0.80);
    final fieldFill = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.045);

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: surfaceFill,
            borderRadius: borderRadius,
            border: Border(
              top: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.80),
                width: 1.0,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.12),
                blurRadius: 24,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Theme(
            data: baseTheme.copyWith(
              cardColor: fieldFill,
              inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
                filled: true,
                fillColor: fieldFill,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  backgroundColor: fieldFill,
                  side: BorderSide(
                    color: NgamSurfaceTokens.divider(isDark),
                    width: 1.0,
                  ),
                ),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Drop-in wrapper untuk `showModalBottomSheet` dengan gaya Liquid Glassmorphism Ngam Business.
Future<T?> showGlassModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
  BoxConstraints? constraints,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    constraints: constraints,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    anchorPoint: anchorPoint,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.30),
    elevation: 0,
    builder: (ctx) => GlassBottomSheetShell(child: builder(ctx)),
  );
}
