// =============================================================================
// StaffPayrollModel — Complete Malaysia Payroll compensation, statutory settings
// & immutable monthly payslip snapshots synced with Ngam Teams
// =============================================================================

import 'malaysia_payroll_calculator.dart';

class StaffPayrollSetting {
  final String staffId;
  final String? userId;
  final String staffName;
  final String staffCode;
  final String designation;

  // Compensation
  final double baseSalary;
  final double fixedAllowance;
  final double hourlyOtRate; // 0 = auto Employment Act 1955 formula (base/26/8*1.5)
  final double serviceCommissionRate; // e.g. 35.0 = 35%
  final double productCommissionRate; // e.g. 10.0 = 10%

  // Malaysia Statutory Configuration
  final String employmentType; // 'full_time' | 'part_time' | 'contract' | 'intern'
  final String citizenship; // 'malaysian' | 'pr' | 'foreign'
  final String ageGroup; // 'under_60' | '60_and_above'
  final bool epfEnabled;
  final double epfEmployeeRate; // default 11.0%
  final bool socsoEnabled;
  final bool eisEnabled;
  final bool pcbEnabled;
  final double pcbMonthlyOverride;
  final bool hrdfEnabled;
  final String maritalStatus; // 'single' | 'married_spouse_working' | 'married_spouse_not_working'
  final int childrenCount;

  // Statutory & Bank Identifiers
  final String? epfNumber;
  final String? socsoNumber;
  final String? taxNumber;
  final String? bankName;
  final String? bankAccountNumber;
  final String? bankAccountHolder;

  const StaffPayrollSetting({
    required this.staffId,
    this.userId,
    required this.staffName,
    required this.staffCode,
    required this.designation,
    this.baseSalary = 0.0,
    this.fixedAllowance = 0.0,
    this.hourlyOtRate = 0.0,
    this.serviceCommissionRate = 0.0,
    this.productCommissionRate = 0.0,
    this.employmentType = 'full_time',
    this.citizenship = 'malaysian',
    this.ageGroup = 'under_60',
    this.epfEnabled = true,
    this.epfEmployeeRate = 11.0,
    this.socsoEnabled = true,
    this.eisEnabled = true,
    this.pcbEnabled = false,
    this.pcbMonthlyOverride = 0.0,
    this.hrdfEnabled = false,
    this.maritalStatus = 'single',
    this.childrenCount = 0,
    this.epfNumber,
    this.socsoNumber,
    this.taxNumber,
    this.bankName,
    this.bankAccountNumber,
    this.bankAccountHolder,
  });

  double get effectiveHourlyOtRate => hourlyOtRate > 0
      ? hourlyOtRate
      : MalaysiaPayrollCalculator.defaultHourlyOtRate(baseSalary);

  String get bankAccountMasked =>
      MalaysiaPayrollCalculator.maskBankAccount(bankAccountNumber);

