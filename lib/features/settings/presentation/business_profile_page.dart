import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../widgets/ngam_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_popover_menu.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/map_picker_screen.dart';
import '../data/business_service.dart';
import 'business_kyc_page.dart';
import '../models/business_type_catalog.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/ngam_switch.dart';

class BusinessProfilePage extends StatefulWidget {
  const BusinessProfilePage({super.key});

  @override
  State<BusinessProfilePage> createState() => _BusinessProfilePageState();
}

class _BusinessProfilePageState extends State<BusinessProfilePage> {
  final _service = BusinessService();
  final _formKey = GlobalKey<FormState>();

  // Section/field keys for accurate auto-scroll on validation failure
  final _nameFieldKey = GlobalKey();
  final _handleFieldKey = GlobalKey();
  final _phoneFieldKey = GlobalKey();
  final _emailFieldKey = GlobalKey();
  final _addressFieldKey = GlobalKey();
  final _mapSectionKey = GlobalKey();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _detectingGps = false;
  bool _importingGps = false;
  bool _emailAutoFilledFromAccount = false;
  String? _businessId;

  // Identity Controllers
  final _nameController = TextEditingController();
  final _handleController = TextEditingController();
  bool _isHandleCustomized = false;
  String? _selectedIndustry;
  final _regNoController = TextEditingController();
  final _sstNoController = TextEditingController();

  // Contact Controllers
  final _phoneController = TextEditingController();
  String _initialPhone = '';
  final _emailController = TextEditingController();
  final _websiteController = TextEditingController();

  // Address Controllers
  final _gmapsLinkController = TextEditingController();
  final _addressLineController = TextEditingController();
  final _postcodeController = TextEditingController();
  final _cityController = TextEditingController();
  String? _selectedState;
  final _countryController = TextEditingController(text: 'Malaysia');

  // Media & Geolocation
  String? _logoUrl;
  String? _coverUrl;
  double? _latitude;
  double? _longitude;

  // Settings (Operating hours & Store features)
  bool _isHalal = false;
  TimeOfDay _openTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _closeTime = const TimeOfDay(hour: 22, minute: 0);
  bool _is24Hours = false;
  int _slotDuration = 30;
  int _estimatedWaitMinutes = 15;
  final _chairsController = TextEditingController(text: '1');
  bool _enableWalkIn = false;
  bool _enableBooking = false;
  bool _enableOrder = true;
  Map<String, dynamic> _existingOperatingHours = {};

  // Banking & Compliance
  String? _selectedBank;
  final _accountHolderController = TextEditingController();
  final _accountNumberController = TextEditingController();

  static const List<String> _malaysianStates = [
    'Kuala Lumpur',
    'Selangor',
    'Penang',
    'Johor',
    'Perak',
    'Melaka',
    'Kedah',
    'Pahang',
    'Negeri Sembilan',
    'Kelantan',
    'Terengganu',
    'Perlis',
    'Sabah',
    'Sarawak',
    'Putrajaya',
    'Labuan',
  ];

