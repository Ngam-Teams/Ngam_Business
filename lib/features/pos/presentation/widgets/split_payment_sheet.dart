import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../models/order_model.dart';
import '../../../../widgets/glass_toast.dart';
import 'dynamic_qr_modal.dart';
import '../../../promotions/data/voucher_service.dart';
import '../../../../widgets/glass_bottom_sheet.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';

class SplitPaymentResult {
  final List<PaymentSplit> splits;
  final String? customerName;
  final String? notes;
  final double total;
  final double change;
  final String? voucherCode;
  final String? voucherId;
  final double discountAmount;

  SplitPaymentResult({
    required this.splits,
    required this.total,
    required this.change,
    this.customerName,
    this.notes,
    this.voucherCode,
    this.voucherId,
    this.discountAmount = 0.0,
  });
}

class SplitPaymentSheet extends StatefulWidget {
  final double totalAmount;
  final int itemCount;
  final String initialCustomerName;
  final String? initialVoucherCode;
  final String? initialVoucherId;
  final double initialDiscountAmount;

  const SplitPaymentSheet({
    super.key,
    required this.totalAmount,
    required this.itemCount,
    this.initialCustomerName = '',
    this.initialVoucherCode,
    this.initialVoucherId,
    this.initialDiscountAmount = 0.0,
  });

  static Future<SplitPaymentResult?> show({
    required BuildContext context,
    required double totalAmount,
    required int itemCount,
    String initialCustomerName = '',
    String? initialVoucherCode,
    String? initialVoucherId,
    double initialDiscountAmount = 0.0,
  }) {
    return showGlassModalBottomSheet<SplitPaymentResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SplitPaymentSheet(
        totalAmount: totalAmount,
        itemCount: itemCount,
        initialCustomerName: initialCustomerName,
        initialVoucherCode: initialVoucherCode,
        initialVoucherId: initialVoucherId,
        initialDiscountAmount: initialDiscountAmount,
      ),
    );
  }

  @override
  State<SplitPaymentSheet> createState() => _SplitPaymentSheetState();
}

class _SplitPaymentSheetState extends State<SplitPaymentSheet> {
  final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

  final VoucherService _voucherService = VoucherService();
  late TextEditingController _customerCtrl;
  late TextEditingController _notesCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _cashTenderedCtrl;
  late TextEditingController _voucherCtrl;

  final List<PaymentSplit> _recordedSplits = [];
  String _selectedMethod = 'cash'; // 'cash' | 'duitnow' | 'card' | 'ewallet'
  VoucherValidationResult? _appliedVoucher;
  double _discountAmount = 0.0;
  bool _isValidatingVoucher = false;

  double get _netTotal => (widget.totalAmount - _discountAmount).clamp(0.0, double.infinity);

  double get _totalAllocated =>
      _recordedSplits.fold(0.0, (sum, s) => sum + s.amount);

  double get _remainingDue =>
      (_netTotal - _totalAllocated).clamp(0.0, double.infinity);

  double get _totalChange {
    double change = 0.0;
    for (final s in _recordedSplits) {
      if (s.method == 'cash' && s.changeAmount != null) {
        change += s.changeAmount!;
      }
    }
    // Also include live change if cash is currently being entered
    if (_selectedMethod == 'cash') {
      final inputAmt = double.tryParse(_amountCtrl.text.replaceAll(',', '')) ?? 0.0;
      final tendered = double.tryParse(_cashTenderedCtrl.text.replaceAll(',', '')) ?? 0.0;
      if (tendered > inputAmt) {
        change += (tendered - inputAmt);
      }
    }
    return change;
  }

  @override
  void initState() {
    super.initState();
    _customerCtrl = TextEditingController(text: widget.initialCustomerName);
    _notesCtrl = TextEditingController();
    if (widget.initialVoucherCode != null &&
        widget.initialVoucherCode!.isNotEmpty &&
        widget.initialDiscountAmount > 0) {
      _discountAmount = widget.initialDiscountAmount;
      _appliedVoucher = VoucherValidationResult(
        isValid: true,
        voucherId: widget.initialVoucherId,
        code: widget.initialVoucherCode,
        discountAmount: widget.initialDiscountAmount,
        finalTotal: (widget.totalAmount - widget.initialDiscountAmount).clamp(0.0, double.infinity),
        message: 'Baucar ${widget.initialVoucherCode} aktif dari troli POS',
      );
    }
    final initialNet = _netTotal;
    _amountCtrl = TextEditingController(text: initialNet.toStringAsFixed(2));
    _cashTenderedCtrl = TextEditingController(text: initialNet.toStringAsFixed(2));
    _voucherCtrl = TextEditingController(text: widget.initialVoucherCode ?? '');
  }

