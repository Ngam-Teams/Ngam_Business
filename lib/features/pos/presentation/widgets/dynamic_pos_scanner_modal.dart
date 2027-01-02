import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/sound_service.dart';
import '../../../../core/utils/camera_cleanup.dart';
import '../../../../core/utils/ngam_ref.dart';
import '../../../../core/utils/web_qr_decoder/web_qr_decoder.dart';
import '../../../../widgets/glass_nav_button.dart';
import '../../../../widgets/glass_pill_tab_bar.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../customers/data/membership_service.dart';
import '../../../promotions/data/voucher_service.dart';
import '../../../promotions/models/voucher_model.dart';
import '../../../settings/data/business_service.dart';
import '../../models/product_model.dart';

// =============================================================================
// Dynamic Scan Result Enums & Models
// =============================================================================

enum DynamicScanType { member, voucherDiscount, freeRewardItem }

class DynamicScanResult {
  final DynamicScanType type;
  final CustomerMember? member;
  final String? voucherCode;
  final String? voucherId;
  final double discountAmount;
  final String? rewardItemName;
  final ProductModel? rewardProduct;
  final String message;

  const DynamicScanResult({
    required this.type,
    this.member,
    this.voucherCode,
    this.voucherId,
    this.discountAmount = 0.0,
    this.rewardItemName,
    this.rewardProduct,
    required this.message,
  });

  factory DynamicScanResult.member(CustomerMember member) => DynamicScanResult(
    type: DynamicScanType.member,
    member: member,
    message: 'Ahli "${member.name}" (${member.tierBadge}) berjaya dipautkan!',
  );

  factory DynamicScanResult.freeRewardItem({
    required String rewardItemName,
    String? voucherCode,
    String? voucherId,
    ProductModel? product,
  }) => DynamicScanResult(
    type: DynamicScanType.freeRewardItem,
    rewardItemName: rewardItemName,
    voucherCode: voucherCode,
    voucherId: voucherId,
    rewardProduct: product,
    message: 'Ganjaran Penebusan: Percuma 1x $rewardItemName dimasukkan ke dalam resit!',
  );

  factory DynamicScanResult.voucherDiscount({
    required String voucherCode,
    required String voucherId,
    required double discountAmount,
  }) => DynamicScanResult(
    type: DynamicScanType.voucherDiscount,
    voucherCode: voucherCode,
    voucherId: voucherId,
    discountAmount: discountAmount,
    message: 'Baucar "$voucherCode" berjaya digunakan! Jimat RM ${discountAmount.toStringAsFixed(2)}',
  );
}

// =============================================================================
// Dynamic POS Scanner Modal
// =============================================================================

class DynamicPosScannerModal extends StatefulWidget {
  final double currentSubtotal;
  final List<ProductModel> availableProducts;
  final CustomerMember? currentMember;

  const DynamicPosScannerModal({
    super.key,
    required this.currentSubtotal,
    this.availableProducts = const [],
    this.currentMember,
  });

  static Future<DynamicScanResult?> show({
    required BuildContext context,
    required double currentSubtotal,
    List<ProductModel> availableProducts = const [],
    CustomerMember? currentMember,
  }) async {
    return await Navigator.of(context).push<DynamicScanResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => DynamicPosScannerModal(
          currentSubtotal: currentSubtotal,
          availableProducts: availableProducts,
          currentMember: currentMember,
        ),
      ),
    );
  }

  @override
  State<DynamicPosScannerModal> createState() => _DynamicPosScannerModalState();
}

