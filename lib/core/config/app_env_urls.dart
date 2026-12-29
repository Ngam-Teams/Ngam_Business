import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Security-hardened, environment-aware URL resolver for the Ngam ecosystem.
///
/// Detection priority (Zero-Trust — never trusts URL query params or storage):
/// 1. Compile-time `--dart-define=APP_ENV=production|staging`
///    (locks Production CI builds so even a reverse-proxy cannot flip modes).
/// 2. Runtime `.env` `APP_ENV=staging|production` (works on Web & Native APK).
/// 3. Strict official Staging Web host allowlist (`staging*.ngam.dev` or
///    Cloudflare Pages preview `*.ngam*.pages.dev`).
/// 4. Safe default: Production (`https://ngam.dev`, `https://business.ngam.dev`).
class AppEnvUrls {
  AppEnvUrls._();

  static const String _compileTimeEnv = String.fromEnvironment('APP_ENV');

  static const String prodCustomerHost = 'ngam.dev';
  static const String prodBusinessHost = 'business.ngam.dev';
  static const String prodTeamsHost = 'teams.ngam.dev';
  static const String prodAdminHost = 'admin.ngam.dev';

  static const String stagingCustomerHost = 'staging.ngam.dev';
  static const String stagingBusinessHost = 'staging-business.ngam.dev';
  static const String stagingTeamsHost = 'staging-teams.ngam.dev';
  static const String stagingAdminHost = 'staging-admin.ngam.dev';

  static const Set<String> _officialProdHosts = {
    prodCustomerHost,
    'www.$prodCustomerHost',
    prodBusinessHost,
    prodTeamsHost,
    prodAdminHost,
  };

  static const Set<String> _officialStagingHosts = {
    stagingCustomerHost,
    stagingBusinessHost,
    stagingTeamsHost,
    stagingAdminHost,
  };

  static final RegExp _officialPagesPreviewHostRegex = RegExp(
    r'^[a-z0-9-]+\.(ngam|ngam-business|ngam-teams|ngam-admin)\.pages\.dev$',
    caseSensitive: false,
  );

  /// Pure, deterministic resolver exposed for unit testing.
  static bool resolveIsStaging({
    required String compileTimeEnv,
    String? dotenvEnv,
    required bool isWeb,
    String? webHost,
  }) {
    final compiled = compileTimeEnv.trim().toLowerCase();
    if (compiled == 'production' || compiled == 'prod') return false;
    if (compiled == 'staging' || compiled == 'dev') return true;

    final runtime = (dotenvEnv ?? '').trim().toLowerCase();
    if (runtime == 'production' || runtime == 'prod') return false;
    if (runtime == 'staging' || runtime == 'dev') return true;

    if (isWeb && webHost != null && webHost.trim().isNotEmpty) {
      return isOfficialStagingHost(webHost);
    }

    return false;
  }

