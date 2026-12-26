import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/app_update_service.dart';
import '../../settings/models/business_type_catalog.dart';
import '../data/auth_service.dart';
import '../../../widgets/password_strength_checklist.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/glass_popover_menu.dart';

// =============================================================================
// Ngam Business — Unified Auth Portal (Static Left Branding + Dynamic Right Card)
// Exactly matching Ngam design, formatting, and spacing ("sebijik-sebijik")
// Single OAuth: Continue with Google
// =============================================================================

enum AuthScreenMode { login, register, forgotPassword }

class LoginPage extends StatefulWidget {
  final AuthScreenMode initialMode;
  const LoginPage({super.key, this.initialMode = AuthScreenMode.login});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late AuthScreenMode _currentMode;

  // Login controllers
  final _loginFormKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  // Register controllers
  final _regFormKey = GlobalKey<FormState>();
  final _regBusinessNameController = TextEditingController();
  final _regEmailController = TextEditingController();
  final _regPasswordController = TextEditingController();
  String? _regBusinessTypeId;
  bool _regObscurePassword = true;
  bool _regSuccess = false;

  // Forgot Password & Account Recovery controllers
  static const List<String> _countryCodes = ['+60', '+65', '+62', '+66'];
  final _forgotFormKey = GlobalKey<FormState>();
  final _forgotInputController = TextEditingController();
  final _forgotPhoneController = TextEditingController();
  String _forgotCountryCode = '+60';
  bool _forgotEmailSent = false;
  String _forgotMode = 'email'; // 'email' or 'phone'
  String? _recoveredMaskedEmail;

