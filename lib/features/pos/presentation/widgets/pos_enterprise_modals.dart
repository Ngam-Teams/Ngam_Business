import 'dart:async';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/utils/business_industry_helper.dart';
import '../../../../core/utils/file_saver/file_saver.dart';
import '../../../../core/utils/ngam_ref.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/pos_service.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../../../core/services/receipt_pdf_service.dart';
import '../../../settings/data/business_service.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';

List<Map<String, dynamic>> _parseEnterprisePosReceiptItems(
  List<String> rawLines,
  double fallbackTotal,
) {
  final parsed = <Map<String, dynamic>>[];
  for (final raw in rawLines) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;

    String left = trimmed;
    double? lineTotal;
    if (trimmed.contains('|')) {
      final idx = trimmed.lastIndexOf('|');
      left = trimmed.substring(0, idx).trim();
      final right = trimmed.substring(idx + 1).replaceAll(',', '');
      final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(right);
      if (match != null) {
        lineTotal = double.tryParse(match.group(0)!);
      }
    } else if (trimmed.contains('•')) {
      final idx = trimmed.lastIndexOf('•');
      final rightRaw = trimmed.substring(idx + 1).trim();
      if (RegExp(r'\d').hasMatch(rightRaw)) {
        left = trimmed.substring(0, idx).trim();
        final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(rightRaw.replaceAll(',', ''));
        if (match != null) {
          lineTotal = double.tryParse(match.group(0)!);
        }
      }
    }

    int qty = 1;
    String name = left;
    final qtyMatch = RegExp(r'^(\d+)\s*[xX×]\s+(.+)$').firstMatch(left);
    if (qtyMatch != null) {
      qty = int.tryParse(qtyMatch.group(1) ?? '1') ?? 1;
      if (qty < 1) qty = 1;
      name = (qtyMatch.group(2) ?? left).trim();
    }

    final total = lineTotal ?? 0.0;
    final unitPrice = qty > 0 ? total / qty : total;
    parsed.add({
      'name': name.isNotEmpty ? name : trimmed,
      'qty': qty,
      'unit_price': unitPrice,
      'price': total,
    });
  }

  if (parsed.isEmpty) {
    parsed.add({
      'name': 'Jualan POS',
      'qty': 1,
      'unit_price': fallbackTotal,
      'price': fallbackTotal,
    });
  }
  return parsed;
}

// =============================================================================
// 1. ITEM MODIFIERS, VARIANTS & KITCHEN NOTE MODAL
// =============================================================================

class ItemModifierResult {
  final String? selectedVariant;
  final double variantPriceDelta;
  final int packQty;
  final List<Map<String, dynamic>> selectedModifiers;
  final String? itemNote;
  final int quantity;

  ItemModifierResult({
    this.selectedVariant,
    this.variantPriceDelta = 0.0,
    this.packQty = 1,
    required this.selectedModifiers,
    this.itemNote,
    this.quantity = 1,
  });
}

class PosItemModifierModal extends StatefulWidget {
  final ProductModel product;
  final CartItem? existingItem;

  const PosItemModifierModal({
    super.key,
    required this.product,
    this.existingItem,
  });

  static Future<ItemModifierResult?> show({
    required BuildContext context,
    required ProductModel product,
    CartItem? existingItem,
  }) {
    return showDialog<ItemModifierResult>(
      context: context,
      builder: (ctx) => PosItemModifierModal(
        product: product,
        existingItem: existingItem,
      ),
    );
  }

  @override
  State<PosItemModifierModal> createState() => _PosItemModifierModalState();
}

class _PosItemModifierModalState extends State<PosItemModifierModal> {
  String? _selectedVariant;
  double _variantPriceDelta = 0.0;
  int _packQty = 1;
  final List<Map<String, dynamic>> _selectedModifiers = [];
  late final TextEditingController _noteCtrl;
  final TextEditingController _customModNameCtrl = TextEditingController();
  final TextEditingController _customModPriceCtrl = TextEditingController();
  int _quantity = 1;

  List<Map<String, dynamic>> get _availableVariants {
    if (widget.product.variants.isNotEmpty) {
      return widget.product.variants;
    }
    if (widget.product.isService) {
      return [
        {'name': 'Standard', 'price_delta': 0.0},
        {'name': 'Premium / VIP', 'price_delta': 15.0},
        {'name': 'Express', 'price_delta': 10.0},
      ];
    }
    if (!BusinessIndustryHelper.isFnbFromProfile()) {
      return const [];
    }
    return [
      {'name': 'Biasa (Regular)', 'price_delta': 0.0},
      {'name': 'Besar (Large)', 'price_delta': 2.00},
      {'name': 'Panas (Hot)', 'price_delta': 0.0},
      {'name': 'Sejuk / Ais (Iced)', 'price_delta': 0.50},
      {'name': 'Set Kombo', 'price_delta': 4.50},
    ];
  }