  @override
  void dispose() {
    _customerCtrl.dispose();
    _notesCtrl.dispose();
    _amountCtrl.dispose();
    _cashTenderedCtrl.dispose();
    _voucherCtrl.dispose();
    super.dispose();
  }

  void _onMethodSelected(String method) {
    setState(() {
      _selectedMethod = method;
      if (method == 'cash') {
        _cashTenderedCtrl.text = _amountCtrl.text;
      }
    });
  }

  void _setAmount(double amount) {
    setState(() {
      _amountCtrl.text = amount.toStringAsFixed(2);
      if (_selectedMethod == 'cash') {
        _cashTenderedCtrl.text = amount.toStringAsFixed(2);
      }
    });
  }

  void _addQuickCash(double extra) {
    final cur = double.tryParse(_cashTenderedCtrl.text.replaceAll(',', '')) ?? 0.0;
    setState(() {
      _cashTenderedCtrl.text = (cur + extra).toStringAsFixed(2);
    });
  }

  void _addCurrentSplit() {
    final amt = double.tryParse(_amountCtrl.text.replaceAll(',', '')) ?? 0.0;
    if (amt <= 0) {
      showGlassToast(context, 'Sila masukkan amaun sah', isError: true);
      return;
    }

    if (amt > _remainingDue + 0.001) {
      showGlassToast(context, 'Amaun melebihi baki tertunggak (${fmt.format(_remainingDue)})', isError: true);
      return;
    }

    double? tendered;
    double? change;

    if (_selectedMethod == 'cash') {
      tendered = double.tryParse(_cashTenderedCtrl.text.replaceAll(',', '')) ?? amt;
      if (tendered < amt) {
        showGlassToast(context, 'Duit tunai diterima kurang daripada amaun yang dicaj', isError: true);
        return;
      }
      change = tendered > amt ? tendered - amt : 0.0;
    }

    setState(() {
      _recordedSplits.add(
        PaymentSplit(
          method: _selectedMethod,
          amount: amt,
          tenderedAmount: tendered,
          changeAmount: change,
        ),
      );

      // Auto update next input for any remaining balance
      final newRemaining = (_netTotal - _totalAllocated).clamp(0.0, double.infinity);
      _amountCtrl.text = newRemaining.toStringAsFixed(2);
      _cashTenderedCtrl.text = newRemaining.toStringAsFixed(2);
    });
  }

  void _removeSplit(int index) {
    setState(() {
      _recordedSplits.removeAt(index);
      final newRemaining = (_netTotal - _totalAllocated).clamp(0.0, double.infinity);
      _amountCtrl.text = newRemaining.toStringAsFixed(2);
      _cashTenderedCtrl.text = newRemaining.toStringAsFixed(2);
    });
  }

