import 'package:flutter_test/flutter_test.dart';
import 'package:ngam_business/core/config/app_env_urls.dart';

void main() {
  group('AppEnvUrls.resolveIsStaging', () {
    test('compile-time production locks Production even on spoofed staging host', () {
      expect(
        AppEnvUrls.resolveIsStaging(
          compileTimeEnv: 'production',
          dotenvEnv: 'staging',
          isWeb: true,
          webHost: 'staging-business.ngam.dev',
        ),
        isFalse,
      );
    });

    test('compile-time staging resolves Staging on both Web and Native APK', () {
      expect(
        AppEnvUrls.resolveIsStaging(
          compileTimeEnv: 'staging',
          dotenvEnv: null,
          isWeb: false,
          webHost: null,
        ),
        isTrue,
      );
    });

    test('dotenv APP_ENV=staging resolves Staging on Native APK', () {
      expect(
        AppEnvUrls.resolveIsStaging(
          compileTimeEnv: '',
          dotenvEnv: 'staging',
          isWeb: false,
          webHost: null,
        ),
        isTrue,
      );
    });

    test('official staging web hosts resolve Staging', () {
      for (final host in [
        'staging.ngam.dev',
        'staging-business.ngam.dev',
        'staging-teams.ngam.dev',
        'staging-admin.ngam.dev',
        'staging.ngam-business.pages.dev',
        'dev.ngam.pages.dev',
      ]) {
        expect(
          AppEnvUrls.resolveIsStaging(
            compileTimeEnv: '',
            dotenvEnv: null,
            isWeb: true,
            webHost: host,
          ),
          isTrue,
          reason: 'Expected $host to resolve as Staging',
        );
      }
    });

    test('spoofed hosts containing "staging" are rejected and stay Production', () {
      for (final host in [
        'staging.evil.com',
        'staging-business.ngam.dev.evil.com',
        'evil-ngam-business.pages.dev',
        'ngam.dev',
        'business.ngam.dev',
        'localhost',
      ]) {
        expect(
          AppEnvUrls.resolveIsStaging(
            compileTimeEnv: '',
            dotenvEnv: null,
            isWeb: true,
            webHost: host,
          ),
          isFalse,
          reason: 'Expected $host NOT to resolve as Staging',
        );
      }
    });
  });

  group('AppEnvUrls URL builders', () {
    test('storeUrl resolves Staging vs Production accurately', () {
      expect(
        AppEnvUrls.storeUrl(handle: '@homestaysaya', stagingOverride: true),
        'https://staging.ngam.dev/@homestaysaya',
      );
      expect(
        AppEnvUrls.storeUrl(handle: 'homestaysaya', stagingOverride: false),
        'https://ngam.dev/@homestaysaya',
      );
      expect(
        AppEnvUrls.storeUrl(businessId: 'biz-123', stagingOverride: true),
        'https://staging.ngam.dev/store/biz-123',
      );
    });

    test('bookingTicketUrl, queueUrl, receiptUrl, promoUrl switch cleanly', () {
      expect(
        AppEnvUrls.bookingTicketUrl(shareToken: 'abc123', stagingOverride: true),
        'https://staging.ngam.dev/t/abc123',
      );
      expect(
        AppEnvUrls.queueUrl(slugOrId: 'kedai-kopi', stagingOverride: true),
        'https://staging.ngam.dev/q/kedai-kopi',
      );
      expect(
        AppEnvUrls.queueDisplayUrl(slug: 'kedai-kopi', stagingOverride: true),
        'staging.ngam.dev/q/kedai-kopi',
      );
      expect(
        AppEnvUrls.receiptUrl(
          refCode: 'NG-001',
          storeHandleOrId: 'kopi',
          total: 12.5,
          stagingOverride: true,
        ),
        'https://staging.ngam.dev/receipt/NG-001?store=kopi&total=12.50',
      );
      expect(
        AppEnvUrls.promoUrl(code: 'raya10', stagingOverride: false),
        'https://ngam.dev/promo/RAYA10',
      );
    });

    test('businessResetPasswordUrl prevents cross-env and spoofed origins', () {
      // Production rejects staging origin & evil origin
      expect(
        AppEnvUrls.businessResetPasswordUrl(
          stagingOverride: false,
          isWebOverride: true,
          isDebugOverride: false,
          webBaseUri: Uri.parse('https://staging-business.ngam.dev/login'),
        ),
        'https://business.ngam.dev/reset-password',
      );
      expect(
        AppEnvUrls.businessResetPasswordUrl(
          stagingOverride: false,
          isWebOverride: true,
          isDebugOverride: false,
          webBaseUri: Uri.parse('https://evil.com/login'),
        ),
        'https://business.ngam.dev/reset-password',
      );
      // Staging accepts official Cloudflare Pages preview origin
      expect(
        AppEnvUrls.businessResetPasswordUrl(
          stagingOverride: true,
          isWebOverride: true,
          isDebugOverride: false,
          webBaseUri: Uri.parse('https://staging.ngam-business.pages.dev/login'),
        ),
        'https://staging.ngam-business.pages.dev/reset-password',
      );
      // Native APK Staging uses staging-business.ngam.dev
      expect(
        AppEnvUrls.businessResetPasswordUrl(
          stagingOverride: true,
          isWebOverride: false,
          isDebugOverride: false,
        ),
        'https://staging-business.ngam.dev/reset-password',
      );
    });
  });
}
