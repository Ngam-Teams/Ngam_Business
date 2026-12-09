// =============================================================================
// MalaysiaPayrollCalculator — Authentic Malaysia Statutory Payroll Engine
// Supports KWSP (EPF Jadual Ketiga), PERKESO (SOCSO Act 4, RM6,000 ceiling),
// SIP (EIS RM6,000 ceiling), PCB/MTD (LHDN progressive estimate), HRD Corp 1%,
// Employment Act 1955 OT rate, and pro-rata unpaid leave deduction.
// =============================================================================

class MalaysiaPayrollBreakdown {
  final double taxableWages;
  final double statutoryWages; // Wages subject to EPF/SOCSO/EIS (excludes claims & OT for EPF)
  final double grossPay;

  // Employee Statutory Deductions
  final double epfEmployee;
  final double socsoEmployee;
  final double eisEmployee;
  final double pcbTax;

  // Other Deductions
  final double unpaidLeaveDeduction;
  final double otherDeduction;

  // Employer Statutory Contributions
  final double epfEmployer;
  final double socsoEmployer;
  final double eisEmployer;
  final double hrdfEmployer;

  const MalaysiaPayrollBreakdown({
    required this.taxableWages,
    required this.statutoryWages,
    required this.grossPay,
    required this.epfEmployee,
    required this.socsoEmployee,
    required this.eisEmployee,
    required this.pcbTax,
    required this.unpaidLeaveDeduction,
    required this.otherDeduction,
    required this.epfEmployer,
    required this.socsoEmployer,
    required this.eisEmployer,
    required this.hrdfEmployer,
  });

  double get totalStatutoryEmployee =>
      epfEmployee + socsoEmployee + eisEmployee + pcbTax;

  double get totalEmployeeDeductions =>
      totalStatutoryEmployee + unpaidLeaveDeduction + otherDeduction;

  double get netPay =>
      (grossPay - totalEmployeeDeductions).clamp(0.0, double.infinity);

  double get totalEmployerStatutory =>
      epfEmployer + socsoEmployer + eisEmployer + hrdfEmployer;

  double get employerTotalCost => grossPay + totalEmployerStatutory;
}

class MalaysiaPayrollCalculator {
  MalaysiaPayrollCalculator._();

  /// Effective Oct 2024: PERKESO (SOCSO) & SIP (EIS) wage ceiling raised to RM6,000/month.
  static const double socsoEisCeiling = 6000.0;

  /// Standard Malaysia Employment Act 1955 Normal Working Day OT Hourly Rate:
  /// (Monthly Base Salary / 26 days / 8 hours) * 1.5
  static double defaultHourlyOtRate(double baseSalary) {
    if (baseSalary <= 0) return 0.0;
    return _round2((baseSalary / 26.0 / 8.0) * 1.5);
  }

  /// Pro-rata unpaid leave deduction based on 26 working days/month.
  static double unpaidLeaveDeduction(double baseSalary, double unpaidDays) {
    if (baseSalary <= 0 || unpaidDays <= 0) return 0.0;
    return _round2((baseSalary / 26.0) * unpaidDays);
  }

  /// Masks bank account number safely for payslip display (e.g. "****1234").
  static String maskBankAccount(String? raw) {
    if (raw == null) return '';
    final digits = raw.replaceAll(RegExp(r'\s+'), '');
    if (digits.isEmpty) return '';
    if (digits.length <= 4) return digits;
    return '${'*' * (digits.length - 4)}${digits.substring(digits.length - 4)}';
  }