class _DynamicPosScannerModalState extends State<DynamicPosScannerModal>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final MembershipService _memberService = MembershipService();
  final VoucherService _voucherService = VoucherService();

  late AnimationController _laserAnim;
  int _activeTab = 1; // 1: Pilih Ahli, 2: Daftar Baru, 3: Baucar & Reward (in bottom tools sheet)
  bool _showToolsSheet = false;
  bool _isResolving = false;
  bool _isProcessingImage = false;
  String? _statusError;

  // Camera Scanner on Tablet / Phone
  MobileScannerController? _cameraController;
  bool _isCameraActive = true;
  bool _torchOn = false;
  String? _lastScannedCode;
  DateTime? _lastScannedTime;

  bool get _isCameraSupported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  // New walk-in member registration controllers
  final TextEditingController _newNameCtrl = TextEditingController();
  final TextEditingController _newPhoneCtrl = TextEditingController();

  List<VoucherModel> _cachedVouchers = [];
  bool _loadingVouchers = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _laserAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    if (_isCameraSupported) {
      _cameraController = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
        facing: CameraFacing.back,
        torchEnabled: false,
      );
    }

    _loadActiveVouchers();
  }

  void _forceStopCamera() {
    _cameraController?.stop().catchError((_) {});
    stopAllWebCameraStreams(scheduleDelayedSweep: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _forceStopCamera();
    } else if (state == AppLifecycleState.resumed &&
        mounted &&
        _isCameraActive &&
        !_showToolsSheet) {
      _cameraController?.start().catchError((_) {});
    }
  }

  @override
  void deactivate() {
    _forceStopCamera();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.stop().catchError((_) {});
    _cameraController?.dispose();
    stopAllWebCameraStreams(scheduleDelayedSweep: true);
    _laserAnim.dispose();
    _inputCtrl.dispose();
    _inputFocus.dispose();
    _newNameCtrl.dispose();
    _newPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleTorch() async {
    if (_cameraController == null) return;
    try {
      await _cameraController!.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  Future<void> _switchCamera() async {
    if (_cameraController == null) return;
    try {
      await _cameraController!.switchCamera();
    } catch (_) {}
  }

  void _toggleCameraPower() {
    setState(() {
      _isCameraActive = !_isCameraActive;
      if (_isCameraActive) {
        _cameraController?.start();
      } else {
        _forceStopCamera();
      }
    });
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_isResolving) return;
    final now = DateTime.now();
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue;
      if (code != null && code.trim().isNotEmpty) {
        final trimmed = code.trim();
        // Debounce if the same code was scanned within 2 seconds
        if (_lastScannedCode == trimmed &&
            _lastScannedTime != null &&
            now.difference(_lastScannedTime!).inMilliseconds < 2000) {
          return;
        }
        _lastScannedCode = trimmed;
        _lastScannedTime = now;
        _inputCtrl.text = trimmed;
        _resolveCode(trimmed);
        break;
      }
    }
  }

  Future<void> _loadActiveVouchers() async {
    setState(() => _loadingVouchers = true);
    try {
      final list = await _voucherService.fetchVouchers();
      if (mounted) {
        setState(() {
          _cachedVouchers = list.where((v) => v.isActive && !v.isExpired).toList();
          _loadingVouchers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingVouchers = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Dynamic Smart Resolver Engine
  // ---------------------------------------------------------------------------

  Future<void> _resolveCode(String rawInput) async {
    final query = rawInput.trim();
    if (query.isEmpty) return;

    setState(() {
      _isResolving = true;
      _statusError = null;
    });

    try {
      final upperQuery = query.toUpperCase();
      final digitsOnly = query.replaceAll(RegExp(r'\D'), '');

      // 0A. Semak jika ia adalah QR Pengambilan Pesanan (NGAM-ORDER:<id>)
      if (upperQuery.startsWith('NGAM-ORDER:')) {
        final orderId = query.substring('NGAM-ORDER:'.length).trim();
        if (orderId.isNotEmpty) {
          final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
          final shopId = profile?['id']?.toString();
          if (shopId == null || shopId.isEmpty) {
            if (mounted) {
              setState(() {
                _isResolving = false;
                _statusError = 'pos.shop_id_missing'.tr();
              });
            }
            return;
          }
          await Supabase.instance.client.from('orders').update({
            'status': 'completed',
            'payment_status': 'paid',
          }).eq('id', orderId).eq('business_id', shopId);
          SoundService.instance.playOrderChime();
          if (mounted) {
            setState(() {
              _isResolving = false;
             _statusError ='Pesanan #${NgamRef.order(orderId)} disahkan selesai diambil!';
            });
          }
          return;
        }
      }

      // 0B. Semak jika ia adalah QR Tiket Tempahan (ID:...|SHOP:... atau NB... / RZRV-...)
      if (upperQuery.startsWith('ID:') ||
          upperQuery.contains('|SHOP:') ||
          upperQuery.contains('RZRV-') ||
          NgamRef.isBookingReference(upperQuery)) {
        String bookingId = query;
        final idMatch = RegExp(r'ID:([^|]+)', caseSensitive: false).firstMatch(query);
        if (idMatch != null) {
          bookingId = idMatch.group(1)!.trim();
        } else {
          final m = RegExp(r'(NB\d{6}[A-Z0-9]{6}|RZRV-[A-Z0-9-]+)', caseSensitive: false).firstMatch(query);
          if (m != null) bookingId = m.group(1)!;
        }
        final handled = await _verifyAndCompleteBooking(bookingId);
        if (handled) return;
      }

      // 0C. Semak jika ia adalah QR Tiket Giliran (NGAM_QUEUE:<ticketId>:<ticketNum>)
      if (upperQuery.startsWith('NGAM_QUEUE:') || upperQuery.startsWith('NGAM-QUEUE:')) {
        final rawQueue = query.substring(11).trim();
        final parts = rawQueue.split(':');
        final ticketId = parts.first.trim();
        final ticketLabel = parts.length > 1 ? parts[1].trim() : ticketId;
        if (ticketId.isNotEmpty) {
          final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
          final shopId = profile?['id']?.toString();
          if (shopId == null || shopId.isEmpty) {
            if (mounted) {
              setState(() {
                _isResolving = false;
                _statusError = 'pos.shop_id_missing'.tr();
              });
            }
            return;
          }
          await Supabase.instance.client.from('queue_tickets').update({
            'status': 'serving',
            'serving_at': DateTime.now().toIso8601String(),
          }).eq('id', ticketId).eq('business_id', shopId);
          SoundService.instance.playOrderChime();
          if (mounted) {
            setState(() {
              _isResolving = false;
             _statusError ='Tiket Giliran $ticketLabel disahkan hadir & sedang dilayan!';
            });
          }
          return;
        }
      }

      // 1. Semak jika ia adalah KEAHLIAN PELANGGAN (Phone No., Universal QR, atau Kod Ahli)
      // Cth: '01123456789', '+6011...', 'NGAM-USER:<uuid>', 'NGM-XXXX', 'MEM-xxxx', 'NGAM-MEM-...'
      final isLikelyPhone = digitsOnly.length >= 9 && (digitsOnly.startsWith('01') || digitsOnly.startsWith('601'));
      final isMemberQr = upperQuery.startsWith('NGAM-USER:') ||
          upperQuery.startsWith('NGAM:USER:') ||
          upperQuery.startsWith('NGM-') ||
          upperQuery.startsWith('NGAM-MEM') ||
          upperQuery.startsWith('MEM-') ||
          upperQuery.startsWith('CUST-');

      if (isLikelyPhone || isMemberQr) {
        final member = await _memberService.findMember(query);
        if (member != null) {
          SoundService.instance.playOrderChime();
          if (mounted) {
            Navigator.of(context).pop(DynamicScanResult.member(member));
          }
          return;
        }
      }

      // 2. Semak jika ia adalah BAUCAR PROMOSI atau PENEBUSAN GANJARAN (termasuk NGAM_VOUCHER: / NGAM-VOUCHER:)
      String voucherQuery = query;
      if (upperQuery.startsWith('NGAM_VOUCHER:') || upperQuery.startsWith('NGAM-VOUCHER:')) {
        voucherQuery = query.substring(13).trim();
      } else if (upperQuery.startsWith('VOUCHER:')) {
        voucherQuery = query.substring(8).trim();
      }

      final voucherVal = await _voucherService.validateVoucherCode(
        code: voucherQuery,
        subtotal: widget.currentSubtotal,
      );

      if (voucherVal.isValid) {
        SoundService.instance.playOrderChime();

        if (voucherVal.isFreeItem || (voucherVal.rewardItemName != null && voucherVal.rewardItemName!.isNotEmpty)) {
          // Ganjaran Item / Servis Percuma -> Auto Masukkan ke resit!
          final rewardName = voucherVal.rewardItemName ?? voucherVal.title ?? 'Ganjaran Percuma';
          ProductModel? matchedProduct;

          for (final p in widget.availableProducts) {
            if (p.name.toLowerCase().contains(rewardName.toLowerCase()) ||
                rewardName.toLowerCase().contains(p.name.toLowerCase())) {
              matchedProduct = p;
              break;
            }
          }

          matchedProduct ??= ProductModel(
            id: 'reward-${DateTime.now().millisecondsSinceEpoch}',
            name: rewardName,
            itemType: 'product',
            price: 0.0,
          );

          if (mounted) {
            Navigator.of(context).pop(DynamicScanResult.freeRewardItem(
              rewardItemName: rewardName,
              voucherCode: voucherVal.code,
              voucherId: voucherVal.voucherId,
              product: matchedProduct,
            ));
          }
          return;
        } else {
          // Baucar Diskaun Tunai atau Peratusan
          if (mounted) {
            Navigator.of(context).pop(DynamicScanResult.voucherDiscount(
              voucherCode: voucherVal.code ?? query,
              voucherId: voucherVal.voucherId ?? '',
              discountAmount: voucherVal.discountAmount,
            ));
          }
          return;
        }
      }

      // 3. Jika bukan baucar sah, semak semula jika nama pelanggan wujud dalam direktori ahli
      final memberByName = await _memberService.findMember(query);
      if (memberByName != null) {
        SoundService.instance.playOrderChime();
        if (mounted) {
          Navigator.of(context).pop(DynamicScanResult.member(memberByName));
        }
        return;
      }

      // 4. Jika tiada padanan langsung
      setState(() {
        _statusError = 'Kod "$query" tidak ditemui dalam rekod keahlian atau senarai baucar.';
        _isResolving = false;
      });
    } catch (e) {
      setState(() {
        _statusError = 'Ralat pemprosesan imbasan: $e';
        _isResolving = false;
      });
    }
  }

  Future<bool> _verifyAndCompleteBooking(String bookingId) async {
    final cleanBookingId = bookingId.trim();
    if (cleanBookingId.isEmpty) return false;
    final upperCode = cleanBookingId.toUpperCase();

    final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
    final shopId = profile?['id']?.toString();
    if (shopId == null || shopId.isEmpty) return false;

    final rows = await Supabase.instance.client
        .from('bookings')
        .select('id, business_id, booking_metadata')
        .eq('business_id', shopId)
        .order('created_at', ascending: false)
        .limit(100);
    for (final r in (rows as List)) {
      final rowId = (r['id']?.toString() ?? '').toUpperCase();
      final meta = r['booking_metadata'] as Map<String, dynamic>? ?? {};
      final ref = (meta['booking_id'] ?? meta['short_ref'] ?? '').toString().toUpperCase();
      if (rowId == upperCode || ref == upperCode || (upperCode.length >= 6 && rowId.startsWith(upperCode))) {
        await Supabase.instance.client
            .from('bookings')
            .update({'status': 'in_progress'})
            .eq('id', r['id'])
            .eq('business_id', shopId);
        SoundService.instance.playOrderChime();
        if (mounted) {
          setState(() {
            _isResolving = false;
           _statusError ='Tiket Tempahan ${ref.isNotEmpty ? ref : cleanBookingId} berjaya Check-In!';
          });
        }
        return true;
      }
    }
    return false;
  }

  Future<void> _pickFromGallery() async {
    if (_isProcessingImage || _isResolving) return;
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(source: ImageSource.gallery);
      if (image == null || !mounted) return;

      setState(() => _isProcessingImage = true);

      if (kIsWeb) {
        final bytes = await image.readAsBytes();
        final String? decoded = await decodeQrFromImageBytesWeb(bytes);
        if (decoded != null && decoded.trim().isNotEmpty) {
          await _resolveCode(decoded);
          return;
        }
      } else if (_cameraController != null) {
        final BarcodeCapture? capture = await _cameraController!.analyzeImage(image.path);
        if (capture != null && capture.barcodes.isNotEmpty) {
          for (final barcode in capture.barcodes) {
            final code = barcode.rawValue;
            if (code != null && code.trim().isNotEmpty) {
              await _resolveCode(code);
              return;
            }
          }
        }
      }

      if (mounted) {
        showGlassToast(context, 'pos.scanner_gallery_no_qr'.tr(), isError: true);
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, e.toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _isProcessingImage = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Build UI — 1:1 Full-Screen Futuristic Scanner (OrderPickupQrScannerScreen)
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // 1. Live Full-Screen Camera Viewfinder
          if (_isCameraSupported && _cameraController != null && _isCameraActive)
            MobileScanner(
              controller: _cameraController!,
              onDetect: _onBarcodeDetected,
              errorBuilder: (context, error) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const HugeIcon(
                          icon: HugeIcons.strokeRoundedCameraOff01,
                          color: Colors.white54,
                          size: 56,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'pos.scanner_manual_hub_btn'.tr(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                );
              },
            )
          else
            Container(color: const Color(0xFF0A0E1A)),

          // 2. Dark Punch-Hole Reticle & Animated Cyan Laser
          _buildScannerOverlay(context),

          // 3. Top Floating Glass Action Bar (1:1 OrderPickupQrScannerScreen)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GlassNavButton.close(
                    context: context,
                    isDark: true,
                    size: 42,
                    iconSize: 22,
                  ),
                  GlassNavPill(
                    isDark: true,
                    items: [
                      GlassNavPillItem(
                        icon: HugeIcons.strokeRoundedImage01,
                        tooltip: 'pos.scanner_gallery_btn'.tr(),
                        onTap: _pickFromGallery,
                      ),
                      GlassNavPillItem(
                        icon: _torchOn ? HugeIcons.strokeRoundedFlash : HugeIcons.strokeRoundedFlashOff,
                        iconColor: _torchOn ? Colors.amber : Colors.white,
                        onTap: _toggleTorch,
                      ),
                      GlassNavPillItem(
                        icon: HugeIcons.strokeRoundedCameraRotated01,
                        onTap: _switchCamera,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 4. Bottom Glass Instructions Banner
          if (!_showToolsSheet)
            Positioned(
              bottom: 112,
              left: 24,
              right: 24,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3), width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.12),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedQrCode,
                              color: Color(0xFF00E5FF),
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'pos.scanner_point_title'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'pos.scanner_point_sub'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_statusError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _statusError!,
                            style: const TextStyle(
                              color: Color(0xFFFF6B6B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 5. Bottom Actions Row (Gallery + Manual / Member / Voucher Hub)
          if (!_showToolsSheet)
            Positioned(
              bottom: 38,
              left: 20,
              right: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.black.withValues(alpha: 0.65),
                      side: const BorderSide(color: Colors.white30),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                    ),
                    onPressed: _pickFromGallery,
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedImage01, size: 18, color: Color(0xFF42A5F5)),
                    label: Text(
                      'pos.scanner_gallery_btn'.tr(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        foregroundColor: const Color(0xFF0A0E1A),
                        backgroundColor: const Color(0xFF00E5FF),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                      ),
                      onPressed: () {
                        _forceStopCamera();
                        setState(() {
                          _showToolsSheet = true;
                          if (_activeTab == 0) _activeTab = 1;
                        });
                      },
                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedKeyboard, size: 18, color: Color(0xFF0A0E1A)),
                      label: Text(
                        'pos.scanner_manual_hub_btn'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // 6. Slide-Up Glass POS Tools Sheet (Manual Code + Pilih Ahli + Daftar Ahli + Baucar & Ganjaran)
          if (_showToolsSheet) _buildPosToolsSheet(context),

          // 7. Loading Overlay
          if (_isResolving || _isProcessingImage)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFF00E5FF)),
                    const SizedBox(height: 16),
                    Text(
                      'pos.scanner_resolving'.tr(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildScannerOverlay(BuildContext context) {
    return Stack(
      children: [
        ColorFiltered(
          colorFilter: ColorFilter.mode(
            Colors.black.withValues(alpha: 0.55),
            BlendMode.srcOut,
          ),
          child: Stack(
            children: [
              Container(
                decoration: const BoxDecoration(
                  color: Colors.black,
                  backgroundBlendMode: BlendMode.dstOut,
                ),
              ),
              Align(
                alignment: Alignment.center,
                child: Container(
                  width: 250,
                  height: 250,
                  decoration: BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.circular(36),
                  ),
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: 250,
            height: 250,
            child: Stack(
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36),
                    border: Border.all(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.85),
                      width: 2.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.22),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                ),
                AnimatedBuilder(
                  animation: _laserAnim,
                  builder: (_, __) {
                    return Positioned(
                      top: 24 + (_laserAnim.value * 200),
                      left: 18,
                      right: 18,
                      child: Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: const LinearGradient(
                            colors: [
                              Colors.transparent,
                              Color(0xFF00E5FF),
                              Colors.transparent,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.8),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPosToolsSheet(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.78;
    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            onTap: () {
              setState(() => _showToolsSheet = false);
              if (_isCameraActive) _cameraController?.start().catchError((_) {});
            },
            child: Container(color: Colors.black.withValues(alpha: 0.55)),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  constraints: BoxConstraints(maxHeight: maxH),
                  padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.viewInsetsOf(context).bottom + 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10131E).withValues(alpha: 0.92),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                    border: Border(
                      top: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Drag handle + close
                      Row(
                        children: [
                          const Spacer(),
                          Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  setState(() => _showToolsSheet = false);
                                  if (_isCameraActive) {
                                    _cameraController?.start().catchError((_) {});
                                  }
                                },
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white70, size: 20),
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Manual code input bar
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _inputCtrl,
                              focusNode: _inputFocus,
                              onSubmitted: _resolveCode,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5),
                              decoration: InputDecoration(
                                hintText: 'pos.scanner_manual_hint'.tr(),
                                hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                                prefixIcon: const Padding(
                                  padding: EdgeInsets.all(11),
                                  child: HugeIcon(
                                    icon: HugeIcons.strokeRoundedSearch01,
                                    color: Color(0xFF00E5FF),
                                    size: 17,
                                  ),
                                ),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.06),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color(0xFF00E5FF)),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00E5FF),
                              foregroundColor: const Color(0xFF0A0E1A),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              elevation: 0,
                            ),
                            onPressed: () => _resolveCode(_inputCtrl.text),
                            child: Text(
                              'pos.scanner_process_btn'.tr(),
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                      if (_statusError != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _statusError!,
                            style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      // Clean 3-tab selector (Pilih Ahli, Daftar Baru, Baucar & Ganjaran)
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            _buildSheetTab(1, 'scanner.tab_select_member'.tr()),
                            _buildSheetTab(2, 'scanner.tab_register'.tr()),
                            _buildSheetTab(3, 'scanner.tab_vouchers'.tr()),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Flexible(
                        child: SingleChildScrollView(
                          child: _activeTab == 2
                              ? _buildRegisterWalkInTab()
                              : (_activeTab == 3
                                  ? _buildVouchersAndRewardsTab()
                                  : _buildSelectMemberTab()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSheetTab(int idx, String label) {
    final active = _activeTab == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = idx),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: active ? Colors.white.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : Colors.white.withValues(alpha: 0.55),
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF00C853),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00C853).withValues(alpha: 0.3),
                  blurRadius: 10,
                ),
              ],
            ),
            child: const HugeIcon(icon: HugeIcons.strokeRoundedQrCode01, color: Colors.black, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pengimbas Pintar POS (Dynamic Scanner)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Imbas QR Keahlian, Baucar Diskaun, atau Tebus Ganjaran Percuma',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(null),
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54, size: 22),
            splashRadius: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: GlassPillTabBar(
        scrollable: true,
        selectedIndex: _activeTab,
        onTap: (index) => setState(() => _activeTab = index),
        items: const [
          GlassPillTabItem(label: 'Imbas', icon: HugeIcons.strokeRoundedFocusPoint),
          GlassPillTabItem(label: 'Ahli', icon: HugeIcons.strokeRoundedUserIdVerification),
          GlassPillTabItem(label: 'Daftar', icon: HugeIcons.strokeRoundedUserAdd01),
          GlassPillTabItem(label: 'Baucar', icon: HugeIcons.strokeRoundedTicket01),
        ],
      ),
    );
  }

  Widget _buildCurrentTabContent() {
    switch (_activeTab) {
      case 0:
        return _buildAutoScannerTab();
      case 1:
        return _buildSelectMemberTab();
      case 2:
        return _buildRegisterWalkInTab();
      case 3:
      default:
        return _buildVouchersAndRewardsTab();
    }
  }

  // ---------------------------------------------------------------------------
  // TAB 0: AUTO SCANNER HUD & BARCODE GUN LISTENER
  // ---------------------------------------------------------------------------

  Widget _buildAutoScannerTab() {
    return Column(
      children: [
        // Viewfinder HUD with Live Camera or Animated Laser & Scanner Gun HUD
        Container(
          height: 200,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (_isCameraSupported && _isCameraActive) ...[
                  // Live Camera View
                  Positioned.fill(
                    child: MobileScanner(
                      controller: _cameraController,
                      fit: BoxFit.cover,
                      onDetect: _onBarcodeDetected,
                      errorBuilder: (context, error) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const HugeIcon(icon: HugeIcons.strokeRoundedVideoOff, color: Colors.amber, size: 30),
                                const SizedBox(height: 6),
                                Text(
                                  'Akses kamera tidak aktif / peranti tidak menyokong.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // Slight vignette overlay for reticle and laser contrast
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 0.9,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.35),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  // Desktop / Manual Barcode Gun Guidance
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00C853).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: HugeIcon(icon: HugeIcons.strokeRoundedBarcodeScan,
                          color: const Color(0xFF00C853).withValues(alpha: 0.85),
                          size: 34,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _isCameraSupported
                            ? 'Kamera Dimatikan (Mod Imbasan Teks / Gun)'
                            : 'Mod Desktop POS — Halakan Barcode Scanner Gun',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _isCameraSupported
                            ? 'Tekan ikon kamera di atas untuk hidupkan kamera peranti'
                           :'Kamera langsung aktif automatik apabila dibuka di tablet atau telefon',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 10,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ],

                // Reticle Corners
                Positioned(
                  top: 14,
                  left: 14,
                  child: _hudCorner(top: true, left: true),
                ),
                Positioned(
                  top: 14,
                  right: 14,
                  child: _hudCorner(top: true, left: false),
                ),
                Positioned(
                  bottom: 14,
                  left: 14,
                  child: _hudCorner(top: false, left: true),
                ),
                Positioned(
                  bottom: 14,
                  right: 14,
                  child: _hudCorner(top: false, left: false),
                ),

                // Animated Scanning Laser Line
                AnimatedBuilder(
                  animation: _laserAnim,
                  builder: (context, _) {
                    return Positioned(
                      top: 18 + (_laserAnim.value * 156),
                      left: 24,
                      right: 24,
                      child: Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              Colors.transparent,
                              Color(0xFF00C853),
                              Color(0xFF69F0AE),
                              Color(0xFF00C853),
                              Colors.transparent,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00C853).withValues(alpha: 0.9),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                // Top HUD Bar (Badge + Controls)
                Positioned(
                  top: 10,
                  left: 20,
                  right: 20,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: (_isCameraSupported && _isCameraActive)
                                ? const Color(0xFF00C853).withValues(alpha: 0.6)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (_isCameraSupported && _isCameraActive)
                                    ? const Color(0xFF00C853)
                                    : Colors.white54,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              (_isCameraSupported && _isCameraActive)
                                  ? 'KAMERA AKTIF'
                                  : 'SCANNER GUN / INPUT',
                              style: TextStyle(
                                color: (_isCameraSupported && _isCameraActive)
                                    ? const Color(0xFF00C853)
                                    : Colors.white70,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (_isCameraSupported) ...[
                        _hudIconButton(
                          icon: _torchOn ? HugeIcons.strokeRoundedFlash : HugeIcons.strokeRoundedFlashOff,
                          color: _torchOn ? const Color(0xFFFFD600) : Colors.white70,
                          onPressed: _toggleTorch,
                          tooltip: 'Lampu Suluh',
                        ),
                        const SizedBox(width: 6),
                        _hudIconButton(
                          icon: HugeIcons.strokeRoundedCameraRotated01,
                          color: Colors.white70,
                          onPressed: _switchCamera,
                          tooltip: 'Tukar Kamera',
                        ),
                        const SizedBox(width: 6),
                        _hudIconButton(
                          icon: _isCameraActive ? HugeIcons.strokeRoundedVideo01 : HugeIcons.strokeRoundedVideoOff,
                          color: _isCameraActive ? const Color(0xFF00C853) : Colors.white38,
                          onPressed: _toggleCameraPower,
                          tooltip: _isCameraActive ? 'Matikan Kamera' : 'Hidupkan Kamera',
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Live Input TextField (Supports keyboard typing, paste, or hardware scanner gun)
        Row(
          children: [
            Expanded(
              child: Container(
                height: 48,
                padding: const EdgeInsets.only(left: 16, right: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Row(
                  children: [
                    const HugeIcon(icon: HugeIcons.strokeRoundedSearch01, color: Color(0xFF00C853), size: 19),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        focusNode: _inputFocus,
                        autofocus: true,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                        textInputAction: TextInputAction.go,
                        onSubmitted: (val) => _resolveCode(val),
                        decoration: InputDecoration(
                          hintText: 'Taip no. telefon, kod baucar, atau scan QR...',
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.35),
                            fontSize: 13.5,
                          ),
                          filled: false,
                          fillColor: Colors.transparent,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    if (_inputCtrl.text.isNotEmpty)
                      IconButton(
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white38, size: 18),
                        onPressed: () {
                          _inputCtrl.clear();
                          setState(() {});
                        },
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              onPressed: _isResolving || _inputCtrl.text.trim().isEmpty
                  ? null
                  : () => _resolveCode(_inputCtrl.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C853),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: _isResolving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : const Text('Proses', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ],
        ),

        if (_statusError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedAlertCircle, color: Colors.redAccent, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _statusError!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 18),

        // Quick Simulated Scan Shortcuts (Pintasan Pantas untuk Ujian & Kaunter Laju)
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Pintasan Pantas (Satu Tekan):',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _quickChip(
              icon: HugeIcons.strokeRoundedLocation01,
              label: 'Ahli: Danish (Gold VIP)',
              color: Colors.amber,
              onTap: () => _resolveCode('01123456789'),
            ),
            _quickChip(
              icon: HugeIcons.strokeRoundedLocation01,
              label: 'Ahli: Melissa (Cop Penuh)',
              color: const Color(0xFF42A5F5),
              onTap: () => _resolveCode('01233445566'),
            ),
            _quickChip(
              icon: HugeIcons.strokeRoundedGift,
              label: 'Ganjaran: Percuma Kopi',
              color: const Color(0xFFFF9800),
              onTap: () {
                // Auto insert free gift item
                Navigator.of(context).pop(DynamicScanResult.freeRewardItem(
                  rewardItemName: 'Kopi Latte Ais (Ganjaran Percuma)',
                  voucherCode: 'REDEEM-KOPI',
                  voucherId: 'reward-kopi-01',
                ));
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _hudCorner({required bool top, required bool left}) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        border: Border(
          top: top ? const BorderSide(color: Color(0xFF00C853), width: 3) : BorderSide.none,
          bottom: !top ? const BorderSide(color: Color(0xFF00C853), width: 3) : BorderSide.none,
          left: left ? const BorderSide(color: Color(0xFF00C853), width: 3) : BorderSide.none,
          right: !left ? const BorderSide(color: Color(0xFF00C853), width: 3) : BorderSide.none,
        ),
      ),
    );
  }

  Widget _hudIconButton({
    required List<List<dynamic>> icon,
    required Color color,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    final button = Material(
      color: Colors.black.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          ),
          child: HugeIcon(icon: icon, size: 15, color: color),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip, child: button);
    }
    return button;
  }

  Widget _quickChip({
    required List<List<dynamic>> icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HugeIcon(icon: icon, color: color, size: 14),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: PILIH AHLI WALK-IN (DIRECT LIST)
  // ---------------------------------------------------------------------------

  Widget _buildSelectMemberTab() {
    return FutureBuilder<List<CustomerMember>>(
      future: _memberService.getLoyaltyMembers(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
        }
        final members = snapshot.data ?? [];
        if (members.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Tiada ahli berdaftar lagi untuk perniagaan ini.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 13),
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pilih ahli berdaftar untuk pautkan ke pesanan ini:',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
            ),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: members.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final m = members[idx];
                final isCurrent = widget.currentMember?.phone == m.phone;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? const Color(0xFF00C853).withValues(alpha: 0.12)
                        : Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isCurrent
                          ? const Color(0xFF00C853).withValues(alpha: 0.4)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                        child: Text(
                          m.name.isNotEmpty ? m.name[0] : 'U',
                          style: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  m.name,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: m.tier.contains('Gold')
                                        ? Colors.amber.withValues(alpha: 0.2)
                                        : const Color(0xFF42A5F5).withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    m.tierBadge,
                                    style: TextStyle(
                                      color: m.tier.contains('Gold') ? Colors.amber : const Color(0xFF42A5F5),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${m.phone} • ${m.stamps}/${m.totalStampsRequired} Cop • ${m.points} Mata',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          SoundService.instance.playOrderChime();
                          Navigator.of(context).pop(DynamicScanResult.member(m));
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isCurrent ? const Color(0xFF00C853) : Colors.white.withValues(alpha: 0.1),
                          foregroundColor: isCurrent ? Colors.black : Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          isCurrent ? 'Dipautkan' : 'Pilih',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: DAFTAR AHLI WALK-IN PANTAS
  // ---------------------------------------------------------------------------

  Widget _buildRegisterWalkInTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF42A5F5).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.2)),
          ),
          child: const Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedInformationCircle, color: Color(0xFF42A5F5), size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Daftarkan pelanggan walk-in serta-merta semasa pembayaran. Kad keahlian digital akan dibuka secara automatik!',
                  style: TextStyle(color: Color(0xFF90CAF9), fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _newNameCtrl,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Nama Penuh Pelanggan *',
            labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
            hintText: 'Encik Faizal',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.05),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _newPhoneCtrl,
          keyboardType: TextInputType.phone,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'No. Telefon Bimbit *',
            labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
            hintText: '0191234567',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.05),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () async {
              final name = _newNameCtrl.text.trim();
              final phone = _newPhoneCtrl.text.trim();
              if (phone.isEmpty) {
                setState(() => _statusError = 'Sila masukkan no. telefon pelanggan.');
                return;
              }

              final newMem = await _memberService.registerWalkInMember(name: name, phone: phone);
              SoundService.instance.playOrderChime();
              if (mounted) {
                Navigator.of(context).pop(DynamicScanResult.member(newMem));
              }
            },
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
            label: const Text('Daftar & Pautkan Ahli Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00C853),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: SENARAI BAUCAR & GANJARAN AKTIF (ONE-TAP REDEEM)
  // ---------------------------------------------------------------------------

  Widget _buildVouchersAndRewardsTab() {
    if (_loadingVouchers) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: CircularProgressIndicator(color: Color(0xFF00C853)),
        ),
      );
    }

    if (_cachedVouchers.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text(
            'Tiada baucar atau ganjaran aktif buat masa ini.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pilih baucar atau ganjaran untuk ditebus pada pesanan ini:',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
        ),
        const SizedBox(height: 12),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _cachedVouchers.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, idx) {
            final v = _cachedVouchers[idx];
            final isGift = v.isFreeItem;
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isGift
                    ? const Color(0xFFFF9800).withValues(alpha: 0.1)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isGift
                      ? const Color(0xFFFF9800).withValues(alpha: 0.3)
                      : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isGift
                          ? const Color(0xFFFF9800).withValues(alpha: 0.2)
                          : const Color(0xFF42A5F5).withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: HugeIcon(icon: isGift ? HugeIcons.strokeRoundedGift : HugeIcons.strokeRoundedTicket01,
                      color: isGift ? const Color(0xFFFF9800) : const Color(0xFF42A5F5),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.code,
                          style: TextStyle(
                            color: isGift ? const Color(0xFFFF9800) : const Color(0xFF42A5F5),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          v.formattedDiscount,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          v.formattedMinSpend,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () => _resolveCode(v.code),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isGift ? const Color(0xFFFF9800) : const Color(0xFF00C853),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      isGift ? 'Tebus Hadiah' : 'Guna Baucar',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
