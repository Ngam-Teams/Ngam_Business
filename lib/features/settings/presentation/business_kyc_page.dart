import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_toast.dart';

/// Halaman pengesahan identiti (KYC) peniaga: Individu (IC) atau Berdaftar SSM.
/// Dokumen disimpan dalam bucket PERIBADI `kyc-documents` (folder = auth.uid()).
class BusinessKycPage extends StatefulWidget {
  final String businessId;
  const BusinessKycPage({super.key, required this.businessId});

  @override
  State<BusinessKycPage> createState() => _BusinessKycPageState();
}

class _KycDoc {
  Uint8List? bytes;
  String? name;
  String? mime;
  String? existingPath;
}

class _BusinessKycPageState extends State<BusinessKycPage> {
  final _client = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _icCtrl = TextEditingController();
  final _ssmCtrl = TextEditingController();
  final _licenceCtrl = TextEditingController();
  bool _consent = false;

  String _entity = 'individual';
  String _status = 'none';
  String? _rejectReason;
  bool _loading = true;
  bool _saving = false;

  final _icFront = _KycDoc();
  final _icBack = _KycDoc();
  final _ssmCert = _KycDoc();

  static const _accent = Color(0xFF8B5CF6);
  static const _gold = Color(0xFFFFC400);

  bool get _locked => _status == 'verified';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _icCtrl.dispose();
    _ssmCtrl.dispose();
    _licenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final row = await _client
          .from('business_kyc')
          .select()
          .eq('business_id', widget.businessId)
          .maybeSingle();
      if (row != null) {
        _entity = row['entity_type'] ?? 'individual';
        _status = row['status'] ?? 'pending';
        _rejectReason = row['reject_reason'];
        _nameCtrl.text = row['owner_full_name'] ?? '';
        _icCtrl.text = row['ic_number'] ?? '';
        _ssmCtrl.text = row['ssm_number'] ?? '';
        _licenceCtrl.text = row['licence_no'] ?? '';
        _consent = row['consent_at'] != null;
        _icFront.existingPath = row['ic_front_path'];
        _icBack.existingPath = row['ic_back_path'];
        _ssmCert.existingPath = row['ssm_cert_path'];
      }
    } catch (e) {
      debugPrint('KYC load error: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pick(_KycDoc doc, {bool camera = false}) async {
    if (_locked) return;
    final f = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      if (mounted) showGlassToast(context, 'kyc.file_too_large'.tr(), isError: true);
      return;
    }
    final lower = f.name.toLowerCase();
    setState(() {
      doc.bytes = bytes;
      doc.name = f.name;
      doc.mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    });
  }

  Future<String?> _upload(_KycDoc doc, String tag) async {
    if (doc.bytes == null) return doc.existingPath;
    final uid = _client.auth.currentUser!.id;
    final ext = doc.mime == 'image/png' ? 'png' : (doc.mime == 'image/webp' ? 'webp' : 'jpg');
    final path = '$uid/${widget.businessId}/${tag}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _client.storage.from('kyc-documents').uploadBinary(
          path,
          doc.bytes!,
          fileOptions: FileOptions(contentType: doc.mime, upsert: false),
        );
    return path;
  }

  bool _hasDoc(_KycDoc d) => d.bytes != null || (d.existingPath ?? '').isNotEmpty;

  Future<void> _submit() async {
    if (_locked) return;
    if (!_formKey.currentState!.validate()) return;
    final isSsm = _entity == 'ssm';
    if (!_consent) {
      showGlassToast(context, 'kyc.consent_required'.tr(), isError: true);
      return;
    }
    final missing = isSsm
        ? !_hasDoc(_ssmCert) || !_hasDoc(_icFront)
        : (!_hasDoc(_icFront) || !_hasDoc(_icBack));
    if (missing) {
      showGlassToast(context, 'kyc.docs_required'.tr(), isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final uid = _client.auth.currentUser!.id;
      final front = await _upload(_icFront, 'ic_front');
      final back = isSsm ? null : await _upload(_icBack, 'ic_back');
      final ssm = isSsm ? await _upload(_ssmCert, 'ssm') : null;
      await _client.from('business_kyc').upsert({
        'business_id': widget.businessId,
        'owner_user_id': uid,
        'entity_type': _entity,
        'owner_full_name': _nameCtrl.text.trim(),
        'ic_number': _icCtrl.text.trim(),
        'ssm_number': isSsm ? _ssmCtrl.text.trim() : null,
        'licence_no': _licenceCtrl.text.trim().isEmpty ? null : _licenceCtrl.text.trim(),
        'consent_at': DateTime.now().toUtc().toIso8601String(),
        'ic_front_path': front,
        'ic_back_path': back,
        'selfie_path': null,
        'ssm_cert_path': ssm,
      }, onConflict: 'business_id');
      if (!mounted) return;
      showGlassToast(context, 'kyc.submit_success'.tr());
      await _load();
    } catch (e) {
      debugPrint('KYC submit error: $e');
      if (mounted) showGlassToast(context, '${'kyc.submit_error'.tr()} ($e)', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: HugeIcon(
            icon: HugeIcons.strokeRoundedArrowLeft01,
            color: NgamSurfaceTokens.textPrimary(isDark),
            size: 22,
          ),
        ),
        title: Text(
          'kyc.title'.tr(),
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _accent))
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_status != 'none') ...[
                      _statusBanner(isDark),
                      const SizedBox(height: 16),
                    ],
                    _privacyBanner(isDark),
                    const SizedBox(height: 18),
                    _entitySelector(isDark),
                    const SizedBox(height: 18),
                    _field(
                      _nameCtrl,
                      'kyc.full_name'.tr(),
                      'kyc.full_name_hint'.tr(),
                      icon: HugeIcons.strokeRoundedUser,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 14),
                    _field(
                      _icCtrl,
                      'kyc.ic_number'.tr(),
                      '900101-10-1234',
                      icon: HugeIcons.strokeRoundedIdentityCard,
                      isDark: isDark,
                      keyboard: TextInputType.number,
                      validator: (v) {
                        final t = (v ?? '').replaceAll('-', '').trim();
                        if (!RegExp(r'^\d{12}$').hasMatch(t)) return 'kyc.ic_invalid'.tr();
                        return null;
                      },
                    ),
                    if (_entity == 'ssm') ...[
                      const SizedBox(height: 14),
                      _field(
                        _ssmCtrl,
                        'kyc.ssm_number'.tr(),
                        'kyc.ssm_hint'.tr(),
                        icon: HugeIcons.strokeRoundedBuilding03,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 18),
                      _docFrameCard(
                        label: 'kyc.doc_ssm'.tr(),
                        doc: _ssmCert,
                        icon: HugeIcons.strokeRoundedFile02,
                        aspectRatio: 1.45,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 14),
                      _docFrameCard(
                        label: 'kyc.doc_ic_front'.tr(),
                        doc: _icFront,
                        icon: HugeIcons.strokeRoundedIdentityCard,
                        aspectRatio: 1.586,
                        isDark: isDark,
                      ),
                    ] else ...[
                      const SizedBox(height: 18),
                      _docFrameCard(
                        label: 'kyc.doc_ic_front'.tr(),
                        doc: _icFront,
                        icon: HugeIcons.strokeRoundedIdentityCard,
                        aspectRatio: 1.586,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 14),
                      _docFrameCard(
                        label: 'kyc.doc_ic_back'.tr(),
                        doc: _icBack,
                        icon: HugeIcons.strokeRoundedCreditCard,
                        aspectRatio: 1.586,
                        isDark: isDark,
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _licenceCtrl,
                      enabled: !_locked,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'kyc.licence_no'.tr(),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                        hintText: 'kyc.licence_hint'.tr(),
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(13),
                          child: HugeIcon(
                            icon: HugeIcons.strokeRoundedCertificate01,
                            color: NgamSurfaceTokens.iconMuted(isDark),
                            size: 19,
                          ),
                        ),
                        filled: true,
                        fillColor: NgamSurfaceTokens.cardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _accent, width: 1.4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _locked ? null : () => setState(() => _consent = !_consent),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.cardBg(isDark),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _consent
                                ? _accent.withValues(alpha: 0.5)
                                : NgamSurfaceTokens.border(isDark),
                          ),
                          boxShadow: isDark
                              ? null
                              : [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              margin: const EdgeInsets.only(top: 1),
                              decoration: BoxDecoration(
                                color: _consent ? _accent : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _consent ? _accent : NgamSurfaceTokens.borderStrong(isDark),
                                  width: 1.5,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: _consent
                                  ? const HugeIcon(icon: HugeIcons.strokeRoundedTick02, color: Colors.white, size: 14)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'kyc.consent'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12.5,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: (_saving || _locked) ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _gold,
                          disabledBackgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.08),
                          foregroundColor: Colors.black,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const HugeIcon(icon: HugeIcons.strokeRoundedSecurityCheck, color: Colors.black, size: 19),
                                  const SizedBox(width: 8),
                                  Text(
                                    'kyc.submit'.tr(),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _statusBanner(bool isDark) {
    final pendingColor = NgamSurfaceTokens.readableAccent(const Color(0xFFFBBF24), isDark);
    final verifiedColor = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final map = {
      'pending': (pendingColor, HugeIcons.strokeRoundedClock01, 'kyc.status_pending'.tr()),
      'verified': (verifiedColor, HugeIcons.strokeRoundedCheckmarkBadge01, 'kyc.status_verified'.tr()),
      'rejected': (Colors.redAccent, HugeIcons.strokeRoundedAlert02, 'kyc.status_rejected'.tr()),
    };
    final s = map[_status] ?? map['pending']!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: s.$1.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: s.$1.withValues(alpha: isDark ? 0.45 : 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HugeIcon(icon: s.$2, color: s.$1, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.$3, style: TextStyle(color: s.$1, fontWeight: FontWeight.w800, fontSize: 13.5)),
                if (_status == 'rejected' && (_rejectReason ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _rejectReason!,
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _privacyBanner(bool isDark) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              _accent.withValues(alpha: isDark ? 0.16 : 0.10),
              const Color(0xFF10B981).withValues(alpha: isDark ? 0.08 : 0.06),
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _accent.withValues(alpha: isDark ? 0.28 : 0.22)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: isDark ? 0.2 : 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedShieldKey,
                color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'kyc.privacy_note'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12.2,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _entitySelector(bool isDark) => Row(
        children: [
          for (final entry in [
            ('individual', 'kyc.entity_individual'.tr(), HugeIcons.strokeRoundedUser),
            ('ssm', 'kyc.entity_ssm'.tr(), HugeIcons.strokeRoundedStore01),
          ])
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: entry.$1 == 'individual' ? 10 : 0),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _locked ? null : () => setState(() => _entity = entry.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 10),
                    decoration: BoxDecoration(
                      color: _entity == entry.$1
                          ? _accent.withValues(alpha: isDark ? 0.2 : 0.12)
                          : NgamSurfaceTokens.cardBg(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _entity == entry.$1 ? _accent : NgamSurfaceTokens.border(isDark),
                        width: _entity == entry.$1 ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        HugeIcon(
                          icon: entry.$3,
                          color: _entity == entry.$1
                              ? (isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED))
                              : NgamSurfaceTokens.iconMuted(isDark),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            entry.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _entity == entry.$1
                                  ? (isDark ? Colors.white : const Color(0xFF7C3AED))
                                  : NgamSurfaceTokens.textSecondary(isDark),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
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
      );

  Widget _field(
    TextEditingController c,
    String label,
    String hint, {
    required List<List<dynamic>> icon,
    required bool isDark,
    TextInputType? keyboard,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: c,
      enabled: !_locked,
      keyboardType: keyboard,
      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
      decoration: InputDecoration(
        labelText: '$label *',
        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
        hintText: hint,
        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
        prefixIcon: Padding(
          padding: const EdgeInsets.all(13),
          child: HugeIcon(icon: icon, color: NgamSurfaceTokens.iconMuted(isDark), size: 19),
        ),
        filled: true,
        fillColor: NgamSurfaceTokens.cardBg(isDark),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _accent, width: 1.4),
        ),
      ),
      validator: validator ?? (v) => (v ?? '').trim().isEmpty ? 'kyc.required'.tr() : null,
    );
  }

  Widget _docFrameCard({
    required String label,
    required _KycDoc doc,
    required List<List<dynamic>> icon,
    required double aspectRatio,
    required bool isDark,
  }) {
    final has = _hasDoc(doc);
    final okColor = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final accentTint = isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: has ? okColor.withValues(alpha: 0.45) : NgamSurfaceTokens.border(isDark),
        ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(
                icon: has ? HugeIcons.strokeRoundedCheckmarkCircle02 : icon,
                color: has ? okColor : accentTint,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$label *',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
              if (has)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: okColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'kyc.uploaded'.tr(),
                    style: TextStyle(color: okColor, fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // Standard KYC ID Frame Guide (MyKad 1.586:1 ratio with corner brackets)
          GestureDetector(
            onTap: _locked ? null : () => _pick(doc, camera: false),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: isDark ? const Color(0xFF0E0F1D) : NgamSurfaceTokens.subCardBg(isDark),
                    ),
                    if (doc.bytes != null)
                      Image.memory(doc.bytes!, fit: BoxFit.cover, cacheWidth: 720)
                    else
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: has ? HugeIcons.strokeRoundedCheckmarkBadge01 : icon,
                            color: has ? okColor : NgamSurfaceTokens.textMuted(isDark),
                            size: 38,
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              has ? 'kyc.uploaded'.tr() : 'kyc.frame_guide_hint'.tr(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: has ? okColor : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    // Corner bracket guide overlay
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _KycFramePainter(
                          color: has
                              ? okColor.withValues(alpha: 0.85)
                              : _accent.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!_locked) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(doc, camera: true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white : const Color(0xFF7C3AED),
                      side: BorderSide(color: _accent.withValues(alpha: 0.45)),
                      backgroundColor: _accent.withValues(alpha: isDark ? 0.12 : 0.08),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: HugeIcon(icon: HugeIcons.strokeRoundedCamera01, color: accentTint, size: 17),
                    label: Text('kyc.pick_camera'.tr(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(doc, camera: false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NgamSurfaceTokens.textPrimary(isDark),
                      side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                      backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedImage02,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 17,
                    ),
                    label: Text('kyc.pick_gallery'.tr(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Paints clean corner brackets inside the KYC document frame guide.
class _KycFramePainter extends CustomPainter {
  final Color color;
  const _KycFramePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const inset = 12.0;
    const len = 22.0;
    final l = inset;
    final t = inset;
    final r = size.width - inset;
    final b = size.height - inset;

    // Top-left
    canvas.drawPath(Path()..moveTo(l, t + len)..lineTo(l, t)..lineTo(l + len, t), paint);
    // Top-right
    canvas.drawPath(Path()..moveTo(r - len, t)..lineTo(r, t)..lineTo(r, t + len), paint);
    // Bottom-left
    canvas.drawPath(Path()..moveTo(l, b - len)..lineTo(l, b)..lineTo(l + len, b), paint);
    // Bottom-right
    canvas.drawPath(Path()..moveTo(r - len, b)..lineTo(r, b)..lineTo(r, b - len), paint);
  }

  @override
  bool shouldRepaint(covariant _KycFramePainter oldDelegate) => oldDelegate.color != color;
}
