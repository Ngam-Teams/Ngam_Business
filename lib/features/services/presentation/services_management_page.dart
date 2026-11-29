import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../pos/models/product_model.dart';
import '../../products/data/product_service.dart';
import '../../products/presentation/product_catalogue_page.dart';
import '../../settings/data/business_service.dart';
import '../../settings/presentation/courts_management_page.dart';

/// Unified, industry-adaptive Services Hub (`/services-management`).
/// Keeps a consistent header ("Services" / "Perkhidmatan") across all industries
/// while rendering a tailored UI inside (e.g. Courts UI for sports/futsal venues,
/// bookable service packages for barber/spa/clinic/hotel/etc.).
class ServicesManagementPage extends StatefulWidget {
  const ServicesManagementPage({super.key});

  @override
  State<ServicesManagementPage> createState() => _ServicesManagementPageState();
}

class _ServicesManagementPageState extends State<ServicesManagementPage> {
  static const Color _bgDark = Color(0xFF0A0A14);
  static const Color _cardDark = Color(0xFF141422);
  static const Color _emerald = Color(0xFF10B981);
  static const Color _blue = Color(0xFF42A5F5);

  final _businessService = BusinessService();
  final _productService = ProductService();
  final _courtsBodyKey = GlobalKey<CourtsManagementBodyState>();
  final _searchController = TextEditingController();

  bool _isCheckingType = true;
  bool _isSportsCourtBusiness = false;
  bool _isLoadingServices = true;
  String _searchQuery = '';
  List<ProductModel> _services = [];
  StreamSubscription<List<ProductModel>>? _sub;

