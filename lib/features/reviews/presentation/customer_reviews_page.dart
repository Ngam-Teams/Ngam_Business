import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../../widgets/skeleton_box.dart';
import '../../settings/data/business_service.dart';

// ============================================================
// CustomerReviewsPage — Live Verified Guest Reviews & Host Replies
// Reads real reviews from `public.reviews` + `get_business_review_summary`
// and publishes persistent host replies via `reply_to_business_review` RPC.
// ============================================================

class CustomerReviewsPage extends StatefulWidget {
  final bool isEmbedded;
  final ValueChanged<int>? onUnrepliedCountChanged;

  const CustomerReviewsPage({
    super.key,
    this.isEmbedded = false,
    this.onUnrepliedCountChanged,
  });

  @override
  State<CustomerReviewsPage> createState() => _CustomerReviewsPageState();
}

class _CustomerReviewsPageState extends State<CustomerReviewsPage> {
  final _client = Supabase.instance.client;

  int _selectedFilterIndex = 0;
  bool _isLoading = true;
  List<Map<String, dynamic>> _reviews = [];
  Map<String, dynamic> _summary = {};

  final Map<String, TextEditingController> _replyControllers = {};
  final Set<String> _replyingIds = {};
  final Set<String> _submittingIds = {};

  @override
  void initState() {
    super.initState();
    _loadLiveReviews();
  }

