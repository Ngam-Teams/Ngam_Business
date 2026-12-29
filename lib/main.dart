import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'core/services/resilient_asset_loader.dart';
import 'package:hugeicons/hugeicons.dart';
// =============================================================================
// main.dart
// Entry point for Ngam Business – Merchant Portal.
// Bootstraps Supabase via .env, wires GoRouter, and applies unified Graphite
// Light & Dark Theme parity with Ngam Customer App.
// =============================================================================

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'core/config/app_env_urls.dart';
import 'core/router/app_router.dart';
import 'core/router/url_strategy.dart';
import 'core/services/app_update_service.dart';
import 'core/services/error_reporter_service.dart';
import 'core/services/network_status_service.dart';
import 'core/services/web_image_recovery.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/ngam_surface_tokens.dart';
import 'core/theme/theme_controller.dart';
import 'features/auth/data/auth_service.dart';
import 'features/settings/data/business_service.dart';
import 'widgets/offline_banner.dart';
import 'widgets/responsive_landscape_scale.dart';
import 'widgets/staging_environment_badge.dart';

class _BizScrollBehavior extends MaterialScrollBehavior {
  const _BizScrollBehavior();

  @override
  Set<ui.PointerDeviceKind> get dragDevices => const {
        ui.PointerDeviceKind.touch,
        ui.PointerDeviceKind.mouse,
        ui.PointerDeviceKind.trackpad,
        ui.PointerDeviceKind.stylus,
        ui.PointerDeviceKind.unknown,
      };
}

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

  // Jalankan EasyLocalization, Theme & .env secara serentak untuk percepatkan permulaan PWA
  await Future.wait([
    EasyLocalization.ensureInitialized(),
    BusinessThemeController.instance.load(),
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

  // Install global production crash/error reporter
  NgamErrorReporter.install();

  // Pre-load business profile from persistent local cache for instant zero-latency UI
  try {
    await BusinessService.loadCachedProfile();
  } catch (e) {
    debugPrint('loadCachedProfile error: $e');
  }

  // Custom error widget so Flutter Web/Desktop never displays a solid grey screen
  ErrorWidget.builder = (FlutterErrorDetails details) {
    final isDark = BusinessThemeController.instance.isDarkEffective;
    return Material(
      color: NgamSurfaceTokens.scaffoldBg(isDark),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(24),
          decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedAlert02, color: Colors.amberAccent, size: 40),
              const SizedBox(height: 12),
              Text(
                'common.component_load_error'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (kDebugMode) ...[
                const SizedBox(height: 8),
                Text(
                  details.exceptionAsString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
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
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: BusinessThemeController.instance,
      builder: (context, themeMode, _) {
        return MaterialApp.router(
          title: AppEnvUrls.isStaging
              ? '[STAGING] Ngam Business'
              : 'Ngam Business',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _BizScrollBehavior(),
          routerConfig: appRouter,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          themeAnimationDuration: Duration.zero,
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
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: StagingEnvironmentBadge(),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