  static MalaysiaPayrollBreakdown calculate({
    required double baseSalary,
    double fixedAllowance = 0.0,
    double serviceCommission = 0.0,
    double productCommission = 0.0,
    double overtimePay = 0.0,
    double claimsReimbursement = 0.0,
    double tipsShare = 0.0,
    double bonusOrAllowance = 0.0,
    double unpaidLeaveDeduction = 0.0,
    double otherDeduction = 0.0,
    bool epfEnabled = true,
    double epfEmployeeRate = 11.0,
    bool socsoEnabled = true,
    bool eisEnabled = true,
    bool pcbEnabled = false,
    double pcbMonthlyOverride = 0.0,
    bool hrdfEnabled = false,
    String citizenship = 'malaysian', // 'malaysian' | 'pr' | 'foreign'
    String ageGroup = 'under_60', // 'under_60' | '60_and_above'
    String maritalStatus = 'single', // 'single' | 'married_spouse_working' | 'married_spouse_not_working'
    int childrenCount = 0,
  }) {
    final bool isSenior = ageGroup == '60_and_above';
    final bool isForeign = citizenship == 'foreign';

    // Gross pay includes all earnings + reimbursements
    final double grossPay = _round2(
      baseSalary +
          fixedAllowance +
          serviceCommission +
          productCommission +
          overtimePay +
          claimsReimbursement +
          tipsShare +
          bonusOrAllowance,
    );

    // EPF Wages (KWSP excludes OT & expense reimbursement claims, deducts unpaid leave)
    final double epfWages = (baseSalary +
            fixedAllowance +
            serviceCommission +
            productCommission +
            bonusOrAllowance -
            unpaidLeaveDeduction)
        .clamp(0.0, double.infinity);

    // SOCSO / EIS Wages (includes OT & fixed allowances, excludes claims/bonus)
    final double socsoEisWages = (baseSalary +
            fixedAllowance +
            serviceCommission +
            productCommission +
            overtimePay -
            unpaidLeaveDeduction)
        .clamp(0.0, double.infinity);

    // Taxable Wages for PCB/MTD (excludes tax-exempt claims reimbursement)
    final double taxableWages = (grossPay - claimsReimbursement - unpaidLeaveDeduction)
        .clamp(0.0, double.infinity);

    // 1. KWSP / EPF (Jadual Ketiga)
    double epfEmp = 0.0;
    double epfEr = 0.0;
    if (epfEnabled && epfWages > 0) {
      final double bracketWage = _kwspBracketUpper(epfWages);
      if (isForeign) {
        // Mandatory foreign worker EPF (2% employee + 2% employer effective Oct 2025)
        epfEmp = (bracketWage * 0.02).ceilToDouble();
        epfEr = (bracketWage * 0.02).ceilToDouble();
      } else if (isSenior) {
        // Age 60+: 0% employee statutory, 4% employer statutory
        epfEmp = 0.0;
        epfEr = (bracketWage * 0.04).ceilToDouble();
      } else {
        final double empRate = epfEmployeeRate.clamp(0.0, 20.0) / 100.0;
        // Employer: 13% for wages <= RM5,000; 12% for wages > RM5,000
        final double erRate = epfWages <= 5000.0 ? 0.13 : 0.12;
        epfEmp = (bracketWage * empRate).ceilToDouble();
        epfEr = (bracketWage * erRate).ceilToDouble();
      }
    }

    // 2. PERKESO / SOCSO (Act 4, ceiling RM6,000)
    double socsoEmp = 0.0;
    double socsoEr = 0.0;
    if (socsoEnabled && socsoEisWages > 0) {
      final double mid = _socsoEisMidpoint(socsoEisWages);
      if (isSenior || isForeign) {
        // Employment Injury Scheme only (Category 2 — employer 1.25%, employee RM0)
        socsoEmp = 0.0;
        socsoEr = _roundTo5Sen(mid * 0.0125);
      } else {
        // Category 1 (Employment Injury + Invalidity): ~0.5% employee, ~1.75% employer
        socsoEmp = _roundTo5Sen(mid * 0.005);
        socsoEr = _roundTo5Sen(mid * 0.0175);
      }
    }

    // 3. SIP / EIS (Act 800, ceiling RM6,000 — exempt for age 60+ & foreign workers)
    double eisEmp = 0.0;
    double eisEr = 0.0;
    if (eisEnabled && !isSenior && !isForeign && socsoEisWages > 0) {
      final double mid = _socsoEisMidpoint(socsoEisWages);
      eisEmp = _roundTo5Sen(mid * 0.002);
      eisEr = _roundTo5Sen(mid * 0.002);
    }

    // 4. PCB / MTD (LHDN Monthly Tax Deduction)
    double pcb = 0.0;
    if (pcbEnabled) {
      if (pcbMonthlyOverride > 0) {
        pcb = _round2(pcbMonthlyOverride);
      } else if (taxableWages > 0) {
        pcb = _estimateMonthlyPcb(
          monthlyTaxableWages: taxableWages,
          monthlyEpfEmployee: epfEmp,
          maritalStatus: maritalStatus,
          childrenCount: childrenCount,
        );
      }
    }

    // 5. HRD Corp / HRDF (1% Employer Levy on base + fixed allowances)
    double hrdfEr = 0.0;
    if (hrdfEnabled && !isForeign) {
      final double hrdfWages =
          (baseSalary + fixedAllowance - unpaidLeaveDeduction)
              .clamp(0.0, double.infinity);
      hrdfEr = _round2(hrdfWages * 0.01);
    }

    return MalaysiaPayrollBreakdown(
      taxableWages: _round2(taxableWages),
      statutoryWages: _round2(epfWages),
      grossPay: grossPay,
      epfEmployee: epfEmp,
      socsoEmployee: socsoEmp,
      eisEmployee: eisEmp,
      pcbTax: pcb,
      unpaidLeaveDeduction: _round2(unpaidLeaveDeduction),
      otherDeduction: _round2(otherDeduction),
      epfEmployer: epfEr,
      socsoEmployer: socsoEr,
      eisEmployer: eisEr,
      hrdfEmployer: hrdfEr,
    );
  }

