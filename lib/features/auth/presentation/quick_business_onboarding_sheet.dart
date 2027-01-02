import 'dart:async';
import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/pwa_theme_bridge.dart';
import '../../../widgets/glass_popover_menu.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/map_picker_screen.dart';
import '../data/auth_service.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_type_catalog.dart';

/// Mandatory 4-Step Full-Screen Onboarding Wizard (`/onboarding`) inspired by
/// Touch 'n Go eWallet / GrabMerchant.
///
/// - Step 1: Business Name & Store Link (`ngam.dev/<handle>`)
/// - Step 2: Main Category (Full-Page 2-col 3D Clay Grid + Search)
/// - Step 3: Specific Business Type / Sub-Category (Full-Page List)
/// - Step 4: Contact Phone & Basic Location (+ Optional Map Pin)
///
/// Uses pure Graphite Neutral (`NgamSurfaceTokens`, 0% border, zero blur).
class QuickBusinessOnboardingSheet extends StatefulWidget {
  final Map<String, dynamic>? profile;

  const QuickBusinessOnboardingSheet({
    super.key,
    this.profile,
  });

  static bool needsQuickSetup(Map<String, dynamic>? profile) {
    if (profile == null) return true;
    final role = profile['_user_role']?.toString();
    if (role != null && role.isNotEmpty && role != 'owner') return false;

    final name = (profile['business_name'] ?? '').toString().trim();
    final bType = (profile['business_type'] ?? '').toString().trim();
    final isPlaceholderName = name.isEmpty || name.toLowerCase() == 'my business';
    return isPlaceholderName || bType.isEmpty;
  }

  @override
  State<QuickBusinessOnboardingSheet> createState() =>
      _QuickBusinessOnboardingSheetState();
}

