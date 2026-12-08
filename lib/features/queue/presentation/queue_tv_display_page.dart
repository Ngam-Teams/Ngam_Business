import 'dart:async';
import 'package:hugeicons/hugeicons.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../widgets/glass_nav_button.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/sound_service.dart';
import '../../settings/data/business_service.dart';
import '../data/queue_service.dart';
import '../models/queue_ticket_model.dart';

// =============================================================================
// TvQueueLayoutMode — 4 Pilihan Susun Atur Paparan TV Papan Giliran
// =============================================================================
enum TvQueueLayoutMode {
  /// ⚡ Mod Giliran + QR (Cadangan): Kiri QR (1/5) • Kanan Giliran Luas Atas & Bawah (4/5)
  queueAndQr,

  /// 🌟 Mod Lengkap: Kiri QR (1/5) • Tengah Iklan/Promosi • Kanan Giliran (Up Next & Now Serving)
  threeColumn,

  /// 📢 Mod Iklan + Giliran: Kiri Iklan Luas • Kanan Status Giliran (Tanpa Kod QR di skrin)
  adsAndQueue,

  /// 🎯 Mod Giliran Sahaja: 100% Papan Giliran Penuh (Fokus Nombor & Panggilan Sahaja)
  queueOnly,
}

// =============================================================================
// QueueTvDisplayPage — Papan Giliran Kedai Pintar & Responsif (Smart TV Board)
// =============================================================================

class QueueTvDisplayPage extends StatefulWidget {
  const QueueTvDisplayPage({super.key});

  @override
  State<QueueTvDisplayPage> createState() => _QueueTvDisplayPageState();
}

class _QueueTvDisplayPageState extends State<QueueTvDisplayPage> {
  final QueueService _queueService = QueueService();
  List<QueueTicketModel> _tickets = [];
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  StreamSubscription<List<QueueTicketModel>>? _subscription;
  StreamSubscription<AuthState>? _authSub;

  String _businessName = '';
  String _businessId = '';
  String _businessSlug = '';

  // Susun atur & Tetapan TV (Default: Giliran + QR di mana QR 1/5 & Giliran 4/5 diperluas)
  TvQueueLayoutMode _layoutMode = TvQueueLayoutMode.queueAndQr;
  bool _soundEnabled = true;
  String? _lastCalledTicketId;

  // Iklan & Promosi Digital Signage (Boleh diubah oleh kedai)
  String _promoTitle = 'TAWARAN & GANJARAN EKSKLUSIF';
  String _promoDesc = 'Imbas kod QR di kaunter untuk sertai program ganjaran & nikmati diskaun istimewa!';
  String _wifiInfo = 'WiFi Kedai Tersedia';

  // Carousel Iklan
  final PageController _promoPageController = PageController();
  int _currentPromoPage = 0;
  Timer? _promoTimer;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
    _startTicketSubscription();