  @override
  void initState() {
    super.initState();
    _detectBusinessAndLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _detectBusinessAndLoad() async {
    try {
      final p = await _businessService.getBusinessProfile();
      if (p != null) {
        final bType = (p['business_type'] ?? '').toString().toLowerCase().trim();
        final cGroup = (p['category_group'] ?? '').toString().toLowerCase().trim();
        final name = (p['business_name'] ?? '').toString().toLowerCase();
        final ind = (p['business_industry'] ?? '').toString().toLowerCase();
        _isSportsCourtBusiness = bType == 'futsal_court' ||
            bType == 'badminton_court' ||
            bType == 'pickleball_court' ||
            cGroup == 'sports' ||
            name.contains('futsal') ||
            name.contains('badminton') ||
            name.contains('pickleball') ||
            name.contains('gelanggang') ||
            ind.contains('futsal') ||
            ind.contains('sports');
      }
    } catch (e) {
      debugPrint('[ServicesManagementPage] detect error: $e');
    } finally {
      if (mounted) {
        setState(() => _isCheckingType = false);
      }
    }

    if (!_isSportsCourtBusiness) {
      _initServiceStream();
    }
  }

  void _initServiceStream() {
    _sub?.cancel();
    _sub = _productService.streamAllProducts().listen((all) {
      if (!mounted) return;
      setState(() {
        _services = all.where((p) => p.isService).toList();
        _isLoadingServices = false;
      });
    }, onError: (_) {
      if (mounted) setState(() => _isLoadingServices = false);
    });
  }

  Future<void> _reloadServices() async {
    final all = await _productService.fetchAllProducts();
    if (mounted) {
      setState(() {
        _services = all.where((p) => p.isService).toList();
        _isLoadingServices = false;
      });
    }
  }

  List<ProductModel> get _filteredServices {
    if (_searchQuery.isEmpty) return _services;
    final q = _searchQuery.toLowerCase();
    return _services.where((s) {
      return s.name.toLowerCase().contains(q) ||
          (s.category ?? '').toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openAddOrEditService({ProductModel? service}) async {
    final changed = await showAddProductOrServiceModal(
      context,
      product: service,
      initialItemType: 'service',
    );
    if (changed == true) {
      _reloadServices();
    }
  }

  Future<void> _toggleServiceActive(ProductModel service) async {
    final ok = await _productService.updateProduct(
      service.id,
      {'is_active': !service.isAvailable},
    );
    if (ok) {
      _reloadServices();
    }
  }

  Future<void> _deleteService(ProductModel service) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        title: Text(
          'services_hub.delete_title'.tr(),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'services_hub.delete_confirm'.tr(args: [service.name]),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('common.cancel'.tr(), style: const TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('courts.delete_btn'.tr(), style: const TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final ok = await _productService.deleteProduct(service.id);
    if (ok) {
      _reloadServices();
      if (mounted) {
        showGlassToast(context, 'services_hub.deleted_toast'.tr());
      }
    }
  }

  String _fmtMoney(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Widget _buildServiceCard(ProductModel s) {
    final active = s.isAvailable;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active
              ? _blue.withValues(alpha: 0.25)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: _blue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                clipBehavior: Clip.antiAlias,
                child: s.imageUrl != null && s.imageUrl!.isNotEmpty
                    ? Image.network(s.imageUrl!, fit: BoxFit.cover)
                    : const Center(
                        child: HugeIcon(
                          icon: HugeIcons.strokeRoundedSparkles,
                          color: _blue,
                          size: 22,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? Colors.white : Colors.white54,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          'RM${_fmtMoney(s.price)}',
                          style: const TextStyle(
                            color: _emerald,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: _blue.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Text(
                            'services_hub.duration_mins'.tr(args: ['${s.durationMinutes}']),
                            style: const TextStyle(
                              color: Color(0xFF93C5FD),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Switch(
                value: active,
                activeThumbColor: Colors.white,
                activeTrackColor: _emerald,
                onChanged: (_) => _toggleServiceActive(s),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _openAddOrEditService(service: s),
                icon: const Icon(Icons.edit_rounded, size: 16),
                label: Text('courts.edit_btn'.tr()),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF93C5FD)),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _deleteService(s),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: Text('courts.delete_btn'.tr()),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = _isSportsCourtBusiness ? _emerald : _blue;
    final filtered = _filteredServices;

    return GlassScaffold(
      backgroundColor: _bgDark,
      title: 'services_hub.page_title'.tr(),
      subtitle: 'services_hub.page_subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedAdd01,
          tooltip: _isSportsCourtBusiness
              ? 'courts.add_court_btn'.tr()
              : 'services_hub.add_btn'.tr(),
          onTap: _isSportsCourtBusiness
              ? () => _courtsBodyKey.currentState?.openCourtEditor()
              : () => _openAddOrEditService(),
        ),
      ],
      floatingActionButton: _isCheckingType
          ? null
          : FloatingActionButton.extended(
              onPressed: _isSportsCourtBusiness
                  ? () => _courtsBodyKey.currentState?.openCourtEditor()
                  : () => _openAddOrEditService(),
              backgroundColor: accent,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Colors.white, size: 20),
              label: Text(
                _isSportsCourtBusiness
                    ? 'courts.add_court_btn'.tr()
                    : 'services_hub.add_btn'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
      body: _isCheckingType
          ? Center(child: CircularProgressIndicator(color: accent))
          : _isSportsCourtBusiness
              ? Padding(
                  padding: const EdgeInsets.only(top: 64),
                  child: CourtsManagementBody(key: _courtsBodyKey),
                )
              : _isLoadingServices
                  ? Center(child: CircularProgressIndicator(color: accent))
                  : RefreshIndicator(
                      color: accent,
                      backgroundColor: _cardDark,
                      onRefresh: _reloadServices,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        padding: const EdgeInsets.fromLTRB(16, 72, 16, 100),
                        children: [
                          Container(
                            height: 48,
                            padding: const EdgeInsets.only(left: 16, right: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.search_rounded, color: Colors.white54, size: 19),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _searchController,
                                    onChanged: (val) => setState(() => _searchQuery = val.trim()),
                                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                    decoration: InputDecoration(
                                      hintText: 'services_hub.search_hint'.tr(),
                                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13.5),
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                                if (_searchQuery.isNotEmpty)
                                  IconButton(
                                    icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (filtered.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
                              decoration: BoxDecoration(
                                color: _cardDark,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _blue.withValues(alpha: 0.14),
                                    ),
                                    child: const Center(
                                      child: HugeIcon(
                                        icon: HugeIcons.strokeRoundedSparkles,
                                        color: _blue,
                                        size: 30,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'services_hub.empty_title'.tr(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'services_hub.empty_desc'.tr(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 13,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...filtered.map(_buildServiceCard),
                        ],
                      ),
                    ),
    );
  }
}