class _QuickBusinessOnboardingSheetState
    extends State<QuickBusinessOnboardingSheet> {
  static const int _totalSteps = 4;
  static const Color _brandBlue = Color(0xFF2196F3);
  static const Color _brandGreen = Color(0xFF10B981);

  /// In-memory draft cache keyed by userId so instant rebuilds (e.g. Android system back
  /// on Flutter Web GoRouter) never lose a single typed character or selected option.
  static final Map<String, Map<String, dynamic>> _memoryDrafts = {};

  static const List<String> _countryCodes = [
    '+60',
    '+65',
    '+62',
    '+66',
  ];

  static const List<String> _malaysianStates = [
    'Johor',
    'Kedah',
    'Kelantan',
    'Melaka',
    'Negeri Sembilan',
    'Pahang',
    'Pulau Pinang',
    'Perak',
    'Perlis',
    'Sabah',
    'Sarawak',
    'Selangor',
    'Terengganu',
    'W.P. Kuala Lumpur',
    'W.P. Labuan',
    'W.P. Putrajaya',
  ];

  static const Map<String, List<String>> _citiesByState = {
    'Johor': [
      'Ayer Hitam', 'Batu Pahat', 'Bukit Gambir', 'Chaah', 'Desaru',
      'Endau', 'Gelang Patah', 'Iskandar Puteri', 'Johor Bahru', 'Kluang',
      'Kota Tinggi', 'Kulai', 'Labis', 'Masai', 'Mersing', 'Muar',
      'Pagoh', 'Parit Raja', 'Pasir Gudang', 'Pekan Nanas', 'Pengerang',
      'Pontian', 'Renggam', 'Segamat', 'Senai', 'Simpang Renggam',
      'Skudai', 'Tangkak', 'Ulu Tiram', 'Yong Peng',
    ],
    'Kedah': [
      'Alor Setar', 'Baling', 'Bandar Baharu', 'Bedong', 'Changlun',
      'Gurun', 'Jeniang', 'Jitra', 'Kepala Batas', 'Kuala Kedah',
      'Kuala Ketil', 'Kuala Nerang', 'Kubang Pasu', 'Kulim', 'Kuah',
      'Langkawi', 'Lunas', 'Merbok', 'Padang Serai', 'Pendang',
      'Pokok Sena', 'Serdang', 'Sik', 'Sungai Petani', 'Yan',
    ],
    'Kelantan': [
      'Bachok', 'Dabong', 'Gua Musang', 'Jeli', 'Ketereh', 'Kok Lanas',
      'Kota Bharu', 'Kuala Balah', 'Kuala Krai', 'Machang', 'Melor',
      'Pasir Mas', 'Pasir Puteh', 'Pengkalan Chepa', 'Rantau Panjang',
      'Selising', 'Tanah Merah', 'Tumpat', 'Wakaf Bharu',
    ],
    'Melaka': [
      'Alor Gajah', 'Asahan', 'Ayer Keroh', 'Batu Berendam', 'Bemban',
      'Bukit Baru', 'Bukit Katil', 'Cheng', 'Durian Tunggal', 'Jasin',
      'Klebang', 'Kuala Sungai Baru', 'Lubok China', 'Masjid Tanah',
      'Melaka Tengah', 'Merlimau', 'Selandar', 'Sungai Rambai',
      'Sungai Udang', 'Tanjong Kling', 'Umbai',
    ],
    'Negeri Sembilan': [
      'Bahau', 'Bandar Enstek', 'Bandar Sri Sendayan', 'Batu Kikir',
      'Gemas', 'Gemencheh', 'Jelebu', 'Jempol', 'Johol', 'Juasseh',
      'Kota', 'Kuala Klawang', 'Kuala Pilah', 'Labu', 'Lenggeng',
      'Linggi', 'Lukut', 'Mantin', 'Nilai', 'Pedas', 'Port Dickson',
      'Rantau', 'Rembau', 'Rompin', 'Senawang', 'Seremban', 'Seremban 2',
      'Simpang Pertang', 'Tampin',
    ],
    'Pahang': [
      'Bandar Bera', 'Bandar Jengka', 'Bandar Muadzam Shah', 'Bandar Tun Razak',
      'Bentong', 'Brinchang', 'Bukit Fraser', 'Bukit Goh', 'Cameron Highlands',
      'Chenor', 'Chini', 'Dong', 'Gambang', 'Genting Highlands', 'Jerantut',
      'Karak', 'Kuala Krau', 'Kuala Lipis', 'Kuala Rompin', 'Kuantan',
      'Lanchang', 'Maran', 'Mentakab', 'Pekan', 'Raub', 'Ringlet',
      'Sungai Lembing', 'Tanah Rata', 'Temerloh', 'Triang',
    ],
    'Pulau Pinang': [
      'Air Itam', 'Balik Pulau', 'Batu Ferringhi', 'Batu Kawan', 'Batu Maung',
      'Bayan Baru', 'Bayan Lepas', 'Bukit Mertajam', 'Butterworth', 'Gelugor',
      'George Town', 'Jawi', 'Jelutong', 'Kepala Batas', 'Kubang Semang',
      'Nibong Tebal', 'Penaga', 'Perai', 'Permatang Pauh', 'Seberang Jaya',
      'Simpang Ampat', 'Sungai Ara', 'Sungai Bakap', 'Sungai Dua', 'Sungai Jawi',
      'Tanjong Bungah', 'Tanjong Tokong', 'Tasek Gelugor', 'Teluk Kumbar',
    ],
    'Perak': [
      'Ayer Tawar', 'Bagan Datuk', 'Bagan Serai', 'Batu Gajah', 'Batu Kurau',
      'Behrang', 'Beruas', 'Bidor', 'Bota', 'Changkat Jering', 'Chemor',
      'Chenderiang', 'Gerik', 'Gopeng', 'Hutan Melintang', 'Intan', 'Ipoh',
      'Kampar', 'Kampung Gajah', 'Kamunting', 'Kuala Kangsar', 'Kuala Kurau',
      'Kuala Sepetang', 'Lahat', 'Langkap', 'Lenggong', 'Lumut', 'Malim Nawar',
      'Manong', 'Matang', 'Menglembu', 'Padang Rengas', 'Pangkor', 'Pantai Remis',
      'Parit', 'Parit Buntar', 'Pengkalan Hulu', 'Pusing', 'Selama',
      'Seri Iskandar', 'Seri Manjung', 'Simpang', 'Simpang Pulai', 'Sitiawan',
      'Slim River', 'Sungai Siput', 'Sungkai', 'Taiping', 'Tambun',
      'Tanjong Piandang', 'Tanjong Rambutan', 'Tanjong Tualang', 'Tanjung Malim',
      'Tapah', 'Teluk Intan', 'Tronoh', 'Ulu Kinta',
    ],
    'Perlis': [
      'Arau', 'Beseri', 'Chuping', 'Kaki Bukit', 'Kangar', 'Kuala Perlis',
      'Mata Ayer', 'Padang Besar', 'Pauh', 'Sanglang', 'Simpang Empat', 'Wang Kelian',
    ],
    'Sabah': [
      'Beaufort', 'Beluran', 'Bongawan', 'Inanam', 'Kalabakan', 'Keningau',
      'Kinabatangan', 'Kota Belud', 'Kota Kinabalu', 'Kota Marudu', 'Kuala Penyu',
      'Kudat', 'Kunak', 'Lahad Datu', 'Likas', 'Membakut', 'Menggatal', 'Nabawan',
      'Papar', 'Penampang', 'Pitas', 'Putatan', 'Ranau', 'Sandakan', 'Semporna',
      'Sepanggar', 'Sipitang', 'Tambunan', 'Tamparuli', 'Tawau', 'Telupid',
      'Tenom', 'Tongod', 'Tuaran', 'Weston',
    ],
    'Sarawak': [
      'Asajaya', 'Balingian', 'Baram', 'Bau', 'Bekenu', 'Belaga', 'Belawai',
      'Betong', 'Bintangor', 'Bintulu', 'Dalat', 'Daro', 'Debak', 'Engkilili',
      'Julau', 'Kabong', 'Kanowit', 'Kapit', 'Kota Samarahan', 'Kuching',
      'Lawas', 'Limbang', 'Lingga', 'Long Lama', 'Lubok Antu', 'Lundu',
      'Marudi', 'Matu', 'Miri', 'Mukah', 'Niah', 'Pakan', 'Pusa', 'Saratok',
      'Sarikei', 'Sebauh', 'Sebuyau', 'Serian', 'Sibu', 'Siburan', 'Simunjan',
      'Song', 'Spaoh', 'Sri Aman', 'Tatau', 'Tebedu',
    ],
    'Selangor': [
      'Ampang', 'Balakong', 'Bangi', 'Banting', 'Batang Berjuntai', 'Batang Kali',
      'Batu Arang', 'Batu Caves', 'Beranang', 'Bestari Jaya', 'Bukit Beruntung',
      'Cheras', 'Cyberjaya', 'Damansara', 'Dengkil', 'Gombak', 'Hulu Langat',
      'Jenjarom', 'Kajang', 'Kapar', 'Kelana Jaya', 'Kerling', 'Klang',
      'Kuala Kubu Bharu', 'Kuala Selangor', 'Kuang', 'Meru', 'Petaling Jaya',
      'Port Klang', 'Puchong', 'Puncak Alam', 'Rawang', 'Sabak Bernam',
      'Salak Tinggi', 'Sekinchan', 'Selayang', 'Semenyih', 'Sepang', 'Serendah',
      'Seri Kembangan', 'Setia Alam', 'Shah Alam', 'Subang', 'Subang Jaya',
      'Sungai Besar', 'Sungai Buloh', 'Sungai Pelek', 'Tanjong Karang',
      'Tanjong Sepat', 'Telok Panglima Garang', 'USJ',
    ],
    'Terengganu': [
      'Ajil', 'Al-Muktafi Billah Shah', 'Besut', 'Bukit Besi', 'Bukit Payong',
      'Ceneh', 'Chukai', 'Dungun', 'Hulu Terengganu', 'Jerteh', 'Kampung Raja',
      'Kemaman', 'Kemasek', 'Kerteh', 'Kijal', 'Kuala Berang', 'Kuala Besut',
      'Kuala Nerus', 'Kuala Terengganu', 'Marang', 'Paka', 'Permaisuri', 'Setiu',
    ],
    'W.P. Kuala Lumpur': [
      'Ampang Hilir', 'Bangsar', 'Batu', 'Brickfields', 'Bukit Bintang',
      'Bukit Jalil', 'Cheras', 'Damansara Heights', 'Desa ParkCity', 'Desa Petaling',
      'Jinjang', 'Kampung Baru', 'Kepong', 'Keramat', 'KLCC', 'Kuala Lumpur',
      'Kuchai Lama', 'Lembah Pantai', 'Mont Kiara', 'Old Klang Road', 'OUG',
      'Pandan Indah', 'Pudu', 'Salak Selatan', 'Segambut', 'Sentul', 'Seputeh',
      'Setapak', 'Setiawangsa', 'Sri Hartamas', 'Sri Petaling', 'Sungai Besi',
      'Taman Desa', 'Taman Melawati', 'Taman Tun Dr Ismail', 'Titiwangsa', 'Wangsa Maju',
    ],
    'W.P. Labuan': [
      'Bandar Labuan', 'Batu Arang', 'Bebuloh', 'Bukit Kalam', 'Kiamsam',
      'Layang-Layangan', 'Patau-Patau', 'Rancha-Rancha', 'Sungai Keling', 'Victoria',
    ],
    'W.P. Putrajaya': [
      'Presint 1', 'Presint 2', 'Presint 3', 'Presint 4', 'Presint 5',
      'Presint 6', 'Presint 7', 'Presint 8', 'Presint 9', 'Presint 10',
      'Presint 11', 'Presint 12', 'Presint 13', 'Presint 14', 'Presint 15',
      'Presint 16', 'Presint 17', 'Presint 18', 'Presint 19', 'Presint 20',
      'Putrajaya',
    ],
  };

  late final PageController _pageController;
  final FocusNode _handleFocusNode = FocusNode();
  late final TextEditingController _nameController;
  late final TextEditingController _handleController;
  final TextEditingController _searchController = TextEditingController();
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _address2Controller;
  late final TextEditingController _postcodeController;

  int _currentStep = 0; // 0..3
  Timer? _handleDebounce;
  bool _isCheckingHandle = false;
  bool? _isHandleAvailable;
  String? _checkedHandle;
  bool _isEditingHandle = false;
  bool _hasCustomHandle = false;
  bool _isDark = true;
  String _countryCode = '+60';
  String? _selectedCategory;
  String? _selectedTypeId;
  String? _selectedState;
  String? _selectedCity;
  double? _latitude;
  double? _longitude;
  bool _isSaving = false;
  bool _isSigningOut = false;

  static const Color _errorRed = Color(0xFFEF4444);
  String? _nameError;
  String? _handleError;
  String? _categoryError;
  String? _typeError;
  String? _phoneError;
  String? _address1Error;
  String? _postcodeError;
  String? _stateError;
  String? _cityError;

  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1E1E1E);
  Color get _textSecondary => _isDark ? Colors.white70 : const Color(0xFF4B5563);
  Color get _textMuted => _isDark ? Colors.white54 : const Color(0xFF6B7280);
  Color get _textHint => _isDark ? Colors.white30 : const Color(0xFF9CA3AF);

  OutlineInputBorder _fieldBorder(bool hasError) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: hasError
            ? const BorderSide(color: _errorRed, width: 1.2)
            : BorderSide.none,
      );

  Widget _buildFieldError(String? error) {
    if (error == null || error.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(
        error,
        style: const TextStyle(
          color: _errorRed,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
      ),
    );
  }

  String get _draftKey {
    final uid = AuthService().currentUser?.id?.toString() ?? 'guest';
    return 'ngam_onboarding_draft_$uid';
  }

  void _saveDraft() {
    final data = <String, dynamic>{
      'step': _currentStep,
      'name': _nameController.text,
      'handle': _handleController.text,
      'hasCustomHandle': _hasCustomHandle && _handleController.text.trim().isNotEmpty,
      'countryCode': _countryCode,
      'phone': _phoneController.text,
      'address1': _addressController.text,
      'address2': _address2Controller.text,
      'postcode': _postcodeController.text,
      'category': _selectedCategory,
      'typeId': _selectedTypeId,
      'state': _selectedState,
      'city': _selectedCity,
      'lat': _latitude,
      'lng': _longitude,
    };
    _memoryDrafts[_draftKey] = data;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(_draftKey, jsonEncode(data));
    }).catchError((_) {});
  }

  Future<void> _clearDraft() async {
    _memoryDrafts.remove(_draftKey);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftKey);
    } catch (_) {}
  }

  void _applyDraftMap(Map<String, dynamic> d) {
    final name = (d['name'] ?? '').toString();
    final handle = (d['handle'] ?? '').toString();
    if (name.isNotEmpty) _nameController.text = name;
    if (handle.isNotEmpty) _handleController.text = handle;
    _hasCustomHandle = d['hasCustomHandle'] == true && handle.trim().isNotEmpty;
    final cc = (d['countryCode'] ?? '').toString();
    if (_countryCodes.contains(cc)) _countryCode = cc;
    final phone = (d['phone'] ?? '').toString();
    if (phone.isNotEmpty) _phoneController.text = phone;
    final a1 = (d['address1'] ?? '').toString();
    if (a1.isNotEmpty) _addressController.text = a1;
    final a2 = (d['address2'] ?? '').toString();
    if (a2.isNotEmpty) _address2Controller.text = a2;
    final pc = (d['postcode'] ?? '').toString();
    if (pc.isNotEmpty) _postcodeController.text = pc;
    final cat = d['category']?.toString();
    if (cat != null && cat.isNotEmpty) _selectedCategory = cat;
    final tid = d['typeId']?.toString();
    if (tid != null && tid.isNotEmpty) _selectedTypeId = tid;
    final st = d['state']?.toString();
    if (st != null && _malaysianStates.contains(st)) {
      _selectedState = st;
      final ct = d['city']?.toString();
      if (ct != null && (_citiesByState[st]?.contains(ct) ?? false)) {
        _selectedCity = ct;
      }
    }
    if (d['lat'] is num) _latitude = (d['lat'] as num).toDouble();
    if (d['lng'] is num) _longitude = (d['lng'] as num).toDouble();
    final step = d['step'];
    if (step is int && step >= 0 && step < _totalSteps) {
      _currentStep = step;
    }
  }

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    final initialName = (p?['business_name'] ?? '').toString().trim();
    final cleanInitName =
        initialName.toLowerCase() == 'my business' ? '' : initialName;
    _nameController = TextEditingController(text: cleanInitName);

    final rawHandle =
        (p?['business_handle'] ?? '').toString().trim().replaceAll('@', '');
    final cleanInitHandle = rawHandle.toLowerCase() == 'mybusiness'
        ? ''
        : rawHandle.toLowerCase();
    _handleController = TextEditingController(text: cleanInitHandle);
    _hasCustomHandle = cleanInitHandle.isNotEmpty;

    String initPhone = (p?['business_phone'] ?? '').toString().trim();
    for (final code in _countryCodes) {
      if (initPhone.startsWith(code)) {
        _countryCode = code;
        initPhone = initPhone.substring(code.length).trim();
        break;
      }
    }
    _phoneController = TextEditingController(text: initPhone);
    _addressController =
        TextEditingController(text: (p?['address_line'] ?? '').toString());
    _address2Controller = TextEditingController();
    _postcodeController =
        TextEditingController(text: (p?['postcode'] ?? '').toString());
    final initCity = (p?['business_city'] ?? '').toString().trim();

    final st = (p?['state'] ?? '').toString().trim();
    if (_malaysianStates.contains(st)) {
      _selectedState = st;
      final stateCities = _citiesByState[st] ?? const [];
      if (initCity.isNotEmpty && stateCities.contains(initCity)) {
        _selectedCity = initCity;
      }
    }
    _latitude = (p?['latitude'] as num?)?.toDouble();
    _longitude = (p?['longitude'] as num?)?.toDouble();

    final existingType = (p?['business_type'] ?? '').toString().trim();
    if (existingType.isNotEmpty) {
      final found = BusinessTypeCatalog.findById(existingType);
      if (found != null) {
        _selectedCategory = found.categoryGroup;
        _selectedTypeId = found.id;
      }
    }

    // Restore synchronous in-memory draft immediately (covers Android back/GoRouter remount)
    final memDraft = _memoryDrafts[_draftKey];
    if (memDraft != null) {
      _applyDraftMap(memDraft);
    }
    _pageController = PageController(initialPage: _currentStep);

    // Also restore persisted draft from SharedPreferences (covers page reload)
    if (memDraft == null) {
      SharedPreferences.getInstance().then((prefs) {
        final raw = prefs.getString(_draftKey);
        if (raw == null || raw.isEmpty || !mounted) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            setState(() => _applyDraftMap(decoded));
            if (_pageController.hasClients && _currentStep > 0) {
              _pageController.jumpToPage(_currentStep);
            }
            if (_handleController.text.trim().isNotEmpty) {
              _scheduleHandleAvailabilityCheck();
            }
          }
        } catch (_) {}
      }).catchError((_) {});
    }

    _nameController.addListener(_onNameChanged);
    _phoneController.addListener(_saveDraft);
    _addressController.addListener(_saveDraft);
    _address2Controller.addListener(_saveDraft);
    _postcodeController.addListener(_saveDraft);
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });

    if (_handleController.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleHandleAvailabilityCheck();
      });
    }

    // Self-healing guard: if this merchant already has a completed business
    // (e.g. landed on /onboarding from a stale URL or transient fetch blip),
    // immediately return them to /home.
    _verifyNotAlreadyOnboarded();
  }

  Future<void> _verifyNotAlreadyOnboarded() async {
    if (widget.profile != null &&
        !QuickBusinessOnboardingSheet.needsQuickSetup(widget.profile)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/home');
      });
      return;
    }

    final cached = BusinessService.cachedProfile;
    if (cached != null && !QuickBusinessOnboardingSheet.needsQuickSetup(cached)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/home');
      });
      return;
    }

    try {
      final fresh = await BusinessService().getBusinessProfile(
        autoCreate: false,
        forceRefresh: true,
      );
      if (mounted &&
          fresh != null &&
          !QuickBusinessOnboardingSheet.needsQuickSetup(fresh)) {
        await _clearDraft();
        if (mounted) context.go('/home');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    applyAppThemeOverlay(true);
    _handleDebounce?.cancel();
    _handleFocusNode.dispose();
    _pageController.dispose();
    _nameController.removeListener(_onNameChanged);
    _phoneController.removeListener(_saveDraft);
    _addressController.removeListener(_saveDraft);
    _address2Controller.removeListener(_saveDraft);
    _postcodeController.removeListener(_saveDraft);
    _nameController.dispose();
    _handleController.dispose();
    _searchController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _address2Controller.dispose();
    _postcodeController.dispose();
    super.dispose();
  }

  void _onNameChanged() {
    final rawName = _nameController.text.trim();
    if (rawName.isNotEmpty) _nameError = null;
    if (!_hasCustomHandle || _handleController.text.trim().isEmpty) {
      _hasCustomHandle = false;
      final generated = rawName.isEmpty
          ? ''
          : BusinessService.generateHandleFromName(rawName);
      if (_handleController.text != generated) {
        _handleController.text = generated;
        _handleController.selection = TextSelection.collapsed(
          offset: generated.length,
        );
        _handleError = null;
        _scheduleHandleAvailabilityCheck();
      }
    }
    _saveDraft();
    if (mounted) setState(() {});
  }

  void _goToStep(int step) {
    FocusScope.of(context).unfocus();
    final target = step.clamp(0, _totalSteps - 1);
    setState(() {
      _currentStep = target;
      _isEditingHandle = false;
    });
    _saveDraft();
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  static const Set<String> _reservedHandles = {
    'admin',
    'administrator',
    'support',
    'help',
    'helpdesk',
    'official',
    'verified',
    'staff',
    'moderator',
    'system',
    'root',
    'security',
    'billing',
    'api',
    'staging',
    'ngam',
    'ngamdev',
    'ngamapp',
    'ngambusiness',
    'ngamadmin',
    'ngamteams',
    'ngammaps',
    'ngampay',
    'ngamstay',
    'ngamfood',
    'business',
  };

  bool _isHandleLengthValid(String h) => h.length >= 6 && h.length <= 30;
  bool _isHandleCharsValid(String h) =>
      h.isNotEmpty && RegExp(r'^[a-z0-9._]+$').hasMatch(h);
  bool _isHandleDotsValid(String h) =>
      h.isNotEmpty &&
      !h.startsWith('.') &&
      !h.endsWith('.') &&
      !h.contains('..');

  void _scheduleHandleAvailabilityCheck() {
    _handleDebounce?.cancel();
    final handle = _handleController.text
        .trim()
        .toLowerCase()
        .replaceAll('@', '');

    if (handle.isEmpty ||
        !_isHandleLengthValid(handle) ||
        !_isHandleCharsValid(handle) ||
        !_isHandleDotsValid(handle) ||
        _reservedHandles.contains(handle)) {
      if (mounted) {
        setState(() {
          _isCheckingHandle = false;
          _isHandleAvailable = null;
          _checkedHandle = null;
        });
      }
      return;
    }

    setState(() {
      _isCheckingHandle = true;
      _isHandleAvailable = null;
      _checkedHandle = handle;
    });

    _handleDebounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        final existingBizId = widget.profile?['id']?.toString();
        final available = await BusinessService().isHandleAvailable(
          handle,
          excludeBusinessId: existingBizId,
        );
        if (!mounted) return;
        final current = _handleController.text
            .trim()
            .toLowerCase()
            .replaceAll('@', '');
        if (current != handle) return;
        setState(() {
          _isCheckingHandle = false;
          _isHandleAvailable = available;
          _checkedHandle = handle;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _isCheckingHandle = false;
          _isHandleAvailable = null;
        });
      }
    });
  }

  Future<void> _handleNext() async {
    FocusScope.of(context).unfocus();
    if (_currentStep == 0) {
      final name = _nameController.text.trim();
      final handle = _handleController.text
          .trim()
          .toLowerCase()
          .replaceAll('@', '');

      String? nameErr;
      String? handleErr;
      if (name.isEmpty) {
        nameErr = 'quick_setup.error_name'.tr();
      }
      if (!_isHandleLengthValid(handle) ||
          !_isHandleCharsValid(handle) ||
          !_isHandleDotsValid(handle)) {
        handleErr = 'quick_setup.error_handle'.tr();
      } else if (_reservedHandles.contains(handle)) {
        handleErr = 'quick_setup.handle_reserved_error'.tr();
      }

      if (nameErr != null || handleErr != null) {
        setState(() {
          _nameError = nameErr;
          _handleError = handleErr;
        });
        return;
      }

      setState(() {
        _nameError = null;
        _handleError = null;
        _isSaving = true;
      });
      try {
        final existingBizId = widget.profile?['id']?.toString();
        final available = await BusinessService().isHandleAvailable(
          handle,
          excludeBusinessId: existingBizId,
        );
        if (!mounted) return;
        if (!available) {
          setState(() {
            _handleError = 'quick_setup.handle_taken_error'.tr();
          });
          return;
        }
        _goToStep(1);
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
      return;
    }

    if (_currentStep == 1) {
      if (_selectedCategory == null || _selectedCategory!.isEmpty) {
        setState(() => _categoryError = 'quick_setup.error_type'.tr());
        return;
      }
      setState(() => _categoryError = null);
      _goToStep(2);
      return;
    }

    if (_currentStep == 2) {
      if (_selectedTypeId == null || _selectedTypeId!.isEmpty) {
        setState(() => _typeError = 'quick_setup.error_type'.tr());
        return;
      }
      setState(() => _typeError = null);
      _goToStep(3);
      return;
    }

    _saveSetup();
  }

  Future<void> _pickMapPin() async {
    final initial = (_latitude != null && _longitude != null)
        ? LatLng(_latitude!, _longitude!)
        : null;
    final selected = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(initialLocation: initial),
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        _latitude = selected.latitude;
        _longitude = selected.longitude;
      });
    }
  }

  Future<void> _saveSetup() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    final rawHandle = _handleController.text
        .trim()
        .toLowerCase()
        .replaceAll('@', '');
    final rawPhoneDigits =
        _phoneController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final normalizedDigits = rawPhoneDigits.startsWith('0')
        ? rawPhoneDigits.substring(1)
        : rawPhoneDigits;
    final phone =
        normalizedDigits.isEmpty ? '' : '$_countryCode$normalizedDigits';
    final address1 = _addressController.text.trim();
    final address2 = _address2Controller.text.trim();
    final address = address2.isNotEmpty
        ? (address1.isNotEmpty ? '$address1, $address2' : address2)
        : address1;
    final postcode = _postcodeController.text.trim();
    final city = (_selectedCity ?? '').trim();

    if (name.isEmpty ||
        !_isHandleLengthValid(rawHandle) ||
        !_isHandleCharsValid(rawHandle) ||
        !_isHandleDotsValid(rawHandle) ||
        _reservedHandles.contains(rawHandle)) {
      setState(() {
        _nameError = name.isEmpty ? 'quick_setup.error_name'.tr() : null;
        if (!_isHandleLengthValid(rawHandle) ||
            !_isHandleCharsValid(rawHandle) ||
            !_isHandleDotsValid(rawHandle)) {
          _handleError = 'quick_setup.error_handle'.tr();
        } else if (_reservedHandles.contains(rawHandle)) {
          _handleError = 'quick_setup.handle_reserved_error'.tr();
        } else {
          _handleError = null;
        }
      });
      _goToStep(0);
      return;
    }
    if (_selectedCategory == null || _selectedCategory!.isEmpty) {
      setState(() => _categoryError = 'quick_setup.error_type'.tr());
      _goToStep(1);
      return;
    }
    if (_selectedTypeId == null || _selectedTypeId!.isEmpty) {
      setState(() => _typeError = 'quick_setup.error_type'.tr());
      _goToStep(2);
      return;
    }

    final phoneErr =
        normalizedDigits.length < 8 ? 'quick_setup.error_phone'.tr() : null;
    final addr1Err =
        address1.isEmpty ? 'quick_setup.error_address'.tr() : null;
    final postErr =
        postcode.length != 5 ? 'quick_setup.error_postcode'.tr() : null;
    final stateErr = (_selectedState == null || _selectedState!.isEmpty)
        ? 'quick_setup.error_state'.tr()
        : null;
    final cityErr =
        city.isEmpty ? 'quick_setup.error_city'.tr() : null;

    if (phoneErr != null ||
        addr1Err != null ||
        postErr != null ||
        stateErr != null ||
        cityErr != null) {
      setState(() {
        _phoneError = phoneErr;
        _address1Error = addr1Err;
        _postcodeError = postErr;
        _stateError = stateErr;
        _cityError = cityErr;
      });
      return;
    }

    setState(() {
      _phoneError = null;
      _address1Error = null;
      _postcodeError = null;
      _stateError = null;
      _cityError = null;
      _isSaving = true;
    });
    try {
      final bizService = BusinessService();
      final selectedItem = BusinessTypeCatalog.findById(_selectedTypeId!);
      final dbIndustry = BusinessTypeCatalog.toDbIndustry(_selectedTypeId!);
      final categoryGroup =
          selectedItem?.categoryGroup ?? _selectedCategory ?? 'services';
      final bookingMode = selectedItem?.bookingMode ?? 'none';

      final existingBizId = widget.profile?['id']?.toString();
      final finalHandle = rawHandle;
      final available = await bizService.isHandleAvailable(
        finalHandle,
        excludeBusinessId: existingBizId,
      );
      if (!mounted) return;
      if (!available) {
        setState(() {
          _handleError = 'quick_setup.handle_taken_error'.tr();
        });
        _goToStep(0);
        return;
      }

      final phoneAvailable = await bizService.isPhoneAvailable(
        phone,
        excludeBusinessId: existingBizId,
      );
      if (!mounted) return;
      if (!phoneAvailable) {
        setState(() {
          _phoneError = 'quick_setup.error_phone_taken'.tr();
        });
        return;
      }

      final existingEmail =
          widget.profile?['business_email']?.toString().trim() ?? '';
      final accountEmail = bizService.currentAccountEmail ?? '';
      final resolvedEmail =
          existingEmail.isNotEmpty ? existingEmail : accountEmail;

      String bizId;
      if (existingBizId == null || existingBizId.isEmpty) {
        final created = await bizService.createBusinessProfile(
          businessName: name,
          businessHandle: finalHandle,
          businessIndustry: dbIndustry,
          email: resolvedEmail.isNotEmpty ? resolvedEmail : null,
          phone: phone,
          addressLine: address,
          city: city,
          state: _selectedState,
          latitude: _latitude,
          longitude: _longitude,
        );
        bizId = created['id'].toString();
      } else {
        bizId = existingBizId;
      }

      await bizService.updateBusinessProfile(bizId, {
        'business_name': name,
        'business_handle': finalHandle,
        'business_industry': dbIndustry,
        'category_group': categoryGroup,
        'business_type': _selectedTypeId!,
        'booking_mode': bookingMode,
        'business_phone': phone,
        if (resolvedEmail.isNotEmpty) 'business_email': resolvedEmail,
        'address_line': address,
        if (postcode.isNotEmpty) 'postcode': postcode,
        'business_city': city,
        'state': _selectedState!,
        if (_latitude != null) 'latitude': _latitude,
        if (_longitude != null) 'longitude': _longitude,
      });

      // Keep the owner's personal profile phone synced when currently empty/N/A
      try {
        final uid = Supabase.instance.client.auth.currentUser?.id;
        if (uid != null && phone.isNotEmpty) {
          final userRow = await Supabase.instance.client
              .from('users')
              .select('user_phone')
              .eq('id', uid)
              .maybeSingle();
          final curPhone = (userRow?['user_phone'] ?? '').toString().trim();
          if (curPhone.isEmpty || curPhone.toUpperCase() == 'N/A') {
            await Supabase.instance.client
                .from('users')
                .update({'user_phone': phone})
                .eq('id', uid);
          }
        }
      } catch (_) {}

      final existingSettings = widget.profile?['settings'];
      final opHours = (existingSettings is Map &&
              existingSettings['operating_hours'] is Map)
          ? Map<String, dynamic>.from(existingSettings['operating_hours'] as Map)
          : <String, dynamic>{};
      opHours['business_type'] = _selectedTypeId!;
      opHours['category_group'] = categoryGroup;
      opHours['booking_mode'] = bookingMode;
      final rec = BusinessTypeCatalog.recommendedServiceModes(_selectedTypeId!);
      opHours['service_modes'] =
          BusinessTypeCatalog.recommendedServiceModeList(_selectedTypeId!);
      opHours['enable_walkin'] = rec.walkIn;
      opHours['enable_booking'] = rec.booking;
      opHours['enable_order'] = rec.order;
      await bizService.saveBusinessSettings(bizId, {'operating_hours': opHours});

      await bizService.getBusinessProfile(forceRefresh: true);
      await _clearDraft();

      if (mounted) {
        showGlassToast(context, 'quick_setup.success'.tr());
        context.go('/home');
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        final isPhoneTaken = e.code == '23505' &&
            (e.message.contains('PHONE_ALREADY_IN_USE') ||
                e.message.contains('idx_businesses_unique_owner_phone') ||
                e.message.contains('phone'));
        if (isPhoneTaken) {
          setState(() => _phoneError = 'quick_setup.error_phone_taken'.tr());
        } else {
          showGlassToast(context, 'quick_setup.error_save'.tr(), isError: true);
        }
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'quick_setup.error_save'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _signOut() async {
    if (_isSigningOut || _isSaving) return;
    setState(() => _isSigningOut = true);
    try {
      await _clearDraft();
      await AuthService().signOut();
      if (mounted) {
        context.go('/login');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentStep > 0) {
          _goToStep(_currentStep - 1);
        }
      },
      child: Scaffold(
        backgroundColor: NgamSurfaceTokens.scaffoldBg(_isDark),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  // ── Top Progress Header (TNG Style) ──────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: NgamSurfaceTokens.cardDecoration(
                                isDark: _isDark,
                                radius: 12,
                              ),
                              alignment: Alignment.center,
                              child: const HugeIcon(
                                icon: HugeIcons.strokeRoundedStore01,
                                color: Color(0xFF38BDF8),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'quick_setup.step_counter'.tr(
                                  args: ['${_currentStep + 1}', '$_totalSteps'],
                                ),
                                style: TextStyle(
                                  color: _textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            // Compact borderless Language + Theme + Red Logout Icons
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: 'auth.tooltip_language'.tr(),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () {
                                      final next =
                                          context.locale.languageCode == 'en'
                                              ? const Locale('ms')
                                              : const Locale('en');
                                      context.setLocale(next);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: HugeIcon(
                                        icon: HugeIcons.strokeRoundedTranslate,
                                        color: _textSecondary,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Tooltip(
                                  message: 'auth.tooltip_theme'.tr(),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () {
                                      final nextDark = !_isDark;
                                      setState(() => _isDark = nextDark);
                                      applyAppThemeOverlay(nextDark);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: HugeIcon(
                                        icon: _isDark
                                            ? HugeIcons.strokeRoundedSun01
                                            : HugeIcons.strokeRoundedMoon02,
                                        color: _textSecondary,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Tooltip(
                                  message: 'settings.sign_out'.tr(),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: (_isSaving || _isSigningOut)
                                        ? null
                                        : _signOut,
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: _isSigningOut
                                          ? const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Color(0xFFEF4444),
                                              ),
                                            )
                                          : const HugeIcon(
                                              icon: HugeIcons
                                                  .strokeRoundedLogout03,
                                              color: Color(0xFFEF4444),
                                              size: 20,
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // 4-Segment Progress Bar
                        Row(
                          children: List.generate(_totalSteps, (idx) {
                            final active = idx <= _currentStep;
                            return Expanded(
                              child: Container(
                                height: 4.5,
                                margin: EdgeInsets.only(
                                  right: idx < _totalSteps - 1 ? 6 : 0,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? _brandBlue
                                      : NgamSurfaceTokens.subCardBg(_isDark),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),

                  // ── 4 Full-Page Wizard Steps ─────────────────────────
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        _buildStep1Identity(),
                        _buildStep2Categories(),
                        _buildStep3SubCategories(),
                        _buildStep4ContactLocation(),
                      ],
                    ),
                  ),

                  // ── Sticky Bottom Primary CTA (+ compact Previous button) ──
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                    color: NgamSurfaceTokens.scaffoldBg(_isDark),
                    child: Row(
                      children: [
                        if (_currentStep > 0) ...[
                          Material(
                            color: NgamSurfaceTokens.cardBg(_isDark),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: _isSaving
                                  ? null
                                  : () => _goToStep(_currentStep - 1),
                              child: SizedBox(
                                width: 52,
                                height: 52,
                                child: Center(
                                  child: HugeIcon(
                                    icon: HugeIcons.strokeRoundedArrowLeft01,
                                    color: _textPrimary,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _isSaving ? null : _handleNext,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _currentStep == _totalSteps - 1
                                    ? _brandGreen
                                    : _brandBlue,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: _isSaving
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      _currentStep == _totalSteps - 1
                                          ? 'quick_setup.save_btn'.tr()
                                          : 'quick_setup.next_btn'.tr(),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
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

  Widget _buildHandleRuleRow({required bool passed, required String label}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        HugeIcon(
          icon: passed
              ? HugeIcons.strokeRoundedCheckmarkCircle02
              : HugeIcons.strokeRoundedCircle,
          color: passed ? _brandGreen : _textHint,
          size: 15,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: passed ? _textSecondary : _textMuted,
              fontSize: 12,
              fontWeight: passed ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  // ─── STEP 1: BUSINESS NAME & STORE LINK ───────────────────────────────────
  Widget _buildStep1Identity() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'quick_setup.step1_title'.tr(),
            style: TextStyle(
              color: _textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'quick_setup.step1_sub'.tr(),
            style: TextStyle(
              color: _textMuted,
              fontSize: 13.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: _isDark,
              radius: 22,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'quick_setup.name_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _nameController,
                  autofocus: true,
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: 'quick_setup.name_hint'.tr(),
                    hintStyle: TextStyle(color: _textHint),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(_isDark),
                    border: _fieldBorder(_nameError != null),
                    enabledBorder: _fieldBorder(_nameError != null),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: _nameError != null ? _errorRed : _brandBlue,
                        width: 1.2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 15,
                    ),
                  ),
                ),
                _buildFieldError(_nameError),
                const SizedBox(height: 18),
                Text(
                  'quick_setup.handle_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(_isDark),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _handleError != null
                          ? _errorRed
                          : (_isEditingHandle
                              ? _brandBlue
                              : Colors.transparent),
                      width: 1.2,
                    ),
                  ),
                  padding: const EdgeInsets.only(left: 14, right: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '${AppEnvUrls.customerHost}/@',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _handleController,
                          focusNode: _handleFocusNode,
                          readOnly: !_isEditingHandle,
                          onTap: () {
                            if (!_isEditingHandle) {
                              setState(() => _isEditingHandle = true);
                              _handleFocusNode.requestFocus();
                            }
                          },
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[a-zA-Z0-9._]'),
                            ),
                            TextInputFormatter.withFunction(
                              (oldValue, newValue) {
                                return newValue.copyWith(
                                  text: newValue.text.toLowerCase(),
                                );
                              },
                            ),
                            LengthLimitingTextInputFormatter(30),
                          ],
                          onChanged: (v) {
                            _hasCustomHandle = v.trim().isNotEmpty;
                            _handleError = null;
                            setState(() {});
                            _saveDraft();
                            _scheduleHandleAvailabilityCheck();
                          },
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'quick_setup.handle_hint'.tr(),
                            hintStyle: TextStyle(color: _textHint),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 15,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: _isEditingHandle
                            ? 'quick_setup.done_edit_handle'.tr()
                            : 'quick_setup.edit_handle'.tr(),
                        onPressed: () {
                          if (_isEditingHandle) {
                            _handleFocusNode.unfocus();
                            final trimmed = _handleController.text.trim();
                            setState(() {
                              _isEditingHandle = false;
                              _handleError = null;
                              if (trimmed.isEmpty) {
                                _hasCustomHandle = false;
                                final rawName = _nameController.text.trim();
                                final generated = rawName.isEmpty
                                    ? ''
                                    : BusinessService.generateHandleFromName(
                                        rawName,
                                      );
                                _handleController.text = generated;
                              }
                            });
                            _saveDraft();
                            _scheduleHandleAvailabilityCheck();
                          } else {
                            setState(() => _isEditingHandle = true);
                            _handleController.selection =
                                TextSelection.collapsed(
                              offset: _handleController.text.length,
                            );
                            _handleFocusNode.requestFocus();
                          }
                        },
                        icon: HugeIcon(
                          icon: _isEditingHandle
                              ? HugeIcons.strokeRoundedTick02
                              : HugeIcons.strokeRoundedPencilEdit02,
                          color: _isEditingHandle
                              ? _brandGreen
                              : _textSecondary,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildFieldError(_handleError),
                Builder(
                  builder: (context) {
                    final h = _handleController.text
                        .trim()
                        .toLowerCase()
                        .replaceAll('@', '');
                    if (h.isEmpty) return const SizedBox.shrink();
                    if (_reservedHandles.contains(h)) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedCancelCircle,
                              color: Color(0xFFEF4444),
                              size: 16,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'quick_setup.handle_reserved_status'.tr(
                                  args: [AppEnvUrls.customerHost, h],
                                ),
                                style: const TextStyle(
                                  color: Color(0xFFEF4444),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    if (_isCheckingHandle) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'quick_setup.handle_checking'.tr(),
                              style: TextStyle(
                                color: _textMuted,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    if (_checkedHandle == h && _isHandleAvailable != null) {
                      final ok = _isHandleAvailable!;
                      final color =
                          ok ? _brandGreen : const Color(0xFFEF4444);
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            HugeIcon(
                              icon: ok
                                  ? HugeIcons.strokeRoundedCheckmarkCircle02
                                  : HugeIcons.strokeRoundedCancelCircle,
                              color: color,
                              size: 16,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                (ok
                                        ? 'quick_setup.handle_available'
                                        : 'quick_setup.handle_taken')
                                    .tr(args: [AppEnvUrls.customerHost, h]),
                                style: TextStyle(
                                  color: color,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(height: 12),
                _buildHandleRuleRow(
                  passed: _isHandleLengthValid(
                    _handleController.text.trim().toLowerCase(),
                  ),
                  label: 'quick_setup.handle_rule_length'.tr(),
                ),
                const SizedBox(height: 6),
                _buildHandleRuleRow(
                  passed: _isHandleCharsValid(
                    _handleController.text.trim().toLowerCase(),
                  ),
                  label: 'quick_setup.handle_rule_chars'.tr(),
                ),
                const SizedBox(height: 6),
                _buildHandleRuleRow(
                  passed: _isHandleDotsValid(
                    _handleController.text.trim().toLowerCase(),
                  ),
                  label: 'quick_setup.handle_rule_dots'.tr(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── STEP 2: FULL-PAGE 2-COL 3D CLAY CATEGORY PICKER ──────────────────────
  Widget _buildStep2Categories() {
    final query = _searchController.text.trim();
    final searchMatches = query.isNotEmpty
        ? BusinessTypeCatalog.searchRanked(query, categoryGroup: 'all')
        : const <BusinessTypeItem>[];
    final selectedItem = _selectedTypeId != null
        ? BusinessTypeCatalog.findById(_selectedTypeId!)
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'quick_setup.step2_title'.tr(),
            style: TextStyle(
              color: _textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'quick_setup.step2_sub'.tr(),
            style: TextStyle(color: _textMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),

          // Search Bar (Graphite Neutral, 0% border)
          TextField(
            controller: _searchController,
            style: TextStyle(color: _textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'quick_setup.search_hint'.tr(),
              hintStyle: TextStyle(color: _textHint),
              prefixIcon: Padding(
                padding: const EdgeInsets.all(12),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedSearch01,
                  color: _textMuted,
                  size: 18,
                ),
              ),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      onPressed: () => _searchController.clear(),
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        color: _textMuted,
                        size: 16,
                      ),
                    )
                  : null,
              filled: true,
              fillColor: NgamSurfaceTokens.cardBg(_isDark),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
          if (_categoryError != null) ...[
            _buildFieldError(_categoryError),
            const SizedBox(height: 8),
          ] else
            const SizedBox(height: 14),

          Expanded(
            child: query.isEmpty
                ? GridView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.42,
                    ),
                    itemCount: BusinessTypeCatalog.mainCategories.length,
                    itemBuilder: (_, idx) {
                      final cat = BusinessTypeCatalog.mainCategories[idx];
                      final hasActive = _selectedCategory == cat ||
                          selectedItem?.categoryGroup == cat;
                      return Material(
                        color: hasActive
                            ? _brandGreen.withValues(alpha: 0.16)
                            : NgamSurfaceTokens.cardBg(_isDark),
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            setState(() {
                              _selectedCategory = cat;
                              _categoryError = null;
                              if (selectedItem?.categoryGroup != cat) {
                                _selectedTypeId = null;
                              }
                            });
                            _goToStep(2);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Image.asset(
                                      BusinessTypeCatalog.categoryClayAsset(cat),
                                      width: 38,
                                      height: 38,
                                      fit: BoxFit.contain,
                                    ),
                                    const Spacer(),
                                    HugeIcon(
                                      icon: hasActive
                                          ? HugeIcons
                                              .strokeRoundedCheckmarkCircle02
                                          : HugeIcons.strokeRoundedArrowRight01,
                                      color: hasActive
                                          ? _brandGreen
                                          : _textHint,
                                      size: 18,
                                    ),
                                  ],
                                ),
                                Text(
                                  'business_type.categories.$cat'.tr(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  )
                : searchMatches.isEmpty
                    ? Center(
                        child: Text(
                          'business_type.no_results_title'.tr(),
                          style: TextStyle(
                            color: _textMuted,
                            fontSize: 13.5,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: searchMatches.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) =>
                            _buildTypeCard(searchMatches[idx]),
                      ),
          ),
        ],
      ),
    );
  }

  // ─── STEP 3: FULL-PAGE SUB-CATEGORY / SPECIFIC TYPE PICKER ────────────────
  Widget _buildStep3SubCategories() {
    final cat = _selectedCategory ?? BusinessTypeCatalog.mainCategories.first;
    final subTypes =
        BusinessTypeCatalog.searchRanked('', categoryGroup: cat);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                BusinessTypeCatalog.categoryClayAsset(cat),
                width: 34,
                height: 34,
                fit: BoxFit.contain,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'business_type.categories.$cat'.tr(),
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'quick_setup.step3_sub'.tr(),
            style: TextStyle(color: _textMuted, fontSize: 13),
          ),
          if (_typeError != null) ...[
            _buildFieldError(_typeError),
            const SizedBox(height: 10),
          ] else
            const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: subTypes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, idx) => _buildTypeCard(subTypes[idx]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeCard(BusinessTypeItem item, {bool jumpToStep4 = false}) {
    final selected = _selectedTypeId == item.id;
    final catColor = BusinessTypeCatalog.categoryColor(item.categoryGroup);
    return Material(
      color: selected
          ? _brandGreen.withValues(alpha: 0.16)
          : NgamSurfaceTokens.cardBg(_isDark),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          setState(() {
            _selectedCategory = item.categoryGroup;
            _selectedTypeId = item.id;
            _categoryError = null;
            _typeError = null;
          });
          if (jumpToStep4) {
            _searchController.clear();
            _goToStep(3);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: selected
                      ? _brandGreen.withValues(alpha: 0.22)
                      : catColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: HugeIcon(
                  icon: item.icon,
                  color: selected ? _brandGreen : catColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.nameKey.tr(),
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.descKey.tr(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _textMuted,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              HugeIcon(
                icon: selected
                    ? HugeIcons.strokeRoundedCheckmarkCircle02
                    : HugeIcons.strokeRoundedCircle,
                color: selected ? _brandGreen : _textHint,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── STEP 4: CONTACT PHONE & BASIC LOCATION (+ OPTIONAL MAP PIN) ──────────
  Widget _buildStep4ContactLocation() {
    final hasPin = _latitude != null &&
        _longitude != null &&
        !(_latitude == 0.0 && _longitude == 0.0);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'quick_setup.step4_title'.tr(),
            style: TextStyle(
              color: _textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'quick_setup.step4_sub'.tr(),
            style: TextStyle(
              color: _textMuted,
              fontSize: 13.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 20),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: NgamSurfaceTokens.cardDecoration(
              isDark: _isDark,
              radius: 22,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'quick_setup.phone_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(_isDark),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color:
                          _phoneError != null ? _errorRed : Colors.transparent,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Builder(
                        builder: (btnCtx) => InkWell(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(14),
                          ),
                          onTap: () async {
                            FocusScope.of(context).unfocus();
                            final picked = await showGlassDropdownMenu<String>(
                              context: context,
                              anchorContext: btnCtx,
                              items: _countryCodes,
                              labelBuilder: (c) => c,
                              selectedValue: _countryCode,
                              menuWidth: 112,
                              maxHeight: 220,
                              isDark: _isDark,
                            );
                            if (picked != null && mounted) {
                              setState(() => _countryCode = picked);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _countryCode,
                                  style: TextStyle(
                                    color: _textPrimary,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                HugeIcon(
                                  icon: HugeIcons.strokeRoundedArrowDown01,
                                  color: _textMuted,
                                  size: 14,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 22,
                        color: NgamSurfaceTokens.divider(_isDark),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          onChanged: (_) {
                            if (_phoneError != null) {
                              setState(() => _phoneError = null);
                            }
                          },
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9\s-]'),
                            ),
                            LengthLimitingTextInputFormatter(15),
                          ],
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'quick_setup.phone_hint'.tr(),
                            hintStyle: TextStyle(color: _textHint),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _buildFieldError(_phoneError),
                const SizedBox(height: 16),

                Text(
                  'quick_setup.address1_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _addressController,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) {
                    if (_address1Error != null) {
                      setState(() => _address1Error = null);
                    }
                  },
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'quick_setup.address1_hint'.tr(),
                    hintStyle: TextStyle(color: _textHint),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(_isDark),
                    border: _fieldBorder(_address1Error != null),
                    enabledBorder: _fieldBorder(_address1Error != null),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color:
                            _address1Error != null ? _errorRed : _brandBlue,
                        width: 1.2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
                _buildFieldError(_address1Error),
                const SizedBox(height: 14),

                Text(
                  'quick_setup.address2_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _address2Controller,
                  textCapitalization: TextCapitalization.words,
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'quick_setup.address2_hint'.tr(),
                    hintStyle: TextStyle(color: _textHint),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(_isDark),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                Text(
                  'quick_setup.postcode_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _postcodeController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    if (_postcodeError != null) {
                      setState(() => _postcodeError = null);
                    }
                  },
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'quick_setup.postcode_hint'.tr(),
                    hintStyle: TextStyle(color: _textHint),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(_isDark),
                    border: _fieldBorder(_postcodeError != null),
                    enabledBorder: _fieldBorder(_postcodeError != null),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color:
                            _postcodeError != null ? _errorRed : _brandBlue,
                        width: 1.2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
                _buildFieldError(_postcodeError),
                const SizedBox(height: 16),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // State Liquid Glass Dropdown
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'quick_setup.state_label'.tr(),
                            style: TextStyle(
                              color: _textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (btnCtx) => Container(
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subCardBg(_isDark),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _stateError != null
                                      ? _errorRed
                                      : Colors.transparent,
                                  width: 1.2,
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () async {
                                    FocusScope.of(context).unfocus();
                                    final picked =
                                        await showGlassDropdownMenu<String>(
                                      context: context,
                                      anchorContext: btnCtx,
                                      items: _malaysianStates,
                                      labelBuilder: (s) => s,
                                      selectedValue: _selectedState,
                                      maxHeight: 250,
                                      isDark: _isDark,
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _stateError = null;
                                        if (_selectedState != picked) {
                                          _selectedState = picked;
                                          _selectedCity = null;
                                          _cityError = null;
                                        }
                                      });
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 14,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _selectedState ??
                                                'quick_setup.state_hint'.tr(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: _selectedState != null
                                                  ? _textPrimary
                                                  : _textHint,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedArrowDown01,
                                          color: _textMuted,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _buildFieldError(_stateError),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // City Liquid Glass Dropdown (Full list per state)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'quick_setup.city_label'.tr(),
                            style: TextStyle(
                              color: _textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (btnCtx) => Container(
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subCardBg(_isDark),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _cityError != null
                                      ? _errorRed
                                      : Colors.transparent,
                                  width: 1.2,
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () async {
                                    FocusScope.of(context).unfocus();
                                    if (_selectedState == null) {
                                      setState(() {
                                        _stateError =
                                            'quick_setup.select_state_first'
                                                .tr();
                                      });
                                      return;
                                    }
                                    final stateCities =
                                        _citiesByState[_selectedState] ??
                                            const <String>[];
                                    final picked =
                                        await showGlassDropdownMenu<String>(
                                      context: context,
                                      anchorContext: btnCtx,
                                      items: stateCities,
                                      labelBuilder: (c) => c,
                                      selectedValue: _selectedCity,
                                      maxHeight: 250,
                                      isDark: _isDark,
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _selectedCity = picked;
                                        _cityError = null;
                                      });
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 14,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _selectedCity ??
                                                'quick_setup.city_select_hint'
                                                    .tr(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: _selectedCity != null
                                                  ? _textPrimary
                                                  : _textHint,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedArrowDown01,
                                          color: _textMuted,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _buildFieldError(_cityError),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Label above GPS Map Pin Picker Button
                Text(
                  'quick_setup.map_pin_label'.tr(),
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),

                // Optional Map Pin Picker Button
                Material(
                  color: hasPin
                      ? _brandGreen.withValues(alpha: 0.14)
                      : NgamSurfaceTokens.subCardBg(_isDark),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _pickMapPin,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          HugeIcon(
                            icon: hasPin
                                ? HugeIcons.strokeRoundedCheckmarkCircle02
                                : HugeIcons.strokeRoundedLocation01,
                            color: hasPin ? _brandGreen : _brandBlue,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              hasPin
                                  ? 'quick_setup.map_pin_set'.tr(
                                      args: [
                                        _latitude!.toStringAsFixed(4),
                                        _longitude!.toStringAsFixed(4),
                                      ],
                                    )
                                  : 'quick_setup.map_pin_btn'.tr(),
                              style: TextStyle(
                                color: hasPin
                                    ? const Color(0xFF34D399)
                                    : _textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedArrowRight01,
                            color: _textMuted,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
