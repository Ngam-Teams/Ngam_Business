import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:easy_localization/easy_localization.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../../core/utils/file_saver/file_saver.dart';

import '../../../../core/services/chip_payment_service.dart';
import '../../../../core/services/receipt_pdf_service.dart';
import '../../../../core/services/sound_service.dart';
import '../../../settings/data/business_service.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';

List<Map<String, dynamic>> _parsePosReceiptItems(
  List<String>? rawLines,
  double fallbackTotal,
) {
  final parsed = <Map<String, dynamic>>[];
  for (final raw in rawLines ?? const <String>[]) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;

    String left = trimmed;
    double? lineTotal;
    if (trimmed.contains('|')) {
      final idx = trimmed.lastIndexOf('|');
      left = trimmed.substring(0, idx).trim();
      final right = trimmed.substring(idx + 1).replaceAll(',', '');
      final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(right);
      if (match != null) {
        lineTotal = double.tryParse(match.group(0)!);
      }
    } else if (trimmed.contains('•')) {
      final idx = trimmed.lastIndexOf('•');
      final rightRaw = trimmed.substring(idx + 1).trim();
      if (RegExp(r'\d').hasMatch(rightRaw)) {
        left = trimmed.substring(0, idx).trim();
        final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(rightRaw.replaceAll(',', ''));
        if (match != null) {
          lineTotal = double.tryParse(match.group(0)!);
        }
      }
    }

    int qty = 1;
    String name = left;
    final qtyMatch = RegExp(r'^(\d+)\s*[xX×]\s+(.+)$').firstMatch(left);
    if (qtyMatch != null) {
      qty = int.tryParse(qtyMatch.group(1) ?? '1') ?? 1;
      if (qty < 1) qty = 1;
      name = (qtyMatch.group(2) ?? left).trim();
    }

    final total = lineTotal ?? 0.0;
    final unitPrice = qty > 0 ? total / qty : total;
    parsed.add({
      'name': name.isNotEmpty ? name : trimmed,
      'qty': qty,
      'unit_price': unitPrice,
      'price': total,
    });
  }

  if (parsed.isEmpty) {
    parsed.add({
      'name': 'Jualan POS',
      'qty': 1,
      'unit_price': fallbackTotal,
      'price': fallbackTotal,
    });
  }
  return parsed;
}

Future<void> _downloadTerminalReceiptPdfOrFallback({
  required String orderId,
  required String? customerName,
  required String methodLabel,
  required List<String>? itemLines,
  required double amount,
  required String fallbackText,
  required String fallbackFileName,
}) async {
  try {
    final profile = BusinessService.cachedProfile;
    final shopName = (profile?['business_name']?.toString().trim().isNotEmpty ?? false)
        ? profile!['business_name'].toString().trim()
        : 'Peniaga Ngam';
    final shopPhone = profile?['business_phone']?.toString().trim();
    final addressLine = profile?['address_line']?.toString().trim();
    final shopAddress = (addressLine != null && addressLine.isNotEmpty)
        ? addressLine
        : profile?['address']?.toString().trim();

    final parsedItems = _parsePosReceiptItems(itemLines, amount);
    final itemsSum = parsedItems.fold<double>(
      0.0,
      (sum, item) => sum + ((item['price'] as num?)?.toDouble() ?? 0.0),
    );
    final subtotal = itemsSum > 0 ? itemsSum : amount;
    final now = DateTime.now();

    await ReceiptPdfService.downloadReceiptPdf(
      orderId: orderId,
      shopName: shopName,
      shopPhone: (shopPhone != null && shopPhone.isNotEmpty) ? shopPhone : null,
      shopAddress: (shopAddress != null && shopAddress.isNotEmpty) ? shopAddress : null,
      customerName: customerName,
      orderCreatedAt: now,
      paymentTime: now,
      paymentMethod: methodLabel,
      paymentStatus: 'Berjaya',
      fulfillmentType: 'Kaunter POS',
      items: parsedItems,
      subtotal: subtotal,
      totalAmount: amount,
    );
  } catch (_) {
    await saveAndDownloadText(
      textContent: fallbackText,
      fileName: fallbackFileName,
    );
  }
}

enum TerminalStep {
  chooseMethod, // Step 2 in flow
  showQr,       // Step 3 in flow
  cashTender,   // Cash calculator
  cardPayment,  // Card tap
  success,      // Step 4 in flow
}