  Future<void> _applyVoucher() async {
    final code = _voucherCtrl.text.trim().toUpperCase();
    if (code.isEmpty) {
      showGlassToast(context, 'Sila masukkan kod baucar', isError: true);
      return;
    }

    setState(() => _isValidatingVoucher = true);

    try {
      final res = await _voucherService.validateVoucherCode(
        code: code,
        subtotal: widget.totalAmount,
      );

      if (!mounted) return;
      setState(() => _isValidatingVoucher = false);

      if (res.isValid) {
        setState(() {
          _appliedVoucher = res;
          _discountAmount = res.discountAmount;
          _recordedSplits.clear();
          final newRem = (_netTotal - _totalAllocated).clamp(0.0, double.infinity);
          _amountCtrl.text = newRem.toStringAsFixed(2);
          _cashTenderedCtrl.text = newRem.toStringAsFixed(2);
        });
        showGlassToast(
          context,
          'Baucar "$code" berjaya ditebus! Jimat ${fmt.format(res.discountAmount)}',
          customColor: const Color(0xFF44CF6C),
        );
      } else {
        showGlassToast(context, res.message, isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isValidatingVoucher = false);
      showGlassToast(context, 'Ralat menyemak baucar: $e', isError: true);
    }
  }

  void _completeCheckout() {
    // If no splits were added manually yet, but current input covers the bill, auto-add
    if (_recordedSplits.isEmpty) {
      final inputAmt = double.tryParse(_amountCtrl.text.replaceAll(',', '')) ?? 0.0;
      if (inputAmt >= _netTotal - 0.001) {
        _addCurrentSplit();
      }
    }

    if (_remainingDue > 0.01) {
      showGlassToast(
        context,
        'Bayaran belum cukup! Masih ada baki ${fmt.format(_remainingDue)} belum dilunaskan.',
        isError: true,
      );
      return;
    }

    Navigator.pop(
      context,
      SplitPaymentResult(
        splits: _recordedSplits,
        total: _netTotal,
        change: _totalChange,
        customerName: _customerCtrl.text.trim(),
        notes: _notesCtrl.text.trim(),
        voucherCode: _appliedVoucher?.code,
        voucherId: _appliedVoucher?.voucherId,
        discountAmount: _discountAmount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isFullyPaid = _remainingDue <= 0.001;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      margin: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.handleColor(isDark),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bayaran & Checkout POS',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      _discountAmount > 0
                          ? '${widget.itemCount} item • ${fmt.format(_netTotal)} (Jimat ${fmt.format(_discountAmount)})'
                          : '${widget.itemCount} item • Jumlah: ${fmt.format(widget.totalAmount)}',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status Banner (Remaining & Change)
                  _buildStatusBanner(isDark),
                  const SizedBox(height: 14),

                  // Voucher / Promo Code Section
                  _buildVoucherSection(isDark),
                  const SizedBox(height: 16),

                  // Recorded Splits (if any)
                  if (_recordedSplits.isNotEmpty) ...[
                    _buildRecordedSplitsSection(isDark),
                    const SizedBox(height: 16),
                  ],

                  // If still need payment, show tender inputs
                  if (!isFullyPaid) ...[
                    _buildPaymentMethodPicker(isDark),
                    const SizedBox(height: 16),
                    _buildTenderInputs(isDark),
                    const SizedBox(height: 16),
                  ],

                  // Customer name & Notes
                  _buildCustomerDetails(isDark),
                ],
              ),
            ),
          ),