  factory StaffPayrollSetting.fromJson(Map<String, dynamic> json) {
    return StaffPayrollSetting(
      staffId: json['staff_id']?.toString() ?? '',
      userId: json['user_id']?.toString(),
      staffName: json['staff_name'] as String? ?? 'Staff',
      staffCode: json['staff_code'] as String? ?? 'STF-001',
      designation: json['designation'] as String? ?? 'Staff',
      baseSalary: (json['base_salary'] as num?)?.toDouble() ?? 0.0,
      fixedAllowance: (json['fixed_allowance'] as num?)?.toDouble() ?? 0.0,
      hourlyOtRate: (json['hourly_ot_rate'] as num?)?.toDouble() ?? 0.0,
      serviceCommissionRate:
          (json['service_commission_rate'] as num?)?.toDouble() ?? 0.0,
      productCommissionRate:
          (json['product_commission_rate'] as num?)?.toDouble() ?? 0.0,
      employmentType: json['employment_type'] as String? ?? 'full_time',
      citizenship: json['citizenship'] as String? ?? 'malaysian',
      ageGroup: json['age_group'] as String? ?? 'under_60',
      epfEnabled: json['epf_enabled'] as bool? ?? false,
      epfEmployeeRate:
          (json['epf_employee_rate'] as num?)?.toDouble() ?? 11.0,
      socsoEnabled: json['socso_enabled'] as bool? ?? false,
      eisEnabled: json['eis_enabled'] as bool? ?? false,
      pcbEnabled: json['pcb_enabled'] as bool? ?? false,
      pcbMonthlyOverride:
          (json['pcb_monthly_override'] as num?)?.toDouble() ?? 0.0,
      hrdfEnabled: json['hrdf_enabled'] as bool? ?? false,
      maritalStatus: json['marital_status'] as String? ?? 'single',
      childrenCount: (json['children_count'] as num?)?.toInt() ?? 0,
      epfNumber: json['epf_number'] as String?,
      socsoNumber: json['socso_number'] as String?,
      taxNumber: json['tax_number'] as String?,
      bankName: json['bank_name'] as String?,
      bankAccountNumber: json['bank_account_number'] as String?,
      bankAccountHolder: json['bank_account_holder'] as String?,
    );
  }

  /// Column-only payload for `staff_payroll_settings` table.
  Map<String, dynamic> toDbJson() => {
        'staff_id': staffId,
        'base_salary': baseSalary,
        'fixed_allowance': fixedAllowance,
        'hourly_ot_rate': hourlyOtRate,
        'service_commission_rate': serviceCommissionRate,
        'product_commission_rate': productCommissionRate,
        'employment_type': employmentType,
        'citizenship': citizenship,
        'age_group': ageGroup,
        'epf_enabled': epfEnabled,
        'epf_employee_rate': epfEmployeeRate,
        'socso_enabled': socsoEnabled,
        'eis_enabled': eisEnabled,
        'pcb_enabled': pcbEnabled,
        'pcb_monthly_override': pcbMonthlyOverride,
        'hrdf_enabled': hrdfEnabled,
        'marital_status': maritalStatus,
        'children_count': childrenCount,
        'epf_number': epfNumber,
        'socso_number': socsoNumber,
        'tax_number': taxNumber,
        'bank_name': bankName,
        'bank_account_number': bankAccountNumber,
        'bank_account_holder': bankAccountHolder,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  /// Minimal legacy payload fallback if extended columns haven't been migrated yet.
  Map<String, dynamic> toLegacyDbJson() => {
        'staff_id': staffId,
        'base_salary': baseSalary,
        'service_commission_rate': serviceCommissionRate,
        'product_commission_rate': productCommissionRate,
        'epf_enabled': epfEnabled,
        'socso_enabled': socsoEnabled,
        'eis_enabled': eisEnabled,
        'bank_name': bankName,
        'bank_account_number': bankAccountNumber,
      };

  StaffPayrollSetting copyWith({
    String? userId,
    double? baseSalary,
    double? fixedAllowance,
    double? hourlyOtRate,
    double? serviceCommissionRate,
    double? productCommissionRate,
    String? employmentType,
    String? citizenship,
    String? ageGroup,
    bool? epfEnabled,
    double? epfEmployeeRate,
    bool? socsoEnabled,
    bool? eisEnabled,
    bool? pcbEnabled,
    double? pcbMonthlyOverride,
    bool? hrdfEnabled,
    String? maritalStatus,
    int? childrenCount,
    String? epfNumber,
    String? socsoNumber,
    String? taxNumber,
    String? bankName,
    String? bankAccountNumber,
    String? bankAccountHolder,
  }) {
    return StaffPayrollSetting(
      staffId: staffId,
      userId: userId ?? this.userId,
      staffName: staffName,
      staffCode: staffCode,
      designation: designation,
      baseSalary: baseSalary ?? this.baseSalary,
      fixedAllowance: fixedAllowance ?? this.fixedAllowance,
      hourlyOtRate: hourlyOtRate ?? this.hourlyOtRate,
      serviceCommissionRate:
          serviceCommissionRate ?? this.serviceCommissionRate,
      productCommissionRate:
          productCommissionRate ?? this.productCommissionRate,
      employmentType: employmentType ?? this.employmentType,
      citizenship: citizenship ?? this.citizenship,
      ageGroup: ageGroup ?? this.ageGroup,
      epfEnabled: epfEnabled ?? this.epfEnabled,
      epfEmployeeRate: epfEmployeeRate ?? this.epfEmployeeRate,
      socsoEnabled: socsoEnabled ?? this.socsoEnabled,
      eisEnabled: eisEnabled ?? this.eisEnabled,
      pcbEnabled: pcbEnabled ?? this.pcbEnabled,
      pcbMonthlyOverride: pcbMonthlyOverride ?? this.pcbMonthlyOverride,
      hrdfEnabled: hrdfEnabled ?? this.hrdfEnabled,
      maritalStatus: maritalStatus ?? this.maritalStatus,
      childrenCount: childrenCount ?? this.childrenCount,
      epfNumber: epfNumber ?? this.epfNumber,
      socsoNumber: socsoNumber ?? this.socsoNumber,
      taxNumber: taxNumber ?? this.taxNumber,
      bankName: bankName ?? this.bankName,
      bankAccountNumber: bankAccountNumber ?? this.bankAccountNumber,
      bankAccountHolder: bankAccountHolder ?? this.bankAccountHolder,
    );
  }
}

class MonthlyPayrollItem {
  final String? payslipId;
  final String payslipRef;
  final String staffId;
  final String? userId;
  final String staffName;
  final String staffCode;
  final String designation;
  final int year;
  final int month;