    // Dengar profil kedai secara reaktif daripada BusinessService
    BusinessService.profileNotifier.addListener(_onProfileNotifierChanged);
    _loadBusinessInfo();

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });

    _startPromoTimer();
  }

  void _onProfileNotifierChanged() {
    final live = BusinessService.profileNotifier.value;
    if (live != null && mounted) {
      _applyBusinessProfile(live);
    }
  }

  void _startTicketSubscription([String? explicitShopId]) {
    _subscription?.cancel();
    final shopId = explicitShopId ?? (_businessId.isNotEmpty ? _businessId : null);
    _subscription = _queueService.streamQueueTickets(shopId).listen((tickets) {
      if (!mounted) return;

      final callingTickets = tickets.where((t) => t.status == 'calling').toList();
      if (callingTickets.isNotEmpty) {
        callingTickets.sort((a, b) => (b.calledAt ?? b.createdAt).compareTo(a.calledAt ?? a.createdAt));
        final newestId = callingTickets.first.id;
        if (newestId != _lastCalledTicketId) {
          _lastCalledTicketId = newestId;
          if (_soundEnabled) {
            SoundService.instance.playOrderChime();
          }
        }
      }

      setState(() => _tickets = tickets);
    });
  }

  void _applyBusinessProfile(Map<String, dynamic> profile) {
    if (!mounted) return;

    final name = (profile['business_name'] ?? profile['name'] ?? profile['title'])?.toString().trim();
    final id = profile['id']?.toString() ?? '';
    final handleRaw = profile['business_handle'] ?? profile['handle'] ?? profile['username'];
    final handle = handleRaw?.toString().trim().replaceAll('@', '').toLowerCase();

    final slug = (handle != null && handle.isNotEmpty)
        ? handle
        : (profile['slug']?.toString() ?? (name != null ? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-') : ''));

    final oldId = _businessId;
    setState(() {
      if (name != null && name.isNotEmpty) {
        _businessName = name;
      }
      if (id.isNotEmpty) {
        _businessId = id;
      }
      if (slug.isNotEmpty) {
        _businessSlug = slug;
      }
    });

    if (id.isNotEmpty && id != oldId) {
      _startTicketSubscription(id);
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeStr = prefs.getString('tv_queue_layout_mode');
      if (modeStr != null && mounted) {
        setState(() {
          _layoutMode = TvQueueLayoutMode.values.firstWhere(
            (e) => e.name == modeStr,
            orElse: () => TvQueueLayoutMode.queueAndQr,
          );
        });
      }
      if (mounted) {
        setState(() {
          _soundEnabled = prefs.getBool('tv_queue_sound_enabled') ?? true;
          _promoTitle = prefs.getString('tv_custom_promo_title') ?? _promoTitle;
          _promoDesc = prefs.getString('tv_custom_promo_desc') ?? _promoDesc;
          _wifiInfo = prefs.getString('tv_custom_wifi_info') ?? _wifiInfo;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveLayoutMode(TvQueueLayoutMode mode) async {
    setState(() => _layoutMode = mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('tv_queue_layout_mode', mode.name);
    } catch (_) {}
  }

  Future<void> _toggleSound() async {
    setState(() => _soundEnabled = !_soundEnabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('tv_queue_sound_enabled', _soundEnabled);
    } catch (_) {}
  }

  void _startPromoTimer() {
    _promoTimer?.cancel();
    _promoTimer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || !_promoPageController.hasClients) return;
      final nextPage = (_currentPromoPage + 1) % 3;
      _promoPageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  Future<void> _loadBusinessInfo() async {
    // 0. Semak query parameter URL jika paparan TV dibuka di Smart TV standalone (?shop=xxx atau ?id=xxx)
    final uri = Uri.base;
    final queryHandle = uri.queryParameters['shop'] ??
        uri.queryParameters['handle'] ??
        uri.queryParameters['id'] ??
        uri.queryParameters['slug'];

    if (queryHandle != null && queryHandle.trim().isNotEmpty) {
      final clean = queryHandle.trim().toLowerCase().replaceAll('@', '');
      try {
        final isUuid = RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch(clean);
        var q = Supabase.instance.client.from('businesses').select();
        if (isUuid) {
          q = q.eq('id', clean);
        } else {
          q = q.eq('business_handle', clean);
        }
        final res = await q.maybeSingle();
        if (res != null && mounted) {
          _applyBusinessProfile(Map<String, dynamic>.from(res));
          return;
        }
      } catch (e) {
        debugPrint('Error loading business from URL query: $e');
      }
    }

    // 1. Semak profil dari memori pantas (cache)
    if (BusinessService.cachedProfile != null) {
      _applyBusinessProfile(BusinessService.cachedProfile!);
    }

    // 2. Muat dari simpanan setempat (SharedPreferences)
    try {
      final localProfile = await BusinessService.loadCachedProfile();
      if (localProfile != null && mounted) {
        _applyBusinessProfile(localProfile);
      }
    } catch (_) {}

    // 3. Tarik data profil terkini dari pangkalan data Supabase
    try {
      final profile = await BusinessService().getBusinessProfile();
      if (profile != null && mounted) {
        _applyBusinessProfile(profile);
      }
    } catch (_) {}

    // 4. Jika masih belum selesai (cth: sesi log masuk Flutter Web baru hendak dipulihkan), pantau sesi log masuk
    if (_businessSlug.isEmpty || _businessId.isEmpty) {
      _authSub?.cancel();
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
        if (data.session?.user != null) {
          final p = await BusinessService().getBusinessProfile(forceRefresh: true);
          if (p != null && mounted) {
            _applyBusinessProfile(p);
          }
        }
      });
    }
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileNotifierChanged);
    _authSub?.cancel();
    _clockTimer?.cancel();
    _promoTimer?.cancel();
    _promoPageController.dispose();
    _subscription?.cancel();
    super.dispose();
  }

  // Gunakan username/slug kedai (bukan ID sulit / UUID) untuk privasi & pautan mesra pelanggan
  String get _qrUrl {
    final identifier = _businessSlug.isNotEmpty ? _businessSlug : _businessId;
    return identifier.isNotEmpty
        ? 'https://ngam.dev/q/$identifier'
        : 'https://ngam.dev/q';
  }

  String get _shortUrlDisplay => _businessSlug.isNotEmpty
      ? 'ngam.dev/q/$_businessSlug'
      : 'ngam.dev/q';

  QueueTicketModel? get _currentCallingTicket {
    final calling = _tickets.where((t) => t.status == 'calling').toList();
    if (calling.isNotEmpty) {
      calling.sort((a, b) => (b.calledAt ?? b.createdAt).compareTo(a.calledAt ?? a.createdAt));
      return calling.first;
    }
    final serving = _tickets.where((t) => t.status == 'serving').toList();
    if (serving.isNotEmpty) return serving.last;
    return null;
  }

  List<QueueTicketModel> get _upNextTickets =>
      _tickets.where((t) => t.status == 'waiting').take(6).toList();

  List<QueueTicketModel> get _nowServingTickets =>
      _tickets.where((t) => t.status == 'serving').take(6).toList();

  String _getLayoutModeShortLabel() {
    switch (_layoutMode) {
      case TvQueueLayoutMode.queueAndQr:
        return 'Giliran + QR';
      case TvQueueLayoutMode.threeColumn:
        return 'Lengkap 3-Kolum';
      case TvQueueLayoutMode.adsAndQueue:
        return 'Iklan + Giliran';
      case TvQueueLayoutMode.queueOnly:
        return 'Giliran Sahaja';
    }
  }

  // ===========================================================================
  // Dialog: Pilih Susun Atur Paparan TV (Customizable Layouts)
  // ===========================================================================

  void _showLayoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 580),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF101322),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.7),
                blurRadius: 40,
                spreadRadius: 8,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const HugeIcon(icon: HugeIcons.strokeRoundedDashboardSquare01, color: Color(0xFF42A5F5), size: 20),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PILIH SUSUN ATUR PAPAN TV',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              letterSpacing: 0.8,
                            ),
                          ),
                          Text(
                            'Sesuaikan paparan mengikut kesesuaian operasi kedai',
                            style: TextStyle(color: Colors.white54, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Pilihan 1: Giliran + QR (Cadangan Pengguna)
              _buildLayoutOptionCard(
                ctx,
                mode: TvQueueLayoutMode.queueAndQr,
                icon: HugeIcons.strokeRoundedLayout2Row,
                badge: 'DISYORKAN',
               title:'Giliran + QR (QR 1/5 & Giliran Expand)',
                subtitle: 'Kiri: QR Padat (1/5)  •  Kanan: Kad Giliran Atas & Bawah Diperluas (4/5)',
                desc: 'QR di tepi padat 1/5 skrin, baki 80% skrin membesarkan kad giliran Menunggu & Sedang Dilayan agar nombor mudah dilihat dari jauh.',
              ),
              const SizedBox(height: 10),

              // Pilihan 2: Lengkap (3-Kolum)
              _buildLayoutOptionCard(
                ctx,
                mode: TvQueueLayoutMode.threeColumn,
                icon: HugeIcons.strokeRoundedLayout3Column,
                badge: 'LENGKAP',
               title:'Lengkap (3-Kolum: QR + Iklan + Giliran)',
                subtitle: 'Kiri: QR Padat (1/5)  •  Tengah: Iklan & Promosi  •  Kanan: Status Giliran',
                desc: 'Semua ada serentak: Pelanggan boleh imbas QR, lihat promosi semasa, dan pantau senarai giliran.',
              ),
              const SizedBox(height: 10),

              // Pilihan 3: Iklan + Giliran
              _buildLayoutOptionCard(
                ctx,
                mode: TvQueueLayoutMode.adsAndQueue,
                icon: HugeIcons.strokeRoundedMegaphone01,
                badge: 'PROMOSI KEDAI',
               title:'Iklan + Giliran Digital Signage',
                subtitle: 'Kiri: Poster & Promosi Luas  •  Kanan: Senarai Giliran',
                desc: 'Sesuai untuk kedai yang sudah meletakkan standee kod QR fizikal di meja/kaunter.',
              ),
              const SizedBox(height: 10),

              // Pilihan 4: Giliran Sahaja
              _buildLayoutOptionCard(
                ctx,
                mode: TvQueueLayoutMode.queueOnly,
                icon: HugeIcons.strokeRoundedFullScreen,
                badge: 'FOKUS PENUH',
               title:'Giliran Sahaja Papan Penuh',
                subtitle: '100% Skrin Penuh Untuk Panggilan & Senarai Nombor',
                desc: 'Format bank / klinik: tiada gangguan iklan atau kod QR di skrin, fokus maksimum kepada nombor giliran.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLayoutOptionCard(
    BuildContext ctx, {
    required TvQueueLayoutMode mode,
    required List<List<dynamic>> icon,
    required String badge,
    required String title,
    required String subtitle,
    required String desc,
  }) {
    final isSelected = _layoutMode == mode;

    return InkWell(
      onTap: () {
        _saveLayoutMode(mode);
        Navigator.pop(ctx);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Susun atur ditukar ke: ${_getLayoutModeShortLabel()}'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1E3A8A),
            duration: const Duration(seconds: 2),
          ),
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF3B82F6).withValues(alpha: 0.15)
              : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? const Color(0xFF3B82F6) : Colors.white.withValues(alpha: 0.08),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF3B82F6)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: HugeIcon(icon: icon,
                color: isSelected ? Colors.white : Colors.white70,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: isSelected ? const Color(0xFF60A5FA) : Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF3B82F6).withValues(alpha: 0.25)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            color: isSelected ? const Color(0xFF93C5FD) : Colors.white60,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: const TextStyle(color: Colors.white60, fontSize: 10.5, height: 1.3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            HugeIcon(icon: isSelected ? HugeIcons.strokeRoundedCheckmarkCircle02 : HugeIcons.strokeRoundedCircle,
              color: isSelected ? const Color(0xFF3B82F6) : Colors.white24,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // Dialog: Ubah Teks Iklan & Promosi Kedai
  // ===========================================================================

  void _showEditPromoDialog() {
    final titleController = TextEditingController(text: _promoTitle);
    final descController = TextEditingController(text: _promoDesc);
    final wifiController = TextEditingController(text: _wifiInfo);

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: const Color(0xFF101322),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.7),
                blurRadius: 40,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedPencilEdit02, color: Color(0xFFF59E0B), size: 22),
                      SizedBox(width: 8),
                      Text(
                        'UBAH TEKS IKLAN & PROMOSI',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Tajuk Promosi / Tawaran',
                style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: titleController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  hintText: 'cth: DISKAUN 15% HARI INI',
                  hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Penerangan / Maklumat Tawaran',
                style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: descController,
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  hintText: 'cth: Dapatkan potongan harga untuk setiap pesanan...',
                  hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Info WiFi / Makluman Kedai',
                style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: wifiController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  hintText: 'cth: WiFi: Kedai Tetamu / Pass: 12345678',
                  hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    final newTitle = titleController.text.trim();
                    final newDesc = descController.text.trim();
                    final newWifi = wifiController.text.trim();
                    setState(() {
                      if (newTitle.isNotEmpty) _promoTitle = newTitle;
                      if (newDesc.isNotEmpty) _promoDesc = newDesc;
                      if (newWifi.isNotEmpty) _wifiInfo = newWifi;
                    });
                    try {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('tv_custom_promo_title', _promoTitle);
                      await prefs.setString('tv_custom_promo_desc', _promoDesc);
                      await prefs.setString('tv_custom_wifi_info', _wifiInfo);
                    } catch (_) {}
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedFloppyDisk, size: 18),
                  label: const Text('Simpan & Paparkan di TV', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // Modal: Fullscreen Kiosk QR Code
  // ===========================================================================

  void _openFullscreenQrModal() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: const Color(0xFF10131E),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF42A5F5).withValues(alpha: 0.25),
                blurRadius: 40,
                spreadRadius: 4,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: Color(0xFF42A5F5), size: 20),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'KIOSK AMBIL NOMBOR GILIRAN',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              letterSpacing: 0.8,
                            ),
                          ),
                          Text(
                            _businessName,
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: _businessSlug.isEmpty
                    ? const SizedBox(
                        width: 280,
                        height: 280,
                        child: Center(
                          child: CircularProgressIndicator(color: Color(0xFF3B82F6), strokeWidth: 3),
                        ),
                      )
                    : QrImageView(
                        data: _qrUrl,
                        size: 280,
                        version: QrVersions.auto,
                        gapless: true,
                        errorCorrectionLevel: QrErrorCorrectLevel.H,
                      ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const HugeIcon(icon: HugeIcons.strokeRoundedGlobe02, color: Color(0xFF34D399), size: 14),
                    const SizedBox(width: 6),
                    Text(
                      _shortUrlDisplay,
                      style: const TextStyle(
                        color: Color(0xFF34D399),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Buka kamera telefon pintar anda dan halakan ke kod QR di atas untuk menyertai giliran kedai secara langsung.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.4),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF42A5F5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedTick01, size: 16),
                  label: const Text('Tutup Kiosk', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // BUILD METHOD UTAMA (DENGAN RESPONSIVE LAYOUTBUILDER)
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final current = _currentCallingTicket;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        GlassNavButton.safeNavBack(context, fallbackRoute: '/queue');
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF080811),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isLandscape = constraints.maxWidth > constraints.maxHeight;
              final isMobile = constraints.maxWidth < 768 && !isLandscape;

              return Padding(
                padding: EdgeInsets.all(isMobile ? 10 : 16),
                child: Column(
                  children: [
                    // 1. Bar Tajuk Header (Disesuaikan mengikut Mobile / TV)
                    isMobile ? _buildMobileHeader() : _buildTvHeader(),
                    SizedBox(height: isMobile ? 8 : 12),

                    // 2. Bahagian Paparan Utama (Mobile Stack vs Widescreen Columns)
                    Expanded(
                      child: isMobile
                          ? _buildMobileLayoutBody(current)
                          : _buildWidescreenLayoutBody(current),
                    ),

                    SizedBox(height: isMobile ? 8 : 12),
                    // 3. Bar Ticker Footer TV
                    _buildTvFooter(isMobile: isMobile),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // SUSUN ATUR MOD MUDAH ALIH (MOBILE PORTRAIT - BEBAS OVERFLOW)
  // ===========================================================================

  Widget _buildMobileLayoutBody(QueueTicketModel? current) {
    switch (_layoutMode) {
      case TvQueueLayoutMode.queueAndQr:
        // Cadangan Pengguna: QR Padat 1/5 (Banner kecil atas ~105px), Baki 4/5 Skrin Expand Giliran!
        return Column(
          children: [
            if (current != null) ...[
              _buildActiveCallBanner(current, isMobile: true),
              const SizedBox(height: 8),
            ],
            // QR Kod Padat 1/5 (Hanya ~105px)
            _buildMobileCompactQrBanner(),
            const SizedBox(height: 8),

            // Baki 80% Skrin Diperluaskan Untuk Kad Giliran Atas & Bawah
            Expanded(
              flex: 1,
              child: _buildUpNextPanel(isExpanded: true, isMobile: true),
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: 1,
              child: _buildNowServingPanel(isExpanded: true, isMobile: true),
            ),
          ],
        );

      case TvQueueLayoutMode.threeColumn:
        return Column(
          children: [
            if (current != null) ...[
              _buildActiveCallBanner(current, isMobile: true),
              const SizedBox(height: 8),
            ],
            // QR Ringkas
            _buildMobileCompactQrBanner(),
            const SizedBox(height: 8),
            // Iklan Ringkas
            SizedBox(
              height: 100,
              child: _buildPromoCarouselPanel(isMobile: true),
            ),
            const SizedBox(height: 8),
            // Giliran
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _buildUpNextPanel(isMobile: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildNowServingPanel(isMobile: true)),
                ],
              ),
            ),
          ],
        );

      case TvQueueLayoutMode.adsAndQueue:
        return Column(
          children: [
            if (current != null) ...[
              _buildActiveCallBanner(current, isMobile: true),
              const SizedBox(height: 8),
            ],
            SizedBox(
              height: 120,
              child: _buildPromoCarouselPanel(isMobile: true),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: _buildUpNextPanel(isMobile: true)),
                  const SizedBox(height: 8),
                  Expanded(child: _buildNowServingPanel(isMobile: true)),
                ],
              ),
            ),
          ],
        );

      case TvQueueLayoutMode.queueOnly:
        return Column(
          children: [
            if (current != null) ...[
              _buildActiveCallBanner(current, isMobile: true),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: Column(
                children: [
                  Expanded(child: _buildUpNextPanel(isExpanded: true, isMobile: true)),
                  const SizedBox(height: 8),
                  Expanded(child: _buildNowServingPanel(isExpanded: true, isMobile: true)),
                ],
              ),
            ),
          ],
        );
    }
  }

  // ===========================================================================
  // SUSUN ATUR MOD SKRIN LEBAR / TV LANDSKAP (WIDESCREEN / TV)
  // ===========================================================================

  Widget _buildWidescreenLayoutBody(QueueTicketModel? current) {
    switch (_layoutMode) {
      case TvQueueLayoutMode.queueAndQr:
        return _buildWidescreenQueueAndQrLayout(current);
      case TvQueueLayoutMode.threeColumn:
        return _buildWidescreenThreeColumnLayout(current);
      case TvQueueLayoutMode.adsAndQueue:
        return _buildWidescreenAdsAndQueueLayout(current);
      case TvQueueLayoutMode.queueOnly:
        return _buildWidescreenQueueOnlyLayout(current);
    }
  }

  // ---------------------------------------------------------------------------
  // WIDESCREEN 1: GILIRAN + QR (Kiri QR 1/5 • Kanan Expand Giliran 4/5)
  // ---------------------------------------------------------------------------

  Widget _buildWidescreenQueueAndQrLayout(QueueTicketModel? current) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kolum 1 (Kiri): Kod QR Padat TEPAT 1/5 (~20% skrin lebar)
        Expanded(
          flex: 2,
          child: _buildCompactQrPanel(),
        ),
        const SizedBox(width: 16),

        // Kolum 2 (Kanan): Kad Giliran Atas & Bawah Diperluas Luas (4/5 ~80% skrin)
        Expanded(
          flex: 8,
          child: Column(
            children: [
              if (current != null) ...[
                _buildActiveCallBanner(current),
                const SizedBox(height: 12),
              ],
              Expanded(
                flex: 1,
                child: _buildUpNextPanel(isExpanded: true),
              ),
              const SizedBox(height: 12),
              Expanded(
                flex: 1,
                child: _buildNowServingPanel(isExpanded: true),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // WIDESCREEN 2: LENGKAP (3-Kolum: Kiri QR 1/5 • Tengah Iklan • Kanan Giliran)
  // ---------------------------------------------------------------------------

  Widget _buildWidescreenThreeColumnLayout(QueueTicketModel? current) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kolum 1 (Kiri): Kod QR Jelas & Mudah Imbas (~27% skrin)
        Expanded(
          flex: 3,
          child: _buildCompactQrPanel(),
        ),
        const SizedBox(width: 14),

        // Kolum 2 (Tengah): Iklan & Promosi / Panggilan Aktif Hero (~42% skrin)
        Expanded(
          flex: 4,
          child: current != null
              ? _buildActiveCallHero(current)
              : _buildPromoCarouselPanel(),
        ),
        const SizedBox(width: 14),

        // Kolum 3 (Kanan): Giliran Menunggu & Sedang Dilayan (~38% skrin)
        Expanded(
          flex: 4,
          child: Column(
            children: [
              Expanded(
                flex: 1,
                child: _buildUpNextPanel(),
              ),
              const SizedBox(height: 12),
              Expanded(
                flex: 1,
                child: _buildNowServingPanel(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // WIDESCREEN 3: IKLAN + GILIRAN (Kiri Iklan Luas • Kanan Status Giliran)
  // ---------------------------------------------------------------------------

  Widget _buildWidescreenAdsAndQueueLayout(QueueTicketModel? current) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kolum 1 (Kiri): Iklan & Promosi Digital Signage Luas (flex: 6)
        Expanded(
          flex: 6,
          child: current != null
              ? _buildActiveCallHero(current)
              : _buildPromoCarouselPanel(isWide: true),
        ),
        const SizedBox(width: 16),

        // Kolum 2 (Kanan): Status Giliran (flex: 4)
        Expanded(
          flex: 4,
          child: Column(
            children: [
              Expanded(
                flex: 1,
                child: _buildUpNextPanel(),
              ),
              const SizedBox(height: 12),
              Expanded(
                flex: 1,
                child: _buildNowServingPanel(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // WIDESCREEN 4: GILIRAN SAHAJA (100% Papan Giliran Penuh Skrin)
  // ---------------------------------------------------------------------------

  Widget _buildWidescreenQueueOnlyLayout(QueueTicketModel? current) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kiri: Panggilan Aktif atau Sedang Dilayan Utama (flex: 5)
        Expanded(
          flex: 5,
          child: current != null
              ? _buildActiveCallHero(current)
              : _buildNowServingPanel(isExpanded: true),
        ),
        const SizedBox(width: 16),

        // Kanan: Giliran Seterusnya Penuh (flex: 5)
        Expanded(
          flex: 5,
          child: _buildUpNextPanel(isExpanded: true),
        ),
      ],
    );
  }

  // ===========================================================================
  // KOMPONEN: BAR HEADER TV (DESKTOP / WIDESCREEN)
  // ===========================================================================

  Widget _buildTvHeader() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              GlassNavButton.back(
                context: context,
                size: 44,
                fallbackRoute: '/queue',
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const HugeIcon(icon: HugeIcons.strokeRoundedTv01, color: Color(0xFF42A5F5), size: 20),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PAPAN GILIRAN KEDAI LANGSUNG',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                  Text(
                    '$_businessName · Sistem Panggilan Pintar Ngam OS',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),

          // Pilihan Susun Atur, Kawalan Bunyi, Kiosk QR, & Jam
          Row(
            children: [
              // Butang Tukar Susun Atur
              InkWell(
                onTap: _showLayoutDialog,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const HugeIcon(icon: HugeIcons.strokeRoundedDashboardSquare01, color: Color(0xFF42A5F5), size: 15),
                      const SizedBox(width: 7),
                      Text(
                        _getLayoutModeShortLabel(),
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 4),
                      const HugeIcon(icon: HugeIcons.strokeRoundedArrowDown01, color: Colors.white70, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Butang On/Off Audio Chime
              IconButton(
                icon: HugeIcon(icon: _soundEnabled ? HugeIcons.strokeRoundedVolumeHigh : HugeIcons.strokeRoundedVolumeOff,
                  color: _soundEnabled ? const Color(0xFF34D399) : Colors.white38,
                  size: 20,
                ),
                tooltip: _soundEnabled ? 'Bunyi Loceng Aktif' : 'Bunyi Loceng Senyap',
                onPressed: _toggleSound,
              ),

              // Butang Kiosk QR Penuh
              IconButton(
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: Color(0xFF42A5F5), size: 22),
                tooltip: 'Buka Mod Kiosk QR Penuh',
                onPressed: _openFullscreenQrModal,
              ),
              const SizedBox(width: 8),

              Container(
                height: 22,
                width: 1,
                color: Colors.white12,
              ),
              const SizedBox(width: 14),

              // Jam & Tarikh
              const HugeIcon(icon: HugeIcons.strokeRoundedClock01, color: Color(0xFF34D399), size: 16),
              const SizedBox(width: 6),
              Text(
                DateFormat('hh:mm:ss a').format(_now),
                style: const TextStyle(
                  color: Color(0xFF34D399),
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 10),
              Text(
                DateFormat('d MMM yyyy').format(_now),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
        ),
      ),
    );
  }

  // ===========================================================================
  // KOMPONEN: BAR HEADER MUDAH ALIH (MOBILE HEADER - TIADA OVERFLOW)
  // ===========================================================================

  Widget _buildMobileHeader() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
        children: [
          GlassNavButton.back(
            context: context,
            size: 44,
            fallbackRoute: '/queue',
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const HugeIcon(icon: HugeIcons.strokeRoundedTv01, color: Color(0xFF42A5F5), size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'PAPAN GILIRAN TV',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  _businessName.isNotEmpty ? _businessName : 'KEDAI ANDA',
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          // Butang Susun Atur Ringkas
          InkWell(
            onTap: _showLayoutDialog,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const HugeIcon(icon: HugeIcons.strokeRoundedDashboardSquare01, color: Color(0xFF42A5F5), size: 13),
                  const SizedBox(width: 5),
                  Text(
                    _getLayoutModeShortLabel(),
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                  const HugeIcon(icon: HugeIcons.strokeRoundedArrowDown01, color: Colors.white70, size: 16),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Butang Bunyi
          IconButton(
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(6),
            icon: HugeIcon(icon: _soundEnabled ? HugeIcons.strokeRoundedVolumeHigh : HugeIcons.strokeRoundedVolumeOff,
              color: _soundEnabled ? const Color(0xFF34D399) : Colors.white38,
              size: 18,
            ),
            onPressed: _toggleSound,
          ),
        ],
      ),
        ),
      ),
    );
  }

  // ===========================================================================
  // KOMPONEN: KOD QR BANNER MUDAH ALIH (1/5 TINGGI SKRIN - HANYA ~105PX)
  // ===========================================================================

  Widget _buildMobileCompactQrBanner() {
    return Container(
      height: 125,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.5,
          colors: [
            const Color(0xFF1E3A8A).withValues(alpha: 0.35),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF3B82F6).withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          // Kod QR Diperbesar & Ikut Ketinggian Banner (100px)
          GestureDetector(
            onTap: _openFullscreenQrModal,
            child: Container(
              width: 104,
              height: 104,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF3B82F6), width: 2),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.3),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: QrImageView(
                data: _qrUrl,
                size: 94,
                version: QrVersions.auto,
                gapless: true,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
          ),
          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'IMBAS UNTUK AMBIL NOMBOR',
                        style: TextStyle(
                          color: Color(0xFF42A5F5),
                          fontWeight: FontWeight.w900,
                          fontSize: 9,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _openFullscreenQrModal,
                      child: const Row(
                        children: [
                          HugeIcon(icon: HugeIcons.strokeRoundedZoomInArea, size: 12, color: Colors.white38),
                          SizedBox(width: 2),
                          Text('Besarkan', style: TextStyle(color: Colors.white38, fontSize: 9)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  (_businessName.isNotEmpty ? _businessName : 'KEDAI ANDA').toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _shortUrlDisplay,
                  style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // KOMPONEN: KOD QR PADAT 1/5 WIDESCREEN (IKUT CONTAINER & SAIZ DINAMIK)
  // ===========================================================================

  Widget _buildCompactQrPanel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.2,
          colors: [
            const Color(0xFF1E3A8A).withValues(alpha: 0.35),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF3B82F6).withValues(alpha: 0.45),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
            blurRadius: 24,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        children: [
          // Header Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HugeIcon(icon: HugeIcons.strokeRoundedQrCode01, color: Color(0xFF42A5F5), size: 13),
                SizedBox(width: 6),
                Text(
                  'IMBAS AMBIL NOMBOR',
                  style: TextStyle(
                    color: Color(0xFF42A5F5),
                    fontWeight: FontWeight.w900,
                    fontSize: 9.5,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Business Name & Tagline
          Text(
            (_businessName.isNotEmpty ? _businessName : 'KEDAI ANDA').toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Sertai giliran dari telefon anda',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 10),
          ),
          const SizedBox(height: 6),

          // 🟢 KOD QR DINAMIK: Mengisi ruang container dengan padding kecil kemas
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availableWidth = constraints.maxWidth;
                final availableHeight = constraints.maxHeight;
                // Ambil dimensi segiempat sama terbesar yang muat dalam container
                final maxSide = math.min(availableWidth, availableHeight);
                // Had saiz dinamik: fleksibel & lebih besar untuk imbasan jauh
                final qrBoxSize = (maxSide - 4).clamp(150.0, 480.0);
                final qrCodeSize = (qrBoxSize - 12).clamp(138.0, 468.0);

                return Center(
                  child: GestureDetector(
                    onTap: _openFullscreenQrModal,
                    child: Container(
                      width: qrBoxSize,
                      height: qrBoxSize,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF3B82F6),
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF3B82F6).withValues(alpha: 0.35),
                            blurRadius: 20,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: _businessSlug.isEmpty
                          ? const Center(
                              child: SizedBox(
                                width: 32,
                                height: 32,
                                child: CircularProgressIndicator(color: Color(0xFF3B82F6), strokeWidth: 3),
                              ),
                            )
                          : QrImageView(
                              data: _qrUrl,
                              size: qrCodeSize,
                              version: QrVersions.auto,
                              gapless: true,
                              errorCorrectionLevel: QrErrorCorrectLevel.M,
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),

          // Short URL Pill (ngam.dev)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedGlobe02, color: Color(0xFF34D399), size: 12),
                const SizedBox(width: 5),
                Text(
                  _shortUrlDisplay,
                  style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // 3 Step Guide (Horizontal Row untuk jimat ruang menegak)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildStepMiniRow('1', 'Kamera'),
              const SizedBox(width: 8),
              _buildStepMiniRow('2', 'Imbas'),
              const SizedBox(width: 8),
              _buildStepMiniRow('3', 'Telefon'),
            ],
          ),
          const SizedBox(height: 4),

          // Tap to Enlarge Hint
          InkWell(
            onTap: _openFullscreenQrModal,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedZoomInArea, color: Colors.white.withValues(alpha: 0.4), size: 13),
                  const SizedBox(width: 4),
                  Text(
                    'Ketik untuk besarkan QR',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 9.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepMiniRow(String step, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 15,
          height: 15,
          decoration: const BoxDecoration(
            color: Color(0xFF42A5F5),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              step,
              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  // ===========================================================================
  // KOMPONEN: IKLAN & PROMOSI DIGITAL SIGNAGE (Promo Carousel Panel)
  // ===========================================================================

  Widget _buildPromoCarouselPanel({bool isWide = false, bool isMobile = false}) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(isMobile ? 16 : 24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Stack(
        children: [
          PageView(
            controller: _promoPageController,
            onPageChanged: (idx) => setState(() => _currentPromoPage = idx),
            children: [
              _buildPromoSlide1(isMobile: isMobile),
              _buildPromoSlide2(isMobile: isMobile),
              _buildPromoSlide3(isMobile: isMobile),
            ],
          ),

          // Butang Ubah Iklan (Top Right)
          Positioned(
            top: isMobile ? 8 : 12,
            right: isMobile ? 8 : 12,
            child: InkWell(
              onTap: _showEditPromoDialog,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(icon: HugeIcons.strokeRoundedPencilEdit02, color: Color(0xFFF59E0B), size: 13),
                    SizedBox(width: 3),
                    Text(
                      'Ubah Iklan',
                      style: TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Dots Indicator (Bottom Center)
          Positioned(
            bottom: isMobile ? 6 : 12,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(3, (idx) {
                final isCurrent = _currentPromoPage == idx;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: isCurrent ? 14 : 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: isCurrent ? const Color(0xFF42A5F5) : Colors.white24,
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  // Slide 1: Selamat Datang & Profil Kedai
  Widget _buildPromoSlide1({bool isMobile = false}) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 12 : 24),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.2,
          colors: [
            const Color(0xFF1E1B4B).withValues(alpha: 0.6),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(isMobile ? 16 : 24),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedSparkles, color: Color(0xFF818CF8), size: 13),
                const SizedBox(width: 5),
                Text(
                  'SELAMAT DATANG',
                  style: TextStyle(color: const Color(0xFF818CF8), fontSize: isMobile ? 9 : 10.5, fontWeight: FontWeight.w900, letterSpacing: 0.8),
                ),
              ],
            ),
          ),
          SizedBox(height: isMobile ? 6 : 12),
          Text(
            (_businessName.isNotEmpty ? _businessName : 'KEDAI ANDA').toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: isMobile ? 16 : 24,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
          if (!isMobile) ...[
            const SizedBox(height: 6),
            const Text(
              'Sila perhatikan skrin atau tunggu notifikasi telefon apabila nombor giliran anda dipanggil.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3),
            ),
          ],
          SizedBox(height: isMobile ? 6 : 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 12, vertical: isMobile ? 4 : 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HugeIcon(icon: HugeIcons.strokeRoundedWifi01, color: const Color(0xFF34D399), size: isMobile ? 13 : 15),
                const SizedBox(width: 6),
                Text(
                  _wifiInfo,
                  style: TextStyle(color: const Color(0xFF34D399), fontSize: isMobile ? 10 : 11.5, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Slide 2: Promosi & Ganjaran Kedai (Customizable)
  Widget _buildPromoSlide2({bool isMobile = false}) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 12 : 24),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.2,
          colors: [
            const Color(0xFF78350F).withValues(alpha: 0.5),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(isMobile ? 16 : 24),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedTag01, color: Color(0xFFF59E0B), size: 13),
                const SizedBox(width: 5),
                Text(
                  'PROMOSI & TAWARAN',
                  style: TextStyle(color: const Color(0xFFF59E0B), fontSize: isMobile ? 9 : 10.5, fontWeight: FontWeight.w900, letterSpacing: 0.8),
                ),
              ],
            ),
          ),
          SizedBox(height: isMobile ? 6 : 12),
          Text(
            _promoTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: isMobile ? 15 : 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (!isMobile) ...[
            const SizedBox(height: 6),
            Text(
              _promoDesc,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3),
            ),
          ],
        ],
      ),
    );
  }

  // Slide 3: Pembayaran & Servis Pintar Cashless
  Widget _buildPromoSlide3({bool isMobile = false}) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 12 : 24),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.2,
          colors: [
            const Color(0xFF064E3B).withValues(alpha: 0.5),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(isMobile ? 16 : 24),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedCreditCard, color: const Color(0xFF34D399), size: isMobile ? 14 : 16),
              const SizedBox(width: 6),
              Text(
                'PEMBAYARAN CASHLESS',
                style: TextStyle(color: const Color(0xFF34D399), fontSize: isMobile ? 9 : 10.5, fontWeight: FontWeight.w900, letterSpacing: 0.8),
              ),
            ],
          ),
          SizedBox(height: isMobile ? 6 : 12),
          Text(
            'DuitNow QR & Kad Diterima',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: isMobile ? 15 : 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (!isMobile) ...[
            const SizedBox(height: 6),
            const Text(
              'Nikmati pengalaman pembayaran mudah dan pantas melalui DuitNow National QR, Kad Debit/Kredit, dan e-Dompet utama.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // KOMPONEN: PANGGILAN AKTIF HERO (Giant Call Hero)
  // ===========================================================================

  Widget _buildActiveCallHero(QueueTicketModel current) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 1.2,
          colors: [
            const Color(0xFF1E3A8A).withValues(alpha: 0.55),
            const Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF3B82F6),
          width: 2.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.35),
            blurRadius: 36,
            spreadRadius: 3,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Tag Nombor Dipanggil
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFEF4444)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4444),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'NOMBOR GILIRAN DIPANGGIL SEKARANG',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Giant Ticket Number
          FittedBox(
            child: Text(
              current.ticketNumber,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 90,
                fontWeight: FontWeight.w900,
                letterSpacing: 4,
                shadows: [
                  Shadow(color: Color(0xFF3B82F6), blurRadius: 40),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Destination Station / Kaunter / Kerusi
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF10B981), width: 1.5),
            ),
            child: Text(
              'SILA KE: ${current.stationOrChair ?? "KAUNTER UTAMA"}',
              style: const TextStyle(
                color: Color(0xFF34D399),
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 10),

          Text(
            current.customerName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Servis: ${current.serviceName ?? "Servis Am"}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  // Banner Panggilan Aktif (Horizontal)
  Widget _buildActiveCallBanner(QueueTicketModel current, {bool isMobile = false}) {
    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)]),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF3B82F6), width: 1.5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(6)),
                  child: const Text('DIPANGGIL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 9)),
                ),
                const SizedBox(width: 8),
                Text(
                  current.ticketNumber,
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF10B981)),
              ),
              child: Text(
                current.stationOrChair ?? "KAUNTER UTAMA",
                style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 11),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF3B82F6), width: 2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'DIPANGGIL',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
                ),
              ),
              const SizedBox(width: 14),
              Text(
                current.ticketNumber,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(width: 14),
              Text(
                '•  ${current.customerName}',
                style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF10B981)),
            ),
            child: Text(
              'SILA KE: ${current.stationOrChair ?? "KAUNTER UTAMA"}',
              style: const TextStyle(
                color: Color(0xFF34D399),
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // KOMPONEN: GILIRAN SETERUSNYA (UP NEXT)
  // ===========================================================================

  Widget _buildUpNextPanel({bool isExpanded = false, bool isMobile = false}) {
    final list = _upNextTickets;
    final totalWaiting = _tickets.where((t) => t.status == 'waiting').length;

    return Container(
      padding: EdgeInsets.all(isMobile ? 10 : (isExpanded ? 18 : 14)),
      decoration: BoxDecoration(
        color: const Color(0xFF141424),
        borderRadius: BorderRadius.circular(isMobile ? 14 : 20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedHourglass, color: Color(0xFFF59E0B), size: 16),
              const SizedBox(width: 7),
              Text(
                'GILIRAN SETERUSNYA',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: isMobile ? 11.5 : (isExpanded ? 13.5 : 12.5),
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$totalWaiting menunggu',
                  style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          SizedBox(height: isMobile ? 8 : (isExpanded ? 12 : 8)),

          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text('Tiada senarai menunggu', style: TextStyle(color: Colors.white38, fontSize: 11)),
                  )
                : isMobile
                    ? ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (ctx, idx) {
                          final t = list[idx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1A2E),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '#${idx + 1}',
                                      style: const TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      t.ticketNumber,
                                      style: const TextStyle(
                                        color: Color(0xFFF59E0B),
                                        fontWeight: FontWeight.w900,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  t.customerName,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    : isExpanded
                        ? _buildExpandedUpNextGrid(list)
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (ctx, idx) {
                              final t = list[idx];
                              return Container(
                                margin: const EdgeInsets.only(bottom: 7),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1A1A2E),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          '#${idx + 1}',
                                          style: const TextStyle(color: Colors.white38, fontSize: 12, fontWeight: FontWeight.bold),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          t.ticketNumber,
                                          style: const TextStyle(
                                            color: Color(0xFFF59E0B),
                                            fontWeight: FontWeight.w900,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      t.customerName,
                                      style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  // Grid Luas untuk Up Next (Widescreen)
  Widget _buildExpandedUpNextGrid(List<QueueTicketModel> list) {
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.3,
      ),
      itemCount: list.length,
      itemBuilder: (ctx, idx) {
        final t = list[idx];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A2E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '#${idx + 1}',
                  style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.ticketNumber,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      t.customerName,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // KOMPONEN: SEDANG DILAYAN (NOW SERVING)
  // ===========================================================================

  Widget _buildNowServingPanel({bool isExpanded = false, bool isMobile = false}) {
    final list = _nowServingTickets;

    return Container(
      padding: EdgeInsets.all(isMobile ? 10 : (isExpanded ? 18 : 14)),
      decoration: BoxDecoration(
        color: const Color(0xFF141424),
        borderRadius: BorderRadius.circular(isMobile ? 14 : 20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedUserGroup, color: Color(0xFF10B981), size: 16),
              const SizedBox(width: 7),
              Text(
                'SEDANG DILAYAN',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: isMobile ? 11.5 : (isExpanded ? 13.5 : 12.5),
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${list.length} aktif',
                  style: const TextStyle(color: Color(0xFF10B981), fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          SizedBox(height: isMobile ? 8 : (isExpanded ? 12 : 8)),

          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text('Tiada servis aktif', style: TextStyle(color: Colors.white38, fontSize: 11)),
                  )
                : isMobile
                    ? ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (ctx, idx) {
                          final t = list[idx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1A2E),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      t.ticketNumber,
                                      style: const TextStyle(
                                        color: Color(0xFF10B981),
                                        fontWeight: FontWeight.w900,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      t.stationOrChair ?? 'Kaunter Utama',
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                    ),
                                  ],
                                ),
                                Text(
                                  t.customerName,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    : isExpanded
                        ? _buildExpandedNowServingGrid(list)
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (ctx, idx) {
                              final t = list[idx];
                              return Container(
                                margin: const EdgeInsets.only(bottom: 7),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1A1A2E),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          t.ticketNumber,
                                          style: const TextStyle(
                                            color: Color(0xFF10B981),
                                            fontWeight: FontWeight.w900,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          t.stationOrChair ?? 'Kaunter Utama',
                                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      t.customerName,
                                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  // Grid Luas untuk Now Serving (Widescreen)
  Widget _buildExpandedNowServingGrid(List<QueueTicketModel> list) {
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.3,
      ),
      itemCount: list.length,
      itemBuilder: (ctx, idx) {
        final t = list[idx];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A2E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Text(
                t.ticketNumber,
                style: const TextStyle(
                  color: Color(0xFF34D399),
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.stationOrChair ?? 'Kaunter Utama',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                    Text(
                      t.customerName,
                      style: const TextStyle(color: Colors.white60, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // KOMPONEN: BAR TICKER FOOTER TV
  // ===========================================================================

  Widget _buildTvFooter({bool isMobile = false}) {
    final waitingCount = _tickets.where((t) => t.status == 'waiting').length;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF141424),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF34D399),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$waitingCount menunggu',
                  style: const TextStyle(color: Color(0xFF42A5F5), fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            InkWell(
              onTap: _openFullscreenQrModal,
              child: const Row(
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedFullScreen, color: Color(0xFF42A5F5), size: 14),
                  SizedBox(width: 3),
                  Text(
                    'Kiosk QR',
                    style: TextStyle(color: Color(0xFF42A5F5), fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF141424),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Color(0xFF34D399),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'SISTEM GILIRAN PINTAR AKTIF',
                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              const SizedBox(width: 12),
              Container(
                height: 12,
                width: 1,
                color: Colors.white12,
              ),
              const SizedBox(width: 12),
              Text(
                '$waitingCount pelanggan dalam senarai menunggu',
                style: const TextStyle(color: Color(0xFF42A5F5), fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ),

          Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedInformationCircle, color: Colors.white38, size: 13),
              const SizedBox(width: 6),
              const Text(
                'Sila perhatikan skrin atau notifikasi telefon apabila nombor dipanggil',
                style: TextStyle(color: Colors.white54, fontSize: 10.5),
              ),
              const SizedBox(width: 12),
              InkWell(
                onTap: _openFullscreenQrModal,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: const Row(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedFullScreen, color: Color(0xFF42A5F5), size: 14),
                      SizedBox(width: 4),
                      Text(
                        'Kiosk QR',
                        style: TextStyle(color: Color(0xFF42A5F5), fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
