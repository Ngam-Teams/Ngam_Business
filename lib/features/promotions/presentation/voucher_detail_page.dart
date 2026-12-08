import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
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

  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _discountCtrl;
  late TextEditingController _minSpendCtrl;
  late TextEditingController _maxUsesCtrl;
  late TextEditingController _rewardItemCtrl;
  late String _eligibility;
  late bool _isActive;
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
    _titleCtrl = TextEditingController(text: _voucher.title);
    _descCtrl = TextEditingController(text: _voucher.description ?? '');
    _discountCtrl = TextEditingController(
      text: _voucher.discountValue == _voucher.discountValue.roundToDouble()
          ? _voucher.discountValue.toInt().toString()
          : _voucher.discountValue.toStringAsFixed(2),
    );
    _minSpendCtrl = TextEditingController(
      text: _voucher.minSpend > 0 ? _voucher.minSpend.toStringAsFixed(2) : '',
    );
    _maxUsesCtrl = TextEditingController(
      text: _voucher.totalUsageLimit != null ? _voucher.totalUsageLimit.toString() : '',
    );
    _rewardItemCtrl = TextEditingController(text: _voucher.rewardItemName ?? '');
    _eligibility = _voucher.customerEligibility;
    _isActive = _voucher.isActive;
    _endsAt = _voucher.endDate;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _discountCtrl.dispose();
    _minSpendCtrl.dispose();
    _maxUsesCtrl.dispose();
    _rewardItemCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveEdits() async {
    if (_isSaving) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showGlassToast(context, 'Tajuk baucar tidak boleh kosong.', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final parsedDiscount = double.tryParse(_discountCtrl.text.trim()) ?? _voucher.discountValue;
      final safeDiscount = (_voucher.isFreeItem || _voucher.isFreeShipping)
          ? (parsedDiscount <= 0 ? 1.0 : parsedDiscount)
          : (parsedDiscount <= 0 ? _voucher.discountValue : parsedDiscount);
      final minSpend = double.tryParse(_minSpendCtrl.text.trim()) ?? 0.0;
      final maxUses = int.tryParse(_maxUsesCtrl.text.trim());

      final updates = <String, dynamic>{
        'title': title,
        'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'discount_value': safeDiscount,
        'min_spend': minSpend,
        'total_usage_limit': maxUses,
        'customer_eligibility': _eligibility,
        'is_active': _isActive,
        'end_date': _endsAt?.toIso8601String(),
        if (_voucher.isFreeItem)
          'reward_item_name': _rewardItemCtrl.text.trim().isEmpty ? null : _rewardItemCtrl.text.trim(),
      };

      await _voucherService.updateVoucher(_voucher.id, updates);

      setState(() {
        _voucher = VoucherModel(
          id: _voucher.id,
          businessId: _voucher.businessId,
          code: _voucher.code,
          title: title,
          description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
          discountType: _voucher.discountType,
          discountValue: safeDiscount,
          maxDiscountAmount: _voucher.maxDiscountAmount,
          minSpend: minSpend,
          totalUsageLimit: maxUses,
          usageLimitPerUser: _voucher.usageLimitPerUser,
          timesUsed: _voucher.timesUsed,
          startDate: _voucher.startDate,
          endDate: _endsAt,
          applicableScope: _voucher.applicableScope,
          applicableIds: _voucher.applicableIds,
          customerEligibility: _eligibility,
          isActive: _isActive,
          rewardItemName: _voucher.isFreeItem
              ? (_rewardItemCtrl.text.trim().isEmpty ? null : _rewardItemCtrl.text.trim())
              : _voucher.rewardItemName,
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

  Future<void> _pickEndDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _endsAt != null && _endsAt!.isAfter(now) ? _endsAt! : now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (picked != null && mounted) {
      setState(() => _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59));
    }
  }

  @override
  Widget build(BuildContext context) {
    final promoUrl = Uri.https('ngam.dev', '/promo/${_voucher.code.trim().toUpperCase()}').toString();
    final statusColor = _voucher.isCurrentlyValid
        ? const Color(0xFF44CF6C)
        : (_voucher.isExpired || _voucher.isFullyRedeemed ? const Color(0xFFEF5350) : Colors.amber);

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
        backgroundColor: const Color(0xFF0A0A14),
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
          padding: const EdgeInsets.fromLTRB(18, 68, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // QR Code Card for Instant Scan
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF141722),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: QrImageView(
                        data: promoUrl,
                        version: promoUrl.length <= 64 ? 4 : QrVersions.auto,
                        errorCorrectionLevel: QrErrorCorrectLevel.M,
                        backgroundColor: Colors.white,
                        gapless: true,
                        padding: const EdgeInsets.all(4),
                        size: 164,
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
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11.5),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_isEditing)
                _buildEditForm()
              else
                _buildDetailSummaryCard(statusColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailSummaryCard(Color statusColor) {
    final quotaText = _voucher.totalUsageLimit != null
        ? '${_voucher.timesUsed} / ${_voucher.totalUsageLimit}'
        : '${_voucher.timesUsed} / Tanpa Had';
    final endText = _voucher.endDate != null ? _dateFmt.format(_voucher.endDate!) : 'Tiada Tarikh Tamat';
    final eligLabel = _voucher.customerEligibility == 'new_customers'
        ? 'Pelanggan Baharu Sahaja'
        : (_voucher.customerEligibility == 'members_only' ? 'Ahli Kedai Sahaja' : 'Semua Pelanggan');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141722),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _voucher.title,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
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
              style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
            ),
          ],
          const Divider(height: 24, color: Colors.white12),
          _buildInfoRow('Ganjaran', _voucher.formattedDiscount),
          _buildInfoRow('Min. Belanja', _voucher.minSpend > 0 ? 'RM ${_voucher.minSpend.toStringAsFixed(2)}' : 'Tiada'),
          _buildInfoRow('Kelayakan', eligLabel),
          _buildInfoRow('Ditebus / Kuota', quotaText),
          _buildInfoRow('Sah Sehingga', endText),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditForm() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141722),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInputField('Tajuk Baucar', _titleCtrl),
          const SizedBox(height: 12),
          _buildInputField('Penerangan (Pilihan)', _descCtrl),
          const SizedBox(height: 12),
          if (_voucher.isFreeItem) ...[
            _buildInputField('Nama Item Percuma', _rewardItemCtrl),
            const SizedBox(height: 12),
          ] else if (!_voucher.isFreeShipping) ...[
            _buildInputField(
              _voucher.isPercentage ? 'Nilai Diskaun (%)' : (_voucher.isPointsMultiplier ? 'Gandaan Poin (x)' : 'Nilai Diskaun (RM)'),
              _discountCtrl,
              isNumber: true,
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(child: _buildInputField('Min. Belanja (RM)', _minSpendCtrl, isNumber: true)),
              const SizedBox(width: 10),
              Expanded(child: _buildInputField('Had Kuota', _maxUsesCtrl, isNumber: true)),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _eligibility,
            dropdownColor: const Color(0xFF141829),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Kelayakan Pelanggan',
              labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
              filled: true,
              fillColor: const Color(0xFF0F0F1B),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white12)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF42A5F5))),
            ),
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
          InkWell(
            onTap: _pickEndDate,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              decoration: BoxDecoration(
                color: const Color(0xFF0F0F1B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Tarikh Tamat', style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12.5)),
                  Text(
                    _endsAt != null ? _dateFmt.format(_endsAt!) : 'Tiada Had',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktifkan Baucar', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
            value: _isActive,
            activeThumbColor: const Color(0xFF42A5F5),
            onChanged: (v) => setState(() => _isActive = v),
          ),
        ],
      ),
    );
  }

  Widget _buildInputField(String label, TextEditingController ctrl, {bool isNumber = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      style: const TextStyle(color: Colors.white, fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
        filled: true,
        fillColor: const Color(0xFF0F0F1B),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white12)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF42A5F5))),
      ),
    );
  }
}