  // General state
  bool _loading = false;
  bool _mfaPromptOpen = false;
  String? _error;
  bool _isDark = true;
  String _locale = 'en';

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  // Signature Ngam Palette
  static const Color accentBlue = Color(0xFF2196F3);
  static const Color accentBlueGlow = Color(0xFF42A5F5);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB3B3B3);
  static const Color bgDark = Color(0xFF0C0C0C);

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;
    AppUpdateService.getAppVersion();
    AppUpdateService.checkForUpdate();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    ));
    _fadeController.forward();

    // Jika sesi sudah log masuk pada AAL1 dan menunggu 2FA (cth: selepas refresh / OAuth),
    // paparkan terus dialog pengesahan 2FA.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _mfaPromptOpen) return;
      final client = Supabase.instance.client;
      if (client.auth.currentUser == null) return;
      final aal = client.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aal.nextLevel == AuthenticatorAssuranceLevels.aal2 &&
          aal.currentLevel != AuthenticatorAssuranceLevels.aal2) {
        final verified = await _promptMfaVerification();
        if (!mounted) return;
        if (verified) {
          context.go('/home');
        } else {
          await client.auth.signOut();
        }
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _regBusinessNameController.dispose();
    _regEmailController.dispose();
    _regPasswordController.dispose();
    _forgotInputController.dispose();
    _forgotPhoneController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  void _switchMode(AuthScreenMode mode) {
    final frontEmail = _emailController.text.trim();
    if (mode == AuthScreenMode.forgotPassword) {
      if (frontEmail.isNotEmpty) {
        _forgotInputController.text = frontEmail;
      }
      _forgotEmailSent = false;
    } else if (mode == AuthScreenMode.register &&
        _regEmailController.text.trim().isEmpty &&
        frontEmail.isNotEmpty) {
      _regEmailController.text = frontEmail;
    }
    setState(() {
      _currentMode = mode;
      _error = null;
    });
  }

  String _sanitizeAuthError(dynamic e) {
    if (e == null) return '';
    final msg = e.toString();
    final lower = msg.toLowerCase();

    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials') ||
        lower.contains('invalid credentials') ||
        lower.contains('invalid email or password')) {
      return 'E-mel atau kata laluan tidak sah. Sila semak semula.';
    }
    if (lower.contains('email not confirmed') || lower.contains('email_not_confirmed')) {
      return 'E-mel anda belum disahkan. Sila periksa peti masuk e-mel anda.';
    }
    if (lower.contains('user not found') || lower.contains('user_not_found')) {
      return 'Akaun dengan e-mel ini tidak dijumpai.';
    }
    if (lower.contains('already registered') ||
        lower.contains('already exists') ||
        lower.contains('user_already_exists')) {
      return 'E-mel ini telah didaftarkan. Sila log masuk ke akaun anda.';
    }
    if (lower.contains('password should be at least') || lower.contains('weak_password')) {
      return 'Kata laluan mestilah sekurang-kurangnya 6 aksara.';
    }
    if (lower.contains('rate limit') ||
        lower.contains('over_request_rate_limit') ||
        lower.contains('too many requests')) {
      return 'Terlalu banyak percubaan. Sila tunggu sebentar sebelum cuba lagi.';
    }
    if (lower.contains('socketexception') ||
        lower.contains('network') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('clientexception')) {
      return 'Masalah sambungan internet. Sila semak sambungan anda.';
    }

    final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(msg);
    if (match != null) {
      final clean = match.group(1)?.trim();
      if (clean != null && clean.isNotEmpty) {
        if (clean.toLowerCase().contains('invalid login credentials')) {
          return 'E-mel atau kata laluan tidak sah. Sila semak semula.';
        }
        return clean;
      }
    }

    final cleanStr = msg
        .replaceAll(RegExp(r'^(AuthApiException|AuthException|Exception):\s*'), '')
        .replaceAll(RegExp(r',\s*statusCode:\s*\d+.*$'), '')
        .trim();

    return cleanStr.isNotEmpty ? cleanStr : 'Log masuk gagal. Sila semak maklumat anda dan cuba lagi.';
  }

  Widget _buildErrorBanner(String error) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const HugeIcon(icon: HugeIcons.strokeRoundedAlertCircle,
              color: Color(0xFFFF5252),
              size: 16,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: GoogleFonts.inter(
                color: const Color(0xFFFF6B6B),
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _promptMfaVerification() async {
    if (_mfaPromptOpen) return false;
    _mfaPromptOpen = true;
    try {
    final client = Supabase.instance.client;
    final factors = await client.auth.mfa.listFactors();
    final verifiedTotp = factors.totp
        .where((f) => f.status == FactorStatus.verified)
        .toList();
    if (verifiedTotp.isEmpty) return true;
    final factorId = verifiedTotp.first.id;

    if (!mounted) return false;
    final codeCtrl = TextEditingController();
    String? dialogError;
    bool verifying = false;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF161626),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          title: const Row(
            children: [
              HugeIcon(icon: HugeIcons.strokeRoundedSecurityCheck, color: Color(0xFF00B0FF)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pengesahan 2FA',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan kod 6-digit daripada aplikasi Google Authenticator / TOTP anda untuk meneruskan log masuk.',
                style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 8,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '000000',
                  hintStyle: const TextStyle(color: Colors.white24, letterSpacing: 8),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF00B0FF)),
                  ),
                ),
              ),
              if (dialogError != null) ...[
                const SizedBox(height: 10),
                Text(
                  dialogError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: verifying ? null : () => Navigator.pop(ctx, false),
              child: const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00B0FF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: verifying
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim();
                      if (code.length != 6) {
                        setDialogState(() => dialogError = 'Sila masukkan 6 digit kod pengesahan.');
                        return;
                      }
                      setDialogState(() {
                        verifying = true;
                        dialogError = null;
                      });
                      try {
                        await client.auth.mfa.challengeAndVerify(
                          factorId: factorId,
                          code: code,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (_) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            verifying = false;
                            dialogError = 'Kod tidak sah atau telah tamat tempoh. Sila cuba lagi.';
                          });
                        }
                      }
                    },
              child: verifying
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Sahkan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    return result == true;
    } finally {
      _mfaPromptOpen = false;
    }
  }

  Future<void> _handleLogin() async {
    if (!_loginFormKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await AuthService().signIn(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      // Wajib semak tahap AAL2 jika akaun telah mengaktifkan 2FA (TOTP)
      final client = Supabase.instance.client;
      final aal = client.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aal.nextLevel == AuthenticatorAssuranceLevels.aal2 &&
          aal.currentLevel != AuthenticatorAssuranceLevels.aal2) {
        final verified = await _promptMfaVerification();
        if (!verified) {
          await client.auth.signOut();
          if (mounted) setState(() => _loading = false);
          return;
        }
      }

      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _sanitizeAuthError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _handleRegister() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_regFormKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await AuthService().signUp(
        email: _regEmailController.text.trim(),
        password: _regPasswordController.text,
      );

      if (mounted) {
        if (AuthService().currentUser == null) {
          setState(() {
            _loading = false;
            _regSuccess = true;
          });
        } else {
          context.go('/onboarding');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _sanitizeAuthError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _handleForgotPassword() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_forgotFormKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final input = _forgotInputController.text.trim();

    try {
      if (_forgotMode == 'phone') {
        final rawDigits = _forgotPhoneController.text
            .trim()
            .replaceAll(RegExp(r'[^0-9]'), '');
        final normalized =
            rawDigits.startsWith('0') ? rawDigits.substring(1) : rawDigits;
        final fullPhone = '$_forgotCountryCode$normalized';
        final res = await AuthService()
            .lookupAccountByPhone(fullPhone)
            .timeout(const Duration(seconds: 15));
        if (res['success'] == true) {
          final targetEmail = res['email']?.toString() ?? '';
          _recoveredMaskedEmail = res['masked_email']?.toString() ?? targetEmail;
          await AuthService()
              .resetPassword(targetEmail)
              .timeout(const Duration(seconds: 15));
          if (mounted) {
            setState(() {
              _loading = false;
              _forgotEmailSent = true;
            });
          }
        } else {
          if (mounted) {
            setState(() {
              _error = res['message']?.toString() ?? 'Tiada akaun dijumpai untuk nombor telefon ini.';
              _loading = false;
            });
          }
        }
      } else {
        // Email mode
        _recoveredMaskedEmail = input;
        await AuthService()
            .resetPassword(input)
            .timeout(const Duration(seconds: 15));
        if (mounted) {
          setState(() {
            _loading = false;
            _forgotEmailSent = true;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _sanitizeAuthError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _handleGoogleLogin() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AuthService().signInWithGoogle();
      if (mounted && AuthService().currentUser != null) {
        context.go('/home');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _sanitizeAuthError(e);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isLandscape = size.width > size.height;
    final isDesktop = size.width >= 960 || (isLandscape && size.width >= 650);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: bgDark,
        body: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            children: [
              // ─── 1. Cinematic Background Image ───
              Positioned.fill(
                child: Image.asset(
                  'assets/admin_hero_bg.png',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: const Color(0xFF080808),
                  ),
                ),
              ),
              Positioned.fill(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x99000000),
                        Color(0xB3000000),
                      ],
                    ),
                  ),
                ),
              ),

              // ─── 2. Main Portal Fixed Layout ───
              Positioned.fill(
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: isDesktop
                        ? _buildDesktopLayout(context)
                        : _buildMobileLayout(context),
                  ),
                ),
              ),

              // ─── 3. Top-Right Language & Theme Control ───
              Positioned(
                top: 24,
                right: 28,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(50),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      height: 44.0,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(50),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Language button
                          Tooltip(
                            message: 'auth.tooltip_language'.tr(),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(50),
                                onTap: () {
                                  final newLocale = context.locale.languageCode == 'en'
                                      ? const Locale('ms')
                                      : const Locale('en');
                                  context.setLocale(newLocale);
                                  setState(() {
                                    _locale = newLocale.languageCode;
                                  });
                                },
                                child: const SizedBox(
                                  width: 36.0,
                                  height: 44.0,
                                  child: Center(
                                    child: HugeIcon(
                                      icon: HugeIcons.strokeRoundedTranslate,
                                      color: textPrimary,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Theme button
                          Tooltip(
                            message: 'auth.tooltip_theme'.tr(),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(50),
                                onTap: () {
                                  setState(() {
                                    _isDark = !_isDark;
                                  });
                                },
                                child: SizedBox(
                                  width: 36.0,
                                  height: 44.0,
                                  child: Center(
                                    child: HugeIcon(
                                      icon: _isDark
                                          ? HugeIcons.strokeRoundedSun01
                                          : HugeIcons.strokeRoundedMoon02,
                                      color: textPrimary,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ),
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
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // DESKTOP LAYOUT (Static Left Branding Banner + Dynamic Right Auth Card)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildDesktopLayout(BuildContext context) {
    return Row(
      children: [
        // Left Branding Section (Permanently Static & Fixed)
        Expanded(
          flex: 12,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: MediaQuery.of(context).size.width < 900 ? 28 : 56,
                  vertical: MediaQuery.of(context).size.height < 500 ? 20 : 48,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.25),
                  border: Border(
                    right: BorderSide(
                      color: Colors.white.withValues(alpha: 0.1),
                      width: 1,
                    ),
                  ),
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                    // Top Logo Group
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Circular Silver Logo Badge
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.06),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.3),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 30,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Ngam',
                            style: GoogleFonts.outfit(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'auth.portal_badge'.tr(),
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 8.0,
                            color: textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'auth.portal_tagline'.tr(),
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            height: 1.6,
                            color: textSecondary.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 36),

                    // Bottom Branding Footer
                    Text(
                      'auth.portal_copyright'.tr(),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        height: 1.6,
                        letterSpacing: 0.8,
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                  ],
                ),
                ),
              ),
            ),
          ),
        ),

        // Right Auth Section (Switches between Login, Register, Forgot Password)
        Expanded(
          flex: 11,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                color: Colors.black.withValues(alpha: 0.32),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) =>
                          FadeTransition(opacity: anim, child: child),
                      child: _buildRightSideCard(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // MOBILE LAYOUT
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildMobileLayout(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Mini Logo Badge (Static at top)
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Ngam',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'auth.portal_badge'.tr(),
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 6.0,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 16),

              // Dynamic Card Switcher
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
                child: _buildRightSideCard(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // ROUTE CARD SELECTOR
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildRightSideCard(BuildContext context) {
    switch (_currentMode) {
      case AuthScreenMode.register:
        return _buildRegisterCard(context);
      case AuthScreenMode.forgotPassword:
        return _buildForgotPasswordCard(context);
      case AuthScreenMode.login:
        return _buildLoginCard(context);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 1. THE LOGIN CARD
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildLoginCard(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('login_card'),
      child: _buildCardShell(
        child: Form(
          key: _loginFormKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'auth.login_title'.tr().toUpperCase(),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'auth.login_subtitle'.tr(),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),

              // Email Address
              Text(
                'auth.email_label'.tr().toUpperCase(),
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _emailController,
                style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
                keyboardType: TextInputType.emailAddress,
                decoration: _inputDecoration(
                  hintText: 'admin@business.com',
                  prefixIcon: HugeIcons.strokeRoundedMail01,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return 'Sila masukkan e-mel';
                  if (!value.contains('@')) return 'E-mel tidak sah';
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Password
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'auth.password_label'.tr().toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: textSecondary,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _switchMode(AuthScreenMode.forgotPassword),
                    child: Text(
                      'auth.forgot_password'.tr(),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: accentBlueGlow,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
                decoration: _inputDecoration(
                  hintText: '••••••••',
                  prefixIcon: HugeIcons.strokeRoundedLockPassword,
                  isPassword: true,
                  obscure: _obscurePassword,
                  onToggle: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
                validator: (value) =>
                    (value == null || value.isEmpty) ? 'Sila masukkan kata laluan' : null,
              ),
              const SizedBox(height: 24),

              // Error Message
              if (_error != null && _error!.isNotEmpty)
                _buildErrorBanner(_error!),

              // Sign In Button
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _loading ? null : _handleLogin,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentBlue,
                    foregroundColor: Colors.white,
                    elevation: 8,
                    shadowColor: accentBlue.withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'auth.login_button'.tr().toUpperCase(),
                          style: GoogleFonts.outfit(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 14),

              // Divider
              _buildDivider(),
              const SizedBox(height: 12),

              // Continue with Google Button (Single full-width button)
              _buildGoogleButton(),
              const SizedBox(height: 18),

              // Footer: Switch to Register
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${'auth.no_account'.tr()} ',
                    style: GoogleFonts.inter(fontSize: 12.5, color: textSecondary),
                  ),
                  GestureDetector(
                    onTap: () => _switchMode(AuthScreenMode.register),
                    child: Text(
                      'auth.sign_up_link'.tr(),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: accentBlue,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<BusinessTypeItem> _smartSuggestionsForName() {
    final name = _regBusinessNameController.text.trim();
    if (name.length < 3) return const [];
    final ranked = BusinessTypeCatalog.searchRanked(name);
    // Only show suggestions when the query actually narrowed down from the full catalog
    if (ranked.isEmpty || ranked.length >= BusinessTypeCatalog.allTypes.length) {
      return const [];
    }
    return ranked.take(3).toList();
  }

  Future<void> _showRegisterBusinessTypePicker() async {
    String? selectedGroup;
    String query = '';
    final searchCtrl = TextEditingController();
    const brandGreen = Color(0xFF44CF6C);
    final currentSelectedItem = _regBusinessTypeId != null
        ? BusinessTypeCatalog.findById(_regBusinessTypeId)
        : null;

    await showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bool isSearching = query.trim().isNotEmpty;
          final bool showCategoryGrid = !isSearching && selectedGroup == null;
          final items = isSearching
              ? BusinessTypeCatalog.searchRanked(query, categoryGroup: 'all')
              : (selectedGroup != null
                  ? BusinessTypeCatalog.searchRanked('', categoryGroup: selectedGroup!)
                  : const <BusinessTypeItem>[]);
          final maxH = MediaQuery.of(ctx).size.height * 0.80;

          return SizedBox(
            height: maxH,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                    child: Row(
                      children: [
                        if (!showCategoryGrid && !isSearching) ...[
                          IconButton(
                            onPressed: () => setModalState(() => selectedGroup = null),
                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01, color: Colors.white, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          ),
                          const SizedBox(width: 4),
                        ] else
                          const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            showCategoryGrid
                                ? 'business_type.step_choose_category'.tr()
                                : (selectedGroup != null && !isSearching
                                    ? 'business_type.categories.$selectedGroup'.tr()
                                    : 'business_type.register_picker_title'.tr()),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white60, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: searchCtrl,
                      onChanged: (v) => setModalState(() => query = v),
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'business_type.search_hint'.tr(),
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                        prefixIcon: const SizedBox(
                          width: 42,
                          height: 42,
                          child: Center(
                            child: HugeIcon(icon: HugeIcons.strokeRoundedSearch01, color: Colors.white54, size: 18),
                          ),
                        ),
                        prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                        suffixIcon: query.isNotEmpty
                            ? IconButton(
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: Colors.white54, size: 18),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setModalState(() => query = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: const Color(0xFF0B0E1A).withValues(alpha: 0.40),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.20)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.20)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: brandGreen, width: 1.4),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: showCategoryGrid
                        ? GridView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: 1.48,
                            ),
                            itemCount: BusinessTypeCatalog.mainCategories.length,
                            itemBuilder: (_, idx) {
                              final cat = BusinessTypeCatalog.mainCategories[idx];
                              final count = BusinessTypeCatalog.countForCategory(cat);
                              final hasActive = currentSelectedItem?.categoryGroup == cat;
                              return InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => setModalState(() => selectedGroup = cat),
                                child: Container(
                                  padding: const EdgeInsets.all(13),
                                  decoration: BoxDecoration(
                                    color: hasActive
                                        ? brandGreen.withValues(alpha: 0.16)
                                        : const Color(0xFF0B0E1A).withValues(alpha: 0.40),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: hasActive
                                          ? brandGreen
                                          : Colors.white.withValues(alpha: 0.20),
                                      width: hasActive ? 1.3 : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Image.asset(
                                            BusinessTypeCatalog.categoryClayAsset(cat),
                                            width: 36,
                                            height: 36,
                                            fit: BoxFit.contain,
                                          ),
                                          const Spacer(),
                                          HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01,
                                            color: Colors.white.withValues(alpha: 0.35),
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'business_type.categories.$cat'.tr(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'business_type.types_count'.tr(args: ['$count']),
                                            style: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          )
                        : items.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'business_type.no_results_title'.tr(),
                                    style: const TextStyle(color: Colors.white54, fontSize: 13),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                                itemCount: items.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  final item = items[idx];
                                  final selected = _regBusinessTypeId == item.id;
                                  final catColor = BusinessTypeCatalog.categoryColor(item.categoryGroup);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      setState(() => _regBusinessTypeId = item.id);
                                      Navigator.of(ctx).pop();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? brandGreen.withValues(alpha: 0.14)
                                            : Colors.white.withValues(alpha: 0.04),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: selected
                                              ? brandGreen
                                              : Colors.white.withValues(alpha: 0.09),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? brandGreen.withValues(alpha: 0.22)
                                                  : catColor.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Center(
                                              child: HugeIcon(
                                                icon: item.icon,
                                                color: selected ? brandGreen : catColor,
                                                size: 19,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.nameKey.tr(),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  item.descKey.tr(),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white54,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (selected)
                                            const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                                              color: brandGreen,
                                              size: 20,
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
          );
        },
      ),
    );
    searchCtrl.dispose();
  }

  Widget _buildRegisterBusinessTypeField(BuildContext context) {
    final selectedItem = _regBusinessTypeId != null
        ? BusinessTypeCatalog.findById(_regBusinessTypeId)
        : null;
    final suggestions = _smartSuggestionsForName();
    const brandGreen = Color(0xFF44CF6C);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'business_type.register_field_label'.tr(),
          style: GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: _showRegisterBusinessTypePicker,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selectedItem != null
                    ? brandGreen.withValues(alpha: 0.55)
                    : Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: Row(
              children: [
                if (selectedItem != null)
                  HugeIcon(icon: selectedItem.icon, color: brandGreen, size: 18)
                else
                  const HugeIcon(icon: HugeIcons.strokeRoundedLayoutGrid, color: textSecondary, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    selectedItem != null
                        ? selectedItem.nameKey.tr()
                        : 'business_type.register_field_hint'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      color: selectedItem != null ? textPrimary : textSecondary.withValues(alpha: 0.7),
                      fontSize: 13.5,
                      fontWeight: selectedItem != null ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                const HugeIcon(icon: HugeIcons.strokeRoundedArrowDown01, color: textSecondary, size: 19),
              ],
            ),
          ),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'business_type.register_suggestions_label'.tr(),
            style: GoogleFonts.inter(
              fontSize: 10.5,
              color: textSecondary.withValues(alpha: 0.8),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: suggestions.map((item) {
              final active = _regBusinessTypeId == item.id;
              return GestureDetector(
                onTap: () => setState(() => _regBusinessTypeId = item.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: active
                        ? brandGreen.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(
                      color: active ? brandGreen : Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(
                        icon: item.icon,
                        color: active ? brandGreen : Colors.white70,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          item.nameKey.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: active ? brandGreen : Colors.white,
                            fontSize: 11.5,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 2. THE REGISTER CARD (Business Name, Business Type, Email, Password)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildRegisterCard(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('register_card'),
      child: _buildCardShell(
        child: _regSuccess
            ? _buildRegisterSuccessView()
            : Form(
                key: _regFormKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'auth.signup_title'.tr().toUpperCase(),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'auth.signup_subtitle'.tr(),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Field 1: Business Email Address
                    Text(
                      'auth.email_label'.tr().toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                        color: textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _regEmailController,
                      style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
                      keyboardType: TextInputType.emailAddress,
                      decoration: _inputDecoration(
                        hintText: 'admin@business.com',
                        prefixIcon: HugeIcons.strokeRoundedMail01,
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Sila masukkan e-mel';
                        if (!val.contains('@')) return 'E-mel tidak sah';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),

                    // Field 3: Password
                    Text(
                      'auth.password_label'.tr().toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                        color: textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _regPasswordController,
                      obscureText: _regObscurePassword,
                      style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
                      decoration: _inputDecoration(
                        hintText: '••••••••',
                        prefixIcon: HugeIcons.strokeRoundedLockPassword,
                        isPassword: true,
                        obscure: _regObscurePassword,
                        onToggle: () => setState(() => _regObscurePassword = !_regObscurePassword),
                      ),
                      validator: (val) {
                        if (val == null || val.isEmpty) return 'auth.val_enter_password'.tr();
                        if (!PasswordRequirements.isValid(val)) {
                          return 'auth.pw_requirements_error'.tr();
                        }
                        return null;
                      },
                    ),
                    PasswordStrengthChecklist(controller: _regPasswordController),
                    const SizedBox(height: 24),

                    // Error Message
                    if (_error != null && _error!.isNotEmpty)
                      _buildErrorBanner(_error!),

                    // Submit Button
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _handleRegister,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentBlue,
                          foregroundColor: Colors.white,
                          elevation: 8,
                          shadowColor: accentBlue.withValues(alpha: 0.4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                          ),
                        ),
                        child: _loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'auth.signup_button'.tr().toUpperCase(),
                                style: GoogleFonts.outfit(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2.0,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    _buildDivider(),
                    const SizedBox(height: 12),

                    // Google Button ONLY (Single full-width button)
                    _buildGoogleButton(),
                    const SizedBox(height: 18),

                    // Footer: Switch to Login
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${'auth.have_account'.tr()} ',
                          style: GoogleFonts.inter(fontSize: 12.5, color: textSecondary),
                        ),
                        GestureDetector(
                          onTap: () => _switchMode(AuthScreenMode.login),
                          child: Text(
                            'auth.sign_in_link'.tr(),
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: accentBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildRegisterSuccessView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF44CF6C).withValues(alpha: 0.15),
              border: Border.all(color: const Color(0xFF44CF6C).withValues(alpha: 0.4)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: Color(0xFF44CF6C),
                size: 30,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Account Created!',
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Your business account has been registered. Please check ${_regEmailController.text.trim()} to verify your email.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 48,
          child: ElevatedButton(
            onPressed: () {
              _switchMode(AuthScreenMode.login);
              setState(() => _regSuccess = false);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: accentBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
            ),
            child: Text(
              'auth.proceed_sign_in'.tr(),
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.0,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 3. THE FORGOT PASSWORD CARD
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildForgotPasswordCard(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('forgot_card'),
      child: _buildCardShell(
        child: _forgotEmailSent ? _buildForgotSuccessView() : _buildForgotFormView(),
      ),
    );
  }

  Widget _buildForgotFormView() {
    return Form(
      key: _forgotFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accentBlue.withValues(alpha: 0.12),
                border: Border.all(color: accentBlue.withValues(alpha: 0.35)),
              ),
              child: const Center(
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedLockPassword,
                  color: accentBlue,
                  size: 24,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'PULIHKAN AKAUN',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Lupa e-mel atau kata laluan? Masukkan e-mel atau no. telefon berdaftar untuk pulihkan akaun.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),

          // Mode Selector: Email vs Phone
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _forgotMode = 'email';
                        _error = null;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _forgotMode == 'email' ? accentBlue : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                      'Guna E-mel',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: _forgotMode == 'email' ? FontWeight.w700 : FontWeight.w500,
                          color: _forgotMode == 'email' ? Colors.white : textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _forgotMode = 'phone';
                        _error = null;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _forgotMode == 'phone' ? const Color(0xFF10B981) : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                      'No. Telefon (Lupa E-mel)',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: _forgotMode == 'phone' ? FontWeight.w700 : FontWeight.w500,
                          color: _forgotMode == 'phone' ? Colors.white : textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Field Label
          Text(
            _forgotMode == 'phone' ? 'NOMBOR TELEFON BERDAFTAR' : 'auth.email_label'.tr().toUpperCase(),
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          if (_forgotMode == 'phone')
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
              child: Row(
                children: [
                  Builder(
                    builder: (btnCtx) => InkWell(
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(12),
                      ),
                      onTap: () async {
                        FocusScope.of(context).unfocus();
                        final picked = await showGlassDropdownMenu<String>(
                          context: context,
                          anchorContext: btnCtx,
                          items: _countryCodes,
                          labelBuilder: (c) => c,
                          selectedValue: _forgotCountryCode,
                          menuWidth: 112,
                          maxHeight: 220,
                        );
                        if (picked != null && mounted) {
                          setState(() => _forgotCountryCode = picked);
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
                              _forgotCountryCode,
                              style: GoogleFonts.inter(
                                color: textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const HugeIcon(
                              icon: HugeIcons.strokeRoundedArrowDown01,
                              color: textSecondary,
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
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                  Expanded(
                    child: TextFormField(
                      controller: _forgotPhoneController,
                      style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9\s-]')),
                        LengthLimitingTextInputFormatter(15),
                      ],
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '12 345 6789',
                        hintStyle: GoogleFonts.inter(
                          color: Colors.white.withValues(alpha: 0.3),
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'quick_setup.error_phone'.tr();
                        }
                        final digits = val.replaceAll(RegExp(r'[^0-9]'), '');
                        final norm = digits.startsWith('0')
                            ? digits.substring(1)
                            : digits;
                        if (norm.length < 8) {
                          return 'quick_setup.error_phone'.tr();
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            )
          else
            TextFormField(
              controller: _forgotInputController,
              style: GoogleFonts.inter(color: textPrimary, fontSize: 13.5),
              keyboardType: TextInputType.emailAddress,
              decoration: _inputDecoration(
                hintText: 'admin@business.com',
                prefixIcon: HugeIcons.strokeRoundedMail01,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'auth.val_enter_email'.tr();
                }
                if (!val.contains('@')) {
                  return 'auth.val_valid_email'.tr();
                }
                return null;
              },
            ),
          if (_forgotMode == 'phone')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
              'Kami akan mencari e-mel akaun anda dan menghantar pautan reset kata laluan secara percuma ke e-mel tersebut.',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: const Color(0xFF10B981),
                  height: 1.35,
                ),
              ),
            ),
          const SizedBox(height: 20),

          // Error Message
          if (_error != null && _error!.isNotEmpty)
            _buildErrorBanner(_error!),

          // Submit Button
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: _loading ? null : _handleForgotPassword,
              style: ElevatedButton.styleFrom(
                backgroundColor: _forgotMode == 'phone' ? const Color(0xFF10B981) : accentBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              child: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      _forgotMode == 'phone' ? 'CARI AKAUN & RESET' : 'SEND RESET LINK',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 18),

          // Back to Login Link
          Center(
            child: GestureDetector(
              onTap: () => _switchMode(AuthScreenMode.login),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01, size: 14, color: textSecondary),
                  const SizedBox(width: 6),
                  Text(
                    'auth.back_to_login'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForgotSuccessView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF44CF6C).withValues(alpha: 0.15),
              border: Border.all(color: const Color(0xFF44CF6C).withValues(alpha: 0.4)),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: Color(0xFF44CF6C),
                size: 30,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _forgotMode == 'phone' ? 'Akaun Dijumpai!' : 'Pautan Telah Dihantar!',
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF44CF6C).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF44CF6C).withValues(alpha: 0.25)),
          ),
          child: Column(
            children: [
              Text(
                'E-MEL BERDAFTAR ANDA',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: const Color(0xFF44CF6C),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _recoveredMaskedEmail ?? _forgotInputController.text.trim(),
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Pautan penetapan semula kata laluan telah dihantar secara automatik ke alamat e-mel di atas. Sila semak peti masuk anda sekarang.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 48,
          child: ElevatedButton(
            onPressed: () {
              _switchMode(AuthScreenMode.login);
              setState(() => _forgotEmailSent = false);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: accentBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
            ),
            child: Text(
              'auth.back_to_login'.tr().toUpperCase(),
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.0,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // CARD SHELL & REUSABLE DECORATIONS
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildCardShell({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 35, sigmaY: 35),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.2),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 70,
                offset: const Offset(0, 25),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 26),
          child: child,
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    List<List<dynamic>>? prefixIcon,
    bool isPassword = false,
    bool obscure = false,
    VoidCallback? onToggle,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: GoogleFonts.inter(
        color: Colors.white.withValues(alpha: 0.3),
        fontSize: 13,
      ),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      prefixIcon: prefixIcon != null
          ? SizedBox(
              width: 42,
              height: 42,
              child: Center(
                child: HugeIcon(icon: prefixIcon, color: textSecondary, size: 18),
              ),
            )
          : null,
      prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 42),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      suffixIcon: isPassword
          ? IconButton(
              icon: HugeIcon(icon: obscure ? HugeIcons.strokeRoundedViewOff : HugeIcons.strokeRoundedView,
                color: textSecondary,
                size: 18,
              ),
              onPressed: onToggle,
            )
          : null,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: accentBlue, width: 1.5),
      ),
    );
  }

  Widget _buildDivider() {
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: Colors.white.withValues(alpha: 0.1))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'or',
            style: GoogleFonts.inter(
              color: textSecondary.withValues(alpha: 0.6),
              fontSize: 11,
            ),
          ),
        ),
        Expanded(child: Container(height: 1, color: Colors.white.withValues(alpha: 0.1))),
      ],
    );
  }

  Widget _buildGoogleButton() {
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        onPressed: _loading ? null : _handleGoogleLogin,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          backgroundColor: Colors.white.withValues(alpha: 0.04),
          side: BorderSide(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Image.asset(
              'assets/google_logo.png',
              width: 18,
              height: 18,
            ),
            const SizedBox(width: 10),
            Text(
              'auth.continue_google'.tr(),
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
