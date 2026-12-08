import 'dart:ui';
import 'package:flutter/material.dart';

/// Bekas glassmorphism untuk semua bottom sheet Ngam Business (g1 <-> g2 ditukar 1:1):
/// - Bekas luar (g1 pakai gaya g2): blur 2.0, tint putih 0.05, border putih 0.10, radius 28.0
/// - Elemen dalaman (g2 pakai gaya g1): tint #0B0E1A 0.40, border putih 0.20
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
    final g1Fill = const Color(0xFF0B0E1A).withValues(alpha: 0.40);
    final g1Border = Colors.white.withValues(alpha: 0.20);

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: borderRadius,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.10),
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
              cardColor: g1Fill,
              inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
                filled: true,
                fillColor: g1Fill,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: g1Border, width: 1.0),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  backgroundColor: g1Fill,
                  side: BorderSide(color: g1Border, width: 1.0),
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