  List<Map<String, dynamic>> get _availableModifiers {
    final base = <Map<String, dynamic>>[
      ...widget.product.modifiers,
    ];
    final bool isFnb = BusinessIndustryHelper.isFnbFromProfile();
    final List<Map<String, dynamic>> presets = widget.product.isService
        ? [
            {'name': 'Servis Keutamaan', 'price': 5.00},
            {'name': 'Produk Rawatan Tambahan', 'price': 10.00},
          ]
        : (isFnb
            ? [
                {'name': 'Kurang Manis', 'price': 0.0},
                {'name': 'Kurang Ais', 'price': 0.0},
                {'name': 'Tak Nak Sayur / Bawang', 'price': 0.0},
                {'name': 'Kuah / Sambal Asing', 'price': 0.0},
                {'name': 'Tambah Telur Mata', 'price': 1.50},
                {'name': 'Tambah Cheese', 'price': 2.00},
                {'name': 'Tambah Nasi / Mee', 'price': 2.00},
                {'name': 'Bungkus Kotak', 'price': 1.00},
              ]
            : const []);

    for (final p in presets) {
      if (!base.any((b) => b['name']?.toString().toLowerCase() == p['name'].toString().toLowerCase())) {
        base.add(p);
      }
    }
    return base;
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existingItem;
    _selectedVariant = existing?.selectedVariant;
    _variantPriceDelta = existing?.variantPriceDelta ?? 0.0;
    if (existing != null) {
      _selectedModifiers.addAll(
        existing.selectedModifiers.map((m) => Map<String, dynamic>.from(m)),
      );
      _quantity = existing.quantity;
    }
    _noteCtrl = TextEditingController(text: existing?.itemNote ?? '');
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _customModNameCtrl.dispose();
    _customModPriceCtrl.dispose();
    super.dispose();
  }

  double get _modifiersTotal => _selectedModifiers.fold(
        0.0,
        (s, m) => s + ((m['price'] as num?)?.toDouble() ?? 0.0),
      );

  double get _unitPrice =>
      widget.product.price + _variantPriceDelta + _modifiersTotal;

  double get _lineTotal => _unitPrice * _quantity;

  bool _isModifierSelected(String name) {
    return _selectedModifiers.any((m) => m['name']?.toString() == name);
  }

  void _toggleModifier(Map<String, dynamic> mod) {
    final name = mod['name']?.toString() ?? '';
    setState(() {
      if (_isModifierSelected(name)) {
        _selectedModifiers.removeWhere((m) => m['name']?.toString() == name);
      } else {
        _selectedModifiers.add({
          'name': name,
          'price': (mod['price'] as num?)?.toDouble() ?? 0.0,
        });
      }
    });
  }

  void _addCustomModifier() {
    final name = _customModNameCtrl.text.trim();
    if (name.isEmpty) return;
    final price = double.tryParse(_customModPriceCtrl.text.trim()) ?? 0.0;
    setState(() {
      _selectedModifiers.add({'name': name, 'price': price});
      _customModNameCtrl.clear();
      _customModPriceCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Container(
        width: 480,
        constraints: const BoxConstraints(maxHeight: 680),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.12),
              blurRadius: isDark ? 30 : 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const HugeIcon(icon: HugeIcons.strokeRoundedFilterHorizontal, color: Color(0xFF42A5F5), size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.product.name,
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${widget.product.formattedPriceRange} • Pilih Varian & Tambahan',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 20,
                  ),
                ),
              ],
            ),
            Divider(color: NgamSurfaceTokens.divider(isDark), height: 20),

