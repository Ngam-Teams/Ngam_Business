import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_switch.dart';
import '../data/voucher_service.dart';
import '../models/voucher_model.dart';

class VoucherDetailPage extends StatefulWidget {
  final VoucherModel voucher;
  final bool startInEditMode;

  const VoucherDetailPage({
    super.key,
    required this.voucher,
    this.startInEditMode = false,
  });

  @override
  State<VoucherDetailPage> createState() => _VoucherDetailPageState();
}

class _VoucherDetailPageState extends State<VoucherDetailPage> {
  final _voucherService = VoucherService();
  late VoucherModel _voucher;
  bool _isEditing = false;
  bool _isSaving = false;
  bool _hasChanges = false;

  late TextEditingController _codeCtrl;
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _discountCtrl;
  late TextEditingController _maxCapCtrl;
  late TextEditingController _minSpendCtrl;
  late TextEditingController _maxUsesCtrl;
  late TextEditingController _limitPerUserCtrl;
  late TextEditingController _rewardItemCtrl;

  late String _discountType;
  late String _eligibility;
  late bool _isActive;
  late DateTime _startsAt;
  DateTime? _endsAt;

  final _dateFmt = DateFormat('dd MMM yyyy');

  @override
  void initState() {
    super.initState();
    _voucher = widget.voucher;
    _isEditing = widget.startInEditMode;
    _syncControllersFromVoucher();
  }

