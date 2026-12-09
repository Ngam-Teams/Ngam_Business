import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show ByteData, Uint8List, rootBundle;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../models/staff_payroll_model.dart';

/// Pure-Dart Official Malaysia Digital Payslip PDF 1.4 Generator for Ngam Business.
/// Embeds the official Ngam logo (`assets/app.png`) and produces a clean A4 payslip
/// compatible with Flutter Web/PWA (blob download) and Android/iOS/Desktop.
class PayslipPdfService {
  PayslipPdfService._();

  static const double _pageW = 595.28;
  static const double _pageH = 841.89;
  static const double _margin = 42.0;
  static const double _contentW = _pageW - (_margin * 2);
  static const double _rightX = _pageW - _margin;

  static Uint8List? _cachedLogoJpeg;
  static int _cachedLogoW = 200;
  static int _cachedLogoH = 200;

  static Future<({Uint8List bytes, int width, int height})?> _loadLogo() async {
    if (_cachedLogoJpeg != null) {
      return (bytes: _cachedLogoJpeg!, width: _cachedLogoW, height: _cachedLogoH);
    }
    ByteData? bd;
    try {
      bd = await rootBundle.load('assets/app.png');
    } catch (_) {
      try {
        bd = await rootBundle.load('assets/splash.png');
      } catch (e) {
        debugPrint('[PayslipPdfService] logo load error: $e');
        return null;
      }
    }
    final pngBytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    try {
      final codec = await ui.instantiateImageCodec(
        pngBytes,
        targetWidth: 200,
        targetHeight: 200,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      final w = frame.image.width;
      final h = frame.image.height;
      final rgba = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (rgba != null) {
        final decoded = img.Image.fromBytes(
          width: w,
          height: h,
          bytes: rgba.buffer,
          bytesOffset: rgba.offsetInBytes,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        );
        final jpg = img.encodeJpg(decoded, quality: 92);
        _cachedLogoJpeg = jpg;
        _cachedLogoW = w;
        _cachedLogoH = h;
        return (bytes: jpg, width: w, height: h);
      }
    } catch (e) {
      debugPrint('[PayslipPdfService] logo decode error: $e');
    }
    return null;
  }

  static Future<String?> generateAndDownloadPayslip({
    required MonthlyPayrollItem item,
    required String businessName,
    String? businessAddress,
    String? businessRegistrationNo,
  }) async {
    final logo = await _loadLogo();
    final pdfBytes = _buildPdfBytes(
      item: item,
      businessName: businessName,
      businessAddress: businessAddress,
      businessRegistrationNo: businessRegistrationNo,
      logo: logo,
    );

    final mm = item.month.toString().padLeft(2, '0');
    final safeName = item.staffName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final fileName = 'Slip_Gaji_${safeName}_${item.year}_$mm.pdf';

    return saveAndDownloadFile(
      bytes: pdfBytes,
      fileName: fileName,
      mimeType: 'application/pdf',
    );
  }

  static String _esc(String s) {
    final ascii = s.replaceAll(RegExp(r'[^\x20-\x7E]'), '');
    return ascii
        .replaceAll('\\', '\\\\')
        .replaceAll('(', '\\(')
        .replaceAll(')', '\\)');
  }

  static String _rm(double v) => 'RM ${v.toStringAsFixed(2)}';

  static String _monthLabel(int year, int month) {
    const m = [
      '', 'Januari', 'Februari', 'Mac', 'April', 'Mei', 'Jun',
      'Julai', 'Ogos', 'September', 'Oktober', 'November', 'Disember',
    ];
    final name = (month >= 1 && month <= 12) ? m[month] : '$month';
    return '$name $year';
  }

  static Uint8List _buildPdfBytes({
    required MonthlyPayrollItem item,
    required String businessName,
    String? businessAddress,
    String? businessRegistrationNo,
    ({Uint8List bytes, int width, int height})? logo,
  }) {
    final c = StringBuffer();

    void setFill(double r, double g, double b) =>
        c.writeln('${r.toStringAsFixed(3)} ${g.toStringAsFixed(3)} ${b.toStringAsFixed(3)} rg');
    void setStroke(double r, double g, double b) =>
        c.writeln('${r.toStringAsFixed(3)} ${g.toStringAsFixed(3)} ${b.toStringAsFixed(3)} RG');
    void rect(double x, double y, double w, double h, {bool fill = true, bool stroke = false}) {
      c.writeln('${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re');
      if (fill && stroke) {
        c.writeln('B');
      } else if (fill) {
        c.writeln('f');
      } else {
        c.writeln('S');
      }
    }

    void line(double x1, double y1, double x2, double y2, {double width = 0.6}) {
      c.writeln('${width.toStringAsFixed(2)} w');
      c.writeln('${x1.toStringAsFixed(2)} ${y1.toStringAsFixed(2)} m ${x2.toStringAsFixed(2)} ${y2.toStringAsFixed(2)} l S');
    }

    void text(String s, double x, double y, {double size = 10, bool bold = false, double r = 0.08, double g = 0.10, double b = 0.16}) {
      setFill(r, g, b);
      c.writeln('BT');
      c.writeln('/${bold ? 'F2' : 'F1'} ${size.toStringAsFixed(1)} Tf');
      c.writeln('1 0 0 1 ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Tm');
      c.writeln('(${_esc(s)}) Tj');
      c.writeln('ET');
    }

    void textRight(String s, double rightX, double y, {double size = 10, bool bold = false, double r = 0.08, double g = 0.10, double b = 0.16}) {
      final estW = _esc(s).length * size * (bold ? 0.54 : 0.50);
      text(s, rightX - estW, y, size: size, bold: bold, r: r, g: g, b: b);
    }

    // Header Banner
    setFill(0.06, 0.09, 0.16);
    rect(0, _pageH - 104, _pageW, 104);

    if (logo != null) {
      c.writeln('q');
      c.writeln('44 0 0 44 $_margin ${(_pageH - 76).toStringAsFixed(2)} cm');
      c.writeln('/Im1 Do');
      c.writeln('Q');
    }

    final double titleX = logo != null ? _margin + 56 : _margin;
    text(businessName.toUpperCase(), titleX, _pageH - 46, size: 15, bold: true, r: 1, g: 1, b: 1);
    if (businessRegistrationNo != null && businessRegistrationNo.trim().isNotEmpty) {
      text('SSM / Reg: ${businessRegistrationNo.trim()}', titleX, _pageH - 61, size: 8.5, r: 0.75, g: 0.80, b: 0.88);
    }
    if (businessAddress != null && businessAddress.trim().isNotEmpty) {
      final addr = businessAddress.trim();
      text(addr.length > 62 ? '${addr.substring(0, 62)}...' : addr, titleX, _pageH - 74, size: 8.5, r: 0.70, g: 0.75, b: 0.84);
    }

    textRight('SLIP GAJI RASMI / PAYSLIP', _rightX, _pageH - 44, size: 12.5, bold: true, r: 0.25, g: 0.86, b: 0.62);
    textRight('Tempoh: ${_monthLabel(item.year, item.month)}', _rightX, _pageH - 60, size: 9.5, bold: true, r: 1, g: 1, b: 1);
    textRight('Rujukan: ${item.payslipRef}', _rightX, _pageH - 74, size: 8.5, r: 0.78, g: 0.83, b: 0.90);

    // Employee Info Box
    double y = _pageH - 124;
    setFill(0.965, 0.973, 0.985);
    setStroke(0.86, 0.89, 0.93);
    rect(_margin, y - 82, _contentW, 82, fill: true, stroke: true);

    final col2X = _margin + 270;
    text('MAKLUMAT PEKERJA', _margin + 14, y - 18, size: 8.5, bold: true, r: 0.35, g: 0.42, b: 0.52);
    text(item.staffName, _margin + 14, y - 34, size: 12, bold: true);
    text('${item.designation}  |  ID: ${item.staffCode}', _margin + 14, y - 49, size: 9.5, r: 0.30, g: 0.35, b: 0.45);
    text('Hari Hadir: ${item.workingDaysPresent} hari   |   OT: ${item.overtimeHours.toStringAsFixed(1)} jam', _margin + 14, y - 65, size: 9, r: 0.30, g: 0.35, b: 0.45);

    text('BAYARAN & BERKANUN', col2X, y - 18, size: 8.5, bold: true, r: 0.35, g: 0.42, b: 0.52);
    final bankInfo = (item.bankName != null && item.bankName!.isNotEmpty)
        ? '${item.bankName} (${item.bankAccountMasked})'
        : 'Tunai / Pemindahan Bank';
    text('Bank: $bankInfo', col2X, y - 34, size: 9.5, bold: true);
    final statusLabel = item.status == 'paid'
        ? 'DIBAYAR (PAID)'
        : (item.status == 'approved' ? 'DILULUSKAN (APPROVED)' : 'DRAF (DRAFT)');
    text('Status: $statusLabel', col2X, y - 49, size: 9, bold: true, r: 0.05, g: 0.55, b: 0.36);
    final statIds = [
      if (item.epfNumber != null && item.epfNumber!.isNotEmpty) 'KWSP: ${item.epfNumber}',
      if (item.socsoNumber != null && item.socsoNumber!.isNotEmpty) 'PERKESO: ${item.socsoNumber}',
      if (item.taxNumber != null && item.taxNumber!.isNotEmpty) 'LHDN: ${item.taxNumber}',
    ].join('  |  ');
    if (statIds.isNotEmpty) {
      text(statIds, col2X, y - 65, size: 8.5, r: 0.35, g: 0.42, b: 0.52);
    }

    // Two-column Earnings & Deductions Table
    y -= 104;
    final halfW = (_contentW - 16) / 2;
    final leftColX = _margin;
    final rightColX = _margin + halfW + 16;

    // Column Headers
    setFill(0.06, 0.46, 0.35);
    rect(leftColX, y - 22, halfW, 22);
    text('PENDAPATAN (EARNINGS)', leftColX + 10, y - 15, size: 9, bold: true, r: 1, g: 1, b: 1);
    textRight('AMAUN', leftColX + halfW - 10, y - 15, size: 9, bold: true, r: 1, g: 1, b: 1);

    setFill(0.75, 0.18, 0.22);
    rect(rightColX, y - 22, halfW, 22);
    text('POTONGAN (DEDUCTIONS)', rightColX + 10, y - 15, size: 9, bold: true, r: 1, g: 1, b: 1);
    textRight('AMAUN', rightColX + halfW - 10, y - 15, size: 9, bold: true, r: 1, g: 1, b: 1);

    final earningsRows = <(String, double)>[
      ('Gaji Pokok (Basic Salary)', item.baseSalary),
      if (item.fixedAllowance > 0) ('Elaun Tetap (Fixed Allowance)', item.fixedAllowance),
      if (item.serviceCommission > 0) ('Komisen Servis', item.serviceCommission),
      if (item.productCommission > 0) ('Komisen Produk', item.productCommission),
      if (item.overtimePay > 0) ('Kerja Lebih Masa (${item.overtimeHours.toStringAsFixed(1)}j)', item.overtimePay),
      if (item.claimsReimbursement > 0) ('Tuntutan Diluluskan (Claims)', item.claimsReimbursement),
      if (item.tipsShare > 0) ('Perkongsian Tip', item.tipsShare),
      if (item.bonusOrAllowance > 0) ('Bonus / Elaun Khas', item.bonusOrAllowance),
    ];

    final deductionRows = <(String, double)>[
      if (item.epfEmployee > 0) ('KWSP / EPF Pekerja (${item.epfEmployeeRate.toStringAsFixed(0)}%)', item.epfEmployee),
      if (item.socsoEmployee > 0) ('PERKESO / SOCSO Pekerja', item.socsoEmployee),
      if (item.eisEmployee > 0) ('SIP / EIS Pekerja', item.eisEmployee),
      if (item.pcbTax > 0) ('PCB / MTD (LHDN)', item.pcbTax),
      if (item.unpaidLeaveDeduction > 0) ('Cuti Tanpa Gaji (${item.unpaidLeaveDays.toStringAsFixed(1)}h)', item.unpaidLeaveDeduction),
      if (item.penaltyOrDeduction > 0) ('Potongan Lain / Penalti', item.penaltyOrDeduction),
    ];
    if (deductionRows.isEmpty) {
      deductionRows.add(('Tiada Potongan', 0.0));
    }

    double ey = y - 40;
    for (final row in earningsRows) {
      text(row.$1, leftColX + 10, ey, size: 9.2);
      textRight(_rm(row.$2), leftColX + halfW - 10, ey, size: 9.2, bold: true);
      setStroke(0.90, 0.92, 0.95);
      line(leftColX, ey - 6, leftColX + halfW, ey - 6);
      ey -= 20;
    }

    double dy = y - 40;
    for (final row in deductionRows) {
      text(row.$1, rightColX + 10, dy, size: 9.2);
      textRight(_rm(row.$2), rightColX + halfW - 10, dy, size: 9.2, bold: true, r: 0.72, g: 0.14, b: 0.18);
      setStroke(0.90, 0.92, 0.95);
      line(rightColX, dy - 6, rightColX + halfW, dy - 6);
      dy -= 20;
    }

    final double bottomRowsY = (ey < dy ? ey : dy) - 8;
    // Totals bar
    setFill(0.94, 0.97, 0.96);
    rect(leftColX, bottomRowsY - 18, halfW, 22);
    text('JUMLAH KASAR (GROSS)', leftColX + 10, bottomRowsY - 10, size: 9, bold: true);
    textRight(_rm(item.grossPay), leftColX + halfW - 10, bottomRowsY - 10, size: 9.5, bold: true, r: 0.04, g: 0.45, b: 0.32);

    setFill(0.99, 0.94, 0.94);
    rect(rightColX, bottomRowsY - 18, halfW, 22);
    text('JUMLAH POTONGAN', rightColX + 10, bottomRowsY - 10, size: 9, bold: true);
    textRight(_rm(item.totalEmployeeDeductions), rightColX + halfW - 10, bottomRowsY - 10, size: 9.5, bold: true, r: 0.72, g: 0.14, b: 0.18);

    // Highlighted NET PAY Banner
    final double netBoxY = bottomRowsY - 82;
    setFill(0.06, 0.09, 0.16);
    rect(_margin, netBoxY, _contentW, 50);
    text('GAJI BERSIH DITERIMA (NET PAY)', _margin + 16, netBoxY + 29, size: 9.5, bold: true, r: 0.65, g: 0.75, b: 0.85);
    text('Dikreditkan ke: $bankInfo', _margin + 16, netBoxY + 13, size: 8.5, r: 0.55, g: 0.65, b: 0.78);
    textRight(_rm(item.netPay), _rightX - 16, netBoxY + 19, size: 18, bold: true, r: 0.25, g: 0.88, b: 0.62);

    // Employer Statutory Contributions Box
    final double erBoxY = netBoxY - 106;
    setFill(0.965, 0.973, 0.985);
    setStroke(0.86, 0.89, 0.93);
    rect(_margin, erBoxY, _contentW, 88, fill: true, stroke: true);
    text('CARUMAN MAJIKAN (EMPLOYER STATUTORY CONTRIBUTIONS)', _margin + 14, erBoxY + 70, size: 8.5, bold: true, r: 0.30, g: 0.38, b: 0.48);

    text('KWSP / EPF Majikan: ${_rm(item.epfEmployer)}', _margin + 14, erBoxY + 50, size: 9.2);
    text('PERKESO / SOCSO Majikan: ${_rm(item.socsoEmployer)}', _margin + 260, erBoxY + 50, size: 9.2);
    text('SIP / EIS Majikan: ${_rm(item.eisEmployer)}', _margin + 14, erBoxY + 33, size: 9.2);
    text('HRD Corp / HRDF (1%): ${_rm(item.hrdfEmployer)}', _margin + 260, erBoxY + 33, size: 9.2);
    setStroke(0.85, 0.88, 0.92);
    line(_margin + 14, erBoxY + 23, _rightX - 14, erBoxY + 23);
    text('Jumlah Kos Majikan (Total Employer Cost):', _margin + 14, erBoxY + 9, size: 9.2, bold: true);
    textRight(_rm(item.employerTotalCost), _rightX - 14, erBoxY + 9, size: 9.5, bold: true, r: 0.12, g: 0.30, b: 0.68);

    // Footer
    final generatedStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    text('Dijana secara automatik oleh Ngam Business Payroll & disegerakkan ke Ngam Teams pada $generatedStr.', _margin, 54, size: 8, r: 0.45, g: 0.50, b: 0.58);
    if (item.acknowledgedAt != null) {
      final ackStr = DateFormat('dd/MM/yyyy HH:mm').format(item.acknowledgedAt!.toLocal());
      text('Disahkan diterima oleh pekerja melalui Ngam Teams pada $ackStr.', _margin, 42, size: 8, bold: true, r: 0.05, g: 0.52, b: 0.35);
    } else {
      text('Dokumen janaan komputer — tandatangan fizikal tidak diperlukan.', _margin, 42, size: 8, r: 0.45, g: 0.50, b: 0.58);
    }

    return _assemblePdf(c.toString(), logo);
  }

  static Uint8List _assemblePdf(
    String contentStream,
    ({Uint8List bytes, int width, int height})? logo,
  ) {
    final contentBytes = latin1.encode(contentStream);
    final out = <int>[];
    final offsets = <int>[0];

    void writeStr(String s) => out.addAll(latin1.encode(s));
    void startObj(int num) {
      offsets.add(out.length);
      writeStr('$num 0 obj\n');
    }

    writeStr('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    // 1: Catalog
    startObj(1);
    writeStr('<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // 2: Pages
    startObj(2);
    writeStr('<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n');

    // 3: Page
    startObj(3);
    final xObjRes = logo != null ? ' /XObject << /Im1 7 0 R >>' : '';
    writeStr(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_pageW.toStringAsFixed(2)} ${_pageH.toStringAsFixed(2)}] '
      '/Resources << /Font << /F1 4 0 R /F2 5 0 R >>$xObjRes >> /Contents 6 0 R >>\nendobj\n',
    );

    // 4: Helvetica
    startObj(4);
    writeStr('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\nendobj\n');

    // 5: Helvetica-Bold
    startObj(5);
    writeStr('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>\nendobj\n');

    // 6: Content Stream
    startObj(6);
    writeStr('<< /Length ${contentBytes.length} >>\nstream\n');
    out.addAll(contentBytes);
    writeStr('\nendstream\nendobj\n');

    // 7: Optional Logo JPEG XObject
    if (logo != null) {
      startObj(7);
      writeStr(
        '<< /Type /XObject /Subtype /Image /Width ${logo.width} /Height ${logo.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${logo.bytes.length} >>\nstream\n',
      );
      out.addAll(logo.bytes);
      writeStr('\nendstream\nendobj\n');
    }

    final xrefOffset = out.length;
    final totalObjs = offsets.length;
    writeStr('xref\n0 $totalObjs\n');
    writeStr('0000000000 65535 f \n');
    for (int i = 1; i < totalObjs; i++) {
      writeStr('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    writeStr('trailer\n<< /Size $totalObjs /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');
    return Uint8List.fromList(out);
  }
}
