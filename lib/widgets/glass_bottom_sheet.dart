import 'dart:ui';
import 'package:flutter/material.dart';

/// Bekas glassmorphism rata (tanpa gradient sheen) untuk semua bottom sheet Ngam Business:
/// - Bekas luar: kurang legap (blur 2.0, tint #0B0E1A 0.40, border putih 0.20, radius 28.0)
/// - Elemen dalaman (TextField, label, butang): lebih legap (#141826 0.88) supaya jelas dibaca.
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
    final borderRadius = BorderRadius.vertical(top: Radius.circular(radius));
    final baseTheme = Theme.of(context);
    final fieldFill = const Color(0xFF141826).withValues(alpha: 0.88);
    final buttonFill = const Color(0xFF141826).withValues(alpha: 0.84);

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0E1A).withValues(alpha: 0.24),
            borderRadius: borderRadius,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 20,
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
                labelStyle: const TextStyle(color: Colors.white70),
                hintStyle: const TextStyle(color: Colors.white38),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF42A5F5), width: 1.4),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  backgroundColor: buttonFill,
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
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

/// Drop-in wrapper untuk `showModalBottomSheet` dengan gaya glassmorphism rata Ngam Business.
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
    barrierColor: Colors.black.withValues(alpha: 0.25),
    elevation: 0,
    builder: (ctx) => GlassBottomSheetShell(child: builder(ctx)),
  );
}