  static const List<String> _malaysianBanks = [
    'Maybank',
    'CIMB Bank',
    'Public Bank',
    'RHB Bank',
    'Hong Leong Bank',
    'AmBank',
    'Bank Islam',
    'Affin Bank',
    'Alliance Bank',
    'Standard Chartered',
    'HSBC Bank',
    'Other Bank',
  ];

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onNameChanged);
    _loadProfile();
  }

  void _onNameChanged() {
    if (!_isHandleCustomized && (_businessId == null || _handleController.text.trim().isEmpty)) {
      final generated = BusinessService.generateHandleFromName(_nameController.text);
      if (_handleController.text != generated) {
        _handleController.text = generated;
      }
    }
  }

  void _populateProfile(Map<String, dynamic> data) {
    _businessId = data['id'];
    _nameController.text = data['business_name'] ?? '';

    final handle = (data['business_handle'] as String?)?.trim() ?? '';
    if (handle.isNotEmpty) {
      _handleController.text = handle.replaceAll('@', '').toLowerCase();
      _isHandleCustomized = true;
    } else if (_nameController.text.isNotEmpty) {
      _handleController.text = BusinessService.generateHandleFromName(_nameController.text);
      _isHandleCustomized = false;
    }

    // Load granular business_type from businesses.business_type first, then operating_hours, else business_industry
    String? granularType = data['business_type']?.toString().trim();
    if (granularType == null || granularType.isEmpty) {
      if (data['settings'] != null && data['settings'] is Map) {
        final s = data['settings'] as Map<String, dynamic>;
        final op = s['operating_hours'];
        if (op is Map && op['business_type'] != null) {
          granularType = op['business_type']?.toString();
        }
      }
    }

    final legacyInd = (data['business_industry'] as String?)?.trim().toLowerCase();
    final rawIndustry = (granularType != null && granularType.isNotEmpty)
        ? granularType.toLowerCase()
        : (legacyInd != null && legacyInd.isNotEmpty && legacyInd != 'services' ? legacyInd : null);
    final matched = rawIndustry != null ? BusinessTypeCatalog.findById(rawIndustry) : null;
    _selectedIndustry = matched?.id;

    _regNoController.text = data['business_registration_number'] ?? '';
    _sstNoController.text = data['sst_number'] ?? '';
    _phoneController.text = data['business_phone'] ?? '';
    _initialPhone = _phoneController.text.trim();

    final savedEmail = (data['business_email'] as String?)?.trim() ?? '';
    final accountEmail = _service.currentAccountEmail ?? '';
    if (savedEmail.isNotEmpty) {
      _emailController.text = savedEmail;
      _emailAutoFilledFromAccount =
          accountEmail.isNotEmpty && savedEmail.toLowerCase() == accountEmail.toLowerCase();
    } else if (accountEmail.isNotEmpty) {
      _emailController.text = accountEmail;
      _emailAutoFilledFromAccount = true;
    } else {
      _emailController.text = '';
      _emailAutoFilledFromAccount = false;
    }

    _websiteController.text = data['business_website'] ?? '';

    _addressLineController.text = data['address_line'] ?? '';
    _postcodeController.text = data['postcode'] ?? '';
    _cityController.text = data['business_city'] ?? '';

    final stateVal = data['state'] as String?;
    if (stateVal != null && _malaysianStates.contains(stateVal)) {
      _selectedState = stateVal;
    } else if (stateVal != null && stateVal.isNotEmpty) {
      _selectedState = stateVal;
    }

    _countryController.text = data['business_country'] ?? 'Malaysia';
    _logoUrl = data['business_logo_url'];
    _coverUrl = data['business_cover_url'];
    _latitude = (data['latitude'] as num?)?.toDouble();
    _longitude = (data['longitude'] as num?)?.toDouble();

    bool hasExplicitServiceModes = false;

    // Load Settings if present
    if (data['settings'] != null) {
      final settings = data['settings'] as Map<String, dynamic>;
      _isHalal = settings['is_halal'] ?? false;
      _slotDuration = settings['slot_duration'] ?? 30;
      _chairsController.text = (settings['total_chairs'] ?? 1).toString();

      final opHours = settings['operating_hours'];
      if (opHours is Map) {
        _existingOperatingHours = Map<String, dynamic>.from(opHours);
        final openStr = opHours['open_time'] as String?;
        final closeStr = opHours['close_time'] as String?;
        _is24Hours = opHours['is_24_hours'] == true ||
            (openStr == '00:00' && (closeStr == '23:59' || closeStr == '00:00'));
        if (openStr != null && openStr.contains(':')) {
          final parts = openStr.split(':');
          _openTime = TimeOfDay(hour: int.tryParse(parts[0]) ?? 9, minute: int.tryParse(parts[1]) ?? 0);
        }
        if (closeStr != null && closeStr.contains(':')) {
          final parts = closeStr.split(':');
          _closeTime = TimeOfDay(hour: int.tryParse(parts[0]) ?? 22, minute: int.tryParse(parts[1]) ?? 0);
        }

        if (opHours['estimated_wait_minutes'] != null) {
          _estimatedWaitMinutes = (opHours['estimated_wait_minutes'] as num?)?.toInt() ?? 15;
        }

        if (opHours['service_modes'] is List) {
          hasExplicitServiceModes = true;
          final modes = (opHours['service_modes'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList();
          _enableWalkIn = modes.contains('walkin');
          _enableBooking = modes.contains('booking');
          _enableOrder = modes.contains('order');
        } else if (opHours.containsKey('enable_walkin') ||
            opHours.containsKey('enable_booking') ||
            opHours.containsKey('enable_order')) {
          hasExplicitServiceModes = true;
          _enableWalkIn = opHours['enable_walkin'] == true;
          _enableBooking = opHours['enable_booking'] == true;
          _enableOrder = opHours['enable_order'] == true;
        }
      }
    }

    if (!hasExplicitServiceModes) {
      final rec = BusinessTypeCatalog.recommendedServiceModes(_selectedIndustry);
      _enableWalkIn = rec.walkIn;
      _enableBooking = rec.booking;
      _enableOrder = rec.order;
    }

    // Load Compliance if present
    if (data['compliance'] != null) {
      final compliance = data['compliance'] as Map<String, dynamic>;
      final bank = compliance['bank_name'] as String?;
      if (bank != null && _malaysianBanks.contains(bank)) {
        _selectedBank = bank;
      } else if (bank != null && bank.isNotEmpty) {
        _selectedBank = 'Other Bank';
      }
      _accountHolderController.text = compliance['account_holder'] ?? '';
      _accountNumberController.text = compliance['account_number'] ?? '';
    }
  }

  static bool _isValidHandleChars(String handle) {
    if (handle.isEmpty) return false;
    if (!RegExp(r'^[a-z0-9._-]+$').hasMatch(handle)) return false;
    if (handle.startsWith('.') || handle.endsWith('.') || handle.contains('..')) {
      return false;
    }
    return true;
  }

  static bool _isValidEmail(String email) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  }

  void _scrollToKey(GlobalKey key) {
    final targetContext = key.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.22,
    );
  }

  Future<void> _loadProfile() async {
    // 1. Tunjuk data cache profil serta-merta jika ada (0 saat / sifar loading)
    final cached = BusinessService.cachedProfile ?? await BusinessService.loadCachedProfile();
    if (cached != null && mounted) {
      _populateProfile(cached);
      setState(() => _isLoading = false);
    } else if (mounted) {
      final accountEmail = _service.currentAccountEmail;
      if (accountEmail != null && _emailController.text.trim().isEmpty) {
        _emailController.text = accountEmail;
        _emailAutoFilledFromAccount = true;
      }
      setState(() => _isLoading = true);
    }

    // 2. Tarik profil terkini dari Supabase di latar belakang
    try {
      final data = await _service.getBusinessProfile(autoCreate: false, forceRefresh: true);
      if (mounted && data != null) {
        _populateProfile(data);
      } else if (mounted && _emailController.text.trim().isEmpty) {
        final accountEmail = _service.currentAccountEmail;
        if (accountEmail != null) {
          _emailController.text = accountEmail;
          _emailAutoFilledFromAccount = true;
        }
      }
    } catch (e) {
      debugPrint('[BusinessProfilePage] Error loading profile: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _formatTimeOfDay(TimeOfDay tod) {
    final hour = tod.hour.toString().padLeft(2, '0');
    final minute = tod.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _saveProfile() async {
    // Auto-fill business email from signed-in account if user left it empty
    final accountEmail = _service.currentAccountEmail ?? '';
    if (_emailController.text.trim().isEmpty && accountEmail.isNotEmpty) {
      _emailController.text = accountEmail;
      _emailAutoFilledFromAccount = true;
    }

    final cleanHandle =
        _handleController.text.trim().replaceAll('@', '').toLowerCase();
    final emailText = _emailController.text.trim();

    if (!_formKey.currentState!.validate()) {
      String msg;
      GlobalKey? targetKey;

      if (_nameController.text.trim().isEmpty) {
        msg = 'business_profile.business_name_required'.tr();
        targetKey = _nameFieldKey;
      } else if (cleanHandle.isEmpty) {
        msg = 'business_profile.handle_empty_error'.tr();
        targetKey = _handleFieldKey;
      } else if (cleanHandle.length < 3 || cleanHandle.length > 30) {
        msg = 'business_profile.handle_length_error'.tr();
        targetKey = _handleFieldKey;
      } else if (!_isValidHandleChars(cleanHandle)) {
        msg = 'business_profile.handle_chars_error'.tr();
        targetKey = _handleFieldKey;
      } else if (_phoneController.text.trim().isEmpty) {
        msg = 'business_profile.phone_required'.tr();
        targetKey = _phoneFieldKey;
      } else if (emailText.isNotEmpty && !_isValidEmail(emailText)) {
        msg = 'business_profile.email_invalid'.tr();
        targetKey = _emailFieldKey;
      } else if (_addressLineController.text.trim().isEmpty) {
        msg = 'business_profile.address_required'.tr();
        targetKey = _addressFieldKey;
      } else {
        msg = 'business_profile.check_highlighted_fields'.tr();
      }

      if (targetKey != null) {
        _scrollToKey(targetKey);
      }
      showGlassToast(context, msg, isError: true);
      return;
    }

    if (_latitude == null || _longitude == null) {
      _scrollToKey(_mapSectionKey);
      showGlassToast(context, 'business_profile.map_pin_required'.tr(), isError: true);
      return;
    }

    if (cleanHandle.isEmpty) {
      _scrollToKey(_handleFieldKey);
      showGlassToast(context, 'business_profile.handle_empty_error'.tr(), isError: true);
      return;
    }
    if (cleanHandle.length < 3 || cleanHandle.length > 30) {
      _scrollToKey(_handleFieldKey);
      showGlassToast(context, 'business_profile.handle_length_error'.tr(), isError: true);
      return;
    }
    if (!_isValidHandleChars(cleanHandle)) {
      _scrollToKey(_handleFieldKey);
      showGlassToast(context, 'business_profile.handle_chars_error'.tr(), isError: true);
      return;
    }

    setState(() => _isSaving = true);

    // Uniqueness validation against Supabase
    final isAvailable = await _service.isHandleAvailable(cleanHandle, excludeBusinessId: _businessId);
    if (!isAvailable) {
      setState(() => _isSaving = false);
      if (mounted) {
        _scrollToKey(_handleFieldKey);
        showGlassToast(context, 'business_profile.handle_taken_error'.tr(args: [cleanHandle]), isError: true);
      }
      return;
    }

    final currentPhone = _phoneController.text.trim();
    if (currentPhone.isNotEmpty &&
        (_businessId == null || currentPhone != _initialPhone)) {
      final phoneOk = await _service.isPhoneAvailable(
        currentPhone,
        excludeBusinessId: _businessId,
      );
      if (!phoneOk) {
        setState(() => _isSaving = false);
        if (mounted) {
          _scrollToKey(_phoneFieldKey);
          showGlassToast(context, 'business_profile.phone_taken_error'.tr(), isError: true);
        }
        return;
      }
    }

    final dbIndustry = BusinessTypeCatalog.toDbIndustry(_selectedIndustry);
    final selectedTypeItem = _selectedIndustry != null
        ? BusinessTypeCatalog.findById(_selectedIndustry)
        : null;
    final categoryGroup = selectedTypeItem?.categoryGroup;
    final bookingMode = selectedTypeItem?.bookingMode;

    final resolvedEmail = emailText.isNotEmpty ? emailText : accountEmail;

    final businessData = <String, dynamic>{
      'business_name': _nameController.text.trim(),
      'business_handle': cleanHandle,
      'business_industry': dbIndustry,
      if (categoryGroup != null) 'category_group': categoryGroup,
      if (_selectedIndustry != null) 'business_type': _selectedIndustry,
      if (bookingMode != null) 'booking_mode': bookingMode,
      'business_registration_number': _regNoController.text.trim().isNotEmpty
          ? _regNoController.text.trim()
          : 'PENDING-REG',
      'sst_number': _sstNoController.text.trim(),
      'business_phone': _phoneController.text.trim(),
      'business_email': resolvedEmail,
      'business_website': _websiteController.text.trim(),
      'address_line': _addressLineController.text.trim(),
      'postcode': _postcodeController.text.trim(),
      'business_city': _cityController.text.trim(),
      'state': _selectedState ?? '',
      'business_country': _countryController.text.trim().isNotEmpty
          ? _countryController.text.trim()
          : 'Malaysia',
      'latitude': _latitude,
      'longitude': _longitude,
      'business_logo_url': _logoUrl,
      'business_cover_url': _coverUrl,
    };

    if (!_enableWalkIn && !_enableBooking && !_enableOrder) {
      setState(() => _enableOrder = true);
    }

    final serviceModesList = <String>[
      if (_enableWalkIn) 'walkin',
      if (_enableBooking) 'booking',
      if (_enableOrder) 'order',
    ];

    // Tarik operating_hours terkini dari pelayan sebelum gabung supaya bilik penginapan / tarikh disekat tidak tertindih
    Map<String, dynamic> baseOpHours = Map<String, dynamic>.from(_existingOperatingHours);
    try {
      final freshProfile = await _service.getBusinessProfile(autoCreate: false, forceRefresh: true);
      final freshSettings = freshProfile?['settings'];
      if (freshSettings is Map && freshSettings['operating_hours'] is Map) {
        baseOpHours = Map<String, dynamic>.from(freshSettings['operating_hours'] as Map);
      }
    } catch (_) {}

    final mergedOperatingHours = <String, dynamic>{
      ...baseOpHours,
      if (_selectedIndustry != null) 'business_type': _selectedIndustry,
      if (categoryGroup != null) 'category_group': categoryGroup,
      if (bookingMode != null) 'booking_mode': bookingMode,
      'is_24_hours': _is24Hours,
      'open_time': _is24Hours ? '00:00' : _formatTimeOfDay(_openTime),
      'close_time': _is24Hours ? '23:59' : _formatTimeOfDay(_closeTime),
      'days': baseOpHours['days'] ??
          ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
      'service_modes': serviceModesList,
      'enable_walkin': _enableWalkIn,
      'enable_booking': _enableBooking,
      'enable_order': _enableOrder,
      'estimated_wait_minutes': _estimatedWaitMinutes,
    };
    _existingOperatingHours = mergedOperatingHours;

    final settingsData = {
      'is_halal': _isHalal,
      'slot_duration': _slotDuration,
      'total_chairs': int.tryParse(_chairsController.text.trim()) ?? 1,
      'operating_hours': mergedOperatingHours,
    };

    final complianceData = {
      'bank_name': _selectedBank ?? '',
      'account_holder': _accountHolderController.text.trim(),
      'account_number': _accountNumberController.text.trim(),
    };

    try {
      await _service.saveFullBusinessDetails(
        businessId: _businessId,
        businessData: businessData,
        settingsData: settingsData,
        complianceData: complianceData,
      );
      BusinessService.invalidateCache();

      if (mounted) {
        showGlassToast(context, 'business_profile.save_success'.tr());
        // Refresh profile state
        await _loadProfile();
      }
    } on PostgrestException catch (e, stack) {
      debugPrint('Failed to save business details: $e\n$stack');
      if (mounted) {
        final isPhoneTaken = e.code == '23505' &&
            (e.message.contains('PHONE_ALREADY_IN_USE') ||
                e.message.contains('idx_businesses_unique_owner_phone') ||
                e.message.contains('phone'));
        if (isPhoneTaken) {
          _scrollToKey(_phoneFieldKey);
          showGlassToast(context, 'business_profile.phone_taken_error'.tr(), isError: true);
        } else {
          showGlassToast(context, 'business_profile.save_error'.tr(), isError: true);
        }
      }
    } catch (e, stack) {
      debugPrint('Failed to save business details: $e\n$stack');
      if (mounted) {
        showGlassToast(context, 'business_profile.save_error'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _pickAndUploadImage(String type) async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: type == 'logo' ? 1024 : 2560,
      maxHeight: type == 'logo' ? 1024 : 1440,
      imageQuality: 90,
    );

    if (image == null) return;

    setState(() => _isSaving = true);

    try {
      // Ensure business exists before uploading
      if (_businessId == null) {
        final created = await _service.createBusinessProfile(
          businessName: _nameController.text.trim().isNotEmpty
              ? _nameController.text.trim()
              : 'My Business',
          businessIndustry: _selectedIndustry ?? 'services',
        );
        _businessId = created['id'];
      }

      final folder = type == 'logo' ? 'logos' : 'covers';
      final url = await _service.uploadBusinessImage(_businessId!, folder, image);

      if (url != null) {
        final field = type == 'logo' ? 'business_logo_url' : 'business_cover_url';
        await _service.updateBusinessProfile(_businessId!, {field: url});

        setState(() {
          if (type == 'logo') _logoUrl = url;
          if (type == 'cover') _coverUrl = url;
        });

        if (mounted) {
          final label = type == 'logo'
              ? 'business_profile.logo_name'.tr()
              : 'business_profile.cover_name'.tr();
          showGlassToast(context, 'business_profile.upload_success'.tr(args: [label]));
        }
      } else {
        if (mounted) showGlassToast(context, 'business_profile.upload_failed'.tr(), isError: true);
      }
    } catch (e) {
      if (mounted) showGlassToast(context, 'business_profile.upload_error'.tr(args: [e.toString()]), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _nameController.removeListener(_onNameChanged);
    _nameController.dispose();
    _handleController.dispose();
    _regNoController.dispose();
    _sstNoController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _websiteController.dispose();
    _addressLineController.dispose();
    _gmapsLinkController.dispose();
    _postcodeController.dispose();
    _cityController.dispose();
    _countryController.dispose();
    _chairsController.dispose();
    _accountHolderController.dispose();
    _accountNumberController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isNewBusiness = _businessId == null;
    final kycGold = NgamSurfaceTokens.readableAccent(const Color(0xFFFBBF24), isDark);

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: isNewBusiness
          ? 'business_profile.add_business_title'.tr()
          : 'business_profile.title'.tr(),
      subtitle: 'business_profile.subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedTick01,
          tooltip: 'business_profile.save_tooltip'.tr(),
          isLoading: _isSaving,
          onTap: _isSaving ? null : _saveProfile,
        ),
      ],
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 80, 20, 120),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Cover & Logo Branding
                        _buildImagesSection(),

                        const SizedBox(height: 36),

                        // Section 1: Business Identity
                        _buildSectionHeader(
                          title: 'business_profile.identity_title'.tr(),
                          subtitle: 'business_profile.identity_subtitle'.tr(),
                          icon: HugeIcons.strokeRoundedStore01,
                        ),
                        const SizedBox(height: 16),
                        _buildCardContainer([
                          // Business Name (Required)
                          KeyedSubtree(
                            key: _nameFieldKey,
                            child: _buildTextField(
                              label: 'business_profile.business_name_label'.tr(),
                              controller: _nameController,
                              icon: HugeIcons.strokeRoundedStore01,
                              hint: 'business_profile.business_name_hint'.tr(),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'business_profile.business_name_required'.tr();
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Business Handle (@handle for unique URL and QR standees)
                          KeyedSubtree(
                            key: _handleFieldKey,
                            child: _buildHandleField(),
                          ),

                          const SizedBox(height: 16),

                          // Industry Selector (fnb, barber, retail, services, stay)
                          _buildIndustrySelector(),

                          const SizedBox(height: 10),
                          Theme(
                            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(top: 10),
                              iconColor: NgamSurfaceTokens.iconMuted(isDark),
                              collapsedIconColor: NgamSurfaceTokens.iconMuted(isDark),
                              title: Text(
                                'business_profile.optional_details_title'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              children: [
                                _buildTextField(
                                  label: 'business_profile.sst_label'.tr(),
                                  controller: _sstNoController,
                                  icon: HugeIcons.strokeRoundedInvoice01,
                                  hint: 'business_profile.sst_hint'.tr(),
                                ),
                                const SizedBox(height: 14),
                                _buildTextField(
                                  label: 'business_profile.website_label'.tr(),
                                  controller: _websiteController,
                                  icon: HugeIcons.strokeRoundedGlobe02,
                                  keyboardType: TextInputType.url,
                                  hint: 'business_profile.website_hint'.tr(),
                                ),
                              ],
                            ),
                          ),
                          if (_businessId != null) ...[
                            const SizedBox(height: 10),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: kycGold.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: HugeIcon(
                                  icon: HugeIcons.strokeRoundedSecurityCheck,
                                  color: kycGold,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                'kyc.entry_title'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                'kyc.entry_sub'.tr(),
                                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                              ),
                              trailing: HugeIcon(
                                icon: HugeIcons.strokeRoundedArrowRight01,
                                color: NgamSurfaceTokens.iconMuted(isDark),
                                size: 18,
                              ),
                              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) => BusinessKycPage(businessId: _businessId!))),
                            ),
                          ],
                        ]),

                        const SizedBox(height: 28),

                        // Section 2: Contact Info
                        _buildSectionHeader(
                          title: 'business_profile.contact_title'.tr(),
                          subtitle: 'business_profile.contact_subtitle'.tr(),
                          icon: HugeIcons.strokeRoundedCall02,
                        ),
                        const SizedBox(height: 16),
                        _buildCardContainer([
                          KeyedSubtree(
                            key: _phoneFieldKey,
                            child: _buildTextField(
                              label: '${'business_profile.phone_label'.tr()} *',
                              controller: _phoneController,
                              icon: HugeIcons.strokeRoundedCall02,
                              keyboardType: TextInputType.phone,
                              hint: 'business_profile.phone_hint'.tr(),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'business_profile.phone_required'.tr();
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(height: 16),
                          KeyedSubtree(
                            key: _emailFieldKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildTextField(
                                  label: 'business_profile.email_label'.tr(),
                                  controller: _emailController,
                                  icon: HugeIcons.strokeRoundedMail01,
                                  keyboardType: TextInputType.emailAddress,
                                  hint: _service.currentAccountEmail ??
                                      'business_profile.email_hint'.tr(),
                                  validator: (val) {
                                    final t = (val ?? '').trim();
                                    if (t.isNotEmpty && !_isValidEmail(t)) {
                                      return 'business_profile.email_invalid'.tr();
                                    }
                                    return null;
                                  },
                                ),
                                if (_emailAutoFilledFromAccount &&
                                    (_service.currentAccountEmail?.isNotEmpty ?? false)) ...[
                                  const SizedBox(height: 6),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: Row(
                                      children: [
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                                          size: 13,
                                          color: NgamSurfaceTokens.readableAccent(
                                            const Color(0xFF10B981),
                                            isDark,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'business_profile.email_auto_account_hint'.tr(),
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ]),

                        const SizedBox(height: 28),

                        // Section 3: Physical Address & Map Location Pin
                        _buildSectionHeader(
                          title: '${'business_profile.location_title'.tr()} *',
                          subtitle: 'business_profile.location_subtitle'.tr(),
                          icon: HugeIcons.strokeRoundedLocation01,
                        ),
                        const SizedBox(height: 16),
                        _buildCardContainer([
                          _buildGoogleMapsImportBox(),
                          const SizedBox(height: 16),
                          KeyedSubtree(
                            key: _addressFieldKey,
                            child: _buildTextField(
                              label: 'business_profile.street_label'.tr(),
                              controller: _addressLineController,
                              icon: HugeIcons.strokeRoundedLocation01,
                              hint: 'business_profile.street_hint'.tr(),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'business_profile.address_required'.tr();
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: _buildTextField(
                                  label: 'business_profile.postcode_label'.tr(),
                                  controller: _postcodeController,
                                  icon: HugeIcons.strokeRoundedMailbox01,
                                  keyboardType: TextInputType.number,
                                  hint: 'business_profile.postcode_hint'.tr(),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 3,
                                child: _buildTextField(
                                  label: 'business_profile.city_label'.tr(),
                                  controller: _cityController,
                                  icon: HugeIcons.strokeRoundedCity01,
                                  hint: 'business_profile.city_hint'.tr(),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _buildStateDropdown(),
                          const SizedBox(height: 20),
                          Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                          const SizedBox(height: 16),
                          // Map Picker
                          KeyedSubtree(
                            key: _mapSectionKey,
                            child: _buildMapSection(),
                          ),
                        ]),

                        const SizedBox(height: 28),

                        // Section 4A: Store Service Modes (Walk-In / Booking / Order)
                        _buildSectionHeader(
                          title: 'business_profile.service_modes_title'.tr(),
                          subtitle: 'business_profile.service_modes_subtitle'.tr(),
                          icon: HugeIcons.strokeRoundedTicket01,
                        ),
                        const SizedBox(height: 16),
                        _buildServiceModesSection(),

                        const SizedBox(height: 28),

                        // Section 4B: Operating Hours & Settings
                        _buildSectionHeader(
                          title: 'business_profile.hours_section_title'.tr(),
                          subtitle: 'business_profile.hours_section_subtitle'.tr(),
                          icon: HugeIcons.strokeRoundedTime02,
                        ),
                        const SizedBox(height: 16),
                        _buildCardContainer([
                          // Halal Toggle
                          _buildHalalSwitch(),
                          const SizedBox(height: 20),
                          Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                          const SizedBox(height: 20),

                          // Operating Hours & Rush Hour link (single source of truth)
                          Material(
                            color: NgamSurfaceTokens.subCardBg(isDark),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => context.push('/operating-hours'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    const HugeIcon(
                                      icon: HugeIcons.strokeRoundedClock01,
                                      color: Color(0xFF42A5F5),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'store_readiness.manage_hours_title'
                                                .tr(),
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textPrimary(isDark),
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'store_readiness.manage_hours_sub'
                                                .tr(),
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textSecondary(isDark),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    HugeIcon(
                                      icon: HugeIcons.strokeRoundedArrowRight01,
                                      color: NgamSurfaceTokens.iconMuted(isDark),
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ]),

                        const SizedBox(height: 32),

                        // Submit Button
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton(
                            onPressed: _isSaving ? null : _saveProfile,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF42A5F5),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xFF42A5F5).withValues(alpha: 0.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              elevation: 2,
                            ),
                            child: _isSaving
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'business_profile.saving_details'.tr(),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      HugeIcon(
                                        icon: isNewBusiness
                                            ? HugeIcons.strokeRoundedAdd01
                                            : HugeIcons.strokeRoundedTick01,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isNewBusiness
                                            ? 'business_profile.add_business_btn'.tr()
                                            : 'business_profile.save_changes_btn'.tr(),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Widget Builders
  // ---------------------------------------------------------------------------

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required dynamic icon,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: HugeIcon(
            icon: icon,
            color: const Color(0xFF42A5F5),
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCardContainer(List<Widget> children) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(20),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildImagesSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Cover Image
        GestureDetector(
          onTap: () => _pickAndUploadImage('cover'),
          child: Container(
            height: 170,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.cardBg(isDark),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.045),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_coverUrl != null && _coverUrl!.isNotEmpty)
                  NgamNetworkImage(
                    imageUrl: _coverUrl!,
                    cacheWidth: 960,
                    fit: BoxFit.cover,
                    errorBuilder: (_) => const SizedBox.shrink(),
                  ),
                if (_coverUrl == null)
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCamera01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 32,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'business_profile.upload_cover_hint'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                      ),
                    ],
                  )
                else
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedEdit02,
                              color: Colors.white,
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text('business_profile.change_cover'.tr(), style: const TextStyle(color: Colors.white, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Logo Avatar
        Positioned(
          bottom: -32,
          left: 20,
          child: GestureDetector(
            onTap: () => _pickAndUploadImage('logo'),
            child: Container(
              height: 90,
              width: 90,
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                shape: BoxShape.circle,
                border: Border.all(color: NgamSurfaceTokens.scaffoldBg(isDark), width: 4),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: Stack(
                children: [
                  if (_logoUrl != null && _logoUrl!.isNotEmpty)
                    Positioned.fill(
                      child: ClipOval(
                        child: NgamNetworkImage(
                          imageUrl: _logoUrl!,
                          cacheWidth: 240,
                          fit: BoxFit.cover,
                          errorBuilder: (_) => Center(
                            child: HugeIcon(
                              icon: HugeIcons.strokeRoundedStore01,
                              color: NgamSurfaceTokens.iconMuted(isDark),
                              size: 30,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedStore01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 30,
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF42A5F5),
                        shape: BoxShape.circle,
                        border: Border.all(color: NgamSurfaceTokens.scaffoldBg(isDark), width: 2),
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedCamera01,
                        color: Colors.white,
                        size: 14,
                        strokeWidth: 2.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHandleField() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawHandle = _handleController.text.trim().replaceAll('@', '').toLowerCase();
    final isValidLength = rawHandle.length >= 3 && rawHandle.length <= 30;
    final isValidFormat = _isValidHandleChars(rawHandle);
    final isValid = isValidLength && isValidFormat;
    final validColor = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);
    final warnColor = NgamSurfaceTokens.readableAccent(const Color(0xFFFBBF24), isDark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'business_profile.handle_label'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (rawHandle.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isValid ? validColor : warnColor).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isValid ? validColor : warnColor).withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(
                      icon: isValid ? HugeIcons.strokeRoundedCheckmarkCircle02 : HugeIcons.strokeRoundedInformationCircle,
                      size: 12,
                      color: isValid ? validColor : warnColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isValid
                          ? 'business_profile.handle_valid_format'.tr()
                          : (!isValidLength
                              ? 'business_profile.handle_length_rule'.tr()
                              : 'business_profile.handle_chars_rule'.tr()),
                      style: TextStyle(
                        color: isValid ? validColor : warnColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        TextFormField(
          controller: _handleController,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
          onChanged: (val) {
            _isHandleCustomized = true;
            setState(() {});
          },
          validator: (val) {
            final clean = (val ?? '').trim().replaceAll('@', '').toLowerCase();
            if (clean.isEmpty) return 'business_profile.handle_empty_error'.tr();
            if (clean.length < 3 || clean.length > 30) return 'business_profile.handle_length_error'.tr();
            if (!_isValidHandleChars(clean)) {
              return 'business_profile.handle_chars_error'.tr();
            }
            return null;
          },
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            hintText: 'business_profile.handle_hint'.tr(),
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
            prefixIcon: Container(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedAt,
                    color: Color(0xFF42A5F5),
                    size: 18,
                  ),
                  SizedBox(width: 4),
                ],
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 38),
            suffixIcon: rawHandle.isNotEmpty
                ? IconButton(
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedMagicWand01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 16,
                    ),
                    tooltip: 'business_profile.handle_regen_tooltip'.tr(),
                    onPressed: () {
                      if (_nameController.text.trim().isNotEmpty) {
                        setState(() {
                          _handleController.text = BusinessService.generateHandleFromName(_nameController.text);
                          _isHandleCustomized = false;
                        });
                      }
                    },
                  )
                : null,
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF42A5F5)),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Live URL Preview Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF42A5F5).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.22)),
          ),
          child: Row(
            children: [
              const HugeIcon(icon: HugeIcons.strokeRoundedLink01, color: Color(0xFF42A5F5), size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'business_profile.store_link_prefix'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text: '${AppEnvUrls.customerHost}/@',
                        style: TextStyle(
                          color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1D4ED8),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      TextSpan(
                        text: rawHandle.isEmpty ? 'handle' : rawHandle,
                        style: TextStyle(
                          color: rawHandle.isEmpty ? NgamSurfaceTokens.textMuted(isDark) : const Color(0xFF42A5F5),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (rawHandle.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    final url = AppEnvUrls.storeUrl(handle: rawHandle);
                    Clipboard.setData(ClipboardData(text: url));
                    showGlassToast(context, 'business_profile.link_copied_toast'.tr(args: [url]));
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.08, lightAlpha: 0.07),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: HugeIcon(
                      icon: HugeIcons.strokeRoundedCopy01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 14,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildIndustrySelector() {
    final active = _selectedIndustry != null
        ? BusinessTypeCatalog.findById(_selectedIndustry)
        : null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final brandGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final amberAccent = NgamSurfaceTokens.readableAccent(const Color(0xFFFBBF24), isDark);
    final accent = active != null ? brandGreen : amberAccent;

    final labelColor = NgamSurfaceTokens.textSecondary(isDark);
    final cardBg = NgamSurfaceTokens.subCardBg(isDark);
    final titleColor = NgamSurfaceTokens.textPrimary(isDark);
    final descColor = NgamSurfaceTokens.textSecondary(isDark);
    final dividerColor = NgamSurfaceTokens.divider(isDark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'business_type.title'.tr(),
            style: TextStyle(
              color: labelColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        InkWell(
          onTap: () async {
            final query = _selectedIndustry != null ? '?current=$_selectedIndustry' : '';
            final result = await context.push<String>('/business-type$query');
            if (result != null && result.isNotEmpty && mounted) {
              setState(() {
                _selectedIndustry = result;
                if (_existingOperatingHours['service_modes'] == null) {
                  final rec = BusinessTypeCatalog.recommendedServiceModes(result);
                  _enableWalkIn = rec.walkIn;
                  _enableBooking = rec.booking;
                  _enableOrder = rec.order;
                }
              });
            }
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: accent.withValues(alpha: isDark ? 0.38 : 0.45),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Icon + Full-Width Title & Description (never crushed!)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: HugeIcon(
                          icon: active?.icon ?? HugeIcons.strokeRoundedStore03,
                          color: accent,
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
                            active != null
                                ? active.nameKey.tr()
                                : 'business_type.not_selected_title'.tr(),
                            style: TextStyle(
                              color: titleColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                              height: 1.25,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            active != null
                                ? active.descKey.tr()
                                : 'business_type.not_selected_desc'.tr(),
                            style: TextStyle(
                              color: descColor,
                              fontSize: 11.5,
                              height: 1.3,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: dividerColor),
                const SizedBox(height: 10),
                // Bottom Row: Responsive Wrap of Category + Action Button (no auto mode badge)
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (active != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: brandGreen.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            'business_type.categories.${active.categoryGroup}'.tr(),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: brandGreen,
                            ),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: amberAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            'business_type.not_selected_badge'.tr(),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: amberAccent,
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: accent.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              active != null
                                  ? 'business_type.change_type'.tr()
                                  : 'business_type.choose_type'.tr(),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 4),
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedArrowRight01,
                              size: 11,
                              color: accent,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStateDropdown() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'business_profile.state_label'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Builder(
          builder: (btnCtx) => Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                FocusScope.of(context).unfocus();
                final picked = await showGlassDropdownMenu<String>(
                  context: context,
                  anchorContext: btnCtx,
                  items: _malaysianStates,
                  labelBuilder: (s) => s,
                  selectedValue: _selectedState != null &&
                          _malaysianStates.contains(_selectedState)
                      ? _selectedState
                      : null,
                  maxHeight: 260,
                  isDark: isDark,
                );
                if (picked != null && mounted) {
                  setState(() => _selectedState = picked);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.subCardBg(isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: Row(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedMapPin,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        (_selectedState != null &&
                                _malaysianStates.contains(_selectedState))
                            ? _selectedState!
                            : 'business_profile.state_select'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: (_selectedState != null &&
                                  _malaysianStates.contains(_selectedState))
                              ? NgamSurfaceTokens.textPrimary(isDark)
                              : NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowDown01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildServiceModesSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWalkInOnly = _enableWalkIn && !_enableBooking && !_enableOrder;
    final isWalkInBooking = _enableWalkIn && _enableBooking && !_enableOrder;
    final isOrderOnly = !_enableWalkIn && !_enableBooking && _enableOrder;
    final isAllActive = _enableWalkIn && _enableBooking && _enableOrder;

    return _buildCardContainer([
      Text(
        'business_profile.quick_preset_label'.tr(),
        style: TextStyle(
          color: NgamSurfaceTokens.textSecondary(isDark),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _buildPresetChip(
            label: 'business_profile.preset_walkin_only'.tr(),
            isSelected: isWalkInOnly,
            color: const Color(0xFF10B981),
            onTap: () => setState(() {
              _enableWalkIn = true;
              _enableBooking = false;
              _enableOrder = false;
            }),
          ),
          _buildPresetChip(
            label: 'business_profile.preset_walkin_booking'.tr(),
            isSelected: isWalkInBooking,
            color: const Color(0xFF42A5F5),
            onTap: () => setState(() {
              _enableWalkIn = true;
              _enableBooking = true;
              _enableOrder = false;
            }),
          ),
          _buildPresetChip(
            label: 'business_profile.preset_order_only'.tr(),
            isSelected: isOrderOnly,
            color: const Color(0xFFF59E0B),
            onTap: () => setState(() {
              _enableWalkIn = false;
              _enableBooking = false;
              _enableOrder = true;
            }),
          ),
          _buildPresetChip(
            label: 'business_profile.preset_all_modes'.tr(),
            isSelected: isAllActive,
            color: const Color(0xFFA78BFA),
            onTap: () => setState(() {
              _enableWalkIn = true;
              _enableBooking = true;
              _enableOrder = true;
            }),
          ),
        ],
      ),
      const SizedBox(height: 18),
      _buildServiceModeCard(
        title: 'business_profile.mode_walkin_title'.tr(),
        subtitle: 'business_profile.mode_walkin_desc'.tr(),
        icon: HugeIcons.strokeRoundedTicket01,
        accentColor: const Color(0xFF10B981),
        isEnabled: _enableWalkIn,
        onToggle: (val) {
          if (!val && !_enableBooking && !_enableOrder) {
            showGlassToast(context, 'business_profile.min_one_mode_toast'.tr(), isError: true);
            return;
          }
          setState(() => _enableWalkIn = val);
        },
      ),
      const SizedBox(height: 12),
      _buildServiceModeCard(
        title: 'business_profile.mode_booking_title'.tr(),
        subtitle: 'business_profile.mode_booking_desc'.tr(),
        icon: HugeIcons.strokeRoundedCalendar03,
        accentColor: const Color(0xFF42A5F5),
        isEnabled: _enableBooking,
        onToggle: (val) {
          if (!val && !_enableWalkIn && !_enableOrder) {
            showGlassToast(context, 'business_profile.min_one_mode_toast'.tr(), isError: true);
            return;
          }
          setState(() => _enableBooking = val);
        },
      ),
      const SizedBox(height: 12),
      _buildServiceModeCard(
        title: 'business_profile.mode_order_title'.tr(),
        subtitle: 'business_profile.mode_order_desc'.tr(),
        icon: HugeIcons.strokeRoundedShoppingCart02,
        accentColor: const Color(0xFFF59E0B),
        isEnabled: _enableOrder,
        onToggle: (val) {
          if (!val && !_enableWalkIn && !_enableBooking) {
            showGlassToast(context, 'business_profile.min_one_mode_toast'.tr(), isError: true);
            return;
          }
          setState(() => _enableOrder = val);
        },
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
        ),
        child: Row(
          children: [
            const HugeIcon(icon: HugeIcons.strokeRoundedShield01, color: Color(0xFF42A5F5), size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'business_profile.reserved_settings_note'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 11.5,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _buildPresetChip({
    required String label,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readableColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? readableColor.withValues(alpha: isDark ? 0.18 : 0.12)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? readableColor : NgamSurfaceTokens.border(isDark),
            width: isSelected ? 1.5 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: readableColor.withValues(alpha: isDark ? 0.20 : 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(
              icon: isSelected ? HugeIcons.strokeRoundedCheckmarkCircle02 : HugeIcons.strokeRoundedCircle,
              size: 15,
              color: isSelected ? readableColor : NgamSurfaceTokens.iconMuted(isDark),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? (isDark ? Colors.white : readableColor)
                    : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServiceModeCard({
    required String title,
    required String subtitle,
    required dynamic icon,
    required Color accentColor,
    required bool isEnabled,
    required ValueChanged<bool> onToggle,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readableAccent = NgamSurfaceTokens.readableAccent(accentColor, isDark);
    return GestureDetector(
      onTap: () => onToggle(!isEnabled),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isEnabled
              ? accentColor.withValues(alpha: isDark ? 0.12 : 0.08)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isEnabled
                ? readableAccent.withValues(alpha: 0.55)
                : NgamSurfaceTokens.border(isDark),
            width: isEnabled ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isEnabled
                    ? accentColor.withValues(alpha: isDark ? 0.22 : 0.15)
                    : NgamSurfaceTokens.subtleFill(isDark),
                borderRadius: BorderRadius.circular(12),
              ),
              child: HugeIcon(
                icon: icon,
                color: isEnabled ? readableAccent : NgamSurfaceTokens.iconMuted(isDark),
                size: 22,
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
                        title,
                        style: TextStyle(
                          color: isEnabled
                              ? NgamSurfaceTokens.textPrimary(isDark)
                              : NgamSurfaceTokens.textSecondary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: isEnabled
                              ? accentColor.withValues(alpha: isDark ? 0.25 : 0.15)
                              : NgamSurfaceTokens.subtleFill(isDark),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isEnabled
                              ? 'business_profile.mode_active_badge'.tr()
                              : 'business_profile.mode_reserved_badge'.tr(),
                          style: TextStyle(
                            color: isEnabled ? readableAccent : NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: isEnabled
                          ? NgamSurfaceTokens.textSecondary(isDark)
                          : NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            NgamSwitch(
              value: isEnabled,
              activeColor: accentColor,
              onChanged: onToggle,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHalalSwitch() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final halalGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _isHalal
            ? const Color(0xFF44CF6C).withValues(alpha: isDark ? 0.12 : 0.09)
            : NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isHalal
              ? halalGreen.withValues(alpha: 0.45)
              : NgamSurfaceTokens.border(isDark),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _isHalal
                  ? const Color(0xFF44CF6C).withValues(alpha: 0.2)
                  : NgamSurfaceTokens.subtleFill(isDark),
              shape: BoxShape.circle,
            ),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedCheckmarkBadge01,
              color: _isHalal ? halalGreen : NgamSurfaceTokens.iconMuted(isDark),
              size: 22,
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
                      'business_profile.halal_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    if (_isHalal)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF44CF6C),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'business_profile.halal_badge'.tr(),
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'business_profile.halal_desc'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          NgamSwitch(
            value: _isHalal,
            activeColor: const Color(0xFF44CF6C),
            onChanged: (val) => setState(() => _isHalal = val),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    required dynamic icon,
    String? hint,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          validator: validator,
          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 10, right: 6),
              child: HugeIcon(
                icon: icon,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 18,
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 34),
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF42A5F5)),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _autoDetectGps() async {
    setState(() => _detectingGps = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          showGlassToast(context, 'business_profile.gps_service_disabled'.tr(), isError: true);
        }
        if (!kIsWeb) {
          try {
            await Geolocator.openLocationSettings();
          } catch (_) {}
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted) {
            showGlassToast(context, 'business_profile.gps_permission_denied'.tr(), isError: true);
          }
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          showGlassToast(context, 'business_profile.gps_permission_permanent'.tr(), isError: true);
        }
        if (!kIsWeb) {
          try {
            await Geolocator.openAppSettings();
          } catch (_) {}
        }
        return;
      }

      // Check last known position first as quick fallback (not supported on Web)
      Position? lastKnown;
      if (!kIsWeb) {
        try {
          lastKnown = await Geolocator.getLastKnownPosition();
          if (lastKnown != null && mounted) {
            setState(() {
              _latitude = lastKnown!.latitude;
              _longitude = lastKnown.longitude;
            });
          }
        } catch (_) {}
      }

      Position? currentPos;
      try {
        currentPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (_) {
        try {
          // Fallback to low accuracy (uses Wi-Fi/network location on Web & indoors)
          currentPos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
        } catch (_) {
          currentPos = lastKnown;
        }
      }

      if (currentPos == null) {
        if (mounted) {
          showGlassToast(context, 'business_profile.gps_weak_toast'.tr(), isError: true);
        }
        return;
      }

      if (mounted) {
        setState(() {
          _latitude = currentPos!.latitude;
          _longitude = currentPos.longitude;
        });
      }

      if (_addressLineController.text.trim().isEmpty) {
        await _reverseGeocodeAndFill(
          currentPos.latitude,
          currentPos.longitude,
          overwriteExisting: false,
        );
      }

      if (_businessId != null) {
        await _service.updateBusinessProfile(_businessId!, {
          'latitude': _latitude,
          'longitude': _longitude,
          if (_addressLineController.text.trim().isNotEmpty)
            'address_line': _addressLineController.text.trim(),
          if (_postcodeController.text.trim().isNotEmpty)
            'postcode': _postcodeController.text.trim(),
          if (_cityController.text.trim().isNotEmpty)
            'business_city': _cityController.text.trim(),
          if (_selectedState != null && _selectedState!.isNotEmpty)
            'state': _selectedState,
        });
      }

      if (mounted) {
        showGlassToast(context, 'business_profile.gps_success_toast'.tr(args: [
          currentPos.latitude.toStringAsFixed(4),
          currentPos.longitude.toStringAsFixed(4),
        ]));
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'business_profile.gps_weak_toast'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _detectingGps = false);
    }
  }

  Widget _buildGoogleMapsImportBox() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.08 : 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF3B82F6).withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedLocation01,
                color: Color(0xFF3B82F6),
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'business_profile.gmaps_import_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _gmapsLinkController,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _importingGps ? null : _importFromGoogleMapsLink(),
                  decoration: InputDecoration(
                    hintText: 'business_profile.gmaps_import_hint'.tr(),
                    hintStyle: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: isDark ? Colors.black.withValues(alpha: 0.25) : NgamSurfaceTokens.cardBg(isDark),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 40,
                child: ElevatedButton(
                  onPressed: _importingGps ? null : _importFromGoogleMapsLink,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _importingGps
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'business_profile.gmaps_import_btn'.tr(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  LatLng? _extractLatLngFromText(String raw) {
    final decoded = Uri.decodeFull(raw);
    final patterns = [
      RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
      RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
      RegExp(r'[?&](?:q|ll|query|center)=(-?\d+\.\d+),(-?\d+\.\d+)'),
      RegExp(r'^\s*(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\s*$'),
    ];
    for (final rx in patterns) {
      final m = rx.firstMatch(decoded) ?? rx.firstMatch(raw);
      if (m != null) {
        final lat = double.tryParse(m.group(1) ?? '');
        final lng = double.tryParse(m.group(2) ?? '');
        if (lat != null && lng != null && lat.abs() <= 90 && lng.abs() <= 180) {
          return LatLng(lat, lng);
        }
      }
    }
    return null;
  }

  String? _matchMalaysianState(String rawState) {
    final lower = rawState.toLowerCase().trim();
    if (lower.isEmpty) return null;
    if (lower.contains('pulau pinang') || lower.contains('penang')) return 'Penang';
    if (lower.contains('kuala lumpur')) return 'Kuala Lumpur';
    if (lower.contains('malacca') || lower.contains('melaka')) return 'Melaka';
    if (lower.contains('negeri sembilan')) return 'Negeri Sembilan';
    for (final st in _malaysianStates) {
      if (lower.contains(st.toLowerCase())) return st;
    }
    return null;
  }

  Future<void> _importFromGoogleMapsLink() async {
    final rawInput = _gmapsLinkController.text.trim();
    if (rawInput.isEmpty) {
      showGlassToast(context, 'business_profile.gmaps_empty_error'.tr(), isError: true);
      return;
    }

    setState(() => _importingGps = true);
    try {
      String workingUrl = rawInput;
      LatLng? coords = _extractLatLngFromText(workingUrl);

      final isShortLink = workingUrl.contains('maps.app.goo.gl') ||
          workingUrl.contains('goo.gl/maps');

      if (coords == null && isShortLink) {
        if (kIsWeb) {
          if (mounted) {
            showGlassToast(
              context,
              'business_profile.gmaps_short_link_web_error'.tr(),
              isError: true,
            );
          }
          return;
        }
        try {
          var currentUri = Uri.parse(workingUrl);
          final client = http.Client();
          try {
            for (int hop = 0; hop < 5; hop++) {
              final req = http.Request('GET', currentUri)..followRedirects = false;
              final streamed = await client.send(req).timeout(const Duration(seconds: 6));
              final loc = streamed.headers['location'];
              if (loc == null || loc.isEmpty) break;
              currentUri = currentUri.resolve(loc);
              workingUrl = currentUri.toString();
              coords = _extractLatLngFromText(workingUrl);
              if (coords != null) break;
            }
          } finally {
            client.close();
          }
        } catch (_) {}
      }

      // Fallback: if URL contains /place/<Place+Name>/ try Nominatim search
      if (coords == null) {
        String? queryText;
        final placeMatch = RegExp(r'/maps/place/([^/@?]+)').firstMatch(workingUrl);
        if (placeMatch != null) {
          queryText = Uri.decodeComponent(placeMatch.group(1)!.replaceAll('+', ' ')).trim();
        } else if (!workingUrl.startsWith('http')) {
          queryText = workingUrl;
        }
        if (queryText != null && queryText.isNotEmpty) {
          final searchUri = Uri.parse(
            'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(queryText)}&format=json&addressdetails=1&limit=1&countrycodes=my',
          );
          final res = await http
              .get(
                searchUri,
                headers: kIsWeb ? null : const {'User-Agent': 'NgamBusiness/1.0 (contact@ngam.dev)'},
              )
              .timeout(const Duration(seconds: 5));
          if (res.statusCode == 200) {
            final list = json.decode(utf8.decode(res.bodyBytes)) as List;
            if (list.isNotEmpty) {
              final first = list.first as Map<String, dynamic>;
              final lat = double.tryParse(first['lat']?.toString() ?? '');
              final lng = double.tryParse(first['lon']?.toString() ?? '');
              if (lat != null && lng != null) {
                coords = LatLng(lat, lng);
              }
            }
          }
        }
      }

      if (coords == null) {
        if (mounted) {
          showGlassToast(context, 'business_profile.gmaps_not_found_error'.tr(), isError: true);
        }
        return;
      }

      setState(() {
        _latitude = coords!.latitude;
        _longitude = coords.longitude;
      });

      final addressFilled = await _reverseGeocodeAndFill(
        coords.latitude,
        coords.longitude,
        overwriteExisting: true,
      );

      if (_businessId != null) {
        await _service.updateBusinessProfile(_businessId!, {
          'latitude': _latitude,
          'longitude': _longitude,
          if (_addressLineController.text.trim().isNotEmpty)
            'address_line': _addressLineController.text.trim(),
          if (_postcodeController.text.trim().isNotEmpty)
            'postcode': _postcodeController.text.trim(),
          if (_cityController.text.trim().isNotEmpty)
            'business_city': _cityController.text.trim(),
          if (_selectedState != null && _selectedState!.isNotEmpty)
            'state': _selectedState,
        });
      }

      if (mounted) {
        _gmapsLinkController.clear();
        showGlassToast(
          context,
          addressFilled
              ? 'business_profile.gmaps_success_toast'.tr()
              : 'business_profile.gmaps_coords_only_toast'.tr(args: [
                  _latitude!.toStringAsFixed(4),
                  _longitude!.toStringAsFixed(4),
                ]),
        );
      }
    } finally {
      if (mounted) setState(() => _importingGps = false);
    }
  }

  Future<bool> _reverseGeocodeAndFill(
    double lat,
    double lng, {
    bool overwriteExisting = false,
  }) async {
    bool addressFilled = false;
    try {
      final revUri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&addressdetails=1',
      );
      final revRes = await http
          .get(
            revUri,
            headers: kIsWeb ? null : const {'User-Agent': 'NgamBusiness/1.0 (contact@ngam.dev)'},
          )
          .timeout(const Duration(seconds: 5));

      if (revRes.statusCode == 200 && mounted) {
        final data = json.decode(utf8.decode(revRes.bodyBytes)) as Map<String, dynamic>;
        final addr = data['address'] as Map<String, dynamic>? ?? {};
        final houseNo = addr['house_number']?.toString() ?? '';
        final road = addr['road']?.toString() ?? '';
        final suburb = addr['suburb']?.toString() ?? addr['neighbourhood']?.toString() ?? '';
        final postcode = addr['postcode']?.toString() ?? '';
        final city = (addr['city'] ?? addr['town'] ?? addr['county'] ?? '').toString();
        final stateRaw = (addr['state'] ?? '').toString();
        final country = (addr['country'] ?? '').toString();

        final streetParts = [
          if (houseNo.isNotEmpty) houseNo,
          if (road.isNotEmpty) road,
          if (suburb.isNotEmpty && suburb != road) suburb,
        ];
        final candidateStreet = streetParts.isNotEmpty
            ? streetParts.join(', ')
            : ((data['display_name']?.toString() ?? '').isNotEmpty
                ? data['display_name'].toString().split(',').take(2).join(',').trim()
                : '');

        setState(() {
          if (candidateStreet.isNotEmpty &&
              (overwriteExisting || _addressLineController.text.trim().isEmpty)) {
            _addressLineController.text = candidateStreet;
            addressFilled = true;
          }
          if (postcode.isNotEmpty &&
              (overwriteExisting || _postcodeController.text.trim().isEmpty)) {
            _postcodeController.text = postcode;
          }
          if (city.isNotEmpty &&
              (overwriteExisting || _cityController.text.trim().isEmpty)) {
            _cityController.text = city;
          }
          final matchedState = _matchMalaysianState(stateRaw);
          if (matchedState != null &&
              (overwriteExisting || (_selectedState ?? '').isEmpty)) {
            _selectedState = matchedState;
          }
          if (country.isNotEmpty &&
              (overwriteExisting || _countryController.text.trim().isEmpty)) {
            _countryController.text = country;
          }
        });
      }
    } catch (_) {}
    return addressFilled;
  }

  Widget _buildMapSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool hasLocation = _latitude != null && _longitude != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'business_profile.gps_coordinates_label'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              final LatLng? initial = hasLocation ? LatLng(_latitude!, _longitude!) : null;
              final LatLng? selectedLoc = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => MapPickerScreen(initialLocation: initial),
                ),
              );
              if (selectedLoc != null) {
                setState(() {
                  _latitude = selectedLoc.latitude;
                  _longitude = selectedLoc.longitude;
                });
                if (_addressLineController.text.trim().isEmpty) {
                  await _reverseGeocodeAndFill(
                    selectedLoc.latitude,
                    selectedLoc.longitude,
                    overwriteExisting: false,
                  );
                }
                if (_businessId != null) {
                  await _service.updateBusinessProfile(_businessId!, {
                    'latitude': _latitude,
                    'longitude': _longitude,
                    if (_addressLineController.text.trim().isNotEmpty)
                      'address_line': _addressLineController.text.trim(),
                    if (_postcodeController.text.trim().isNotEmpty)
                      'postcode': _postcodeController.text.trim(),
                    if (_cityController.text.trim().isNotEmpty)
                      'business_city': _cityController.text.trim(),
                    if (_selectedState != null && _selectedState!.isNotEmpty)
                      'state': _selectedState,
                  });
                }
                if (mounted) {
                  showGlassToast(context, 'business_profile.location_pinned_toast'.tr());
                }
              }
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: hasLocation ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: hasLocation
                          ? const Color(0xFF42A5F5).withValues(alpha: 0.2)
                          : NgamSurfaceTokens.subtleFill(isDark),
                      shape: BoxShape.circle,
                    ),
                    child: HugeIcon(
                      icon: HugeIcons.strokeRoundedLocation01,
                      color: hasLocation ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasLocation
                              ? 'business_profile.location_pinned'.tr()
                              : 'business_profile.pin_location'.tr(),
                          style: TextStyle(
                            color: hasLocation
                                ? NgamSurfaceTokens.textPrimary(isDark)
                                : NgamSurfaceTokens.textSecondary(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hasLocation
                              ? 'Lat: ${_latitude!.toStringAsFixed(5)}, Lng: ${_longitude!.toStringAsFixed(5)}'
                              : 'business_profile.pin_location_hint'.tr(),
                          style: TextStyle(
                            color: hasLocation ? const Color(0xFF42A5F5) : NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedArrowRight01,
                    color: hasLocation ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF42A5F5),
              side: BorderSide(color: const Color(0xFF42A5F5).withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _detectingGps ? null : _autoDetectGps,
            icon: _detectingGps
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF42A5F5)))
                : const HugeIcon(icon: HugeIcons.strokeRoundedNavigation03, color: Color(0xFF42A5F5), size: 18),
            label: Text(
              _detectingGps ? 'business_profile.detecting_gps'.tr() : 'business_profile.auto_gps_btn'.tr(),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}