          // Footer Confirmation Bar
          _buildFooterBar(isFullyPaid, isDark),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(bool isDark) {
    final isFullyPaid = _remainingDue <= 0.001;
    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
    final statusAccent = isFullyPaid
        ? (isDark ? const Color(0xFF10B981) : const Color(0xFF059669))
        : (isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isFullyPaid
            ? const Color(0xFF10B981).withValues(alpha: 0.12)
            : const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isFullyPaid
              ? const Color(0xFF10B981).withValues(alpha: 0.4)
              : const Color(0xFFF59E0B).withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  HugeIcon(
                    icon: isFullyPaid
                        ? HugeIcons.strokeRoundedCheckmarkCircle02
                        : HugeIcons.strokeRoundedClock01,
                    color: statusAccent,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isFullyPaid ? 'Bayaran Lengkap' : 'Baki Kena Bayar',
                        style: TextStyle(
                          color: statusAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        fmt.format(_remainingDue),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              if (_totalChange > 0)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Baki Pulangan',
                      style: TextStyle(
                        color: emeraldAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      fmt.format(_totalChange),
                      style: TextStyle(
                        color: emeraldAccent,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (_discountAmount > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subtleFill(isDark),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Asal: ${fmt.format(widget.totalAmount)}  •  Diskaun: -${fmt.format(_discountAmount)}',
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                  ),
                  Text(
                    'Jumlah Bersih: ${fmt.format(_netTotal)}',
                    style: TextStyle(color: greenAccent, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVoucherSection(bool isDark) {
    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    if (_appliedVoucher != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF44CF6C).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF44CF6C).withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF44CF6C).withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: HugeIcon(icon: HugeIcons.strokeRoundedTicket01, color: greenAccent, size: 16),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _appliedVoucher!.code ?? 'BAUCAR',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF44CF6C).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '-${fmt.format(_discountAmount)}',
                          style: TextStyle(
                            color: greenAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    _appliedVoucher!.message,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedCancelCircle,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 20,
              ),
              tooltip: 'Buang Baucar',
              onPressed: () {
                setState(() {
                  _appliedVoucher = null;
                  _discountAmount = 0.0;
                  _voucherCtrl.clear();
                  final newRemaining = (_netTotal - _totalAllocated).clamp(0.0, double.infinity);
                  _amountCtrl.text = newRemaining.toStringAsFixed(2);
                  _cashTenderedCtrl.text = newRemaining.toStringAsFixed(2);
                });
                showGlassToast(context, 'Baucar dibatalkan.');
              },
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Row(
        children: [
          const HugeIcon(icon: HugeIcons.strokeRoundedTag01, color: Color(0xFF42A5F5), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _voucherCtrl,
              textCapitalization: TextCapitalization.characters,
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                hintText: 'Masukkan kod baucar...',
                hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: (_) => _applyVoucher(),
            ),
          ),
          const SizedBox(width: 8),
          _isValidatingVoucher
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF42A5F5)),
                )
              : ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF42A5F5).withValues(alpha: 0.16),
                    foregroundColor: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: const BorderSide(color: Color(0xFF42A5F5)),
                    ),
                  ),
                  onPressed: _applyVoucher,
                  child: const Text('Tebus', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
        ],
      ),
    );
  }

  Widget _buildRecordedSplitsSection(bool isDark) {
    final greenAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pecahan Bayaran Telah Direkod (Split)',
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        ..._recordedSplits.asMap().entries.map((entry) {
          final idx = entry.key;
          final split = entry.value;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.subCardBg(isDark),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    _getMethodIcon(split.method, isDark),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          split.displayName,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        if (split.method == 'cash' && split.tenderedAmount != null && split.tenderedAmount! > split.amount)
                          Text(
                            'Diterima: ${fmt.format(split.tenderedAmount)} • Baki: ${fmt.format(split.changeAmount ?? 0)}',
                            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                          ),
                      ],
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(
                      fmt.format(split.amount),
                      style: TextStyle(
                        color: greenAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Colors.redAccent, size: 20),
                      onPressed: () => _removeSplit(idx),
                      tooltip: 'Padam tender ini',
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPaymentMethodPicker(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pilih Kaedah Bayaran',
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _buildMethodButton('cash', 'Tunai', HugeIcons.strokeRoundedMoney01, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildMethodButton('duitnow', 'DuitNow', HugeIcons.strokeRoundedQrCode, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildMethodButton('card', 'Kad', HugeIcons.strokeRoundedCreditCard, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildMethodButton('ewallet', 'E-Wallet', HugeIcons.strokeRoundedWallet01, isDark)),
          ],
        ),
      ],
    );
  }

  Widget _buildMethodButton(String method, String label, dynamic iconData, bool isDark) {
    final isSelected = _selectedMethod == method;
    final selectedTextColor = isDark ? Colors.white : const Color(0xFF1565C0);
    return GestureDetector(
      onTap: () => _onMethodSelected(method),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.2 : 0.14)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            HugeIcon(
              icon: iconData,
              color: isSelected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.iconMuted(isDark),
              size: 22,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? selectedTextColor : NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTenderInputs(bool isDark) {
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Amaun Dibayar (${_getMethodName(_selectedMethod)})',
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              GestureDetector(
                onTap: () => _setAmount(_remainingDue),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.2 : 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Bayar Semua Baki',
                    style: TextStyle(
                      color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Amount text field
          TextField(
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              prefixText: 'RM ',
              prefixStyle: const TextStyle(color: Color(0xFF42A5F5), fontSize: 18, fontWeight: FontWeight.bold),
              filled: true,
              fillColor: NgamSurfaceTokens.cardBg(isDark),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onChanged: (val) {
              if (_selectedMethod == 'cash') {
                setState(() => _cashTenderedCtrl.text = val);
              } else {
                setState(() {});
              }
            },
          ),

          // Quick Amount Chips
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildQuickAmountChip('RM 10', 10.0, isDark),
                const SizedBox(width: 6),
                _buildQuickAmountChip('RM 20', 20.0, isDark),
                const SizedBox(width: 6),
                _buildQuickAmountChip('RM 50', 50.0, isDark),
                const SizedBox(width: 6),
                _buildQuickAmountChip('RM 100', 100.0, isDark),
              ],
            ),
          ),

          // Cash change calculator section
          if (_selectedMethod == 'cash') ...[
            Divider(height: 24, color: NgamSurfaceTokens.divider(isDark)),
            Text(
              'Duit Tunai Diterima Dari Pelanggan',
              style: TextStyle(
                color: NgamSurfaceTokens.textSecondary(isDark),
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cashTenderedCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: emeraldAccent, fontSize: 18, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                prefixText: 'RM ',
                prefixStyle: TextStyle(color: emeraldAccent, fontSize: 16, fontWeight: FontWeight.bold),
                filled: true,
                fillColor: NgamSurfaceTokens.cardBg(isDark),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildQuickCashTenderChip('+RM 5', 5.0, isDark),
                  const SizedBox(width: 6),
                  _buildQuickCashTenderChip('+RM 10', 10.0, isDark),
                  const SizedBox(width: 6),
                  _buildQuickCashTenderChip('+RM 20', 20.0, isDark),
                  const SizedBox(width: 6),
                  _buildQuickCashTenderChip('+RM 50', 50.0, isDark),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          if (_selectedMethod == 'duitnow') ...[
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final amt = double.tryParse(_amountCtrl.text) ?? _remainingDue;
                  if (amt <= 0) return;
                  final isPaid = await DynamicQrModal.show(
                    context: context,
                    amount: amt,
                    orderTitle: 'Bayaran DuitNow',
                    customerName: _customerCtrl.text.trim().isNotEmpty ? _customerCtrl.text.trim() : null,
                  );
                  if (isPaid && mounted) {
                    _addCurrentSplit();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFED1164),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedQrCode,
                  color: Colors.white,
                  size: 18,
                ),
                label: const Text(
                  'Jana DuitNow QR Dinamik (CHIP)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          // Add this split button
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton.icon(
              onPressed: _addCurrentSplit,
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 18),
              label: Text(
                _recordedSplits.isEmpty ? 'Rekod Kaedah Ini (Atau Terus Sahkan)' : '+ Tambah Bahagian Bayaran Ini',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                side: const BorderSide(color: Color(0xFF42A5F5)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAmountChip(String label, double val, bool isDark) {
    return ActionChip(
      label: Text(label, style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12)),
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      onPressed: () => _setAmount(val),
    );
  }

  Widget _buildQuickCashTenderChip(String label, double extra, bool isDark) {
    final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
    return ActionChip(
      label: Text(label, style: TextStyle(color: emeraldAccent, fontSize: 12)),
      backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.15),
      side: const BorderSide(color: Color(0x3310B981)),
      onPressed: () => _addQuickCash(extra),
    );
  }

  Widget _buildCustomerDetails(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Maklumat Tambahan (Pilihan)',
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _customerCtrl,
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Nama Pelanggan',
              labelStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
              filled: true,
              fillColor: NgamSurfaceTokens.cardBg(isDark),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Nota / Rujukan Meja / Resit',
              labelStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
              filled: true,
              fillColor: NgamSurfaceTokens.cardBg(isDark),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooterBar(bool isFullyPaid, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        border: Border(top: BorderSide(color: NgamSurfaceTokens.divider(isDark))),
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
                  side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Batal'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _completeCheckout,
                icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 20),
                label: Text(
                  isFullyPaid
                      ? 'Sahkan & Bayar (${fmt.format(_netTotal)})'
                      : 'Bayar Sekarang (${fmt.format(_netTotal)})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF44CF6C),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _getMethodIcon(String method, bool isDark) {
    switch (method.toLowerCase()) {
      case 'cash':
        return HugeIcon(
          icon: HugeIcons.strokeRoundedMoney01,
          color: NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark),
          size: 20,
        );
      case 'duitnow':
        return const HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: Color(0xFF42A5F5), size: 20);
      case 'card':
        return HugeIcon(
          icon: HugeIcons.strokeRoundedCreditCard,
          color: NgamSurfaceTokens.readableAccent(const Color(0xFFA78BFA), isDark),
          size: 20,
        );
      case 'ewallet':
        return const HugeIcon(icon: HugeIcons.strokeRoundedWallet01, color: Color(0xFFF59E0B), size: 20);
      default:
        return HugeIcon(
          icon: HugeIcons.strokeRoundedCreditCard,
          color: NgamSurfaceTokens.iconMuted(isDark),
          size: 20,
        );
    }
  }

  String _getMethodName(String method) {
    switch (method.toLowerCase()) {
      case 'cash':
        return 'Tunai';
      case 'duitnow':
        return 'DuitNow QR';
      case 'card':
        return 'Kad Bank';
      case 'ewallet':
        return 'E-Wallet';
      default:
        return method;
    }
  }
}