class PaymentTerminalResult {
  final bool isSuccess;
  final String paymentMethod;
  final double amount;
  final double cashTendered;
  final double change;

  PaymentTerminalResult({
    required this.isSuccess,
    required this.paymentMethod,
    required this.amount,
    this.cashTendered = 0.0,
    this.change = 0.0,
  });
}

class PaymentTerminalModal extends StatefulWidget {
  final double amount;
  final String orderTitle;
  final String? customerName;
  final String? reference;
  final List<String>? itemLines;
  final TerminalStep initialStep;

  const PaymentTerminalModal({
    super.key,
    required this.amount,
    required this.orderTitle,
    this.customerName,
    this.reference,
    this.itemLines,
    this.initialStep = TerminalStep.chooseMethod,
  });

  static Future<PaymentTerminalResult?> show({
    required BuildContext context,
    required double amount,
    required String orderTitle,
    String? customerName,
    String? reference,
    List<String>? itemLines,
    TerminalStep initialStep = TerminalStep.chooseMethod,
  }) async {
    return await showDialog<PaymentTerminalResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PaymentTerminalModal(
        amount: amount,
        orderTitle: orderTitle,
        customerName: customerName,
        reference: reference,
        itemLines: itemLines,
        initialStep: initialStep,
      ),
    );
  }

  @override
  State<PaymentTerminalModal> createState() => _PaymentTerminalModalState();
}