            // Scrollable Options
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Variants / Size
                    Text(
                      '1. PILIH VARIAN / SAIZ',
                      style: TextStyle(
                        color: blueAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _availableVariants.map((v) {
                        final vName = v['name']?.toString() ?? 'Standard';
                        final exactPrice = widget.product.variantEffectivePrice(v);
                        final vDelta = (v['price_delta'] as num?)?.toDouble() ??
                            (exactPrice - widget.product.price);
                        final vPackQty = ((v['pack_qty'] as num?)?.toInt() ??
                                int.tryParse(v['pack_qty']?.toString() ?? '') ??
                                1)
                            .clamp(1, 9999);
                        final isSel = _selectedVariant == vName;
                        final outOfSharedStock = widget.product.isProduct &&
                            widget.product.trackInventory &&
                            vPackQty > 1 &&
                            widget.product.stock < vPackQty;

                        return ChoiceChip(
                          label: Text(
                            exactPrice > 0
                                ? '$vName • RM ${exactPrice.toStringAsFixed(2)}${vPackQty > 1 ? ' (×$vPackQty)' : ''}'
                                : vName,
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFF42A5F5),
                          backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                          side: BorderSide(
                            color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                          ),
                          labelStyle: TextStyle(
                            color: outOfSharedStock
                                ? NgamSurfaceTokens.textMuted(isDark)
                                : (isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark)),
                            fontSize: 12,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                          ),
                          onSelected: outOfSharedStock
                              ? null
                              : (sel) {
                                  setState(() {
                                    if (sel) {
                                      _selectedVariant = vName;
                                      _variantPriceDelta = vDelta;
                                      _packQty = vPackQty;
                                    } else {
                                      _selectedVariant = null;
                                      _variantPriceDelta = 0.0;
                                      _packQty = 1;
                                    }
                                  });
                                },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    // 2. Add-ons / Modifiers
                    Text(
                      '2. PILIHAN TAMBAHAN (ADD-ONS / MODIFIERS)',
                      style: TextStyle(
                        color: greenAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _availableModifiers.map((m) {
                        final mName = m['name']?.toString() ?? '';
                        final mPrice = (m['price'] as num?)?.toDouble() ?? 0.0;
                        final isSel = _isModifierSelected(mName);

                        return FilterChip(
                          label: Text(
                            mPrice > 0
                                ? '$mName (+RM ${mPrice.toStringAsFixed(2)})'
                                : mName,
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFF00C853).withValues(alpha: isDark ? 0.25 : 0.14),
                          checkmarkColor: greenAccent,
                          backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                          side: BorderSide(
                            color: isSel
                                ? greenAccent
                                : NgamSurfaceTokens.border(isDark),
                          ),
                          labelStyle: TextStyle(
                            color: isSel ? greenAccent : NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 11.5,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                          ),
                          onSelected: (_) => _toggleModifier(m),
                        );
                      }).toList(),
                    ),

                    // Show any custom modifiers added that aren't in presets
                    if (_selectedModifiers.any((m) => !_availableModifiers.any((a) => a['name'] == m['name']))) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _selectedModifiers
                            .where((m) => !_availableModifiers.any((a) => a['name'] == m['name']))
                            .map((m) {
                          final mName = m['name']?.toString() ?? '';
                          final mPrice = (m['price'] as num?)?.toDouble() ?? 0.0;
                          return Chip(
                            backgroundColor: const Color(0xFF00C853).withValues(alpha: isDark ? 0.2 : 0.14),
                            label: Text(
                              '$mName (+RM ${mPrice.toStringAsFixed(2)})',
                              style: TextStyle(color: greenAccent, fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                            deleteIcon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 14, color: greenAccent),
                            onDeleted: () => _toggleModifier(m),
                          );
                        }).toList(),
                      ),
                    ],

                    const SizedBox(height: 12),
                    // Custom Add-on Row
                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: TextField(
                            controller: _customModNameCtrl,
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12),
                            decoration: InputDecoration(
                              hintText: 'Tambah pilihan lain (cth: Sos Lebih)',
                              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                              isDense: true,
                              filled: true,
                              fillColor: NgamSurfaceTokens.subCardBg(isDark),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _customModPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 12),
                            decoration: InputDecoration(
                              prefixText: '+RM ',
                              prefixStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                              hintText: '0.00',
                              hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                              isDense: true,
                              filled: true,
                              fillColor: NgamSurfaceTokens.subCardBg(isDark),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: _addCustomModifier,
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF00C853).withValues(alpha: isDark ? 0.2 : 0.14),
                          ),
                          icon: HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: greenAccent, size: 18),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // 3. Special Item / Order Note
                    Text(
                      '3. NOTA KHAS ITEM / PESANAN',
                      style: TextStyle(
                        color: amberAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteCtrl,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: BusinessIndustryHelper.isFnbFromProfile()
                            ? 'Cth: Meja luar, jangan letak kacang, potong 2...'
                            : 'Cth: Gaya potongan, saiz, pembungkusan khas...',
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subCardBg(isDark),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Divider(color: NgamSurfaceTokens.divider(isDark), height: 22),

            // Footer: Quantity Stepper + Confirm Button
            Row(
              children: [
                if (widget.existingItem == null) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subCardBg(isDark),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _quantity > 1 ? () => setState(() => _quantity--) : null,
                          icon: HugeIcon(
                            icon: HugeIcons.strokeRoundedRemove01,
                            color: _quantity > 1
                                ? NgamSurfaceTokens.textPrimary(isDark)
                                : NgamSurfaceTokens.textMuted(isDark),
                            size: 16,
                          ),
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          padding: EdgeInsets.zero,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            '$_quantity',
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _quantity++),
                          icon: HugeIcon(
                            icon: HugeIcons.strokeRoundedAdd01,
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            size: 16,
                          ),
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(
                          context,
                          ItemModifierResult(
                            selectedVariant: _selectedVariant,
                            variantPriceDelta: _variantPriceDelta,
                            packQty: _packQty,
                            selectedModifiers: _selectedModifiers,
                            itemNote: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
                            quantity: _quantity,
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00C853),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        '${widget.existingItem != null ? "Kemas Kini" : "Tambah ke Troli"} • RM ${_lineTotal.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 2. HELD ORDERS / OPEN TABS MODAL (SIMPAN & SAMBUNG PESANAN MEJA)
// =============================================================================

class PosHeldOrdersModal extends StatelessWidget {
  final List<HeldOrderModel> heldOrders;
  final void Function(HeldOrderModel order) onResume;
  final void Function(HeldOrderModel order) onDelete;

  const PosHeldOrdersModal({
    super.key,
    required this.heldOrders,
    required this.onResume,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 520,
        constraints: const BoxConstraints(maxHeight: 640),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: HugeIcon(icon: HugeIcons.strokeRoundedPauseCircle, color: amberAccent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Senarai Pesanan Ditahan / Open Tabs (${heldOrders.length})',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Simpan bil meja yang sedang makan atau pelanggan yang belum selesai bayar',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                  ),
                ),
              ],
            ),
            Divider(color: NgamSurfaceTokens.divider(isDark), height: 22),

            if (heldOrders.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Column(
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedInvoice01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Tiada Pesanan Ditahan',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textSecondary(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tekan butang "Tahan Bil" pada troli untuk menyimpan pesanan meja.',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: heldOrders.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final h = heldOrders[i];
                    final diffMins = DateTime.now().difference(h.heldAt).inMinutes;
                    final timeStr = diffMins < 1
                        ? 'Baru sahaja'
                        : (diffMins < 60 ? '$diffMins minit lepas' : DateFormat('hh:mm a').format(h.heldAt));

                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: amberAccent.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: isDark ? 0.2 : 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Builder(
                                  builder: (context) {
                                    final v = BusinessIndustryHelper.fromProfile();
                                    String label;
                                    if (h.orderType == 'dine_in') {
                                      switch (v) {
                                        case BusinessVertical.fnb:
                                          label = 'pos.table_chip'.tr(args: [h.tableNumber]);
                                          break;
                                        case BusinessVertical.beauty:
                                          label = 'pos.chair_chip'.tr(args: [h.tableNumber]);
                                          break;
                                        case BusinessVertical.retail:
                                          label = 'pos.counter_chip'.tr(args: [h.tableNumber]);
                                          break;
                                        case BusinessVertical.services:
                                          label = 'pos.station_chip'.tr(args: [h.tableNumber]);
                                          break;
                                      }
                                    } else if (h.orderType == 'takeaway') {
                                      label = v == BusinessVertical.fnb
                                          ? 'pos.type_takeaway'.tr()
                                          : 'pos.type_pickup'.tr();
                                    } else if (h.orderType == 'delivery') {
                                      label = 'pos.type_delivery'.tr();
                                    } else {
                                      label = h.orderType;
                                    }
                                    return Text(
                                      label,
                                      style: TextStyle(
                                        color: amberAccent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11.5,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                h.ticketNumber,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              if (h.customerName != null && h.customerName!.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '• ${h.customerName}',
                                    style: TextStyle(
                                      color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ] else
                                const Spacer(),
                              Text(
                                timeStr,
                                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            h.items.map((item) => '${item.quantity}x ${item.formattedOrderItemName}').join(', '),
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${h.itemCount} item • ${fmt.format(h.subtotal)}',
                                style: TextStyle(
                                  color: greenAccent,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => onDelete(h),
                                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Colors.redAccent, size: 16),
                                    label: const Text('Padam', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      Navigator.pop(context);
                                      onResume(h);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF42A5F5),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedPlay, size: 16),
                                    label: const Text('Sambung / Bayar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 3. MANUAL DISCOUNT MODAL (% OR RM WITH MANAGER PIN FOR >20%)
// =============================================================================

class ManualDiscountResult {
  final double discountAmount;
  final String label;

  ManualDiscountResult({required this.discountAmount, required this.label});
}

class PosManualDiscountModal extends StatefulWidget {
  final double subtotal;

  const PosManualDiscountModal({super.key, required this.subtotal});

  static Future<ManualDiscountResult?> show({
    required BuildContext context,
    required double subtotal,
  }) {
    return showDialog<ManualDiscountResult>(
      context: context,
      builder: (ctx) => PosManualDiscountModal(subtotal: subtotal),
    );
  }

  @override
  State<PosManualDiscountModal> createState() => _PosManualDiscountModalState();
}

class _PosManualDiscountModalState extends State<PosManualDiscountModal> {
  bool _isPercent = true;
  final TextEditingController _valCtrl = TextEditingController(text: '10');
  final TextEditingController _reasonCtrl = TextEditingController(text: 'Diskaun Pelanggan / Kedai');
  final TextEditingController _pinCtrl = TextEditingController();
  String? _errorText;

  double get _calculatedDiscount {
    final val = double.tryParse(_valCtrl.text.trim()) ?? 0.0;
    if (val <= 0) return 0.0;
    if (_isPercent) {
      return (widget.subtotal * (val.clamp(0.0, 100.0) / 100.0));
    }
    return val.clamp(0.0, widget.subtotal);
  }

  bool get _requiresManagerPin {
    if (widget.subtotal <= 0) return false;
    return (_calculatedDiscount / widget.subtotal) > 0.20;
  }

  @override
  void dispose() {
    _valCtrl.dispose();
    _reasonCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _apply() {
    final amt = _calculatedDiscount;
    if (amt <= 0) {
      setState(() => _errorText = 'Sila masukkan nilai diskaun yang sah.');
      return;
    }
    if (_requiresManagerPin && _pinCtrl.text.trim() != '1234') {
      setState(() => _errorText = 'PIN Pengurus tidak sah (PIN Lalai: 1234).');
      return;
    }
    final rawVal = _valCtrl.text.trim();
    final reason = _reasonCtrl.text.trim().isEmpty ? 'Diskaun Manual' : _reasonCtrl.text.trim();
    final label = _isPercent ? '$reason ($rawVal%)' : reason;

    Navigator.pop(context, ManualDiscountResult(discountAmount: amt, label: label));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);

    return AlertDialog(
      backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
      ),
      title: Row(
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedDiscount, color: greenAccent, size: 22),
          const SizedBox(width: 10),
          Text(
            'Diskaun Manual / Staf',
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Mode Switcher (% vs RM)
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Peratus (%)')),
                    selected: _isPercent,
                    selectedColor: const Color(0xFF42A5F5),
                    backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                    side: BorderSide(
                      color: _isPercent ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                    ),
                    labelStyle: TextStyle(
                      color: _isPercent ? Colors.white : NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => setState(() => _isPercent = true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Nilai Tetap (RM)')),
                    selected: !_isPercent,
                    selectedColor: const Color(0xFF42A5F5),
                    backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                    side: BorderSide(
                      color: !_isPercent ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                    ),
                    labelStyle: TextStyle(
                      color: !_isPercent ? Colors.white : NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => setState(() => _isPercent = false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Quick Presets
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: (_isPercent ? ['5', '10', '15', '20', '50'] : ['2', '5', '10', '15', '20']).map((preset) {
                return ActionChip(
                  backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                  side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                  label: Text(
                    _isPercent ? '$preset%' : 'RM $preset',
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: () => setState(() {
                    _valCtrl.text = preset;
                    _errorText = null;
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            TextField(
              controller: _valCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _errorText = null),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                labelText: _isPercent ? 'Peratus Diskaun (%)' : 'Jumlah Diskaun (RM)',
                labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                suffixText: 'Tolak: -RM ${_calculatedDiscount.toStringAsFixed(2)}',
                suffixStyle: TextStyle(color: greenAccent, fontWeight: FontWeight.bold),
                filled: true,
                fillColor: NgamSurfaceTokens.subCardBg(isDark),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                ),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _reasonCtrl,
              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Sebab / Label Diskaun',
                labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                filled: true,
                fillColor: NgamSurfaceTokens.subCardBg(isDark),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                ),
              ),
            ),

            if (_requiresManagerPin) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'PIN Pengurus Diperlukan (>20% Diskaun) [Lalai: 1234]',
                  labelStyle: TextStyle(color: amberAccent, fontSize: 11.5),
                  prefixIcon: HugeIcon(icon: HugeIcons.strokeRoundedLockPassword, color: amberAccent, size: 18),
                  filled: true,
                  fillColor: Colors.amber.withValues(alpha: isDark ? 0.08 : 0.10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: amberAccent.withValues(alpha: 0.4)),
                  ),
                ),
              ),
            ],

            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(_errorText!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
        ),
        ElevatedButton(
          onPressed: _apply,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00C853),
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('Guna Diskaun', style: TextStyle(fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }
}

// =============================================================================
// 4. RECENT ORDERS, REPRINT & VOID / REFUND MODAL (WITH MANAGER PIN)
// =============================================================================

class PosRecentOrdersVoidModal extends StatefulWidget {
  final PosService service;
  final void Function(Map<String, dynamic> orderData) onReprintOrder;

  const PosRecentOrdersVoidModal({
    super.key,
    required this.service,
    required this.onReprintOrder,
  });

  @override
  State<PosRecentOrdersVoidModal> createState() => _PosRecentOrdersVoidModalState();
}

class _PosRecentOrdersVoidModalState extends State<PosRecentOrdersVoidModal> {
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _loadOrders();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _loadOrders(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadOrders({bool silent = false}) async {
    if (!silent) {
      setState(() => _loading = true);
    }
    final list = await widget.service.fetchRecentOrders(limit: 25);
    if (!mounted) return;
    setState(() {
      _orders = list;
      _loading = false;
    });
  }

  Future<void> _promptVoidOrder(Map<String, dynamic> order) async {
    final pinCtrl = TextEditingController();
    final reasonCtrl = TextEditingController(text: 'Tersilap Kunci Pesanan');
    String? err;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.4)),
            ),
            title: Row(
              children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedAlert02, color: Colors.redAccent, size: 22),
                const SizedBox(width: 10),
                Text(
                  'Sahkan Batal / Refund (Void)',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pembatalan ini akan menukar status pesanan kepada DIBATALKAN dan memulangkan semula kuantiti stok ke inventori.',
                  style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    'Tersilap Kunci Pesanan',
                    'Pelanggan Tukar Fikiran',
                    'Item Habis / Rosak',
                    'Ujian Sistem POS',
                  ]
                      .map((r) => ActionChip(
                            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                            label: Text(
                              r,
                              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
                            ),
                            onPressed: () => setDialogState(() => reasonCtrl.text = r),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Sebab Pembatalan / Refund',
                    labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'PIN Pengurus (Lalai: 1234)',
                    labelStyle: TextStyle(color: amberAccent, fontSize: 12),
                    prefixIcon: HugeIcon(icon: HugeIcons.strokeRoundedLockPassword, color: amberAccent, size: 18),
                    filled: true,
                    fillColor: NgamSurfaceTokens.subCardBg(isDark),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                    ),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Kembali', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
              ),
              ElevatedButton(
                onPressed: () {
                  if (pinCtrl.text.trim() != '1234') {
                    setDialogState(() => err = 'PIN Pengurus salah! Gunakan 1234.');
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Sahkan Void & Pulang Stok', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await widget.service.voidOrder(
        orderId: order['id'].toString(),
        reason: reasonCtrl.text.trim(),
        existingNotes: order['notes'] as String?,
      );
      if (!mounted) return;
      showGlassToast(
        context,
        'Pesanan telah dibatalkan (Void) & stok telah dipulangkan ke inventori.',
        customColor: Colors.orange,
      );
      _loadOrders();
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Gagal membatalkan pesanan: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 650),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const HugeIcon(icon: HugeIcons.strokeRoundedClock01, color: Color(0xFF42A5F5), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sejarah Pesanan POS, Cetak Semula & Void/Refund',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Semak transaksi terkini, cetak semula resit, atau batalkan pesanan (PIN Pengurus)',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 20,
                  ),
                ),
              ],
            ),
            Divider(color: NgamSurfaceTokens.divider(isDark), height: 20),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)))
                  : _orders.isEmpty
                      ? Center(
                          child: Text(
                            'Tiada rekod pesanan ditemui.',
                            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _orders.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) {
                            final o = _orders[i];
                            final status = (o['status'] as String? ?? 'pending').toLowerCase();
                            final isVoided = status == 'cancelled' || status == 'voided';
                            final total = (o['total'] as num?)?.toDouble() ?? 0.0;
                            final createdAt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
                            final timeStr = createdAt != null
                                ? DateFormat('dd/MM hh:mm a').format(createdAt)
                                : '';
                            final rawItems = (o['order_items'] as List?) ?? [];

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isVoided
                                    ? Colors.redAccent.withValues(alpha: 0.06)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isVoided
                                      ? Colors.redAccent.withValues(alpha: 0.3)
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isVoided
                                              ? Colors.redAccent.withValues(alpha: 0.2)
                                              : const Color(0xFF00C853).withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isVoided ? 'DIBATALKAN (VOID)' : status.toUpperCase(),
                                          style: TextStyle(
                                            color: isVoided ? Colors.redAccent : greenAccent,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        NgamRef.pos(o['id']?.toString(), DateTime.tryParse((o['created_at'] ?? '').toString())),
                                        style: TextStyle(
                                          color: NgamSurfaceTokens.textSecondary(isDark),
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          o['customer_name']?.toString() ?? 'Pelanggan Kaunter',
                                          style: TextStyle(
                                            color: NgamSurfaceTokens.textPrimary(isDark),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Text(
                                        timeStr,
                                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                                      ),
                                    ],
                                  ),
                                  if (rawItems.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      rawItems.map((it) => '${it['quantity']}x ${it['product_name']}').join(', '),
                                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                  if (o['notes'] != null && o['notes'].toString().isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      o['notes'].toString(),
                                      style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 10.5),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        fmt.format(total),
                                        style: TextStyle(
                                          color: isVoided ? NgamSurfaceTokens.textMuted(isDark) : greenAccent,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14.5,
                                          fontFamily: 'monospace',
                                          decoration: isVoided ? TextDecoration.lineThrough : null,
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              Navigator.pop(context);
                                              widget.onReprintOrder(o);
                                            },
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: blueAccent,
                                              side: BorderSide(color: const Color(0xFF42A5F5).withValues(alpha: 0.45)),
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            ),
                                            icon: const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, size: 15),
                                            label: const Text('Cetak Resit', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                          ),
                                          if (!isVoided) ...[
                                            const SizedBox(width: 8),
                                            ElevatedButton.icon(
                                              onPressed: () => _promptVoidOrder(o),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.redAccent.withValues(alpha: isDark ? 0.2 : 0.14),
                                                foregroundColor: Colors.redAccent,
                                                elevation: 0,
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              ),
                                              icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancelCircle, size: 15),
                                              label: const Text('Void / Refund', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 5. DIRECT THERMAL RECEIPT PREVIEW & 1-CLICK PRINT ENGINE
// =============================================================================

class PosQuickThermalReceiptModal extends StatelessWidget {
  final Map<String, dynamic> receipt;

  const PosQuickThermalReceiptModal({super.key, required this.receipt});

  static Future<void> show(BuildContext context, Map<String, dynamic> receipt) {
    return showDialog(
      context: context,
      builder: (ctx) => PosQuickThermalReceiptModal(receipt: receipt),
    );
  }

  String _resolvePosRef() {
    final raw = (receipt['ref'] ?? '').toString().trim().replaceAll('#', '');
    if (NgamRef.isValid(raw)) return raw.toUpperCase();
    final rawId = (receipt['order_id'] ?? receipt['id'] ?? '').toString().trim();
    if (rawId.isNotEmpty) return NgamRef.pos(rawId);
    return NgamRef.pos(raw.isNotEmpty && raw.toUpperCase() != 'POS' ? raw : null);
  }

  String _buildPlainTextReceipt() {
    final lines = (receipt['items'] as List?)?.cast<String>() ?? [];
    final total = (receipt['total'] as num?)?.toDouble() ?? 0.0;
    final method = receipt['method']?.toString() ?? 'TUNAI';
    final ref = _resolvePosRef();
    final customer = receipt['customer']?.toString() ?? 'Pelanggan Kaunter';
    final defaultMode = BusinessIndustryHelper.isFnbFromProfile()
        ? 'pos.type_dine_in'.tr()
        : 'pos.type_in_store'.tr();
    final mode = receipt['mode']?.toString() ?? defaultMode;

    return '''
================================
          WARUNG NGAM
   Resit Rasmi Jualan Kaunter
================================
Rujukan : $ref
Tarikh  : ${DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now())}
Mod     : $mode
Pelanggan: $customer
--------------------------------
${lines.join('\n')}
--------------------------------
JUMLAH BESAR : RM ${total.toStringAsFixed(2)}
Kaedah Bayar : $method
Status       : LULUS / SELESAI
================================
Terima kasih! Sila datang lagi.
''';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
    final lines = (receipt['items'] as List?)?.cast<String>() ?? [];
    final total = (receipt['total'] as num?)?.toDouble() ?? 0.0;
    final method = receipt['method']?.toString() ?? 'TUNAI';
    final ref = _resolvePosRef();
    final customer = receipt['customer']?.toString() ?? 'Pelanggan Kaunter';
    final defaultMode = BusinessIndustryHelper.isFnbFromProfile()
        ? 'pos.type_dine_in'.tr()
        : 'pos.type_in_store'.tr();
    final mode = receipt['mode']?.toString() ?? defaultMode;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.dialogBg(isDark),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, color: Color(0xFF42A5F5), size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Slip Resit Thermal (58mm/80mm)',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 18,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Receipt Paper (always realistic white thermal paper)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFDFDFD),
                borderRadius: BorderRadius.circular(12),
                border: isDark ? null : Border.all(color: NgamSurfaceTokens.border(false)),
              ),
              child: Column(
                children: [
                  const Text('RESIT RASMI POS', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15, fontFamily: 'monospace')),
                  Text('$ref • $mode', style: const TextStyle(color: Colors.black87, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                  Text(DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now()), style: const TextStyle(color: Colors.black54, fontSize: 10, fontFamily: 'monospace')),
                  Text('Pelanggan: $customer', style: const TextStyle(color: Colors.black87, fontSize: 10.5, fontFamily: 'monospace')),
                  const Text('--------------------------------', style: TextStyle(color: Colors.black45, fontFamily: 'monospace')),
                  ...lines.map((l) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(l, style: const TextStyle(color: Colors.black, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                        ),
                      )),
                  const Text('--------------------------------', style: TextStyle(color: Colors.black45, fontFamily: 'monospace')),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('JUMLAH BESAR:', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12, fontFamily: 'monospace')),
                      Text(fmt.format(total), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 14, fontFamily: 'monospace')),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Kaedah Bayaran: $method', style: const TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                  ),
                  const SizedBox(height: 8),
                  const Text('Terima kasih! Sila datang lagi.', style: TextStyle(color: Colors.black87, fontSize: 10, fontFamily: 'monospace')),
                ],
              ),
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final text = _buildPlainTextReceipt();
                      await Clipboard.setData(ClipboardData(text: text));
                      final waUri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
                      if (await canLaunchUrl(waUri)) {
                        await launchUrl(waUri, mode: LaunchMode.externalApplication);
                      } else if (context.mounted) {
                        showGlassToast(context, 'Resit disalin ke papan keratan!');
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? const Color(0xFF25D366) : const Color(0xFF059669),
                      side: BorderSide(color: isDark ? const Color(0xFF25D366) : const Color(0xFF059669)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedShare08, size: 16),
                    label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final text = _buildPlainTextReceipt();
                      await Clipboard.setData(ClipboardData(text: text));
                      final safeId = ref.replaceAll('#', '').replaceAll(' ', '_');
                      try {
                        final profile = BusinessService.cachedProfile;
                        final shopName = (profile?['business_name']?.toString().trim().isNotEmpty ?? false)
                            ? profile!['business_name'].toString().trim()
                            : 'Peniaga Ngam';
                        final shopPhone = profile?['business_phone']?.toString().trim();
                        final addressLine = profile?['address_line']?.toString().trim();
                        final shopAddress = (addressLine != null && addressLine.isNotEmpty)
                            ? addressLine
                            : profile?['address']?.toString().trim();
                        final parsedItems = _parseEnterprisePosReceiptItems(lines, total);
                        final itemsSum = parsedItems.fold<double>(
                          0.0,
                          (sum, item) => sum + ((item['price'] as num?)?.toDouble() ?? 0.0),
                        );
                        final subtotal = itemsSum > 0 ? itemsSum : total;
                        final now = DateTime.now();
                        await ReceiptPdfService.downloadReceiptPdf(
                          orderId: ref,
                          shopName: shopName,
                          shopPhone: (shopPhone != null && shopPhone.isNotEmpty) ? shopPhone : null,
                          shopAddress: (shopAddress != null && shopAddress.isNotEmpty) ? shopAddress : null,
                          customerName: customer,
                          orderCreatedAt: now,
                          paymentTime: now,
                          paymentMethod: method,
                          paymentStatus: 'Berjaya',
                          fulfillmentType: mode,
                          items: parsedItems,
                          subtotal: subtotal,
                          totalAmount: total,
                        );
                      } catch (_) {
                        await saveAndDownloadText(
                          textContent: text,
                          fileName: 'Resit_POS_$safeId.txt',
                        );
                      }
                      if (context.mounted) {
                        Navigator.pop(context);
                        showGlassToast(
                          context,
                          'Arahan cetakan dihantar & fail resit berjaya dimuat turun!',
                          customColor: const Color(0xFF00C853),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF42A5F5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedPrinter, size: 16),
                    label: const Text('Cetak Terus', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
