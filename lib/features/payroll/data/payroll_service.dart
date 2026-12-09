import 'dart:math';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../settings/data/business_service.dart';
import '../models/malaysia_payroll_calculator.dart';
import '../models/staff_payroll_model.dart';

class PayrollService {
  final SupabaseClient _client;
  final BusinessService _businessService;

  static final Map<String, StaffPayrollSetting> _localSettings = {};
  static final Map<String, List<MonthlyPayrollItem>> _localRunsByPeriod = {};

  /// Reset in-memory cached payroll data (e.g. on sign out)
  static void reset() {
    _localSettings.clear();
    _localRunsByPeriod.clear();
  }

  PayrollService({SupabaseClient? client, BusinessService? businessService})
      : _client = client ?? Supabase.instance.client,
        _businessService = businessService ??
            BusinessService(client: client ?? Supabase.instance.client);

  Future<String?> _getShopId() async {
    final profile = await _businessService.getBusinessProfile();
    return profile?['id']?.toString();
  }

  String _periodKey(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  static String generatePayslipRef(int year, int month, String staffCode) {
    final yy = (year % 100).toString().padLeft(2, '0');
    final mm = month.toString().padLeft(2, '0');
    final cleanCode =
        staffCode.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final suffix = cleanCode.length >= 4
        ? cleanCode.substring(cleanCode.length - 4)
        : cleanCode.padLeft(4, '0');
    final rand = (Random().nextInt(900) + 100).toString();
    return 'PS$yy$mm$suffix$rand';
  }

  /// Fetches compensation & statutory settings for all active staff in the business.
  Future<List<StaffPayrollSetting>> fetchStaffPayrollSettings({
    bool forceRefresh = false,
  }) async {
    final businessId = await _getShopId();
    if (businessId == null) return _localSettings.values.toList();

    try {
      final membersRes = await _client
          .from('team_members')
          .select()
          .eq('business_id', businessId)
          .eq('status', 'active')
          .order('name');

      final members = (membersRes as List).cast<Map<String, dynamic>>();

      final dbSettingsRes = await _client
          .from('staff_payroll_settings')
          .select()
          .eq('business_id', businessId);
      final Map<String, Map<String, dynamic>> dbMap = {};
      for (final row in (dbSettingsRes as List)) {
        final map = Map<String, dynamic>.from(row as Map);
        if (map['staff_id'] != null) {
          dbMap[map['staff_id'].toString()] = map;
        }
      }

      final List<StaffPayrollSetting> results = [];
      for (final m in members) {
        final id = m['id'].toString();
        final userId = m['user_id']?.toString();
        if (!forceRefresh && _localSettings.containsKey(id)) {
          results.add(_localSettings[id]!);
        } else if (dbMap.containsKey(id)) {
          final merged = {
            ...dbMap[id]!,
            'user_id': userId,
            'staff_name': m['name'] ?? dbMap[id]!['staff_name'] ?? 'Staff',
            'staff_code':
                m['staff_code'] ?? dbMap[id]!['staff_code'] ?? 'STF-001',
            'designation':
                m['designation'] ?? dbMap[id]!['designation'] ?? 'Staff',
          };
          final setting = StaffPayrollSetting.fromJson(merged);
          _localSettings[id] = setting;
          results.add(setting);
        } else {
          final setting = StaffPayrollSetting(
            staffId: id,
            userId: userId,
            staffName: m['name'] as String? ?? 'Staff',
            staffCode: m['staff_code'] as String? ?? 'STF-001',
            designation: m['designation'] as String? ?? 'Staff',
            baseSalary: 0.0,
            epfEnabled: true,
            socsoEnabled: true,
            eisEnabled: true,
          );
          _localSettings[id] = setting;
          results.add(setting);
        }
      }
      return results;
    } catch (e) {
      debugPrint('[PayrollService] fetchStaffPayrollSettings error: $e');
      return _localSettings.values.toList();
    }
  }

  /// Updates compensation & statutory settings for a staff member.
  Future<bool> updateStaffPayrollSetting(StaffPayrollSetting setting) async {
    _localSettings[setting.staffId] = setting;

    try {
      final businessId = await _getShopId();
      if (businessId == null) return false;

      try {
        await _client.from('staff_payroll_settings').upsert(
          {
            'business_id': businessId,
            ...setting.toDbJson(),
          },
          onConflict: 'business_id,staff_id',
        );
      } catch (_) {
        // Fallback if extended columns SQL migration has not been applied yet
        await _client.from('staff_payroll_settings').upsert(
          {
            'business_id': businessId,
            ...setting.toLegacyDbJson(),
          },
          onConflict: 'business_id,staff_id',
        );
      }
      return true;
    } catch (e) {
      debugPrint('[PayrollService] updateStaffPayrollSetting error: $e');
      return false;
    }
  }

  /// Generates or loads the monthly payroll run for [year]/[month],
  /// auto-syncing Ngam Teams attendance (days & OT), approved unpaid leave,
  /// and live service/product commissions from completed bookings & orders.
  Future<List<MonthlyPayrollItem>> generateMonthlyPayroll({
    int? year,
    int? month,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    final targetYear = year ?? now.year;
    final targetMonth = month ?? now.month;
    final key = _periodKey(targetYear, targetMonth);

    if (!forceRefresh &&
        _localRunsByPeriod[key] != null &&
        _localRunsByPeriod[key]!.isNotEmpty) {
      return List.from(_localRunsByPeriod[key]!);
    }

    final businessId = await _getShopId();
    final settings = await fetchStaffPayrollSettings(forceRefresh: forceRefresh);
    final Map<String, StaffPayrollSetting> settingsByStaffId = {
      for (final s in settings) s.staffId: s,
    };

    // 1. Check for existing saved payslips for this month (approved/paid/draft)
    final Map<String, MonthlyPayrollItem> existingPayslips = {};
    if (businessId != null) {
      try {
        final rows = await _client
            .from('staff_payslips')
            .select()
            .eq('business_id', businessId)
            .eq('year', targetYear)
            .eq('month', targetMonth);
        for (final r in (rows as List)) {
          final map = Map<String, dynamic>.from(r as Map);
          final sid = map['staff_id']?.toString() ?? '';
          if (sid.isNotEmpty) {
            existingPayslips[sid] = MonthlyPayrollItem.fromPayslipJson(
              map,
              setting: settingsByStaffId[sid],
            );
          }
        }
      } catch (e) {
        debugPrint('[PayrollService] staff_payslips lookup skipped: $e');
      }
    }

    // Period boundaries (UTC/ISO)
    final startDt = DateTime(targetYear, targetMonth, 1);
    final endDt = DateTime(targetYear, targetMonth + 1, 1);
    final startIso = startDt.toIso8601String();
    final endIso = endDt.toIso8601String();
    final startDateStr =
        '$targetYear-${targetMonth.toString().padLeft(2, '0')}-01';
    final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
    final endDateStr =
        '$targetYear-${targetMonth.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';

    // Map user_id -> staff_id for Ngam Teams tables (attendance, leaves, orders)
    final Map<String, String> userIdToStaffId = {};
    for (final s in settings) {
      if (s.userId != null && s.userId!.isNotEmpty) {
        userIdToStaffId[s.userId!] = s.staffId;
      }
    }

    final Map<String, double> staffServiceSales = {};
    final Map<String, double> staffProductSales = {};
    final Map<String, int> staffWorkingDays = {};
    final Map<String, double> staffOvertimeHours = {};
    final Map<String, double> staffUnpaidLeaveDays = {};

    if (businessId != null) {
      // 2. Service sales from completed bookings
      try {
        final bookingsRes = await _client
            .from('bookings')
            .select('staff_id, total_price, status, created_at')
            .eq('business_id', businessId)
            .eq('status', 'completed')
            .gte('created_at', startIso)
            .lt('created_at', endIso);
        for (final b in (bookingsRes as List)) {
          final sid = b['staff_id']?.toString();
          final amt = (b['total_price'] as num?)?.toDouble() ?? 0.0;
          if (sid != null && sid.isNotEmpty) {
            staffServiceSales[sid] = (staffServiceSales[sid] ?? 0.0) + amt;
          }
        }
      } catch (_) {}

      // 3. Product sales from completed POS/Store orders
      try {
        final ordersRes = await _client
            .from('orders')
            .select('owner_user_id, total, status, created_at')
            .eq('business_id', businessId)
            .eq('status', 'completed')
            .gte('created_at', startIso)
            .lt('created_at', endIso);
        for (final o in (ordersRes as List)) {
          final uid = o['owner_user_id']?.toString();
          final sid = uid != null ? userIdToStaffId[uid] : null;
          final amt = (o['total'] as num?)?.toDouble() ?? 0.0;
          if (sid != null) {
            staffProductSales[sid] = (staffProductSales[sid] ?? 0.0) + amt;
          }
        }
      } catch (_) {}

      // 4. Ngam Teams Attendance: count working days & OT hours (> 8h/day)
      try {
        final attRes = await _client
            .from('staff_attendance')
            .select('user_id, date, check_in_time, check_out_time, status')
            .eq('business_id', businessId)
            .gte('date', startDateStr)
            .lte('date', endDateStr);
        for (final a in (attRes as List)) {
          final uid = a['user_id']?.toString();
          final sid = uid != null ? userIdToStaffId[uid] : null;
          if (sid == null) continue;
          final st = (a['status'] ?? '').toString().toLowerCase();
          if (st == 'absent') continue;
          staffWorkingDays[sid] = (staffWorkingDays[sid] ?? 0) + 1;
          final inStr = a['check_in_time']?.toString();
          final outStr = a['check_out_time']?.toString();
          if (inStr != null && outStr != null) {
            final inDt = DateTime.tryParse(inStr);
            final outDt = DateTime.tryParse(outStr);
            if (inDt != null && outDt != null && outDt.isAfter(inDt)) {
              final workedHours = outDt.difference(inDt).inMinutes / 60.0;
              if (workedHours > 8.5) {
                // Subtract 1h lunch if worked > 8.5h, count excess over 8h as OT
                final ot = (workedHours - 8.5).clamp(0.0, 6.0);
                staffOvertimeHours[sid] =
                    double.parse(((staffOvertimeHours[sid] ?? 0.0) + ot).toStringAsFixed(2));
              }
            }
          }
        }
      } catch (_) {}

      // 5. Ngam Teams Approved Unpaid Leaves
      try {
        final leavesRes = await _client
            .from('staff_leaves')
            .select('user_id, leave_type, start_date, days_count, status')
            .eq('business_id', businessId)
            .gte('start_date', startDateStr)
            .lte('start_date', endDateStr);
        for (final l in (leavesRes as List)) {
          final st = (l['status'] ?? '').toString().toLowerCase();
          if (st != 'approved' && st != 'diluluskan') continue;
          final lType = (l['leave_type'] ?? '').toString().toLowerCase();
          if (!lType.contains('unpaid') && !lType.contains('tanpa gaji')) {
            continue;
          }
          final uid = l['user_id']?.toString();
          final sid = uid != null ? userIdToStaffId[uid] : null;
          if (sid == null) continue;
          final days = (l['days_count'] as num?)?.toDouble() ?? 1.0;
          staffUnpaidLeaveDays[sid] = (staffUnpaidLeaveDays[sid] ?? 0.0) + days;
        }
      } catch (_) {}
    }

    final List<MonthlyPayrollItem> list = [];
    for (final s in settings) {
      final saved = existingPayslips[s.staffId];
      if (saved != null && saved.isLocked) {
        // Approved/paid payslips are immutable snapshots — preserve exact figures
        list.add(saved);
        continue;
      }

      final totalServiceSales = staffServiceSales[s.staffId] ?? 0.0;
      final totalProductSales = staffProductSales[s.staffId] ?? 0.0;
      final serviceComm = double.parse(
        (totalServiceSales * (s.serviceCommissionRate / 100.0)).toStringAsFixed(2),
      );
      final productComm = double.parse(
        (totalProductSales * (s.productCommissionRate / 100.0)).toStringAsFixed(2),
      );
      final workDays = staffWorkingDays[s.staffId] ?? 0;
      final otHours = saved?.overtimeHours ?? (staffOvertimeHours[s.staffId] ?? 0.0);
      final otPay = saved != null && saved.overtimePay > 0
          ? saved.overtimePay
          : double.parse((otHours * s.effectiveHourlyOtRate).toStringAsFixed(2));
      final unpaidDays =
          saved?.unpaidLeaveDays ?? (staffUnpaidLeaveDays[s.staffId] ?? 0.0);
      final unpaidDeduct = saved != null && saved.unpaidLeaveDeduction > 0
          ? saved.unpaidLeaveDeduction
          : MalaysiaPayrollCalculator.unpaidLeaveDeduction(
              s.baseSalary,
              unpaidDays,
            );

      list.add(
        MonthlyPayrollItem(
          payslipId: saved?.payslipId,
          payslipRef: saved?.payslipRef ??
              generatePayslipRef(targetYear, targetMonth, s.staffCode),
          staffId: s.staffId,
          userId: s.userId,
          staffName: s.staffName,
          staffCode: s.staffCode,
          designation: s.designation,
          year: targetYear,
          month: targetMonth,
          baseSalary: s.baseSalary,
          fixedAllowance: s.fixedAllowance,
          serviceCommission: serviceComm,
          productCommission: productComm,
          overtimeHours: otHours,
          overtimePay: otPay,
          claimsReimbursement: saved?.claimsReimbursement ?? 0.0,
          tipsShare: saved?.tipsShare ?? 0.0,
          bonusOrAllowance: saved?.bonusOrAllowance ?? 0.0,
          workingDaysPresent: workDays,
          unpaidLeaveDays: unpaidDays,
          unpaidLeaveDeduction: unpaidDeduct,
          penaltyOrDeduction: saved?.penaltyOrDeduction ?? 0.0,
          epfEnabled: s.epfEnabled,
          epfEmployeeRate: s.epfEmployeeRate,
          socsoEnabled: s.socsoEnabled,
          eisEnabled: s.eisEnabled,
          pcbEnabled: s.pcbEnabled,
          pcbMonthlyOverride: s.pcbMonthlyOverride,
          hrdfEnabled: s.hrdfEnabled,
          citizenship: s.citizenship,
          ageGroup: s.ageGroup,
          maritalStatus: s.maritalStatus,
          childrenCount: s.childrenCount,
          bankName: s.bankName,
          bankAccountNumber: s.bankAccountNumber,
          epfNumber: s.epfNumber,
          socsoNumber: s.socsoNumber,
          taxNumber: s.taxNumber,
          status: saved?.status ?? 'draft',
          acknowledgedAt: saved?.acknowledgedAt,
        ),
      );
    }

    _localRunsByPeriod[key] = list;
    return list;
  }

  /// Updates adjustments for a draft payroll item (and persists draft to DB if table exists).
  Future<void> updatePayrollItem(MonthlyPayrollItem item) async {
    final key = _periodKey(item.year, item.month);
    final list = _localRunsByPeriod[key];
    if (list != null) {
      final idx = list.indexWhere((p) => p.staffId == item.staffId);
      if (idx != -1) list[idx] = item;
    }

    try {
      final businessId = await _getShopId();
      if (businessId == null) return;
      await _client.from('staff_payslips').upsert(
            item.toPayslipDbJson(businessId: businessId),
            onConflict: 'business_id,staff_id,year,month',
          );
    } catch (_) {}
  }

  /// Approves the monthly payroll for [year]/[month], publishes immutable per-staff
  /// payslips to `staff_payslips`, and notifies each staff member in Ngam Teams.
  Future<List<MonthlyPayrollItem>> approveMonthlyPayroll({
    required int year,
    required int month,
    required List<MonthlyPayrollItem> items,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final approvedItems = items
        .map((p) => p.copyWith(status: 'approved', approvedAt: nowUtc))
        .toList();
    final key = _periodKey(year, month);
    _localRunsByPeriod[key] = approvedItems;

    final businessId = await _getShopId();
    if (businessId == null) return approvedItems;

    final totalGross = approvedItems.fold(0.0, (s, i) => s + i.grossPay);
    final totalDeduct =
        approvedItems.fold(0.0, (s, i) => s + i.totalEmployeeDeductions);
    final totalNet = approvedItems.fold(0.0, (s, i) => s + i.netPay);
    final totalEmployerStat =
        approvedItems.fold(0.0, (s, i) => s + i.totalEmployerStatutory);

    String? payrollId;
    try {
      final existing = await _client
          .from('monthly_payrolls')
          .select('id')
          .eq('business_id', businessId)
          .eq('month', month)
          .eq('year', year)
          .maybeSingle();

      final richPayload = {
        'total_amount': totalNet,
        'total_gross': totalGross,
        'total_deductions': totalDeduct,
        'total_net': totalNet,
        'total_employer_statutory': totalEmployerStat,
        'staff_count': approvedItems.length,
        'status': 'approved',
        'approved_by': _client.auth.currentUser?.id,
        'approved_at': nowUtc.toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
      };

      if (existing != null) {
        payrollId = existing['id']?.toString();
        try {
          await _client
              .from('monthly_payrolls')
              .update(richPayload)
              .eq('id', existing['id']);
        } catch (_) {
          await _client.from('monthly_payrolls').update({
            'total_amount': totalNet,
            'status': 'approved',
          }).eq('id', existing['id']);
        }
      } else {
        try {
          final inserted = await _client
              .from('monthly_payrolls')
              .insert({
                'business_id': businessId,
                'month': month,
                'year': year,
                ...richPayload,
                'created_at': nowUtc.toIso8601String(),
              })
              .select('id')
              .single();
          payrollId = inserted['id']?.toString();
        } catch (_) {
          final inserted = await _client
              .from('monthly_payrolls')
              .insert({
                'business_id': businessId,
                'month': month,
                'year': year,
                'total_amount': totalNet,
                'status': 'approved',
                'created_at': nowUtc.toIso8601String(),
              })
              .select('id')
              .single();
          payrollId = inserted['id']?.toString();
        }
      }
    } catch (e) {
      debugPrint('[PayrollService] monthly_payrolls upsert error: $e');
    }

    // Publish per-staff payslips to `staff_payslips` (readable by each staff in Ngam Teams)
    try {
      final rows = approvedItems
          .map((item) => item.toPayslipDbJson(
                businessId: businessId,
                payrollId: payrollId,
              ))
          .toList();
      if (rows.isNotEmpty) {
        await _client.from('staff_payslips').upsert(
              rows,
              onConflict: 'business_id,staff_id,year,month',
            );
      }
    } catch (e) {
      debugPrint('[PayrollService] staff_payslips publish error: $e');
    }

    // Notify linked staff members in Ngam Teams
    for (final item in approvedItems) {
      if (item.userId == null || item.userId!.isEmpty) continue;
      try {
        await _client.from('notifications').insert({
          'user_id': item.userId,
          'title': 'Slip Gaji Rasmi Diterbitkan',
          'body':
              'Slip gaji ${item.month.toString().padLeft(2, '0')}/${item.year} (RM ${item.netPay.toStringAsFixed(2)}) sedia disemak & dimuat turun di Ngam Teams.',
          'type': 'payroll',
          'is_read': false,
        });
      } catch (_) {}
    }

    return approvedItems;
  }

  /// Marks an approved monthly payroll & all its staff payslips as Paid.
  Future<List<MonthlyPayrollItem>> markPayrollPaid({
    required int year,
    required int month,
    required List<MonthlyPayrollItem> items,
    String? paymentReference,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final ref = (paymentReference ?? '').trim();
    final paidItems = items
        .map((p) => p.copyWith(
              status: 'paid',
              paidAt: nowUtc,
              paymentReference: ref.isNotEmpty ? ref : p.paymentReference,
            ))
        .toList();
    final key = _periodKey(year, month);
    _localRunsByPeriod[key] = paidItems;

    final businessId = await _getShopId();
    if (businessId == null) return paidItems;

    try {
      try {
        await _client
            .from('monthly_payrolls')
            .update({
              'status': 'paid',
              'paid_at': nowUtc.toIso8601String(),
              if (ref.isNotEmpty) 'payment_reference': ref,
              'updated_at': nowUtc.toIso8601String(),
            })
            .eq('business_id', businessId)
            .eq('year', year)
            .eq('month', month);
      } catch (_) {
        await _client
            .from('monthly_payrolls')
            .update({'status': 'paid'})
            .eq('business_id', businessId)
            .eq('year', year)
            .eq('month', month);
      }

      await _client
          .from('staff_payslips')
          .update({
            'status': 'paid',
            'paid_at': nowUtc.toIso8601String(),
            if (ref.isNotEmpty) 'payment_reference': ref,
            'updated_at': nowUtc.toIso8601String(),
          })
          .eq('business_id', businessId)
          .eq('year', year)
          .eq('month', month);
    } catch (e) {
      debugPrint('[PayrollService] markPayrollPaid error: $e');
    }

    return paidItems;
  }
}