  /// KWSP Jadual Ketiga rounds wages up to nearest RM20 bracket (<= RM5,000)
  /// or RM100 bracket (> RM5,000) before applying statutory percentages.
  static double _kwspBracketUpper(double wage) {
    if (wage <= 20.0) return 20.0;
    if (wage <= 5000.0) {
      return (wage / 20.0).ceil() * 20.0;
    }
    return (wage / 100.0).ceil() * 100.0;
  }

  /// PERKESO & SIP official wage bracket midpoint (RM100 steps above RM100, capped at RM6,000).
  static double _socsoEisMidpoint(double wage) {
    if (wage <= 30.0) return 15.0;
    if (wage >= socsoEisCeiling) return 5950.0;
    if (wage <= 100.0) {
      final double upper = (wage / 20.0).ceil() * 20.0;
      return upper - 10.0;
    }
    final double upper = (wage / 100.0).ceil() * 100.0;
    return upper - 50.0;
  }

  /// Simplified LHDN YA 2024/2025 Resident Progressive Tax monthly PCB/MTD estimate.
  static double _estimateMonthlyPcb({
    required double monthlyTaxableWages,
    required double monthlyEpfEmployee,
    required String maritalStatus,
    required int childrenCount,
  }) {
    final double annualIncome = monthlyTaxableWages * 12.0;
    final double epfRelief = (monthlyEpfEmployee * 12.0).clamp(0.0, 4000.0);
    final double individualRelief = 9000.0;
    final double spouseRelief =
        maritalStatus == 'married_spouse_not_working' ? 4000.0 : 0.0;
    final double childRelief = childrenCount.clamp(0, 12) * 2000.0;

    final double chargeable =
        (annualIncome - individualRelief - epfRelief - spouseRelief - childRelief)
            .clamp(0.0, double.infinity);

    if (chargeable <= 5000.0) return 0.0;

    double annualTax = _malaysiaAnnualTax(chargeable);

    // Individual tax rebate RM400 if chargeable income <= RM35,000
    if (chargeable <= 35000.0) {
      annualTax = (annualTax - 400.0).clamp(0.0, double.infinity);
      if (maritalStatus == 'married_spouse_not_working') {
        annualTax = (annualTax - 400.0).clamp(0.0, double.infinity);
      }
    }

    final double monthly = annualTax / 12.0;
    // LHDN does not deduct PCB if monthly amount is below RM10
    if (monthly < 10.0) return 0.0;
    return _roundTo5Sen(monthly);
  }

  static double _malaysiaAnnualTax(double c) {
    // YA 2024/2025 LHDN Resident Tax Rates
    if (c <= 5000) return 0.0;
    if (c <= 20000) return (c - 5000) * 0.01;
    if (c <= 35000) return 150.0 + (c - 20000) * 0.03;
    if (c <= 50000) return 600.0 + (c - 35000) * 0.06;
    if (c <= 70000) return 1500.0 + (c - 50000) * 0.11;
    if (c <= 100000) return 3700.0 + (c - 70000) * 0.19;
    if (c <= 400000) return 9400.0 + (c - 100000) * 0.25;
    if (c <= 600000) return 84400.0 + (c - 400000) * 0.26;
    if (c <= 2000000) return 136400.0 + (c - 600000) * 0.28;
    return 528400.0 + (c - 2000000) * 0.30;
  }

  static double _roundTo5Sen(double v) => (v * 20.0).round() / 20.0;

  static double _round2(double v) => double.parse(v.toStringAsFixed(2));
}