  // Earnings
  final double baseSalary;
  final double fixedAllowance;
  final double serviceCommission;
  final double productCommission;
  final double overtimeHours;
  final double overtimePay;
  final double claimsReimbursement;
  final double tipsShare;
  final double bonusOrAllowance;

  // Attendance & Deductions
  final int workingDaysPresent;
  final double unpaidLeaveDays;
  final double unpaidLeaveDeduction;
  final double penaltyOrDeduction;

  // Statutory Flags & Context
  final bool epfEnabled;
  final double epfEmployeeRate;
  final bool socsoEnabled;
  final bool eisEnabled;
  final bool pcbEnabled;
  final double pcbMonthlyOverride;
  final bool hrdfEnabled;
  final String citizenship;
  final String ageGroup;
  final String maritalStatus;
  final int childrenCount;

  // Lifecycle & Payout Metadata
  final String status; // 'draft' | 'approved' | 'paid'
  final String? paymentReference;
  final DateTime? approvedAt;
  final DateTime? paidAt;
  final DateTime? acknowledgedAt;
  final String? bankName;
  final String? bankAccountNumber;
  final String? epfNumber;
  final String? socsoNumber;
  final String? taxNumber;

  const MonthlyPayrollItem({
    this.payslipId,
    required this.payslipRef,
    required this.staffId,
    this.userId,
    required this.staffName,
    required this.staffCode,
    required this.designation,
    required this.year,
    required this.month,
    required this.baseSalary,
    this.fixedAllowance = 0.0,
    this.serviceCommission = 0.0,
    this.productCommission = 0.0,
    this.overtimeHours = 0.0,
    this.overtimePay = 0.0,
    this.claimsReimbursement = 0.0,
    this.tipsShare = 0.0,
    this.bonusOrAllowance = 0.0,
    this.workingDaysPresent = 0,
    this.unpaidLeaveDays = 0.0,
    this.unpaidLeaveDeduction = 0.0,
    this.penaltyOrDeduction = 0.0,
    this.epfEnabled = false,
    this.epfEmployeeRate = 11.0,
    this.socsoEnabled = false,
    this.eisEnabled = false,
    this.pcbEnabled = false,
    this.pcbMonthlyOverride = 0.0,
    this.hrdfEnabled = false,
    this.citizenship = 'malaysian',
    this.ageGroup = 'under_60',
    this.maritalStatus = 'single',
    this.childrenCount = 0,
    this.status = 'draft',
    this.paymentReference,
    this.approvedAt,
    this.paidAt,
    this.acknowledgedAt,
    this.bankName,
    this.bankAccountNumber,
    this.epfNumber,
    this.socsoNumber,
    this.taxNumber,
  });

