import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show ByteData, Uint8List, rootBundle;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:ngam_business/core/config/app_env_urls.dart';

import '../../../core/utils/file_saver/file_saver.dart';
import '../../orders/data/orders_service.dart';

/// Data model for Shift Z-Report exports (PDF, Excel, CSV).
class ShiftZReportData {
  final String businessName;
  final String shiftName;
  final String shiftRef;
  final String cashierName;
  final DateTime? openedAt;
  final DateTime closedAt;
  final double openingFloat;
  final double cashSales;
  final double qrSales;
  final double cardSales;
  final double pettyCashIn;
  final double pettyCashOut;
  final double expectedCash;
  final double countedCash;
  final double discrepancy;
  final double totalRevenue;
  final List<Map<String, dynamic>> pettyCashEntries;

  const ShiftZReportData({
    required this.businessName,
    required this.shiftName,
    required this.shiftRef,
    required this.cashierName,
    required this.openedAt,
    required this.closedAt,
    required this.openingFloat,
    required this.cashSales,
    required this.qrSales,
    required this.cardSales,
    required this.pettyCashIn,
    required this.pettyCashOut,
    required this.expectedCash,
    required this.countedCash,
    required this.discrepancy,
    required this.totalRevenue,
    this.pettyCashEntries = const [],
  });
}

/// Pure-Dart Executive Export Service for Cash Drawer Shift Z-Reports & Daily Sales.
/// Produces:
/// - Polished A4 PDF 1.4 reports (with Ngam logo, KPI cards, reconciliation tables)
/// - Richly styled Microsoft Excel workbooks (.xls SpreadsheetML XML — native in Excel/Sheets/Numbers)
/// - Formula-safe UTF-8 BOM CSV files
/// 100% Web/WASM and Mobile compatible with zero native plugin dependencies.
class ZReportExportService {
  ZReportExportService._();

  // A4 dimensions (points)
  static const double _pageW = 595.28;
  static const double _pageH = 841.89;
  static const double _margin = 42.0;
  static const double _contentW = _pageW - (_margin * 2); // 511.28
  static const double _rightX = _pageW - _margin;

  // Palette (0..1 RGB)
  static const String _cInk = '0.06 0.09 0.16'; // #0F172A
  static const String _cSlate = '0.28 0.33 0.41'; // #475569
  static const String _cMuted = '0.47 0.53 0.60'; // #788699
  static const String _cBorder = '0.88 0.91 0.94'; // #E2E8F0
  static const String _cCardBg = '0.97 0.98 0.99'; // #F8FAFC
  static const String _cZebra = '0.985 0.99 0.995';
  static const String _cDarkHeader = '0.07 0.09 0.15'; // #111827
  static const String _cWhite = '1 1 1';
  static const String _cEmerald = '0.06 0.73 0.51'; // #10B981
  static const String _cEmeraldDark = '0.02 0.47 0.34'; // #057857
  static const String _cEmeraldTint = '0.93 0.99 0.96'; // #ECFDF5
  static const String _cBlue = '0.15 0.52 0.96'; // #2585F5
  static const String _cBlueTint = '0.94 0.97 1.00'; // #EFF6FF
  static const String _cRed = '0.86 0.15 0.15'; // #DC2626
  static const String _cRedTint = '0.99 0.95 0.95'; // #FEF2F2

  static Uint8List? _cachedLogoJpeg;
  static int _cachedLogoW = 240;
  static int _cachedLogoH = 240;

