import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/pwa_theme_bridge.dart';
import '../data/auth_service.dart';
import '../../../widgets/glass_popover_menu.dart';
import '../../../widgets/ngam_aurora_auth_shell.dart';
import '../../../widgets/password_strength_checklist.dart';

// =============================================================================
// Ngam Business — Unified Aurora Auth Portal (2-Column Desktop + Mobile)
// Full Light & Dark parity, real assets/app.png logo, zero-lag Aurora canvas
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
  final _regEmailController = TextEditingController();
  final _regPasswordController = TextEditingController();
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

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;
    applyAppThemeOverlay(_isDark);
    AppUpdateService.getAppVersion();
    AppUpdateService.checkForUpdate();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );
    _fadeController.forward();

    // If session is already signed in at AAL1 awaiting 2FA, prompt immediately.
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
    if (lower.contains('email not confirmed') ||
        lower.contains('email_not_confirmed')) {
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
    if (lower.contains('password should be at least') ||
        lower.contains('weak_password')) {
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
        .replaceAll(RegExp(r'^(AuthApiException|AuthException|Exception):\s*'),
            '')
        .replaceAll(RegExp(r',\s*statusCode:\s*\d+.*$'), '')
        .trim();

    return cleanStr.isNotEmpty
        ? cleanStr
        : 'Log masuk gagal. Sila semak maklumat anda dan cuba lagi.';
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
      final palette = NgamAuthPalette(_isDark);

      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: palette.cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: palette.cardBorder),
            ),
            title: Row(
              children: [
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedSecurityCheck,
                  color: NgamAuthPalette.accentBlue,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pengesahan 2FA',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Masukkan kod 6-digit daripada aplikasi Google Authenticator / TOTP anda untuk meneruskan log masuk.',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 8,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '000000',
                    hintStyle:
                        TextStyle(color: palette.textMuted, letterSpacing: 8),
                    filled: true,
                    fillColor: palette.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: palette.inputBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide:
                          const BorderSide(color: NgamAuthPalette.accentBlue),
                    ),
                  ),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogError!,
                    style: const TextStyle(
                      color: NgamAuthPalette.errorRed,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: verifying ? null : () => Navigator.pop(ctx, false),
                child: Text('Batal',
                    style: TextStyle(color: palette.textSecondary)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: NgamAuthPalette.accentBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: verifying
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim();
                        if (code.length != 6) {
                          setDialogState(() => dialogError =
                              'Sila masukkan 6 digit kod pengesahan.');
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
                              dialogError =
                                  'Kod tidak sah atau telah tamat tempoh. Sila cuba lagi.';
                            });
                          }
                        }
                      },
                child: verifying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Sahkan',
                        style: TextStyle(fontWeight: FontWeight.bold)),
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
          _recoveredMaskedEmail =
              res['masked_email']?.toString() ?? targetEmail;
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
              _error = res['message']?.toString() ??
                  'Tiada akaun dijumpai untuk nombor telefon ini.';
              _loading = false;
            });
          }
        }
      } else {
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
    final palette = NgamAuthPalette(_isDark);

    return Scaffold(
      backgroundColor: palette.scaffoldBg,
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: NgamAuroraAuthShell(
          isDark: _isDark,
          productPill: 'auth.product_pill'.tr(),
          pillAccent: const Color(0xFF0EA5E9),
          heroTitle: 'auth.hero_title'.tr(),
          heroSubtitle: 'auth.portal_tagline'.tr(),
          features: [
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedStore01,
              text: 'auth.hero_bullet_1'.tr(),
            ),
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedInvoice01,
              text: 'auth.hero_bullet_2'.tr(),
            ),
            NgamAuthFeatureItem(
              icon: HugeIcons.strokeRoundedChartHistogram,
              text: 'auth.hero_bullet_3'.tr(),
            ),
          ],
          copyrightText: 'auth.portal_copyright'.tr(),
          onToggleLanguage: () {
            final newLocale = context.locale.languageCode == 'en'
                ? const Locale('ms')
                : const Locale('en');
            context.setLocale(newLocale);
          },
          languageTooltip: 'auth.tooltip_language'.tr(),
          onToggleTheme: () {
            setState(() => _isDark = !_isDark);
            applyAppThemeOverlay(_isDark);
          },
          themeTooltip: 'auth.tooltip_theme'.tr(),
          card: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) =>
                FadeTransition(opacity: anim, child: child),
            child: _buildActiveCard(context, palette),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveCard(BuildContext context, NgamAuthPalette palette) {
    switch (_currentMode) {
      case AuthScreenMode.register:
        return _buildRegisterCard(context, palette);
      case AuthScreenMode.forgotPassword:
        return _buildForgotPasswordCard(context, palette);
      case AuthScreenMode.login:
        return _buildLoginCard(context, palette);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 1. LOGIN CARD
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildLoginCard(BuildContext context, NgamAuthPalette palette) {
    return KeyedSubtree(
      key: const ValueKey('login_card'),
      child: Form(
        key: _loginFormKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'auth.login_title'.tr(),
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'auth.login_subtitle'.tr(),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: palette.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 18),

            _fieldLabel('auth.email_label'.tr().toUpperCase(), palette),
            const SizedBox(height: 5),
            TextFormField(
              controller: _emailController,
              style: GoogleFonts.inter(color: palette.textPrimary, fontSize: 14),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: palette.inputDecoration(
                hintText: 'admin@business.com',
                prefixIcon: HugeIcons.strokeRoundedMail01,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'auth.val_enter_email'.tr();
                }
                if (!value.contains('@')) return 'auth.val_valid_email'.tr();
                return null;
              },
            ),
            const SizedBox(height: 12),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _fieldLabel('auth.password_label'.tr().toUpperCase(), palette),
                GestureDetector(
                  onTap: () => _switchMode(AuthScreenMode.forgotPassword),
                  child: Text(
                    'auth.forgot_password'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: NgamAuthPalette.accentBlue,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              style: GoogleFonts.inter(color: palette.textPrimary, fontSize: 14),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handleLogin(),
              decoration: palette.inputDecoration(
                hintText: '••••••••',
                prefixIcon: HugeIcons.strokeRoundedLockPassword,
                suffixIcon: IconButton(
                  icon: HugeIcon(
                    icon: _obscurePassword
                        ? HugeIcons.strokeRoundedViewOff
                        : HugeIcons.strokeRoundedView,
                    color: palette.textSecondary,
                    size: 18,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (value) => (value == null || value.isEmpty)
                  ? 'auth.val_enter_password'.tr()
                  : null,
            ),
            const SizedBox(height: 18),

            if (_error != null && _error!.isNotEmpty)
              _buildErrorBanner(_error!),

            _primaryButton(
              label: 'auth.login_button'.tr(),
              isLoading: _loading,
              onPressed: _handleLogin,
            ),
            const SizedBox(height: 12),

            _buildDivider(palette),
            const SizedBox(height: 11),

            _buildGoogleButton(palette),
            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${'auth.no_account'.tr()} ',
                  style: GoogleFonts.inter(
                      fontSize: 12.5, color: palette.textSecondary),
                ),
                GestureDetector(
                  onTap: () => _switchMode(AuthScreenMode.register),
                  child: Text(
                    'auth.sign_up_link'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: NgamAuthPalette.accentBlue,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 2. REGISTER CARD
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildRegisterCard(BuildContext context, NgamAuthPalette palette) {
    return KeyedSubtree(
      key: const ValueKey('register_card'),
      child: _regSuccess
          ? _buildRegisterSuccessView(palette)
          : Form(
              key: _regFormKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'auth.signup_title'.tr(),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'auth.signup_subtitle'.tr(),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: palette.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 22),

                  _fieldLabel('auth.email_label'.tr().toUpperCase(), palette),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _regEmailController,
                    style: GoogleFonts.inter(
                        color: palette.textPrimary, fontSize: 14),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: palette.inputDecoration(
                      hintText: 'admin@business.com',
                      prefixIcon: HugeIcons.strokeRoundedMail01,
                    ),
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return 'auth.val_enter_email'.tr();
                      }
                      if (!val.contains('@')) return 'auth.val_valid_email'.tr();
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  _fieldLabel(
                      'auth.password_label'.tr().toUpperCase(), palette),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _regPasswordController,
                    obscureText: _regObscurePassword,
                    style: GoogleFonts.inter(
                        color: palette.textPrimary, fontSize: 14),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _handleRegister(),
                    decoration: palette.inputDecoration(
                      hintText: '••••••••',
                      prefixIcon: HugeIcons.strokeRoundedLockPassword,
                      suffixIcon: IconButton(
                        icon: HugeIcon(
                          icon: _regObscurePassword
                              ? HugeIcons.strokeRoundedViewOff
                              : HugeIcons.strokeRoundedView,
                          color: palette.textSecondary,
                          size: 18,
                        ),
                        onPressed: () => setState(
                            () => _regObscurePassword = !_regObscurePassword),
                      ),
                    ),
                    validator: (val) {
                      if (val == null || val.isEmpty) {
                        return 'auth.val_enter_password'.tr();
                      }
                      if (!PasswordRequirements.isValid(val)) {
                        return 'auth.pw_requirements_error'.tr();
                      }
                      return null;
                    },
                  ),
                  PasswordStrengthChecklist(controller: _regPasswordController),
                  const SizedBox(height: 22),

                  if (_error != null && _error!.isNotEmpty)
                    _buildErrorBanner(_error!),

                  _primaryButton(
                    label: 'auth.signup_button'.tr(),
                    isLoading: _loading,
                    onPressed: _handleRegister,
                  ),
                  const SizedBox(height: 16),

                  _buildDivider(palette),
                  const SizedBox(height: 14),
                  _buildGoogleButton(palette),
                  const SizedBox(height: 18),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${'auth.have_account'.tr()} ',
                        style: GoogleFonts.inter(
                            fontSize: 12.5, color: palette.textSecondary),
                      ),
                      GestureDetector(
                        onTap: () => _switchMode(AuthScreenMode.login),
                        child: Text(
                          'auth.sign_in_link'.tr(),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: NgamAuthPalette.accentBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildRegisterSuccessView(NgamAuthPalette palette) {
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
              color: NgamAuthPalette.successGreen.withValues(alpha: 0.14),
              border: Border.all(
                color: NgamAuthPalette.successGreen.withValues(alpha: 0.4),
              ),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: NgamAuthPalette.successGreen,
                size: 30,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'auth.account_created_title'.tr(),
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: palette.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'auth.account_created_desc'
              .tr(args: [_regEmailController.text.trim()]),
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 13,
            color: palette.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),
        _primaryButton(
          label: 'auth.proceed_sign_in'.tr(),
          isLoading: false,
          onPressed: () {
            _switchMode(AuthScreenMode.login);
            setState(() => _regSuccess = false);
          },
        ),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 3. FORGOT PASSWORD CARD (Email + Phone Recovery)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildForgotPasswordCard(
      BuildContext context, NgamAuthPalette palette) {
    return KeyedSubtree(
      key: const ValueKey('forgot_card'),
      child: _forgotEmailSent
          ? _buildForgotSuccessView(palette)
          : _buildForgotFormView(palette),
    );
  }

  Widget _buildForgotFormView(NgamAuthPalette palette) {
    const phoneGreen = Color(0xFF10B981);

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
                color: NgamAuthPalette.accentBlue.withValues(alpha: 0.14),
                border: Border.all(
                  color: NgamAuthPalette.accentBlue.withValues(alpha: 0.35),
                ),
              ),
              child: const Center(
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedLockPassword,
                  color: NgamAuthPalette.accentBlue,
                  size: 24,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'auth.recover_title'.tr(),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'auth.recover_subtitle'.tr(),
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: palette.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),

          // Mode Selector: Email vs Phone
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: palette.inputFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.inputBorder),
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
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _forgotMode == 'email'
                            ? NgamAuthPalette.accentBlue
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'auth.use_email'.tr(),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: _forgotMode == 'email'
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _forgotMode == 'email'
                              ? Colors.white
                              : palette.textSecondary,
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
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _forgotMode == 'phone'
                            ? phoneGreen
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'auth.use_phone_forgot_email'.tr(),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: _forgotMode == 'phone'
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _forgotMode == 'phone'
                              ? Colors.white
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _fieldLabel(
            _forgotMode == 'phone'
                ? 'auth.registered_phone_label'.tr()
                : 'auth.email_label'.tr().toUpperCase(),
            palette,
          ),
          const SizedBox(height: 6),

          if (_forgotMode == 'phone')
            Container(
              decoration: BoxDecoration(
                color: palette.inputFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.inputBorder),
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
                                color: palette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedArrowDown01,
                              color: palette.textSecondary,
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
                    color: palette.dividerColor,
                  ),
                  Expanded(
                    child: TextFormField(
                      controller: _forgotPhoneController,
                      style: GoogleFonts.inter(
                          color: palette.textPrimary, fontSize: 14),
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9\s-]')),
                        LengthLimitingTextInputFormatter(15),
                      ],
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '12 345 6789',
                        hintStyle: GoogleFonts.inter(
                          color: palette.textMuted,
                          fontSize: 13.5,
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
              style: GoogleFonts.inter(color: palette.textPrimary, fontSize: 14),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handleForgotPassword(),
              decoration: palette.inputDecoration(
                hintText: 'admin@business.com',
                prefixIcon: HugeIcons.strokeRoundedMail01,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'auth.val_enter_email'.tr();
                }
                if (!val.contains('@')) return 'auth.val_valid_email'.tr();
                return null;
              },
            ),

          if (_forgotMode == 'phone')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'auth.phone_recovery_note'.tr(),
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: phoneGreen,
                  height: 1.4,
                ),
              ),
            ),
          const SizedBox(height: 20),

          if (_error != null && _error!.isNotEmpty)
            _buildErrorBanner(_error!),

          _primaryButton(
            label: _forgotMode == 'phone'
                ? 'auth.find_account_reset'.tr()
                : 'auth.send_reset_link'.tr(),
            isLoading: _loading,
            onPressed: _handleForgotPassword,
            color: _forgotMode == 'phone'
                ? phoneGreen
                : NgamAuthPalette.accentBlue,
          ),
          const SizedBox(height: 18),

          Center(
            child: GestureDetector(
              onTap: () => _switchMode(AuthScreenMode.login),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedArrowLeft01,
                    size: 15,
                    color: palette.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'auth.back_to_login'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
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

  Widget _buildForgotSuccessView(NgamAuthPalette palette) {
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
              color: NgamAuthPalette.successGreen.withValues(alpha: 0.14),
              border: Border.all(
                color: NgamAuthPalette.successGreen.withValues(alpha: 0.4),
              ),
            ),
            child: const Center(
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                color: NgamAuthPalette.successGreen,
                size: 30,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _forgotMode == 'phone'
              ? 'auth.account_found'.tr()
              : 'auth.link_sent_title'.tr(),
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: palette.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: NgamAuthPalette.successGreen.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: NgamAuthPalette.successGreen.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            children: [
              Text(
                'auth.registered_email_label'.tr(),
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: NgamAuthPalette.successGreen,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _recoveredMaskedEmail ?? _forgotInputController.text.trim(),
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'auth.link_sent_desc'.tr(),
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 13,
            color: palette.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),
        _primaryButton(
          label: 'auth.back_to_login'.tr(),
          isLoading: false,
          onPressed: () {
            _switchMode(AuthScreenMode.login);
            setState(() => _forgotEmailSent = false);
          },
        ),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // SHARED MICRO-COMPONENTS
  // ───────────────────────────────────────────────────────────────────────────
  Widget _fieldLabel(String text, NgamAuthPalette palette) {
    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: palette.textSecondary,
      ),
    );
  }

  Widget _primaryButton({
    required String label,
    required bool isLoading,
    required VoidCallback onPressed,
    Color color = NgamAuthPalette.accentBlue,
  }) {
    return SizedBox(
      height: 46,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }

  Widget _buildErrorBanner(String error) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: NgamAuthPalette.errorRed.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: NgamAuthPalette.errorRed.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          const HugeIcon(
            icon: HugeIcons.strokeRoundedAlertCircle,
            color: NgamAuthPalette.errorRed,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: GoogleFonts.inter(
                color: NgamAuthPalette.errorRed,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider(NgamAuthPalette palette) {
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: palette.dividerColor)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'auth.or_divider'.tr(),
            style: GoogleFonts.inter(
              color: palette.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(child: Container(height: 1, color: palette.dividerColor)),
      ],
    );
  }

  Widget _buildGoogleButton(NgamAuthPalette palette) {
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: _loading ? null : _handleGoogleLogin,
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.textPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: palette.secondaryBtnBg,
          side: BorderSide(color: palette.secondaryBtnBorder, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset('assets/google_logo.png', width: 18, height: 18),
            const SizedBox(width: 10),
            Text(
              'auth.continue_google'.tr(),
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