  MalaysiaPayrollBreakdown get breakdown => MalaysiaPayrollCalculator.calculate(
        baseSalary: baseSalary,
        fixedAllowance: fixedAllowance,
        serviceCommission: serviceCommission,
        productCommission: productCommission,
        overtimePay: overtimePay,
        claimsReimbursement: claimsReimbursement,
        tipsShare: tipsShare,
        bonusOrAllowance: bonusOrAllowance,
        unpaidLeaveDeduction: unpaidLeaveDeduction,
        otherDeduction: penaltyOrDeduction,
        epfEnabled: epfEnabled,
        epfEmployeeRate: epfEmployeeRate,
        socsoEnabled: socsoEnabled,
        eisEnabled: eisEnabled,
        pcbEnabled: pcbEnabled,
        pcbMonthlyOverride: pcbMonthlyOverride,
        hrdfEnabled: hrdfEnabled,
        citizenship: citizenship,
        ageGroup: ageGroup,
        maritalStatus: maritalStatus,
        childrenCount: childrenCount,
      );

  double get grossPay => breakdown.grossPay;
  double get epfEmployee => breakdown.epfEmployee;
  double get epfEmployer => breakdown.epfEmployer;
  double get socsoEmployee => breakdown.socsoEmployee;
  double get socsoEmployer => breakdown.socsoEmployer;
  double get eisEmployee => breakdown.eisEmployee;
  double get eisEmployer => breakdown.eisEmployer;
  double get pcbTax => breakdown.pcbTax;
  double get hrdfEmployer => breakdown.hrdfEmployer;
  double get totalEmployeeDeductions => breakdown.totalEmployeeDeductions;
  double get totalEmployerStatutory => breakdown.totalEmployerStatutory;
  double get netPay => breakdown.netPay;
  double get employerTotalCost => breakdown.employerTotalCost;

  String get bankAccountMasked =>
      MalaysiaPayrollCalculator.maskBankAccount(bankAccountNumber);

  bool get isLocked => status == 'approved' || status == 'paid';

