import 'dart:convert';
import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../core/utils/thermal_printer/thermal_printer.dart';
import '../../../widgets/glass_toast.dart';
import '../../settings/data/business_service.dart';
import '../../promotions/data/voucher_service.dart';
import '../../promotions/models/voucher_model.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../../widgets/ngam_switch.dart';

// =============================================================================
// ReceiptSettingsPage — Thermal Printer & Dynamic Receipt Customizer Studio
// Modul Pengurusan Resit & Penyesuaian Penuh Resit Terma (58mm / 80mm)
// =============================================================================

enum ReceiptFont {
  // Moden Sans
  poppins('Poppins', 'receipt.font_cat_modern', '123 ABC Modern Cafe'),
  plusJakartaSans('Plus Jakarta Sans', 'receipt.font_cat_contemporary', '123 ABC Port Kopi'),
  inter('Inter Sans', 'receipt.font_cat_minimal', '123 ABC Kopi Padu'),
  montserrat('Montserrat', 'receipt.font_cat_urban', '123 ABC Santai Cafe'),
  dmSans('DM Sans', 'receipt.font_cat_retail', '123 ABC Fresh Mart'),
  outfit('Outfit', 'receipt.font_cat_sleek', '123 ABC Street Food'),

  // Kafe & Santai
  quicksand('Quicksand', 'receipt.font_cat_friendly', '123 ABC Bakery & Pastry'),
  nunito('Nunito', 'receipt.font_cat_casual', '123 ABC Dessert Bar'),

  // Butik & Mewah
  playfairDisplay('Playfair Display', 'receipt.font_cat_boutique', '123 ABC Fine Dining'),
  lora('Lora Serif', 'receipt.font_cat_fine_dining', '123 ABC Artisan Kitchen'),
  merriweather('Merriweather', 'receipt.font_cat_heritage', '123 ABC Heritage Food'),

  // Kompak & Pantas
  oswald('Oswald', 'receipt.font_cat_condensed', '123 ABC Fast Casual'),
  robotoCondensed('Roboto Condensed', 'receipt.font_cat_tight', '123 ABC Quick Order'),

  // Klasik POS / Mesin Taip
  jetBrainsMono('JetBrains Mono', 'receipt.font_cat_precision', '123 ABC High Precision'),
  spaceMono('Space Mono', 'receipt.font_cat_classic_pos', '123 ABC Classic POS'),
  courierPrime('Courier Prime', 'receipt.font_cat_typewriter', '123 ABC Typewriter Retro'),
  vt323('VT323 Pixel', 'receipt.font_cat_dot_matrix', '123 ABC 80s Thermal');

  final String name;
  final String tagKey;
  final String previewText;
  const ReceiptFont(this.name, this.tagKey, this.previewText);
}

enum DividerStyle { dashed, dotted, solidDouble, stars }
enum BottomCodeType { qrReceipt, qrPromo, qrWifi, barcode, none }
enum LogoSize { small, medium, large }

class ReceiptSettingsPage extends StatefulWidget {
  const ReceiptSettingsPage({super.key});

  @override
  State<ReceiptSettingsPage> createState() => _ReceiptSettingsPageState();
}

class _ReceiptSettingsPageState extends State<ReceiptSettingsPage> {
  // Printer connection state
  String _printerConnectionMode = 'system'; // 'system' | 'ble' | 'rawbt'
  String _connectedBleName = '';
  bool _isConnectingPrinter = false;
  bool _isPrintingTest = false;
  bool _isConnected = true;
  bool _autoPrintOnOrder = true;
  bool _autoCutPaper = true;
  int _paperWidth = 80; // 58mm or 80mm

  // Layout & Alignment Customization
  ReceiptFont _selectedFont = ReceiptFont.poppins;
  TextAlign _headerAlign = TextAlign.center;
  DividerStyle _dividerStyle = DividerStyle.dashed;
  LogoSize _logoSize = LogoSize.medium;

  // Logo & Branding
  bool _includeLogo = true;
  String _logoUrl = '';
  Uint8List? _customLogoBytes;

  // Receipt Content Controllers (diisi dari profil kedai sebenar & tetapan disimpan per kedai)
  final _storeNameCtrl = TextEditingController();
  final _taglineCtrl = TextEditingController();
  final _ssmCtrl = TextEditingController();
  final _sstCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _socialCtrl = TextEditingController();
  final _footerMsgCtrl = TextEditingController(text: 'Terima kasih, sila datang lagi!');
  final _policyCtrl = TextEditingController();
  final _wifiSsidCtrl = TextEditingController();
  final _wifiPassCtrl = TextEditingController();
  final _promoCodeCtrl = TextEditingController();

  String _businessId = BusinessService.cachedProfile?['id']?.toString() ?? '';
  String _businessHandle = (BusinessService.cachedProfile?['business_handle'] ?? '')
      .toString()
      .trim()
      .replaceAll('@', '')
      .toLowerCase();

  String _k(String base) => _businessId.isNotEmpty ? '${base}_$_businessId' : base;

  // Info Visibility Toggles
  bool _showTagline = false;
  bool _showSsm = false;
  bool _showSst = false;
  bool _showAddress = true;
  bool _showPhone = true;
  bool _showSocial = false;

  // Transaction & Finance Toggles
  bool _showTableNo = true;
  bool _showCashier = true;
  bool _showDateTime = true;
  bool _showSstTax = true;
  bool _showServiceCharge = false;
  bool _showRounding = true;
  bool _showPaymentMethod = true;

  // Bottom Code Selector
  final Set<BottomCodeType> _selectedBottomCodes = {BottomCodeType.qrReceipt};
  bool _enableWhatsappReceipt = true;
  String _savedSignature = '';

  String _currentSignature() {
    final codes = _selectedBottomCodes.map((e) => e.name).toList()..sort();
    return '$_paperWidth|$_autoPrintOnOrder|$_autoCutPaper|${_selectedFont.index}|${_headerAlign.index}|${_dividerStyle.index}|${_logoSize.index}|$_includeLogo|$_enableWhatsappReceipt|${codes.join(",")}|$_showTagline|$_showSsm|$_showSst|$_showAddress|$_showPhone|$_showSocial|$_showTableNo|$_showCashier|$_showDateTime|$_showSstTax|$_showServiceCharge|$_showRounding|$_showPaymentMethod|${_storeNameCtrl.text}|${_taglineCtrl.text}|${_ssmCtrl.text}|${_sstCtrl.text}|${_addressCtrl.text}|${_phoneCtrl.text}|${_socialCtrl.text}|${_footerMsgCtrl.text}|${_policyCtrl.text}|${_wifiSsidCtrl.text}|${_wifiPassCtrl.text}|${_promoCodeCtrl.text}';
  }

  // Real Receipt Image Capture
  final GlobalKey _receiptKey = GlobalKey();
  bool _isDownloadingReceipt = false;

  // Active Vouchers from Promotions (so QR Baucar only uses real promos)
  List<VoucherModel> _activeVouchers = [];
  bool _loadingVouchers = false;

  VoucherModel? get _selectedPromoVoucher {
    if (_activeVouchers.isEmpty) return null;
    final code = _promoCodeCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return null;
    for (final v in _activeVouchers) {
      if (v.code.trim().toUpperCase() == code) return v;
    }
    return null;
  }

  String _formatVoucherDiscount(VoucherModel v) {
    if (v.isPercentage) {
      final val = v.discountValue == v.discountValue.roundToDouble()
          ? v.discountValue.toInt().toString()
          : v.discountValue.toStringAsFixed(1);
      return 'DISKAUN $val%';
    }
    if (v.isFixedAmount) {
      return 'DISKAUN RM ${v.discountValue.toStringAsFixed(2)}';
    }
    if (v.isFreeItem && (v.rewardItemName ?? '').trim().isNotEmpty) {
      return 'PERCUMA ${v.rewardItemName!.trim()}';
    }
    if (v.title.trim().isNotEmpty) return v.title.trim().toUpperCase();
    return 'BAUCAR KHAS';
  }

  String _formatVoucherExpiry(VoucherModel v) {
    if (v.endDate == null) return 'Sah sementara stok masih ada';
    return 'Sah sehingga ${DateFormat('dd MMM yyyy').format(v.endDate!.toLocal())}';
  }

