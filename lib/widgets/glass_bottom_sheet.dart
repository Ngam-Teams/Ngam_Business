import 'package:flutter/material.dart';
import '../core/theme/ngam_surface_tokens.dart';

/// Clean borderless Graphite Neutral bottom sheet shell for Ngam Business
/// (zero BackdropFilter lag, full Dark + Light Mode support).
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
    final surfaceFill = NgamSurfaceTokens.cardBg(isDark);
    final fieldFill = NgamSurfaceTokens.subCardBg(isDark);

    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        decoration: BoxDecoration(
          color: surfaceFill,
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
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
                borderSide: BorderSide.none,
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
    );
  }
}

/// Drop-in wrapper untuk `showModalBottomSheet` dengan gaya Graphite Neutral Ngam Business.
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
    barrierColor: Colors.black.withValues(alpha: 0.45),
    elevation: 0,
    builder: (ctx) => GlassBottomSheetShell(child: builder(ctx)),
  );
}
