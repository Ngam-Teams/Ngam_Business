import 'dart:async';
import '../../../core/services/audit_service.dart';
import '../../../core/services/image_compression_service.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/business_type_catalog.dart';
import '../models/store_readiness.dart';

class BusinessService {
  final SupabaseClient _client;

  // In-flight request deduplication to prevent parallel calls creating race-condition duplicates
  static Future<Map<String, dynamic>?>? _inflightFetch;

  /// True when the most recent network fetch failed/timed out (distinguishes
  /// transient network/JWT errors from a confirmed "no business row exists").
  static bool lastFetchFailed = false;

  // Persistent in-memory cache and notifier for reactive instant UI updates
  static Map<String, dynamic>? _cachedProfile;
  static final ValueNotifier<Map<String, dynamic>?> profileNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);

  static Map<String, dynamic>? get cachedProfile => _cachedProfile;

  static StoreReadinessReport? _cachedReadinessReport;
  static String? _cachedReadinessBizId;

  static StoreReadinessReport? cachedReadinessFor(String? bizId) {
    if (bizId == null || bizId.isEmpty) return null;
    if (_cachedReadinessBizId == bizId) return _cachedReadinessReport;
    return null;
  }

  /// Synchronous first-frame readiness evaluation from cached profile data so
  /// Settings and Home never flash the old visibility container while fetching.
  static StoreReadinessReport evaluateStoreReadinessSync(
    Map<String, dynamic> profile,
  ) {
    final bizId = profile['id']?.toString() ?? '';
    final cached = cachedReadinessFor(bizId);
    if (cached != null) return cached;

    int listingCount = 0;
    final settings = profile['settings'];
    final opHours = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;
    if (opHours != null) {
      if (opHours['rooms'] is List) {
        listingCount += (opHours['rooms'] as List)
            .where((r) => r is Map && r['is_active'] != false)
            .length;
      }
      if (opHours['courts'] is List) {
        listingCount += (opHours['courts'] as List)
            .where((c) => c is Map && c['is_active'] != false)
            .length;
      }
    }
    return StoreReadinessReport.evaluate(
      profile: profile,
      listingCount: listingCount,
    );
  }

  static const String _storageKey = 'cached_business_profile_v1';

  static bool _isCacheForUser(Map<String, dynamic>? prof, String uid) {
    if (prof == null) return false;
    return prof['_cached_for_user_id'] == uid || prof['owner_user_id'] == uid;
  }

  /// Synchronously or eagerly load cached profile from SharedPreferences on app start.
  /// Validates that the cached record strictly matches the currently logged-in user.
  static Future<Map<String, dynamic>?> loadCachedProfile() async {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    if (currentUserId == null) {
      clearCache();
      return null;
    }

    if (_cachedProfile != null) {
      if (_isCacheForUser(_cachedProfile, currentUserId)) {
        return _cachedProfile;
      } else {
        clearCache();
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          if (_isCacheForUser(decoded, currentUserId)) {
            _cachedProfile = decoded;
            profileNotifier.value = decoded;
            return decoded;
          } else {
            // Stale cache from another merchant account. Purge it.
            await prefs.remove(_storageKey);
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading cached profile from prefs: $e');
    }
    return null;
  }

  static Future<void> _saveProfileToCache(Map<String, dynamic> profile) async {
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    if (currentUserId != null) {
      profile['_cached_for_user_id'] = currentUserId;
    }

    _cachedProfile = Map<String, dynamic>.from(profile);
    profileNotifier.value = _cachedProfile;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleanMap = <String, dynamic>{};
      profile.forEach((k, v) {
        if (v is String || v is num || v is bool || v == null || v is List || v is Map) {
          cleanMap[k] = v;
        }
      });
      await prefs.setString(_storageKey, jsonEncode(cleanMap));
    } catch (e) {
      debugPrint('Error saving cached profile to prefs: $e');
    }
  }

  /// Invalidates cached profile & inflight fetch so the next fetch reads fresh
  /// data from Supabase (e.g. after updating `business_settings.operating_hours`).
  static void invalidateCache() {
    _cachedProfile = null;
    _inflightFetch = null;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.remove(_storageKey))
        .catchError((_) => false);
  }

  static void clearCache() {
    _cachedProfile = null;
    _cachedReadinessReport = null;
    _cachedReadinessBizId = null;
    _inflightFetch = null;
    lastFetchFailed = false;
    profileNotifier.value = null;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.remove(_storageKey))
        .catchError((_) => false);
  }

  static Future<void> clearCacheAsync() async {
    _cachedProfile = null;
    _cachedReadinessReport = null;
    _cachedReadinessBizId = null;
    _inflightFetch = null;
    lastFetchFailed = false;
    profileNotifier.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (_) {}
  }

  BusinessService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  /// Generate a clean, URL-safe business handle from a business name (tightly concatenated without hyphens)
  static String generateHandleFromName(String name) {
    String clean = name.trim().toLowerCase();
    // Remove spaces and special characters, rapatkan tanpa sempang
    clean = clean.replaceAll(RegExp(r'[^a-z0-9]+'), '');
    if (clean.length < 3) {
      clean = 'kedai${clean.isEmpty ? "ngam" : clean}';
    }
    if (clean.length > 30) {
      clean = clean.substring(0, 30);
    }
    return clean;
  }

  /// Check if a business handle is available (unique across all businesses)
  Future<bool> isHandleAvailable(String handle, {String? excludeBusinessId}) async {
    final clean = handle.trim().toLowerCase().replaceAll('@', '');
    if (clean.isEmpty) return false;
    try {
      var query = _client
          .from('businesses')
          .select('id')
          .eq('business_handle', clean);

      if (excludeBusinessId != null && excludeBusinessId.isNotEmpty) {
        query = query.neq('id', excludeBusinessId);
      }

      final res = await query.limit(1);
      return (res as List).isEmpty;
    } catch (e) {
      debugPrint('isHandleAvailable error: $e');
      return true; // if column not yet queried or offline
    }
  }

  /// Check if a phone number is available for the current user (allows reusing
  /// the same user's own number across Ngam, Ngam Business & branches, while
  /// blocking numbers already claimed by another user/owner).
  Future<bool> isPhoneAvailable(String phone, {String? excludeBusinessId}) async {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) return false;
    try {
      final params = <String, dynamic>{'p_phone': trimmed};
      if (excludeBusinessId != null && excludeBusinessId.isNotEmpty) {
        params['p_exclude_business_id'] = excludeBusinessId;
      }
      final res = await _client.rpc('is_phone_available', params: params);
      if (res is bool) return res;
      return true;
    } catch (e) {
      debugPrint('isPhoneAvailable error: $e');
      return true; // DB trigger still enforces on write if RPC fails
    }
  }

  /// Clears any stale in-flight fetch lock (e.g., when Android Chrome freezes a
  /// background tab mid-request and drops the TCP socket).
  static void resetInflightFetch() {
    _inflightFetch = null;
  }

  /// Fetch the business record for the currently logged in owner.
  /// Also loads associated business_settings and business_compliance if available.
  /// Returns immediately from local cache if available and matching current user, while refreshing in background.
  Future<Map<String, dynamic>?> getBusinessProfile({bool autoCreate = false, bool forceRefresh = false}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      clearCache();
      return null;
    }

    // Safety check: if existing cache does not match the current user, purge it immediately
    if (_cachedProfile != null && !_isCacheForUser(_cachedProfile, user.id)) {
      clearCache();
    }

    // If cache exists and belongs to current user, and not forcing refresh, return immediately and trigger silent refresh
    if (!forceRefresh && _cachedProfile != null && _isCacheForUser(_cachedProfile, user.id)) {
      if (_inflightFetch == null) {
        _inflightFetch = _doGetBusinessProfile(autoCreate: autoCreate).timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            lastFetchFailed = true;
            return _cachedProfile;
          },
        );
        _inflightFetch!.whenComplete(() => _inflightFetch = null);
      }
      return _cachedProfile;
    }

    if (_inflightFetch != null) {
      try {
        return await _inflightFetch!.timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            _inflightFetch = null;
            lastFetchFailed = true;
            return _cachedProfile;
          },
        );
      } catch (_) {
        _inflightFetch = null;
      }
    }
    _inflightFetch = _doGetBusinessProfile(autoCreate: autoCreate).timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        lastFetchFailed = true;
        return _cachedProfile;
      },
    );
    try {
      return await _inflightFetch!;
    } finally {
      _inflightFetch = null;
    }
  }

  Future<Map<String, dynamic>?> _doGetBusinessProfile({bool autoCreate = true}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      clearCache();
      return null;
    }

    lastFetchFailed = false;

    try {
      // Query businesses for this owner, newest first.
      // If the access token just expired on PWA cold open, refresh session & retry once
      // so an existing onboarded merchant is never misclassified as having 0 businesses.
      dynamic response;
      try {
        response = await _client
            .from('businesses')
            .select()
            .eq('owner_user_id', user.id)
            .order('created_at', ascending: false)
            .timeout(const Duration(seconds: 8));
      } catch (firstErr) {
        debugPrint('[BusinessService] First profile fetch failed ($firstErr); refreshing session & retrying...');
        try {
          await _client.auth.refreshSession().timeout(const Duration(seconds: 5));
        } catch (_) {}
        response = await _client
            .from('businesses')
            .select()
            .eq('owner_user_id', user.id)
            .order('created_at', ascending: false)
            .timeout(const Duration(seconds: 8));
      }

      final list = (response as List).cast<Map<String, dynamic>>();

      if (list.isNotEmpty) {
        final profile = Map<String, dynamic>.from(list.first);

        // Fetch settings if available
        try {
          final settings = await _client
              .from('business_settings')
              .select()
              .eq('business_id', profile['id'])
              .maybeSingle();
          if (settings != null) {
            profile['settings'] = Map<String, dynamic>.from(settings);
          }
        } catch (e) {
          debugPrint('Error fetching business_settings: $e');
        }

        // Fetch compliance if available
        try {
          final compliance = await _client
              .from('business_compliance')
              .select()
              .eq('business_id', profile['id'])
              .maybeSingle();
          if (compliance != null) {
            profile['compliance'] = Map<String, dynamic>.from(compliance);
          }
        } catch (e) {
          debugPrint('Error fetching business_compliance: $e');
        }

        if (profile['business_handle'] == null ||
            (profile['business_handle'] as String).trim().isEmpty) {
          final candidate = generateHandleFromName(profile['business_name'] ?? 'kedai');
          try {
            final available = await isHandleAvailable(candidate, excludeBusinessId: profile['id']);
            final finalHandle = available ? candidate : '$candidate${profile['id'].toString().substring(0, 4)}';
            await _client.from('businesses').update({'business_handle': finalHandle}).eq('id', profile['id']);
            profile['business_handle'] = finalHandle;
          } catch (_) {
            profile['business_handle'] = candidate;
          }
        }

        // Ensure merchant owner exists in public.users so customer <-> business chat FK never fails
        try {
          final existingUser = await _client
              .from('users')
              .select('id')
              .eq('id', user.id)
              .maybeSingle();
          if (existingUser == null) {
            await _client.from('users').insert({
              'id': user.id,
              'role': 'business',
              'user_name': (profile['business_name'] ?? user.email?.split('@').first ?? 'Peniaga Ngam').toString(),
              if (user.email != null) 'user_email': user.email,
              if (profile['business_phone'] != null) 'user_phone': profile['business_phone'].toString(),
              if (profile['business_logo_url'] != null) 'user_avatar_url': profile['business_logo_url'].toString(),
            });
          }
        } catch (_) {}

        await _saveProfileToCache(profile);
        return profile;
      }

      // Check if user is linked as an active team member of a business
      try {
        final memberRes = await _client
            .from('team_members')
            .select('business_id, role, status')
            .or('user_id.eq.${user.id},email.ilike.${user.email ?? ""}')
            .neq('status', 'inactive')
            .limit(1);
        final memberList = memberRes as List;
        if (memberList.isNotEmpty) {
          final linkedBusinessId = memberList.first['business_id'] as String;
          // Auto link user_id if not linked yet
          if (user.email != null && user.email!.isNotEmpty) {
            try {
              await _client
                  .from('team_members')
                  .update({'user_id': user.id, 'status': 'active'})
                  .eq('business_id', linkedBusinessId)
                  .ilike('email', user.email!);
            } catch (_) {}
          }

          final bizRes = await _client
              .from('businesses')
              .select()
              .eq('id', linkedBusinessId)
              .maybeSingle();
          if (bizRes != null) {
            final profile = Map<String, dynamic>.from(bizRes);
            profile['_cached_for_user_id'] = user.id;
            profile['_user_role'] = memberList.first['role'] ?? 'staff';

            try {
              final settings = await _client
                  .from('business_settings')
                  .select()
                  .eq('business_id', profile['id'])
                  .maybeSingle();
              if (settings != null) {
                profile['settings'] = Map<String, dynamic>.from(settings);
              }
            } catch (_) {}

            try {
              final compliance = await _client
                  .from('business_compliance')
                  .select()
                  .eq('business_id', profile['id'])
                  .maybeSingle();
              if (compliance != null) {
                profile['compliance'] = Map<String, dynamic>.from(compliance);
              }
            } catch (_) {}

            await _saveProfileToCache(profile);
            return profile;
          }
        }
      } catch (e) {
        debugPrint('Error checking team_members for user: $e');
      }

      if (!autoCreate) return null;

      // Auto-create initial business only if no business exists
      final businessName = user.userMetadata?['business_name'] ?? 'My Business';
      final cleanName = (businessName as String).trim().isNotEmpty ? businessName.trim() : 'My Business';

      // Double check before insert to prevent race conditions
      final doubleCheck = await _client
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1);

      if ((doubleCheck as List).isNotEmpty) {
        final existingId = doubleCheck.first['id'] as String;
        final existingRecord = await _client.from('businesses').select().eq('id', existingId).single();
        final record = Map<String, dynamic>.from(existingRecord);
        await _saveProfileToCache(record);
        return record;
      }

      final initialHandle = generateHandleFromName(cleanName);
      final metaTypeId = user.userMetadata?['business_type']?.toString().trim();
      final matchedType = (metaTypeId != null && metaTypeId.isNotEmpty)
          ? BusinessTypeCatalog.findById(metaTypeId)
          : null;
      final dbIndustry = matchedType != null
          ? BusinessTypeCatalog.toDbIndustry(matchedType.id)
          : 'services';

      final accountEmail = user.email?.trim();
      Map<String, dynamic>? newProfile;
      final insertPayload = <String, dynamic>{
        'owner_user_id': user.id,
        'business_name': cleanName,
        'business_handle': initialHandle,
        'business_industry': dbIndustry,
        if (accountEmail != null && accountEmail.isNotEmpty)
          'business_email': accountEmail,
        if (matchedType != null) ...{
          'business_type': matchedType.id,
          'category_group': matchedType.categoryGroup,
          'booking_mode': matchedType.bookingMode,
        },
        'business_registration_number': 'PENDING-REG',
        'address_line': '',
        'postcode': '',
        'business_city': '',
        'state': '',
        'business_country': 'Malaysia',
        'status': 'active',
        'platform_fee_percent': 2.00,
      };
      try {
        newProfile = await _client.from('businesses').insert(insertPayload).select().maybeSingle();
      } catch (_) {
        final fallbackPayload = Map<String, dynamic>.from(insertPayload)
          ..remove('business_type')
          ..remove('category_group')
          ..remove('booking_mode');
        newProfile = await _client.from('businesses').insert(fallbackPayload).select().maybeSingle();
      }

      if (newProfile != null) {
        final profile = Map<String, dynamic>.from(newProfile);
        // Initialize default settings row with smart service modes
        await initDefaultSettings(profile['id'], businessTypeId: matchedType?.id);
        await _saveProfileToCache(profile);
        return profile;
      }

      return null;
    } catch (e) {
      debugPrint('Error in getBusinessProfile: $e');
      lastFetchFailed = true;
      return _isCacheForUser(_cachedProfile, user.id) ? _cachedProfile : null;
    }
  }

  /// Returns the signed-in user's account email (used to auto-prefill business_email).
  String? get currentAccountEmail {
    final email = _client.auth.currentUser?.email?.trim();
    return (email != null && email.isNotEmpty) ? email : null;
  }

  /// Returns all businesses owned by current user (for multi-business owners)
  Future<List<Map<String, dynamic>>> getOwnerBusinesses() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];

    try {
      final response = await _client
          .from('businesses')
          .select()
          .eq('owner_user_id', user.id)
          .order('created_at', ascending: false);

      return (response as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
    } catch (e) {
      debugPrint('Error fetching owner businesses: $e');
      return [];
    }
  }

  /// Create a brand new business profile (Add Business Details).
  /// Checks for duplicates with the same name for this owner to prevent accidental duplicates.
  Future<Map<String, dynamic>> createBusinessProfile({
    required String businessName,
    String? businessHandle,
    String businessIndustry = 'services',
    String? registrationNumber,
    String? sstNumber,
    String? email,
    String? phone,
    String? website,
    String? addressLine,
    String? postcode,
    String? city,
    String? state,
    String? country,
    double? latitude,
    double? longitude,
    String? logoUrl,
    String? coverUrl,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('User not logged in');

    final cleanName = businessName.trim();
    final cleanHandle = (businessHandle != null && businessHandle.trim().isNotEmpty)
        ? businessHandle.trim().toLowerCase().replaceAll('@', '')
        : generateHandleFromName(cleanName);

    // Check if owner already has a business with this exact name
    final existingSameName = await _client
        .from('businesses')
        .select()
        .eq('owner_user_id', user.id)
        .ilike('business_name', cleanName)
        .limit(1);

    final payload = <String, dynamic>{
      'owner_user_id': user.id,
      'business_name': cleanName,
      'business_handle': cleanHandle,
      'business_industry': BusinessTypeCatalog.toDbIndustry(businessIndustry),
      'business_registration_number': registrationNumber?.trim() ?? 'PENDING-REG',
      'address_line': addressLine?.trim() ?? '',
      'postcode': postcode?.trim() ?? '',
      'business_city': city?.trim() ?? '',
      'state': state?.trim() ?? '',
      'business_country': country?.trim() ?? 'Malaysia',
      'status': 'active',
      'is_published': false,
      'platform_fee_percent': 2.00,
    };

    if (sstNumber != null && sstNumber.trim().isNotEmpty) {
      payload['sst_number'] = sstNumber.trim();
    }
    final resolvedEmail = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : (user.email?.trim() ?? '');
    if (resolvedEmail.isNotEmpty) {
      payload['business_email'] = resolvedEmail;
    }
    if (phone != null && phone.trim().isNotEmpty) {
      payload['business_phone'] = phone.trim();
    }
    if (website != null && website.trim().isNotEmpty) {
      payload['business_website'] = website.trim();
    }
    if (latitude != null) payload['latitude'] = latitude;
    if (longitude != null) payload['longitude'] = longitude;
    if (logoUrl != null && logoUrl.trim().isNotEmpty) {
      payload['business_logo_url'] = logoUrl.trim();
    }
    if (coverUrl != null && coverUrl.trim().isNotEmpty) {
      payload['business_cover_url'] = coverUrl.trim();
    }

    if ((existingSameName as List).isNotEmpty) {
      // Business with this name already exists for this owner: alter existing instead of duplicating!
      final existingId = existingSameName.first['id'] as String;
      await updateBusinessProfile(existingId, payload);
      final updated = await _client.from('businesses').select().eq('id', existingId).single();
      return Map<String, dynamic>.from(updated);
    }

    final response = await _client.from('businesses').insert(payload).select().single();
    final newBusiness = Map<String, dynamic>.from(response);

    // Initialize associated settings row
    await initDefaultSettings(newBusiness['id']);
    await _saveProfileToCache(newBusiness);

    return newBusiness;
  }

  /// Update / alter existing business details
  Future<void> updateBusinessProfile(String businessId, Map<String, dynamic> updates) async {
    final sanitized = Map<String, dynamic>.from(updates);
    if (sanitized.containsKey('business_industry') && sanitized['business_industry'] != null) {
      sanitized['business_industry'] = BusinessTypeCatalog.toDbIndustry(sanitized['business_industry'].toString());
    }
    Map<String, dynamic>? before;
    try {
      final raw = await _client.from('businesses').select().eq('id', businessId).maybeSingle();
      if (raw != null) before = Map<String, dynamic>.from(raw);
    } catch (_) {
      if (_cachedProfile != null && _cachedProfile!['id'] == businessId) {
        before = Map<String, dynamic>.from(_cachedProfile!);
      }
    }

    try {
      await _client.from('businesses').update(sanitized).eq('id', businessId);
    } on PostgrestException catch (e) {
      // Zero-downtime fallback if 3-layer taxonomy columns haven't been migrated in DB yet
      final msg = '${e.code ?? ''} ${e.message}';
      final hasTaxonomyCols = sanitized.containsKey('category_group') ||
          sanitized.containsKey('business_type') ||
          sanitized.containsKey('booking_mode');
      if (hasTaxonomyCols && (msg.contains('PGRST204') || msg.contains('42703') || msg.contains('column'))) {
        final fallback = Map<String, dynamic>.from(sanitized)
          ..remove('category_group')
          ..remove('business_type')
          ..remove('booking_mode');
        if (fallback.isNotEmpty) {
          await _client.from('businesses').update(fallback).eq('id', businessId);
        }
      } else {
        rethrow;
      }
    }
    if (_cachedProfile != null && _cachedProfile!['id'] == businessId) {
      final updated = Map<String, dynamic>.from(_cachedProfile!)..addAll(sanitized);
      await _saveProfileToCache(updated);
    }

    final changes = AuditService.computeDiff(before, sanitized);
    if (changes.isNotEmpty) {
      final bizName = (sanitized['business_name'] ?? before?['business_name'] ?? 'Kedai').toString();
      unawaited(AuditService.log(
        action: 'BUSINESS_PROFILE_UPDATED',
        severity: 'info',
        targetType: 'business',
        targetId: businessId,
        description: 'Profil perniagaan "$bizName" dikemas kini: ${AuditService.summarizeChanges(changes)}.',
        metadata: {
          'target_label': bizName,
          'changes': changes,
        },
      ));
    }
  }

  /// Initialize default settings row for a business
  Future<void> initDefaultSettings(String businessId, {String? businessTypeId}) async {
    try {
      final matched = (businessTypeId != null && businessTypeId.isNotEmpty)
          ? BusinessTypeCatalog.findById(businessTypeId)
          : null;
      final rec = BusinessTypeCatalog.recommendedServiceModes(matched?.id);
      final opHours = <String, dynamic>{
        'open_time': '09:00',
        'close_time': '22:00',
        'days': ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
        if (matched != null) ...{
          'business_type': matched.id,
          'category_group': matched.categoryGroup,
          'booking_mode': matched.bookingMode,
          'service_modes': BusinessTypeCatalog.recommendedServiceModeList(matched.id),
          'enable_walkin': rec.walkIn,
          'enable_booking': rec.booking,
          'enable_order': rec.order,
        },
      };
      await _client.from('business_settings').upsert({
        'business_id': businessId,
        'operating_hours': opHours,
        'is_halal': false,
        'total_chairs': 1,
        'slot_duration': 30,
      });
    } catch (e) {
      debugPrint('initDefaultSettings failed: $e');
    }
  }

  /// Save or alter business settings (operating hours, halal, slot duration, chairs)
  Future<void> saveBusinessSettings(String businessId, Map<String, dynamic> settings) async {
    Map<String, dynamic>? before;
    try {
      final raw = await _client
          .from('business_settings')
          .select()
          .eq('business_id', businessId)
          .maybeSingle();
      if (raw != null) before = Map<String, dynamic>.from(raw);
    } catch (_) {}

    try {
      final payload = {
        'business_id': businessId,
        ...settings,
      };
      await _client.from('business_settings').upsert(payload);
    } catch (e) {
      debugPrint('Upsert business_settings failed, trying fallback: $e');
      try {
        final existing = await _client
            .from('business_settings')
            .select('business_id')
            .eq('business_id', businessId)
            .maybeSingle();

        if (existing != null) {
          await _client.from('business_settings').update(settings).eq('business_id', businessId);
        } else {
          await _client.from('business_settings').insert({
            'business_id': businessId,
            ...settings,
          });
        }
      } catch (err) {
        debugPrint('Fallback business_settings failed: $err');
      }
    }

    invalidateCache();

    final changes = AuditService.computeDiff(before, settings);
    if (changes.isNotEmpty) {
      unawaited(AuditService.log(
        action: 'BUSINESS_SETTINGS_UPDATED',
        severity: 'info',
        targetType: 'business_settings',
        targetId: businessId,
        description: 'Tetapan operasi dikemas kini: ${AuditService.summarizeChanges(changes)}.',
        metadata: {
          'target_label': 'Tetapan Operasi',
          'changes': changes,
        },
      ));
    }
  }

  /// Save or alter business compliance & banking info
  Future<void> saveBusinessCompliance(String businessId, Map<String, dynamic> compliance) async {
    Map<String, dynamic>? before;
    try {
      final raw = await _client
          .from('business_compliance')
          .select()
          .eq('business_id', businessId)
          .maybeSingle();
      if (raw != null) before = Map<String, dynamic>.from(raw);
    } catch (_) {}

    try {
      final payload = {
        'business_id': businessId,
        ...compliance,
      };
      await _client.from('business_compliance').upsert(payload);
    } catch (e) {
      debugPrint('Upsert business_compliance failed, trying fallback: $e');
      try {
        final existing = await _client
            .from('business_compliance')
            .select('business_id')
            .eq('business_id', businessId)
            .maybeSingle();

        if (existing != null) {
          await _client.from('business_compliance').update(compliance).eq('business_id', businessId);
        } else {
          await _client.from('business_compliance').insert({
            'business_id': businessId,
            ...compliance,
          });
        }
      } catch (err) {
        debugPrint('Fallback business_compliance failed: $err');
      }
    }

    final changes = AuditService.computeDiff(before, compliance);
    if (changes.isNotEmpty) {
      unawaited(AuditService.log(
        action: 'BUSINESS_COMPLIANCE_UPDATED',
        severity: 'warning',
        targetType: 'business_compliance',
        targetId: businessId,
        description: 'Maklumat SSM / perbankan dikemas kini: ${AuditService.summarizeChanges(changes)}.',
        metadata: {
          'target_label': 'Pematuhan & Bank',
          'changes': changes,
        },
      ));
    }
  }

  /// Save or alter all business details in a unified transaction/flow
  Future<void> saveFullBusinessDetails({
    String? businessId,
    required Map<String, dynamic> businessData,
    Map<String, dynamic>? settingsData,
    Map<String, dynamic>? complianceData,
  }) async {
    String currentBusinessId;

    if (businessId == null || businessId.isEmpty) {
      // Create new business profile (or update if same name already exists)
      final created = await createBusinessProfile(
        businessName: businessData['business_name'] ?? 'My Business',
        businessHandle: businessData['business_handle'],
        businessIndustry: businessData['business_industry'] ?? 'services',
        registrationNumber: businessData['business_registration_number'],
        sstNumber: businessData['sst_number'],
        email: businessData['business_email'],
        phone: businessData['business_phone'],
        website: businessData['business_website'],
        addressLine: businessData['address_line'],
        postcode: businessData['postcode'],
        city: businessData['business_city'],
        state: businessData['state'],
        country: businessData['business_country'],
        latitude: businessData['latitude'],
        longitude: businessData['longitude'],
        logoUrl: businessData['business_logo_url'],
        coverUrl: businessData['business_cover_url'],
      );
      currentBusinessId = created['id'];
    } else {
      // Alter existing business profile
      await updateBusinessProfile(businessId, businessData);
      currentBusinessId = businessId;
    }

    // Save settings if provided
    if (settingsData != null && settingsData.isNotEmpty) {
      await saveBusinessSettings(currentBusinessId, settingsData);
    }

    // Save compliance if provided
    if (complianceData != null && complianceData.isNotEmpty) {
      await saveBusinessCompliance(currentBusinessId, complianceData);
    }
  }

  /// Clean up duplicate businesses with the same name for this owner, keeping the newest one
  Future<int> removeDuplicateBusinesses() async {
    final user = _client.auth.currentUser;
    if (user == null) return 0;

    try {
      final list = await getOwnerBusinesses();
      final seenNames = <String, String>{};
      final duplicateIds = <String>[];

      for (final b in list) {
        final name = (b['business_name'] as String? ?? '').trim().toLowerCase();
        if (name.isEmpty) continue;
        final id = b['id'] as String;

        if (seenNames.containsKey(name)) {
          duplicateIds.add(id);
        } else {
          seenNames[name] = id;
        }
      }

      for (final id in duplicateIds) {
        await _client.from('businesses').delete().eq('id', id);
      }

      return duplicateIds.length;
    } catch (e) {
      debugPrint('Error removing duplicate businesses: $e');
      return 0;
    }
  }

  /// Upload an image to the Supabase Storage bucket 'business-assets' with automatic smart compression
  Future<String?> uploadBusinessImage(String businessId, String folder, XFile file) async {
    try {
      final rawBytes = await file.readAsBytes();

      // Profil pemampatan pintar: 'logos' (512x512) vs 'covers' (1920x1080)
      final type = folder == 'logos'
          ? ImageCompressionType.logo
          : ImageCompressionType.cover;

      final compressed = await ImageCompressionService.compress(
        bytes: rawBytes,
        type: type,
      );

      final fileName = '${businessId}_${DateTime.now().millisecondsSinceEpoch}.${compressed.extension}';
      final path = '$folder/$fileName';

      debugPrint(
        '[ImageCompression] Folder: $folder | Asal: ${compressed.originalSizeFormatted} -> '
        'Mampat: ${compressed.compressedSizeFormatted} (${compressed.reductionPercent.toStringAsFixed(1)}% jimat)',
      );

      await _client.storage.from('business-assets').uploadBinary(
            path,
            compressed.bytes,
            fileOptions: FileOptions(contentType: compressed.mimeType, upsert: true),
          );

      return _client.storage.from('business-assets').getPublicUrl(path);
    } catch (e) {
      debugPrint('uploadBusinessImage error: $e');
      return null;
    }
  }

  /// Evaluates the 6 mandatory Go-Live criteria for a merchant store.
  Future<StoreReadinessReport> evaluateStoreReadiness(
    Map<String, dynamic> profile,
  ) async {
    final bizId = profile['id']?.toString() ?? '';
    int listingCount = 0;

    // 1. Count rooms / courts stored inside business_settings.operating_hours
    final settings = profile['settings'];
    final opHours = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : null;
    if (opHours != null) {
      if (opHours['rooms'] is List) {
        listingCount += (opHours['rooms'] as List)
            .where((r) => r is Map && r['is_active'] != false)
            .length;
      }
      if (opHours['courts'] is List) {
        listingCount += (opHours['courts'] as List)
            .where((c) => c is Map && c['is_active'] != false)
            .length;
      }
    }

    // 2. Also count active items in business_products if needed
    if (listingCount == 0 && bizId.isNotEmpty) {
      try {
        final rows = await _client
            .from('business_products')
            .select('id')
            .eq('shop_id', bizId)
            .eq('is_active', true)
            .limit(1);
        if (rows.isNotEmpty) {
          listingCount += rows.length;
        }
      } catch (e) {
        debugPrint('[BusinessService] evaluateStoreReadiness products check failed: $e');
      }
    }

    final report = StoreReadinessReport.evaluate(
      profile: profile,
      listingCount: listingCount,
    );
    if (bizId.isNotEmpty) {
      _cachedReadinessBizId = bizId;
      _cachedReadinessReport = report;
    }
    return report;
  }

  /// Publishes (Go Live) or unpublishes (Draft) a store on Ngam.
  /// Server-side trigger enforces all mandatory readiness & KYC criteria.
  Future<void> setBusinessPublished(String businessId, bool publish) async {
    final updates = <String, dynamic>{
      'is_published': publish,
      if (publish) 'published_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _client.from('businesses').update(updates).eq('id', businessId);
    await getBusinessProfile(forceRefresh: true);
  }
}