class _PaymentTerminalModalState extends State<PaymentTerminalModal>
    with SingleTickerProviderStateMixin {
  late TerminalStep _currentStep;
  String _selectedMethod = 'duitnow';

  // DuitNow CHIP state
  ChipPurchaseResult? _purchase;
  bool _loadingQr = false;
  String? _qrError;
  Timer? _pollTimer;
  late AnimationController _pulseController;

  // Cash state
  final TextEditingController _cashTenderedCtrl = TextEditingController();
  double _cashTendered = 0.0;
  double _change = 0.0;

  @override
  void initState() {
    super.initState();
    _currentStep = widget.initialStep;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _cashTendered = widget.amount;
    _cashTenderedCtrl.text = widget.amount.toStringAsFixed(2);
    _calculateChange();

    if (_currentStep == TerminalStep.showQr) {
      _initiateDuitNowPayment();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pulseController.dispose();
    _cashTenderedCtrl.dispose();
    super.dispose();
  }

  void _calculateChange() {
    final tendered = double.tryParse(_cashTenderedCtrl.text) ?? 0.0;
    _cashTendered = tendered;
    _change = (tendered - widget.amount).clamp(0.0, double.infinity);
  }

  Future<void> _initiateDuitNowPayment() async {
    setState(() {
      _loadingQr = true;
      _qrError = null;
    });

    try {
      final res = await ChipPaymentService.instance.createDuitNowPurchase(
        amount: widget.amount,
        orderTitle: widget.orderTitle,
        reference: widget.reference ?? widget.orderTitle,
        clientName: widget.customerName,
      );

      if (!mounted) return;

      setState(() {
        _purchase = res;
        _loadingQr = false;
      });

      _startPolling(res.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQr = false;
        _qrError = e.toString();
      });
    }
  }

  void _startPolling(String purchaseId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      final status = await ChipPaymentService.instance.checkPurchaseStatus(purchaseId);
      if (status == 'paid') {
        timer.cancel();
        _onPaymentSuccess('duitnow');
      }
    });
  }

  Future<void> _onPaymentSuccess(String method) async {
    _pollTimer?.cancel();
    if (_currentStep == TerminalStep.success || !mounted) return;

    setState(() {
      _selectedMethod = method;
      _currentStep = TerminalStep.success;
    });

    // Melodic dual-tone audio chime alert
    await SoundService.instance.playOrderChime();
  }

  Future<void> _openCheckoutPage() async {
    if (_purchase == null) return;
    if (_purchase!.isWebFallback || _purchase!.checkoutUrl.isEmpty) {
      showGlassToast(
        context,
        'Pelayar Web (Chrome) menyekat CORS. Jalankan Chrome dengan "--disable-web-security" atau uji di Windows Desktop / Android untuk membuka laman CHIP.',
        isError: true,
      );
      return;
    }
    final uri = Uri.parse(_purchase!.duitNowUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _finishAndClose() {
    Navigator.of(context).pop(
      PaymentTerminalResult(
        isSuccess: true,
        paymentMethod: _selectedMethod,
        amount: widget.amount,
        cashTendered: _selectedMethod == 'cash' ? _cashTendered : widget.amount,
        change: _selectedMethod == 'cash' ? _change : 0.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Center(
        child: Container(
          width: 440,
          constraints: const BoxConstraints(maxHeight: 700),
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.cardBg(isDark),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: _currentStep == TerminalStep.success
                  ? const Color(0xFF10B981).withValues(alpha: 0.5)
                  : NgamSurfaceTokens.border(isDark),
              width: _currentStep == TerminalStep.success ? 1.8 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: _currentStep == TerminalStep.success
                    ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.25 : 0.16)
                    : Colors.black.withValues(alpha: isDark ? 0.45 : 0.10),
                blurRadius: isDark ? 36 : 24,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
                child: _buildCurrentStepView(fmt, isDark),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepView(NumberFormat fmt, bool isDark) {
    switch (_currentStep) {
      case TerminalStep.chooseMethod:
        return _buildStep2ChooseMethod(fmt, isDark);
      case TerminalStep.showQr:
        return _buildStep3ShowQr(fmt, isDark);
      case TerminalStep.cashTender:
        return _buildCashTenderView(fmt, isDark);
      case TerminalStep.cardPayment:
        return _buildCardPaymentView(fmt, isDark);
      case TerminalStep.success:
        return _buildStep4Success(fmt, isDark);
    }
  }

  // ===========================================================================
  // STEP 2: CHOOSE PAYMENT METHOD (Sama seperti Step 2 dalam gambar)
  // ===========================================================================
  Widget _buildStep2ChooseMethod(NumberFormat fmt, bool isDark) {
    final customerAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    return Column(
      key: const ValueKey('step2_choose_method'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Top Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Langkah 2: Kaedah Bayaran',
                style: TextStyle(
                  color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(null),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Total Amount Display
        Text(
          fmt.format(widget.amount),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 34,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Pilih kaedah bayaran • Choose payment method',
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (widget.customerName != null && widget.customerName!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF00C853).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF00C853).withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HugeIcon(icon: HugeIcons.strokeRoundedSparkles, color: customerAccent, size: 14),
                const SizedBox(width: 5),
                Text(
                  'Ahli / Pelanggan: ${widget.customerName!}',
                  style: TextStyle(
                    color: customerAccent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),

        // Option 1: DuitNow QR (Recommended & Highlighted)
        _buildMethodCard(
          isDark: isDark,
          title: 'DuitNow QR',
          subtitle: 'Imbas guna MAE, TNG, CIMB & semua bank',
          badgeText: 'Pantas ⭐',
          badgeColor: const Color(0xFFED1164),
          iconWidget: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFED1164).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFED1164).withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedQrCode,
                color: Color(0xFFED1164),
                size: 22,
                strokeWidth: 2.2,
              ),
            ),
          ),
          onTap: () {
            setState(() {
              _selectedMethod = 'duitnow';
              _currentStep = TerminalStep.showQr;
            });
            _initiateDuitNowPayment();
          },
        ),
        const SizedBox(height: 12),

        // Option 2: Tunai (Cash)
        _buildMethodCard(
          isDark: isDark,
          title: 'Tunai Kaunter',
          subtitle: 'Kira duit diterima & baki pulangan',
          badgeText: 'Kaunter',
          badgeColor: const Color(0xFF10B981),
          iconWidget: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedMoney01,
                color: Color(0xFF10B981),
                size: 22,
                strokeWidth: 2.2,
              ),
            ),
          ),
          onTap: () {
            setState(() {
              _selectedMethod = 'cash';
              _currentStep = TerminalStep.cashTender;
            });
          },
        ),
        const SizedBox(height: 12),

        // Option 3: Kad Bank (Debit / Kredit)
        _buildMethodCard(
          isDark: isDark,
          title: 'Kad Bank Tap to Pay',
          subtitle: 'Visa, Mastercard & MyDebit',
          badgeText: 'Kad',
          badgeColor: const Color(0xFF42A5F5),
          iconWidget: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCreditCard,
                color: Color(0xFF42A5F5),
                size: 22,
                strokeWidth: 2.2,
              ),
            ),
          ),
          onTap: () {
            setState(() {
              _selectedMethod = 'card';
              _currentStep = TerminalStep.cardPayment;
            });
          },
        ),
        const SizedBox(height: 12),

        // Option 4: E-Wallet & SPayLater (via CHIP)
        _buildMethodCard(
          isDark: isDark,
          title: 'E-Wallet & SPayLater',
          subtitle: 'Touch n Go, GrabPay & ShopeePay',
          badgeText: 'Online',
          badgeColor: const Color(0xFF8B5CF6),
          iconWidget: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedWallet01,
                color: Color(0xFF8B5CF6),
                size: 22,
                strokeWidth: 2.2,
              ),
            ),
          ),
          onTap: () {
            setState(() {
              _selectedMethod = 'ewallet';
              _currentStep = TerminalStep.showQr;
            });
            _initiateDuitNowPayment();
          },
        ),
      ],
    );
  }

  Widget _buildMethodCard({
    required bool isDark,
    required String title,
    required String subtitle,
    required Widget iconWidget,
    required VoidCallback onTap,
    String? badgeText,
    Color? badgeColor,
  }) {
    final resolvedBadgeColor = NgamSurfaceTokens.readableAccent(
      badgeColor ?? const Color(0xFF42A5F5),
      isDark,
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          ),
          child: Row(
            children: [
              iconWidget,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (badgeColor ?? const Color(0xFF42A5F5)).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                color: resolvedBadgeColor,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // STEP 3: SHOW DUITNOW NATIONAL QR CODE (Sama seperti Step 3 dalam gambar)
  // ===========================================================================
  Widget _buildStep3ShowQr(NumberFormat fmt, bool isDark) {
    final warningAccent = isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309);
    return Column(
      key: const ValueKey('step3_show_qr'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Top Bar Navigation
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: () {
                _pollTimer?.cancel();
                setState(() => _currentStep = TerminalStep.chooseMethod);
              },
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedArrowLeft01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 16,
              ),
              tooltip: 'Tukar Kaedah',
            ),
            Text(
              fmt.format(widget.amount),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(null),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
              tooltip: 'Batal',
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Imbas kod QR di bawah untuk bayar',
          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
        ),
        const SizedBox(height: 18),

        // QR Presentation Card (Malaysia National QR Authentic Pink Frame Style!)
        if (_loadingQr)
          Container(
            height: 290,
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircularProgressIndicator(valueColor: AlwaysStoppedAnimation(Color(0xFFED1164))),
                const SizedBox(height: 16),
                Text(
                  'Menjana DuitNow QR Dinamik dari CHIP...',
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                ),
              ],
            ),
          )
        else if (_qrError != null)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedAlertCircle, color: Colors.redAccent, size: 40),
                const SizedBox(height: 8),
                Text(_qrError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                const SizedBox(height: 14),
                ElevatedButton(onPressed: _initiateDuitNowPayment, child: const Text('Cuba Semula')),
              ],
            ),
          )
        else if (_purchase != null) ...[
          // THE AUTHENTIC NATIONAL DUITNOW QR CARD
          Container(
            width: 260,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: isDark ? null : Border.all(color: NgamSurfaceTokens.border(false)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFED1164).withValues(alpha: isDark ? 0.25 : 0.12),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top Pink Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFED1164),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: const Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: Colors.white, size: 16),
                        SizedBox(width: 6),
                        Text(
                          'DuitNow',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Center QR Code
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: QrImageView(
                    data: _purchase!.duitNowUrl,
                    version: QrVersions.auto,
                    size: 200,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF131324),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF131324),
                    ),
                  ),
                ),

                // Bottom Pink Bar: "MALAYSIA NATIONAL QR" (Exact standard!)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: const BoxDecoration(
                    color: Color(0xFFED1164),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                  ),
                  child: const Center(
                    child: Text(
                      'MALAYSIA NATIONAL QR',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Pulse Listening Bar
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFED1164).withValues(
                    alpha: 0.08 + (_pulseController.value * 0.12),
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFED1164).withValues(
                      alpha: 0.2 + (_pulseController.value * 0.35),
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFFED1164),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Menunggu bayaran pelanggan...',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (_purchase?.isWebFallback == true) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedInformationCircle, color: warningAccent, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    'Mod Ujian Web (CORS Aktif) • Tekan "Simulasi Lulus"',
                    style: TextStyle(color: warningAccent, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ],

        const SizedBox(height: 20),

        // Action Testing Buttons (Open Web & Fast Simulate)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _openCheckoutPage,
                style: OutlinedButton.styleFrom(
                  foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                  side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedLinkSquare02, size: 16),
                label: const Text('Buka Laman (Ujian)', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _onPaymentSuccess('duitnow'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 18),
                label: const Text('Simulasi Lulus', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // CASH TENDER SCREEN (Untuk Tunai Kaunter)
  // ===========================================================================
  Widget _buildCashTenderView(NumberFormat fmt, bool isDark) {
    final greenAccent = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    return Column(
      key: const ValueKey('step_cash_tender'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: () => setState(() => _currentStep = TerminalStep.chooseMethod),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedArrowLeft01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 16,
              ),
            ),
            Text(
              'Bayaran Tunai',
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(null),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Total Due
        Text(
          fmt.format(widget.amount),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 32,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Jumlah Perlu Dibayar',
          style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
        ),
        const SizedBox(height: 18),

        // Cash Input Field
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Duit Tunai Diterima',
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cashTenderedCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(color: greenAccent, fontSize: 24, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  prefixText: 'RM ',
                  prefixStyle: TextStyle(color: greenAccent, fontSize: 20, fontWeight: FontWeight.bold),
                  filled: true,
                  fillColor: NgamSurfaceTokens.cardBg(isDark),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onChanged: (_) => setState(_calculateChange),
              ),
              const SizedBox(height: 12),

              // Quick Cash Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildCashChip('Genap', widget.amount, isDark),
                    const SizedBox(width: 6),
                    _buildCashChip('+RM 5', _cashTendered + 5.0, isDark),
                    const SizedBox(width: 6),
                    _buildCashChip('+RM 10', _cashTendered + 10.0, isDark),
                    const SizedBox(width: 6),
                    _buildCashChip('+RM 50', _cashTendered + 50.0, isDark),
                  ],
                ),
              ),

              Divider(height: 24, color: NgamSurfaceTokens.divider(isDark)),

              // Change Output
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Baki Pulangan:',
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    fmt.format(_change),
                    style: TextStyle(color: greenAccent, fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: _cashTendered >= widget.amount ? () => _onPaymentSuccess('cash') : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.black,
              disabledBackgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.08),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Sahkan Bayaran Tunai', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ),
      ],
    );
  }

  Widget _buildCashChip(String label, double val, bool isDark) {
    return ActionChip(
      label: Text(label, style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 11)),
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      onPressed: () {
        setState(() {
          _cashTenderedCtrl.text = val.toStringAsFixed(2);
          _calculateChange();
        });
      },
    );
  }

  // ===========================================================================
  // CARD PAYMENT SCREEN
  // ===========================================================================
  Widget _buildCardPaymentView(NumberFormat fmt, bool isDark) {
    return Column(
      key: const ValueKey('step_card_payment'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: () => setState(() => _currentStep = TerminalStep.chooseMethod),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedArrowLeft01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 16,
              ),
            ),
            Text(
              'Kad Bank',
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(null),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          width: 90,
          height: 90,
          decoration: BoxDecoration(
            color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4), width: 2),
          ),
          child: const Center(
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedCreditCard,
              color: Color(0xFF42A5F5),
              size: 42,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          fmt.format(widget.amount),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 30,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Sentuhkan Kad atau Masukkan Cip ke Terminal',
          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton(
            onPressed: () => _onPaymentSuccess('card'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF42A5F5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Simulasi Kad Lulus', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // STEP 4: VERIFY SUCCESSFUL PAYMENT STATUS (Sama seperti Step 4 dalam gambar)
  // ===========================================================================
  Widget _buildStep4Success(NumberFormat fmt, bool isDark) {
    final greenAccent = isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    final methodLabel = _selectedMethod == 'duitnow'
        ? 'DuitNow QR (CHIP)'
        : (_selectedMethod == 'cash' ? 'Tunai (Cash)' : 'Kad Bank');

    return Column(
      key: const ValueKey('step4_success'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Top Header with Status Pill and Close (X) button
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: greenAccent, size: 13),
                  const SizedBox(width: 5),
                  Text(
                    'Status: Selesai',
                    style: TextStyle(color: greenAccent, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _finishAndClose,
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'Tutup & Selesai',
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Green Success Circle (Exact match with Step 4 screenshot)
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF10B981), width: 2.2),
          ),
          child: const Center(
            child: HugeIcon(icon: HugeIcons.strokeRoundedTick01, color: Color(0xFF10B981), size: 52),
          ),
        ),
        const SizedBox(height: 18),

        Text(
          'Bayaran Berjaya!',
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),

        Text(
          fmt.format(widget.amount),
          style: TextStyle(
            color: greenAccent,
            fontSize: 28,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),

        // Method Pill
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HugeIcon(
                icon: _selectedMethod == 'duitnow'
                    ? HugeIcons.strokeRoundedQrCode
                    : (_selectedMethod == 'cash' ? HugeIcons.strokeRoundedMoney03 : HugeIcons.strokeRoundedCreditCard),
                size: 15,
                color: greenAccent,
              ),
              const SizedBox(width: 6),
              Text(
                methodLabel,
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Action Options (Exact cards as in Step 4: Print Receipt / Share Receipt)
        Container(
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.subCardBg(isDark),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          ),
          child: Column(
            children: [
              ListTile(
                leading: const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, color: Color(0xFF42A5F5), size: 20),
                title: Text(
                  'Cetak Resit Terminal',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Format kertas thermal 58mm / 80mm',
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                ),
                trailing: HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                  size: 13,
                ),
                dense: true,
                onTap: () => _showThermalReceiptDialog(fmt, methodLabel),
              ),
              Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),
              ListTile(
                leading: const HugeIcon(icon: HugeIcons.strokeRoundedShare08, color: Color(0xFF25D366), size: 20),
                title: Text(
                  'Hantar Resit e-WhatsApp',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Hantar slip digital terus ke telefon pelanggan',
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                ),
                trailing: HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                  size: 13,
                ),
                dense: true,
                onTap: () => _openWhatsAppDialog(fmt, methodLabel),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Big Primary Button: Pesanan Baharu (Sama seperti "New Payment" dalam gambar)
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            onPressed: _finishAndClose,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF42A5F5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: 4,
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HugeIcon(icon: HugeIcons.strokeRoundedAddCircle, size: 20),
                SizedBox(width: 8),
                Text(
                  'Pesanan Baharu / New Payment',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HugeIcon(icon: HugeIcons.strokeRoundedFlash, color: greenAccent, size: 14),
            const SizedBox(width: 4),
            Text(
              'Pengesahan masa nyata • Real-time confirmation',
              style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
            ),
          ],
        ),
      ],
    );
  }

  String _buildReceiptPlainText(NumberFormat fmt, String methodLabel) {
    final itemSummary = (widget.itemLines != null && widget.itemLines!.isNotEmpty)
        ? widget.itemLines!.map((l) => '• $l').join('\n')
        : '• 1x Jualan POS (${fmt.format(widget.amount)})';

    return '''
========================================
         RESIT PEMBAYARAN POS          
========================================
Perniagaan : Ngam Business
No. Rujukan: ${widget.orderTitle}
Tarikh     : ${DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now())}
Pelanggan  : ${widget.customerName ?? 'Pelanggan Kaunter'}
----------------------------------------
ITEM PESANAN:
$itemSummary
----------------------------------------
JUMLAH BESAR : ${fmt.format(widget.amount)}
KAEDAH       : $methodLabel
STATUS       : LULUS (Disahkan)
========================================
Terima kasih! Sila datang lagi.
Dijana oleh Sistem POS Ngam Business
''';
  }

  // ===========================================================================
  // 1. THERMAL PRINTER RECEIPT DIALOG (ESC/POS 58mm / 80mm Preview)
  // ===========================================================================
  void _showThermalReceiptDialog(NumberFormat fmt, String methodLabel) {
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Container(
            width: 350,
            constraints: const BoxConstraints(maxHeight: 620),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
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
                        const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, color: Color(0xFF42A5F5), size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Pratonton Resit Thermal',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 20,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Physical Thermal Receipt Paper (Monospace Black on Off-White)
                Flexible(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBFBFB),
                      borderRadius: BorderRadius.circular(12),
                      border: isDark ? null : Border.all(color: NgamSurfaceTokens.border(false)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Text('WARUNG NGAM', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 16, fontFamily: 'monospace')),
                          const Text('SSM: 202401039821 (1560944-X)', style: TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                          const Text('No 45, Jalan Hang Tuah, Melaka', style: TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                          const Text('Tel: +60 17-234 5678', style: TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                          const SizedBox(height: 8),
                          const Text('------------------------------------------', style: TextStyle(color: Colors.black54, fontSize: 10, fontFamily: 'monospace')),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(DateFormat('dd/MM/yyyy').format(DateTime.now()), style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace')),
                              Text(DateFormat('hh:mm a').format(DateTime.now()), style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace')),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('No: ${widget.orderTitle.split(' ').first}', style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                              Text('Kaunter: 01', style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace')),
                            ],
                          ),
                          if (widget.customerName != null && widget.customerName!.isNotEmpty)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('Pelanggan: ${widget.customerName}', style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace')),
                            ),
                          const Text('------------------------------------------', style: TextStyle(color: Colors.black54, fontSize: 10, fontFamily: 'monospace')),
                          const SizedBox(height: 4),

                          // Items List
                          if (widget.itemLines != null && widget.itemLines!.isNotEmpty)
                            ...widget.itemLines!.map((line) => Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          line.split('|').first.trim(),
                                          style: const TextStyle(color: Colors.black, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      if (line.contains('|'))
                                        Text(
                                          line.split('|').last.trim(),
                                          style: const TextStyle(color: Colors.black, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                                        ),
                                    ],
                                  ),
                                ))
                          else
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('1x Jualan POS', style: TextStyle(color: Colors.black, fontSize: 11, fontFamily: 'monospace')),
                                Text(fmt.format(widget.amount), style: const TextStyle(color: Colors.black, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                              ],
                            ),

                          const SizedBox(height: 4),
                          const Text('------------------------------------------', style: TextStyle(color: Colors.black54, fontSize: 10, fontFamily: 'monospace')),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('JUMLAH BESAR:', style: TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w900, fontFamily: 'monospace')),
                              Text(fmt.format(widget.amount), style: const TextStyle(color: Colors.black, fontSize: 14, fontWeight: FontWeight.w900, fontFamily: 'monospace')),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('BAYARAN (${methodLabel.toUpperCase()}):', style: const TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                              Text(fmt.format(widget.amount), style: const TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                            ],
                          ),
                          if (_selectedMethod == 'cash' && _change > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('BAKI PULANGAN:', style: TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                                Text(fmt.format(_change), style: const TextStyle(color: Colors.black, fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                              ],
                            ),
                          const Text('------------------------------------------', style: TextStyle(color: Colors.black54, fontSize: 10, fontFamily: 'monospace')),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(border: Border.all(color: Colors.black87)),
                            child: const Text('*** BAYARAN LULUS & DISAHKAN ***', style: TextStyle(color: Colors.black, fontSize: 9.5, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
                          ),
                          const SizedBox(height: 8),
                          const Text('Terima kasih daun keladi,\nsudilah datang lagi!', textAlign: TextAlign.center, style: TextStyle(color: Colors.black87, fontSize: 9.5, fontFamily: 'monospace')),
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final profile = BusinessService.cachedProfile;
                              final handle = (profile?['business_handle'] ?? '')
                                  .toString()
                                  .trim()
                                  .replaceAll('@', '')
                                  .toLowerCase();
                              final refCode = widget.reference?.isNotEmpty == true
                                  ? widget.reference!
                                  : widget.orderTitle.split(' ').first;
                              final qrUri = AppEnvUrls.receiptUrl(
                                refCode: refCode,
                                storeHandleOrId: handle,
                                total: widget.amount,
                              );

                              return Column(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.black12),
                                    ),
                                    child: QrImageView(
                                      data: qrUri,
                                      version: QrVersions.auto,
                                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                                      backgroundColor: Colors.white,
                                      gapless: true,
                                      padding: const EdgeInsets.all(4),
                                      size: 88,
                                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'receipt.qr_scan_receipt_hint'.tr(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.black87, fontSize: 8.5, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Action Buttons: Muat Turun Fail & Cetak Thermal
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final text = _buildReceiptPlainText(fmt, methodLabel);
                          final shortRef = widget.orderTitle.replaceAll('#', '').replaceAll(' ', '_');
                          final resolvedOrderId =
                              (widget.reference != null && widget.reference!.trim().isNotEmpty)
                                  ? widget.reference!.trim()
                                  : widget.orderTitle.split(' ').first;
                          await _downloadTerminalReceiptPdfOrFallback(
                            orderId: resolvedOrderId,
                            customerName: widget.customerName,
                            methodLabel: methodLabel,
                            itemLines: widget.itemLines,
                            amount: widget.amount,
                            fallbackText: text,
                            fallbackFileName: 'Resit_POS_$shortRef.txt',
                          );
                          if (context.mounted) {
                            Navigator.of(ctx).pop();
                            showGlassToast(context, 'export.receipt_success'.tr());
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                          side: const BorderSide(color: Color(0xFF42A5F5)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedDownload01, size: 18),
                        label: const Text('Muat Turun Resit', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final text = _buildReceiptPlainText(fmt, methodLabel);
                          final shortRef = widget.orderTitle.replaceAll('#', '').replaceAll(' ', '_');
                          final resolvedOrderId =
                              (widget.reference != null && widget.reference!.trim().isNotEmpty)
                                  ? widget.reference!.trim()
                                  : widget.orderTitle.split(' ').first;
                          await _downloadTerminalReceiptPdfOrFallback(
                            orderId: resolvedOrderId,
                            customerName: widget.customerName,
                            methodLabel: methodLabel,
                            itemLines: widget.itemLines,
                            amount: widget.amount,
                            fallbackText: text,
                            fallbackFileName: 'Resit_POS_$shortRef.txt',
                          );
                          if (context.mounted) {
                            Navigator.of(ctx).pop();
                            showGlassToast(context, 'Menghantar perintah cetakan & resit dimuat turun!', customColor: const Color(0xFF10B981));
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF44CF6C),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, size: 18),
                        label: const Text('Cetak Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ===========================================================================
  // 2. WHATSAPP E-RECEIPT LAUNCHER
  // ===========================================================================
  void _openWhatsAppDialog(NumberFormat fmt, String methodLabel) {
    final phoneCtrl = TextEditingController(text: widget.customerName != null && RegExp(r'^\d+$').hasMatch(widget.customerName!) ? widget.customerName : '');

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            width: 360,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(color: Color(0xFF25D366), shape: BoxShape.circle),
                      child: const Center(child: HugeIcon(icon: HugeIcons.strokeRoundedSent, color: Colors.white, size: 18)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Hantar e-Resit WhatsApp',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 18,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Nombor WhatsApp Pelanggan',
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Contoh: 01115892468',
                    hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                    prefixIcon: const HugeIcon(icon: HugeIcons.strokeRoundedSmartPhone01, color: Color(0xFF25D366), size: 18),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: () async {
                      final input = phoneCtrl.text.trim();
                      if (input.isEmpty) {
                        showGlassToast(context, 'Sila masukkan nombor telefon WhatsApp', isError: true);
                        return;
                      }

                      String cleanPhone = input.replaceAll(RegExp(r'[^0-9]'), '');
                      if (cleanPhone.startsWith('0')) {
                        cleanPhone = '6$cleanPhone';
                      } else if (!cleanPhone.startsWith('60') && cleanPhone.length >= 9) {
                        cleanPhone = '60$cleanPhone';
                      }

                      final itemSummary = (widget.itemLines != null && widget.itemLines!.isNotEmpty)
                          ? widget.itemLines!.map((l) => '• $l').join('\n')
                          : '• 1x Jualan POS (${fmt.format(widget.amount)})';

                      final receiptText = '''
 *RESIT PEMBAYARAN — WARUNG NGAM*
SSM: 202401039821 (1560944-X)
----------------------------------
 Tarikh: ${DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now())}
 Rujukan: ${widget.orderTitle}
 Pelanggan: ${widget.customerName ??'Pelanggan Kaunter'}

*ITEM PESANAN:*
$itemSummary

----------------------------------
 *JUMLAH DIBAYAR: ${fmt.format(widget.amount)}*
 Kaedah: $methodLabel
 Status: LULUS (Disahkan)
----------------------------------
Terima kasih daun keladi, sudilah datang lagi!
''';

                      Navigator.of(ctx).pop();

                      // Copy to clipboard
                      Clipboard.setData(ClipboardData(text: receiptText));

                      // Launch WhatsApp URL
                      final waUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(receiptText)}');
                      if (await canLaunchUrl(waUri)) {
                        await launchUrl(waUri, mode: LaunchMode.externalApplication);
                      } else if (mounted) {
                        showGlassToast(context, 'Teks resit telah disalin ke papan keratan!');
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedSent, size: 16),
                        SizedBox(width: 8),
                        Text('Buka WhatsApp & Hantar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