  Map<String, dynamic> toPayslipDbJson({
    required String businessId,
    String? payrollId,
  }) {
    final b = breakdown;
    return {
      'payslip_ref': payslipRef,
      'business_id': businessId,
      if (payrollId != null) 'payroll_id': payrollId,
      'staff_id': staffId,
      if (userId != null && userId!.isNotEmpty) 'user_id': userId,
      'staff_name': staffName,
      'staff_code': staffCode,
      'designation': designation,
      'year': year,
      'month': month,
      'base_salary': baseSalary,
      'fixed_allowance': fixedAllowance,
      'service_commission': serviceCommission,
      'product_commission': productCommission,
      'overtime_hours': overtimeHours,
      'overtime_pay': overtimePay,
      'claims_reimbursement': claimsReimbursement,
      'tips_share': tipsShare,
      'bonus_or_allowance': bonusOrAllowance,
      'gross_pay': b.grossPay,
      'working_days_present': workingDaysPresent,
      'unpaid_leave_days': unpaidLeaveDays,
      'unpaid_leave_deduction': unpaidLeaveDeduction,
      'epf_employee': b.epfEmployee,
      'socso_employee': b.socsoEmployee,
      'eis_employee': b.eisEmployee,
      'pcb_tax': b.pcbTax,
      'penalty_or_deduction': penaltyOrDeduction,
      'total_deductions': b.totalEmployeeDeductions,
      'epf_employer': b.epfEmployer,
      'socso_employer': b.socsoEmployer,
      'eis_employer': b.eisEmployer,
      'hrdf_employer': b.hrdfEmployer,
      'employer_total_cost': b.employerTotalCost,
      'net_pay': b.netPay,
      'bank_name': bankName,
      'bank_account_masked': bankAccountMasked,
      'epf_number': epfNumber,
      'socso_number': socsoNumber,
      'tax_number': taxNumber,
      'status': status,
      if (paymentReference != null) 'payment_reference': paymentReference,
      if (approvedAt != null) 'approved_at': approvedAt!.toUtc().toIso8601String(),
      if (paidAt != null) 'paid_at': paidAt!.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  factory MonthlyPayrollItem.fromPayslipJson(
    Map<String, dynamic> row, {
    StaffPayrollSetting? setting,
  }) {
    return MonthlyPayrollItem(
      payslipId: row['id']?.toString(),
      payslipRef: row['payslip_ref']?.toString() ?? 'PS',
      staffId: row['staff_id']?.toString() ?? setting?.staffId ?? '',
      userId: row['user_id']?.toString() ?? setting?.userId,
      staffName: row['staff_name']?.toString() ?? setting?.staffName ?? 'Staff',
      staffCode: row['staff_code']?.toString() ?? setting?.staffCode ?? 'STF-001',
      designation:
          row['designation']?.toString() ?? setting?.designation ?? 'Staff',
      year: (row['year'] as num?)?.toInt() ?? DateTime.now().year,
      month: (row['month'] as num?)?.toInt() ?? DateTime.now().month,
      baseSalary: (row['base_salary'] as num?)?.toDouble() ?? 0.0,
      fixedAllowance: (row['fixed_allowance'] as num?)?.toDouble() ?? 0.0,
      serviceCommission: (row['service_commission'] as num?)?.toDouble() ?? 0.0,
      productCommission: (row['product_commission'] as num?)?.toDouble() ?? 0.0,
      overtimeHours: (row['overtime_hours'] as num?)?.toDouble() ?? 0.0,
      overtimePay: (row['overtime_pay'] as num?)?.toDouble() ?? 0.0,
      claimsReimbursement:
          (row['claims_reimbursement'] as num?)?.toDouble() ?? 0.0,
      tipsShare: (row['tips_share'] as num?)?.toDouble() ?? 0.0,
      bonusOrAllowance: (row['bonus_or_allowance'] as num?)?.toDouble() ?? 0.0,
      workingDaysPresent: (row['working_days_present'] as num?)?.toInt() ?? 0,
      unpaidLeaveDays: (row['unpaid_leave_days'] as num?)?.toDouble() ?? 0.0,
      unpaidLeaveDeduction:
          (row['unpaid_leave_deduction'] as num?)?.toDouble() ?? 0.0,
      penaltyOrDeduction:
          (row['penalty_or_deduction'] as num?)?.toDouble() ?? 0.0,
      epfEnabled: setting?.epfEnabled ?? ((row['epf_employee'] as num?)?.toDouble() ?? 0) > 0,
      epfEmployeeRate: setting?.epfEmployeeRate ?? 11.0,
      socsoEnabled: setting?.socsoEnabled ?? ((row['socso_employer'] as num?)?.toDouble() ?? 0) > 0,
      eisEnabled: setting?.eisEnabled ?? ((row['eis_employee'] as num?)?.toDouble() ?? 0) > 0,
      pcbEnabled: setting?.pcbEnabled ?? ((row['pcb_tax'] as num?)?.toDouble() ?? 0) > 0,
      pcbMonthlyOverride: setting?.pcbMonthlyOverride ??
          ((row['pcb_tax'] as num?)?.toDouble() ?? 0.0),
      hrdfEnabled: setting?.hrdfEnabled ?? ((row['hrdf_employer'] as num?)?.toDouble() ?? 0) > 0,
      citizenship: setting?.citizenship ?? 'malaysian',
      ageGroup: setting?.ageGroup ?? 'under_60',
      maritalStatus: setting?.maritalStatus ?? 'single',
      childrenCount: setting?.childrenCount ?? 0,
      status: row['status']?.toString() ?? 'draft',
      paymentReference: row['payment_reference']?.toString(),
      approvedAt: row['approved_at'] != null
          ? DateTime.tryParse(row['approved_at'].toString())
          : null,
      paidAt: row['paid_at'] != null
          ? DateTime.tryParse(row['paid_at'].toString())
          : null,
      acknowledgedAt: row['acknowledged_at'] != null
          ? DateTime.tryParse(row['acknowledged_at'].toString())
          : null,
      bankName: row['bank_name']?.toString() ?? setting?.bankName,
      bankAccountNumber: setting?.bankAccountNumber ?? row['bank_account_masked']?.toString(),
      epfNumber: row['epf_number']?.toString() ?? setting?.epfNumber,
      socsoNumber: row['socso_number']?.toString() ?? setting?.socsoNumber,
      taxNumber: row['tax_number']?.toString() ?? setting?.taxNumber,
    );
  }

  MonthlyPayrollItem copyWith({
    String? payslipId,
    double? overtimeHours,
    double? overtimePay,
    double? claimsReimbursement,
    double? tipsShare,
    double? bonusOrAllowance,
    double? unpaidLeaveDays,
    double? unpaidLeaveDeduction,
    double? penaltyOrDeduction,
    double? pcbMonthlyOverride,
    bool? pcbEnabled,
    String? status,
    String? paymentReference,
    DateTime? approvedAt,
    DateTime? paidAt,
    DateTime? acknowledgedAt,
  }) {
    return MonthlyPayrollItem(
      payslipId: payslipId ?? this.payslipId,
      payslipRef: payslipRef,
      staffId: staffId,
      userId: userId,
      staffName: staffName,
      staffCode: staffCode,
      designation: designation,
      year: year,
      month: month,
      baseSalary: baseSalary,
      fixedAllowance: fixedAllowance,
      serviceCommission: serviceCommission,
      productCommission: productCommission,
      overtimeHours: overtimeHours ?? this.overtimeHours,
      overtimePay: overtimePay ?? this.overtimePay,
      claimsReimbursement: claimsReimbursement ?? this.claimsReimbursement,
      tipsShare: tipsShare ?? this.tipsShare,
      bonusOrAllowance: bonusOrAllowance ?? this.bonusOrAllowance,
      workingDaysPresent: workingDaysPresent,
      unpaidLeaveDays: unpaidLeaveDays ?? this.unpaidLeaveDays,
      unpaidLeaveDeduction: unpaidLeaveDeduction ?? this.unpaidLeaveDeduction,
      penaltyOrDeduction: penaltyOrDeduction ?? this.penaltyOrDeduction,
      epfEnabled: epfEnabled,
      epfEmployeeRate: epfEmployeeRate,
      socsoEnabled: socsoEnabled,
      eisEnabled: eisEnabled,
      pcbEnabled: pcbEnabled ?? this.pcbEnabled,
      pcbMonthlyOverride: pcbMonthlyOverride ?? this.pcbMonthlyOverride,
      hrdfEnabled: hrdfEnabled,
      citizenship: citizenship,
      ageGroup: ageGroup,
      maritalStatus: maritalStatus,
      childrenCount: childrenCount,
      status: status ?? this.status,
      paymentReference: paymentReference ?? this.paymentReference,
      approvedAt: approvedAt ?? this.approvedAt,
      paidAt: paidAt ?? this.paidAt,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      bankName: bankName,
      bankAccountNumber: bankAccountNumber,
      epfNumber: epfNumber,
      socsoNumber: socsoNumber,
      taxNumber: taxNumber,
    );
  }
}
