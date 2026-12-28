import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/ngam_surface_tokens.dart';
import '../../inbox/data/merchant_chat_service.dart';
import '../../inbox/data/merchant_dispute_service.dart';
import '../../inbox/presentation/merchant_inbox_page.dart';
import '../../reviews/presentation/customer_reviews_page.dart';
import '../../settings/data/business_service.dart';
import 'customer_insights_page.dart';
import 'widgets/customer_info_hub_view.dart';
import 'widgets/merchant_disputes_tab_view.dart';

/// CustomersHubPage ("Pelanggan" / "Customers")
/// Unified customer communication, CRM, reviews, disputes & store info hub
/// replacing the former top-level Orders tab.
enum CustomersHubTab { chat, directory, reviews, disputes, info }

class CustomersHubPage extends StatefulWidget {
  const CustomersHubPage({super.key});

  /// External navigation bridge allowing header bell, notifications, or quick
  /// actions to jump straight into a specific Customers sub-tab.
  static final ValueNotifier<CustomersHubTab?> requestedTabNotifier =
      ValueNotifier<CustomersHubTab?>(null);

  static void requestTab(CustomersHubTab tab) {
    if (requestedTabNotifier.value == tab) {
      requestedTabNotifier.value = null;
    }
    requestedTabNotifier.value = tab;
  }

  @override
  State<CustomersHubPage> createState() => _CustomersHubPageState();
}

class _CustomersHubPageState extends State<CustomersHubPage> {
  static const List<CustomersHubTab> _tabs = CustomersHubTab.values;

  CustomersHubTab _activeTab = CustomersHubTab.chat;
  final Set<CustomersHubTab> _activatedTabs = {CustomersHubTab.chat};

  String? _businessId;
  int _unrepliedReviewsCount = 0;
  int _openDisputesCount = 0;

  StreamSubscription<List<MerchantDisputeCase>>? _disputesSub;

  @override
  void initState() {
    super.initState();
    CustomersHubPage.requestedTabNotifier.addListener(_onExternalTabRequested);
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    _consumeRequestedTabIfAny();
    _syncFromProfile(BusinessService.cachedProfile);
    _bootstrapProfile();
  }

  @override
  void dispose() {
    CustomersHubPage.requestedTabNotifier.removeListener(_onExternalTabRequested);
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    _disputesSub?.cancel();
    super.dispose();
  }

  void _onExternalTabRequested() {
    if (!mounted) return;
    _consumeRequestedTabIfAny();
  }

  void _consumeRequestedTabIfAny() {
    final target = CustomersHubPage.requestedTabNotifier.value;
    if (target == null) return;
    CustomersHubPage.requestedTabNotifier.value = null;
    setState(() {
      _activeTab = target;
      _activatedTabs.add(target);
    });
  }

  Future<void> _bootstrapProfile() async {
    final profile = BusinessService.cachedProfile ??
        await BusinessService().getBusinessProfile();
    if (mounted && profile != null) {
      _syncFromProfile(profile);
    }
  }

  void _onProfileChanged() {
    if (!mounted) return;
    _syncFromProfile(BusinessService.profileNotifier.value);
  }

  void _syncFromProfile(Map<String, dynamic>? profile) {
    final bizId = profile?['id']?.toString().trim();
    if (bizId == null || bizId.isEmpty || bizId == _businessId) return;
    _businessId = bizId;
    _subscribeLiveCounts(bizId);
  }

  void _subscribeLiveCounts(String businessId) {
    // 1. Live active disputes count
    _disputesSub?.cancel();
    try {
      _disputesSub = MerchantDisputeService.watchBusinessDisputes(businessId).listen(
        (rows) {
          if (!mounted) return;
          final openCnt = rows.where((d) => !d.isResolved).length;
          if (openCnt != _openDisputesCount) {
            setState(() => _openDisputesCount = openCnt);
          }
        },
        onError: (_) {},
      );
    } catch (_) {}

    // 2. Initial unreplied reviews count
    Supabase.instance.client
        .from('reviews')
        .select('id, merchant_reply')
        .eq('business_id', businessId)
        .limit(100)
        .then((rows) {
      if (!mounted) return;
      final cnt = (rows as List)
          .whereType<Map>()
          .where((r) => (r['merchant_reply'] ?? '').toString().trim().isEmpty)
          .length;
      if (cnt != _unrepliedReviewsCount) {
        setState(() => _unrepliedReviewsCount = cnt);
      }
    }).catchError((_) {});
  }

