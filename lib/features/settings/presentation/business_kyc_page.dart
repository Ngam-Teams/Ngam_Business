import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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
  final _selfie = _KycDoc();
  final _ssmCert = _KycDoc();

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
        _selfie.existingPath = row['selfie_path'];
        _ssmCert.existingPath = row['ssm_cert_path'];
      }
    } catch (e) {
      debugPrint('KYC load error: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pick(_KycDoc doc, {bool camera = false}) async {
    if (_locked) return;
    // Tiada imageQuality: kekalkan kejelasan dokumen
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
        : (!_hasDoc(_icFront) || !_hasDoc(_icBack) || !_hasDoc(_selfie));
    if (missing) {
      showGlassToast(context, 'kyc.docs_required'.tr(), isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final uid = _client.auth.currentUser!.id;
      final front = await _upload(_icFront, 'ic_front');
      final back = isSsm ? null : await _upload(_icBack, 'ic_back');
      final selfie = isSsm ? null : await _upload(_selfie, 'selfie');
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
        'selfie_path': selfie,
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
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B14),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('kyc.title'.tr(), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _statusBanner(),
                    const SizedBox(height: 16),
                    _privacyNote(),
                    const SizedBox(height: 16),
                    _entitySelector(),
                    const SizedBox(height: 16),
                    _field(_nameCtrl, 'kyc.full_name'.tr(), 'kyc.full_name_hint'.tr()),
                    const SizedBox(height: 14),
                    _field(_icCtrl, 'kyc.ic_number'.tr(), '900101-10-1234',
                        keyboard: TextInputType.number, validator: (v) {
                      final t = (v ?? '').replaceAll('-', '').trim();
                      if (!RegExp(r'^\d{12}$').hasMatch(t)) return 'kyc.ic_invalid'.tr();
                      return null;
                    }),
                    if (_entity == 'ssm') ...[
                      const SizedBox(height: 14),
                      _field(_ssmCtrl, 'kyc.ssm_number'.tr(), 'kyc.ssm_hint'.tr()),
                      const SizedBox(height: 16),
                      _docTile('kyc.doc_ssm'.tr(), _ssmCert),
                      _docTile('kyc.doc_ic_front'.tr(), _icFront),
                    ] else ...[
                      const SizedBox(height: 16),
                      _docTile('kyc.doc_ic_front'.tr(), _icFront),
                      _docTile('kyc.doc_ic_back'.tr(), _icBack),
                      _docTile('kyc.doc_selfie'.tr(), _selfie, camera: true),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _licenceCtrl,
                      enabled: !_locked,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'kyc.licence_no'.tr(),
                        hintText: 'kyc.licence_hint'.tr(),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      value: _consent,
                      onChanged: _locked ? null : (v) => setState(() => _consent = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text('kyc.consent'.tr(),
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4)),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: (_saving || _locked) ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFC400),
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: _saving
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text('kyc.submit'.tr(), style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _statusBanner() {
    if (_status == 'none') return const SizedBox.shrink();
    final map = {
      'pending': (Colors.amber, 'kyc.status_pending'.tr()),
      'verified': (Colors.greenAccent, 'kyc.status_verified'.tr()),
      'rejected': (Colors.redAccent, 'kyc.status_rejected'.tr()),
    };
    final s = map[_status] ?? map['pending']!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: s.$1.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.$1.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.$2, style: TextStyle(color: s.$1, fontWeight: FontWeight.w800)),
          if (_status == 'rejected' && (_rejectReason ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_rejectReason!, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }

  Widget _privacyNote() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text('kyc.privacy_note'.tr(),
            style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.4)),
      );

  Widget _entitySelector() => Row(
        children: [
          for (final e in const ['individual', 'ssm'])
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: e == 'individual' ? 8 : 0),
                child: ChoiceChip(
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(e == 'individual' ? 'kyc.entity_individual'.tr() : 'kyc.entity_ssm'.tr(),
                        textAlign: TextAlign.center),
                  ),
                  selected: _entity == e,
                  onSelected: _locked ? null : (_) => setState(() => _entity = e),
                ),
              ),
            ),
        ],
      );

  Widget _field(TextEditingController c, String label, String hint,
      {TextInputType? keyboard, String? Function(String?)? validator}) {
    return TextFormField(
      controller: c,
      enabled: !_locked,
      keyboardType: keyboard,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: '$label *',
        hintText: hint,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
      validator: validator ??
          (v) => (v ?? '').trim().isEmpty ? 'kyc.required'.tr() : null,
    );
  }

  Widget _docTile(String label, _KycDoc doc, {bool camera = false}) {
    final has = _hasDoc(doc);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _locked ? null : () => _pick(doc, camera: camera),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: has ? Colors.greenAccent.withValues(alpha: 0.5) : Colors.white12),
          ),
          child: Row(
            children: [
              if (doc.bytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(doc.bytes!, width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 160),
                )
              else
                Icon(has ? Icons.check_circle : Icons.upload_file,
                    color: has ? Colors.greenAccent : Colors.white54, size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$label *', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    Text(
                      doc.name ?? (has ? 'kyc.uploaded'.tr() : 'kyc.tap_to_upload'.tr()),
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
