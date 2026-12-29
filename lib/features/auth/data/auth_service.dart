import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/services/order_alert_service.dart';
import '../../analytics/data/analytics_service.dart';
import '../../loyalty/data/loyalty_service.dart';
import '../../payroll/data/payroll_service.dart';
import '../../queue/data/queue_service.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';

/// AuthService — handles sign in, sign out, and session state.
class AuthService {
  final SupabaseClient _client;

  AuthService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  /// Returns the currently authenticated user, or null.
  get currentUser => _client.auth.currentUser;

  /// Stream of auth state changes.
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// Completely purge all user and business caches, singletons, and active subscriptions.
  static Future<void> cleanSessionData() async {
    try {
      await BusinessService.clearCacheAsync();
    } catch (_) {}
    try {
      OrderAlertService.instance.dispose();
    } catch (_) {}
    try {
      LoyaltyService.reset();
      AnalyticsService.reset();
    } catch (_) {}
    try {
      PayrollService.reset();
    } catch (_) {}
    try {
      QueueService.reset();
    } catch (_) {}
  }

  /// Sign in with email and password.
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    // Purge any stale cache from previous sessions before authenticating
    await cleanSessionData();

    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );

    // Eagerly pre-load the new business profile for the newly signed in merchant
    try {
      await BusinessService(client: _client).getBusinessProfile(forceRefresh: true);
    } catch (e) {
      debugPrint('[AuthService] Error fetching business profile after sign in: $e');
    }
  }

  /// Sign in with Google
  Future<void> signInWithGoogle() async {
    await cleanSessionData();
    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb
          ? AppEnvUrls.businessOAuthRedirectOrigin()
          : 'io.supabase.ngambusiness://login-callback',
    );
  }

  /// Sign in with Apple
  Future<void> signInWithApple() async {
    await cleanSessionData();
    await _client.auth.signInWithOAuth(
      OAuthProvider.apple,
      redirectTo: kIsWeb
          ? AppEnvUrls.businessOAuthRedirectOrigin()
          : 'io.supabase.ngambusiness://login-callback',
    );
  }

  /// Reset password for email
  Future<void> resetPassword(String email) async {
    final redirectUrl = AppEnvUrls.businessResetPasswordUrl();
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: redirectUrl,
    );
  }

  

  /// Request password reset by phone number via server-side Edge Function (PDPA safe: returns masked_email only)
  Future<Map<String, dynamic>> requestPhonePasswordReset(String phone) async {
    try {
      final redirectUrl = AppEnvUrls.businessResetPasswordUrl();
      final res = await _client.functions.invoke(
        'request-phone-password-reset',
        body: {
          'phone': phone.trim(),
          'redirect_to': redirectUrl,
        },
      );
      final data = res.data;
      if (data is Map<String, dynamic>) {
        return data;
      }
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return {'success': false};
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map) {
        return Map<String, dynamic>.from(details);
      }
      debugPrint('[AuthService] FunctionException requestPhonePasswordReset: ${e.status} ${e.details}');
      return {'success': false};
    } catch (e) {
      debugPrint('[AuthService] Error requestPhonePasswordReset: $e');
      return {'success': false};
    }
  }

  /// Legacy alias kept for compatibility — delegates to server-side Edge Function
  Future<Map<String, dynamic>> lookupAccountByPhone(String phone) =>
      requestPhonePasswordReset(phone);

  /// Update password during recovery flow
  Future<void> updateRecoveryPassword(String newPassword) async {
    await _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  /// Sign up a new business user (email + password; store details are completed in /onboarding).
  Future<void> signUp({
    required String email,
    required String password,
    String businessName = '',
    String? businessTypeId,
  }) async {
    final trimmedName = businessName.trim();
    final matchedType = (businessTypeId != null && businessTypeId.trim().isNotEmpty)
        ? BusinessTypeCatalog.findById(businessTypeId.trim())
        : null;

    final redirectUrl = kIsWeb
        ? Uri.base.origin
        : 'io.supabase.ngambusiness://login-callback';

    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: redirectUrl,
      data: {
        if (trimmedName.isNotEmpty) 'business_name': trimmedName,
        if (matchedType != null) 'business_type': matchedType.id,
      },
    );

    if (response.user != null && response.session != null) {
      try {
        await _client.from('user_roles').insert({
          'user_id': response.user!.id,
          'role': 'tenant_admin',
        });
      } catch (_) {}

      try {
        await _client.from('users').insert({
          'id': response.user!.id,
          'role': 'business',
          'user_name': trimmedName.isNotEmpty
              ? trimmedName
              : email.trim().split('@').first,
          'user_email': email.trim(),
        });
      } catch (_) {}

      // Only pre-create a business row if caller explicitly provided a business name.
      // Otherwise the mandatory 4-step /onboarding wizard creates it cleanly.
      if (trimmedName.isNotEmpty) {
        try {
          final dbIndustry = matchedType != null
              ? BusinessTypeCatalog.toDbIndustry(matchedType.id)
              : 'services';
          final bizPayload = <String, dynamic>{
            'owner_user_id': response.user!.id,
            'business_name': trimmedName,
            'business_industry': dbIndustry,
            if (matchedType != null) ...{
              'business_type': matchedType.id,
              'category_group': matchedType.categoryGroup,
              'booking_mode': matchedType.bookingMode,
            },
            'business_registration_number': 'PENDING-REG',
            'status': 'active',
            'platform_fee_percent': 2.00,
          };
          Map<String, dynamic>? createdBiz;
          try {
            createdBiz = await _client.from('businesses').insert(bizPayload).select('id').maybeSingle();
          } catch (_) {
            final fallback = Map<String, dynamic>.from(bizPayload)
              ..remove('business_type')
              ..remove('category_group')
              ..remove('booking_mode');
            createdBiz = await _client.from('businesses').insert(fallback).select('id').maybeSingle();
          }
          final bizId = createdBiz?['id']?.toString();
          if (bizId != null && bizId.isNotEmpty) {
            await BusinessService(client: _client).initDefaultSettings(
              bizId,
              businessTypeId: matchedType?.id,
            );
          }
        } catch (_) {}
      }
    }
  }

  /// Sign out the current user and wipe all session caches.
  Future<void> signOut() async {
    await cleanSessionData();
    await _client.auth.signOut();
  }

  /// Fetch the role of the current user from `user_roles` table.
  /// Returns null if not found or not authenticated.
  Future<String?> fetchUserRole() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    try {
      final response = await _client
          .from('user_roles')
          .select('role')
          .eq('user_id', user.id)
          .maybeSingle();

      return response?['role'] as String?;
    } on PostgrestException {
      return null;
    }
  }

  /// Returns true if the user has a business-facing role (tenant_admin or staff).
  Future<bool> isTenantUser() async {
    final role = await fetchUserRole();
    return role == 'tenant_admin' || role == 'staff';
  }
}