  static Future<({Uint8List bytes, int width, int height})?> _loadLogoJpeg() async {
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
        debugPrint('[ZReportExportService] Logo load skipped: $e');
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
    } catch (_) {
      try {
        final src = img.decodePng(pngBytes);
        if (src != null) {
          final resized = img.copyResize(src, width: 200, height: 200);
          final jpg = img.encodeJpg(resized, quality: 92);
          _cachedLogoJpeg = jpg;
          _cachedLogoW = resized.width;
          _cachedLogoH = resized.height;
          return (bytes: jpg, width: resized.width, height: resized.height);
        }
      } catch (_) {}
    }
    return null;
  }

  // ===========================================================================
  // 1. SHIFT Z-REPORT EXPORTS (PDF / EXCEL / CSV)
  // ===========================================================================

  static Future<String?> exportShiftZReportPdf(ShiftZReportData data) async {
    final logo = await _loadLogoJpeg();
    final cmds = <String>[];

    // Top accent ribbon
    cmds.add('$_cEmerald rg 0 ${_f(_pageH - 7)} ${_f(_pageW)} 7 re f');

    // Dark executive header banner
    const double bannerH = 92;
    final double bannerY = _pageH - 22 - bannerH;
    _drawRoundedBox(
      cmds,
      x: _margin,
      y: bannerY,
      w: _contentW,
      h: bannerH,
      r: 10,
      fillRgb: _cDarkHeader,
    );

    double titleStartX = _margin + 18;
    if (logo != null) {
      const double logoSize = 44;
      final double logoX = _margin + 16;
      final double logoY = bannerY + (bannerH - logoSize) / 2;
      _drawRoundedBox(
        cmds,
        x: logoX - 2,
        y: logoY - 2,
        w: logoSize + 4,
        h: logoSize + 4,
        r: 8,
        fillRgb: _cWhite,
      );
      cmds.add('q ${_f(logoSize)} 0 0 ${_f(logoSize)} ${_f(logoX)} ${_f(logoY)} cm /Im1 Do Q');
      titleStartX = logoX + logoSize + 14;
    }

    _drawText(
      cmds,
      'Z-REPORT AUDIT PENUTUPAN SYIF',
      x: titleStartX,
      y: bannerY + bannerH - 30,
      size: 13.5,
      bold: true,
      rgb: _cWhite,
    );
    _drawText(
      cmds,
      _truncate(data.businessName, 44),
      x: titleStartX,
      y: bannerY + bannerH - 49,
      size: 10.5,
      bold: true,
      rgb: _cEmerald,
    );
    final openStr = data.openedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(data.openedAt!)
        : '-';
    final closeStr = DateFormat('dd MMM yyyy, hh:mm a').format(data.closedAt);
    _drawText(
      cmds,
      'Mula: $openStr   |   Tamat: $closeStr',
      x: titleStartX,
      y: bannerY + 18,
      size: 8.2,
      rgb: '0.78 0.82 0.88',
    );

    // Reference pill on top-right of banner
    final refBadge = data.shiftRef.isNotEmpty ? data.shiftRef : 'Z-REPORT';
    final badgeW = _estimateTextWidth(refBadge, 9, bold: true) + 20;
    _drawRoundedBox(
      cmds,
      x: _rightX - 16 - badgeW,
      y: bannerY + bannerH - 34,
      w: badgeW,
      h: 22,
      r: 6,
      fillRgb: _cEmerald,
    );
    _drawTextCenter(
      cmds,
      refBadge,
      centerX: _rightX - 16 - (badgeW / 2),
      y: bannerY + bannerH - 26,
      size: 9,
      bold: true,
      rgb: _cInk,
    );

    // Metadata strip
    double y = bannerY - 16;
    const double metaH = 44;
    _drawRoundedBox(
      cmds,
      x: _margin,
      y: y - metaH,
      w: _contentW,
      h: metaH,
      r: 8,
      fillRgb: _cCardBg,
      strokeRgb: _cBorder,
    );
    final thirdW = _contentW / 3;
    _drawMetaCell(cmds, x: _margin + 14, yTop: y, label: 'NAMA SYIF', value: _truncate(data.shiftName, 22));
    _drawMetaCell(cmds, x: _margin + thirdW + 10, yTop: y, label: 'JURUWANG', value: _truncate(data.cashierName, 22));
    _drawMetaCell(
      cmds,
      x: _margin + (thirdW * 2) + 10,
      yTop: y,
      label: 'TARIKH CETAKAN',
      value: DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now()),
    );
    y -= metaH + 16;

    // 3 KPI Highlight Cards
    const double kpiH = 62;
    const double kpiGap = 10;
    final double kpiW = (_contentW - (kpiGap * 2)) / 3;
    final bool isBalanced = data.discrepancy.abs() < 0.005;
    final String varianceLabel = isBalanced
        ? 'Tepat (RM 0.00)'
        : '${data.discrepancy > 0 ? "+" : "-"}RM ${data.discrepancy.abs().toStringAsFixed(2)}';
    final String varianceColor = isBalanced
        ? _cEmeraldDark
        : (data.discrepancy > 0 ? _cBlue : _cRed);
    final String varianceTint = isBalanced
        ? _cEmeraldTint
        : (data.discrepancy > 0 ? _cBlueTint : _cRedTint);

    _drawKpiCard(
      cmds,
      x: _margin,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'JUMLAH HASIL SYIF',
      value: 'RM ${data.totalRevenue.toStringAsFixed(2)}',
      fillRgb: _cEmeraldTint,
      accentRgb: _cEmeraldDark,
    );
    _drawKpiCard(
      cmds,
      x: _margin + kpiW + kpiGap,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'TUNAI SEBENAR DIKIRA',
      value: 'RM ${data.countedCash.toStringAsFixed(2)}',
      fillRgb: _cBlueTint,
      accentRgb: _cBlue,
    );
    _drawKpiCard(
      cmds,
      x: _margin + (kpiW + kpiGap) * 2,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'SELISIH TUNAI (VARIANCE)',
      value: varianceLabel,
      fillRgb: varianceTint,
      accentRgb: varianceColor,
    );
    y -= kpiH + 20;

    // Section 1: Cash Drawer Reconciliation Table
    y = _drawSectionHeader(cmds, title: '1. RINGKASAN & PENYELARASAN TUNAI LACI', yTop: y);
    final cashRows = <(String, String, bool, String?)>[
      ('Baki Awal Tunai (Opening Float)', 'RM ${data.openingFloat.toStringAsFixed(2)}', false, null),
      ('Jualan Tunai (Cash Sales)', 'RM ${data.cashSales.toStringAsFixed(2)}', false, null),
      ('Wang Runcit Masuk (Cash In)', '+ RM ${data.pettyCashIn.toStringAsFixed(2)}', false, _cEmeraldDark),
      ('Wang Runcit Keluar (Cash Out)', '- RM ${data.pettyCashOut.toStringAsFixed(2)}', false, data.pettyCashOut > 0 ? _cRed : null),
      ('Jangkaan Tunai Dalam Laci (Expected)', 'RM ${data.expectedCash.toStringAsFixed(2)}', true, _cInk),
      ('Kiraan Tunai Fizikal Sebenar (Counted)', 'RM ${data.countedCash.toStringAsFixed(2)}', true, _cBlue),
      (
        'Selisih Tunai (Variance)',
        isBalanced
            ? 'Tepat RM 0.00'
            : '${data.discrepancy > 0 ? "+" : "-"}RM ${data.discrepancy.abs().toStringAsFixed(2)} (${data.discrepancy > 0 ? "Lebihan" : "Kurangan"})',
        true,
        varianceColor,
      ),
    ];
    y = _drawKeyValueTable(cmds, rows: cashRows, yTop: y);
    y -= 18;

    // Section 2: Non-Cash & Overall Revenue Summary
    y = _drawSectionHeader(cmds, title: '2. SALURAN PEMBAYARAN DIGITAL & HASIL KESELURUHAN', yTop: y);
    final digitalRows = <(String, String, bool, String?)>[
      ('Jualan Tunai (Cash)', 'RM ${data.cashSales.toStringAsFixed(2)}', false, null),
      ('DuitNow QR / E-Wallet', 'RM ${data.qrSales.toStringAsFixed(2)}', false, null),
      ('Kad Kredit / Debit (Terminal)', 'RM ${data.cardSales.toStringAsFixed(2)}', false, null),
      ('JUMLAH HASIL KESELURUHAN SYIF', 'RM ${data.totalRevenue.toStringAsFixed(2)}', true, _cEmeraldDark),
    ];
    y = _drawKeyValueTable(cmds, rows: digitalRows, yTop: y, highlightLastRow: true);

    // Optional Section 3: Petty Cash Entries (up to 6 rows so it stays cleanly on A4)
    if (data.pettyCashEntries.isNotEmpty && y > 175) {
      y -= 18;
      y = _drawSectionHeader(
        cmds,
        title: '3. REKOD WANG RUNCIT (${data.pettyCashEntries.length} TRANSAKSI)',
        yTop: y,
      );
      final maxEntries = ((y - 95) / 20).floor().clamp(1, 6);
      final visible = data.pettyCashEntries.take(maxEntries).toList();
      final pettyRows = visible.map((e) {
        final isOut = e['type'] == 'out';
        final amt = (e['amount'] as num?)?.toDouble() ?? 0.0;
        final reason = (e['reason'] ?? '-').toString();
        final time = (e['time'] ?? '').toString();
        final lbl = time.isNotEmpty ? '[$time] ${_truncate(reason, 46)}' : _truncate(reason, 54);
        return (
          lbl,
          '${isOut ? "-" : "+"} RM ${amt.toStringAsFixed(2)}',
          false,
          isOut ? _cRed : _cEmeraldDark,
        );
      }).toList();
      if (data.pettyCashEntries.length > maxEntries) {
        pettyRows.add((
          '+ ${data.pettyCashEntries.length - maxEntries} lagi rekod (lihat fail Excel untuk senarai penuh)',
          '',
          false,
          _cMuted,
        ));
      }
      _drawKeyValueTable(cmds, rows: pettyRows, yTop: y);
    }

    _drawFooter(cmds, subtitle: 'Laporan Audit Z-Report Rasmi - Dijana secara digital oleh Ngam Business');

    final pdfBytes = _compilePdf(cmds, logo: logo);
    final safeRef = _sanitizeFileName(data.shiftRef.isNotEmpty ? data.shiftRef : 'SHF');
    return saveAndDownloadFile(
      bytes: pdfBytes,
      fileName: 'Z_Report_$safeRef.pdf',
      mimeType: 'application/pdf',
    );
  }

  static Future<String?> exportShiftZReportExcel(ShiftZReportData data) async {
    final openStr = data.openedAt != null
        ? DateFormat('dd/MM/yyyy hh:mm a').format(data.openedAt!)
        : '-';
    final closeStr = DateFormat('dd/MM/yyyy hh:mm a').format(data.closedAt);
    final isBalanced = data.discrepancy.abs() < 0.005;
    final varianceStatus = isBalanced
        ? 'Tepat'
        : (data.discrepancy > 0 ? 'Lebihan' : 'Kurangan');

    final xml = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<?mso-application progid="Excel.Sheet"?>')
      ..writeln(
        '<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet"'
        ' xmlns:o="urn:schemas-microsoft-com:office:office"'
        ' xmlns:x="urn:schemas-microsoft-com:office:excel"'
        ' xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">',
      )
      ..write(_excelStylesXml())
      ..writeln('<Worksheet ss:Name="Laporan Z-Report">')
      ..writeln('<Table ss:ExpandedColumnCount="4">')
      ..writeln('<Column ss:Width="175"/>')
      ..writeln('<Column ss:Width="250"/>')
      ..writeln('<Column ss:Width="135"/>')
      ..writeln('<Column ss:Width="120"/>');

    // Title Banner
    xml.writeln(
      '<Row ss:Height="30">'
      '<Cell ss:MergeAcross="3" ss:StyleID="TitleBanner">'
      '<Data ss:Type="String">${_xmlEsc("LAPORAN AUDIT Z-REPORT — ${data.businessName}")}</Data>'
      '</Cell></Row>',
    );
    xml.writeln(
      '<Row ss:Height="20">'
      '<Cell ss:MergeAcross="3" ss:StyleID="SubBanner">'
      '<Data ss:Type="String">${_xmlEsc("Rujukan: ${data.shiftRef}  |  Syif: ${data.shiftName}  |  Juruwang: ${data.cashierName}")}</Data>'
      '</Cell></Row>',
    );
    xml.writeln('<Row ss:Height="10"/>');

    // Metadata
    _excelSectionRow(xml, 'MAKLUMAT SYIF', colSpan: 3);
    _excelTextRow(xml, ['Perniagaan', data.businessName, 'Rujukan Syif', data.shiftRef], alt: false);
    _excelTextRow(xml, ['Nama Syif', data.shiftName, 'Juruwang', data.cashierName], alt: true);
    _excelTextRow(xml, ['Masa Mula', openStr, 'Masa Tamat', closeStr], alt: false);
    xml.writeln('<Row ss:Height="10"/>');

    // Cash Drawer Reconciliation
    _excelSectionRow(xml, 'PENYELARASAN TUNAI LACI (CASH DRAWER)', colSpan: 3);
    _excelHeaderRow(xml, ['Kategori', 'Butiran', 'Jumlah (RM)', 'Catatan']);
    _excelMoneyRow(xml, 'Tunai Laci', 'Baki Awal Float (Opening Float)', data.openingFloat, 'Modal permulaan', alt: false);
    _excelMoneyRow(xml, 'Tunai Laci', 'Jualan Tunai (Cash Sales)', data.cashSales, 'Kutipan tunai', alt: true);
    _excelMoneyRow(xml, 'Wang Runcit', 'Wang Runcit Masuk (Cash In)', data.pettyCashIn, 'Tambahan tunai', alt: false);
    _excelMoneyRow(xml, 'Wang Runcit', 'Wang Runcit Keluar (Cash Out)', -data.pettyCashOut, 'Perbelanjaan runcit', alt: true);
    _excelMoneyRow(xml, 'Audit', 'Jangkaan Tunai Dalam Laci (Expected)', data.expectedCash, 'Float + Tunai + Masuk - Keluar', alt: false, bold: true);
    _excelMoneyRow(xml, 'Audit', 'Kiraan Tunai Sebenar (Counted)', data.countedCash, 'Kiraan fizikal', alt: true, bold: true);
    _excelMoneyRow(xml, 'Audit', 'Selisih Tunai (Variance)', data.discrepancy, varianceStatus, alt: false, bold: true);
    xml.writeln('<Row ss:Height="10"/>');

    // Non-cash + Grand Total
    _excelSectionRow(xml, 'SALURAN PEMBAYARAN & HASIL KESELURUHAN', colSpan: 3);
    _excelHeaderRow(xml, ['Saluran', 'Butiran', 'Jumlah (RM)', 'Status']);
    _excelMoneyRow(xml, 'Tunai', 'Jualan Tunai', data.cashSales, 'Disahkan', alt: false);
    _excelMoneyRow(xml, 'Digital', 'DuitNow QR / E-Wallet', data.qrSales, 'Disahkan', alt: true);
    _excelMoneyRow(xml, 'Digital', 'Kad Kredit / Debit', data.cardSales, 'Disahkan', alt: false);
    _excelTotalRow(xml, 'JUMLAH HASIL KESELURUHAN SYIF', data.totalRevenue, 'Tutup Syif');

    xml.writeln('</Table></Worksheet>');

    // Optional Worksheet 2: Petty Cash
    if (data.pettyCashEntries.isNotEmpty) {
      xml
        ..writeln('<Worksheet ss:Name="Wang Runcit">')
        ..writeln('<Table ss:ExpandedColumnCount="4">')
        ..writeln('<Column ss:Width="90"/>')
        ..writeln('<Column ss:Width="110"/>')
        ..writeln('<Column ss:Width="280"/>')
        ..writeln('<Column ss:Width="130"/>');
      xml.writeln(
        '<Row ss:Height="28">'
        '<Cell ss:MergeAcross="3" ss:StyleID="TitleBanner">'
        '<Data ss:Type="String">${_xmlEsc("REKOD WANG RUNCIT — ${data.shiftRef}")}</Data>'
        '</Cell></Row>',
      );
      _excelHeaderRow(xml, ['Masa', 'Jenis', 'Catatan / Sebab', 'Jumlah (RM)']);
      for (int i = 0; i < data.pettyCashEntries.length; i++) {
        final e = data.pettyCashEntries[i];
        final isOut = e['type'] == 'out';
        final amt = (e['amount'] as num?)?.toDouble() ?? 0.0;
        final style = i.isOdd ? 'CellAlt' : 'Cell';
        final mStyle = i.isOdd ? 'MoneyAlt' : 'Money';
        xml.writeln(
          '<Row ss:Height="21">'
          '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc((e['time'] ?? '-').toString())}</Data></Cell>'
          '<Cell ss:StyleID="$style"><Data ss:Type="String">${isOut ? "Keluar (Out)" : "Masuk (In)"}</Data></Cell>'
          '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(_guardFormula((e['reason'] ?? '-').toString()))}</Data></Cell>'
          '<Cell ss:StyleID="$mStyle"><Data ss:Type="Number">${(isOut ? -amt : amt).toStringAsFixed(2)}</Data></Cell>'
          '</Row>',
        );
      }
      xml.writeln('</Table></Worksheet>');
    }

    xml.writeln('</Workbook>');

    final bytes = Uint8List.fromList(utf8.encode(xml.toString()));
    final safeRef = _sanitizeFileName(data.shiftRef.isNotEmpty ? data.shiftRef : 'SHF');
    return saveAndDownloadFile(
      bytes: bytes,
      fileName: 'Z_Report_$safeRef.xls',
      mimeType: 'application/vnd.ms-excel',
    );
  }

  static Future<String?> exportShiftZReportCsv(ShiftZReportData data) async {
    final openStr = data.openedAt != null
        ? DateFormat('dd/MM/yyyy hh:mm a').format(data.openedAt!)
        : '-';
    final closeStr = DateFormat('dd/MM/yyyy hh:mm a').format(data.closedAt);

    final csv = StringBuffer()
      ..writeln('Kategori,Butiran,Nilai')
      ..writeln('Maklumat,Perniagaan,${_sanitizeCsv(data.businessName)}')
      ..writeln('Maklumat,Nama_Syif,${_sanitizeCsv(data.shiftName)}')
      ..writeln('Maklumat,Rujukan_Syif,${_sanitizeCsv(data.shiftRef)}')
      ..writeln('Maklumat,Juruwang,${_sanitizeCsv(data.cashierName)}')
      ..writeln('Maklumat,Masa_Mula,${_sanitizeCsv(openStr)}')
      ..writeln('Maklumat,Masa_Tamat,${_sanitizeCsv(closeStr)}')
      ..writeln('Tunai,Baki_Awal_Float,${data.openingFloat.toStringAsFixed(2)}')
      ..writeln('Tunai,Jualan_Tunai,${data.cashSales.toStringAsFixed(2)}')
      ..writeln('Tunai,Wang_Runcit_Masuk,${data.pettyCashIn.toStringAsFixed(2)}')
      ..writeln('Tunai,Wang_Runcit_Keluar,-${data.pettyCashOut.toStringAsFixed(2)}')
      ..writeln('Tunai,Tunai_Dijangka,${data.expectedCash.toStringAsFixed(2)}')
      ..writeln('Tunai,Tunai_Dikira,${data.countedCash.toStringAsFixed(2)}')
      ..writeln('Tunai,Perbezaan_Variance,${data.discrepancy.toStringAsFixed(2)}')
      ..writeln('Digital,DuitNow_QR,${data.qrSales.toStringAsFixed(2)}')
      ..writeln('Digital,Kad_Bank,${data.cardSales.toStringAsFixed(2)}')
      ..writeln('Ringkasan,JUMLAH_HASIL,${data.totalRevenue.toStringAsFixed(2)}');

    final safeRef = _sanitizeFileName(data.shiftRef.isNotEmpty ? data.shiftRef : 'SHF');
    return saveAndDownloadCsv(
      csvContent: csv.toString(),
      fileName: 'Z_Report_$safeRef.csv',
    );
  }

  // ===========================================================================
  // 2. DAILY SALES SUMMARY (Z-READING) EXPORTS (PDF / EXCEL / CSV)
  // ===========================================================================

  static Future<String?> exportDailySalesPdf({
    required String businessName,
    required DateTime reportDate,
    required List<OrderModel> orders,
  }) async {
    final logo = await _loadLogoJpeg();
    final cmds = <String>[];

    final validOrders = orders.where((o) => o.status != 'cancelled').toList();
    final totalRevenue = validOrders.fold<double>(0.0, (s, o) => s + o.total);
    final completedCount = orders.where((o) => o.status == 'completed').length;
    final pendingCount = orders.where((o) => o.status == 'pending').length;
    final dateDisplay = DateFormat('dd MMMM yyyy').format(reportDate);
    final dateShort = DateFormat('yyyy-MM-dd').format(reportDate);

    // Top accent ribbon
    cmds.add('$_cBlue rg 0 ${_f(_pageH - 7)} ${_f(_pageW)} 7 re f');

    // Header banner
    const double bannerH = 88;
    final double bannerY = _pageH - 22 - bannerH;
    _drawRoundedBox(
      cmds,
      x: _margin,
      y: bannerY,
      w: _contentW,
      h: bannerH,
      r: 10,
      fillRgb: _cDarkHeader,
    );

    double titleStartX = _margin + 18;
    if (logo != null) {
      const double logoSize = 42;
      final double logoX = _margin + 16;
      final double logoY = bannerY + (bannerH - logoSize) / 2;
      _drawRoundedBox(
        cmds,
        x: logoX - 2,
        y: logoY - 2,
        w: logoSize + 4,
        h: logoSize + 4,
        r: 8,
        fillRgb: _cWhite,
      );
      cmds.add('q ${_f(logoSize)} 0 0 ${_f(logoSize)} ${_f(logoX)} ${_f(logoY)} cm /Im1 Do Q');
      titleStartX = logoX + logoSize + 14;
    }

    _drawText(
      cmds,
      'RINGKASAN JUALAN HARIAN (Z-READING)',
      x: titleStartX,
      y: bannerY + bannerH - 29,
      size: 13.5,
      bold: true,
      rgb: _cWhite,
    );
    _drawText(
      cmds,
      _truncate(businessName, 44),
      x: titleStartX,
      y: bannerY + bannerH - 47,
      size: 10.5,
      bold: true,
      rgb: _cEmerald,
    );
    _drawText(
      cmds,
      'Tarikh Laporan: $dateDisplay   |   Dijana: ${DateFormat("hh:mm a").format(DateTime.now())}',
      x: titleStartX,
      y: bannerY + 17,
      size: 8.3,
      rgb: '0.78 0.82 0.88',
    );

    double y = bannerY - 18;

    // 3 KPI Cards
    const double kpiH = 62;
    const double kpiGap = 10;
    final double kpiW = (_contentW - (kpiGap * 2)) / 3;
    _drawKpiCard(
      cmds,
      x: _margin,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'JUMLAH JUALAN HARI INI',
      value: 'RM ${totalRevenue.toStringAsFixed(2)}',
      fillRgb: _cEmeraldTint,
      accentRgb: _cEmeraldDark,
    );
    _drawKpiCard(
      cmds,
      x: _margin + kpiW + kpiGap,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'JUMLAH PESANAN',
      value: '${orders.length} Pesanan',
      fillRgb: _cBlueTint,
      accentRgb: _cBlue,
    );
    _drawKpiCard(
      cmds,
      x: _margin + (kpiW + kpiGap) * 2,
      y: y - kpiH,
      w: kpiW,
      h: kpiH,
      label: 'SELESAI / MENUNGGU',
      value: '$completedCount Selesai | $pendingCount Menunggu',
      fillRgb: _cCardBg,
      accentRgb: _cInk,
      valueSize: 10.5,
    );
    y -= kpiH + 22;

    // Orders Table
    y = _drawSectionHeader(cmds, title: 'SENARAI TRANSAKSI PESANAN ($dateDisplay)', yTop: y);

    // Table header bar
    const double headerH = 24;
    _drawRoundedBox(
      cmds,
      x: _margin,
      y: y - headerH,
      w: _contentW,
      h: headerH,
      r: 5,
      fillRgb: _cDarkHeader,
    );
    final colRef = _margin + 10;
    final colTime = _margin + 108;
    final colCust = _margin + 168;
    final colStatus = _margin + 332;
    final colAmtRight = _rightX - 10;

    final hTextY = y - 15.5;
    _drawText(cmds, 'RUJUKAN', x: colRef, y: hTextY, size: 8, bold: true, rgb: _cWhite);
    _drawText(cmds, 'MASA', x: colTime, y: hTextY, size: 8, bold: true, rgb: _cWhite);
    _drawText(cmds, 'PELANGGAN', x: colCust, y: hTextY, size: 8, bold: true, rgb: _cWhite);
    _drawText(cmds, 'STATUS', x: colStatus, y: hTextY, size: 8, bold: true, rgb: _cWhite);
    _drawTextRight(cmds, 'JUMLAH (RM)', rightX: colAmtRight, y: hTextY, size: 8, bold: true, rgb: _cWhite);
    y -= headerH + 2;

    if (orders.isEmpty) {
      _drawRoundedBox(
        cmds,
        x: _margin,
        y: y - 44,
        w: _contentW,
        h: 44,
        r: 6,
        fillRgb: _cCardBg,
        strokeRgb: _cBorder,
      );
      _drawTextCenter(
        cmds,
        'Tiada transaksi pesanan direkodkan untuk tarikh ini.',
        centerX: _pageW / 2,
        y: y - 26,
        size: 9.5,
        rgb: _cMuted,
      );
    } else {
      const double rowH = 22;
      final maxRows = ((y - 115) / rowH).floor().clamp(1, 22);
      final visible = orders.take(maxRows).toList();
      for (int i = 0; i < visible.length; i++) {
        final o = visible[i];
        final rowBottom = y - rowH;
        if (i.isOdd) {
          cmds.add('$_cZebra rg ${_f(_margin)} ${_f(rowBottom)} ${_f(_contentW)} ${_f(rowH)} re f');
        }
        cmds.add('$_cBorder RG 0.45 w ${_f(_margin)} ${_f(rowBottom)} m ${_f(_rightX)} ${_f(rowBottom)} l S');

        final ty = rowBottom + 7.5;
        final custName = (o.customerName != null && o.customerName!.trim().isNotEmpty)
            ? o.customerName!.trim()
            : 'Pelanggan Walk-In';
        final timeStr = DateFormat('hh:mm a').format(o.createdAt);
        final statusColor = o.status == 'completed'
            ? _cEmeraldDark
            : (o.status == 'cancelled' ? _cRed : _cBlue);

        _drawText(cmds, _truncate(o.refCode, 15), x: colRef, y: ty, size: 8.3, bold: true, rgb: _cInk);
        _drawText(cmds, timeStr, x: colTime, y: ty, size: 8.2, rgb: _cSlate);
        _drawText(cmds, _truncate(custName, 26), x: colCust, y: ty, size: 8.4, rgb: _cInk);
        _drawText(cmds, _truncate(o.status.toUpperCase(), 12), x: colStatus, y: ty, size: 7.8, bold: true, rgb: statusColor);
        _drawTextRight(cmds, 'RM ${o.total.toStringAsFixed(2)}', rightX: colAmtRight, y: ty, size: 8.5, bold: true, rgb: _cInk);
        y -= rowH;
      }

      if (orders.length > maxRows) {
        y -= 16;
        _drawText(
          cmds,
          '+ ${orders.length - maxRows} pesanan tambahan (muat turun Excel/CSV untuk rekod penuh)',
          x: _margin + 8,
          y: y,
          size: 8.2,
          rgb: _cMuted,
        );
      }

      // Grand total strip
      y -= 28;
      _drawRoundedBox(
        cmds,
        x: _margin,
        y: y,
        w: _contentW,
        h: 30,
        r: 7,
        fillRgb: _cEmeraldTint,
        strokeRgb: _cEmerald,
        strokeWidth: 0.9,
      );
      _drawText(
        cmds,
        'JUMLAH KESELURUHAN (${validOrders.length} PESANAN SAH)',
        x: _margin + 12,
        y: y + 11,
        size: 9.5,
        bold: true,
        rgb: _cEmeraldDark,
      );
      _drawTextRight(
        cmds,
        'RM ${totalRevenue.toStringAsFixed(2)}',
        rightX: _rightX - 12,
        y: y + 11,
        size: 11,
        bold: true,
        rgb: _cEmeraldDark,
      );
    }

    _drawFooter(cmds, subtitle: 'Ringkasan Jualan Harian (Z-Reading) - Dijana secara digital oleh Ngam Business');

    final pdfBytes = _compilePdf(cmds, logo: logo);
    return saveAndDownloadFile(
      bytes: pdfBytes,
      fileName: 'Z_Reading_$dateShort.pdf',
      mimeType: 'application/pdf',
    );
  }

  static Future<String?> exportDailySalesExcel({
    required String businessName,
    required DateTime reportDate,
    required List<OrderModel> orders,
  }) async {
    final validOrders = orders.where((o) => o.status != 'cancelled').toList();
    final totalRevenue = validOrders.fold<double>(0.0, (s, o) => s + o.total);
    final completedCount = orders.where((o) => o.status == 'completed').length;
    final pendingCount = orders.where((o) => o.status == 'pending').length;
    final dateDisplay = DateFormat('dd MMMM yyyy').format(reportDate);
    final dateShort = DateFormat('yyyy-MM-dd').format(reportDate);

    final xml = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<?mso-application progid="Excel.Sheet"?>')
      ..writeln(
        '<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet"'
        ' xmlns:o="urn:schemas-microsoft-com:office:office"'
        ' xmlns:x="urn:schemas-microsoft-com:office:excel"'
        ' xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">',
      )
      ..write(_excelStylesXml())
      ..writeln('<Worksheet ss:Name="Jualan Harian">')
      ..writeln('<Table ss:ExpandedColumnCount="6">')
      ..writeln('<Column ss:Width="135"/>')
      ..writeln('<Column ss:Width="125"/>')
      ..writeln('<Column ss:Width="185"/>')
      ..writeln('<Column ss:Width="115"/>')
      ..writeln('<Column ss:Width="95"/>')
      ..writeln('<Column ss:Width="95"/>');

    // Banner
    xml.writeln(
      '<Row ss:Height="30">'
      '<Cell ss:MergeAcross="5" ss:StyleID="TitleBanner">'
      '<Data ss:Type="String">${_xmlEsc("RINGKASAN JUALAN HARIAN (Z-READING) — $businessName")}</Data>'
      '</Cell></Row>',
    );
    xml.writeln(
      '<Row ss:Height="20">'
      '<Cell ss:MergeAcross="5" ss:StyleID="SubBanner">'
      '<Data ss:Type="String">${_xmlEsc("Tarikh: $dateDisplay  |  Jumlah Pesanan: ${orders.length}  |  Selesai: $completedCount  |  Menunggu: $pendingCount")}</Data>'
      '</Cell></Row>',
    );
    xml.writeln('<Row ss:Height="10"/>');

    // Summary block
    _excelSectionRow(xml, 'RINGKASAN JUALAN HARIAN', colSpan: 5);
    xml.writeln(
      '<Row ss:Height="22">'
      '<Cell ss:StyleID="CellBold"><Data ss:Type="String">Jumlah Jualan Hari Ini</Data></Cell>'
      '<Cell ss:StyleID="MoneyTotal"><Data ss:Type="Number">${totalRevenue.toStringAsFixed(2)}</Data></Cell>'
      '<Cell ss:StyleID="CellBold"><Data ss:Type="String">Pesanan Selesai</Data></Cell>'
      '<Cell ss:StyleID="Cell"><Data ss:Type="Number">$completedCount</Data></Cell>'
      '<Cell ss:StyleID="CellBold"><Data ss:Type="String">Menunggu</Data></Cell>'
      '<Cell ss:StyleID="Cell"><Data ss:Type="Number">$pendingCount</Data></Cell>'
      '</Row>',
    );
    xml.writeln('<Row ss:Height="10"/>');

    // Orders table
    _excelSectionRow(xml, 'SENARAI PESANAN HARI INI', colSpan: 5);
    _excelHeaderRow(xml, ['Rujukan Pesanan', 'Tarikh & Masa', 'Pelanggan', 'Jumlah (RM)', 'Status', 'Sumber']);

    for (int i = 0; i < orders.length; i++) {
      final o = orders[i];
      final style = i.isOdd ? 'CellAlt' : 'Cell';
      final mStyle = i.isOdd ? 'MoneyAlt' : 'Money';
      final cust = (o.customerName != null && o.customerName!.trim().isNotEmpty)
          ? o.customerName!.trim()
          : 'Pelanggan Walk-In';
      final dtStr = DateFormat('dd/MM/yyyy hh:mm a').format(o.createdAt);
      xml.writeln(
        '<Row ss:Height="21">'
        '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(o.refCode)}</Data></Cell>'
        '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(dtStr)}</Data></Cell>'
        '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(_guardFormula(cust))}</Data></Cell>'
        '<Cell ss:StyleID="$mStyle"><Data ss:Type="Number">${o.total.toStringAsFixed(2)}</Data></Cell>'
        '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(o.status)}</Data></Cell>'
        '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(o.source)}</Data></Cell>'
        '</Row>',
      );
    }

    // Total Row
    xml.writeln(
      '<Row ss:Height="24">'
      '<Cell ss:MergeAcross="2" ss:StyleID="TotalLabel"><Data ss:Type="String">JUMLAH JUALAN SAH</Data></Cell>'
      '<Cell ss:StyleID="MoneyTotal"><Data ss:Type="Number">${totalRevenue.toStringAsFixed(2)}</Data></Cell>'
      '<Cell ss:MergeAcross="1" ss:StyleID="TotalLabel"><Data ss:Type="String">${validOrders.length} Pesanan Sah</Data></Cell>'
      '</Row>',
    );

    xml.writeln('</Table></Worksheet></Workbook>');

    final bytes = Uint8List.fromList(utf8.encode(xml.toString()));
    return saveAndDownloadFile(
      bytes: bytes,
      fileName: 'Z_Reading_$dateShort.xls',
      mimeType: 'application/vnd.ms-excel',
    );
  }

  static Future<String?> exportDailySalesCsv({
    required DateTime reportDate,
    required List<OrderModel> orders,
  }) async {
    final buffer = StringBuffer();
    buffer.writeln('Rujukan_Pesanan,Tarikh,Pelanggan,Jumlah_RM,Status,Sumber');
    for (final o in orders) {
      buffer.writeln(
        '${_sanitizeCsv(o.refCode)},${_sanitizeCsv(o.createdAt.toIso8601String())},'
        '${_sanitizeCsv(o.customerName ?? "Pelanggan")},'
        '${o.total.toStringAsFixed(2)},${_sanitizeCsv(o.status)},${_sanitizeCsv(o.source)}',
      );
    }
    final safeDate = DateFormat('yyyy-MM-dd').format(reportDate);
    return saveAndDownloadCsv(
      csvContent: buffer.toString(),
      fileName: 'Z_Reading_$safeDate.csv',
    );
  }

  // ===========================================================================
  // PDF DRAWING PRIMITIVES
  // ===========================================================================

  static String _f(double v) => v.toStringAsFixed(2);

  static String _truncate(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    return '${text.substring(0, maxLen - 2)}..';
  }

  static String _escapePdf(String? text) {
    if (text == null || text.isEmpty) return '';
    final clean = text
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'");
    final buf = StringBuffer();
    for (int i = 0; i < clean.length; i++) {
      final code = clean.codeUnitAt(i);
      if (code <= 255) {
        final ch = clean[i];
        if (ch == '\\') {
          buf.write(r'\\');
        } else if (ch == '(') {
          buf.write(r'\(');
        } else if (ch == ')') {
          buf.write(r'\)');
        } else {
          buf.write(ch);
        }
      } else {
        buf.write('?');
      }
    }
    return buf.toString();
  }

  static double _estimateTextWidth(String text, double fontSize, {bool bold = false}) {
    double units = 0;
    for (int i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == 'i' || c == 'l' || c == 'I' || c == '|' || c == '.' || c == ',' || c == ':' || c == '!') {
        units += 0.28;
      } else if (c == ' ' || c == '-' || c == '/' || c == '(' || c == ')') {
        units += 0.32;
      } else if (c == 'm' || c == 'w' || c == 'M' || c == 'W' || c == '@') {
        units += 0.82;
      } else if (c.codeUnitAt(0) >= 65 && c.codeUnitAt(0) <= 90) {
        units += 0.68;
      } else if (c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57) {
        units += 0.56;
      } else {
        units += 0.53;
      }
    }
    return units * fontSize * (bold ? 1.05 : 1.0);
  }

  static void _drawText(
    List<String> cmds,
    String text, {
    required double x,
    required double y,
    double size = 9.5,
    bool bold = false,
    String rgb = _cInk,
  }) {
    final font = bold ? '/F2' : '/F1';
    cmds.add('BT $font ${_f(size)} Tf $rgb rg 1 0 0 1 ${_f(x)} ${_f(y)} Tm (${_escapePdf(text)}) Tj ET');
  }

  static void _drawTextRight(
    List<String> cmds,
    String text, {
    required double rightX,
    required double y,
    double size = 9.5,
    bool bold = false,
    String rgb = _cInk,
  }) {
    final w = _estimateTextWidth(text, size, bold: bold);
    _drawText(cmds, text, x: rightX - w, y: y, size: size, bold: bold, rgb: rgb);
  }

  static void _drawTextCenter(
    List<String> cmds,
    String text, {
    required double centerX,
    required double y,
    double size = 9.5,
    bool bold = false,
    String rgb = _cInk,
  }) {
    final w = _estimateTextWidth(text, size, bold: bold);
    _drawText(cmds, text, x: centerX - (w / 2), y: y, size: size, bold: bold, rgb: rgb);
  }

  static void _drawRoundedBox(
    List<String> cmds, {
    required double x,
    required double y,
    required double w,
    required double h,
    double r = 8,
    String? fillRgb,
    String? strokeRgb,
    double strokeWidth = 0.7,
  }) {
    final radius = r.clamp(0.0, (w < h ? w : h) / 2.0);
    const k = 0.5522847498;
    final c = radius * k;
    final x1 = x + w;
    final y1 = y + h;
    final path = [
      '${_f(x + radius)} ${_f(y)} m',
      '${_f(x1 - radius)} ${_f(y)} l',
      '${_f(x1 - radius + c)} ${_f(y)} ${_f(x1)} ${_f(y + radius - c)} ${_f(x1)} ${_f(y + radius)} c',
      '${_f(x1)} ${_f(y1 - radius)} l',
      '${_f(x1)} ${_f(y1 - radius + c)} ${_f(x1 - radius + c)} ${_f(y1)} ${_f(x1 - radius)} ${_f(y1)} c',
      '${_f(x + radius)} ${_f(y1)} l',
      '${_f(x + radius - c)} ${_f(y1)} ${_f(x)} ${_f(y1 - radius + c)} ${_f(x)} ${_f(y1 - radius)} c',
      '${_f(x)} ${_f(y + radius)} l',
      '${_f(x)} ${_f(y + radius - c)} ${_f(x + radius - c)} ${_f(y)} ${_f(x + radius)} ${_f(y)} c',
      'h',
    ].join(' ');
    if (fillRgb != null && strokeRgb != null) {
      cmds.add('q $fillRgb rg $strokeRgb RG ${_f(strokeWidth)} w $path B Q');
    } else if (fillRgb != null) {
      cmds.add('q $fillRgb rg $path f Q');
    } else if (strokeRgb != null) {
      cmds.add('q $strokeRgb RG ${_f(strokeWidth)} w $path S Q');
    }
  }

  static void _drawMetaCell(
    List<String> cmds, {
    required double x,
    required double yTop,
    required String label,
    required String value,
  }) {
    _drawText(cmds, label, x: x, y: yTop - 16, size: 7.2, bold: true, rgb: _cMuted);
    _drawText(cmds, value, x: x, y: yTop - 32, size: 9.4, bold: true, rgb: _cInk);
  }

  static void _drawKpiCard(
    List<String> cmds, {
    required double x,
    required double y,
    required double w,
    required double h,
    required String label,
    required String value,
    required String fillRgb,
    required String accentRgb,
    double valueSize = 13.0,
  }) {
    _drawRoundedBox(
      cmds,
      x: x,
      y: y,
      w: w,
      h: h,
      r: 8,
      fillRgb: fillRgb,
      strokeRgb: _cBorder,
      strokeWidth: 0.7,
    );
    _drawText(cmds, label, x: x + 12, y: y + h - 20, size: 7.2, bold: true, rgb: _cSlate);
    _drawText(cmds, value, x: x + 12, y: y + 16, size: valueSize, bold: true, rgb: accentRgb);
  }

  static double _drawSectionHeader(
    List<String> cmds, {
    required String title,
    required double yTop,
  }) {
    cmds.add('$_cEmerald rg ${_f(_margin)} ${_f(yTop - 11)} 3.5 12 re f');
    _drawText(cmds, title, x: _margin + 10, y: yTop - 9, size: 9.5, bold: true, rgb: _cInk);
    return yTop - 20;
  }

  static double _drawKeyValueTable(
    List<String> cmds, {
    required List<(String, String, bool, String?)> rows,
    required double yTop,
    bool highlightLastRow = false,
  }) {
    const double rowH = 23;
    final double tableH = rows.length * rowH;
    final double tableBottom = yTop - tableH;

    _drawRoundedBox(
      cmds,
      x: _margin,
      y: tableBottom,
      w: _contentW,
      h: tableH,
      r: 8,
      fillRgb: _cWhite,
      strokeRgb: _cBorder,
      strokeWidth: 0.75,
    );

    double curTop = yTop;
    for (int i = 0; i < rows.length; i++) {
      final (label, value, isBold, accent) = rows[i];
      final rowBottom = curTop - rowH;
      final isLastHighlight = highlightLastRow && i == rows.length - 1;

      if (isLastHighlight) {
        _drawRoundedBox(
          cmds,
          x: _margin + 0.5,
          y: rowBottom + 0.5,
          w: _contentW - 1,
          h: rowH - 0.5,
          r: 7,
          fillRgb: _cEmeraldTint,
        );
      } else if (i.isOdd) {
        cmds.add('$_cZebra rg ${_f(_margin + 0.5)} ${_f(rowBottom)} ${_f(_contentW - 1)} ${_f(rowH)} re f');
      }

      if (i < rows.length - 1) {
        cmds.add('$_cBorder RG 0.45 w ${_f(_margin)} ${_f(rowBottom)} m ${_f(_rightX)} ${_f(rowBottom)} l S');
      }

      final textY = rowBottom + 7.5;
      _drawText(
        cmds,
        label,
        x: _margin + 12,
        y: textY,
        size: isLastHighlight ? 9.5 : 8.9,
        bold: isBold || isLastHighlight,
        rgb: isLastHighlight ? _cEmeraldDark : (isBold ? _cInk : _cSlate),
      );
      _drawTextRight(
        cmds,
        value,
        rightX: _rightX - 12,
        y: textY,
        size: isLastHighlight ? 10.5 : 9.1,
        bold: isBold || isLastHighlight,
        rgb: accent ?? _cInk,
      );
      curTop -= rowH;
    }

    return tableBottom;
  }

  static void _drawFooter(List<String> cmds, {required String subtitle}) {
    cmds.add('$_cBorder RG 0.75 w ${_f(_margin)} 66 m ${_f(_rightX)} 66 l S');
    _drawTextCenter(
      cmds,
      subtitle,
      centerX: _pageW / 2,
      y: 49,
      size: 8.2,
      bold: true,
      rgb: _cInk,
    );
    _drawTextCenter(
      cmds,
      'Ngam Business POS  |  ${AppEnvUrls.businessHost}',
      centerX: _pageW / 2,
      y: 36,
      size: 7.4,
      rgb: _cMuted,
    );
  }

  static Uint8List _compilePdf(
    List<String> commands, {
    ({Uint8List bytes, int width, int height})? logo,
  }) {
    final contentStream = utf8.encode(commands.join('\n'));
    final hasLogo = logo != null && logo.bytes.isNotEmpty;
    final resources = hasLogo
        ? '<< /Font << /F1 4 0 R /F2 5 0 R >> /XObject << /Im1 7 0 R >> >>'
        : '<< /Font << /F1 4 0 R /F2 5 0 R >> >>';

    final objs = <List<int>>[
      utf8.encode('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'),
      utf8.encode('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'),
      utf8.encode(
        '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources $resources /Contents 6 0 R >>\nendobj\n',
      ),
      utf8.encode('4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\nendobj\n'),
      utf8.encode('5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>\nendobj\n'),
      [
        ...utf8.encode('6 0 obj\n<< /Length ${contentStream.length} >>\nstream\n'),
        ...contentStream,
        ...utf8.encode('\nendstream\nendobj\n'),
      ],
    ];

    if (hasLogo) {
      objs.add([
        ...utf8.encode(
          '7 0 obj\n<< /Type /XObject /Subtype /Image /Width ${logo.width} /Height ${logo.height} '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${logo.bytes.length} >>\nstream\n',
        ),
        ...logo.bytes,
        ...utf8.encode('\nendstream\nendobj\n'),
      ]);
    }

    final header = utf8.encode('%PDF-1.4\n%\xe2\xe3\xcf\xd3\n');
    final out = <int>[...header];
    final offsets = <int>[0];
    int offset = header.length;

    for (final obj in objs) {
      offsets.add(offset);
      out.addAll(obj);
      offset += obj.length;
    }

    final xrefOffset = offset;
    final xref = StringBuffer()..write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
    for (int i = 1; i < offsets.length; i++) {
      xref.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    xref.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');
    out.addAll(utf8.encode(xref.toString()));

    return Uint8List.fromList(out);
  }

  // ===========================================================================
  // EXCEL SPREADSHEETML HELPERS
  // ===========================================================================

  static String _excelStylesXml() => '''
<Styles>
  <Style ss:ID="Default" ss:Name="Normal">
    <Alignment ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/>
  </Style>
  <Style ss:ID="TitleBanner">
    <Alignment ss:Horizontal="Left" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="13" ss:Bold="1" ss:Color="#FFFFFF"/>
    <Interior ss:Color="#111827" ss:Pattern="Solid"/>
  </Style>
  <Style ss:ID="SubBanner">
    <Alignment ss:Horizontal="Left" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="9.5" ss:Color="#10B981" ss:Bold="1"/>
    <Interior ss:Color="#1F2937" ss:Pattern="Solid"/>
  </Style>
  <Style ss:ID="SectionHeader">
    <Alignment ss:Horizontal="Left" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#065F46"/>
    <Interior ss:Color="#ECFDF5" ss:Pattern="Solid"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#10B981"/>
    </Borders>
  </Style>
  <Style ss:ID="TableHeader">
    <Alignment ss:Horizontal="Left" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#FFFFFF"/>
    <Interior ss:Color="#334155" ss:Pattern="Solid"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#1E293B"/>
    </Borders>
  </Style>
  <Style ss:ID="Cell">
    <Alignment ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/>
    </Borders>
  </Style>
  <Style ss:ID="CellAlt">
    <Alignment ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/>
    <Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/>
    </Borders>
  </Style>
  <Style ss:ID="CellBold">
    <Alignment ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#0F172A"/>
    <Interior ss:Color="#F1F5F9" ss:Pattern="Solid"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#CBD5E1"/>
    </Borders>
  </Style>
  <Style ss:ID="Money">
    <Alignment ss:Horizontal="Right" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/>
    <NumberFormat ss:Format="&quot;RM &quot;#,##0.00"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/>
    </Borders>
  </Style>
  <Style ss:ID="MoneyAlt">
    <Alignment ss:Horizontal="Right" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/>
    <Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/>
    <NumberFormat ss:Format="&quot;RM &quot;#,##0.00"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/>
    </Borders>
  </Style>
  <Style ss:ID="MoneyBold">
    <Alignment ss:Horizontal="Right" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#0F172A"/>
    <Interior ss:Color="#F1F5F9" ss:Pattern="Solid"/>
    <NumberFormat ss:Format="&quot;RM &quot;#,##0.00"/>
    <Borders>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#CBD5E1"/>
    </Borders>
  </Style>
  <Style ss:ID="TotalLabel">
    <Alignment ss:Horizontal="Left" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10.5" ss:Bold="1" ss:Color="#065F46"/>
    <Interior ss:Color="#D1FAE5" ss:Pattern="Solid"/>
    <Borders>
      <Border ss:Position="Top" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#10B981"/>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#059669"/>
    </Borders>
  </Style>
  <Style ss:ID="MoneyTotal">
    <Alignment ss:Horizontal="Right" ss:Vertical="Center"/>
    <Font ss:FontName="Calibri" ss:Size="10.5" ss:Bold="1" ss:Color="#065F46"/>
    <Interior ss:Color="#D1FAE5" ss:Pattern="Solid"/>
    <NumberFormat ss:Format="&quot;RM &quot;#,##0.00"/>
    <Borders>
      <Border ss:Position="Top" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#10B981"/>
      <Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#059669"/>
    </Borders>
  </Style>
</Styles>
''';

  static void _excelSectionRow(StringBuffer xml, String title, {required int colSpan}) {
    xml.writeln(
      '<Row ss:Height="22">'
      '<Cell ss:MergeAcross="$colSpan" ss:StyleID="SectionHeader">'
      '<Data ss:Type="String">${_xmlEsc(title)}</Data>'
      '</Cell></Row>',
    );
  }

  static void _excelHeaderRow(StringBuffer xml, List<String> cols) {
    xml.write('<Row ss:Height="22">');
    for (final col in cols) {
      xml.write('<Cell ss:StyleID="TableHeader"><Data ss:Type="String">${_xmlEsc(col)}</Data></Cell>');
    }
    xml.writeln('</Row>');
  }

  static void _excelTextRow(StringBuffer xml, List<String> cols, {required bool alt}) {
    final style = alt ? 'CellAlt' : 'Cell';
    xml.write('<Row ss:Height="20">');
    for (int i = 0; i < cols.length; i++) {
      final s = i.isEven ? 'CellBold' : style;
      xml.write('<Cell ss:StyleID="$s"><Data ss:Type="String">${_xmlEsc(_guardFormula(cols[i]))}</Data></Cell>');
    }
    xml.writeln('</Row>');
  }

  static void _excelMoneyRow(
    StringBuffer xml,
    String cat,
    String desc,
    double amount,
    String note, {
    required bool alt,
    bool bold = false,
  }) {
    final cellStyle = bold ? 'CellBold' : (alt ? 'CellAlt' : 'Cell');
    final moneyStyle = bold ? 'MoneyBold' : (alt ? 'MoneyAlt' : 'Money');
    xml.writeln(
      '<Row ss:Height="21">'
      '<Cell ss:StyleID="$cellStyle"><Data ss:Type="String">${_xmlEsc(cat)}</Data></Cell>'
      '<Cell ss:StyleID="$cellStyle"><Data ss:Type="String">${_xmlEsc(desc)}</Data></Cell>'
      '<Cell ss:StyleID="$moneyStyle"><Data ss:Type="Number">${amount.toStringAsFixed(2)}</Data></Cell>'
      '<Cell ss:StyleID="$cellStyle"><Data ss:Type="String">${_xmlEsc(note)}</Data></Cell>'
      '</Row>',
    );
  }

  static void _excelTotalRow(StringBuffer xml, String label, double amount, String status) {
    xml.writeln(
      '<Row ss:Height="25">'
      '<Cell ss:MergeAcross="1" ss:StyleID="TotalLabel"><Data ss:Type="String">${_xmlEsc(label)}</Data></Cell>'
      '<Cell ss:StyleID="MoneyTotal"><Data ss:Type="Number">${amount.toStringAsFixed(2)}</Data></Cell>'
      '<Cell ss:StyleID="TotalLabel"><Data ss:Type="String">${_xmlEsc(status)}</Data></Cell>'
      '</Row>',
    );
  }

  static String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _guardFormula(String s) {
    if (s.startsWith('=') || s.startsWith('+') || s.startsWith('-') || s.startsWith('@')) {
      return "'$s";
    }
    return s;
  }

  static String _sanitizeCsv(dynamic value) {
    if (value == null) return '';
    var s = value.toString();
    if (s.startsWith('=') || s.startsWith('+') || s.startsWith('-') || s.startsWith('@') || s.startsWith('\t') || s.startsWith('\r')) {
      s = "'$s";
    }
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      s = '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  static String _sanitizeFileName(String raw) {
    return raw.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
  }
}