  void _selectTab(CustomersHubTab tab) {
    if (_activeTab == tab) return;
    HapticFeedback.selectionClick();
    setState(() {
      _activeTab = tab;
      _activatedTabs.add(tab);
    });
  }

  String _tabLabel(CustomersHubTab tab) {
    switch (tab) {
      case CustomersHubTab.chat:
        return 'customers_hub.tab_chat'.tr();
      case CustomersHubTab.directory:
        return 'customers_hub.tab_directory'.tr();
      case CustomersHubTab.reviews:
        return 'customers_hub.tab_reviews'.tr();
      case CustomersHubTab.disputes:
        return 'customers_hub.tab_disputes'.tr();
      case CustomersHubTab.info:
        return 'customers_hub.tab_info'.tr();
    }
  }

  int _tabBadgeCount(CustomersHubTab tab, int chatUnread) {
    switch (tab) {
      case CustomersHubTab.chat:
        return chatUnread;
      case CustomersHubTab.directory:
        return 0;
      case CustomersHubTab.reviews:
        return _unrepliedReviewsCount;
      case CustomersHubTab.disputes:
        return _openDisputesCount;
      case CustomersHubTab.info:
        return 0;
    }
  }

  Widget _buildTabBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? const Color(0xFF42A5F5) : const Color(0xFF2196F3);

    return ValueListenableBuilder<int>(
      valueListenable: MerchantChatService.totalUnreadNotifier,
      builder: (context, chatUnread, _) {
        return Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: NgamSurfaceTokens.divider(isDark),
                width: 1.0,
              ),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: _tabs.map((tab) {
                final isSelected = tab == _activeTab;
                final badge = _tabBadgeCount(tab, chatUnread);

                return Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: GestureDetector(
                    onTap: () => _selectTab(tab),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.only(top: 6, bottom: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: isSelected ? activeColor : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _tabLabel(tab),
                            style: TextStyle(
                              color: isSelected
                                  ? activeColor
                                  : NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 13.5,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          if (badge > 0) ...[
                            const SizedBox(width: 5),
                            Text(
                              badge > 99 ? '99+' : '$badge',
                              style: TextStyle(
                                color: isSelected
                                    ? activeColor.withValues(alpha: 0.85)
                                    : (tab == CustomersHubTab.disputes
                                        ? NgamSurfaceTokens.readableAccent(
                                            const Color(0xFFF59E0B),
                                            isDark,
                                          )
                                        : NgamSurfaceTokens.textMuted(isDark)),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = _tabs.indexOf(_activeTab).clamp(0, _tabs.length - 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTabBar(),
        const SizedBox(height: 10),
        Expanded(
          child: IndexedStack(
            index: currentIndex,
            children: _tabs.map((tab) {
              if (!_activatedTabs.contains(tab)) {
                return const SizedBox.shrink();
              }
              switch (tab) {
                case CustomersHubTab.chat:
                  return const MerchantInboxPage(isEmbedded: true);
                case CustomersHubTab.directory:
                  return const CustomerInsightsPage(isEmbedded: true);
                case CustomersHubTab.reviews:
                  return CustomerReviewsPage(
                    isEmbedded: true,
                    onUnrepliedCountChanged: (cnt) {
                      if (mounted && cnt != _unrepliedReviewsCount) {
                        setState(() => _unrepliedReviewsCount = cnt);
                      }
                    },
                  );
                case CustomersHubTab.disputes:
                  return MerchantDisputesTabView(
                    onOpenCountChanged: (cnt) {
                      if (mounted && cnt != _openDisputesCount) {
                        setState(() => _openDisputesCount = cnt);
                      }
                    },
                  );
                case CustomersHubTab.info:
                  return const CustomerInfoHubView();
              }
            }).toList(),
          ),
        ),
      ],
    );
  }
}