  Future<void> _loadActiveVouchers() async {
    if (mounted) setState(() => _loadingVouchers = true);
    try {
      final all = await VoucherService().fetchVouchers(
        businessId: _businessId.isNotEmpty ? _businessId : null,
      );
      final active = all.where((v) => v.isActive && !v.isExpired).toList();
      if (!mounted) return;
      setState(() {
        _activeVouchers = active;
        _loadingVouchers = false;
        // Jika kod baucar belum dipilih atau tidak lagi aktif, auto-pilih baucar aktif pertama
        if (active.isNotEmpty) {
          final current = _promoCodeCtrl.text.trim().toUpperCase();
          final exists = active.any((v) => v.code.trim().toUpperCase() == current);
          if (!exists) {
            _promoCodeCtrl.text = active.first.code.trim().toUpperCase();
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingVouchers = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _initReceiptSettings();
  }

  Future<void> _initReceiptSettings() async {
    await _loadBusinessProfile();
    await _loadSavedReceiptSettings();
    await _loadActiveVouchers();
  }

  Future<void> _loadSavedReceiptSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _paperWidth = prefs.getInt(_k('receipt_paper_width')) ?? _paperWidth;
        _autoPrintOnOrder = prefs.getBool(_k('receipt_auto_print')) ?? _autoPrintOnOrder;
        _autoCutPaper = prefs.getBool(_k('receipt_auto_cut')) ?? _autoCutPaper;
        final fontIdx = prefs.getInt(_k('receipt_font_idx'));
        if (fontIdx != null && fontIdx >= 0 && fontIdx < ReceiptFont.values.length) {
          _selectedFont = ReceiptFont.values[fontIdx];
        }
        final alignIdx = prefs.getInt(_k('receipt_header_align'));
        if (alignIdx != null && alignIdx >= 0 && alignIdx < TextAlign.values.length) {
          _headerAlign = TextAlign.values[alignIdx];
        }
        final divIdx = prefs.getInt(_k('receipt_divider_style'));
        if (divIdx != null && divIdx >= 0 && divIdx < DividerStyle.values.length) {
          _dividerStyle = DividerStyle.values[divIdx];
        }
        final logoIdx = prefs.getInt(_k('receipt_logo_size'));
        if (logoIdx != null && logoIdx >= 0 && logoIdx < LogoSize.values.length) {
          _logoSize = LogoSize.values[logoIdx];
        }
        _includeLogo = prefs.getBool(_k('receipt_include_logo')) ?? _includeLogo;
        _enableWhatsappReceipt = prefs.getBool(_k('receipt_enable_whatsapp')) ?? _enableWhatsappReceipt;
        _showTagline = prefs.getBool(_k('receipt_show_tagline')) ?? _showTagline;
        _showSsm = prefs.getBool(_k('receipt_show_ssm')) ?? _showSsm;
        _showSst = prefs.getBool(_k('receipt_show_sst')) ?? _showSst;
        _showAddress = prefs.getBool(_k('receipt_show_address')) ?? _showAddress;
        _showPhone = prefs.getBool(_k('receipt_show_phone')) ?? _showPhone;
        _showSocial = prefs.getBool(_k('receipt_show_social')) ?? _showSocial;
        _showTableNo = prefs.getBool(_k('receipt_show_table_no')) ?? _showTableNo;
        _showCashier = prefs.getBool(_k('receipt_show_cashier')) ?? _showCashier;
        _showDateTime = prefs.getBool(_k('receipt_show_datetime')) ?? _showDateTime;
        _showSstTax = prefs.getBool(_k('receipt_show_sst_tax')) ?? _showSstTax;
        _showServiceCharge = prefs.getBool(_k('receipt_show_service_charge')) ?? _showServiceCharge;
        _showRounding = prefs.getBool(_k('receipt_show_rounding')) ?? _showRounding;
        _showPaymentMethod = prefs.getBool(_k('receipt_show_payment_method')) ?? _showPaymentMethod;

        final savedStoreName = prefs.getString(_k('receipt_store_name'));
        if (savedStoreName != null && savedStoreName.isNotEmpty) _storeNameCtrl.text = savedStoreName;
        final savedTagline = prefs.getString(_k('receipt_tagline'));
        if (savedTagline != null) _taglineCtrl.text = savedTagline;
        final savedSsm = prefs.getString(_k('receipt_ssm'));
        if (savedSsm != null) _ssmCtrl.text = savedSsm;
        final savedSst = prefs.getString(_k('receipt_sst'));
        if (savedSst != null) _sstCtrl.text = savedSst;
        final savedAddress = prefs.getString(_k('receipt_address'));
        if (savedAddress != null) _addressCtrl.text = savedAddress;
        final savedPhone = prefs.getString(_k('receipt_phone'));
        if (savedPhone != null) _phoneCtrl.text = savedPhone;
        final savedSocial = prefs.getString(_k('receipt_social'));
        if (savedSocial != null) _socialCtrl.text = savedSocial;
        final savedFooter = prefs.getString(_k('receipt_footer_msg'));
        if (savedFooter != null) _footerMsgCtrl.text = savedFooter;
        final savedPolicy = prefs.getString(_k('receipt_policy'));
        if (savedPolicy != null) _policyCtrl.text = savedPolicy;
        final savedWifiSsid = prefs.getString(_k('receipt_wifi_ssid'));
        if (savedWifiSsid != null && savedWifiSsid.isNotEmpty) _wifiSsidCtrl.text = savedWifiSsid;
        final savedWifiPass = prefs.getString(_k('receipt_wifi_pass'));
        if (savedWifiPass != null) _wifiPassCtrl.text = savedWifiPass;
        final savedPromo = prefs.getString(_k('receipt_promo_code'));
        if (savedPromo != null && savedPromo.isNotEmpty) _promoCodeCtrl.text = savedPromo;

        final codes = prefs.getStringList(_k('receipt_bottom_codes'));
        if (codes != null) {
          _selectedBottomCodes
            ..clear()
            ..addAll(
              codes
                  .map((name) => BottomCodeType.values.where((e) => e.name == name).firstOrNull)
                  .whereType<BottomCodeType>(),
            );
        }
        if (_wifiSsidCtrl.text.trim().isEmpty) {
          _selectedBottomCodes.remove(BottomCodeType.qrWifi);
        }
      });
      _savedSignature = _currentSignature();
    } catch (_) {}
  }

  Future<void> _loadBusinessProfile() async {
    try {
      final profile = await BusinessService().getBusinessProfile();
      if (profile != null && mounted) {
        setState(() {
          _businessId = profile['id']?.toString() ?? _businessId;
          final handle = (profile['business_handle'] ?? '')
              .toString()
              .trim()
              .replaceAll('@', '')
              .toLowerCase();
          if (handle.isNotEmpty) {
            _businessHandle = handle;
            if (_socialCtrl.text.isEmpty) {
              _socialCtrl.text = '@$handle';
              _showSocial = true;
            }
          }
          final settings = profile['settings'] as Map<String, dynamic>?;
          if (settings != null) {
            final ssid = settings['wifi_ssid']?.toString().trim() ?? '';
            if (ssid.isNotEmpty && _wifiSsidCtrl.text.isEmpty) {
              _wifiSsidCtrl.text = ssid;
            }
            final pass = settings['wifi_password']?.toString().trim() ?? '';
            if (pass.isNotEmpty && _wifiPassCtrl.text.isEmpty) {
              _wifiPassCtrl.text = pass;
            }
          }
          final profileName = (profile['business_name'] ?? profile['name'])?.toString().trim();
          if (profileName != null && profileName.isNotEmpty) {
            _storeNameCtrl.text = profileName.toUpperCase();
          }
          final tagline = (profile['tagline'] ?? profile['business_tagline'])?.toString().trim();
          if (tagline != null && tagline.isNotEmpty) {
            _taglineCtrl.text = tagline;
            _showTagline = true;
          }
          final logo = (profile['business_logo_url'] ?? profile['logo_url'])?.toString().trim();
          if (logo != null && logo.isNotEmpty) {
            _logoUrl = logo;
          }
          final addr = (profile['address_line'] ?? profile['business_city'])?.toString().trim();
          if (addr != null && addr.isNotEmpty) {
            _addressCtrl.text = addr;
          }
          final phone = (profile['business_phone'] ?? profile['phone'])?.toString().trim();
          if (phone != null && phone.isNotEmpty) {
            _phoneCtrl.text = phone;
          }
          final ssm = profile['ssm_number']?.toString().trim();
          if (ssm != null && ssm.isNotEmpty) {
            _ssmCtrl.text = 'SSM: $ssm';
            _showSsm = true;
          }
          final sst = profile['sst_id']?.toString().trim();
          if (sst != null && sst.isNotEmpty) {
            _sstCtrl.text = 'SST ID: $sst';
            _showSst = true;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _pickCustomLogo() async {
    try {
      final picker = ImagePicker();
      final XFile? image = await picker.pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512);
      if (image == null) return;

      final bytes = await image.readAsBytes();
      if (mounted) {
        setState(() {
          _customLogoBytes = bytes;
          _includeLogo = true;
        });
        showGlassToast(context, 'receipt.logo_updated'.tr());
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'receipt.logo_picker_error'.tr(args: [e.toString()]), isError: true);
      }
    }
  }

  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _taglineCtrl.dispose();
    _ssmCtrl.dispose();
    _sstCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _socialCtrl.dispose();
    _footerMsgCtrl.dispose();
    _policyCtrl.dispose();
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    _promoCodeCtrl.dispose();
    super.dispose();
  }

  String _buildEscPosTestBase64() {
    final store = _storeNameCtrl.text.trim().isEmpty
        ? 'NGAM BUSINESS'
        : _storeNameCtrl.text.trim().toUpperCase();
    final divider = _paperWidth == 58 ? '--------------------------------' : '------------------------------------------------';
    final bytes = <int>[
      0x1B, 0x40, // ESC @ (Init printer)
      0x1B, 0x61, 0x01, // Center align
      0x1B, 0x45, 0x01, // Bold ON
      ...utf8.encode('$store\n'),
      0x1B, 0x45, 0x00, // Bold OFF
      ...utf8.encode('UJIAN CETAKAN RESIT (${_paperWidth}mm)\n'),
      ...utf8.encode('$divider\n'),
      0x1B, 0x61, 0x00, // Left align
      ...utf8.encode('1x Kopi Latte Ais        RM 12.00\n'),
      ...utf8.encode('1x Croissant Mentega     RM  8.50\n'),
      ...utf8.encode('$divider\n'),
      0x1B, 0x45, 0x01,
      ...utf8.encode('JUMLAH                   RM 20.50\n'),
      0x1B, 0x45, 0x00,
      ...utf8.encode('$divider\n'),
      0x1B, 0x61, 0x01, // Center align
      ...utf8.encode('${_footerMsgCtrl.text.trim().isEmpty ? "Terima kasih, sila datang lagi!" : _footerMsgCtrl.text.trim()}\n'),
      ...utf8.encode('Dikuasakan oleh Ngam\n\n\n\n'),
      if (_autoCutPaper) ...[0x1D, 0x56, 0x42, 0x00], // GS V 66 0 (Partial auto-cut)
    ];
    return base64Encode(bytes);
  }

  Future<void> _connectBlePrinter() async {
    if (_isConnectingPrinter) return;
    setState(() => _isConnectingPrinter = true);
    final res = await ThermalPrinterBridge.connectBluetooth();
    if (!mounted) return;
    setState(() {
      _isConnectingPrinter = false;
      if (res.startsWith('ok:')) {
        _connectedBleName = res.substring(3).trim();
        _isConnected = true;
      }
    });
    if (res.startsWith('ok:')) {
      showGlassToast(context, 'Berjaya disambungkan ke $_connectedBleName!');
    } else {
      final msg = res.startsWith('error:') ? res.substring(6) : res;
      showGlassToast(context, msg, isError: true);
    }
  }

  Future<void> _printTestReceipt() async {
    if (_isPrintingTest) return;
    setState(() => _isPrintingTest = true);
    try {
      if (_printerConnectionMode == 'ble') {
        final escPosB64 = _buildEscPosTestBase64();
        final res = await ThermalPrinterBridge.printBluetooth(escPosB64);
        if (!mounted) return;
        if (res == 'ok') {
          showGlassToast(context, 'Resit ujian berjaya dihantar ke $_connectedBleName!');
        } else {
          showGlassToast(context, res.replaceFirst('error:', ''), isError: true);
        }
        return;
      }

      if (_printerConnectionMode == 'rawbt') {
        final escPosB64 = _buildEscPosTestBase64();
        final res = await ThermalPrinterBridge.printRawBt(escPosB64);
        if (!mounted) return;
        if (res == 'ok') {
          showGlassToast(context, 'Membuka aplikasi RawBT untuk mencetak resit...');
        } else {
          showGlassToast(context, res.replaceFirst('error:', ''), isError: true);
        }
        return;
      }

      // Mod default: Cetakan Sistem / USB / WiFi / Sunmi / PDF (tangkap pratonton resit sebenar)
      final boundary = _receiptKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) showGlassToast(context, 'Pratonton resit belum sedia. Sila cuba lagi.', isError: true);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        if (mounted) showGlassToast(context, 'Gagal menjana imej resit.', isError: true);
        return;
      }
      final res = await ThermalPrinterBridge.printReceiptImage(
        pngBytes: byteData.buffer.asUint8List(),
        paperWidthMm: _paperWidth,
        title: 'Resit ${_storeNameCtrl.text.trim()}',
      );
      if (!mounted) return;
      if (res == 'ok') {
        showGlassToast(context, 'Dialog cetakan dibuka (${_paperWidth}mm). Pilih pencetak terma anda.');
      } else {
        showGlassToast(context, res.replaceFirst('error:', ''), isError: true);
      }
    } catch (e) {
      if (mounted) showGlassToast(context, 'Gagal mencetak: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isPrintingTest = false);
    }
  }

  Future<void> _captureAndSaveReceipt() async {
    if (_isDownloadingReceipt) return;
    setState(() => _isDownloadingReceipt = true);

    try {
      await Future.delayed(const Duration(milliseconds: 100));
      final boundary = _receiptKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('Kawasan paparan resit tidak dijumpai');

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('Gagal menukar grafik kepada fail imej');

      final Uint8List pngBytes = byteData.buffer.asUint8List();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'Ngam_Resit_${_paperWidth}mm_$timestamp.png';

      final savedPath = await saveAndDownloadFile(
        bytes: pngBytes,
        fileName: fileName,
        mimeType: 'image/png',
      );

      if (mounted) {
        if (kIsWeb || savedPath == null) {
          showGlassToast(context, 'receipt.download_success'.tr(args: [fileName]));
        } else {
          _showReceiptDownloadModal(savedPath, pngBytes);
        }
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'receipt.download_error'.tr(args: [e.toString()]), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloadingReceipt = false);
      }
    }
  }

  void _showReceiptDownloadModal(String filePath, Uint8List pngBytes) {
    final double fileSizeKb = pngBytes.lengthInBytes / 1024.0;
    final String sizeStr = '${fileSizeKb.toStringAsFixed(1)} KB';

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.handleColor(isDark),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'receipt.digital_receipt_success'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'receipt.digital_receipt_desc'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark ? Colors.black : const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(pngBytes, fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('receipt.file_size'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                    Text(sizeStr, style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    await openSavedFile(filePath);
                  },
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedLinkSquare02, size: 18),
                  label: Text('receipt.open_image_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveTemplate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_k('receipt_paper_width'), _paperWidth);
      await prefs.setBool(_k('receipt_auto_print'), _autoPrintOnOrder);
      await prefs.setBool(_k('receipt_auto_cut'), _autoCutPaper);
      await prefs.setInt(_k('receipt_font_idx'), _selectedFont.index);
      await prefs.setInt(_k('receipt_header_align'), _headerAlign.index);
      await prefs.setInt(_k('receipt_divider_style'), _dividerStyle.index);
      await prefs.setInt(_k('receipt_logo_size'), _logoSize.index);
      await prefs.setBool(_k('receipt_include_logo'), _includeLogo);
      await prefs.setBool(_k('receipt_enable_whatsapp'), _enableWhatsappReceipt);
      await prefs.setBool(_k('receipt_show_tagline'), _showTagline);
      await prefs.setBool(_k('receipt_show_ssm'), _showSsm);
      await prefs.setBool(_k('receipt_show_sst'), _showSst);
      await prefs.setBool(_k('receipt_show_address'), _showAddress);
      await prefs.setBool(_k('receipt_show_phone'), _showPhone);
      await prefs.setBool(_k('receipt_show_social'), _showSocial);
      await prefs.setBool(_k('receipt_show_table_no'), _showTableNo);
      await prefs.setBool(_k('receipt_show_cashier'), _showCashier);
      await prefs.setBool(_k('receipt_show_datetime'), _showDateTime);
      await prefs.setBool(_k('receipt_show_sst_tax'), _showSstTax);
      await prefs.setBool(_k('receipt_show_service_charge'), _showServiceCharge);
      await prefs.setBool(_k('receipt_show_rounding'), _showRounding);
      await prefs.setBool(_k('receipt_show_payment_method'), _showPaymentMethod);
      await prefs.setString(_k('receipt_store_name'), _storeNameCtrl.text.trim());
      await prefs.setString(_k('receipt_tagline'), _taglineCtrl.text.trim());
      await prefs.setString(_k('receipt_ssm'), _ssmCtrl.text.trim());
      await prefs.setString(_k('receipt_sst'), _sstCtrl.text.trim());
      await prefs.setString(_k('receipt_address'), _addressCtrl.text.trim());
      await prefs.setString(_k('receipt_phone'), _phoneCtrl.text.trim());
      await prefs.setString(_k('receipt_social'), _socialCtrl.text.trim());
      await prefs.setString(_k('receipt_footer_msg'), _footerMsgCtrl.text.trim());
      await prefs.setString(_k('receipt_policy'), _policyCtrl.text.trim());
      final wifiSsid = _wifiSsidCtrl.text.trim();
      if (wifiSsid.isEmpty) {
        _selectedBottomCodes.remove(BottomCodeType.qrWifi);
      }
      await prefs.setString(_k('receipt_wifi_ssid'), wifiSsid);
      await prefs.setString(_k('receipt_wifi_pass'), _wifiPassCtrl.text.trim());
      await prefs.setString(_k('receipt_promo_code'), _promoCodeCtrl.text.trim().toUpperCase());
      await prefs.setStringList(
        _k('receipt_bottom_codes'),
        _selectedBottomCodes.map((e) => e.name).toList(),
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() => _savedSignature = _currentSignature());
    showGlassToast(context, 'receipt.template_saved'.tr());
  }

  Future<void> _handleBackPressed() async {
    if (_savedSignature.isEmpty || _currentSignature() == _savedSignature) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final action = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 380),
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: NgamSurfaceTokens.borderStrong(isDark), width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(icon: HugeIcons.strokeRoundedFloppyDisk, color: NgamSurfaceTokens.readableAccent(const Color(0xFF38BDF8), isDark), size: 32),
                    const SizedBox(height: 12),
                    Text(
                      'Simpan Perubahan?',
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Anda mempunyai perubahan tetapan resit yang belum disimpan. Simpan sebelum keluar?',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                              side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () => Navigator.pop(dialogCtx, 'discard'),
                            child: const Text('Keluar Sahaja', style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () => Navigator.pop(dialogCtx, 'save'),
                            child: const Text('Simpan & Keluar', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!mounted) return;
    if (action == 'save') {
      await _saveTemplate();
      if (mounted) Navigator.pop(context);
    } else if (action == 'discard') {
      setState(() => _savedSignature = _currentSignature());
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _buildFloatingSaveBar() {
    return Positioned(
      left: 20,
      right: 20,
      bottom: 18,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: GestureDetector(
                onTap: _saveTemplate,
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF2196F3).withValues(alpha: 0.92),
                        const Color(0xFF0284C7).withValues(alpha: 0.88),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.65),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.4),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'receipt.save_settings'.tr(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    return PopScope(
      canPop: _savedSignature.isEmpty || _currentSignature() == _savedSignature,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackPressed();
        }
      },
      child: GlassScaffold(
        backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
        title: 'receipt.title'.tr(),
        subtitle: 'receipt.subtitle'.tr(),
        onBack: _handleBackPressed,
        actionItems: [
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedDownload04,
            tooltip: 'receipt.download_receipt'.tr(),
            isLoading: _isDownloadingReceipt,
            onTap: _isDownloadingReceipt ? null : _captureAndSaveReceipt,
          ),
          GlassNavPillItem(
            icon: HugeIcons.strokeRoundedPrinter,
            tooltip: 'receipt.test_print'.tr(),
            onTap: _printTestReceipt,
          ),
        ],
        body: Stack(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
          final isLandscape = constraints.maxWidth > constraints.maxHeight;
          final isWide = constraints.maxWidth >= 780 || isLandscape;

          if (isWide) {
            // ─── LANDSCAPE / DUAL COLUMN LAYOUT ───
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column: All Controls & Customization Cards (Flex 6)
                Expanded(
                  flex: 6,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(left: 24, right: 20, top: 76, bottom: 40),
                    child: _buildControlsColumn(),
                  ),
                ),

                // Vertical Divider
                Container(width: 1, color: NgamSurfaceTokens.divider(isDark)),

                // Right Column: Interactive Live Receipt Preview (Flex 5, Sticky/Centered)
                Expanded(
                  flex: 5,
                  child: Container(
                    color: isDark ? const Color(0xFF07070F) : const Color(0xFFE5E7EB),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 76, 24, 40),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Pratonton Resit Fizikal (${_paperWidth}mm)',
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _paperWidth == 58
                                ? 'Mod 58mm: Garisan pemisah dinamik 32-kolum muat penuh tanpa turun line kedua.'
                                : 'Mod 80mm: Garisan pemisah lebar 46-kolum standard F&B.',
                            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          _buildReceiptPaper(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          // ─── PORTRAIT / MOBILE LAYOUT ───
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 76, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildReceiptPaper(),
                const SizedBox(height: 28),
                _buildControlsColumn(),
              ],
            ),
          );
                },
              ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // CONTROLS & SETTINGS COLUMN
  // ===========================================================================
  Widget _buildControlsColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Paper Width Selector Card (58mm vs 80mm)
        _buildSectionHeader('1. Saiz Kertas Pencetak Lebar Gulung', HugeIcons.strokeRoundedReceiptText),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildPaperWidthTab(
                width: 58,
                title: '58mm 2 Inci',
                desc: 'Kompak, Bluetooth Mobile & Kiosk 32 Kolum Dinamik',
                icon: HugeIcons.strokeRoundedInvoice01,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildPaperWidthTab(
                width: 80,
                title: '80mm 3 Inci',
                desc: 'Standard F&B, Kaunter POS & Resit Penuh 46 Kolum',
                icon: HugeIcons.strokeRoundedInvoice01,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // 2. Divider Style Customization (Dashed, Dotted, Solid Double, Stars)
        _buildSectionHeader('2. Gaya Garisan Pemisah', HugeIcons.strokeRoundedSlidersHorizontal),
        const SizedBox(height: 10),
        _buildDividerStyleSelector(),
        const SizedBox(height: 24),

        // 3. Font / Typography Customization
        _buildSectionHeader('receipt.font_section_header'.tr(), HugeIcons.strokeRoundedTextFont),
        const SizedBox(height: 10),
        _buildFontSelector(),
        const SizedBox(height: 24),

        // 4. Logo & Store Branding Customization
        _buildSectionHeader('4. Logo & Penjenamaan Resit', HugeIcons.strokeRoundedImage01),
        const SizedBox(height: 10),
        _buildLogoCustomizerCard(),
        const SizedBox(height: 24),

        // 5. Alignment & Header Style
        _buildSectionHeader('5. Penjajaran Teks Kepala Resit', HugeIcons.strokeRoundedTextAlignCenter),
        const SizedBox(height: 10),
        _buildAlignmentSelector(),
        const SizedBox(height: 24),

        // 6. Store Info & Legal Details
        _buildSectionHeader('6. Maklumat Rasmi Kedai & Cukai', HugeIcons.strokeRoundedBuilding02),
        const SizedBox(height: 12),
        _buildTextField(controller: _storeNameCtrl, label: 'receipt.field_store_name'.tr()),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _taglineCtrl, label: 'receipt.field_tagline'.tr(), value: _showTagline, onChanged: (v) => setState(() => _showTagline = v)),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _ssmCtrl, label: 'receipt.field_ssm'.tr(), value: _showSsm, onChanged: (v) => setState(() => _showSsm = v)),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _sstCtrl, label: 'receipt.field_sst'.tr(), value: _showSst, onChanged: (v) => setState(() => _showSst = v)),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _addressCtrl, label: 'receipt.field_address'.tr(), value: _showAddress, onChanged: (v) => setState(() => _showAddress = v)),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _phoneCtrl, label: 'receipt.field_phone'.tr(), value: _showPhone, onChanged: (v) => setState(() => _showPhone = v)),
        const SizedBox(height: 10),
        _buildTextFieldWithToggle(controller: _socialCtrl, label: 'receipt.field_social'.tr(), value: _showSocial, onChanged: (v) => setState(() => _showSocial = v)),
        const SizedBox(height: 24),

        // 7. Transaction & Pricing Toggles
        _buildSectionHeader('7. Butiran Transaksi & Pengiraan Cukai', HugeIcons.strokeRoundedInvoice),
        const SizedBox(height: 10),
        _buildTransactionTogglesCard(),
        const SizedBox(height: 24),

        // 8. Bottom Code Customization (QR Receipt, Promo, WiFi, Barcode, None)
        _buildSectionHeader('8. Kod Interaktif Bawah Resit', HugeIcons.strokeRoundedQrCode),
        const SizedBox(height: 10),
        _buildBottomCodeSelector(),
        const SizedBox(height: 24),

        // 9. Footer Notes & Return Policy
        _buildSectionHeader('9. Mesej Bawah & Dasar Pulangan', HugeIcons.strokeRoundedNote01),
        const SizedBox(height: 12),
        _buildTextField(controller: _footerMsgCtrl, label: 'receipt.field_footer_msg'.tr()),
        const SizedBox(height: 10),
        _buildTextField(controller: _policyCtrl, label: 'receipt.field_policy'.tr()),
        const SizedBox(height: 24),

        // 10. Hardware Connection Status
        _buildSectionHeader('10. Sambungan Pencetak Terma', HugeIcons.strokeRoundedPrinter),
        const SizedBox(height: 10),
        _buildPrinterStatusCard(),
        const SizedBox(height: 28),

        // 10. Save Template Button
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2196F3),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 4,
            ),
            onPressed: _saveTemplate,
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 20),
            label: Text(
              'receipt.save_settings'.tr(),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // SECTION HEADER WIDGET
  // ===========================================================================
  Widget _buildSectionHeader(String title, dynamic icon) {
    final isDark = context.isDarkMode;
    return Row(
      children: [
        HugeIcon(icon: icon, color: const Color(0xFF42A5F5), size: 18),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // PAPER WIDTH TAB
  // ===========================================================================
  Widget _buildPaperWidthTab({
    required int width,
    required String title,
    required String desc,
    required List<List<dynamic>> icon,
  }) {
    final isDark = context.isDarkMode;
    final isSelected = _paperWidth == width;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _paperWidth = width),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2196F3).withValues(alpha: isDark ? 0.15 : 0.10) : NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? const Color(0xFF2196F3) : NgamSurfaceTokens.border(isDark),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                HugeIcon(icon: icon, color: isSelected ? const Color(0xFF2196F3) : NgamSurfaceTokens.iconMuted(isDark), size: 22),
                if (isSelected)
                  const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, color: Color(0xFF2196F3), size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                color: isSelected ? NgamSurfaceTokens.textPrimary(isDark) : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              desc,
              style: TextStyle(
                color: isSelected ? NgamSurfaceTokens.textSecondary(isDark) : NgamSurfaceTokens.textMuted(isDark),
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // DIVIDER STYLE SELECTOR
  // ===========================================================================
  TextStyle _getReceiptFont({
    ReceiptFont? fontOverride,
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    FontStyle? fontStyle,
    double? letterSpacing,
    double? height,
  }) {
    final font = fontOverride ?? _selectedFont;
    switch (font) {
      case ReceiptFont.poppins:
        return GoogleFonts.poppins(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.plusJakartaSans:
        return GoogleFonts.plusJakartaSans(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.inter:
        return GoogleFonts.inter(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.montserrat:
        return GoogleFonts.montserrat(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.dmSans:
        return GoogleFonts.dmSans(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.outfit:
        return GoogleFonts.outfit(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.quicksand:
        return GoogleFonts.quicksand(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.nunito:
        return GoogleFonts.nunito(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.playfairDisplay:
        return GoogleFonts.playfairDisplay(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.lora:
        return GoogleFonts.lora(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.merriweather:
        return GoogleFonts.merriweather(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.oswald:
        return GoogleFonts.oswald(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.robotoCondensed:
        return GoogleFonts.robotoCondensed(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.jetBrainsMono:
        return GoogleFonts.jetBrainsMono(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.spaceMono:
        return GoogleFonts.spaceMono(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.courierPrime:
        return GoogleFonts.courierPrime(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
      case ReceiptFont.vt323:
        return GoogleFonts.vt323(
          color: color,
          fontSize: fontSize != null ? (fontSize * 1.35) : null,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: height,
        );
    }
  }

  Widget _buildFontSelector() {
    final isDark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'receipt.font_selector_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => _showFontSelectorDialog(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.035),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
              child: Row(
                children: [
                  const HugeIcon(icon: HugeIcons.strokeRoundedTextFont,
                    size: 18,
                    color: Color(0xFF42A5F5),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Text(
                              _selectedFont.name,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF42A5F5)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _selectedFont.tagKey.tr(),
                                style: TextStyle(
                                  color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 9.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _selectedFont.previewText,
                          style: _getReceiptFont(
                            fontOverride: _selectedFont,
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: _selectedFont == ReceiptFont.vt323 ? 12 : 10.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const HugeIcon(icon: HugeIcons.strokeRoundedArrowDown01,
                    color: Color(0xFF42A5F5),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showFontSelectorDialog(BuildContext context) async {
    final selected = await showDialog<ReceiptFont>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        final selectedAccent = isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7);
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 440, maxHeight: 540),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1E1E).withValues(alpha: 0.82) : Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: NgamSurfaceTokens.borderStrong(isDark),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                      child: Row(
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedTextFont,
                            color: Color(0xFF42A5F5),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'receipt.font_selector_title'.tr(),
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dialogCtx),
                            icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: NgamSurfaceTokens.iconMuted(isDark), size: 20),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                    Flexible(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(12),
                        shrinkWrap: true,
                        itemCount: ReceiptFont.values.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final font = ReceiptFont.values[idx];
                          final isSelected = font == _selectedFont;
                          return GestureDetector(
                            onTap: () => Navigator.pop(dialogCtx, font),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: isSelected
                                    ? LinearGradient(
                                        colors: [
                                          const Color(0xFF2196F3).withValues(alpha: isDark ? 0.25 : 0.14),
                                          const Color(0xFF0284C7).withValues(alpha: isDark ? 0.14 : 0.08),
                                        ],
                                      )
                                    : null,
                                color: isSelected ? null : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFF38BDF8).withValues(alpha: 0.7)
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              font.name,
                                              style: TextStyle(
                                                color: isSelected ? selectedAccent : NgamSurfaceTokens.textPrimary(isDark),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                font.tagKey.tr(),
                                                style: TextStyle(
                                                  color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7),
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 9.5,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          font.previewText,
                                          style: _getReceiptFont(
                                            fontOverride: font,
                                            color: isSelected ? selectedAccent : NgamSurfaceTokens.textSecondary(isDark),
                                            fontSize: font == ReceiptFont.vt323 ? 13 : 11,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                                      color: NgamSurfaceTokens.readableAccent(const Color(0xFF38BDF8), isDark),
                                      size: 18,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _selectedFont = selected);
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  Widget _buildDividerStyleSelector() {
    final isDark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pilih Corak Garisan Pemisah Seksyen:',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildDividerOptionChip(DividerStyle.dashed, '- - - - Putus-putus'),
              _buildDividerOptionChip(DividerStyle.dotted, '. . . . Titik Dot'),
              _buildDividerOptionChip(DividerStyle.solidDouble, '─── Garis Lurus'),
              _buildDividerOptionChip(DividerStyle.stars, '* * * * Bintang'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDividerOptionChip(DividerStyle style, String label) {
    final isDark = context.isDarkMode;
    final isSelected = _dividerStyle == style;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _dividerStyle = style),
      selectedColor: const Color(0xFF2196F3).withValues(alpha: isDark ? 0.25 : 0.14),
      backgroundColor: isDark ? const Color(0xFF0C0C0C) : NgamSurfaceTokens.subCardBg(isDark),
      labelStyle: TextStyle(
        color: isSelected
            ? (isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7))
            : NgamSurfaceTokens.textSecondary(isDark),
        fontSize: 11.5,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(
        color: isSelected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }

  // ===========================================================================
  // ALIGNMENT SELECTOR
  // ===========================================================================
  Widget _buildAlignmentSelector() {
    final isDark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildAlignButton(TextAlign.left, 'Kiri', HugeIcons.strokeRoundedTextAlignLeft),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildAlignButton(TextAlign.center, 'Tengah', HugeIcons.strokeRoundedTextAlignCenter),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildAlignButton(TextAlign.right, 'Kanan', HugeIcons.strokeRoundedTextAlignRight),
          ),
        ],
      ),
    );
  }

  Widget _buildAlignButton(TextAlign align, String label, List<List<dynamic>> icon) {
    final isDark = context.isDarkMode;
    final isSelected = _headerAlign == align;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _headerAlign = align),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2196F3).withValues(alpha: isDark ? 0.2 : 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? const Color(0xFF2196F3) : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HugeIcon(icon: icon, size: 16, color: isSelected ? const Color(0xFF2196F3) : NgamSurfaceTokens.iconMuted(isDark)),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? (isDark ? Colors.white : const Color(0xFF0284C7)) : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // LOGO CUSTOMIZER CARD
  // ===========================================================================
  Widget _buildLogoCustomizerCard() {
    final isDark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.06, lightAlpha: 0.05),
                  shape: BoxShape.circle,
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: ClipOval(
                  child: _customLogoBytes != null
                      ? Image.memory(_customLogoBytes!, fit: BoxFit.cover)
                      : _logoUrl.isNotEmpty
                          ? NgamNetworkImage(
                              imageUrl: _logoUrl,
                              cacheWidth: 180,
                              fit: BoxFit.cover,
                              preserveTransparentCutout: true,
                              errorBuilder: (_) => HugeIcon(icon: HugeIcons.strokeRoundedStore01, color: NgamSurfaceTokens.iconMuted(isDark), size: 24),
                            )
                          : HugeIcon(icon: HugeIcons.strokeRoundedStore01, color: NgamSurfaceTokens.iconMuted(isDark), size: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sertakan Logo Kedai di Atas Resit',
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _includeLogo ? 'Logo aktif pada kepala resit' : 'Logo disembunyikan',
                      style: TextStyle(color: _includeLogo ? const Color(0xFF10B981) : NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                    ),
                  ],
                ),
              ),
              NgamSwitch(
                value: _includeLogo,
                activeColor: const Color(0xFF42A5F5),
                onChanged: (val) => setState(() => _includeLogo = val),
              ),
            ],
          ),
          if (_includeLogo) ...[
            Divider(height: 20, color: NgamSurfaceTokens.divider(isDark)),
            Row(
              children: [
                Text('receipt.logo_size'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                const SizedBox(width: 10),
                ChoiceChip(
                  label: Text('receipt.logo_size_small'.tr()),
                  selected: _logoSize == LogoSize.small,
                  onSelected: (_) => setState(() => _logoSize = LogoSize.small),
                  selectedColor: const Color(0xFF2196F3).withValues(alpha: isDark ? 0.25 : 0.14),
                  backgroundColor: isDark ? const Color(0xFF0C0C0C) : NgamSurfaceTokens.subCardBg(isDark),
                  labelStyle: TextStyle(
                    color: _logoSize == LogoSize.small
                        ? (isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7))
                        : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 10.5,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('receipt.logo_size_medium'.tr()),
                  selected: _logoSize == LogoSize.medium,
                  onSelected: (_) => setState(() => _logoSize = LogoSize.medium),
                  selectedColor: const Color(0xFF2196F3).withValues(alpha: isDark ? 0.25 : 0.14),
                  backgroundColor: isDark ? const Color(0xFF0C0C0C) : NgamSurfaceTokens.subCardBg(isDark),
                  labelStyle: TextStyle(
                    color: _logoSize == LogoSize.medium
                        ? (isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7))
                        : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 10.5,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('receipt.logo_size_large'.tr()),
                  selected: _logoSize == LogoSize.large,
                  onSelected: (_) => setState(() => _logoSize = LogoSize.large),
                  selectedColor: const Color(0xFF2196F3).withValues(alpha: isDark ? 0.25 : 0.14),
                  backgroundColor: isDark ? const Color(0xFF0C0C0C) : NgamSurfaceTokens.subCardBg(isDark),
                  labelStyle: TextStyle(
                    color: _logoSize == LogoSize.large
                        ? (isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7))
                        : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 10.5,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                      side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _pickCustomLogo,
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedUpload01, size: 16, color: Color(0xFF42A5F5)),
                    label: Text('receipt.upload_new_logo'.tr(), style: const TextStyle(fontSize: 12)),
                  ),
                ),
                if (_customLogoBytes != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedRefresh, color: Colors.redAccent, size: 18),
                    tooltip: 'receipt.logo_reset'.tr(),
                    onPressed: () {
                      setState(() => _customLogoBytes = null);
                      showGlassToast(context, 'receipt.logo_reset'.tr());
                    },
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // TRANSACTION TOGGLES CARD
  // ===========================================================================
  Widget _buildTransactionTogglesCard() {
    final isDark = context.isDarkMode;
    final div = Divider(color: NgamSurfaceTokens.divider(isDark), height: 1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        children: [
          _buildCompactSwitchTile('receipt.show_table_no'.tr(), _showTableNo, (v) => setState(() => _showTableNo = v)),
          div,
          _buildCompactSwitchTile('receipt.show_cashier'.tr(), _showCashier, (v) => setState(() => _showCashier = v)),
          div,
          _buildCompactSwitchTile('receipt.show_datetime'.tr(), _showDateTime, (v) => setState(() => _showDateTime = v)),
          div,
          _buildCompactSwitchTile('receipt.show_sst_tax'.tr(), _showSstTax, (v) => setState(() => _showSstTax = v)),
          div,
          _buildCompactSwitchTile('receipt.show_service_charge'.tr(), _showServiceCharge, (v) => setState(() => _showServiceCharge = v)),
          div,
          _buildCompactSwitchTile('receipt.show_rounding'.tr(), _showRounding, (v) => setState(() => _showRounding = v)),
          div,
          _buildCompactSwitchTile('receipt.show_payment_method'.tr(), _showPaymentMethod, (v) => setState(() => _showPaymentMethod = v)),
        ],
      ),
    );
  }

  Widget _buildCompactSwitchTile(String title, bool val, ValueChanged<bool> onChanged) {
    final isDark = context.isDarkMode;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(title, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5))),
          NgamSwitch(
            value: val,
            activeColor: const Color(0xFF42A5F5),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // BOTTOM CODE SELECTOR
  // ===========================================================================
  Widget _buildBottomCodeSelector() {
    final isDark = context.isDarkMode;
    final div = Divider(color: NgamSurfaceTokens.divider(isDark), height: 14);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('receipt.bottom_code_title'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
          const SizedBox(height: 10),
          _buildInlineBottomCodeToggle(
            type: BottomCodeType.qrReceipt,
            label: 'receipt.code_qr_receipt'.tr(),
            icon: HugeIcons.strokeRoundedQrCode,
          ),
          div,
          _buildInlineBottomCodeToggle(
            type: BottomCodeType.qrWifi,
            label: 'receipt.code_qr_wifi'.tr(),
            icon: HugeIcons.strokeRoundedWifi01,
            expandedChild: Column(
              children: [
                const SizedBox(height: 10),
                _buildTextField(
                  controller: _wifiSsidCtrl,
                  label: 'receipt.wifi_ssid_label'.tr(),
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  controller: _wifiPassCtrl,
                  label: 'receipt.wifi_pass_label'.tr(),
                ),
              ],
            ),
          ),
          div,
          _buildInlineBottomCodeToggle(
            type: BottomCodeType.barcode,
            label: 'receipt.code_barcode'.tr(),
            icon: HugeIcons.strokeRoundedInvoice,
          ),
          div,
          _buildInlineBottomCodeToggle(
            type: BottomCodeType.qrPromo,
            label: 'receipt.code_qr_promo'.tr(),
            icon: HugeIcons.strokeRoundedCoupon02,
            expandedChild: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _buildPromoVoucherSelector(),
            ),
          ),
          const SizedBox(height: 12),
          Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('receipt.whatsapp_receipt_title'.tr(), style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13)),
                    Text('receipt.whatsapp_receipt_desc'.tr(), style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11)),
                  ],
                ),
              ),
              NgamSwitch(
                value: _enableWhatsappReceipt,
                activeColor: const Color(0xFF44CF6C),
                onChanged: (v) => setState(() => _enableWhatsappReceipt = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCodeOptionChip(BottomCodeType type, String label, dynamic icon) {
    final isDark = context.isDarkMode;
    final isSelected = _selectedBottomCodes.contains(type);
    return GestureDetector(
      onTap: () {
        setState(() {
          if (isSelected) {
            _selectedBottomCodes.remove(type);
          } else {
            _selectedBottomCodes.add(type);
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [
                    const Color(0xFF2196F3).withValues(alpha: isDark ? 0.28 : 0.16),
                    const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.08),
                  ],
                )
              : null,
          color: isSelected ? null : (isDark ? const Color(0xFF0C0C0C) : NgamSurfaceTokens.subCardBg(isDark)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF38BDF8).withValues(alpha: 0.75)
                : NgamSurfaceTokens.border(isDark),
            width: isSelected ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(
              icon: icon,
              color: isSelected ? NgamSurfaceTokens.readableAccent(const Color(0xFF38BDF8), isDark) : NgamSurfaceTokens.iconMuted(isDark),
              size: 14,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? (isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7))
                    : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // PRINTER STATUS CARD
  // ===========================================================================
  Widget _buildPrinterStatusCard() {
    final isDark = context.isDarkMode;
    final chipAccent = isDark ? const Color(0xFF00B0FF) : const Color(0xFF0284C7);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _isConnected
              ? const Color(0xFF10B981).withValues(alpha: 0.3)
              : Colors.redAccent.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isConnected
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : Colors.redAccent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedPrinter,
                  color: _isConnected ? const Color(0xFF10B981) : Colors.redAccent,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          _printerConnectionMode == 'ble'
                              ? (_connectedBleName.isNotEmpty ? _connectedBleName : 'Pencetak Bluetooth BLE')
                              : (_printerConnectionMode == 'rawbt'
                                  ? 'RawBT (Android Bluetooth)'
                                  : 'Cetakan Sistem / USB / WiFi'),
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (_printerConnectionMode != 'ble' || _connectedBleName.isNotEmpty)
                                ? const Color(0xFF10B981).withValues(alpha: 0.2)
                                : Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _printerConnectionMode == 'ble'
                                ? (_connectedBleName.isNotEmpty ? 'BERSAMBUNG' : 'BELUM DISAMBUNG')
                                : 'SEDIA',
                            style: TextStyle(
                              color: (_printerConnectionMode != 'ble' || _connectedBleName.isNotEmpty)
                                  ? NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark)
                                  : (isDark ? Colors.amberAccent : const Color(0xFFB45309)),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _printerConnectionMode == 'ble'
                          ? 'Sambung terus pencetak terma Bluetooth BLE (Chrome Android/Desktop).'
                          : (_printerConnectionMode == 'rawbt'
                              ? 'Pasang app percuma "RawBT" di Android & pair pencetak Bluetooth (Xprinter/Gprinter) anda.'
                              : 'Cetak terus melalui dialog pencetak peranti (USB, WiFi, Sunmi, iMin, AirPrint & PDF).'),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Sistem / USB / WiFi', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                selected: _printerConnectionMode == 'system',
                selectedColor: const Color(0xFF00B0FF).withValues(alpha: isDark ? 0.22 : 0.14),
                backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                labelStyle: TextStyle(
                  color: _printerConnectionMode == 'system' ? chipAccent : NgamSurfaceTokens.textSecondary(isDark),
                ),
                side: BorderSide(
                  color: _printerConnectionMode == 'system' ? chipAccent : NgamSurfaceTokens.border(isDark),
                ),
                onSelected: (_) => setState(() => _printerConnectionMode = 'system'),
              ),
              ChoiceChip(
                label: const Text('Bluetooth BLE', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                selected: _printerConnectionMode == 'ble',
                selectedColor: const Color(0xFF00B0FF).withValues(alpha: isDark ? 0.22 : 0.14),
                backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                labelStyle: TextStyle(
                  color: _printerConnectionMode == 'ble' ? chipAccent : NgamSurfaceTokens.textSecondary(isDark),
                ),
                side: BorderSide(
                  color: _printerConnectionMode == 'ble' ? chipAccent : NgamSurfaceTokens.border(isDark),
                ),
                onSelected: (_) => setState(() {
                  _printerConnectionMode = 'ble';
                  _connectedBleName = ThermalPrinterBridge.getConnectedBluetoothName();
                }),
              ),
              ChoiceChip(
                label: const Text('RawBT (Android)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                selected: _printerConnectionMode == 'rawbt',
                selectedColor: const Color(0xFF00B0FF).withValues(alpha: isDark ? 0.22 : 0.14),
                backgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                labelStyle: TextStyle(
                  color: _printerConnectionMode == 'rawbt' ? chipAccent : NgamSurfaceTokens.textSecondary(isDark),
                ),
                side: BorderSide(
                  color: _printerConnectionMode == 'rawbt' ? chipAccent : NgamSurfaceTokens.border(isDark),
                ),
                onSelected: (_) => setState(() => _printerConnectionMode = 'rawbt'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (_printerConnectionMode == 'ble') ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isConnectingPrinter ? null : _connectBlePrinter,
                    icon: _isConnectingPrinter
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: chipAccent),
                          )
                        : HugeIcon(icon: HugeIcons.strokeRoundedBluetooth, size: 16, color: chipAccent),
                    label: Text(
                      _connectedBleName.isNotEmpty ? 'Tukar Pencetak' : 'Imbas & Sambung',
                      style: TextStyle(color: chipAccent, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: chipAccent),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isPrintingTest ? null : _printTestReceipt,
                  icon: _isPrintingTest
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, size: 16),
                  label: Text(
                    _isPrintingTest ? 'Mencetak...' : 'Uji Cetak Resit',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 22, color: NgamSurfaceTokens.divider(isDark)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text('receipt.auto_print_on_order'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5)),
              ),
              NgamSwitch(
                value: _autoPrintOnOrder,
                activeColor: const Color(0xFF42A5F5),
                onChanged: (val) => setState(() => _autoPrintOnOrder = val),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text('receipt.auto_cut_paper'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5)),
              ),
              NgamSwitch(
                value: _autoCutPaper,
                activeColor: const Color(0xFF42A5F5),
                onChanged: (val) => setState(() => _autoCutPaper = val),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // LIVE THERMAL RECEIPT PAPER (DYNAMIC 58MM VS 80MM)
  // ===========================================================================
  Widget _buildReceiptPaper() {
    // Dynamic Width: 58mm -> ~255px, 80mm -> ~335px
    final double targetWidth = _paperWidth == 58 ? 255.0 : 335.0;
    final double logoDim = _logoSize == LogoSize.small ? 36.0 : _logoSize == LogoSize.medium ? 48.0 : 60.0;

    return RepaintBoundary(
      key: _receiptKey,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        width: targetWidth,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFDF8), // Natural warm thermal paper tint
          borderRadius: BorderRadius.circular(4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Serrated Paper Cut Edge (Zigzag teeth)
            _buildSerratedCutEdge(isTop: true),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: _headerAlign == TextAlign.center
                    ? CrossAxisAlignment.center
                    : (_headerAlign == TextAlign.right
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start),
                children: [
                  // Optional Store Logo
                  if (_includeLogo) ...[
                    Align(
                      alignment: _headerAlign == TextAlign.center
                          ? Alignment.center
                          : (_headerAlign == TextAlign.right
                              ? Alignment.centerRight
                              : Alignment.centerLeft),
                      child: Container(
                        width: logoDim,
                        height: logoDim,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black26, width: 1.5),
                        ),
                        child: ClipOval(
                          child: _customLogoBytes != null
                              ? Image.memory(_customLogoBytes!, fit: BoxFit.cover)
                              : _logoUrl.isNotEmpty
                                  ? NgamNetworkImage(
                                      imageUrl: _logoUrl,
                                      cacheWidth: 240,
                                      fit: BoxFit.cover,
                                      preserveTransparentCutout: true,
                                      errorBuilder: (_) => const HugeIcon(icon: HugeIcons.strokeRoundedStore01, color: Colors.black87, size: 24),
                                    )
                                  : const HugeIcon(icon: HugeIcons.strokeRoundedStore01, color: Colors.black87, size: 24),
                        ),
                      ),
                    ),
                  ],

                  // Store Name Header
                  Text(
                    _storeNameCtrl.text.isNotEmpty ? _storeNameCtrl.text : 'KEDAI NGAM',
                    textAlign: _headerAlign,
                    style: _getReceiptFont(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: _paperWidth == 58 ? 13.0 : 15.0,
                      letterSpacing: 0.3,
                    ),
                  ),

                  // Tagline
                  if (_showTagline && _taglineCtrl.text.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      _taglineCtrl.text,
                      textAlign: _headerAlign,
                      style: _getReceiptFont(color: Colors.black54, fontSize: 8.5, fontStyle: FontStyle.italic),
                    ),
                  ],

                  const SizedBox(height: 2),

                  // SSM
                  if (_showSsm && _ssmCtrl.text.isNotEmpty)
                    Text(
                      _ssmCtrl.text,
                      textAlign: _headerAlign,
                      style: _getReceiptFont(color: Colors.black87, fontSize: 9.0),
                    ),

                  // SST
                  if (_showSst && _sstCtrl.text.isNotEmpty)
                    Text(
                      _sstCtrl.text,
                      textAlign: _headerAlign,
                      style: _getReceiptFont(color: Colors.black87, fontSize: 9.0),
                    ),

                  // Address
                  if (_showAddress && _addressCtrl.text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        _addressCtrl.text,
                        textAlign: _headerAlign,
                        style: _getReceiptFont(color: Colors.black54, fontSize: 8.5),
                      ),
                    ),

                  // Phone
                  if (_showPhone && _phoneCtrl.text.isNotEmpty)
                    Text(
                      'Tel: ${_phoneCtrl.text}',
                      textAlign: _headerAlign,
                      style: _getReceiptFont(color: Colors.black87, fontSize: 9.0),
                    ),

                  // Social Media
                  if (_showSocial && _socialCtrl.text.isNotEmpty)
                    Text(
                      _socialCtrl.text,
                      textAlign: _headerAlign,
                      style: _getReceiptFont(color: Colors.black54, fontSize: 8.5),
                    ),

                  const SizedBox(height: 4),
                  _buildDynamicDivider(),

                  // Meta Row (Order No & Date)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pesanan: #NG-4029',
                        style: _getReceiptFont(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 9.5),
                      ),
                      if (_showDateTime)
                        Text(
                          '30/09/2026 12:45',
                          style: _getReceiptFont(color: Colors.black54, fontSize: 9.0),
                        ),
                    ],
                  ),
                  if (_showTableNo || _showCashier)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (_showTableNo)
                          Text('receipt.table_dine_in'.tr(), style: _getReceiptFont(color: Colors.black87, fontSize: 9.0))
                        else
                          const SizedBox.shrink(),
                        if (_showCashier)
                          Text('${'receipt.cashier_label'.tr()}: Ahmad', style: _getReceiptFont(color: Colors.black54, fontSize: 9.0))
                        else
                          const SizedBox.shrink(),
                      ],
                    ),

                  _buildDynamicDivider(),

                  // Items List (Clean Row with Exact Padding)
                  _buildReceiptItemRow('1x', 'Nasi Lemak Rendang Daging', '16.90'),
                  _buildReceiptItemRow('', '  + Sambal Sotong Extra', '3.50', isSub: true),
                  _buildReceiptItemRow('1x', 'Teh Tarik Kaw Ais', '3.80'),
                  _buildReceiptItemRow('1x', 'Roti Bakar Kaya Butter', '4.50'),

                  _buildDynamicDivider(),

                  // Subtotal & Calculations
                  _buildReceiptSummaryRow('Jumlah Bersih (Subtotal)', 'RM 28.70'),
                  if (_showSstTax)
                    _buildReceiptSummaryRow('Cukai SST (6%)', 'RM 1.72'),
                  if (_showServiceCharge)
                    _buildReceiptSummaryRow('Caj Servis (10%)', 'RM 2.87'),
                  if (_showRounding)
                    _buildReceiptSummaryRow('Penyelarasan (Rounding)', '-RM 0.02'),

                  const SizedBox(height: 2),
                  _buildDynamicDivider(),

                  // TOTAL PAYABLE (Grand Total)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'JUMLAH BESAR',
                          style: _getReceiptFont(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: _paperWidth == 58 ? 11.5 : 13.0,
                          ),
                        ),
                        Text(
                          _showServiceCharge ? 'RM 33.25' : 'RM 30.40',
                          style: _getReceiptFont(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: _paperWidth == 58 ? 12.5 : 14.5,
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_showPaymentMethod) ...[
                    _buildReceiptSummaryRow('BAYARAN (DuitNow QR)', _showServiceCharge ? 'RM 33.25' : 'RM 30.40', isBold: false),
                    _buildReceiptSummaryRow('BAKI (Change)', 'RM 0.00', isBold: false),
                  ],

                  _buildDynamicDivider(),
                  const SizedBox(height: 4),

                  // Greeting & Exchange Policy
                  if (_footerMsgCtrl.text.isNotEmpty)
                    Center(
                      child: Text(
                        _footerMsgCtrl.text,
                        textAlign: TextAlign.center,
                        style: _getReceiptFont(
                          color: Colors.black87,
                          fontWeight: FontWeight.bold,
                          fontSize: 9.0,
                        ),
                      ),
                    ),
                  if (_policyCtrl.text.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Center(
                      child: Text(
                        _policyCtrl.text,
                        textAlign: TextAlign.center,
                        style: _getReceiptFont(color: Colors.black45, fontSize: 8.0),
                      ),
                    ),
                  ],

                  // Dynamic Bottom Interactive Code
                  _buildBottomCodeSection(),

                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.asset(
                          'assets/app.png',
                          width: 15,
                          height: 15,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Image.asset(
                            'assets/splash.png',
                            width: 15,
                            height: 15,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'receipt.powered_by_ngam'.tr(),
                        style: _getReceiptFont(
                          color: Colors.black54,
                          fontSize: 8.0,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Bottom Serrated Paper Cut Edge
            _buildSerratedCutEdge(isTop: false),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // DYNAMIC DIVIDER (EXACT COLUMN WIDTH — NEVER SPILLS TO 2ND LINE!)
  // ===========================================================================
  Widget _buildDynamicDivider() {
    String pattern;
    switch (_dividerStyle) {
      case DividerStyle.dashed:
        pattern = _paperWidth == 58
            ? '- - - - - - - - - - - - - - - -' // 32 chars
            : '- - - - - - - - - - - - - - - - - - - - - - -'; // 47 chars
        break;
      case DividerStyle.dotted:
        pattern = _paperWidth == 58
            ? '. . . . . . . . . . . . . . . .'
            : '. . . . . . . . . . . . . . . . . . . . . . .';
        break;
      case DividerStyle.solidDouble:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Divider(color: Colors.black26, height: 1, thickness: 1),
        );
      case DividerStyle.stars:
        pattern = _paperWidth == 58
            ? '* * * * * * * * * * * * * * * *'
            : '* * * * * * * * * * * * * * * * * * * * * * *';
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Center(
        child: Text(
          pattern,
          maxLines: 1,
          overflow: TextOverflow.clip,
          softWrap: false,
          textAlign: TextAlign.center,
          style: _getReceiptFont(
            color: Colors.black38,
            fontSize: _dividerStyle == DividerStyle.solidDouble ? 8.5 : 9.0,
            letterSpacing: _dividerStyle == DividerStyle.solidDouble ? -0.3 : 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // RECEIPT ITEM ROW (PINNED PRICE ON RIGHT, ADAPTS TO COLUMN WIDTH)
  // ===========================================================================
  Widget _buildReceiptItemRow(String qty, String name, String price, {bool isSub = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (qty.isNotEmpty) ...[
            Text(
              qty,
              style: _getReceiptFont(
                color: Colors.black,
                fontSize: _paperWidth == 58 ? 9.0 : 10.0,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              name,
              style: _getReceiptFont(
                color: isSub ? Colors.black54 : Colors.black,
                fontSize: _paperWidth == 58 ? 9.0 : 10.0,
                fontWeight: isSub ? FontWeight.normal : FontWeight.w600,
                height: 1.15,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            price,
            style: _getReceiptFont(
              color: Colors.black,
              fontSize: _paperWidth == 58 ? 9.0 : 10.0,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // SUMMARY ROW
  // ===========================================================================
  Widget _buildReceiptSummaryRow(String label, String value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: _getReceiptFont(
              color: isBold ? Colors.black : Colors.black87,
              fontSize: _paperWidth == 58 ? 8.5 : 9.5,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: _getReceiptFont(
              color: Colors.black,
              fontSize: _paperWidth == 58 ? 8.5 : 9.5,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineBottomCodeToggle({
    required BottomCodeType type,
    required String label,
    required dynamic icon,
    Widget? expandedChild,
  }) {
    final isDark = context.isDarkMode;
    final isSelected = _selectedBottomCodes.contains(type);
    final activeColor = isDark ? const Color(0xFF00B0FF) : const Color(0xFF0284C7);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            HugeIcon(
              icon: icon,
              color: isSelected ? activeColor : NgamSurfaceTokens.iconMuted(isDark),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: isSelected ? NgamSurfaceTokens.textPrimary(isDark) : NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            NgamSwitch(
              value: isSelected,
              activeColor: const Color(0xFF00B0FF),
              onChanged: (v) {
                setState(() {
                  if (v) {
                    _selectedBottomCodes.add(type);
                  } else {
                    _selectedBottomCodes.remove(type);
                  }
                });
              },
            ),
          ],
        ),
        if (isSelected && expandedChild != null) expandedChild,
      ],
    );
  }

  Widget _buildPromoVoucherSelector() {
    final isDark = context.isDarkMode;
    if (_loadingVouchers) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00B0FF)),
            ),
            const SizedBox(width: 8),
            Text('Memuatkan baucar aktif dari Promosi...', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
          ],
        ),
      );
    }

    if (_activeVouchers.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.28)),
        ),
        child: Text(
          'Tiada baucar aktif dalam modul Promosi. Sila cipta baucar di bahagian Promosi terlebih dahulu untuk dipaparkan pada resit.',
          style: TextStyle(color: isDark ? Colors.amberAccent : const Color(0xFFB45309), fontSize: 11.5, height: 1.35),
        ),
      );
    }

    final selected = _selectedPromoVoucher;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected?.code.trim().toUpperCase(),
          hint: Text(
            'Pilih baucar...',
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
          ),
          dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
          isExpanded: true,
          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12.5),
          decoration: InputDecoration(
            labelText: 'Pilih Baucar Aktif (Promosi)',
            labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
            filled: true,
            fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.04),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF00B0FF)),
            ),
          ),
          items: _activeVouchers.map((v) {
            final code = v.code.trim().toUpperCase();
            final disc = _formatVoucherDiscount(v);
            return DropdownMenuItem<String>(
              value: code,
              child: Text(
                '$code · $disc',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val == null) return;
            setState(() {
              _promoCodeCtrl.text = val;
            });
          },
        ),
        if (selected != null) ...[
          const SizedBox(height: 6),
          Text(
            '${_formatVoucherDiscount(selected)} • ${_formatVoucherExpiry(selected)}${selected.minSpend > 0 ? ' • Min. RM ${selected.minSpend.toStringAsFixed(2)}' : ''}',
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // BOTTOM CODE SECTION (QR e-Receipt, WiFi, Barcode, & QR Baucar di bawah sekali)
  // ===========================================================================
  Widget _buildBottomCodeSection() {
    if (_selectedBottomCodes.isEmpty) {
      return const SizedBox.shrink();
    }
    final orderedTypes = [
      BottomCodeType.qrReceipt,
      BottomCodeType.qrWifi,
      BottomCodeType.qrPromo,
      BottomCodeType.barcode, // Sentiasa paling bawah sebelum Dikuasakan oleh Ngam
    ].where(_selectedBottomCodes.contains).toList();

    return Column(
      children: orderedTypes.map(_buildSingleBottomCode).toList(),
    );
  }

  String _escapeWifiQrValue(String input) {
    return input
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(':', r'\:')
        .replaceAll(',', r'\,')
        .replaceAll('"', r'\"');
  }

  Widget _buildSingleBottomCode(BottomCodeType type) {
    final cleanStore = _businessHandle.isNotEmpty
        ? _businessHandle
        : (_businessId.isNotEmpty ? _businessId : '');
    final qrSize = _paperWidth == 58 ? 84.0 : 96.0;

    switch (type) {
      case BottomCodeType.qrReceipt:
        final receiptUrl = AppEnvUrls.receiptUrl(
          refCode: 'NG-4029-2026',
          storeHandleOrId: cleanStore,
        );

        return Center(
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.black12),
                ),
                child: QrImageView(
                  data: receiptUrl,
                  version: receiptUrl.length <= 64 ? 4 : QrVersions.auto,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                  gapless: true,
                  padding: const EdgeInsets.all(4),
                  size: qrSize,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'receipt.qr_scan_receipt_hint'.tr(),
                style: _getReceiptFont(color: Colors.black87, fontSize: 7.5, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );

      case BottomCodeType.qrPromo:
        final voucher = _selectedPromoVoucher;
        if (voucher == null) return const SizedBox.shrink();
        final promoCode = voucher.code.trim().toUpperCase();
        final promoUrl = AppEnvUrls.promoUrl(
          code: promoCode,
          storeHandleOrId: cleanStore,
        );

        return Center(
          child: Column(
            children: [
              const SizedBox(height: 14),
              Text(
                _formatVoucherDiscount(voucher),
                style: _getReceiptFont(color: Colors.black, fontSize: 9.0, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.black12),
                ),
                child: QrImageView(
                  data: promoUrl,
                  version: promoUrl.length <= 64 ? 4 : QrVersions.auto,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                  gapless: true,
                  padding: const EdgeInsets.all(4),
                  size: qrSize,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'KOD: $promoCode',
                style: _getReceiptFont(color: Colors.black, fontSize: 8.0, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              if (voucher.minSpend > 0)
                Text(
                  'Min. belanja RM ${voucher.minSpend.toStringAsFixed(2)}',
                  style: _getReceiptFont(color: Colors.black87, fontSize: 7.0, fontWeight: FontWeight.w600),
                  textAlign: TextAlign.center,
                ),
              Text(
                _formatVoucherExpiry(voucher),
                style: _getReceiptFont(color: Colors.black87, fontSize: 7.0, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );

      case BottomCodeType.qrWifi:
        final rawSsid = _wifiSsidCtrl.text.trim();
        final rawPass = _wifiPassCtrl.text.trim();
        if (rawSsid.isEmpty) {
          return const SizedBox.shrink();
        }
        final wifiPayload = rawPass.isEmpty
            ? 'WIFI:T:nopass;S:${_escapeWifiQrValue(rawSsid)};;'
            : 'WIFI:T:WPA;S:${_escapeWifiQrValue(rawSsid)};P:${_escapeWifiQrValue(rawPass)};;';

        return Center(
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.black12),
                ),
                child: QrImageView(
                  data: wifiPayload,
                  version: wifiPayload.length <= 64 ? 4 : QrVersions.auto,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                  gapless: true,
                  padding: const EdgeInsets.all(4),
                  size: qrSize,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'receipt.qr_scan_wifi_hint'.tr(),
                style: _getReceiptFont(color: Colors.black87, fontSize: 7.5, fontWeight: FontWeight.bold),
              ),
              Text(
                'SSID: $rawSsid',
                style: _getReceiptFont(color: Colors.black45, fontSize: 7.0),
              ),
            ],
          ),
        );

      case BottomCodeType.barcode:
        return Center(
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                height: 30,
                width: _paperWidth == 58 ? 160 : 200,
                color: Colors.black,
                child: Row(
                  children: List.generate(42, (i) {
                    return Expanded(
                      flex: (i % 3 == 0) ? 2 : 1,
                      child: Container(
                        color: (i % 2 == 0) ? Colors.black : Colors.white,
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '*NG-4029-2026*',
                style: _getReceiptFont(color: Colors.black87, fontSize: 8.0, letterSpacing: 1.5),
              ),
            ],
          ),
        );

      case BottomCodeType.none:
        return const SizedBox(height: 6);
    }
  }

  // ===========================================================================
  // SERRATED CUT EDGE PAINTER (ZIGZAG TEETH)
  // ===========================================================================
  Widget _buildSerratedCutEdge({required bool isTop}) {
    return SizedBox(
      height: 6,
      width: double.infinity,
      child: CustomPaint(
        painter: _SerratedPainter(isTop: isTop),
      ),
    );
  }

  // ===========================================================================
  // TEXT FIELD HELPERS
  // ===========================================================================
  Widget _buildTextField({required TextEditingController controller, required String label}) {
    final isDark = context.isDarkMode;
    return TextField(
      controller: controller,
      onChanged: (_) => setState(() {}),
      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.0),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.0),
        filled: true,
        fillColor: NgamSurfaceTokens.cardBg(isDark),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF42A5F5))),
      ),
    );
  }

  Widget _buildTextFieldWithToggle({
    required TextEditingController controller,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: _buildTextField(controller: controller, label: label),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: value ? 'Papar pada resit' : 'Sembunyi daripada resit',
          child: NgamSwitch(
            value: value,
            activeColor: const Color(0xFF42A5F5),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// SERRATED ZIGZAG EDGE PAINTER (PHYSICAL TEAR CUT)
// =============================================================================
class _SerratedPainter extends CustomPainter {
  final bool isTop;
  const _SerratedPainter({required this.isTop});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFFFFDF8)
      ..style = PaintingStyle.fill;

    final path = Path();
    const toothWidth = 8.0;
    const toothHeight = 5.0;
    final teeth = (size.width / toothWidth).ceil();

    if (isTop) {
      path.moveTo(0.0, size.height);
      for (int i = 0; i < teeth; i++) {
        final x1 = i * toothWidth + (toothWidth / 2);
        final y1 = size.height - toothHeight;
        final x2 = (i + 1) * toothWidth;
        final y2 = size.height;
        path.lineTo(x1, y1);
        path.lineTo(x2, y2);
      }
      path.lineTo(size.width, size.height);
      path.close();
    } else {
      path.moveTo(0.0, 0.0);
      for (int i = 0; i < teeth; i++) {
        final x1 = i * toothWidth + (toothWidth / 2);
        final y1 = toothHeight;
        final x2 = (i + 1) * toothWidth;
        const y2 = 0.0;
        path.lineTo(x1, y1);
        path.lineTo(x2, y2);
      }
      path.lineTo(size.width, 0.0);
      path.close();
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
