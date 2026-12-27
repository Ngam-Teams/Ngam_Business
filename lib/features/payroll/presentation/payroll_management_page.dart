import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../settings/data/business_service.dart';
import '../data/payroll_service.dart';
import '../data/payslip_pdf_service.dart';
import '../models/malaysia_payroll_calculator.dart';
import '../models/staff_payroll_model.dart';

class PayrollManagementPage extends StatefulWidget {
  const PayrollManagementPage({super.key});

  @override
  State<PayrollManagementPage> createState() => _PayrollManagementPageState();
}

class _PayrollManagementPageState extends State<PayrollManagementPage>
    with SingleTickerProviderStateMixin {
  final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
  final PayrollService _service = PayrollService();
  final BusinessService _businessService = BusinessService();

  late TabController _tabController;
  int _selectedYear = DateTime.now().year;
  int _selectedMonth = DateTime.now().month;

  List<MonthlyPayrollItem> _payrollItems = [];
  List<StaffPayrollSetting> _settings = [];
  bool _loading = true;
  bool _isSubmitting = false;

  // Interactive Malaysia Payroll Calculator state
  final _calcBaseCtrl = TextEditingController(text: '3000');
  final _calcAllowCtrl = TextEditingController(text: '200');
  final _calcOtCtrl = TextEditingController(text: '0');
  final _calcEpfRateCtrl = TextEditingController(text: '11');
  String _calcCitizenship = 'malaysian';
  String _calcAgeGroup = 'under_60';
  final String _calcMarital = 'single';
  final int _calcChildren = 0;
  bool _calcEpf = true;
  bool _calcSocso = true;
  bool _calcEis = true;
  bool _calcPcb = true;
  bool _calcHrdf = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _calcBaseCtrl.dispose();
    _calcAllowCtrl.dispose();
    _calcOtCtrl.dispose();
    _calcEpfRateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    setState(() => _loading = true);
    final items = await _service.generateMonthlyPayroll(
      year: _selectedYear,
      month: _selectedMonth,
      forceRefresh: forceRefresh,
    );
    final settings =
        await _service.fetchStaffPayrollSettings(forceRefresh: forceRefresh);

    if (mounted) {
      setState(() {
        _payrollItems = items;
        _settings = settings;
        _loading = false;
      });
    }
  }

  void _shiftMonth(int delta) {
    final dt = DateTime(_selectedYear, _selectedMonth + delta, 1);
    final now = DateTime.now();
    if (dt.year > now.year || (dt.year == now.year && dt.month > now.month)) {
      return;
    }
    setState(() {
      _selectedYear = dt.year;
      _selectedMonth = dt.month;
    });
    _loadData(forceRefresh: true);
  }

  bool get _canGoNextMonth {
    final now = DateTime.now();
    return _selectedYear < now.year ||
        (_selectedYear == now.year && _selectedMonth < now.month);
  }

  String get _periodLabel =>
      DateFormat('MMMM yyyy').format(DateTime(_selectedYear, _selectedMonth, 1));

  double get _totalNetPayout =>
      _payrollItems.fold(0.0, (sum, i) => sum + i.netPay);

  double get _totalEmployerCost =>
      _payrollItems.fold(0.0, (sum, i) => sum + i.employerTotalCost);

  double get _totalCommissions => _payrollItems.fold(
      0.0, (sum, i) => sum + i.serviceCommission + i.productCommission);

  double get _totalEmployerStatutory =>
      _payrollItems.fold(0.0, (sum, i) => sum + i.totalEmployerStatutory);

  String get _runStatus {
    if (_payrollItems.isEmpty) return 'draft';
    if (_payrollItems.every((i) => i.status == 'paid')) return 'paid';
    if (_payrollItems.every((i) => i.status == 'approved' || i.status == 'paid')) {
      return 'approved';
    }
    return 'draft';
  }

  Future<void> _approvePayroll() async {
    if (_isSubmitting || _payrollItems.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Text(
            'payroll.approve_dialog_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'payroll.approve_dialog_desc'.tr(args: [fmt.format(_totalNetPayout)]),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              child: Text('payroll.approve_confirm_btn'.tr()),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);
    final approved = await _service.approveMonthlyPayroll(
      year: _selectedYear,
      month: _selectedMonth,
      items: _payrollItems,
    );
    if (!mounted) return;
    setState(() {
      _payrollItems = approved;
      _isSubmitting = false;
    });
    showGlassToast(
      context,
      'payroll.approve_success'.tr(),
      customColor: const Color(0xFF10B981),
    );
  }

  Future<void> _markPayrollPaid() async {
    if (_isSubmitting || _payrollItems.isEmpty) return;
    final refCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Text(
            'payroll.mark_paid_dialog_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'payroll.mark_paid_dialog_desc'.tr(args: [fmt.format(_totalNetPayout)]),
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
              ),
              const SizedBox(height: 14),
              _buildField(
                'payroll.payment_ref_label'.tr(),
                refCtrl,
                isDark,
                hint: 'payroll.payment_ref_hint'.tr(),
                isNumber: false,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
              ),
              child: Text('payroll.mark_paid_confirm_btn'.tr()),
            ),
          ],
        );
      },
    );
    final refText = refCtrl.text.trim();
    refCtrl.dispose();

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);
    final paid = await _service.markPayrollPaid(
      year: _selectedYear,
      month: _selectedMonth,
      items: _payrollItems,
      paymentReference: refText,
    );
    if (!mounted) return;
    setState(() {
      _payrollItems = paid;
      _isSubmitting = false;
    });
    showGlassToast(
      context,
      'payroll.mark_paid_success'.tr(),
      customColor: const Color(0xFF3B82F6),
    );
  }

  Future<void> _downloadPayslipPdf(MonthlyPayrollItem item) async {
    try {
      final profile = await _businessService.getBusinessProfile();
      final bizName = profile?['business_name']?.toString() ?? 'Perniagaan Ngam';
      final bizAddr = profile?['address']?.toString();
      final ssm = profile?['ssm_number']?.toString();

      await PayslipPdfService.generateAndDownloadPayslip(
        item: item,
        businessName: bizName,
        businessAddress: bizAddr,
        businessRegistrationNo: ssm,
      );
      if (mounted) {
        showGlassToast(
          context,
          'payroll.payslip_pdf_success'.tr(),
          customColor: const Color(0xFF10B981),
        );
      }
    } catch (_) {
      if (mounted) {
        showGlassToast(
          context,
          'payroll.payslip_pdf_failed'.tr(),
          isError: true,
        );
      }
    }
  }

  void _openAdjustmentDialog(MonthlyPayrollItem item) {
    final autoOtRate = MalaysiaPayrollCalculator.defaultHourlyOtRate(item.baseSalary);
    final otHoursCtrl = TextEditingController(
      text: item.overtimeHours > 0 ? item.overtimeHours.toStringAsFixed(1) : '',
    );
    final otPayCtrl = TextEditingController(
      text: item.overtimePay > 0 ? item.overtimePay.toStringAsFixed(2) : '',
    );
    final claimsCtrl = TextEditingController(
      text: item.claimsReimbursement > 0
          ? item.claimsReimbursement.toStringAsFixed(2)
          : '',
    );
    final bonusCtrl = TextEditingController(
      text: item.bonusOrAllowance > 0
          ? item.bonusOrAllowance.toStringAsFixed(2)
          : '',
    );
    final unpaidDaysCtrl = TextEditingController(
      text: item.unpaidLeaveDays > 0
          ? item.unpaidLeaveDays.toStringAsFixed(1)
          : '',
    );
    final deductCtrl = TextEditingController(
      text: item.penaltyOrDeduction > 0
          ? item.penaltyOrDeduction.toStringAsFixed(2)
          : '',
    );

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.handleColor(isDark),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'payroll.adjust_title'.tr(args: [item.staffName]),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${item.designation} (${item.staffCode})',
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _buildField(
                        'payroll.adjust_ot_hours'
                            .tr(args: [autoOtRate.toStringAsFixed(2)]),
                        otHoursCtrl,
                        isDark,
                        onChanged: (v) {
                          final hrs = double.tryParse(v) ?? 0.0;
                          if (autoOtRate > 0) {
                            otPayCtrl.text = (hrs * autoOtRate).toStringAsFixed(2);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildField('payroll.adjust_ot_pay'.tr(), otPayCtrl, isDark),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _buildField('payroll.adjust_claims'.tr(), claimsCtrl, isDark),
                const SizedBox(height: 10),
                _buildField('payroll.adjust_bonus'.tr(), bonusCtrl, isDark),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildField(
                        'payroll.adjust_unpaid_days'.tr(),
                        unpaidDaysCtrl,
                        isDark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildField('payroll.adjust_penalty'.tr(), deductCtrl, isDark),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: () async {
                      final newOtHrs = double.tryParse(otHoursCtrl.text) ?? 0.0;
                      final newOtPay = double.tryParse(otPayCtrl.text) ?? 0.0;
                      final newClaims = double.tryParse(claimsCtrl.text) ?? 0.0;
                      final newBonus = double.tryParse(bonusCtrl.text) ?? 0.0;
                      final newUnpaidDays =
                          double.tryParse(unpaidDaysCtrl.text) ?? 0.0;
                      final newUnpaidDeduct =
                          MalaysiaPayrollCalculator.unpaidLeaveDeduction(
                        item.baseSalary,
                        newUnpaidDays,
                      );
                      final newDeduct = double.tryParse(deductCtrl.text) ?? 0.0;

                      final updated = item.copyWith(
                        overtimeHours: newOtHrs,
                        overtimePay: newOtPay,
                        claimsReimbursement: newClaims,
                        bonusOrAllowance: newBonus,
                        unpaidLeaveDays: newUnpaidDays,
                        unpaidLeaveDeduction: newUnpaidDeduct,
                        penaltyOrDeduction: newDeduct,
                      );
                      await _service.updatePayrollItem(updated);

                      if (mounted) {
                        setState(() {
                          final idx = _payrollItems
                              .indexWhere((p) => p.staffId == item.staffId);
                          if (idx != -1) _payrollItems[idx] = updated;
                        });
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        showGlassToast(context, 'payroll.adjustment_saved'.tr());
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'payroll.save_adjustment_btn'.tr(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openEditSettingDialog(StaffPayrollSetting setting) {
    final baseCtrl =
        TextEditingController(text: setting.baseSalary.toStringAsFixed(2));
    final allowCtrl =
        TextEditingController(text: setting.fixedAllowance.toStringAsFixed(2));
    final otRateCtrl =
        TextEditingController(text: setting.hourlyOtRate.toStringAsFixed(2));
    final srvCommCtrl = TextEditingController(
        text: setting.serviceCommissionRate.toStringAsFixed(1));
    final prodCommCtrl = TextEditingController(
        text: setting.productCommissionRate.toStringAsFixed(1));
    final epfRateCtrl = TextEditingController(
        text: setting.epfEmployeeRate.toStringAsFixed(1));
    final pcbOverrideCtrl = TextEditingController(
        text: setting.pcbMonthlyOverride.toStringAsFixed(2));
    final bankNameCtrl = TextEditingController(text: setting.bankName ?? '');
    final bankAccCtrl =
        TextEditingController(text: setting.bankAccountNumber ?? '');
    final bankHolderCtrl =
        TextEditingController(text: setting.bankAccountHolder ?? '');
    final epfNoCtrl = TextEditingController(text: setting.epfNumber ?? '');
    final socsoNoCtrl = TextEditingController(text: setting.socsoNumber ?? '');
    final taxNoCtrl = TextEditingController(text: setting.taxNumber ?? '');

    String citizenship = setting.citizenship;
    String ageGroup = setting.ageGroup;
    String marital = setting.maritalStatus;
    int children = setting.childrenCount;
    bool epf = setting.epfEnabled;
    bool socso = setting.socsoEnabled;
    bool eis = setting.eisEnabled;
    bool pcb = setting.pcbEnabled;
    bool hrdf = setting.hrdfEnabled;

    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setMState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final emeraldAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF34D399), isDark);
            final blueAccent = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.90,
              ),
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'payroll.settings_title'.tr(args: [setting.staffName]),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${setting.staffCode} • ${setting.designation}',
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(
                          child: _buildField(
                              'payroll.field_base_salary'.tr(), baseCtrl, isDark),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildField(
                              'payroll.field_fixed_allowance'.tr(), allowCtrl, isDark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildField('payroll.field_hourly_ot_rate'.tr(), otRateCtrl, isDark),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildField(
                              'payroll.field_service_comm'.tr(), srvCommCtrl, isDark),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildField(
                              'payroll.field_product_comm'.tr(), prodCommCtrl, isDark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    Text(
                      'payroll.section_statutory'.tr(),
                      style: TextStyle(
                        color: emeraldAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Citizenship chips
                    Text(
                      'payroll.field_citizenship'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        _choicePill(
                          'payroll.cit_malaysian'.tr(),
                          citizenship == 'malaysian',
                          () => setMState(() => citizenship = 'malaysian'),
                          isDark,
                        ),
                        _choicePill(
                          'payroll.cit_pr'.tr(),
                          citizenship == 'pr',
                          () => setMState(() => citizenship = 'pr'),
                          isDark,
                        ),
                        _choicePill(
                          'payroll.cit_foreign'.tr(),
                          citizenship == 'foreign',
                          () => setMState(() => citizenship = 'foreign'),
                          isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Age group chips
                    Text(
                      'payroll.field_age_group'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        _choicePill(
                          'payroll.age_under_60'.tr(),
                          ageGroup == 'under_60',
                          () => setMState(() => ageGroup = 'under_60'),
                          isDark,
                        ),
                        _choicePill(
                          'payroll.age_60_plus'.tr(),
                          ageGroup == '60_and_above',
                          () => setMState(() => ageGroup = '60_and_above'),
                          isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'payroll.toggle_epf'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                      subtitle: Text(
                        'payroll.toggle_epf_sub'.tr(args: [epfRateCtrl.text]),
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                      ),
                      value: epf,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) => setMState(() => epf = val),
                    ),
                    if (epf && citizenship != 'foreign' && ageGroup == 'under_60')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildField(
                            'payroll.field_epf_rate'.tr(), epfRateCtrl, isDark),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'payroll.toggle_socso'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                      value: socso,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) => setMState(() => socso = val),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'payroll.toggle_eis'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                      value: eis,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) => setMState(() => eis = val),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'payroll.toggle_pcb'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                      value: pcb,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) => setMState(() => pcb = val),
                    ),
                    if (pcb) ...[
                      _buildField(
                          'payroll.field_pcb_override'.tr(), pcbOverrideCtrl, isDark),
                      const SizedBox(height: 8),
                      Text(
                        'payroll.field_marital'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _choicePill(
                            'payroll.marital_single'.tr(),
                            marital == 'single',
                            () => setMState(() => marital = 'single'),
                            isDark,
                          ),
                          _choicePill(
                            'payroll.marital_married_working'.tr(),
                            marital == 'married_spouse_working',
                            () => setMState(
                                () => marital = 'married_spouse_working'),
                            isDark,
                          ),
                          _choicePill(
                            'payroll.marital_married_not_working'.tr(),
                            marital == 'married_spouse_not_working',
                            () => setMState(
                                () => marital = 'married_spouse_not_working'),
                            isDark,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'payroll.field_children'.tr(),
                            style: TextStyle(
                                color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                          ),
                          Row(
                            children: [
                              IconButton(
                                onPressed: children > 0
                                    ? () => setMState(() => children--)
                                    : null,
                                icon: HugeIcon(
                                  icon: HugeIcons.strokeRoundedRemoveCircle,
                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                  size: 20,
                                ),
                              ),
                              Text(
                                '$children',
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              IconButton(
                                onPressed: children < 12
                                    ? () => setMState(() => children++)
                                    : null,
                                icon: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedAddCircle,
                                  color: Color(0xFF10B981),
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'payroll.toggle_hrdf'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      ),
                      value: hrdf,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) => setMState(() => hrdf = val),
                    ),
                    const SizedBox(height: 14),

                    Text(
                      'payroll.section_bank_ids'.tr(),
                      style: TextStyle(
                        color: blueAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildField(
                      'payroll.field_bank_name'.tr(),
                      bankNameCtrl,
                      isDark,
                      isNumber: false,
                    ),
                    const SizedBox(height: 10),
                    _buildField(
                      'payroll.field_bank_account'.tr(),
                      bankAccCtrl,
                      isDark,
                      isNumber: false,
                    ),
                    const SizedBox(height: 10),
                    _buildField(
                      'payroll.field_bank_holder'.tr(),
                      bankHolderCtrl,
                      isDark,
                      isNumber: false,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildField(
                            'payroll.field_epf_no'.tr(),
                            epfNoCtrl,
                            isDark,
                            isNumber: false,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildField(
                            'payroll.field_socso_no'.tr(),
                            socsoNoCtrl,
                            isDark,
                            isNumber: false,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildField(
                      'payroll.field_tax_no'.tr(),
                      taxNoCtrl,
                      isDark,
                      isNumber: false,
                    ),
                    const SizedBox(height: 18),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () async {
                          final updated = setting.copyWith(
                            baseSalary:
                                double.tryParse(baseCtrl.text) ?? setting.baseSalary,
                            fixedAllowance:
                                double.tryParse(allowCtrl.text) ?? 0.0,
                            hourlyOtRate:
                                double.tryParse(otRateCtrl.text) ?? 0.0,
                            serviceCommissionRate:
                                double.tryParse(srvCommCtrl.text) ??
                                    setting.serviceCommissionRate,
                            productCommissionRate:
                                double.tryParse(prodCommCtrl.text) ??
                                    setting.productCommissionRate,
                            citizenship: citizenship,
                            ageGroup: ageGroup,
                            maritalStatus: marital,
                            childrenCount: children,
                            epfEnabled: epf,
                            epfEmployeeRate:
                                double.tryParse(epfRateCtrl.text) ?? 11.0,
                            socsoEnabled: socso,
                            eisEnabled: eis,
                            pcbEnabled: pcb,
                            pcbMonthlyOverride:
                                double.tryParse(pcbOverrideCtrl.text) ?? 0.0,
                            hrdfEnabled: hrdf,
                            bankName: bankNameCtrl.text.trim(),
                            bankAccountNumber: bankAccCtrl.text.trim(),
                            bankAccountHolder: bankHolderCtrl.text.trim(),
                            epfNumber: epfNoCtrl.text.trim(),
                            socsoNumber: socsoNoCtrl.text.trim(),
                            taxNumber: taxNoCtrl.text.trim(),
                          );

                          await _service.updateStaffPayrollSetting(updated);
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadData(forceRefresh: true);
                          if (mounted) {
                            showGlassToast(
                              context,
                              'payroll.settings_saved'.tr(),
                              customColor: const Color(0xFF10B981),
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF3B82F6),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          'payroll.save_settings_btn'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _choicePill(String label, bool active, VoidCallback onTap, bool isDark) {
    final activeText = isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.14)
              : NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: active
                ? const Color(0xFF10B981)
                : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? activeText : NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl,
    bool isDark, {
    String? hint,
    bool isNumber = true,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          onChanged: onChanged,
          keyboardType: isNumber
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: TextStyle(
            color: NgamSurfaceTokens.textPrimary(isDark),
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      ],
    );
  }

  String _sanitizeCsvField(String val) {
    String clean = val.replaceAll('"', '""').trim();
    if (clean.startsWith('=') ||
        clean.startsWith('+') ||
        clean.startsWith('-') ||
        clean.startsWith('@')) {
      clean = "'$clean";
    }
    return '"$clean"';
  }

  Future<void> _exportPayrollCsv() async {
    showGlassToast(context, 'export.preparing'.tr());
    try {
      final profile = await _businessService.getBusinessProfile();
      final bizName = profile?['business_name']?.toString() ?? 'Perniagaan Ngam';

      final mm = _selectedMonth.toString().padLeft(2, '0');
      final buffer = StringBuffer();
      buffer.writeln(
          'PENYATA GAJI & BANK PAYOUT - ${_sanitizeCsvField(bizName)} ($_selectedYear-$mm)');
      buffer.writeln('Jumlah Gaji Bersih: RM ${_totalNetPayout.toStringAsFixed(2)}');
      buffer.writeln(
          'Jumlah Caruman Majikan: RM ${_totalEmployerStatutory.toStringAsFixed(2)}');
      buffer.writeln(
          'Jumlah Kos Majikan: RM ${_totalEmployerCost.toStringAsFixed(2)}');
      buffer.writeln('');
      buffer.writeln(
          'Rujukan,ID_Staf,Nama_Pekerja,Jawatan,Bank,No_Akaun,Gaji_Pokok,Elaun_Tetap,Komisen,OT,Tuntutan,Bonus,Gaji_Kasar,KWSP_Pekerja,PERKESO_Pekerja,SIP_Pekerja,PCB,Cuti_Tanpa_Gaji,Potongan_Lain,Gaji_Bersih,KWSP_Majikan,PERKESO_Majikan,SIP_Majikan,HRDF,Status');

      for (final item in _payrollItems) {
        final comm = item.serviceCommission + item.productCommission;
        buffer.writeln([
          _sanitizeCsvField(item.payslipRef),
          _sanitizeCsvField(item.staffCode),
          _sanitizeCsvField(item.staffName),
          _sanitizeCsvField(item.designation),
          _sanitizeCsvField(item.bankName ?? ''),
          _sanitizeCsvField(item.bankAccountNumber ?? ''),
          item.baseSalary.toStringAsFixed(2),
          item.fixedAllowance.toStringAsFixed(2),
          comm.toStringAsFixed(2),
          item.overtimePay.toStringAsFixed(2),
          item.claimsReimbursement.toStringAsFixed(2),
          item.bonusOrAllowance.toStringAsFixed(2),
          item.grossPay.toStringAsFixed(2),
          item.epfEmployee.toStringAsFixed(2),
          item.socsoEmployee.toStringAsFixed(2),
          item.eisEmployee.toStringAsFixed(2),
          item.pcbTax.toStringAsFixed(2),
          item.unpaidLeaveDeduction.toStringAsFixed(2),
          item.penaltyOrDeduction.toStringAsFixed(2),
          item.netPay.toStringAsFixed(2),
          item.epfEmployer.toStringAsFixed(2),
          item.socsoEmployer.toStringAsFixed(2),
          item.eisEmployer.toStringAsFixed(2),
          item.hrdfEmployer.toStringAsFixed(2),
          _sanitizeCsvField(item.status.toUpperCase()),
        ].join(','));
      }

      await saveAndDownloadCsv(
        csvContent: buffer.toString(),
        fileName: 'Payroll_${_selectedYear}_$mm.csv',
      );

      if (mounted) showGlassToast(context, 'export.csv_success'.tr());
    } catch (_) {
      if (mounted) {
        showGlassToast(context, 'export.export_failed'.tr(), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'payroll.page_title'.tr(),
      subtitle: 'payroll.page_subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedRefresh,
          tooltip: 'common.refresh'.tr(),
          onTap: () => _loadData(forceRefresh: true),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedDownload04,
          tooltip: 'payroll.export_bank_csv'.tr(),
          onTap: _exportPayrollCsv,
        ),
      ],
      bottomTabBar: TabBar(
        controller: _tabController,
        tabs: [
          Tab(text: 'payroll.tab_run'.tr()),
          Tab(text: 'payroll.tab_settings'.tr()),
          Tab(text: 'payroll.tab_calculator'.tr()),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF10B981)),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildPayrollRunTab(isDark),
                _buildSettingsTab(isDark),
                _buildCalculatorTab(isDark),
              ],
            ),
    );
  }

  Color _readablePayrollAccent(Color color, bool isDark) {
    if (isDark) return color;
    final val = color.toARGB32();
    if (val == 0xFF60A5FA) return const Color(0xFF2563EB);
    if (val == 0xFFFB7185) return const Color(0xFFE11D48);
    return NgamSurfaceTokens.readableAccent(color, isDark);
  }

  Widget _buildPayrollRunTab(bool isDark) {
    final status = _runStatus;
    return RefreshIndicator(
      color: const Color(0xFF10B981),
      backgroundColor: NgamSurfaceTokens.cardBg(isDark),
      onRefresh: () => _loadData(forceRefresh: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 120, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Period Navigator
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => _shiftMonth(-1),
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 18,
                    ),
                  ),
                  Column(
                    children: [
                      Text(
                        _periodLabel.toUpperCase(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                      Text(
                        'payroll.sync_teams_hint'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    onPressed: _canGoNextMonth ? () => _shiftMonth(1) : null,
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowRight01,
                      color: _canGoNextMonth
                          ? NgamSurfaceTokens.iconMuted(isDark)
                          : NgamSurfaceTokens.textMuted(isDark).withValues(alpha: 0.4),
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            _buildHeroSummaryCard(status, isDark),
            const SizedBox(height: 16),

            // Action Bar
            Row(
              children: [
                Expanded(
                  child: Text(
                    'payroll.staff_list_title'
                        .tr(args: ['${_payrollItems.length}']),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (status == 'draft' && _payrollItems.isNotEmpty)
                  ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _approvePayroll,
                    icon: const HugeIcon(
                      icon: HugeIcons.strokeRoundedCheckmarkBadge01,
                      color: Colors.white,
                      size: 16,
                    ),
                    label: Text(
                      'payroll.approve_btn'.tr(),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  )
                else if (status == 'approved' && _payrollItems.isNotEmpty)
                  ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _markPayrollPaid,
                    icon: const HugeIcon(
                      icon: HugeIcons.strokeRoundedMoney03,
                      color: Colors.white,
                      size: 16,
                    ),
                    label: Text(
                      'payroll.mark_paid_btn'.tr(),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            if (_payrollItems.isEmpty)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
                decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedUserGroup,
                        color: Color(0xFF10B981),
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'payroll.empty_staff_title'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'payroll.empty_staff_desc'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._payrollItems.map((i) => _buildPayrollItemCard(i, isDark)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroSummaryCard(String status, bool isDark) {
    final Color statusColor = status == 'paid'
        ? const Color(0xFF3B82F6)
        : (status == 'approved'
            ? const Color(0xFF10B981)
            : const Color(0xFFD97706));
    final String statusText = status == 'paid'
        ? 'payroll.status_paid'.tr()
        : (status == 'approved'
            ? 'payroll.status_approved'.tr()
            : 'payroll.status_draft'.tr());
    final emeraldAccent = _readablePayrollAccent(const Color(0xFF34D399), isDark);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  const Color(0xFF10B981).withValues(alpha: 0.22),
                  const Color(0xFF1E1E1E),
                ]
              : [
                  const Color(0xFF10B981).withValues(alpha: 0.12),
                  Colors.white,
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.38 : 0.28),
        ),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'payroll.net_payout_label'.tr().toUpperCase(),
                style: TextStyle(
                  color: emeraldAccent,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.20 : 0.14),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            fmt.format(_totalNetPayout),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _miniHeroMetric(
                  'payroll.employer_cost_label'.tr(),
                  fmt.format(_totalEmployerCost),
                  const Color(0xFF60A5FA),
                  isDark,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniHeroMetric(
                  'payroll.employer_statutory_label'.tr(),
                  fmt.format(_totalEmployerStatutory),
                  const Color(0xFFFBBF24),
                  isDark,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniHeroMetric(
                  'payroll.commissions_label'.tr(),
                  fmt.format(_totalCommissions),
                  const Color(0xFFA78BFA),
                  isDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniHeroMetric(String label, String value, Color accent, bool isDark) {
    final displayAccent = _readablePayrollAccent(accent, isDark);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withValues(alpha: 0.25)
            : NgamSurfaceTokens.subCardBg(isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: displayAccent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: displayAccent,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPayrollItemCard(MonthlyPayrollItem item, bool isDark) {
    final totalComm = item.serviceCommission + item.productCommission;
    final emeraldAccent = _readablePayrollAccent(const Color(0xFF34D399), isDark);
    final blueAccent = _readablePayrollAccent(const Color(0xFF60A5FA), isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.16),
                child: Text(
                  item.staffName.isNotEmpty
                      ? item.staffName[0].toUpperCase()
                      : 'S',
                  style: TextStyle(
                    color: emeraldAccent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.staffName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${item.designation} • ${item.staffCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt.format(item.netPay),
                    style: TextStyle(
                      color: emeraldAccent,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'payroll.net_pay_label'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Ngam Teams synced badges
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (item.workingDaysPresent > 0)
                _smallPill(
                  'payroll.attendance_badge'
                      .tr(args: ['${item.workingDaysPresent}']),
                  const Color(0xFF38BDF8),
                  isDark,
                ),
              if (item.overtimeHours > 0)
                _smallPill(
                  'payroll.ot_badge'
                      .tr(args: [item.overtimeHours.toStringAsFixed(1)]),
                  const Color(0xFFFBBF24),
                  isDark,
                ),
              if (item.unpaidLeaveDays > 0)
                _smallPill(
                  'payroll.unpaid_leave_badge'
                      .tr(args: [item.unpaidLeaveDays.toStringAsFixed(1)]),
                  const Color(0xFFFB7185),
                  isDark,
                ),
              if (item.acknowledgedAt != null)
                _smallPill(
                  'payroll.acknowledged_badge'.tr(),
                  const Color(0xFF10B981),
                  isDark,
                ),
            ],
          ),

          Divider(height: 20, color: NgamSurfaceTokens.divider(isDark)),

          // Itemized Breakdown
          _lineItem('payroll.base_salary'.tr(), fmt.format(item.baseSalary), isDark),
          if (item.fixedAllowance > 0)
            _lineItem('payroll.fixed_allowance'.tr(),
                '+ ${fmt.format(item.fixedAllowance)}', isDark),
          if (totalComm > 0)
            _lineItem(
                'payroll.commissions_label'.tr(), '+ ${fmt.format(totalComm)}', isDark),
          if (item.overtimePay > 0)
            _lineItem('payroll.overtime_pay'.tr(),
                '+ ${fmt.format(item.overtimePay)}', isDark),
          if (item.claimsReimbursement > 0)
            _lineItem('payroll.claims_reimb'.tr(),
                '+ ${fmt.format(item.claimsReimbursement)}', isDark),
          if (item.bonusOrAllowance > 0)
            _lineItem('payroll.bonus_label'.tr(),
                '+ ${fmt.format(item.bonusOrAllowance)}', isDark),
          if (item.epfEmployee > 0)
            _lineItem(
              '${'payroll.epf_label'.tr()} (${item.epfEmployeeRate.toStringAsFixed(0)}%)',
              '- ${fmt.format(item.epfEmployee)}',
              isDark,
              isDeduction: true,
            ),
          if (item.socsoEmployee > 0)
            _lineItem(
              'payroll.socso_label'.tr(),
              '- ${fmt.format(item.socsoEmployee)}',
              isDark,
              isDeduction: true,
            ),
          if (item.eisEmployee > 0)
            _lineItem(
              'payroll.eis_label'.tr(),
              '- ${fmt.format(item.eisEmployee)}',
              isDark,
              isDeduction: true,
            ),
          if (item.pcbTax > 0)
            _lineItem(
              'payroll.pcb_label'.tr(),
              '- ${fmt.format(item.pcbTax)}',
              isDark,
              isDeduction: true,
            ),
          if (item.unpaidLeaveDeduction > 0)
            _lineItem(
              'payroll.unpaid_leave'.tr(),
              '- ${fmt.format(item.unpaidLeaveDeduction)}',
              isDark,
              isDeduction: true,
            ),
          if (item.penaltyOrDeduction > 0)
            _lineItem(
              'payroll.other_deduction'.tr(),
              '- ${fmt.format(item.penaltyOrDeduction)}',
              isDark,
              isDeduction: true,
            ),

          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (!item.isLocked)
                TextButton.icon(
                  onPressed: () => _openAdjustmentDialog(item),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedPencilEdit02,
                    color: blueAccent,
                    size: 15,
                  ),
                  label: Text(
                    'payroll.adjust_btn'.tr(),
                    style: TextStyle(
                      color: blueAccent,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _downloadPayslipPdf(item),
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedPdf01,
                  color: emeraldAccent,
                  size: 15,
                ),
                label: Text(
                  'payroll.payslip_pdf_btn'.tr(),
                  style: TextStyle(
                    color: emeraldAccent,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lineItem(String label, String val, bool isDark, {bool isDeduction = false}) {
    final deductColor = _readablePayrollAccent(const Color(0xFFFB7185), isDark);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
          Text(
            val,
            style: TextStyle(
              color: isDeduction ? deductColor : NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _smallPill(String label, Color color, bool isDark, {bool isNeutral = false}) {
    final displayColor = isNeutral
        ? NgamSurfaceTokens.textSecondary(isDark)
        : _readablePayrollAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: displayColor.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: displayColor.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: displayColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildSettingsTab(bool isDark) {
    final blueAccent = _readablePayrollAccent(const Color(0xFF60A5FA), isDark);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 120, 16, 40),
      itemCount: _settings.length,
      itemBuilder: (context, idx) {
        final s = _settings[idx];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(15),
          decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.staffName,
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${s.designation} • ${s.staffCode}',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _openEditSettingDialog(s),
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedSettings01,
                      color: blueAccent,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _smallPill(
                    '${'payroll.base_salary'.tr()}: ${fmt.format(s.baseSalary)}',
                    const Color(0xFF10B981),
                    isDark,
                  ),
                  if (s.fixedAllowance > 0)
                    _smallPill(
                      '+${fmt.format(s.fixedAllowance)}',
                      const Color(0xFF38BDF8),
                      isDark,
                    ),
                  if (s.epfEnabled)
                    _smallPill(
                      '${'payroll.epf_label'.tr()} ${s.epfEmployeeRate.toStringAsFixed(0)}%',
                      const Color(0xFFA78BFA),
                      isDark,
                    ),
                  if (s.socsoEnabled)
                    _smallPill('payroll.socso_label'.tr(), const Color(0xFFFBBF24), isDark),
                  if (s.eisEnabled)
                    _smallPill('payroll.eis_label'.tr(), const Color(0xFF60A5FA), isDark),
                  if (s.pcbEnabled)
                    _smallPill('payroll.pcb_label'.tr(), const Color(0xFFFB7185), isDark),
                  if (s.hrdfEnabled)
                    _smallPill('payroll.hrdf_label'.tr(), const Color(0xFF34D399), isDark),
                  if (s.bankName != null && s.bankName!.isNotEmpty)
                    _smallPill(
                      '${s.bankName} ${s.bankAccountMasked}',
                      NgamSurfaceTokens.textSecondary(isDark),
                      isDark,
                      isNeutral: true,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCalculatorTab(bool isDark) {
    final base = double.tryParse(_calcBaseCtrl.text) ?? 0.0;
    final allow = double.tryParse(_calcAllowCtrl.text) ?? 0.0;
    final ot = double.tryParse(_calcOtCtrl.text) ?? 0.0;
    final epfRate = double.tryParse(_calcEpfRateCtrl.text) ?? 11.0;

    final res = MalaysiaPayrollCalculator.calculate(
      baseSalary: base,
      fixedAllowance: allow,
      overtimePay: ot,
      epfEnabled: _calcEpf,
      epfEmployeeRate: epfRate,
      socsoEnabled: _calcSocso,
      eisEnabled: _calcEis,
      pcbEnabled: _calcPcb,
      hrdfEnabled: _calcHrdf,
      citizenship: _calcCitizenship,
      ageGroup: _calcAgeGroup,
      maritalStatus: _calcMarital,
      childrenCount: _calcChildren,
    );

    final blueAccent = _readablePayrollAccent(const Color(0xFF60A5FA), isDark);
    final deductAccent = _readablePayrollAccent(const Color(0xFFFB7185), isDark);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 120, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Live Result Hero Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [
                        const Color(0xFF2563EB).withValues(alpha: 0.25),
                        const Color(0xFF1E1E1E),
                      ]
                    : [
                        const Color(0xFF2563EB).withValues(alpha: 0.12),
                        Colors.white,
                      ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.40 : 0.28),
              ),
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
                Text(
                  'payroll.calc_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'payroll.calc_subtitle'.tr(),
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _miniHeroMetric(
                        'payroll.calc_employee_takehome'.tr(),
                        fmt.format(res.netPay),
                        const Color(0xFF34D399),
                        isDark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _miniHeroMetric(
                        'payroll.calc_employer_total'.tr(),
                        fmt.format(res.employerTotalCost),
                        const Color(0xFF60A5FA),
                        isDark,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Inputs Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildField(
                        'payroll.field_base_salary'.tr(),
                        _calcBaseCtrl,
                        isDark,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildField(
                        'payroll.field_fixed_allowance'.tr(),
                        _calcAllowCtrl,
                        isDark,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildField(
                        'payroll.adjust_ot_pay'.tr(),
                        _calcOtCtrl,
                        isDark,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildField(
                        'payroll.field_epf_rate'.tr(),
                        _calcEpfRateCtrl,
                        isDark,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _choicePill(
                      'payroll.cit_malaysian'.tr(),
                      _calcCitizenship == 'malaysian',
                      () => setState(() => _calcCitizenship = 'malaysian'),
                      isDark,
                    ),
                    _choicePill(
                      'payroll.cit_foreign'.tr(),
                      _calcCitizenship == 'foreign',
                      () => setState(() => _calcCitizenship = 'foreign'),
                      isDark,
                    ),
                    _choicePill(
                      'payroll.age_under_60'.tr(),
                      _calcAgeGroup == 'under_60',
                      () => setState(() => _calcAgeGroup = 'under_60'),
                      isDark,
                    ),
                    _choicePill(
                      'payroll.age_60_plus'.tr(),
                      _calcAgeGroup == '60_and_above',
                      () => setState(() => _calcAgeGroup = '60_and_above'),
                      isDark,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _choicePill('payroll.epf_label'.tr(), _calcEpf,
                        () => setState(() => _calcEpf = !_calcEpf), isDark),
                    _choicePill('payroll.socso_label'.tr(), _calcSocso,
                        () => setState(() => _calcSocso = !_calcSocso), isDark),
                    _choicePill('payroll.eis_label'.tr(), _calcEis,
                        () => setState(() => _calcEis = !_calcEis), isDark),
                    _choicePill('payroll.pcb_label'.tr(), _calcPcb,
                        () => setState(() => _calcPcb = !_calcPcb), isDark),
                    _choicePill('payroll.hrdf_label'.tr(), _calcHrdf,
                        () => setState(() => _calcHrdf = !_calcHrdf), isDark),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Breakdown Details Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'payroll.calc_employee_deductions'.tr(),
                  style: TextStyle(
                    color: deductAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                _lineItem('payroll.gross_label'.tr(), fmt.format(res.grossPay), isDark),
                _lineItem('payroll.epf_label'.tr(), '- ${fmt.format(res.epfEmployee)}',
                    isDark, isDeduction: true),
                _lineItem('payroll.socso_label'.tr(), '- ${fmt.format(res.socsoEmployee)}',
                    isDark, isDeduction: true),
                _lineItem('payroll.eis_label'.tr(), '- ${fmt.format(res.eisEmployee)}',
                    isDark, isDeduction: true),
                _lineItem('payroll.pcb_label'.tr(), '- ${fmt.format(res.pcbTax)}',
                    isDark, isDeduction: true),
                Divider(height: 20, color: NgamSurfaceTokens.divider(isDark)),
                Text(
                  'payroll.calc_employer_contributions'.tr(),
                  style: TextStyle(
                    color: blueAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                _lineItem('payroll.epf_label'.tr(), fmt.format(res.epfEmployer), isDark),
                _lineItem('payroll.socso_label'.tr(), fmt.format(res.socsoEmployer), isDark),
                _lineItem('payroll.eis_label'.tr(), fmt.format(res.eisEmployer), isDark),
                _lineItem('payroll.hrdf_label'.tr(), fmt.format(res.hrdfEmployer), isDark),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final text = '''Malaysia Payroll Simulation (Ngam Business)
Gross Pay: ${fmt.format(res.grossPay)}
EPF (Emp/Er): ${fmt.format(res.epfEmployee)} / ${fmt.format(res.epfEmployer)}
SOCSO (Emp/Er): ${fmt.format(res.socsoEmployee)} / ${fmt.format(res.socsoEmployer)}
EIS (Emp/Er): ${fmt.format(res.eisEmployee)} / ${fmt.format(res.eisEmployer)}
PCB / MTD: ${fmt.format(res.pcbTax)}
HRD Corp (1%): ${fmt.format(res.hrdfEmployer)}
Net Pay (Take-Home): ${fmt.format(res.netPay)}
Total Employer Cost: ${fmt.format(res.employerTotalCost)}''';
                      Clipboard.setData(ClipboardData(text: text));
                      showGlassToast(context, 'payroll.calc_copied'.tr());
                    },
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedCopy01,
                      color: blueAccent,
                      size: 16,
                    ),
                    label: Text(
                      'payroll.calc_copy_btn'.tr(),
                      style: TextStyle(
                        color: blueAccent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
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