  /// Strict exact-host check for official Ngam Staging domains & Cloudflare Pages previews.
  static bool isOfficialStagingHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return _officialStagingHosts.contains(normalized) ||
        _officialPagesPreviewHostRegex.hasMatch(normalized);
  }

  /// Strict exact-host check for official Ngam Production domains.
  static bool isOfficialProdHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return _officialProdHosts.contains(normalized);
  }

  /// Strict same-environment origin validator (blocks cross-env & spoofed origins).
  static bool isAllowedOriginForEnv(Uri uri, {required bool staging}) {
    if (uri.scheme != 'https') return false;
    return staging
        ? isOfficialStagingHost(uri.host)
        : isOfficialProdHost(uri.host);
  }

  static bool _isLocalhost(String host) {
    final h = host.trim().toLowerCase();
    return h == 'localhost' || h == '127.0.0.1';
  }

  /// Whether the running app is in Staging mode.
  static bool get isStaging {
    String? envValue;
    try {
      if (dotenv.isInitialized) {
        envValue = dotenv.env['APP_ENV'];
      }
    } catch (_) {}

    return resolveIsStaging(
      compileTimeEnv: _compileTimeEnv,
      dotenvEnv: envValue,
      isWeb: kIsWeb,
      webHost: kIsWeb ? Uri.base.host : null,
    );
  }

  // ── Resolved Hosts & Origins ──────────────────────────────────────────────

  static String customerHostFor({required bool staging}) =>
      staging ? stagingCustomerHost : prodCustomerHost;
  static String businessHostFor({required bool staging}) =>
      staging ? stagingBusinessHost : prodBusinessHost;
  static String teamsHostFor({required bool staging}) =>
      staging ? stagingTeamsHost : prodTeamsHost;
  static String adminHostFor({required bool staging}) =>
      staging ? stagingAdminHost : prodAdminHost;

  static String get customerHost => customerHostFor(staging: isStaging);
  static String get customerOrigin => 'https://$customerHost';

  static String get businessHost => businessHostFor(staging: isStaging);
  static String get businessOrigin => 'https://$businessHost';

  static String get teamsHost => teamsHostFor(staging: isStaging);
  static String get teamsOrigin => 'https://$teamsHost';

  static String get adminHost => adminHostFor(staging: isStaging);
  static String get adminOrigin => 'https://$adminHost';

  // ── Semantic URL Builders ─────────────────────────────────────────────────

  static String _cleanHandle(String? raw) =>
      (raw ?? '').trim().replaceFirst(RegExp(r'^@+'), '');

  /// Public customer storefront URL (`https://<customerHost>/@handle` or `/store/<id>`).
  static String storeUrl({
    String? handle,
    String? businessId,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final h = _cleanHandle(handle);
    if (h.isNotEmpty) return 'https://$host/@$h';
    final id = (businessId ?? '').trim();
    if (id.isNotEmpty) return 'https://$host/store/${Uri.encodeComponent(id)}';
    return 'https://$host';
  }

  /// Compact display URL without scheme (`<customerHost>/@handle`).
  static String storeDisplayUrl({
    String? handle,
    String? businessId,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final h = _cleanHandle(handle);
    if (h.isNotEmpty) return '$host/@$h';
    final id = (businessId ?? '').trim();
    if (id.isNotEmpty) return '$host/store/${Uri.encodeComponent(id)}';
    return host;
  }

  /// Public booking pass URL (`https://<customerHost>/t/<token>` or `/bookings`).
  static String bookingTicketUrl({
    String? shareToken,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final token = (shareToken ?? '').trim();
    if (token.isNotEmpty) {
      return 'https://$host/t/${Uri.encodeComponent(token)}';
    }
    return 'https://$host/bookings';
  }

  /// Public queue check-in URL (`https://<customerHost>/q/<slug>`).
  static String queueUrl({
    String? slugOrId,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final id = (slugOrId ?? '').trim();
    if (id.isNotEmpty) return 'https://$host/q/${Uri.encodeComponent(id)}';
    return 'https://$host/q';
  }

  /// Compact queue display URL (`<customerHost>/q/<slug>`).
  static String queueDisplayUrl({
    String? slug,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final clean = (slug ?? '').trim();
    if (clean.isNotEmpty) return '$host/q/$clean';
    return '$host/q';
  }

  /// Digital POS receipt verification URL (`https://<customerHost>/receipt/<refCode>`).
  static String receiptUrl({
    required String refCode,
    String? storeHandleOrId,
    double? total,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final cleanStore = _cleanHandle(storeHandleOrId);
    final params = <String, String>{
      if (cleanStore.isNotEmpty) 'store': cleanStore,
      if (total != null) 'total': total.toStringAsFixed(2),
    };
    return Uri.https(
      host,
      '/receipt/${refCode.trim()}',
      params.isEmpty ? null : params,
    ).toString();
  }

  /// Voucher / promo deep-link URL (`https://<customerHost>/promo/<CODE>`).
  static String promoUrl({
    required String code,
    String? storeHandleOrId,
    bool? stagingOverride,
  }) {
    final host = customerHostFor(staging: stagingOverride ?? isStaging);
    final cleanCode = code.trim().toUpperCase();
    final cleanStore = _cleanHandle(storeHandleOrId);
    return Uri.https(
      host,
      '/promo/$cleanCode',
      cleanStore.isNotEmpty ? {'store': cleanStore} : null,
    ).toString();
  }

  /// Safe Web OAuth redirect origin (never trusts arbitrary/spoofed `Uri.base.origin`).
  static String businessOAuthRedirectOrigin({
    bool? stagingOverride,
    Uri? webBaseUri,
    bool? isWebOverride,
    bool? isDebugOverride,
  }) {
    final staging = stagingOverride ?? isStaging;
    final web = isWebOverride ?? kIsWeb;
    final debug = isDebugOverride ?? kDebugMode;
    final base = webBaseUri ?? (web ? Uri.base : null);
    if (web && base != null) {
      if (isAllowedOriginForEnv(base, staging: staging)) {
        return base.origin;
      }
      if (debug && _isLocalhost(base.host)) {
        return base.origin;
      }
    }
    return 'https://${businessHostFor(staging: staging)}';
  }

  /// Safe password-reset redirect URL for Ngam Business (Web & Native APK).
  static String businessResetPasswordUrl({
    bool? stagingOverride,
    Uri? webBaseUri,
    bool? isWebOverride,
    bool? isDebugOverride,
  }) {
    final origin = businessOAuthRedirectOrigin(
      stagingOverride: stagingOverride,
      webBaseUri: webBaseUri,
      isWebOverride: isWebOverride,
      isDebugOverride: isDebugOverride,
    );
    return '$origin/reset-password';
  }
}
