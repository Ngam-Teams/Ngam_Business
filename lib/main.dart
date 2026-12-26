import 'package:easy_localization/easy_localization.dart';
import 'core/services/resilient_asset_loader.dart';
import 'package:hugeicons/hugeicons.dart';
// =============================================================================
// main.dart
// Entry point for Ngam Business – Merchant Portal.
// Bootstraps Supabase via .env, wires GoRouter, and applies the dark theme.
// =============================================================================

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/router/app_router.dart';
import 'core/router/url_strategy.dart';
import 'core/services/app_update_service.dart';
import 'core/services/network_status_service.dart';
import 'core/services/web_image_recovery.dart';
import 'core/utils/pwa_theme_bridge.dart';
import 'features/auth/data/auth_service.dart';
import 'features/settings/data/business_service.dart';
import 'widgets/offline_banner.dart';
import 'widgets/responsive_landscape_scale.dart';

AppLifecycleListener? _bizLifecycleListener;
DateTime? _bizLastPausedAt;

void _handleBizAppResumed() {
  WebImageRecovery.notifyAppResumed();
  BusinessService.resetInflightFetch();

  final pausedAt = _bizLastPausedAt;
  _bizLastPausedAt = null;
  if (pausedAt == null) return;
  final awaySeconds = DateTime.now().difference(pausedAt).inSeconds;
  if (awaySeconds < 10) return;

  // Recover from Chrome/Android tab suspension (stale JWT or dead WebSocket)
  try {
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session != null) {
      final expiresAt = session.expiresAt ?? 0;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (expiresAt - nowSec < 120) {
        client.auth
            .refreshSession()
            .timeout(const Duration(seconds: 6))
            .catchError((_) => AuthResponse());
      }
    }
    if (awaySeconds >= 20) {
      client.realtime.disconnect();
      client.realtime.connect();
    }
  } catch (e) {
    debugPrint('[NgamBusiness] Resume socket recovery skipped: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  applyAppThemeOverlay(true);
  PaintingBinding.instance.imageCache.maximumSize = 400;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 * 1024 * 1024;
  _bizLifecycleListener ??= AppLifecycleListener(
    onPause: () => _bizLastPausedAt = DateTime.now(),
    onHide: () => _bizLastPausedAt = DateTime.now(),
    onResume: _handleBizAppResumed,
  );
  setCleanUrlStrategy();
  AppUpdateService.getAppVersion();
  NetworkStatusService.instance.initialize();

  // Jalankan EasyLocalization & .env secara serentak untuk percepatkan permulaan PWA
  await Future.wait([
    EasyLocalization.ensureInitialized(),
    dotenv.load(fileName: '.env').catchError((_) {}),
  ]);

  final String url = dotenv.env['SUPABASE_URL'] ?? 'https://rsueaoglsdxhzpupjljd.supabase.co';
  final String key = dotenv.env['SUPABASE_ANON_KEY'] ?? 'sb_publishable_qP4whY5B6wxIasWOVGoPCw_vrhOXj_J';

  try {
    await Supabase.initialize(
      url: url,
      publishableKey: key,
    );

    // Listen for auth events globally
    Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.passwordRecovery) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          appRouter.go('/reset-password');
        });
      } else if (data.event == AuthChangeEvent.signedOut) {
        AuthService.cleanSessionData();
      }
    });
  } catch (e) {
    debugPrint('Supabase init error: $e');
  }

  // Pre-load business profile from persistent local cache for instant zero-latency UI
  try {
    await BusinessService.loadCachedProfile();
  } catch (e) {
    debugPrint('loadCachedProfile error: $e');
  }

  // Custom error widget so Flutter Web/Desktop never displays a solid grey screen
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: const Color(0xFF10121D),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedAlert02, color: Colors.amberAccent, size: 40),
              const SizedBox(height: 12),
              const Text(
                'Ralat Memuatkan Komponen',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                details.exceptionAsString(),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11.5),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  };

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ms')],
      path: 'assets/translations',
      assetLoader: const ResilientAssetLoader(),
      fallbackLocale: const Locale('ms'),
      startLocale: const Locale('ms'),
      useOnlyLangCode: true,
      child: const NgamBusinessApp(),
    ),
  );
}

class NgamBusinessApp extends StatelessWidget {
  const NgamBusinessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: (kIsWeb && Uri.base.host.contains('staging'))
          ? '[STAGING] Ngam Business'
          : 'Ngam Business',
      debugShowCheckedModeBanner: false,
      routerConfig: appRouter,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      builder: (context, child) {
        final content = child != null
            ? ResponsiveLandscapeScale(child: child)
            : const SizedBox.shrink();
        return Stack(
          fit: StackFit.expand,
          children: [
            content,
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: OfflineBanner(),
            ),
          ],
        );
      },
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0C0C0C),
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.04),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2196F3),
          brightness: Brightness.dark,
          surface: const Color(0xFF0C0C0C),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0C0C0C),
          foregroundColor: Colors.white,
          elevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: Color(0xFF0C0C0C),
            systemNavigationBarIconBrightness: Brightness.light,
            systemNavigationBarDividerColor: Colors.transparent,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shadowColor: Colors.transparent,
          color: const Color(0xFF1E1E1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        textTheme: GoogleFonts.interTextTheme(
          ThemeData.dark().textTheme,
        ),
        iconTheme: const IconThemeData(color: Colors.white70),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2196F3),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFF333333)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }
}
