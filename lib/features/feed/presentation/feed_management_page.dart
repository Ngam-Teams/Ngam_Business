import 'dart:async';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../../widgets/glass_toast.dart';
import '../../../core/services/r2_storage_service.dart';
import '../../../core/services/video_compression_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../data/feed_service.dart';
import '../models/feed_post_model.dart';
import '../../settings/data/business_service.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_popover_menu.dart';
import 'feed_create_page.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_network_image.dart';

/// FeedManagementPage — Ngam Feed & Post Studio (Gaya TikTok & IG Creator).
/// Top header dikekalkan dengan GlassScaffold; susunan video 9:16, tab Siaran/Draf/Statistik,
/// dan metrik disegerakkan terus dengan aplikasi pelanggan Ngam.
class FeedManagementPage extends StatefulWidget {
  const FeedManagementPage({super.key});

  @override
  State<FeedManagementPage> createState() => _FeedManagementPageState();
}

class _FeedManagementPageState extends State<FeedManagementPage> {
  final FeedService _feedService = FeedService();
  final BusinessService _businessService = BusinessService();

  bool _loading = true;
  String _selectedFilter = 'published'; // 'published', 'pinned', 'draft', 'analytics'
  List<FeedPostModel> _posts = [];
  Map<String, int> _stats = {
    'totalPosts': 0,
    'publishedCount': 0,
    'draftCount': 0,
    'totalViews': 0,
    'totalLikes': 0,
    'totalComments': 0,
    'totalShares': 0,
  };
  Map<String, dynamic>? _businessProfile;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _loadInitialData(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadInitialData({bool silent = false}) async {
    if (!silent) {
      setState(() => _loading = true);
    }
    await Future.wait([
      _fetchPosts(),
      _fetchStats(),
      _fetchProfile(),
    ]);
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _fetchPosts() async {
    final effectiveFilter = _selectedFilter == 'analytics' ? 'published' : _selectedFilter;
    final posts = await _feedService.getPosts(filter: effectiveFilter);
    if (_selectedFilter == 'analytics') {
      posts.sort((a, b) => b.viewsCount.compareTo(a.viewsCount));
    }
    if (mounted) {
      setState(() => _posts = posts);
    }
  }

  Future<void> _fetchStats() async {
    final stats = await _feedService.getSummaryStats();
    if (mounted) {
      setState(() => _stats = stats);
    }
  }

  Future<void> _fetchProfile() async {
    final profile = await _businessService.getBusinessProfile();
    if (mounted) {
      setState(() => _businessProfile = profile);
    }
  }

  Future<void> _publishFromDraft(FeedPostModel post) async {
    try {
      await _feedService.updatePost(
        postId: post.id,
        title: post.title,
        caption: post.caption,
        mediaUrl: post.mediaUrl,
        mediaType: post.mediaType,
        category: post.category,
        serviceTag: post.serviceTag,
        ctaType: post.ctaType,
        ctaText: post.ctaText,
        status: 'published',
        isPinned: post.isPinned,
      );
      if (mounted) {
        showGlassToast(context, 'Draf berjaya diterbitkan ke Ngam Feed!', type: GlassToastType.success, color: const Color(0xFF10B981));
        _loadInitialData();
      }
    } catch (e) {
      if (mounted) showGlassToast(context, 'Gagal menerbitkan draf: $e', isError: true);
    }
  }

  Future<void> _togglePin(FeedPostModel post) async {
    final newPinned = !post.isPinned;
    await _feedService.togglePin(post.id, newPinned, post.title);
    if (mounted) {
      showGlassToast(
        context,
        newPinned ? 'Post disematkan ke atas feed!' : 'Sematan post ditanggalkan.',
        customColor: const Color(0xFF8B5CF6),
      );
      _fetchPosts();
    }
  }

  Future<void> _deletePost(FeedPostModel post) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Colors.redAccent),
              const SizedBox(width: 10),
              Text(
                'Padam Post Feed?',
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Adakah anda pasti untuk memadam post "${post.title}"? Tindakan ini tidak boleh diundur.',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ya, Padam'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    await _feedService.deletePost(post.id, post.title);
    if (mounted) {
      showGlassToast(context, 'Post berjaya dipadam.');
      _loadInitialData();
    }
  }

  Future<void> _openCreateOrEditPostDialog({FeedPostModel? existing}) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => FeedCreatePage(
          existing: existing,
          businessCategory: _businessProfile?['category']?.toString() ?? 'services',
        ),
      ),
    );
    if (result == true && mounted) {
      _loadInitialData();
    }
  }

  void _showPhonePreview(FeedPostModel post) {
    showDialog(
      context: context,
      builder: (ctx) => _PhoneMockupPreviewDialog(
        post: post,
        businessProfile: _businessProfile,
        onCommentsUpdated: () => _loadInitialData(silent: true),
      ),
    );
  }

  void _openCommentsSheet(FeedPostModel post) {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _OwnerPostCommentsSheet(
        post: post,
        businessProfile: _businessProfile,
        onCommentsUpdated: () => _loadInitialData(silent: true),
      ),
    );
  }

  Future<void> _generateSamplePost() async {
    setState(() => _loading = true);
    final category = _businessProfile?['category']?.toString().toLowerCase() ?? 'services';

    String sampleTitle;
    String sampleCaption;
    String sampleImage;
    String sampleTag;
    String sampleCta;

    if (category.contains('barber')) {
     sampleTitle ='Low Taper Fade + Beard Sculpting';
      sampleCaption = 'Hasil sentuhan kemas untuk pelanggan tetap kami petang ini. Slot walk-in & giliran dibuka sampai jam 10 malam! #barber #taperfade #ngam';
      sampleImage = 'https://images.unsplash.com/photo-1503951914875-452162b0f3f1?q=80&w=800';
     sampleTag ='Potong + Cuci • RM35 · Buka Hingga 10:00 PM';
     sampleCta ='AMBIL GILIRAN';
    } else if (category.contains('carwash')) {
     sampleTitle ='Nano Coating & Kilauan Cermin Kristal';
      sampleCaption = 'Pakej Nano Wax Coating + Interior Steam Wash promosi khas pertengahan bulan. Hilangkan watermark & bau hapak! #detailing #carwash #ngam';
      sampleImage = 'https://images.unsplash.com/photo-1520340356584-f9917d1eea6f?q=80&w=800';
     sampleTag ='Nano Coating • RM45 · 3 Bay Cucian Aktif';
     sampleCta ='MASUK TERUS';
    } else if (category.contains('cafe') || category.contains('food')) {
     sampleTitle ='Iced Salted Caramel Butter Pecan Latte';
      sampleCaption = 'Port santai untuk buat kerja atau lepak sambil nikmati hidangan panas. Ada high-speed WiFi dan plug di setiap meja! #ngamcafe #kopiroti';
      sampleImage = 'https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?q=80&w=800';
     sampleTag ='Menu Baru Musim Ini • RM14 · Meja Santai';
     sampleCta ='PESAN MENU';
    } else {
     sampleTitle ='Promosi Khas Servis Pantas & Berkualiti';
      sampleCaption = 'Servis berkualiti tinggi dengan jaminan kepuasan pelanggan. Kunjungi cawangan kami hari ini untuk tawaran istimewa! #ngam #promosi';
      sampleImage = 'https://images.unsplash.com/photo-1556742049-0a67c5574f73?q=80&w=800';
      sampleTag = '⭐ Pakej Popular • Harga Berbaloi';
     sampleCta ='AMBIL GILIRAN';
    }

    try {
      await _feedService.createPost(
        title: sampleTitle,
        caption: sampleCaption,
        mediaUrl: sampleImage,
        category: category,
        serviceTag: sampleTag,
        ctaText: sampleCta,
        status: 'published',
        isPinned: true,
      );
      if (mounted) {
        showGlassToast(context, 'Post sampel berjaya dijana!');
        _loadInitialData();
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Gagal menjana post sampel: $e', isError: true);
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 600;

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: isPhone ? 'Feed & Post' : 'Ngam Feed Studio',
      subtitle: 'Video & hantaran promosi',
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedAdd01,
          tooltip: 'Cipta Post',
          onTap: () => _openCreateOrEditPostDialog(),
        ),
      ],
      // Mobile-friendly Floating Action Button for quick thumb tap on phones
      floatingActionButton: isPhone
          ? FloatingActionButton.extended(
              onPressed: () => _openCreateOrEditPostDialog(),
              backgroundColor: const Color(0xFFEC4899),
              elevation: 6,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Colors.white, size: 22),
              label: const Text(
                'Cipta Post',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFFEC4899)))
          : RefreshIndicator(
              onRefresh: _loadInitialData,
              color: const Color(0xFFEC4899),
              backgroundColor: NgamSurfaceTokens.cardBg(isDark),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 68, 16, isPhone ? 90 : 40),
                children: [
                  _buildMetricHeader(isDark),
                  const SizedBox(height: 16),
                  _buildFilterBar(isDark),
                  const SizedBox(height: 16),
                  if (_posts.isEmpty)
                    _buildEmptyState(isDark)
                  else
                    _buildPostsLayout(isDark),
                ],
              ),
            ),
    );
  }

  String _formatCompact(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
    return '$count';
  }

  Widget _buildMetricHeader(bool isDark) {
    final shopName = _businessProfile?['name']?.toString() ?? 'Kedai Ngam Anda';
    final avatarUrl = _businessProfile?['avatar_url']?.toString() ?? '';
    final handle = '@${shopName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}';
    final liveGreen = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? null : NgamSurfaceTokens.cardBg(isDark),
        gradient: isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFEC4899).withValues(alpha: 0.12),
                  const Color(0xFF8B5CF6).withValues(alpha: 0.08),
                  Colors.white.withValues(alpha: 0.03),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFEC4899).withValues(alpha: 0.06),
                  const Color(0xFF8B5CF6).withValues(alpha: 0.04),
                  Colors.white,
                ],
              ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFFEC4899), Color(0xFF00E5FF)]),
                  boxShadow: [
                    BoxShadow(color: const Color(0xFFEC4899).withValues(alpha: 0.3), blurRadius: 12),
                  ],
                ),
                padding: const EdgeInsets.all(2),
                child: ClipOval(
                  child: avatarUrl.isNotEmpty
                      ? NgamNetworkImage(
                          imageUrl: avatarUrl,
                          cacheWidth: 200,
                          fit: BoxFit.cover,
                          preserveTransparentCutout: true,
                          errorBuilder: (_) => _buildAvatarFallback(shopName, isDark),
                        )
                      : _buildAvatarFallback(shopName, isDark),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shopName,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      handle,
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.15 : 0.12),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HugeIcon(icon: HugeIcons.strokeRoundedRefresh, color: liveGreen, size: 11),
                          const SizedBox(width: 4),
                          Text(
                            'Live Sync Ngam App',
                            style: TextStyle(color: liveGreen, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _openCreateOrEditPostDialog(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEC4899),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
                  elevation: 0,
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 18),
                label: const Text('Muat Naik', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: NgamSurfaceTokens.divider(isDark)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _buildTikTokStatCell('Tontonan', _formatCompact(_stats['totalViews'] ?? 0), HugeIcons.strokeRoundedPlay, const Color(0xFF00E5FF), isDark)),
              _buildStatDivider(isDark),
              Expanded(child: _buildTikTokStatCell('Sukaan', _formatCompact(_stats['totalLikes'] ?? 0), HugeIcons.strokeRoundedFavourite, const Color(0xFFEF4444), isDark)),
              _buildStatDivider(isDark),
              Expanded(child: _buildTikTokStatCell('Komen', _formatCompact(_stats['totalComments'] ?? 0), HugeIcons.strokeRoundedMessage01, const Color(0xFFF59E0B), isDark)),
              _buildStatDivider(isDark),
              Expanded(child: _buildTikTokStatCell('Kongsi', _formatCompact(_stats['totalShares'] ?? 0), HugeIcons.strokeRoundedShare08, const Color(0xFF8B5CF6), isDark)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarFallback(String shopName, bool isDark) {
    return Container(
      color: NgamSurfaceTokens.subCardBg(isDark),
      alignment: Alignment.center,
      child: Text(
        shopName.isNotEmpty ? shopName[0].toUpperCase() : 'N',
        style: TextStyle(
          color: NgamSurfaceTokens.textPrimary(isDark),
          fontSize: 20,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildStatDivider(bool isDark) {
    return Container(width: 1, height: 28, color: NgamSurfaceTokens.divider(isDark));
  }

  Widget _buildTikTokStatCell(String label, String value, List<List<dynamic>> icon, Color color, bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(icon: icon, color: NgamSurfaceTokens.readableAccent(color, isDark), size: 12),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilterBar(bool isDark) {
    final pubCount = _stats['publishedCount'] ?? 0;
    final draftCount = _stats['draftCount'] ?? 0;

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: NgamSurfaceTokens.divider(isDark))),
      ),
      child: Row(
        children: [
          _buildTikTokTab(
            label: 'Siaran ($pubCount)',
            value: 'published',
            icon: HugeIcons.strokeRoundedGridView,
            isDark: isDark,
          ),
          _buildTikTokTab(
            label: 'Disemat',
            value: 'pinned',
            icon: HugeIcons.strokeRoundedPin,
            isDark: isDark,
          ),
          _buildTikTokTab(
            label: draftCount > 0 ? 'Draf ($draftCount)' : 'Draf',
            value: 'draft',
            icon: HugeIcons.strokeRoundedLockPassword,
            isDark: isDark,
          ),
          _buildTikTokTab(
            label: 'Statistik',
            value: 'analytics',
            icon: HugeIcons.strokeRoundedChartBarLine,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildTikTokTab({
    required String label,
    required String value,
    required List<List<dynamic>> icon,
    required bool isDark,
  }) {
    final isSelected = _selectedFilter == value;
    return Expanded(
      child: InkWell(
        onTap: () {
          if (_selectedFilter != value) {
            setState(() => _selectedFilter = value);
            _fetchPosts();
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? const Color(0xFFEC4899) : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              HugeIcon(
                icon: icon,
                size: 15,
                color: isSelected
                    ? NgamSurfaceTokens.textPrimary(isDark)
                    : NgamSurfaceTokens.textMuted(isDark),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: isSelected
                        ? NgamSurfaceTokens.textPrimary(isDark)
                        : NgamSurfaceTokens.textMuted(isDark),
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPostsLayout(bool isDark) {
    if (_selectedFilter == 'analytics') {
      return _buildAnalyticsList(isDark);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final crossAxisCount = w >= 1000 ? 5 : (w >= 650 ? 4 : 3);
        final spacing = w >= 650 ? 8.0 : 3.0;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _posts.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childAspectRatio: 9 / 14,
          ),
          itemBuilder: (context, index) => _buildTikTokGridTile(_posts[index], isDark),
        );
      },
    );
  }

  Widget _buildTikTokGridTile(FeedPostModel post, bool isDark) {
    return GestureDetector(
      onTap: () => _showPhonePreview(post),
      child: Container(
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: post.isPinned
                ? const Color(0xFF8B5CF6).withValues(alpha: 0.6)
                : NgamSurfaceTokens.border(isDark),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _FeedPostCardThumbnail(post: post, height: 240),

            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.85),
                    ],
                    stops: const [0.0, 0.25, 0.6, 1.0],
                  ),
                ),
              ),
            ),

            Positioned(
              top: 6,
              left: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (post.isPinned)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEC4899),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Pinned',
                        style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
                      ),
                    )
                  else if (post.isDraft)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'DRAF',
                        style: TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900),
                      ),
                    ),
                ],
              ),
            ),

            Positioned(
              top: 4,
              right: 4,
              child: Builder(
                builder: (btnCtx) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showGlassPopoverMenu(
                    context: context,
                    anchorContext: btnCtx,
                    items: [
                      GlassPopoverMenuItem(
                        icon: HugeIcons.strokeRoundedMessage01,
                        label: 'Komen (${post.commentsCount})',
                        color: const Color(0xFF00E5FF),
                        onTap: () => _openCommentsSheet(post),
                      ),
                      GlassPopoverMenuItem(
                        icon: HugeIcons.strokeRoundedEdit02,
                        label: 'Sunting',
                        onTap: () => _openCreateOrEditPostDialog(existing: post),
                      ),
                      if (post.isDraft)
                        GlassPopoverMenuItem(
                          icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                          label: 'Siarkan Sekarang',
                          color: const Color(0xFF10B981),
                          onTap: () => _publishFromDraft(post),
                        ),
                      GlassPopoverMenuItem(
                        icon: HugeIcons.strokeRoundedPin,
                        label: post.isPinned ? 'Buka Sematan' : 'Sematkan (Pin)',
                        onTap: () => _togglePin(post),
                      ),
                      GlassPopoverMenuItem(
                        icon: HugeIcons.strokeRoundedDelete02,
                        label: 'Padam',
                        color: const Color(0xFFEF5350),
                        onTap: () => _deletePost(post),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: const HugeIcon(icon: HugeIcons.strokeRoundedMoreHorizontal, color: Colors.white, size: 15),
                  ),
                ),
              ),
            ),

            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    post.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedPlay, color: Colors.white, size: 14),
                          const SizedBox(width: 2),
                          Text(
                            _formatCompact(post.viewsCount),
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (post.likesCount > 0) ...[
                            const HugeIcon(icon: HugeIcons.strokeRoundedFavourite, color: Color(0xFFFE2C55), size: 11),
                            const SizedBox(width: 2),
                            Text(
                              _formatCompact(post.likesCount),
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 6),
                          ],
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openCommentsSheet(post),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const HugeIcon(icon: HugeIcons.strokeRoundedMessage01, color: Color(0xFF00E5FF), size: 10.5),
                                  const SizedBox(width: 3),
                                  Text(
                                    _formatCompact(post.commentsCount),
                                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalyticsList(bool isDark) {
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00E5FF), isDark);
    final greenReadable = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF00E5FF).withValues(alpha: isDark ? 0.08 : 0.09),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cyanReadable.withValues(alpha: 0.28)),
          ),
          child: Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkBadge01, color: cyanReadable, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Prestasi sebenar disegerakkan secara langsung daripada tontonan, sukaan & komen pelanggan dalam aplikasi Ngam.',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _posts.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final post = _posts[index];
            final engagement = post.viewsCount > 0
                ? (((post.likesCount + post.commentsCount + post.sharesCount) / post.viewsCount) * 100).toStringAsFixed(1)
                : '0.0';

            return InkWell(
              onTap: () => _showPhonePreview(post),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.045),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 54,
                      height: 76,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _FeedPostCardThumbnail(post: post, height: 76),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            post.title,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${post.ctaSummary} • ${post.formattedDate}',
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              _buildMetricMini(HugeIcons.strokeRoundedPlay, _formatCompact(post.viewsCount), const Color(0xFF00E5FF), isDark),
                              const SizedBox(width: 12),
                              _buildMetricMini(HugeIcons.strokeRoundedFavourite, _formatCompact(post.likesCount), const Color(0xFFEF4444), isDark),
                              const SizedBox(width: 12),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _openCommentsSheet(post),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: _buildMetricMini(
                                    HugeIcons.strokeRoundedMessage01,
                                    '${_formatCompact(post.commentsCount)} Balas',
                                    const Color(0xFFF59E0B),
                                    isDark,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.15 : 0.12),
                                  borderRadius: BorderRadius.circular(100),
                                ),
                                child: Text(
                                  '$engagement% ER',
                                  style: TextStyle(color: greenReadable, fontSize: 10.5, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildMetricMini(List<List<dynamic>> icon, String value, Color color, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HugeIcon(icon: icon, color: NgamSurfaceTokens.readableAccent(color, isDark), size: 13),
        const SizedBox(width: 3),
        Text(
          value,
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(bool isDark) {
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00F2FE), isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFEC4899).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedVideo01,
              color: Color(0xFFEC4899),
              size: 40,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Tiada Post di Ngam Feed Lagi',
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Siarkan gambar & video hasil kerja terbaik kedai anda untuk menarik pelanggan mengambil giliran atau membuat tempahan terus dari feed gaya Reels!',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          // Wrap ensures buttons gracefully stack on small phone screens without RenderFlex overflow
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: () => _openCreateOrEditPostDialog(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEC4899),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 20),
                label: const Text('Cipta Post Baharu', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              OutlinedButton.icon(
                onPressed: _generateSamplePost,
                style: OutlinedButton.styleFrom(
                  foregroundColor: cyanReadable,
                  side: BorderSide(color: cyanReadable.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedSparkles, size: 18),
                label: const Text('Jana Post Sampel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Widget: Thumbnail Post Suapan (Autoplay Poster untuk Video & Foto)
// Menghilangkan masalah thumbnail kosong apabila pos mengandungi video MP4
// =============================================================================
class _FeedPostCardThumbnail extends StatefulWidget {
  final FeedPostModel post;
  final double height;

  const _FeedPostCardThumbnail({
    required this.post,
    required this.height,
  });

  @override
  State<_FeedPostCardThumbnail> createState() => _FeedPostCardThumbnailState();
}

class _FeedPostCardThumbnailState extends State<_FeedPostCardThumbnail> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;

  bool get _isVideo =>
      widget.post.mediaItems.isNotEmpty
          ? widget.post.mediaItems.first.isVideo
          : (widget.post.mediaType == 'video' || FeedMediaItem.isVideoUrl(widget.post.primaryMediaUrl));

  @override
  void initState() {
    super.initState();
    if (_isVideo) {
      _initVideo();
    }
  }

  void _initVideo() {
    try {
      final uri = Uri.tryParse(widget.post.primaryMediaUrl);
      if (uri == null) {
        setState(() => _hasError = true);
        return;
      }
      final c = VideoPlayerController.networkUrl(uri);
      _controller = c;
      c.initialize().then((_) async {
        if (mounted) {
          await c.setVolume(0.0);
          await c.setLooping(true);
          // Berhenti di bingkai pertama sebagai poster pratonton
          await c.pause();
          setState(() => _isInitialized = true);
        }
      }).catchError((err) {
        debugPrint('[PostCardThumbnail] Error: $err');
        if (mounted) {
          setState(() => _hasError = true);
        }
      });
    } catch (_) {
      setState(() => _hasError = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) {
      return Container(
        height: widget.height,
        width: double.infinity,
        color: const Color(0xFF0F0F1A),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_isInitialized && _controller != null)
              SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: _controller!.value.size.width > 0 ? _controller!.value.size.width : 16,
                    height: _controller!.value.size.height > 0 ? _controller!.value.size.height : 9,
                    child: IgnorePointer(child: VideoPlayer(_controller!)),
                  ),
                ),
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Center(
                  child: HugeIcon(icon: _hasError ? HugeIcons.strokeRoundedVideo01 : HugeIcons.strokeRoundedFilm01,
                    color: Colors.white24,
                    size: 38,
                  ),
                ),
              ),

            // Ambient dark vignette
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.75),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),

            // Centered TikTok Play Badge
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF00F2FE).withValues(alpha: 0.7), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00F2FE).withValues(alpha: 0.35),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: const HugeIcon(icon: HugeIcons.strokeRoundedPlay, color: Colors.white, size: 26),
            ),

            // Top right "VIDEO REEL" pill
            Positioned(
              bottom: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEC4899).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(icon: HugeIcons.strokeRoundedVideo01, color: Colors.white, size: 11),
                    SizedBox(width: 4),
                    Text(
                      'VIDEO',
                      style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Otherwise it's an image
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: NgamNetworkImage(
        imageUrl: widget.post.primaryMediaUrl,
        cacheWidth: 600,
        fit: BoxFit.cover,
        placeholderBuilder: (_) => Container(
          color: Colors.white.withValues(alpha: 0.05),
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFEC4899))),
        ),
        errorBuilder: (_) => Container(
          color: const Color(0xFF1E1E2E),
          child: const Center(
            child: HugeIcon(icon: HugeIcons.strokeRoundedImageNotFound01, color: Colors.white38, size: 40),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Dialog: Cipta & Sunting Post Baharu (TikTok Studio Style Uploader)
// Tanpa pautan gambar preset manual — khusus untuk muat naik video/media langsung
// dengan pratonton audio penuh & pemampatan pintar.
// =============================================================================
class _CreateEditPostDialog extends StatefulWidget {
  final FeedPostModel? existing;
  final String businessCategory;
  final VoidCallback onSaved;

  const _CreateEditPostDialog({
    this.existing,
    required this.businessCategory,
    required this.onSaved,
  });

  @override
  State<_CreateEditPostDialog> createState() => _CreateEditPostDialogState();
}

class _CreateEditPostDialogState extends State<_CreateEditPostDialog> {
  final _formKey = GlobalKey<FormState>();
  final FeedService _feedService = FeedService();
  final ImagePicker _picker = ImagePicker();
  final R2StorageService _r2Storage = R2StorageService();
  final VideoCompressionService _compressor = VideoCompressionService();

  late TextEditingController _titleController;
  late TextEditingController _captionController;
  late TextEditingController _serviceTagController;

  String _ctaType = 'queue';
 String _ctaText ='AMBIL GILIRAN';
  String _status = 'published';
  bool _isPinned = false;
  bool _saving = false;

  // Media Upload & Video Preview State (TikTok Studio)
  String _mediaType = 'video';
  XFile? _selectedFile;
  Uint8List? _selectedFileBytes;
  String? _selectedFileName;
  int? _selectedFileSize;
  String? _existingMediaUrl;

  VideoPlayerController? _videoPreviewController;
  bool _isVideoInitializing = false;
  bool _isAudioMuted = false;
  bool _isCompressing = false;
  double _compressProgress = 0.0;
  bool _isUploadingToR2 = false;
  double _uploadProgress = 0.0;

  static const _ctaOptions = [
   (type:'queue', text:'AMBIL GILIRAN', icon: HugeIcons.strokeRoundedTicket01),
   (type:'booking', text:'TEMPAH SLOT', icon: HugeIcons.strokeRoundedCalendar03),
   (type:'menu', text:'PESAN MENU', icon: HugeIcons.strokeRoundedRestaurant01),
   (type:'whatsapp', text:'WHATSAPP KEDAI', icon: HugeIcons.strokeRoundedMessage01),
    (type: 'general', text: '⭐ LAWATI KEDAI', icon: HugeIcons.strokeRoundedStore01),
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    _titleController = TextEditingController(text: p?.title ?? '');
    _captionController = TextEditingController(text: p?.caption ?? '');
    _serviceTagController = TextEditingController(text: p?.serviceTag ?? '');

    if (p != null) {
      _ctaType = p.ctaType;
      _ctaText = p.ctaText;
      _status = p.status;
      _isPinned = p.isPinned;
      _mediaType = p.mediaType;
      _existingMediaUrl = p.mediaUrl;
      if (p.mediaType == 'video') {
        _initExistingVideo(p.mediaUrl);
      }
    }
  }

  void _initExistingVideo(String url) {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) return;
      setState(() => _isVideoInitializing = true);
      final controller = VideoPlayerController.networkUrl(uri);
      controller.initialize().then((_) async {
        if (mounted) {
          await controller.setLooping(true);
          await controller.setVolume(_isAudioMuted ? 0.0 : 1.0);
          try {
            await controller.play();
          } catch (_) {
            await controller.setVolume(0.0);
            _isAudioMuted = true;
            await controller.play();
          }
          setState(() {
            _videoPreviewController = controller;
            _isVideoInitializing = false;
          });
        }
      }).catchError((e) {
        debugPrint('[CreateEditPost] Existing video init error: $e');
        if (mounted) {
          setState(() => _isVideoInitializing = false);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _isVideoInitializing = false);
    }
  }

  @override
  void dispose() {
    _videoPreviewController?.dispose();
    _titleController.dispose();
    _captionController.dispose();
    _serviceTagController.dispose();
    super.dispose();
  }

  Future<void> _pickVideo() async {
    try {
      final XFile? video = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 60),
      );
      if (video == null) return;

      final bytes = await video.readAsBytes();
      final size = bytes.lengthInBytes;

      if (size > 50 * 1024 * 1024) {
        if (mounted) {
          showGlassToast(
            context,
            'Video terlalu besar (${(size / (1024 * 1024)).toStringAsFixed(1)} MB). Sila pilih video bawah 50 MB.',
            isError: true,
          );
        }
        return;
      }

      await _videoPreviewController?.dispose();
      _videoPreviewController = null;

      setState(() {
        _selectedFile = video;
        _selectedFileBytes = bytes;
        _selectedFileName = video.name;
        _selectedFileSize = size;
        _mediaType = 'video';
        _isVideoInitializing = true;
      });

      try {
        final VideoPlayerController controller = kIsWeb
            ? VideoPlayerController.networkUrl(Uri.parse(video.path))
            : VideoPlayerController.networkUrl(Uri.file(video.path));

        await controller.initialize();
        await controller.setLooping(true);
        await controller.setVolume(_isAudioMuted ? 0.0 : 1.0);

        try {
          await controller.play();
        } catch (playErr) {
          debugPrint('[FeedManagement] Web autoplay prevented unmuted, falling back to muted: $playErr');
          await controller.setVolume(0.0);
          _isAudioMuted = true;
          await controller.play();
        }

        if (mounted) {
          setState(() {
            _videoPreviewController = controller;
            _isVideoInitializing = false;
          });
        }
      } catch (err) {
        debugPrint('[FeedManagement] Video preview player init fallback: $err');
        if (mounted) {
          setState(() {
            _isVideoInitializing = false;
          });
        }
      }
    } catch (e) {
      debugPrint('[FeedManagement] Error picking video: $e');
      if (mounted) {
        showGlassToast(context, 'Ralat memilih video: $e', isError: true);
      }
    }
  }

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        maxHeight: 1920,
        imageQuality: 75,
      );
      if (image == null) return;

      final bytes = await image.readAsBytes();
      final size = bytes.lengthInBytes;

      await _videoPreviewController?.dispose();
      _videoPreviewController = null;

      setState(() {
        _selectedFile = image;
        _selectedFileBytes = bytes;
        _selectedFileName = image.name;
        _selectedFileSize = size;
        _mediaType = 'image';
      });
    } catch (e) {
      debugPrint('[FeedManagement] Error picking image: $e');
      if (mounted) {
        showGlassToast(context, 'Ralat memilih gambar: $e', isError: true);
      }
    }
  }

  void _clearSelectedMedia() {
    _videoPreviewController?.dispose();
    setState(() {
      _selectedFile = null;
      _selectedFileBytes = null;
      _selectedFileName = null;
      _selectedFileSize = null;
      _videoPreviewController = null;
      _isVideoInitializing = false;
      _existingMediaUrl = null;
    });
  }

  void _addHashtag(String tag) {
    final current = _captionController.text;
    if (current.contains(tag)) return;
    final prefix = current.isEmpty || current.endsWith(' ') ? '' : ' ';
    _captionController.text = '$current$prefix$tag';
    _captionController.selection = TextSelection.fromPosition(
      TextPosition(offset: _captionController.text.length),
    );
    setState(() {});
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    final hasNewFile = _selectedFileBytes != null && _selectedFileName != null;
    final hasExisting = _existingMediaUrl != null && _existingMediaUrl!.isNotEmpty;

    if (!hasNewFile && !hasExisting) {
      showGlassToast(context, 'Sila muat naik video atau pilih gambar untuk siaran ini!', isError: true);
      return;
    }

    setState(() => _saving = true);
    try {
      String finalMediaUrl = _existingMediaUrl ?? '';

      // Jika fail tempatan dipilih, mampatkan dahulu kemudian muat naik ke Cloudflare R2!
      if (hasNewFile) {
        Uint8List bytesToUpload = _selectedFileBytes!;
        String fileNameToUpload = _selectedFileName!;

        // 1. Pemampatan Video Pintar (720p H.264)
        if (_mediaType == 'video' && _selectedFile != null) {
          setState(() {
            _isCompressing = true;
            _compressProgress = 0.1;
          });

          final compressResult = await _compressor.compressVideo(
            filePath: _selectedFile!.path,
            originalBytes: _selectedFileBytes!,
            onProgress: (p) {
              if (mounted) setState(() => _compressProgress = p);
            },
          );

          bytesToUpload = compressResult.bytes;
          if (mounted) {
            setState(() => _isCompressing = false);
            if (compressResult.reductionPercent > 5) {
              final savedMb = ((compressResult.originalSize - compressResult.compressedSize) / (1024 * 1024)).toStringAsFixed(1);
              showGlassToast(
                context,
                'Video berjaya dimampatkan! Jimat $savedMb MB (${compressResult.reductionPercent.toStringAsFixed(0)}% penjimatan)',
                type: GlassToastType.success,
                color: const Color(0xFF10B981),
              );
            }
          }
        }

        // 2. Muat Naik ke Cloudflare R2
        setState(() {
          _isUploadingToR2 = true;
          _uploadProgress = 0.05;
        });

        final mimeType = _mediaType == 'video' ? 'video/mp4' : 'image/jpeg';
        finalMediaUrl = await _r2Storage.uploadMedia(
          bytes: bytesToUpload,
          fileName: fileNameToUpload,
          folder: _mediaType == 'video' ? 'feed_videos' : 'feed_images',
          mimeType: mimeType,
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p);
          },
        );

        await _compressor.disposeCache();
      }

      if (widget.existing != null) {
        await _feedService.updatePost(
          postId: widget.existing!.id,
          title: _titleController.text.trim(),
          caption: _captionController.text.trim(),
          mediaUrl: finalMediaUrl,
          mediaType: _mediaType,
          category: widget.businessCategory,
          serviceTag: _serviceTagController.text.trim(),
          ctaType: _ctaType,
          ctaText: _ctaText,
          status: _status,
          isPinned: _isPinned,
        );
      } else {
        await _feedService.createPost(
          title: _titleController.text.trim(),
          caption: _captionController.text.trim(),
          mediaUrl: finalMediaUrl,
          mediaType: _mediaType,
          category: widget.businessCategory,
          serviceTag: _serviceTagController.text.trim(),
          ctaType: _ctaType,
          ctaText: _ctaText,
          status: _status,
          isPinned: _isPinned,
        );
      }

      if (mounted) {
        showGlassToast(
          context,
          widget.existing != null
              ? 'Post berjaya dikemas kini!'
              : 'Post berjaya dimuat naik & diterbitkan di Ngam Feed!',
          customColor: const Color(0xFF10B981),
        );
        widget.onSaved();
        Navigator.pop(context);
      }
    } catch (e) {
      final errStr = e.toString();
      String friendlyMsg = 'Ralat: $errStr';
      if (errStr.contains('XMLHttpRequest') || errStr.contains('CORS')) {
        friendlyMsg = 'Ralat CORS Cloudflare R2: Sila pastikan CORS Policy telah disimpan di dashboard Cloudflare R2.';
      } else if (errStr.contains('42501') || errStr.contains('permission denied')) {
        friendlyMsg = 'Ralat Kebenaran Supabase: Sila kemas kini SQL RLS feed_posts dalam Supabase SQL Editor.';
      }
      if (mounted) {
        showGlassToast(context, friendlyMsg, isError: true);
        setState(() {
          _saving = false;
          _isUploadingToR2 = false;
          _isCompressing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00F2FE), isDark);
    final isEdit = widget.existing != null;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 600;

    return Dialog(
      backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
      insetPadding: EdgeInsets.symmetric(
        horizontal: isPhone ? 10 : 24,
        vertical: isPhone ? 12 : 24,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(isPhone ? 20 : 24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 620,
          maxHeight: isPhone ? screenHeight * 0.92 : 780,
        ),
        child: Padding(
          padding: EdgeInsets.all(isPhone ? 16 : 22),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header TikTok Studio
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFEC4899), Color(0xFF00F2FE)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const HugeIcon(icon: HugeIcons.strokeRoundedVideo01, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? 'Kemaskini Post Feed' : 'TikTok Studio: Cipta Post',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: isPhone ? 15.5 : 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Muat naik video pendek untuk suapan pelanggan gaya Reels',
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Divider(height: isPhone ? 18 : 24, color: NgamSurfaceTokens.divider(isDark)),

                // Form Content Scrollable
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Tajuk Post
                        Text(
                          'Tajuk Post *',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _titleController,
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
                          decoration: _inputDecoration('Contoh: Fade Rambut Kemas / Cuci Salji Mega', isDark),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Sila masukkan tajuk post' : null,
                        ),
                        const SizedBox(height: 14),

                        // SEKSYEN MEDIA: TIKTOK STYLE STUDIO
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const HugeIcon(icon: HugeIcons.strokeRoundedVideo01, color: Color(0xFFEC4899), size: 16),
                                const SizedBox(width: 6),
                                Text(
                                  'Media Suapan Video atau Gambar *',
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            if (_selectedFile != null || _existingMediaUrl != null)
                              GestureDetector(
                                onTap: _clearSelectedMedia,
                                child: Text(
                                  'Tukar Media',
                                  style: TextStyle(
                                    color: cyanReadable,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // PRATONTON ATAU KOTAK MUAT NAIK TIKTOK
                        if (_selectedFileBytes != null || _existingMediaUrl != null) ...[
                          _buildMediaPreviewCard(isDark),
                        ] else ...[
                          _buildTikTokDropzone(isDark),
                        ],
                        const SizedBox(height: 14),

                        // Kapsyen Post
                        Text(
                          'Kapsyen & Penerangan',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _captionController,
                          maxLines: 3,
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                          decoration: _inputDecoration('Tulis kapsyen menarik tentang servis / hidangan ini...', isDark),
                        ),
                        const SizedBox(height: 6),

                        // Hashtag Helpers
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: ['#ngam', '#promosi', '#viral', '#diskaun', '#terbaik', '#bangi'].map((tag) {
                            return InkWell(
                              onTap: () => _addHashtag(tag),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: cyanReadable.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: cyanReadable.withValues(alpha: 0.25)),
                                ),
                                child: Text(tag, style: TextStyle(color: cyanReadable, fontSize: 11, fontWeight: FontWeight.w600)),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),

                        // Tag Servis & Harga
                        Text(
                          'Tag Servis & Harga',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _serviceTagController,
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                          decoration: _inputDecoration('Contoh: Potong Rambut • RM35 · Buka Hingga 10 PM', isDark),
                        ),
                        const SizedBox(height: 14),

                        // Pilihan Butang Tindakan Khas (CTA)
                        Text(
                          'Butang Tindakan Pintas CTA',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _ctaOptions.map((opt) {
                            final selected = _ctaType == opt.type;
                            return ChoiceChip(
                              avatar: HugeIcon(
                                icon: opt.icon,
                                size: 15,
                                color: selected ? (isDark ? Colors.black : Colors.white) : cyanReadable,
                              ),
                              label: Text(
                                opt.text,
                                style: TextStyle(
                                  color: selected
                                      ? (isDark ? Colors.black : Colors.white)
                                      : NgamSurfaceTokens.textPrimary(isDark),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                              selected: selected,
                              selectedColor: cyanReadable,
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              side: BorderSide(
                                color: selected ? cyanReadable : NgamSurfaceTokens.border(isDark),
                              ),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              onSelected: (val) {
                                if (val) {
                                  setState(() {
                                    _ctaType = opt.type;
                                    _ctaText = opt.text;
                                  });
                                }
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),

                        // Status & Pin Toggles (Responsive)
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.subCardBg(isDark),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Siar Segera',
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textPrimary(isDark),
                                          fontSize: 12,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Transform.scale(
                                      scale: 0.85,
                                      child: Switch(
                                        value: _status == 'published',
                                        activeColor: const Color(0xFF10B981),
                                        onChanged: (val) {
                                          setState(() => _status = val ? 'published' : 'draft');
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.subCardBg(isDark),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Pin ke Atas',
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textPrimary(isDark),
                                          fontSize: 12,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Transform.scale(
                                      scale: 0.85,
                                      child: Switch(
                                        value: _isPinned,
                                        activeColor: const Color(0xFF8B5CF6),
                                        onChanged: (val) {
                                          setState(() => _isPinned = val);
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // Penunjuk Kemajuan Pemampatan Video
                if (_isCompressing)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Row(
                              children: [
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF8B5CF6)),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Memampatkan video (720p H.264)...',
                                  style: TextStyle(color: Color(0xFF8B5CF6), fontSize: 11.5, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            Text(
                              '${(_compressProgress * 100).toInt()}%',
                              style: TextStyle(
                                color: NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: _compressProgress > 0 ? _compressProgress : null,
                          backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.10),
                          color: const Color(0xFF8B5CF6),
                          borderRadius: BorderRadius.circular(4),
                          minHeight: 4,
                        ),
                      ],
                    ),
                  ),

                // Penunjuk Kemajuan Muat Naik ke Cloudflare R2
                if (_isUploadingToR2)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Row(
                              children: [
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFEC4899)),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Memuat naik ke Cloudflare R2...',
                                  style: TextStyle(color: Color(0xFFEC4899), fontSize: 11.5, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            Text(
                              '${(_uploadProgress * 100).toInt()}%',
                              style: TextStyle(
                                color: NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: _uploadProgress > 0 ? _uploadProgress : null,
                          backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.10),
                          color: const Color(0xFFEC4899),
                          borderRadius: BorderRadius.circular(4),
                          minHeight: 4,
                        ),
                      ],
                    ),
                  ),

                Divider(height: isPhone ? 16 : 24, color: NgamSurfaceTokens.divider(isDark)),

                // Action Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark))),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: _saving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _saving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(isEdit ? 'Kemaskini' : 'Siarkan Post', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTikTokDropzone(bool isDark) {
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00F2FE), isDark);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFEC4899).withValues(alpha: 0.4),
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [
                  const Color(0xFFEC4899).withValues(alpha: 0.25),
                  const Color(0xFF00F2FE).withValues(alpha: 0.25),
                ],
              ),
              border: Border.all(color: const Color(0xFFEC4899).withValues(alpha: 0.5)),
            ),
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedVideo01,
              color: Color(0xFFEC4899),
              size: 32,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Pilih Video atau Foto untuk Dimuat Naik',
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Format menegak (9:16) disyorkan • MP4, MOV, WebM atau Gambar',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _pickVideo,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEC4899),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 4,
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedVideo01, size: 19),
                label: const Text('Muat Naik Video', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
              ),
              OutlinedButton.icon(
                onPressed: _pickImage,
                style: OutlinedButton.styleFrom(
                  foregroundColor: cyanReadable,
                  side: BorderSide(color: cyanReadable.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedImage02, size: 19),
                label: const Text('Pilih Gambar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMediaPreviewCard(bool isDark) {
    final isVideo = _mediaType == 'video';
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00F2FE), isDark);
    final greenReadable = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isVideo ? const Color(0xFFEC4899) : const Color(0xFF00F2FE),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: (isVideo ? const Color(0xFFEC4899) : const Color(0xFF00F2FE)).withValues(alpha: 0.15),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isVideo) ...[
            if (_isVideoInitializing)
              Container(
                height: 220,
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Color(0xFF0D0D18),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFFEC4899)),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Menyediakan video & audio...',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              )
            else if (_videoPreviewController != null && _videoPreviewController!.value.isInitialized)
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                child: AspectRatio(
                  aspectRatio: _videoPreviewController!.value.aspectRatio > 0
                      ? _videoPreviewController!.value.aspectRatio
                      : (16 / 9),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Video View
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            if (_videoPreviewController!.value.isPlaying) {
                              _videoPreviewController!.pause();
                            } else {
                              _videoPreviewController!.play();
                            }
                          });
                        },
                        child: SizedBox.expand(
                          child: IgnorePointer(child: VideoPlayer(_videoPreviewController!)),
                        ),
                      ),

                      // Play/Pause Center Overlay Button
                      if (!_videoPreviewController!.value.isPlaying)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white38),
                          ),
                          child: const HugeIcon(icon: HugeIcons.strokeRoundedPlay, color: Colors.white, size: 40),
                        ),

                      // Top-Right Audio Mute/Unmute Floating Button
                      Positioned(
                        top: 10,
                        right: 10,
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _isAudioMuted = !_isAudioMuted;
                              _videoPreviewController?.setVolume(_isAudioMuted ? 0.0 : 1.0);
                            });
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _isAudioMuted ? Colors.black87 : const Color(0xFF10B981).withValues(alpha: 0.95),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _isAudioMuted ? Colors.white30 : const Color(0xFF10B981),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (_isAudioMuted ? Colors.black : const Color(0xFF10B981)).withValues(alpha: 0.4),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                HugeIcon(icon: _isAudioMuted ? HugeIcons.strokeRoundedVolumeOff : HugeIcons.strokeRoundedVolumeHigh,
                                  color: Colors.white,
                                  size: 15,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _isAudioMuted ? 'Nyahbisu Dengar Audio' : 'Audio Hidup Penuh',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Bottom progress line
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: VideoProgressIndicator(
                          _videoPreviewController!,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                            playedColor: Color(0xFFEC4899),
                            bufferedColor: Colors.white24,
                            backgroundColor: Colors.transparent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              // Fallback preview
              Container(
                height: 180,
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Color(0xFF0F0F1A),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const HugeIcon(icon: HugeIcons.strokeRoundedFilm01, color: Color(0xFFEC4899), size: 40),
                      const SizedBox(height: 8),
                      Text(
                        _selectedFileName ?? 'Video Dipilih',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${((_selectedFileSize ?? 0) / (1024 * 1024)).toStringAsFixed(1)} MB • Sedia untuk dimuat naik',
                        style: const TextStyle(color: Color(0xFF10B981), fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
          ] else ...[
            // Image Preview
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: _selectedFileBytes != null
                    ? Image.memory(_selectedFileBytes!, fit: BoxFit.cover)
                    : (_existingMediaUrl != null
                        ? NgamNetworkImage(
                            imageUrl: _existingMediaUrl!,
                            cacheWidth: 600,
                            fit: BoxFit.cover,
                            errorBuilder: (_) => Container(
                              color: NgamSurfaceTokens.subCardBg(isDark),
                              child: Center(
                                child: HugeIcon(
                                  icon: HugeIcons.strokeRoundedImageNotFound01,
                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                  size: 32,
                                ),
                              ),
                            ),
                          )
                        : const SizedBox()),
              ),
            ),
          ],

          // Media Footer Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.subCardBg(isDark),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
            ),
            child: Row(
              children: [
                HugeIcon(
                  icon: isVideo ? HugeIcons.strokeRoundedVideo01 : HugeIcons.strokeRoundedImage01,
                  color: isVideo ? const Color(0xFFEC4899) : cyanReadable,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _selectedFileName ?? (_existingMediaUrl != null ? 'Media Sedia Ada' : 'Fail Media'),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (_selectedFileSize != null)
                        Text(
                          '${(_selectedFileSize! / (1024 * 1024)).toStringAsFixed(1)} MB • Sedia ke Cloudflare R2',
                          style: TextStyle(color: greenReadable, fontSize: 10.5, fontWeight: FontWeight.w500),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: isVideo ? _pickVideo : _pickImage,
                  style: TextButton.styleFrom(
                    foregroundColor: cyanReadable,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedRefresh, size: 14),
                  label: const Text('Tukar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Colors.redAccent, size: 18),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Buang Media',
                  onPressed: _clearSelectedMedia,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint, bool isDark) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
      filled: true,
      fillColor: NgamSurfaceTokens.subCardBg(isDark),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: Color(0xFFEC4899), width: 1.2),
      ),
    );
  }
}

// =============================================================================
// Dialog: Pratonton Gaya Skrin Telefon Pelanggan (Adaptive 9:16 Mockup)
// Menyokong penstriman video live dengan audio & kawalan interaktif
// =============================================================================
class _PhoneMockupPreviewDialog extends StatefulWidget {
  final FeedPostModel post;
  final Map<String, dynamic>? businessProfile;
  final VoidCallback? onCommentsUpdated;

  const _PhoneMockupPreviewDialog({
    required this.post,
    this.businessProfile,
    this.onCommentsUpdated,
  });

  @override
  State<_PhoneMockupPreviewDialog> createState() => _PhoneMockupPreviewDialogState();
}

class _PhoneMockupPreviewDialogState extends State<_PhoneMockupPreviewDialog> {
  final PageController _carouselController = PageController();
  final Map<int, VideoPlayerController> _videoControllers = {};
  final Set<int> _initializedVideos = {};
  final Set<int> _erroredVideos = {};
  int _carouselIndex = 0;
  bool _isMuted = false;
  late int _liveCommentsCount;

  List<FeedMediaItem> get _mediaItems => widget.post.mediaItems.isNotEmpty
      ? widget.post.mediaItems
      : [FeedMediaItem(url: widget.post.primaryMediaUrl, type: widget.post.mediaType)];

  FeedMediaItem get _activeMedia => _mediaItems[_carouselIndex.clamp(0, _mediaItems.length - 1)];

  bool get _isVideo => _activeMedia.isVideo;

  VideoPlayerController? get _videoController => _videoControllers[_carouselIndex];
  bool get _isVideoInitialized => _initializedVideos.contains(_carouselIndex);

  @override
  void initState() {
    super.initState();
    _liveCommentsCount = widget.post.commentsCount;
    for (int i = 0; i < _mediaItems.length; i++) {
      if (_mediaItems[i].isVideo) {
        _initVideoForIndex(i, _mediaItems[i].url, autoPlay: i == 0);
      }
    }
  }

  void _openOwnerCommentsDrawer() {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _OwnerPostCommentsSheet(
        post: widget.post,
        businessProfile: widget.businessProfile,
        onCountChanged: (newCount) {
          if (mounted) {
            setState(() => _liveCommentsCount = newCount);
          }
          widget.onCommentsUpdated?.call();
        },
        onCommentsUpdated: widget.onCommentsUpdated,
      ),
    );
  }

  void _initVideoForIndex(int idx, String url, {required bool autoPlay}) {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) {
        setState(() => _erroredVideos.add(idx));
        return;
      }
      final controller = VideoPlayerController.networkUrl(uri);
      _videoControllers[idx] = controller;
      controller.initialize().then((_) async {
        if (!mounted) {
          controller.dispose();
          return;
        }
        await controller.setLooping(true);
        await controller.setVolume(_isMuted ? 0.0 : 1.0);
        if (autoPlay && _carouselIndex == idx) {
          try {
            await controller.play();
          } catch (e) {
            debugPrint('[PhoneMockup] Autoplay blocked, muted retry: $e');
            await controller.setVolume(0.0);
            _isMuted = true;
            await controller.play();
          }
        }
        if (mounted) {
          setState(() => _initializedVideos.add(idx));
        }
      }).catchError((err) {
        debugPrint('[PhoneMockup] Video error: $err');
        if (mounted) {
          setState(() => _erroredVideos.add(idx));
        }
      });
    } catch (e) {
      debugPrint('[PhoneMockup] Init exception: $e');
      if (mounted) setState(() => _erroredVideos.add(idx));
    }
  }

  @override
  void dispose() {
    _carouselController.dispose();
    for (final c in _videoControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _togglePlayPause() {
    final vc = _videoController;
    if (vc == null || !_isVideoInitialized) return;
    setState(() {
      if (vc.value.isPlaying) {
        vc.pause();
      } else {
        vc.play();
      }
    });
  }

  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
      for (final c in _videoControllers.values) {
        c.setVolume(_isMuted ? 0.0 : 1.0);
      }
    });
  }

  void _onCarouselPageChanged(int idx) {
    setState(() => _carouselIndex = idx);
    for (final entry in _videoControllers.entries) {
      if (_initializedVideos.contains(entry.key)) {
        if (entry.key == idx) {
          entry.value.play();
        } else {
          entry.value.pause();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopName = (widget.businessProfile?['business_name'] ?? widget.businessProfile?['name'])?.toString() ?? 'Kedai Anda';
    final rawHandle = (widget.businessProfile?['business_handle'] ?? widget.businessProfile?['handle'])?.toString();
    final shopHandle = (rawHandle != null && rawHandle.isNotEmpty)
        ? (rawHandle.startsWith('@') ? rawHandle : '@$rawHandle')
        : '@${shopName.replaceAll(' ', '').toLowerCase()}';
    final logoUrl = (widget.businessProfile?['business_logo_url'] ?? widget.businessProfile?['logo_url'])?.toString();

    final screenHeight = MediaQuery.sizeOf(context).height;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 600;

    final mockupHeight = math.min(screenHeight * (isPhone ? 0.86 : 0.80), 620.0);
    final mockupWidth = math.min(screenWidth - (isPhone ? 24 : 64), mockupHeight * (9 / 16));

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: isPhone ? 16 : 24),
      child: Center(
        child: Container(
          width: mockupWidth,
          height: mockupHeight,
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(isPhone ? 28 : 36),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 2.5),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFEC4899).withValues(alpha: 0.25),
                blurRadius: 30,
                spreadRadius: 2,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(isPhone ? 25 : 33),
            child: Stack(
              children: [
                // Media Layer: Sokong Campuran Carousel Video & Foto
                Positioned.fill(
                  child: PageView.builder(
                    controller: _carouselController,
                    itemCount: _mediaItems.length,
                    onPageChanged: _onCarouselPageChanged,
                    itemBuilder: (ctx, i) {
                      final item = _mediaItems[i];
                      if (item.isVideo) {
                        final vc = _videoControllers[i];
                        final isInit = _initializedVideos.contains(i);
                        final hasErr = _erroredVideos.contains(i);
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            if (isInit && vc != null)
                              IgnorePointer(
                                child: SizedBox.expand(
                                  child: FittedBox(
                                    fit: BoxFit.contain,
                                    clipBehavior: Clip.hardEdge,
                                    child: SizedBox(
                                      width: vc.value.size.width > 0 ? vc.value.size.width : 16,
                                      height: vc.value.size.height > 0 ? vc.value.size.height : 9,
                                      child: IgnorePointer(child: VideoPlayer(vc)),
                                    ),
                                  ),
                                ),
                              )
                            else if (hasErr)
                              Container(
                                color: const Color(0xFF1E1B4B),
                                child: const Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      HugeIcon(icon: HugeIcons.strokeRoundedAlertCircle, color: Colors.white38, size: 40),
                                      SizedBox(height: 8),
                                      Text('Gagal memuat video', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Container(
                                color: const Color(0xFF0F172A),
                                child: const Center(
                                  child: CircularProgressIndicator(color: Color(0xFFEC4899)),
                                ),
                              ),
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: _togglePlayPause,
                              ),
                            ),
                            if (isInit && vc != null && !vc.value.isPlaying)
                              IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white38),
                                  ),
                                  child: const HugeIcon(icon: HugeIcons.strokeRoundedPlay, color: Colors.white, size: 42),
                                ),
                              ),
                          ],
                        );
                      }

                      return NgamNetworkImage(
                        imageUrl: item.url,
                        cacheWidth: 1080,
                        fit: BoxFit.contain,
                        placeholderBuilder: (_) => Container(color: const Color(0xFF1E1E2E)),
                        errorBuilder: (_) => Container(color: Colors.grey.shade900),
                      );
                    },
                  ),
                ),

                // Gradient Overlay
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.4),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.85),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Carousel counter badge when multiple slides
                if (_mediaItems.length > 1)
                  Positioned(
                    top: 44,
                    right: 14,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          '${_carouselIndex + 1} / ${_mediaItems.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),

                // Top Bar Mockup
                Positioned(
                  top: 14,
                  left: 14,
                  right: 14,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HugeIcon(icon: HugeIcons.strokeRoundedPlay, color: Color(0xFF00E5FF), size: 14),
                            const SizedBox(width: 3),
                            Text('${widget.post.viewsCount} Tontonan', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isVideo) ...[
                            InkWell(
                              onTap: _toggleMute,
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: _isMuted ? Colors.black87 : const Color(0xFF10B981).withValues(alpha: 0.9),
                                  shape: BoxShape.circle,
                                ),
                                child: HugeIcon(icon: _isMuted ? HugeIcons.strokeRoundedVolumeOff : HugeIcons.strokeRoundedVolumeHigh,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          InkWell(
                            onTap: () => Navigator.pop(context),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                              child: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white, size: 18),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Right Action Sidebar (TikTok/Reels Style)
                Positioned(
                  right: 10,
                  bottom: isPhone ? 90 : 110,
                  child: Column(
                    children: [
                      // Shop Avatar
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: ClipOval(
                          child: logoUrl != null && logoUrl.isNotEmpty
                              ? NgamNetworkImage(
                                  imageUrl: logoUrl,
                                  cacheWidth: 160,
                                  fit: BoxFit.cover,
                                  preserveTransparentCutout: true,
                                  errorBuilder: (_) => Container(color: const Color(0xFFEC4899)),
                                )
                              : Container(
                                  color: const Color(0xFFEC4899),
                                  child: Center(
                                    child: Text(shopName[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Heart Icon
                      const HugeIcon(icon: HugeIcons.strokeRoundedFavourite, color: Color(0xFFEF4444), size: 26),
                      Text('${widget.post.likesCount}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),

                      // Comments Icon (Interactive — Opens Owner Comments & Reply Drawer)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openOwnerCommentsDrawer,
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                                border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.5)),
                              ),
                              child: const HugeIcon(icon: HugeIcons.strokeRoundedMessage01, color: Colors.white, size: 20),
                            ),
                            const SizedBox(height: 2),
                            Text('$_liveCommentsCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                            const Text('Balas', style: TextStyle(color: Color(0xFF00E5FF), fontSize: 8.5, fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Share Icon
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: widget.post.mediaUrl));
                          showGlassToast(context, 'Pautan video telah disalin!');
                        },
                        child: const Column(
                          children: [
                            HugeIcon(icon: HugeIcons.strokeRoundedShare08, color: Colors.white, size: 24),
                            Text('Kongsi', style: TextStyle(color: Colors.white, fontSize: 10)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Content (Shop Info, Caption, CTA Button)
                Positioned(
                  left: 14,
                  right: 64,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Shop Handle
                      GestureDetector(
                        onTap: () {
                          final router = GoRouter.of(context);
                          Navigator.pop(context);
                          router.push('/business-profile');
                        },
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                shopHandle,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkBadge01, color: Color(0xFF42A5F5), size: 14),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),

                      // Title & Caption
                      Text(
                        widget.post.title,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (widget.post.caption != null && widget.post.caption!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.post.caption!,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 8),

                      // CTA Button
                      GestureDetector(
                        onTap: () {
                          final router = GoRouter.of(context);
                          Navigator.pop(context);
                          final cta = widget.post.ctaType;
                          if (cta == 'booking') {
                            router.push('/appointments');
                          } else if (cta == 'whatsapp') {
                            router.push('/merchant-inbox');
                          } else if (cta == 'queue') {
                            router.push('/queue');
                          } else {
                            router.push('/product-catalogue');
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF00E5FF), Color(0xFF0284C7)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const HugeIcon(icon: HugeIcons.strokeRoundedFlash, color: Colors.black, size: 14),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  widget.post.ctaSummary,
                                  style: const TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.w900),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Video Progress Bar at Bottom
                if (_isVideo && _videoController != null && _isVideoInitialized)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: VideoProgressIndicator(
                      _videoController!,
                      allowScrubbing: true,
                      colors: const VideoProgressColors(
                        playedColor: Color(0xFF00E5FF),
                        bufferedColor: Colors.white24,
                        backgroundColor: Colors.transparent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Sheet: Pengurusan Komen & Balasan Pemilik Kedai (Gaya TikTok / IG Reels)
// Membolehkan pemilik kedai melihat semua komen pelanggan (dengan profil Ngam sebenar)
// dan membalas terus dengan lencana "Pemilik Kedai" (Owner Tag).
// =============================================================================
class _OwnerPostCommentsSheet extends StatefulWidget {
  final FeedPostModel post;
  final Map<String, dynamic>? businessProfile;
  final VoidCallback? onCommentsUpdated;
  final ValueChanged<int>? onCountChanged;

  const _OwnerPostCommentsSheet({
    required this.post,
    this.businessProfile,
    this.onCommentsUpdated,
    this.onCountChanged,
  });

  @override
  State<_OwnerPostCommentsSheet> createState() => _OwnerPostCommentsSheetState();
}

class _OwnerPostCommentsSheetState extends State<_OwnerPostCommentsSheet> {
  final FeedService _feedService = FeedService();
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _loadError;
  String? _replyingToCommentId;
  String? _replyingToUser;
  Timer? _pollTimer;

  static const List<String> _quickReplies = [
  'Terima kasih! Jemput singgah lagi ',
  'Slot walk-in & tempahan masih dibuka hari ini!',
  'Boleh tekan butang di bawah video untuk tempah terus ya',
  ];

  int get _totalCommentsCount {
    int count = 0;
    for (final c in _comments) {
      count += 1;
      final replies = c['replies'];
      if (replies is List) count += replies.length;
    }
    return count;
  }

  @override
  void initState() {
    super.initState();
    _loadComments();
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !_sending) {
        _loadComments(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadComments({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final list = await _feedService.getPostComments(widget.post.id);
      if (mounted) {
        setState(() {
          _comments = list;
          _loading = false;
          _loadError = null;
        });
        widget.onCountChanged?.call(_totalCommentsCount);
      }
    } catch (e) {
      debugPrint('[_OwnerPostCommentsSheet] Error loading comments: $e');
      if (mounted && !silent) {
        setState(() {
          _loading = false;
          _loadError = e.toString();
        });
      }
    }
  }

  String _formatTimeAgo(String raw) {
    if (raw.isEmpty) return 'feed.comments_just_now'.tr();
    DateTime? dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null && !raw.endsWith('Z') && raw.contains('T')) {
      dt = DateTime.tryParse('${raw}Z')?.toLocal();
    }
    if (dt == null) return 'feed.comments_just_now'.tr();
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative || diff.inSeconds < 60) return 'feed.comments_just_now'.tr();
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}j';
    if (diff.inDays < 7) return '${diff.inDays}h';
    return '${dt.day}/${dt.month}';
  }

  ({String text, String imageUrl}) _extractCommentTextAndImage(String raw) {
    final imgRegex = RegExp(r'\[\[IMG:([^\]]+)\]\]', caseSensitive: false);
    final match = imgRegex.firstMatch(raw);
    final imageUrl = match != null ? (match.group(1) ?? '').trim() : '';
    final cleanText = raw.replaceAll(imgRegex, '').trim();
    return (text: cleanText, imageUrl: imageUrl);
  }

  Future<void> _sendOwnerComment({String? presetText}) async {
    final text = (presetText ?? _controller.text).trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    final parentId = _replyingToCommentId;
    final replyUser = _replyingToUser;

    try {
      await _feedService.postOwnerComment(
        postId: widget.post.id,
        text: text,
        parentCommentId: parentId,
        replyToUser: replyUser,
      );
      _controller.clear();
      setState(() {
        _replyingToCommentId = null;
        _replyingToUser = null;
      });
      await _loadComments(silent: true);
      widget.onCommentsUpdated?.call();
      if (mounted) {
        showGlassToast(
          context,
          parentId != null
              ? 'feed.comments_owner_reply_sent'.tr()
              : 'feed.comments_owner_comment_sent'.tr(),
          type: GlassToastType.success,
          color: const Color(0xFF10B981),
        );
      }
    } catch (e) {
      debugPrint('[_OwnerPostCommentsSheet] Error posting owner comment: $e');
      if (mounted) {
        showGlassToast(context, 'feed.comments_send_failed'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteItem(String commentId) async {
    if (commentId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) {
        final isDark = Theme.of(dlgCtx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            'feed.comments_delete_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'feed.comments_delete_confirm'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx, false),
              child: Text(
                'feed.comments_cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(dlgCtx, true),
              child: Text(
                'feed.comments_delete'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    try {
      await _feedService.deleteComment(commentId);
      await _loadComments(silent: true);
      widget.onCommentsUpdated?.call();
      if (mounted) {
        showGlassToast(context, 'feed.comments_deleted'.tr());
      }
    } catch (e) {
      debugPrint('[_OwnerPostCommentsSheet] Error deleting comment: $e');
      if (mounted) {
        showGlassToast(context, 'feed.comments_delete_failed'.tr(), isError: true);
      }
    }
  }

  Future<void> _toggleLike(Map<String, dynamic> item) async {
    final String cid = item['id']?.toString() ?? '';
    final bool wasLiked = item['isLiked'] == true;
    final int currentLikes = (item['likes'] as num?)?.toInt() ?? 0;
    final bool nowLiked = !wasLiked;
    final int newLikes = nowLiked ? currentLikes + 1 : math.max(0, currentLikes - 1);

    setState(() {
      item['isLiked'] = nowLiked;
      item['likes'] = newLikes;
    });

    if (cid.isNotEmpty) {
      await _feedService.toggleLikeComment(cid, newLikes, nowLiked: nowLiked);
    }
  }

  Widget _buildAvatar(String name, String? url, {double size = 34, bool isOwner = false, bool isDark = true}) {
    final cleanUrl = (url ?? '').trim();
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'N';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isOwner ? const Color(0xFFFE2C55) : NgamSurfaceTokens.border(isDark),
          width: isOwner ? 1.5 : 1.0,
        ),
      ),
      child: ClipOval(
        child: cleanUrl.isNotEmpty
            ? NgamNetworkImage(
                imageUrl: cleanUrl,
                cacheWidth: 160,
                fit: BoxFit.cover,
                preserveTransparentCutout: isOwner,
                errorBuilder: (_) => Container(
                  color: const Color(0xFF1E293B),
                  child: Center(
                    child: Text(initial, style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.bold)),
                  ),
                ),
              )
            : Container(
                color: isOwner ? const Color(0xFFFE2C55) : (isDark ? const Color(0xFF1E293B) : const Color(0xFF64748B)),
                child: Center(
                  child: Text(initial, style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.bold)),
                ),
              ),
      ),
    );
  }

  Widget _buildOwnerBadge() {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFFE2C55).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0xFFFE2C55).withValues(alpha: 0.45), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HugeIcon(icon: HugeIcons.strokeRoundedStore01, size: 10, color: Color(0xFFFE2C55)),
          const SizedBox(width: 3),
          Text(
            'feed.comments_owner_badge'.tr(),
            style: const TextStyle(color: Color(0xFFFE2C55), fontSize: 9.5, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00E5FF), isDark);
    final String shopName = widget.businessProfile?['name']?.toString() ??
        widget.businessProfile?['business_name']?.toString() ??
        'Kedai Anda';
    final String? shopLogo = widget.businessProfile?['logo_url']?.toString() ??
        widget.businessProfile?['business_logo_url']?.toString();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag Handle
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.handleColor(isDark),
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 14, 12),
              child: Row(
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedMessageMultiple01, color: cyanReadable, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'feed.comments_title'.tr(),
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: cyanReadable.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_totalCommentsCount',
                                style: TextStyle(color: cyanReadable, fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.post.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _loadComments,
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedRefresh,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 20,
                    ),
                    tooltip: 'feed.comments_refresh'.tr(),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedCancel01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),

            Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),

            // Comments List
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator(strokeWidth: 2, color: cyanReadable),
                    )
                  : _loadError != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                HugeIcon(icon: HugeIcons.strokeRoundedCloudOff, color: Colors.orangeAccent.withValues(alpha: 0.8), size: 40),
                                const SizedBox(height: 12),
                                Text(
                                  'feed.comments_load_error'.tr(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                ElevatedButton.icon(
                                  onPressed: _loadComments,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: cyanReadable,
                                    foregroundColor: isDark ? Colors.black : Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedRefresh, size: 16),
                                  label: Text(
                                    'feed.comments_retry'.tr(),
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _comments.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    HugeIcon(
                                      icon: HugeIcons.strokeRoundedMessage01,
                                      color: NgamSurfaceTokens.iconMuted(isDark),
                                      size: 42,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'feed.comments_empty_title'.tr(),
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textSecondary(isDark),
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'feed.comments_empty_subtitle'.tr(),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                              itemCount: _comments.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 16),
                              itemBuilder: (ctx, idx) {
                                final c = _comments[idx];
                                final String cid = c['id']?.toString() ?? '';
                                final String user = c['user']?.toString() ?? 'feed.comments_default_customer'.tr();
                                final String? avatar = c['avatar']?.toString();
                                final parsed = _extractCommentTextAndImage(c['text']?.toString() ?? '');
                                final String text = parsed.text;
                                final String imageUrl = parsed.imageUrl;
                                final String time = _formatTimeAgo(c['createdAt']?.toString() ?? '');
                                final int likes = (c['likes'] as num?)?.toInt() ?? 0;
                                final bool isLiked = c['isLiked'] == true;
                                final bool isOwner = c['isOwner'] == true;
                                final List<Map<String, dynamic>> replies =
                                    (c['replies'] as List?)
                                            ?.map((e) => Map<String, dynamic>.from(e as Map))
                                            .toList() ??
                                        [];

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _buildAvatar(user, avatar, size: 36, isOwner: isOwner, isDark: isDark),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      user,
                                                      style: TextStyle(
                                                        color: isOwner
                                                            ? const Color(0xFFFE2C55)
                                                            : NgamSurfaceTokens.textPrimary(isDark),
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (isOwner) _buildOwnerBadge(),
                                                ],
                                              ),
                                              if (text.isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  text,
                                                  style: TextStyle(
                                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                                    fontSize: 13.5,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ],
                                              if (imageUrl.isNotEmpty) ...[
                                                const SizedBox(height: 6),
                                                ClipRRect(
                                                  borderRadius: BorderRadius.circular(10),
                                                  child: ConstrainedBox(
                                                    constraints: const BoxConstraints(maxWidth: 132, maxHeight: 144),
                                                    child: NgamNetworkImage(
                                                      imageUrl: imageUrl,
                                                      cacheWidth: 500,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_) => const SizedBox.shrink(),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(height: 6),
                                              Row(
                                                children: [
                                                  Text(
                                                    time,
                                                    style: TextStyle(
                                                      color: NgamSurfaceTokens.textMuted(isDark),
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 16),
                                                  GestureDetector(
                                                    onTap: () {
                                                      setState(() {
                                                        _replyingToCommentId = cid;
                                                        _replyingToUser = user;
                                                      });
                                                      _focusNode.requestFocus();
                                                    },
                                                    child: Text(
                                                      'feed.comments_reply_as_owner'.tr(),
                                                      style: TextStyle(
                                                        color: cyanReadable,
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 16),
                                                  GestureDetector(
                                                    onTap: () => _deleteItem(cid),
                                                    child: Text(
                                                      'feed.comments_delete'.tr(),
                                                      style: TextStyle(color: Colors.redAccent.withValues(alpha: 0.85), fontSize: 11.5, fontWeight: FontWeight.w600),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () => _toggleLike(c),
                                          child: Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: Column(
                                              children: [
                                                HugeIcon(
                                                  icon: HugeIcons.strokeRoundedFavourite,
                                                  size: 17,
                                                  color: isLiked
                                                      ? const Color(0xFFFE2C55)
                                                      : NgamSurfaceTokens.iconMuted(isDark),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '$likes',
                                                  style: TextStyle(
                                                    color: isLiked
                                                        ? const Color(0xFFFE2C55)
                                                        : NgamSurfaceTokens.textMuted(isDark),
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),

                                    // Nested Replies
                                    if (replies.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 46, top: 10),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: replies.map((r) {
                                            final String rid = r['id']?.toString() ?? '';
                                            final String rUser = r['user']?.toString() ?? 'Pelanggan';
                                            final String rTarget = r['replyToUser']?.toString() ?? '';
                                            final rParsed = _extractCommentTextAndImage(r['text']?.toString() ?? '');
                                            final bool rIsOwner = r['isOwner'] == true;
                                            final int rLikes = (r['likes'] as num?)?.toInt() ?? 0;
                                            final bool rLiked = r['isLiked'] == true;

                                            return Padding(
                                              padding: const EdgeInsets.only(bottom: 10),
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  _buildAvatar(rUser, r['avatar']?.toString(), size: 26, isOwner: rIsOwner, isDark: isDark),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Wrap(
                                                          crossAxisAlignment: WrapCrossAlignment.center,
                                                          children: [
                                                            Text(
                                                              rUser,
                                                              style: TextStyle(
                                                                color: rIsOwner
                                                                    ? const Color(0xFFFE2C55)
                                                                    : NgamSurfaceTokens.textSecondary(isDark),
                                                                fontSize: 12,
                                                                fontWeight: FontWeight.w800,
                                                              ),
                                                            ),
                                                            if (rIsOwner) _buildOwnerBadge(),
                                                            if (rTarget.isNotEmpty) ...[
                                                              Padding(
                                                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                                                child: HugeIcon(
                                                                  icon: HugeIcons.strokeRoundedPlay,
                                                                  size: 12,
                                                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                                                ),
                                                              ),
                                                              Text(
                                                                rTarget,
                                                                style: TextStyle(
                                                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                                                  fontSize: 11.5,
                                                                  fontWeight: FontWeight.w700,
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                        if (rParsed.text.isNotEmpty) ...[
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            rParsed.text,
                                                            style: TextStyle(
                                                              color: NgamSurfaceTokens.textPrimary(isDark),
                                                              fontSize: 13,
                                                              height: 1.35,
                                                            ),
                                                          ),
                                                        ],
                                                        if (rParsed.imageUrl.isNotEmpty) ...[
                                                          const SizedBox(height: 6),
                                                          ClipRRect(
                                                            borderRadius: BorderRadius.circular(10),
                                                            child: ConstrainedBox(
                                                              constraints: const BoxConstraints(maxWidth: 120, maxHeight: 132),
                                                              child: NgamNetworkImage(
                                                                imageUrl: rParsed.imageUrl,
                                                                cacheWidth: 500,
                                                                fit: BoxFit.cover,
                                                                errorBuilder: (_) => const SizedBox.shrink(),
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                        const SizedBox(height: 4),
                                                        Row(
                                                          children: [
                                                            Text(
                                                              _formatTimeAgo(r['createdAt']?.toString() ?? ''),
                                                              style: TextStyle(
                                                                color: NgamSurfaceTokens.textMuted(isDark),
                                                                fontSize: 10.5,
                                                              ),
                                                            ),
                                                            const SizedBox(width: 14),
                                                            GestureDetector(
                                                              onTap: () {
                                                                setState(() {
                                                                  _replyingToCommentId = cid;
                                                                  _replyingToUser = rUser;
                                                                });
                                                                _focusNode.requestFocus();
                                                              },
                                                              child: Text(
                                                                'feed.comments_reply'.tr(),
                                                                style: TextStyle(
                                                                  color: cyanReadable,
                                                                  fontSize: 11,
                                                                  fontWeight: FontWeight.w700,
                                                                ),
                                                              ),
                                                            ),
                                                            const SizedBox(width: 14),
                                                            GestureDetector(
                                                              onTap: () => _deleteItem(rid),
                                                              child: Text(
                                                                'feed.comments_delete'.tr(),
                                                                style: TextStyle(color: Colors.redAccent.withValues(alpha: 0.85), fontSize: 11, fontWeight: FontWeight.w600),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  GestureDetector(
                                                    onTap: () => _toggleLike(r),
                                                    child: Padding(
                                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                                      child: Column(
                                                        children: [
                                                          HugeIcon(
                                                            icon: HugeIcons.strokeRoundedFavourite,
                                                            size: 14,
                                                            color: rLiked
                                                                ? const Color(0xFFFE2C55)
                                                                : NgamSurfaceTokens.iconMuted(isDark),
                                                          ),
                                                          Text(
                                                            '$rLikes',
                                                            style: TextStyle(
                                                              color: NgamSurfaceTokens.textMuted(isDark),
                                                              fontSize: 9.5,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
            ),

            // Quick Owner Reply Templates + Input Bar
            Container(
              padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.divider(isDark))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Quick Reply Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: _quickReplies
                          .map(
                            (preset) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                backgroundColor: NgamSurfaceTokens.cardBg(isDark),
                                side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                                label: Text(
                                  preset,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 11,
                                  ),
                                ),
                                onPressed: () => _sendOwnerComment(presetText: preset),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),

                  if (_replyingToUser != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: cyanReadable.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          HugeIcon(icon: HugeIcons.strokeRoundedArrowMoveDownRight, size: 14, color: cyanReadable),
                          const SizedBox(width: 6),
                          Text(
                            'Membalas sebagai Pemilik kepada ',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 11.5,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '@$_replyingToUser',
                              style: TextStyle(color: cyanReadable, fontSize: 11.5, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => setState(() {
                              _replyingToCommentId = null;
                              _replyingToUser = null;
                            }),
                            child: HugeIcon(
                              icon: HugeIcons.strokeRoundedCancel01,
                              size: 16,
                              color: NgamSurfaceTokens.iconMuted(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),

                  Row(
                    children: [
                      _buildAvatar(shopName, shopLogo, size: 34, isOwner: true, isDark: isDark),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.cardBg(isDark),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const Color(0xFFFE2C55).withValues(alpha: 0.4)),
                          ),
                          child: TextField(
                            controller: _controller,
                            focusNode: _focusNode,
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                            onSubmitted: (_) => _sendOwnerComment(),
                            decoration: InputDecoration(
                              hintText: _replyingToUser != null
                                  ? 'Balas @$_replyingToUser sebagai $shopName (Pemilik)...'
                                  : 'Tulis komen sebagai $shopName (Pemilik Kedai)...',
                              hintStyle: TextStyle(
                                color: NgamSurfaceTokens.textMuted(isDark),
                                fontSize: 12.5,
                              ),
                              filled: false,
                              fillColor: Colors.transparent,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => _sendOwnerComment(),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFFFE2C55), Color(0xFFEC4899)],
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: _sending
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const HugeIcon(icon: HugeIcons.strokeRoundedSent, color: Colors.white, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