  void _syncControllersFromVoucher() {
    _codeCtrl = TextEditingController(text: _voucher.code);
    _titleCtrl = TextEditingController(text: _voucher.title);
    _descCtrl = TextEditingController(text: _voucher.description ?? '');
    _discountCtrl = TextEditingController(
      text: _voucher.discountValue == _voucher.discountValue.roundToDouble()
          ? _voucher.discountValue.toInt().toString()
          : _voucher.discountValue.toStringAsFixed(2),
    );
    _maxCapCtrl = TextEditingController(
      text: _voucher.maxDiscountAmount != null && _voucher.maxDiscountAmount! > 0
          ? _voucher.maxDiscountAmount!.toStringAsFixed(2)
          : '',
    );
    _minSpendCtrl = TextEditingController(
      text: _voucher.minSpend > 0 ? _voucher.minSpend.toStringAsFixed(2) : '',
    );
    _maxUsesCtrl = TextEditingController(
      text: _voucher.totalUsageLimit != null ? _voucher.totalUsageLimit.toString() : '',
    );
    _limitPerUserCtrl = TextEditingController(
      text: _voucher.usageLimitPerUser.toString(),
    );
    _rewardItemCtrl = TextEditingController(text: _voucher.rewardItemName ?? '');
    _discountType = _voucher.discountType;
    _eligibility = _voucher.customerEligibility;
    _isActive = _voucher.isActive;
    _startsAt = _voucher.startDate;
    _endsAt = _voucher.endDate;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _discountCtrl.dispose();
    _maxCapCtrl.dispose();
    _minSpendCtrl.dispose();
    _maxUsesCtrl.dispose();
    _limitPerUserCtrl.dispose();
    _rewardItemCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveEdits() async {
    if (_isSaving) return;
    final cleanCode = _codeCtrl.text.trim().toUpperCase();
    final title = _titleCtrl.text.trim();
    if (cleanCode.isEmpty) {
      showGlassToast(context, 'Kod baucar tidak boleh kosong.', isError: true);
      return;
    }
    if (title.isEmpty) {
      showGlassToast(context, 'Tajuk baucar tidak boleh kosong.', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final isFreeOrShipping = _discountType == 'free_item' || _discountType == 'free_shipping' || _discountType == 'buy_x_get_y';
      final parsedDiscount = double.tryParse(_discountCtrl.text.trim()) ?? _voucher.discountValue;
      final safeDiscount = isFreeOrShipping
          ? (parsedDiscount <= 0 ? 1.0 : parsedDiscount)
          : (parsedDiscount <= 0 ? _voucher.discountValue : parsedDiscount);
      final maxCap = _discountType == 'percentage' ? double.tryParse(_maxCapCtrl.text.trim()) : null;
      final minSpend = double.tryParse(_minSpendCtrl.text.trim()) ?? 0.0;
      final maxUses = int.tryParse(_maxUsesCtrl.text.trim());
      final perUser = (int.tryParse(_limitPerUserCtrl.text.trim()) ?? 1).clamp(1, 999);
      final rewardItem = _discountType == 'free_item'
          ? (_rewardItemCtrl.text.trim().isEmpty ? null : _rewardItemCtrl.text.trim())
          : null;

      final updates = <String, dynamic>{
        'code': cleanCode,
        'title': title,
        'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'discount_type': _discountType,
        'discount_value': safeDiscount,
        'max_discount_amount': maxCap,
        'min_spend': minSpend,
        'total_usage_limit': maxUses,
        'usage_limit_per_user': perUser,
        'customer_eligibility': _eligibility,
        'is_active': _isActive,
        'start_date': _startsAt.toIso8601String(),
        'end_date': _endsAt?.toIso8601String(),
        'reward_item_name': rewardItem,
      };

      await _voucherService.updateVoucher(_voucher.id, updates);

      setState(() {
        _voucher = VoucherModel(
          id: _voucher.id,
          businessId: _voucher.businessId,
          code: cleanCode,
          title: title,
          description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
          discountType: _discountType,
          discountValue: safeDiscount,
          maxDiscountAmount: maxCap,
          minSpend: minSpend,
          totalUsageLimit: maxUses,
          usageLimitPerUser: perUser,
          timesUsed: _voucher.timesUsed,
          startDate: _startsAt,
          endDate: _endsAt,
          applicableScope: _voucher.applicableScope,
          applicableIds: _voucher.applicableIds,
          customerEligibility: _eligibility,
          isActive: _isActive,
          rewardItemName: rewardItem,
          rewardItemId: _voucher.rewardItemId,
          createdAt: _voucher.createdAt,
          updatedAt: DateTime.now(),
        );
        _isEditing = false;
        _isSaving = false;
        _hasChanges = true;
      });
      if (mounted) {
        showGlassToast(context, 'Perubahan baucar berjaya disimpan!');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        showGlassToast(context, 'Gagal menyimpan: $e', isError: true);
      }
    }
  }

  Future<void> _pickStartDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked != null && mounted) {
      setState(() => _startsAt = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickEndDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _endsAt != null && _endsAt!.isAfter(now) ? _endsAt! : now.add(const Duration(days: 30)),
      firstDate: _startsAt,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (picked != null && mounted) {
      setState(() => _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final promoUrl = AppEnvUrls.promoUrl(code: _voucher.code);
    final statusColor = NgamSurfaceTokens.readableAccent(
      _voucher.isCurrentlyValid
          ? const Color(0xFF44CF6C)
          : (_voucher.isExpired || _voucher.isFullyRedeemed
              ? const Color(0xFFEF5350)
              : const Color(0xFFFBBF24)),
      isDark,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_hasChanges);
        }
      },
      child: GlassScaffold(
        title: _isEditing ? 'Sunting Baucar' : 'Butiran Baucar',
        subtitle: _voucher.code,
        backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
        onBack: () => Navigator.of(context).pop(_hasChanges),
        actionItems: [
          GlassNavPillItem(
            icon: _isEditing ? HugeIcons.strokeRoundedTick01 : HugeIcons.strokeRoundedEdit02,
            tooltip: _isEditing ? 'Simpan' : 'Sunting',
            onTap: _isSaving
                ? () {}
                : () {
                    if (_isEditing) {
                      _saveEdits();
                    } else {
                      setState(() => _isEditing = true);
                    }
                  },
          ),
        ],
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 84, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // QR Code Card for Instant Scan
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: isDark ? null : Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: QrImageView(
                        data: promoUrl,
                        version: promoUrl.length <= 64 ? 4 : QrVersions.auto,
                        errorCorrectionLevel: QrErrorCorrectLevel.M,
                        backgroundColor: Colors.white,
                        gapless: true,
                        padding: const EdgeInsets.all(4),
                        size: 156,
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                      ),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _voucher.code));
                        showGlassToast(context, 'Kod "${_voucher.code}" disalin!');
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, color: Color(0xFF42A5F5), size: 15),
                            const SizedBox(width: 8),
                            Text(
                              _voucher.code,
                              style: const TextStyle(
                                color: Color(0xFF42A5F5),
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.0,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Imbas QR ini untuk tebus baucar terus',
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_isEditing)
                _buildEditForm(isDark)
              else
                _buildDetailSummaryCard(statusColor, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailSummaryCard(Color statusColor, bool isDark) {
    final quotaText = _voucher.totalUsageLimit != null
        ? '${_voucher.timesUsed} / ${_voucher.totalUsageLimit}'
        : '${_voucher.timesUsed} / Tanpa Had';
    final startText = _dateFmt.format(_voucher.startDate);
    final endText = _voucher.endDate != null ? _dateFmt.format(_voucher.endDate!) : 'Tiada Tarikh Tamat';
    final eligLabel = _voucher.customerEligibility == 'new_customers'
        ? 'Pelanggan Baharu Sahaja'
        : (_voucher.customerEligibility == 'members_only' ? 'Ahli Kedai Sahaja' : 'Semua Pelanggan');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _voucher.title,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _voucher.statusLabel,
                  style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          if ((_voucher.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _voucher.description!.trim(),
              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
            ),
          ],
          Divider(height: 24, color: NgamSurfaceTokens.divider(isDark)),
          _buildInfoRow('Ganjaran', _voucher.formattedDiscount, isDark),
          _buildInfoRow('Min. Belanja', _voucher.minSpend > 0 ? 'RM ${_voucher.minSpend.toStringAsFixed(2)}' : 'Tiada', isDark),
          _buildInfoRow('Kelayakan', eligLabel, isDark),
          _buildInfoRow('Ditebus / Kuota', quotaText, isDark),
          _buildInfoRow('Had / Pelanggan', '${_voucher.usageLimitPerUser}x', isDark),
          _buildInfoRow('Tarikh Mula', startText, isDark),
          _buildInfoRow('Tarikh Tamat', endText, isDark),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(label, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditForm(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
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
        children: [
          _buildInputField('Kod Baucar', _codeCtrl, isDark, uppercase: true),
          const SizedBox(height: 12),
          _buildInputField('Tajuk Baucar', _titleCtrl, isDark),
          const SizedBox(height: 12),
          _buildInputField('Penerangan (Pilihan)', _descCtrl, isDark),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _discountType,
            dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
            decoration: _dropdownDecoration('Jenis Baucar / Promosi', isDark),
            items: const [
              DropdownMenuItem(value: 'percentage', child: Text('Diskaun Peratus (%)')),
              DropdownMenuItem(value: 'fixed_amount', child: Text('Diskaun Tunai (RM)')),
              DropdownMenuItem(value: 'free_item', child: Text('Hadiah Item Percuma')),
              DropdownMenuItem(value: 'buy_x_get_y', child: Text('Beli 1 Percuma 1 (B1F1)')),
              DropdownMenuItem(value: 'points_multiplier', child: Text('Gandaan Poin Ganjaran')),
              DropdownMenuItem(value: 'free_shipping', child: Text('Percuma Caj Servis')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _discountType = v);
            },
          ),
          const SizedBox(height: 12),
          if (_discountType == 'free_item') ...[
            _buildInputField('Nama Item Percuma', _rewardItemCtrl, isDark),
            const SizedBox(height: 12),
          ] else if (_discountType == 'percentage') ...[
            Row(
              children: [
                Expanded(child: _buildInputField('Nilai Diskaun (%)', _discountCtrl, isDark, isNumber: true)),
                const SizedBox(width: 10),
                Expanded(child: _buildInputField('Had Maks. (RM)', _maxCapCtrl, isDark, isNumber: true)),
              ],
            ),
            const SizedBox(height: 12),
          ] else if (_discountType == 'fixed_amount' || _discountType == 'points_multiplier') ...[
            _buildInputField(
              _discountType == 'points_multiplier' ? 'Gandaan Poin (x)' : 'Nilai Diskaun (RM)',
              _discountCtrl,
              isDark,
              isNumber: true,
            ),
            const SizedBox(height: 12),
          ],
          _buildInputField('Min. Belanja (RM)', _minSpendCtrl, isDark, isNumber: true),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _buildInputField('Had Kuota', _maxUsesCtrl, isDark, isNumber: true)),
              const SizedBox(width: 10),
              Expanded(child: _buildInputField('Had / Pelanggan', _limitPerUserCtrl, isDark, isNumber: true)),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _eligibility,
            dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
            decoration: _dropdownDecoration('Kelayakan Pelanggan', isDark),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Semua Pelanggan')),
              DropdownMenuItem(value: 'new_customers', child: Text('Pelanggan Baharu Sahaja')),
              DropdownMenuItem(value: 'members_only', child: Text('Ahli Kedai Sahaja')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _eligibility = v);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _pickStartDate,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subCardBg(isDark),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tarikh Mula', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10.5)),
                        const SizedBox(height: 3),
                        Text(
                          _dateFmt.format(_startsAt),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: _pickEndDate,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subCardBg(isDark),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tarikh Tamat', style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10.5)),
                        const SizedBox(height: 3),
                        Text(
                          _endsAt != null ? _dateFmt.format(_endsAt!) : 'Tiada Had',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          NgamSwitchTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            title: 'Aktifkan Baucar',
            titleStyle: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
            value: _isActive,
            activeColor: const Color(0xFF42A5F5),
            onChanged: (v) => setState(() => _isActive = v),
          ),
        ],
      ),
    );
  }

  InputDecoration _dropdownDecoration(String label, bool isDark) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
      filled: true,
      fillColor: NgamSurfaceTokens.subCardBg(isDark),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF42A5F5)),
      ),
    );
  }

  Widget _buildInputField(
    String label,
    TextEditingController ctrl,
    bool isDark, {
    bool isNumber = false,
    bool uppercase = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      textCapitalization: uppercase ? TextCapitalization.characters : TextCapitalization.none,
      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
      decoration: _dropdownDecoration(label, isDark),
    );
  }
}
