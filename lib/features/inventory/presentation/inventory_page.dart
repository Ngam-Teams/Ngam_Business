import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../pos/models/product_model.dart';
import '../../products/data/product_service.dart';
import '../../settings/data/business_service.dart';

// ============================================================
// InventoryPage — Real-Time Stock Levels & Low Stock Alerts
// ============================================================

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  final ProductService _productService = ProductService();
  int _selectedFilterIndex = 0;
  final List<String> _filters = ['Semua Produk', 'Stok Rendah', 'Habis Stok'];
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _adjustStock(ProductModel product, int delta) async {
    final newStock = (product.stock + delta).clamp(0, 999999);
    final success = await _productService.updateStock(product.id, newStock);
    if (mounted) {
      if (success) {
        showGlassToast(context, 'Stok ${product.name} dikemas kini: $newStock ${product.unit}');
      } else {
        showGlassToast(context, 'Gagal mengemas kini stok', isError: true);
      }
    }
  }

  Future<void> _showSetStockDialog(ProductModel product) async {
    final textCtrl = TextEditingController(text: '${product.stock}');
    await showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Tetapkan Stok: ${product.name}',
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Masukkan kuantiti stok fizikal sebenar:',
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: textCtrl,
                keyboardType: TextInputType.number,
                autofocus: true,
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: NgamSurfaceTokens.subCardBg(isDark),
                  suffixText: product.unit,
                  suffixStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF42A5F5), width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Batal',
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                final val = int.tryParse(textCtrl.text.trim());
                if (val != null) {
                  Navigator.pop(ctx);
                  await _adjustStock(product, val - product.stock);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C853),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
    textCtrl.dispose();
  }

  Future<void> _exportInventoryCsv(List<ProductModel> items) async {
    showGlassToast(context, 'export.preparing'.tr());
    try {
      final bizService = BusinessService();
      final profile = await bizService.getBusinessProfile();
      final bizName = profile?['business_name']?.toString() ?? 'Perniagaan Ngam';

      final fmt = DateFormat('yyyy-MM-dd_HHmm');
      final nowStr = fmt.format(DateTime.now());

      final buffer = StringBuffer();
      buffer.writeln('LAPORAN INVENTORI & BAKI STOK - $bizName');
      buffer.writeln('Tarikh Dijana: ${DateTime.now().toLocal()}');
      buffer.writeln('Jumlah Jenis Produk: ${items.length}');
      buffer.writeln('');
      buffer.writeln('ID_Produk,SKU,Nama_Produk,Kategori,Harga_Jual_RM,Baki_Stok,Unit,Had_Minima_Stok,Status_Inventori');

      for (final p in items) {
        final id = p.id.replaceAll(',', ' ');
        final sku = (p.sku ?? '-').replaceAll(',', ' ');
        final name = p.name.replaceAll(',', ' ');
        final cat = (p.category ?? 'Umum').replaceAll(',', ' ');
        final price = p.price.toStringAsFixed(2);
        final stock = p.stock;
        final unit = p.unit.replaceAll(',', ' ');
        final minStock = p.lowStockThreshold;
        final status = p.isOutOfStock
            ? 'Habis Stok'
            : p.isLowStock
                ? 'Stok Rendah'
                : 'Mencukupi';

        buffer.writeln('$id,$sku,$name,$cat,$price,$stock,$unit,$minStock,$status');
      }

      await saveAndDownloadCsv(
        csvContent: buffer.toString(),
        fileName: 'Laporan_Inventori_Stok_$nowStr.csv',
      );

      if (mounted) {
        showGlassToast(context, 'export.csv_success'.tr());
      }
    } catch (e) {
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
      title: 'Inventori & Stok',
      subtitle: 'Pemantauan stok masa nyata',
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedDownload01,
          tooltip: 'export.inventory_title'.tr(),
          onTap: () async {
            final items = await _productService.fetchAllProducts();
            final physical = items.where((p) => p.isProduct).toList();
            await _exportInventoryCsv(physical);
          },
        ),
      ],
      body: StreamBuilder<List<ProductModel>>(
        stream: _productService.streamAllProducts(),
        builder: (context, snapshot) {
          final allItems = snapshot.data ?? [];
          // Filter physical items that track inventory (or all products)
          final physicalItems = allItems.where((p) => p.isProduct).toList();

          final lowStockCount = physicalItems.where((i) => i.trackInventory && i.isLowStock).length;
          final outOfStockCount = physicalItems.where((i) => i.trackInventory && i.isOutOfStock).length;

          final filteredItems = physicalItems.where((item) {
            final query = _searchQuery.toLowerCase();
            final matchesQuery = item.name.toLowerCase().contains(query) ||
                (item.category?.toLowerCase().contains(query) ?? false) ||
                (item.sku?.toLowerCase().contains(query) ?? false) ||
                (item.barcode?.toLowerCase().contains(query) ?? false);

            if (!matchesQuery) return false;

            if (_selectedFilterIndex == 1) {
              return item.trackInventory && item.isLowStock;
            } else if (_selectedFilterIndex == 2) {
              return item.trackInventory && item.isOutOfStock;
            }
            return true;
          }).toList();

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              const SliverToBoxAdapter(
                child: SizedBox(height: 68),
              ),
              // Low Stock / Out of Stock Warning Banner
              if (lowStockCount > 0 || outOfStockCount > 0)
                SliverToBoxAdapter(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF9800).withValues(alpha: isDark ? 0.12 : 0.10),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFFF9800).withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedAlert02,
                          color: NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark),
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Amaran Stok: $lowStockCount item stok rendah, $outOfStockCount item kehabisan stok!',
                            style: TextStyle(
                              color: NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark),
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              // Search Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: isDark ? NgamSurfaceTokens.subtleFill(isDark) : NgamSurfaceTokens.cardBg(isDark),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: NgamSurfaceTokens.border(isDark),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedSearch01,
                          color: NgamSurfaceTokens.iconMuted(isDark),
                          size: 19,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (val) => setState(() => _searchQuery = val.trim()),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 13.5,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Cari produk mengikut nama, kategori, kod bar...',
                              hintStyle: TextStyle(
                                color: NgamSurfaceTokens.textMuted(isDark),
                                fontSize: 13.5,
                              ),
                              filled: false,
                              fillColor: Colors.transparent,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              focusedErrorBorder: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Filter Chips
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 38,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: _filters.length,
                    itemBuilder: (context, idx) {
                      final isSelected = _selectedFilterIndex == idx;
                      int badgeCount = 0;
                      if (idx == 0) badgeCount = physicalItems.length;
                      if (idx == 1) badgeCount = lowStockCount;
                      if (idx == 2) badgeCount = outOfStockCount;

                      return GestureDetector(
                        onTap: () => setState(() => _selectedFilterIndex = idx),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF42A5F5)
                                : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF42A5F5)
                                  : NgamSurfaceTokens.border(isDark),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _filters[idx],
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : NgamSurfaceTokens.textSecondary(isDark),
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? Colors.black.withValues(alpha: 0.25)
                                      : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$badgeCount',
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              const SliverToBoxAdapter(
                child: SizedBox(height: 14),
              ),

              // Inventory List
              if (snapshot.connectionState == ConnectionState.waiting && allItems.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF42A5F5)),
                  ),
                )
              else if (filteredItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedPackage,
                          size: 54,
                          color: NgamSurfaceTokens.iconMuted(isDark),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _searchQuery.isNotEmpty ? 'Tiada item sepadan dengan carian' : 'Tiada item dalam kategori ini',
                          style: TextStyle(
                            color: NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 80),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final product = filteredItems[index];
                        final int stock = product.stock;
                        final bool isLow = product.trackInventory && product.isLowStock;
                        final bool isOut = product.trackInventory && product.isOutOfStock;
                        final greenText = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
                        final amberText = NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.cardBg(isDark),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isOut
                                  ? Colors.redAccent.withValues(alpha: 0.4)
                                  : isLow
                                      ? const Color(0xFFFF9800).withValues(alpha: 0.4)
                                      : NgamSurfaceTokens.border(isDark),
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
                              // Top Section: Thumbnail + Info + Status Badge
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Product Thumbnail
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox(
                                      width: 52,
                                      height: 52,
                                      child: (product.imageUrl != null && product.imageUrl!.trim().isNotEmpty)
                                          ? NgamNetworkImage(
                                              imageUrl: product.imageUrl!,
                                              cacheWidth: 180,
                                              fit: BoxFit.cover,
                                              preserveTransparentCutout: true,
                                              errorBuilder: (_) => Container(
                                                color: NgamSurfaceTokens.subCardBg(isDark),
                                                child: HugeIcon(
                                                  icon: HugeIcons.strokeRoundedImage01,
                                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                                  size: 22,
                                                ),
                                              ),
                                            )
                                          : Container(
                                              color: NgamSurfaceTokens.subCardBg(isDark),
                                              child: HugeIcon(
                                                icon: HugeIcons.strokeRoundedPackage,
                                                color: NgamSurfaceTokens.iconMuted(isDark),
                                                size: 22,
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),

                                  // Product Title & Price
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          product.name,
                                          style: TextStyle(
                                            color: NgamSurfaceTokens.textPrimary(isDark),
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            height: 1.2,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'RM ${product.price.toStringAsFixed(2)}${product.category != null ? " · ${product.category}" : ""}',
                                          style: TextStyle(
                                            color: NgamSurfaceTokens.textSecondary(isDark),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),

                                  // Stock Status Badge
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: isOut
                                          ? Colors.redAccent.withValues(alpha: 0.15)
                                          : isLow
                                              ? const Color(0xFFFF9800).withValues(alpha: 0.15)
                                              : const Color(0xFF00C853).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isOut
                                            ? Colors.redAccent.withValues(alpha: 0.3)
                                            : isLow
                                                ? const Color(0xFFFF9800).withValues(alpha: 0.3)
                                                : const Color(0xFF00C853).withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Text(
                                      isOut
                                          ? 'HABIS STOK'
                                          : isLow
                                              ? 'RENDAH ($stock TINGGAL)'
                                              : '$stock UNIT DALAM STOK',
                                      style: TextStyle(
                                        color: isOut
                                            ? Colors.redAccent
                                            : isLow
                                                ? amberText
                                                : greenText,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 12),
                              Container(
                                height: 1,
                                color: NgamSurfaceTokens.divider(isDark),
                              ),
                              const SizedBox(height: 10),

                              // Bottom Controls Row: Available Stock Label + Quick Stepper
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  // Left: Units & Threshold Indicator
                                  GestureDetector(
                                    onTap: () => _showSetStockDialog(product),
                                    child: Row(
                                      children: [
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedPackage,
                                          size: 15,
                                          color: isOut
                                              ? Colors.redAccent
                                              : isLow
                                                  ? amberText
                                                  : NgamSurfaceTokens.iconMuted(isDark),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Baki: ',
                                          style: TextStyle(
                                            color: NgamSurfaceTokens.textMuted(isDark),
                                            fontSize: 12,
                                          ),
                                        ),
                                        Text(
                                          '$stock ${product.unit}',
                                          style: TextStyle(
                                            color: isOut
                                                ? Colors.redAccent
                                                : isLow
                                                    ? amberText
                                                    : NgamSurfaceTokens.textPrimary(isDark),
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedPencilEdit02,
                                          size: 12,
                                          color: NgamSurfaceTokens.iconMuted(isDark),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Right: Stepper controls [-] count [+] [+10]
                                  Row(
                                    children: [
                                      // [-] Button
                                      Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => _adjustStock(product, -1),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              color: NgamSurfaceTokens.subCardBg(isDark),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                                            ),
                                            child: Center(
                                              child: HugeIcon(
                                                icon: HugeIcons.strokeRoundedRemove01,
                                                color: NgamSurfaceTokens.textSecondary(isDark),
                                                size: 18,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),

                                      // Stock Number Counter (Tap to edit)
                                      GestureDetector(
                                        onTap: () => _showSetStockDialog(product),
                                        child: Container(
                                          constraints: const BoxConstraints(minWidth: 32),
                                          alignment: Alignment.center,
                                          child: Text(
                                            '$stock',
                                            style: TextStyle(
                                              color: NgamSurfaceTokens.textPrimary(isDark),
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),

                                      // [+] Button
                                      Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => _adjustStock(product, 1),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4)),
                                            ),
                                            child: const Center(
                                              child: HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Color(0xFF42A5F5), size: 18),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),

                                      // [+10] Button
                                      Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => _adjustStock(product, 10),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            height: 34,
                                            padding: const EdgeInsets.symmetric(horizontal: 10),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF00C853).withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: const Color(0xFF00C853).withValues(alpha: 0.4)),
                                            ),
                                            child: Center(
                                              child: Text(
                                                '+10',
                                                style: TextStyle(
                                                  color: greenText,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                      childCount: filteredItems.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
