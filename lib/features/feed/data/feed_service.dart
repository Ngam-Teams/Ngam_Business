import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/audit_service.dart';
import '../../../core/services/r2_storage_service.dart';
import '../../settings/data/business_service.dart';
import '../models/feed_post_model.dart';

class FeedService {
  final SupabaseClient _client = Supabase.instance.client;
  final BusinessService _businessService = BusinessService();

  Future<String?> _getBusinessId() async {
    final profile = await _businessService.getBusinessProfile();
    return profile?['id']?.toString();
  }

  /// Dapatkan senarai post kedai mengikut penapis ('all', 'published', 'draft', 'pinned')
  Future<List<FeedPostModel>> getPosts({String filter = 'all'}) async {
    try {
      final businessId = await _getBusinessId();
      if (businessId == null) return [];

      var query = _client
          .from('feed_posts')
          .select()
          .eq('business_id', businessId);

      if (filter == 'published') {
        query = query.eq('status', 'published');
      } else if (filter == 'draft') {
        query = query.eq('status', 'draft');
      } else if (filter == 'pinned') {
        query = query.eq('is_pinned', true);
      }

      final res = await query.order('is_pinned', ascending: false).order('created_at', ascending: false);

      final List<dynamic> data = res as List<dynamic>;
      final List<Map<String, dynamic>> rawMaps =
          data.map((json) => Map<String, dynamic>.from(json as Map)).toList();

      // Selaraskan kiraan komen sebenar daripada jadual feed_comments supaya 100% sama dengan aplikasi Ngam
      final postIds = rawMaps.map((m) => m['id']?.toString() ?? '').where((id) => id.isNotEmpty).toList();
      if (postIds.isNotEmpty) {
        try {
          final commentRows = await _client
              .from('feed_comments')
              .select('id, post_id')
              .inFilter('post_id', postIds);
          final Map<String, int> liveCounts = {};
          for (final r in commentRows) {
            final pid = r['post_id']?.toString() ?? '';
            if (pid.isNotEmpty) {
              liveCounts[pid] = (liveCounts[pid] ?? 0) + 1;
            }
          }
          for (final m in rawMaps) {
            final pid = m['id']?.toString() ?? '';
            if (liveCounts.containsKey(pid)) {
              m['comments_count'] = liveCounts[pid];
            } else {
              m['comments_count'] = 0;
            }
          }
        } catch (_) {}
      }

      return rawMaps.map((json) => FeedPostModel.fromJson(json)).toList();
    } catch (e) {
      debugPrint('[FeedService] Error fetching posts: $e');
      return [];
    }
  }