  @override
  void dispose() {
    for (final c in _replyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLiveReviews() async {
    try {
      final profile = BusinessService.cachedProfile ??
          await BusinessService().getBusinessProfile();
      final businessId = profile?['id']?.toString().trim();
      if (businessId == null || businessId.isEmpty) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      Map<String, dynamic> summaryMap = {};
      try {
        final sRes = await _client.rpc(
          'get_business_review_summary',
          params: {'p_business_id': businessId},
        );
        if (sRes is Map) {
          summaryMap = Map<String, dynamic>.from(sRes);
        }
      } catch (_) {}

      final rawRows = await _client
          .from('reviews')
          .select('*')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(100);

      final parsed = (rawRows as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      for (final r in parsed) {
        final id = (r['id'] ?? '').toString();
        if (id.isNotEmpty) {
          _replyControllers.putIfAbsent(
            id,
            () => TextEditingController(
              text: (r['merchant_reply'] ?? '').toString(),
            ),
          );
        }
      }

      if (mounted) {
        final unreplied = parsed
            .where((r) => (r['merchant_reply'] ?? '').toString().trim().isEmpty)
            .length;
        setState(() {
          _reviews = parsed;
          _summary = summaryMap;
          _isLoading = false;
        });
        widget.onUnrepliedCountChanged?.call(unreplied);
      }
    } catch (e) {
      debugPrint('[CustomerReviewsPage] load error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredReviews {
    switch (_selectedFilterIndex) {
      case 1:
        return _reviews.where((r) {
          final reply = (r['merchant_reply'] ?? '').toString().trim();
          return reply.isEmpty;
        }).toList();
      case 2:
        return _reviews
            .where((r) => ((r['rating'] as num?)?.toInt() ?? 0) == 5)
            .toList();
      case 3:
        return _reviews
            .where((r) => ((r['rating'] as num?)?.toInt() ?? 0) <= 3)
            .toList();
      default:
        return _reviews;
    }
  }

  Future<void> _submitReply(Map<String, dynamic> review) async {
    final id = (review['id'] ?? '').toString();
    if (id.isEmpty) return;

    final ctrl = _replyControllers[id];
    final text = ctrl?.text.trim() ?? '';
    if (text.isEmpty) {
      showGlassToast(context, 'reviews.reply_empty_error'.tr(), isError: true);
      return;
    }

    setState(() => _submittingIds.add(id));
    try {
      final res = await _client.rpc(
        'reply_to_business_review',
        params: {'p_review_id': id, 'p_reply': text},
      );

      final ok = res is Map && res['ok'] == true;
      if (!mounted) return;
      if (ok) {
        setState(() {
          review['merchant_reply'] = text;
          review['merchant_reply_at'] =
              res['merchant_reply_at']?.toString() ?? DateTime.now().toIso8601String();
          _replyingIds.remove(id);
          _submittingIds.remove(id);
        });
        final unreplied = _reviews
            .where((r) => (r['merchant_reply'] ?? '').toString().trim().isEmpty)
            .length;
        widget.onUnrepliedCountChanged?.call(unreplied);
        showGlassToast(context, 'reviews.reply_sent'.tr());
      } else {
        setState(() => _submittingIds.remove(id));
        showGlassToast(context, 'reviews.reply_failed'.tr(), isError: true);
      }
    } catch (e) {
      debugPrint('[CustomerReviewsPage] reply error: $e');
      if (mounted) {
        setState(() => _submittingIds.remove(id));
        showGlassToast(context, 'reviews.reply_failed'.tr(), isError: true);
      }
    }
  }

  void _openPhotoLightbox(String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            alignment: Alignment.center,
            children: [
              InteractiveViewer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: NgamNetworkImage(
                    imageUrl: imageUrl,
                    fit: BoxFit.contain,
                    cacheWidth: 1080,
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  onPressed: () => Navigator.pop(ctx),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double get _avgRating {
    final sAvg = (_summary['average_rating'] as num?)?.toDouble();
    if (sAvg != null && sAvg > 0) return sAvg;
    if (_reviews.isEmpty) return 0.0;
    final sum = _reviews.fold<double>(
      0.0,
      (acc, r) => acc + ((r['rating'] as num?)?.toDouble() ?? 0.0),
    );
    return sum / _reviews.length;
  }

  int get _totalCount {
    final sCnt = (_summary['total_reviews'] as num?)?.toInt();
    if (sCnt != null && sCnt > 0) return sCnt;
    return _reviews.length;
  }

  Widget _buildSubRatingBar(
    String label,
    double score,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              score.toStringAsFixed(1),
              style: TextStyle(
                color: textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (score / 5.0).clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.07),
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF4F46E5)),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewCard(
    Map<String, dynamic> review,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final id = (review['id'] ?? '').toString();
    final customerName = (review['reviewer_name'] ?? '').toString().trim().isNotEmpty
        ? review['reviewer_name'].toString().trim()
        : 'Pelanggan Ngam';
    final avatarUrl = (review['reviewer_avatar'] ?? '').toString().trim();
    final initial = customerName.isNotEmpty ? customerName[0].toUpperCase() : 'G';
    final rating = ((review['rating'] as num?)?.toInt() ?? 5).clamp(1, 5);
    final comment = (review['comment'] ?? '').toString().trim();
    final reviewType = (review['review_type'] ?? 'general').toString().toLowerCase();
    final roomName = (review['room_name'] ?? '').toString().trim();
    final serviceName = (review['service_name'] ?? '').toString().trim();
    final stayNights = (review['stay_nights'] as num?)?.toInt();
    final createdAt = DateTime.tryParse((review['created_at'] ?? '').toString());
    final dateStr = createdAt != null
        ? DateFormat('d MMM yyyy').format(createdAt.toLocal())
        : '';

    final String verifiedBadge = (reviewType == 'stay' || roomName.isNotEmpty)
        ? 'reviews.verified_stay'.tr()
        : (reviewType == 'order'
            ? 'reviews.verified_order'.tr()
            : 'reviews.verified_booking'.tr());

    final List<String> images = [];
    final rawImgs = review['images'] ?? review['image_urls'];
    if (rawImgs is List) {
      for (final item in rawImgs) {
        final s = item?.toString().trim() ?? '';
        if (s.startsWith('http://') || s.startsWith('https://')) {
          images.add(s);
        }
      }
    }

    final existingReply = (review['merchant_reply'] ?? '').toString().trim();
    final replyAt = review['merchant_reply_at'] != null
        ? DateTime.tryParse(review['merchant_reply_at'].toString())
        : null;
    final replyDateStr = replyAt != null
        ? DateFormat('d MMM yyyy').format(replyAt.toLocal())
        : '';

    final isReplying = _replyingIds.contains(id);
    final isSubmitting = _submittingIds.contains(id);

    final subPills = <(String, int)>[
      if (review['rating_cleanliness'] is num)
        ('reviews.sub_cleanliness'.tr(), (review['rating_cleanliness'] as num).toInt()),
      if (review['rating_location'] is num)
        ('reviews.sub_location'.tr(), (review['rating_location'] as num).toInt()),
      if (review['rating_accuracy'] is num)
        ('reviews.sub_accuracy'.tr(), (review['rating_accuracy'] as num).toInt()),
      if (review['rating_value'] is num)
        ('reviews.sub_value'.tr(), (review['rating_value'] as num).toInt()),
      if (review['rating_service'] is num)
        ('reviews.sub_service'.tr(), (review['rating_service'] as num).toInt()),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipOval(
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: avatarUrl.isNotEmpty
                      ? NgamNetworkImage(
                          imageUrl: avatarUrl,
                          cacheWidth: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_) => _avatarInitial(initial),
                        )
                      : _avatarInitial(initial),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const HugeIcon(
                          icon: HugeIcons.strokeRoundedCheckmarkBadge02,
                          color: Color(0xFF10B981),
                          size: 15,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        verifiedBadge,
                        if (roomName.isNotEmpty)
                          roomName
                        else if (serviceName.isNotEmpty)
                          serviceName,
                        if (stayNights != null && stayNights > 0)
                          'reviews.stayed_nights'.tr(args: ['$stayNights']),
                        if (dateStr.isNotEmpty) dateStr,
                      ].join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (rating >= 4
                          ? const Color(0xFF10B981)
                          : (rating == 3 ? const Color(0xFFF59E0B) : Colors.redAccent))
                      .withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const HugeIcon(
                      icon: HugeIcons.strokeRoundedStar,
                      color: Color(0xFFF59E0B),
                      size: 13,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$rating.0',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          if (subPills.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: subPills
                  .map(
                    (e) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: NgamSurfaceTokens.subCardDecoration(
                        isDark: isDark,
                        radius: 8,
                      ),
                      child: Text(
                        '${e.$1}: ${e.$2}★',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],

          if (comment.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              comment,
              style: TextStyle(
                color: textPrimary.withValues(alpha: 0.92),
                fontSize: 13.5,
                height: 1.55,
              ),
            ),
          ],

          if (images.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  return GestureDetector(
                    onTap: () => _openPhotoLightbox(images[idx]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 76,
                        height: 76,
                        child: NgamNetworkImage(
                          imageUrl: images[idx],
                          cacheWidth: 240,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Existing reply OR Reply composer
          if (existingReply.isNotEmpty && !isReplying)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5)
                    .withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(14),
                border: const Border(
                  left: BorderSide(color: Color(0xFF4F46E5), width: 3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'reviews.your_reply'.tr(),
                        style: const TextStyle(
                          color: Color(0xFF4F46E5),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (replyDateStr.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          '• $replyDateStr',
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          _replyControllers[id]?.text = existingReply;
                          setState(() => _replyingIds.add(id));
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'reviews.edit_reply'.tr(),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    existingReply,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            )
          else if (isReplying)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextField(
                  controller: _replyControllers[id],
                  enabled: !isSubmitting,
                  maxLines: 3,
                  maxLength: 1000,
                  style: TextStyle(color: textPrimary, fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'reviews.reply_placeholder'.tr(),
                    hintStyle: TextStyle(color: textSecondary, fontSize: 13),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.all(12),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: isSubmitting
                          ? null
                          : () => setState(() => _replyingIds.remove(id)),
                      child: Text(
                        'reviews.cancel'.tr(),
                        style: TextStyle(color: textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: isSubmitting ? null : () => _submitReply(review),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'reviews.publish_reply'.tr(),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ],
                ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _replyingIds.add(id)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  side: BorderSide(
                    color: const Color(0xFF4F46E5).withValues(alpha: 0.4),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedMessageEdit01,
                  color: Color(0xFF4F46E5),
                  size: 16,
                ),
                label: Text(
                  'reviews.reply_button'.tr(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _avatarInitial(String initial) {
    return Container(
      color: const Color(0xFF4F46E5).withValues(alpha: 0.2),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Color(0xFF4F46E5),
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = NgamSurfaceTokens.textPrimary(isDark);
    final textSecondary = NgamSurfaceTokens.textSecondary(isDark);

    final filters = [
      'reviews.filter_all'.tr(),
      'reviews.filter_needs_reply'.tr(),
      'reviews.filter_5_stars'.tr(),
      'reviews.filter_low_stars'.tr(),
    ];

    final subEntries = <(String, double)>[
      if (_summary['avg_cleanliness'] is num)
        ('reviews.sub_cleanliness'.tr(), (_summary['avg_cleanliness'] as num).toDouble()),
      if (_summary['avg_location'] is num)
        ('reviews.sub_location'.tr(), (_summary['avg_location'] as num).toDouble()),
      if (_summary['avg_accuracy'] is num)
        ('reviews.sub_accuracy'.tr(), (_summary['avg_accuracy'] as num).toDouble()),
      if (_summary['avg_value'] is num)
        ('reviews.sub_value'.tr(), (_summary['avg_value'] as num).toDouble()),
      if (_summary['avg_service'] is num)
        ('reviews.sub_service'.tr(), (_summary['avg_service'] as num).toDouble()),
    ];

    final filtered = _filteredReviews;
    final double hPad = widget.isEmbedded
        ? 0.0
        : ((MediaQuery.sizeOf(context).width - 920.0) / 2).clamp(20.0, double.infinity);

    final Widget reviewsBody = RefreshIndicator(
      edgeOffset: widget.isEmbedded ? 0 : 72,
      onRefresh: _loadLiveReviews,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(hPad, widget.isEmbedded ? 4 : 76, hPad, 104),
        children: [
            // Overall rating summary card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: NgamSurfaceTokens.cardDecoration(
                isDark: isDark,
                radius: 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFF4F46E5),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                            bottomRight: Radius.circular(18),
                            bottomLeft: Radius.circular(6),
                          ),
                        ),
                        child: Text(
                          _totalCount > 0 ? _avgRating.toStringAsFixed(1) : '—',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'reviews.overall_rating'.tr(),
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'reviews.verified_count_label'
                                  .tr(args: ['$_totalCount']),
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (subEntries.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Divider(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      height: 1,
                    ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (_, constraints) {
                        final w = constraints.maxWidth >= 340
                            ? (constraints.maxWidth - 16) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          children: subEntries
                              .map(
                                (e) => SizedBox(
                                  width: w,
                                  child: _buildSubRatingBar(
                                    e.$1,
                                    e.$2,
                                    isDark,
                                    textPrimary,
                                    textSecondary,
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Filter pills
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final active = idx == _selectedFilterIndex;
                  return ChoiceChip(
                    selected: active,
                    onSelected: (_) =>
                        setState(() => _selectedFilterIndex = idx),
                    label: Text(
                      filters[idx],
                      style: TextStyle(
                        color: active ? Colors.white : textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selectedColor: const Color(0xFF4F46E5),
                    backgroundColor: NgamSurfaceTokens.cardBg(isDark),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 16),

            // Reviews list / Skeleton / Honest empty state
            if (_isLoading)
              SkeletonBox.cardList(count: 4)
            else if (_reviews.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 40,
                ),
                decoration: NgamSurfaceTokens.cardDecoration(
                  isDark: isDark,
                  radius: 22,
                ),
                child: Column(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedStar,
                      color: textSecondary.withValues(alpha: 0.5),
                      size: 38,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'reviews.no_reviews_title'.tr(),
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'reviews.no_reviews_desc'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              )
            else if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                decoration: NgamSurfaceTokens.cardDecoration(
                  isDark: isDark,
                  radius: 22,
                ),
                child: Center(
                  child: Text(
                    'reviews.no_filter_matches'.tr(),
                    style: TextStyle(color: textSecondary, fontSize: 13.5),
                  ),
                ),
              )
            else
              ...filtered.map(
                (r) => _buildReviewCard(r, isDark, textPrimary, textSecondary),
              ),
          ],
      ),
    );

    if (widget.isEmbedded) {
      return reviewsBody;
    }

    return GlassScaffold(
      title: 'reviews.title'.tr(),
      subtitle: 'reviews.subtitle'.tr(),
      fallbackRoute: '/settings',
      body: reviewsBody,
    );
  }
}