  /// Ambil senarai muzik aktif daripada Pustaka Muzik Feed (feed_music_tracks)
  Future<List<Map<String, dynamic>>> fetchMusicTracks() async {
    try {
      final rows = await _client
          .from('feed_music_tracks')
          .select()
          .eq('is_active', true)
          .order('use_count', ascending: false)
          .order('created_at', ascending: false)
          .limit(60);
      return (rows as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      debugPrint('[FeedService] fetchMusicTracks notice: $e');
      return [];
    }
  }

  /// Cipta post baharu di feed
  Future<FeedPostModel> createPost({
    required String title,
    String? caption,
    required String mediaUrl,
    String mediaType = 'image',
    String? category,
    String? serviceTag,
    String ctaType = 'queue',
   String ctaText ='AMBIL GILIRAN',
    String status = 'published',
    bool isPinned = false,
    String? musicTrackId,
    String? musicTitle,
    String? musicArtist,
    String? musicAudioUrl,
    int musicStartSeconds = 0,
    int? musicDurationSeconds,
    bool musicMuteOriginal = false,
  }) async {
    final businessId = await _getBusinessId();
    if (businessId == null) {
      throw Exception('Profil perniagaan tidak dijumpai.');
    }

    final parsed = FeedPostModel.parseMediaItems(mediaUrl, mediaType);
    final effectiveMediaType = parsed.isNotEmpty
        ? parsed.first.type
        : (FeedMediaItem.isVideoUrl(mediaUrl) ? 'video' : mediaType);

    final payload = {
      'business_id': businessId,
      'title': title,
      'caption': caption,
      'media_url': mediaUrl,
      'media_type': effectiveMediaType,
      'category': category,
      'service_tag': serviceTag,
      'cta_type': ctaType,
      'cta_text': ctaText,
      'status': status,
      'is_pinned': isPinned,
      if (musicTrackId != null && musicTrackId.isNotEmpty) 'music_track_id': musicTrackId,
      if (musicTitle != null && musicTitle.isNotEmpty) 'music_title': musicTitle,
      if (musicArtist != null && musicArtist.isNotEmpty) 'music_artist': musicArtist,
      if (musicAudioUrl != null && musicAudioUrl.isNotEmpty) 'music_audio_url': musicAudioUrl,
      if (musicStartSeconds > 0) 'music_start_seconds': musicStartSeconds,
      if (musicDurationSeconds != null && musicDurationSeconds > 0) 'music_duration_seconds': musicDurationSeconds,
      'music_mute_original': musicMuteOriginal,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final res = await _client.from('feed_posts').insert(payload).select().single();
    final newPost = FeedPostModel.fromJson(Map<String, dynamic>.from(res));

    // Rekod ke audit log
    await AuditService.log(
      action: 'FEED_POST_CREATED',
      severity: 'info',
      targetType: 'feed_post',
      targetId: newPost.id,
      description: 'Post baharu diterbitkan di Ngam Feed: "$title".',
      metadata: {
        'target_label': title,
        'details': {
          'status': status,
          'media_type': effectiveMediaType,
          if (ctaText.isNotEmpty) 'cta_text': ctaText,
          if (serviceTag != null && serviceTag.trim().isNotEmpty) 'service_tag': serviceTag,
        },
      },
    );

    return newPost;
  }

  /// Kemaskini post sedia ada
  Future<FeedPostModel> updatePost({
    required String postId,
    required String title,
    String? caption,
    required String mediaUrl,
    String mediaType = 'image',
    String? category,
    String? serviceTag,
    String ctaType = 'queue',
   String ctaText ='AMBIL GILIRAN',
    String status = 'published',
    bool? isPinned,
    String? musicTrackId,
    String? musicTitle,
    String? musicArtist,
    String? musicAudioUrl,
    int musicStartSeconds = 0,
    int? musicDurationSeconds,
    bool musicMuteOriginal = false,
    bool updateMusic = false,
  }) async {
    final parsed = FeedPostModel.parseMediaItems(mediaUrl, mediaType);
    final effectiveMediaType = parsed.isNotEmpty
        ? parsed.first.type
        : (FeedMediaItem.isVideoUrl(mediaUrl) ? 'video' : mediaType);

    final Map<String, dynamic> payload = {
      'title': title,
      'caption': caption,
      'media_url': mediaUrl,
      'media_type': effectiveMediaType,
      'category': category,
      'service_tag': serviceTag,
      'cta_type': ctaType,
      'cta_text': ctaText,
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (isPinned != null) {
      payload['is_pinned'] = isPinned;
    }
    if (updateMusic) {
      payload['music_track_id'] = (musicTrackId != null && musicTrackId.isNotEmpty) ? musicTrackId : null;
      payload['music_title'] = (musicTitle != null && musicTitle.isNotEmpty) ? musicTitle : null;
      payload['music_artist'] = (musicArtist != null && musicArtist.isNotEmpty) ? musicArtist : null;
      payload['music_audio_url'] = (musicAudioUrl != null && musicAudioUrl.isNotEmpty) ? musicAudioUrl : null;
      payload['music_start_seconds'] = (musicAudioUrl != null && musicAudioUrl.isNotEmpty) ? musicStartSeconds : 0;
      payload['music_duration_seconds'] = (musicAudioUrl != null && musicAudioUrl.isNotEmpty) ? musicDurationSeconds : null;
      payload['music_mute_original'] = (musicAudioUrl != null && musicAudioUrl.isNotEmpty) ? musicMuteOriginal : false;
    }

    Map<String, dynamic>? before;
    try {
      final row = await _client.from('feed_posts').select().eq('id', postId).maybeSingle();
      if (row != null) before = Map<String, dynamic>.from(row);
    } catch (_) {}

    final res = await _client
        .from('feed_posts')
        .update(payload)
        .eq('id', postId)
        .select()
        .single();

    final updated = FeedPostModel.fromJson(Map<String, dynamic>.from(res));

    final changes = AuditService.computeDiff(before, payload);
    if (changes.isNotEmpty) {
      await AuditService.log(
        action: 'FEED_POST_UPDATED',
        severity: 'info',
        targetType: 'feed_post',
        targetId: postId,
        description: 'Post Feed "$title" dikemas kini: ${AuditService.summarizeChanges(changes)}.',
        metadata: {
          'target_label': title,
          'changes': changes,
        },
      );
    }

    return updated;
  }

  /// Padam post dari feed (termasuk pembersihan media R2 secara automatik)
  Future<void> deletePost(String postId, String title) async {
    Map<String, dynamic>? before;
    try {
      final raw = await _client
          .from('feed_posts')
          .select('media_url, thumbnail_url, media_items')
          .eq('id', postId)
          .maybeSingle();
      if (raw != null) before = Map<String, dynamic>.from(raw);
    } catch (_) {}

    await _client.from('feed_posts').delete().eq('id', postId);

    if (before != null) {
      final urls = <String>[];
      for (final k in const ['media_url', 'thumbnail_url']) {
        final v = before[k]?.toString() ?? '';
        if (v.isNotEmpty) urls.add(v);
      }
      final items = before['media_items'];
      if (items is List) {
        for (final item in items) {
          if (item is Map) {
            final u = item['url']?.toString() ?? '';
            if (u.isNotEmpty) urls.add(u);
          } else if (item is String && item.isNotEmpty) {
            urls.add(item);
          }
        }
      }
      if (urls.isNotEmpty) {
        unawaited(R2StorageService().deleteMediaBatch(urls));
      }
    }

    await AuditService.log(
      action: 'FEED_POST_DELETED',
      severity: 'warning',
      targetType: 'feed_post',
      targetId: postId,
      description: 'Post dipadam daripada Ngam Feed: "$title".',
      metadata: {
        'target_label': title,
      },
    );
  }

  /// Pin atau unpin post
  Future<void> togglePin(String postId, bool isPinned, String title) async {
    await _client.from('feed_posts').update({
      'is_pinned': isPinned,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', postId);

    final changes = [
      AuditService.singleChange(
        field: 'is_pinned',
        from: !isPinned,
        to: isPinned,
      ),
    ];

    await AuditService.log(
      action: isPinned ? 'FEED_POST_PINNED' : 'FEED_POST_UNPINNED',
      severity: 'info',
      targetType: 'feed_post',
      targetId: postId,
      description: isPinned
          ? 'Post "$title" disematkan ke bahagian atas feed.'
          : 'Sematan post "$title" ditanggalkan.',
      metadata: {
        'target_label': title,
        'changes': changes,
      },
    );
  }

  /// Statistik keseluruhan post kedai (disegerakkan terus dengan jadual feed_posts & feed_comments Ngam)
  Future<Map<String, int>> getSummaryStats() async {
    try {
      final businessId = await _getBusinessId();
      if (businessId == null) {
        return {
          'totalPosts': 0,
          'publishedCount': 0,
          'draftCount': 0,
          'totalViews': 0,
          'totalLikes': 0,
          'totalComments': 0,
          'totalShares': 0,
        };
      }

      final res = await _client
          .from('feed_posts')
          .select('id, status, views_count, likes_count, comments_count, shares_count')
          .eq('business_id', businessId);

      final List<dynamic> list = res as List<dynamic>;
      final List<String> postIds = [];
      int views = 0;
      int likes = 0;
      int comments = 0;
      int shares = 0;
      int published = 0;
      int draft = 0;

      for (var item in list) {
        final pid = item['id']?.toString() ?? '';
        if (pid.isNotEmpty) postIds.add(pid);
        final st = item['status']?.toString() ?? 'published';
        if (st == 'published') published++;
        if (st == 'draft') draft++;
        views += (item['views_count'] as num?)?.toInt() ?? 0;
        likes += (item['likes_count'] as num?)?.toInt() ?? 0;
        comments += (item['comments_count'] as num?)?.toInt() ?? 0;
        shares += (item['shares_count'] as num?)?.toInt() ?? 0;
      }

      if (postIds.isNotEmpty) {
        try {
          final commentRows = await _client
              .from('feed_comments')
              .select('id')
              .inFilter('post_id', postIds);
          comments = (commentRows as List).length;
        } catch (_) {}
      }

      return {
        'totalPosts': list.length,
        'publishedCount': published,
        'draftCount': draft,
        'totalViews': views,
        'totalLikes': likes,
        'totalComments': comments,
        'totalShares': shares,
      };
    } catch (_) {
      return {
        'totalPosts': 0,
        'publishedCount': 0,
        'draftCount': 0,
        'totalViews': 0,
        'totalLikes': 0,
        'totalComments': 0,
        'totalShares': 0,
      };
    }
  }

  static const String _likedCommentsPrefsKey = 'ngam_biz_liked_feed_comments';

  /// Dapatkan senarai komen & balasan (replies) untuk sesuatu post,
  /// lengkap dengan profil sebenar pengguna Ngam (`public.users`) dan lencana Pemilik Kedai.
  Future<List<Map<String, dynamic>>> getPostComments(String postId) async {
    final profile = await _businessService.getBusinessProfile();
    final String shopName = profile?['business_name']?.toString().trim() ??
        profile?['name']?.toString().trim() ??
        'Kedai Anda';
    final String shopAvatar = profile?['business_logo_url']?.toString().trim() ??
        profile?['logo_url']?.toString().trim() ??
        '';
    final String? ownerUid = _client.auth.currentUser?.id;

    Set<String> localLikedIds = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      localLikedIds =
          (prefs.getStringList(_likedCommentsPrefsKey) ?? const <String>[]).toSet();
    } catch (_) {}

    final dbRes = await _client
        .from('feed_comments')
        .select()
        .eq('post_id', postId)
        .order('created_at', ascending: true)
        .limit(200);

    final Set<String> userIds = {};
    for (final row in dbRes) {
      final uid = row['user_id']?.toString() ?? '';
      if (uid.length > 20) userIds.add(uid);
    }

    final Map<String, Map<String, String>> appProfilesByUid = {};
    if (userIds.isNotEmpty) {
      try {
        final usersRows = await _client
            .from('users')
            .select('id, user_name, user_avatar_url')
            .inFilter('id', userIds.toList());
        for (final u in usersRows) {
          final uid = u['id']?.toString() ?? '';
          if (uid.isNotEmpty) {
            appProfilesByUid[uid] = {
              'name': u['user_name']?.toString().trim() ?? '',
              'avatar': u['user_avatar_url']?.toString().trim() ?? '',
            };
          }
        }
      } catch (_) {}
    }

    final List<Map<String, dynamic>> topLevel = [];
    final Map<String, List<Map<String, dynamic>>> repliesByParent = {};
    final replyRegex = RegExp(
      r'^\[\[REPLY:([^|\]]+)\|([^|\]]*)(?:\|([^\]]*))?\]\]\s*(.*)$',
      dotAll: true,
    );

    for (final row in dbRes) {
      final String rowId = row['id']?.toString() ?? '';
      final String rowUserId = row['user_id']?.toString() ?? '';
      String rawText = row['comment_text']?.toString() ?? '';

      bool hasOwnerTag = false;
      if (rawText.startsWith('[[OWNER]]')) {
        hasOwnerTag = true;
        rawText = rawText.replaceFirst(RegExp(r'^\[\[OWNER\]\]\s*'), '');
      }
      final match = replyRegex.firstMatch(rawText);
      if (match != null && (match.group(3)?.toUpperCase().contains('OWNER') ?? false)) {
        hasOwnerTag = true;
      }

      String userName = row['user_name']?.toString().trim() ?? '';
      String userAvatar = row['user_avatar']?.toString().trim() ?? '';

      final bool isRowMatchingShop = shopName.isNotEmpty &&
          userName.toLowerCase().trim() == shopName.toLowerCase().trim();
      final bool isRowByOwner =
          ownerUid != null && rowUserId.isNotEmpty && rowUserId == ownerUid;
      final bool isOwnerComment = hasOwnerTag || isRowMatchingShop || isRowByOwner;
      final bool isOfficialBrandReply = hasOwnerTag || isRowMatchingShop;

      if (!isOfficialBrandReply &&
          rowUserId.isNotEmpty &&
          appProfilesByUid.containsKey(rowUserId)) {
        final appProf = appProfilesByUid[rowUserId]!;
        if ((appProf['name'] ?? '').isNotEmpty) {
          userName = appProf['name']!;
        }
        userAvatar = appProf['avatar'] ?? '';
      }

      if (userName.isEmpty) {
        userName = isOfficialBrandReply && shopName.isNotEmpty ? shopName : 'Pelanggan Ngam';
      }
      if (isOwnerComment && userAvatar.isEmpty && shopAvatar.isNotEmpty) {
        userAvatar = shopAvatar;
      }

      final int likes = (row['likes_count'] as num?)?.toInt() ?? 0;
      final bool likedByOwner = row['liked_by_owner'] == true;
      final bool isLiked = likedByOwner || localLikedIds.contains(rowId);
      final String createdAt = row['created_at']?.toString() ?? '';

      if (match != null) {
        final String parentId = match.group(1)!.trim();
        final String replyToUser = match.group(2)!.trim();
        String cleanText = match.group(4)!.trim();
        if (cleanText.startsWith('[[OWNER]]')) {
          cleanText = cleanText.replaceFirst(RegExp(r'^\[\[OWNER\]\]\s*'), '');
        }
        repliesByParent.putIfAbsent(parentId, () => []).add({
          'id': rowId,
          'parentId': parentId,
          'userId': rowUserId,
          'user': userName,
          'replyToUser': replyToUser,
          'avatar': userAvatar,
          'text': cleanText,
          'createdAt': createdAt,
          'likes': isLiked && likes == 0 ? 1 : likes,
          'isLiked': isLiked,
          'isOwner': isOwnerComment,
        });
      } else {
        topLevel.add({
          'id': rowId,
          'userId': rowUserId,
          'user': userName,
          'avatar': userAvatar,
          'text': rawText,
          'createdAt': createdAt,
          'likes': isLiked && likes == 0 ? 1 : likes,
          'isLiked': isLiked,
          'isOwner': isOwnerComment,
          'replies': <Map<String, dynamic>>[],
        });
      }
    }

    for (final c in topLevel) {
      final cid = c['id'].toString();
      if (repliesByParent.containsKey(cid)) {
        c['replies'] = repliesByParent[cid]!;
      }
    }

    final matchedParentIds = topLevel.map((c) => c['id'].toString()).toSet();
    for (final entry in repliesByParent.entries) {
      if (!matchedParentIds.contains(entry.key)) {
        for (final orphan in entry.value) {
          topLevel.add({
            ...orphan,
            'replies': <Map<String, dynamic>>[],
          });
        }
      }
    }

    return topLevel.reversed.toList();
  }

  /// Hantar komen atau balasan rasmi sebagai Pemilik Kedai (Owner)
  Future<Map<String, dynamic>> postOwnerComment({
    required String postId,
    required String text,
    String? parentCommentId,
    String? replyToUser,
  }) async {
    final profile = await _businessService.getBusinessProfile();
    final String shopName = profile?['business_name']?.toString().trim() ??
        profile?['name']?.toString().trim() ??
        'Kedai Ngam';
    final String shopAvatar = profile?['business_logo_url']?.toString().trim() ??
        profile?['logo_url']?.toString().trim() ??
        '';
    final String? ownerUid = _client.auth.currentUser?.id;

    final bool isReply = parentCommentId != null && parentCommentId.isNotEmpty;
    final String payloadText = isReply
        ? '[[REPLY:$parentCommentId|${replyToUser ?? ""}|OWNER]] $text'
        : '[[OWNER]] $text';

    final inserted = await _client
        .from('feed_comments')
        .insert({
          'post_id': postId,
          'user_id': ownerUid,
          'user_name': shopName,
          'user_avatar': shopAvatar,
          'comment_text': payloadText,
        })
        .select()
        .single();

    return Map<String, dynamic>.from(inserted as Map);
  }

  /// Kemas kini kiraan sukaan (like) pada komen secara atomik melalui RPC (selamat RLS)
  Future<void> toggleLikeComment(
    String commentId,
    int newLikes, {
    bool nowLiked = true,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list =
          (prefs.getStringList(_likedCommentsPrefsKey) ?? const <String>[]).toSet();
      if (nowLiked) {
        list.add(commentId);
      } else {
        list.remove(commentId);
      }
      await prefs.setStringList(_likedCommentsPrefsKey, list.toList());
    } catch (_) {}

    try {
      await _client.rpc(
        'toggle_feed_comment_like',
        params: {
          'p_comment_id': commentId,
          'p_delta': nowLiked ? 1 : -1,
          'p_is_owner': true,
        },
      );
    } catch (_) {
      try {
        await _client
            .from('feed_comments')
            .update({'likes_count': newLikes})
            .eq('id', commentId);
      } catch (e) {
        debugPrint('[FeedService] toggleLikeComment error: $e');
      }
    }
  }

  /// Padam komen beserta balasannya secara cascade melalui RPC (elak orphan reply)
  Future<void> deleteComment(String commentId) async {
    try {
      await _client.rpc(
        'delete_feed_comment_cascade',
        params: {'p_comment_id': commentId},
      );
    } catch (_) {
      await _client.from('feed_comments').delete().eq('id', commentId);
    }
  }
}
