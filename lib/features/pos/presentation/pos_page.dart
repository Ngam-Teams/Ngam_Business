import 'dart:ui';
import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../widgets/ngam_network_image.dart';
import 'package:intl/intl.dart';

import '../../pos/data/pos_service.dart';
import '../../pos/models/product_model.dart';
import '../../pos/models/order_model.dart';
import '../../promotions/data/voucher_service.dart';
import '../../customers/data/membership_service.dart';
import 'widgets/split_payment_sheet.dart';
import 'widgets/payment_terminal_modal.dart';
import 'widgets/dynamic_pos_scanner_modal.dart';
import 'widgets/pos_enterprise_modals.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/modal_sheet.dart';
import '../../../core/services/chip_payment_service.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/utils/business_industry_helper.dart';
import '../../../core/utils/ngam_ref.dart';
import '../../settings/data/business_service.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../core/theme/ngam_surface_tokens.dart';

class PosPage extends StatefulWidget {
  const PosPage({super.key});

  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  final PosService _service = PosService();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _customerController = TextEditingController();

  List<ProductModel> _allProducts = [];
  List<ProductModel> _filteredProducts = [];
  List<CartItem> _cart = [];
  bool _loading = true;
  String _selectedCategory = 'All';

  // Industry-adaptive POS State
  BusinessVertical _vertical = BusinessIndustryHelper.fromProfile();
  String _orderType = 'dine_in'; // 'dine_in' (In-Store), 'takeaway' (Pickup), 'delivery'
  String _tableNumber = '01';
  String _activeTicketRef = NgamRef.pos();

  // Voucher & Loyalty State
  String? _appliedVoucherCode;
  double _voucherDiscount = 0.0;
  String? _voucherId;
  CustomerMember? _selectedMember;

  // Enterprise Completeness: Held Orders, Offline Queue, Manual Discount, Auto-Print
  List<HeldOrderModel> _heldOrders = [];
  int _offlineQueueCount = 0;
  bool _isSyncingOffline = false;
  double _manualDiscount = 0.0;
  String? _manualDiscountLabel;
  bool _autoPrintReceipt = false;
  Map<String, dynamic>? _lastCompletedReceipt;
  final ValueNotifier<int> _cartUiRevision = ValueNotifier<int>(0);
  BuildContext? _cartSheetContext;

  bool get _isFnb => _vertical == BusinessVertical.fnb;

  void _updatePosState(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _cartUiRevision.value++;
  }

  String _orderTypeLabel(String type) {
    switch (type) {
      case 'takeaway':
        return _isFnb ? 'pos.type_takeaway'.tr() : 'pos.type_pickup'.tr();
      case 'delivery':
        return 'pos.type_delivery'.tr();
      case 'dine_in':
      default:
        if (_isFnb) return 'pos.type_dine_in'.tr();
        if (_vertical == BusinessVertical.retail) return 'pos.type_counter'.tr();
        return 'pos.type_in_store'.tr();
    }
  }

  List<List<dynamic>> _orderTypeIcon(String type) {
    switch (type) {
      case 'takeaway':
        return _isFnb ? HugeIcons.strokeRoundedShoppingBag01 : HugeIcons.strokeRoundedShoppingBag01;
      case 'delivery':
        return _isFnb ? HugeIcons.strokeRoundedScooter02 : HugeIcons.strokeRoundedDeliveryTruck01;
      case 'dine_in':
      default:
        if (_isFnb) return HugeIcons.strokeRoundedRestaurant01;
        if (_vertical == BusinessVertical.beauty) return HugeIcons.strokeRoundedChair01;
        return HugeIcons.strokeRoundedStore01;
    }
  }

  String _stationChipLabel(String val) {
    switch (_vertical) {
      case BusinessVertical.fnb:
        return 'pos.table_chip'.tr(args: [val]);
      case BusinessVertical.beauty:
        return 'pos.chair_chip'.tr(args: [val]);
      case BusinessVertical.retail:
        return 'pos.counter_chip'.tr(args: [val]);
      case BusinessVertical.services:
        return 'pos.station_chip'.tr(args: [val]);
    }
  }

  List<List<dynamic>> get _stationIcon {
    switch (_vertical) {
      case BusinessVertical.fnb:
        return HugeIcons.strokeRoundedTable;
      case BusinessVertical.beauty:
        return HugeIcons.strokeRoundedChair01;
      case BusinessVertical.retail:
        return HugeIcons.strokeRoundedCashier;
      case BusinessVertical.services:
        return HugeIcons.strokeRoundedBriefcase01;
    }
  }

  String _modeNoteTag() {
    if (_orderType != 'dine_in') {
      final modeCode = (!_isFnb && _orderType == 'takeaway')
          ? 'PICKUP'
          : _orderType.toUpperCase();
      return '[Mod: $modeCode]';
    }
    switch (_vertical) {
      case BusinessVertical.fnb:
        return '[Mod: DINE_IN | Meja: $_tableNumber]';
      case BusinessVertical.beauty:
        return '[Mod: IN_STORE | Kerusi: $_tableNumber]';
      case BusinessVertical.retail:
        return '[Mod: IN_STORE | Kaunter: $_tableNumber]';
      case BusinessVertical.services:
        return '[Mod: IN_STORE | Stesen: $_tableNumber]';
    }
  }

  List<String> get _categories {
    final cats = _allProducts
        .map((p) => (p.category == null || p.category!.trim().isEmpty) ? 'Other' : p.category!.trim())
        .toSet()
        .toList()
      ..sort();
    return ['All', ...cats];
  }

  double get _cartTotal =>
      _cart.fold(0, (sum, item) => sum + item.subtotal);

  int get _cartCount =>
      _cart.fold(0, (sum, item) => sum + item.quantity);

  double get _discountedSubtotal =>
      (_cartTotal - _voucherDiscount - _manualDiscount).clamp(0.0, double.infinity);

  // Bank Negara Malaysia 5-sen rounding mechanism for cash & POS
  double get _grandTotal {
    if (_cart.isEmpty) return 0.0;
    final sub = _discountedSubtotal;
    return (sub * 20).round() / 20.0;
  }

  double get _roundingAmount =>
      _cart.isEmpty ? 0.0 : _grandTotal - _discountedSubtotal;

  List<double> get _quickCashOptions {
    final total = _grandTotal;
    if (total <= 0) return [];
    final list = <double>[];
    
    // Always include exact amount as first chip
    list.add(total);

    // Malaysian notes
    final notes = [5.0, 10.0, 20.0, 50.0, 100.0];
    for (final note in notes) {
      if (note > total && !list.contains(note)) {
        list.add(note);
      }
    }

    final nextTen = (total / 10).ceil() * 10.0;
    if (nextTen > total && !list.contains(nextTen)) {
      list.add(nextTen);
    }
    final nextFifty = (total / 50).ceil() * 50.0;
    if (nextFifty > total && !list.contains(nextFifty)) {
      list.add(nextFifty);
    }

    list.sort();
    final higher = list.where((n) => n > total).toList();
    final result = <double>[total];
    result.addAll(higher.take(3));
    return result;
  }

  StreamSubscription<List<ProductModel>>? _productSubscription;

  @override
  void initState() {
    super.initState();
    _initProductStream();
    _loadEnterprisePosState();
    _loadBusinessVertical();
    BusinessService.profileNotifier.addListener(_onProfileChanged);
    _searchController.addListener(_applyFilter);
  }

  void _onProfileChanged() {
    final next = BusinessIndustryHelper.fromProfile();
    if (mounted && next != _vertical) {
      _updatePosState(() => _vertical = next);
    }
  }

  Future<void> _loadBusinessVertical() async {
    try {
      final profile = await BusinessService().getBusinessProfile();
      final next = BusinessIndustryHelper.fromProfile(profile);
      if (mounted && next != _vertical) {
        _updatePosState(() => _vertical = next);
      }
    } catch (_) {}
  }

  Future<void> _loadEnterprisePosState() async {
    final held = await _service.loadHeldOrders();
    final queue = await _service.getOfflineQueuedOrders();
    if (!mounted) return;
    setState(() {
      _heldOrders = held;
      _offlineQueueCount = queue.length;
    });
    if (queue.isNotEmpty) {
      _syncOfflineQueue(silent: true);
    }
  }

  Future<void> _syncOfflineQueue({bool silent = false}) async {
    if (_isSyncingOffline) return;
    setState(() => _isSyncingOffline = true);
    final synced = await _service.syncOfflineOrders();
    final remaining = await _service.getOfflineQueuedOrders();
    if (!mounted) return;
    setState(() {
      _offlineQueueCount = remaining.length;
      _isSyncingOffline = false;
    });
    if (synced > 0 && !silent) {
      showGlassToast(
        context,
        '$synced pesanan luar talian berjaya diselaraskan ke awan!',
        customColor: const Color(0xFF00C853),
      );
    }
  }

  @override
  void dispose() {
    BusinessService.profileNotifier.removeListener(_onProfileChanged);
    _productSubscription?.cancel();
    _searchController.dispose();
    _customerController.dispose();
    _cartUiRevision.dispose();
    super.dispose();
  }

  void _initProductStream() {
    if (_allProducts.isEmpty) {
      setState(() => _loading = true);
    }
    _productSubscription = _service.streamProducts().listen((products) {
      if (!mounted) return;
      _updatePosState(() {
        _allProducts = products;
        
        // Remove items from the cart if they are deleted or made unavailable
        _cart.removeWhere((cartItem) => 
            !_allProducts.any((p) => p.id == cartItem.product.id));

        _applyFilter();
        _loading = false;
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    });
  }



  void _applyFilter() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredProducts = _allProducts.where((p) {
        final matchQuery = query.isEmpty ||
            p.name.toLowerCase().contains(query);
        final pCat = (p.category == null || p.category!.trim().isEmpty) ? 'Other' : p.category!.trim();
        final matchCat = _selectedCategory == 'All' || pCat == _selectedCategory;
        return matchQuery && matchCat;
      }).toList();
    });
  }

  void _addToCart(ProductModel product) {
    // Inventory & Stock Check for physical products
    if (product.isProduct && product.trackInventory) {
      if (product.stock <= 0) {
        SoundService.instance.playErrorBeep();
        showGlassToast(
          context,
          'Stok Habis! "${product.name}" tiada baki dalam inventori.',
          isError: true,
        );
        return;
      }

      final totalInCart = _cart
          .where((i) => i.product.id == product.id)
          .fold<int>(0, (sum, i) => sum + i.quantity);
      if (totalInCart >= product.stock) {
        SoundService.instance.playErrorBeep();
        showGlassToast(
          context,
          'Had stok maksimum dicapai (Baki: ${product.stock} ${product.unit}).',
          isError: true,
        );
        return;
      }
    }

    if (product.variants.isNotEmpty || product.modifiers.isNotEmpty) {
      _customizeCartItem(product);
      return;
    }

    _updatePosState(() {
      final existing = _cart
          .where((i) => i.product.id == product.id && !i.hasCustomizations && !i.isReward)
          .firstOrNull;
      if (existing != null) {
        existing.quantity++;
      } else {
        _cart.add(CartItem(product: product));
      }
    });
  }

  Future<void> _customizeCartItem(ProductModel product, {CartItem? existingItem}) async {
    final res = await PosItemModifierModal.show(
      context: context,
      product: product,
      existingItem: existingItem,
    );
    if (res == null || !mounted) return;

    if (product.isProduct && product.trackInventory) {
      final otherQty = _cart
          .where((i) => i.product.id == product.id && !identical(i, existingItem))
          .fold<int>(0, (sum, i) => sum + (i.quantity * i.packQty));
      final requestedTotal = otherQty +
          ((existingItem != null ? existingItem.quantity : res.quantity) * res.packQty);
      if (requestedTotal > product.stock) {
        SoundService.instance.playErrorBeep();
        showGlassToast(
          context,
          'Had stok maksimum dicapai (Baki: ${product.stock} ${product.unit}).',
          isError: true,
        );
        return;
      }
    }

    _updatePosState(() {
      if (existingItem != null) {
        existingItem.selectedVariant = res.selectedVariant;
        existingItem.variantPriceDelta = res.variantPriceDelta;
        existingItem.packQty = res.packQty;
        existingItem.selectedModifiers = List<Map<String, dynamic>>.from(res.selectedModifiers);
        existingItem.itemNote = res.itemNote;
      } else {
        final newItem = CartItem(
          product: product,
          quantity: res.quantity,
          selectedVariant: res.selectedVariant,
          variantPriceDelta: res.variantPriceDelta,
          packQty: res.packQty,
          selectedModifiers: List<Map<String, dynamic>>.from(res.selectedModifiers),
          itemNote: res.itemNote,
        );
        final match = _cart.where((i) => i.cartLineKey == newItem.cartLineKey).firstOrNull;
        if (match != null) {
          match.quantity += res.quantity;
        } else {
          _cart.add(newItem);
        }
      }
    });
  }

  Future<void> _holdCurrentOrder() async {
    if (_cart.isEmpty) return;
    final held = HeldOrderModel(
      id: 'HOLD-${DateTime.now().millisecondsSinceEpoch}',
      ticketNumber: _activeTicketRef,
      orderType: _orderType,
      tableNumber: _tableNumber,
      customerName: _customerController.text.trim().isNotEmpty
          ? _customerController.text.trim()
          : (_selectedMember?.name),
      items: List<CartItem>.from(_cart),
      heldAt: DateTime.now(),
      manualDiscount: _manualDiscount,
      manualDiscountLabel: _manualDiscountLabel,
    );
    final modeSummary = _orderType == 'dine_in'
        ? _stationChipLabel(_tableNumber)
        : _orderTypeLabel(_orderType);

    _updatePosState(() {
      _heldOrders.insert(0, held);
      _cart = [];
      _customerController.clear();
      _selectedMember = null;
      _appliedVoucherCode = null;
      _voucherDiscount = 0.0;
      _voucherId = null;
      _manualDiscount = 0.0;
      _manualDiscountLabel = null;
      _activeTicketRef = NgamRef.pos();
    });

    await _service.saveHeldOrders(_heldOrders);
    if (!mounted) return;
    if (_cartSheetContext != null && _cartSheetContext!.mounted) {
      Navigator.of(_cartSheetContext!).pop();
    }
    showGlassToast(
      context,
      'pos.held_toast'.tr(args: [held.ticketNumber, modeSummary]),
      customColor: Colors.amber,
    );
  }

  void _showHeldOrdersDialog() {
    showDialog(
      context: context,
      builder: (ctx) => PosHeldOrdersModal(
        heldOrders: _heldOrders,
        onResume: (order) async {
          _updatePosState(() {
            _cart = List<CartItem>.from(order.items);
            _orderType = order.orderType;
            _tableNumber = order.tableNumber;
            _customerController.text = order.customerName ?? '';
            _manualDiscount = order.manualDiscount;
            _manualDiscountLabel = order.manualDiscountLabel;
            _heldOrders.removeWhere((h) => h.id == order.id);
          });
          await _service.saveHeldOrders(_heldOrders);
          if (!mounted) return;
          showGlassToast(
            context,
            'Pesanan ${order.ticketNumber} telah dibuka semula ke troli!',
            customColor: const Color(0xFF42A5F5),
          );
        },
        onDelete: (order) async {
          _updatePosState(() {
            _heldOrders.removeWhere((h) => h.id == order.id);
          });
          await _service.saveHeldOrders(_heldOrders);
          if (ctx.mounted) Navigator.pop(ctx);
          if (mounted) _showHeldOrdersDialog();
        },
      ),
    );
  }

  Future<void> _showManualDiscountDialog() async {
    if (_cart.isEmpty) {
      showGlassToast(context, 'Sila tambah produk ke troli terlebih dahulu.', isError: true);
      return;
    }
    final res = await PosManualDiscountModal.show(
      context: context,
      subtotal: _cartTotal,
    );
    if (res == null || !mounted) return;
    _updatePosState(() {
      _manualDiscount = res.discountAmount;
      _manualDiscountLabel = res.label;
    });
    showGlassToast(
      context,
      'Diskaun Manual digunakan: -RM ${res.discountAmount.toStringAsFixed(2)} (${res.label})',
      customColor: const Color(0xFF00C853),
    );
  }

  void _showRecentOrdersAndVoidDialog() {
    showDialog(
      context: context,
      builder: (ctx) => PosRecentOrdersVoidModal(
        service: _service,
        onReprintOrder: (orderData) {
          final rawItems = (orderData['order_items'] as List?) ?? [];
          final lines = rawItems.isNotEmpty
              ? rawItems
                  .map((it) => '${it['quantity']}x ${it['product_name']} | RM ${((it['subtotal'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}')
                  .toList()
              : ['1x Jualan POS | RM ${((orderData['total'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}'];
          PosQuickThermalReceiptModal.show(context, {
            'ref': NgamRef.pos(orderData['id']?.toString()),
            'mode': 'CETAK SEMULA',
            'customer': orderData['customer_name']?.toString() ?? 'Pelanggan Kaunter',
            'items': lines,
            'total': (orderData['total'] as num?)?.toDouble() ?? 0.0,
            'method': (orderData['payment_method']?.toString() ?? 'TUNAI').toUpperCase(),
          });
        },
      ),
    );
  }

  Future<void> _handlePostOrderSuccess({
    required bool syncedOnline,
    required List<CartItem> itemsSnapshot,
    required double grandTotal,
    required String paymentMethodLabel,
    String? customerName,
  }) async {
    final modeDisplay = _orderType == 'dine_in'
        ? '${_orderTypeLabel(_orderType)} (${_stationChipLabel(_tableNumber)})'
        : _orderTypeLabel(_orderType);

    final receiptPayload = {
      'ref': _activeTicketRef,
      'mode': modeDisplay,
      'customer': (customerName != null && customerName.isNotEmpty) ? customerName : 'Pelanggan Kaunter',
      'items': itemsSnapshot
          .map((i) => '${i.quantity}x ${i.formattedOrderItemName} | RM ${i.subtotal.toStringAsFixed(2)}')
          .toList(),
      'total': grandTotal,
      'method': paymentMethodLabel,
    };

    final queue = await _service.getOfflineQueuedOrders();
    if (!mounted) return;

    _updatePosState(() {
      _lastCompletedReceipt = receiptPayload;
      _offlineQueueCount = queue.length;
      _cart = [];
      _customerController.clear();
      _selectedMember = null;
      _appliedVoucherCode = null;
      _voucherDiscount = 0.0;
      _voucherId = null;
      _manualDiscount = 0.0;
      _manualDiscountLabel = null;
      _activeTicketRef = NgamRef.pos();
    });

    if (_cartSheetContext != null && _cartSheetContext!.mounted) {
      Navigator.of(_cartSheetContext!).pop();
    }

    if (!syncedOnline && mounted) {
      showGlassToast(
        context,
        'Tiada internet: Pesanan disimpan dalam Barisan Luar Talian & akan auto-sync!',
        customColor: Colors.amber,
      );
    }

    if (_autoPrintReceipt && mounted) {
      await PosQuickThermalReceiptModal.show(context, receiptPayload);
    }
  }

  void _removeFromCart(CartItem item) {
    _updatePosState(() {
      if (item.quantity > 1) {
        item.quantity--;
      } else {
        _cart.remove(item);
      }
    });
  }

  void _deleteFromCart(CartItem item) {
    _updatePosState(() => _cart.remove(item));
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;

    final preVoucherAmount = (((_cartTotal - _manualDiscount).clamp(0.0, double.infinity)) * 20).round() / 20.0;
    final result = await SplitPaymentSheet.show(
      context: context,
      totalAmount: preVoucherAmount,
      itemCount: _cartCount,
      initialCustomerName: _customerController.text.trim(),
      initialVoucherCode: _appliedVoucherCode,
      initialVoucherId: _voucherId,
      initialDiscountAmount: _voucherDiscount,
    );

    if (result == null || !mounted) return;

    try {
      String? combinedNotes = result.notes;
      final modInfo = _modeNoteTag();
      combinedNotes = (combinedNotes == null || combinedNotes.trim().isEmpty)
          ? modInfo
          : '$modInfo | $combinedNotes';

      if (result.voucherCode != null && result.discountAmount > 0) {
        final voucherTag = '[Baucar: ${result.voucherCode} (-RM ${result.discountAmount.toStringAsFixed(2)})]';
        combinedNotes = '$voucherTag | $combinedNotes';
      }

      if (_manualDiscount > 0) {
        combinedNotes = '[Diskaun Manual: ${_manualDiscountLabel ?? "Diskaun"} (-RM ${_manualDiscount.toStringAsFixed(2)})] | $combinedNotes';
      }

      final syncedOnline = await _service.submitOrder(
        items: _cart,
        total: result.total,
        customerName: result.customerName,
        notes: combinedNotes,
        paymentSplits: result.splits,
      );

      // Rekod penebusan baucar dalam Supabase jika baucar digunakan
      if (result.voucherId != null && result.discountAmount > 0) {
        try {
          await VoucherService().recordVoucherUsage(
            voucherId: result.voucherId!,
            discountAmount: result.discountAmount,
            orderSubtotal: _cartTotal,
            customerPhone: _selectedMember?.phone ?? (_customerController.text.trim().isNotEmpty ? _customerController.text.trim() : null),
          );
        } catch (_) {}
      }

      if (!mounted) return;

      final summary = result.splits.map((s) => '${s.displayName}: RM ${s.amount.toStringAsFixed(2)}').join(', ');
      final discountText = result.discountAmount > 0 ? ' • Baucar: -RM ${result.discountAmount.toStringAsFixed(2)}' : '';
      final changeText = result.change > 0 ? ' • Baki Pulangan: RM ${result.change.toStringAsFixed(2)}' : '';

      showGlassToast(
        context,
        'Pesanan Selesai! ($summary$discountText$changeText)',
        customColor: const Color(0xFF00C853),
      );
      if (_selectedMember != null) {
        try {
          await MembershipService().recordVisit(
            phone: _selectedMember!.phone,
            memberId: _selectedMember!.id,
            amountSpent: result.total,
          );
        } catch (_) {}
      }

      await _handlePostOrderSuccess(
        syncedOnline: syncedOnline,
        itemsSnapshot: List<CartItem>.from(_cart),
        grandTotal: result.total,
        paymentMethodLabel: 'PECAH BIL (SPLIT)',
        customerName: result.customerName,
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Gagal membuat pesanan: $e', isError: true);
    }
  }

  Future<void> _openPaymentTerminal({TerminalStep initialStep = TerminalStep.chooseMethod}) async {
    if (_cart.isEmpty) return;
    final grandTotal = _grandTotal;
    final customer = _customerController.text.trim();
    final orderRef = _activeTicketRef;

    final result = await PaymentTerminalModal.show(
      context: context,
      amount: grandTotal,
      orderTitle: 'Pesanan #$orderRef (${_cart.length} item)',
      customerName: _selectedMember != null
          ? '${_selectedMember!.name} (${_selectedMember!.phone})'
          : (customer.isNotEmpty ? customer : 'Pelanggan Kaunter'),
      itemLines: _cart.map((i) => '${i.quantity}x ${i.formattedOrderItemName} | RM ${i.subtotal.toStringAsFixed(2)}').toList(),
      initialStep: initialStep,
    );

    if (result == null || !result.isSuccess || !mounted) return;

    try {
      final modInfo = _modeNoteTag();
      String notes = '$modInfo [Terminal: ${result.paymentMethod.toUpperCase()}]';
      if (_appliedVoucherCode != null && _voucherDiscount > 0) {
        notes += ' [Baucar: $_appliedVoucherCode (-RM ${_voucherDiscount.toStringAsFixed(2)})]';
      }
      if (result.paymentMethod == 'cash' && result.change > 0) {
        notes += ' (Diterima: RM ${result.cashTendered.toStringAsFixed(2)}, Baki: RM ${result.change.toStringAsFixed(2)})';
      }

      if (_manualDiscount > 0) {
        notes += ' [Diskaun Manual: ${_manualDiscountLabel ?? "Diskaun"} (-RM ${_manualDiscount.toStringAsFixed(2)})]';
      }

      final syncedOnline = await _service.submitOrder(
        items: _cart,
        total: grandTotal,
        customerName: customer.isNotEmpty ? customer : null,
        notes: notes,
        paymentSplits: [
          PaymentSplit(method: result.paymentMethod, amount: grandTotal),
        ],
      );

      if (_voucherId != null && _voucherDiscount > 0) {
        try {
          await VoucherService().recordVoucherUsage(
            voucherId: _voucherId!,
            discountAmount: _voucherDiscount,
            orderSubtotal: _cartTotal,
            customerPhone: _selectedMember?.phone ?? (_customerController.text.trim().isNotEmpty ? _customerController.text.trim() : null),
          );
        } catch (_) {}
      }

      if (!mounted) return;

      showGlassToast(
        context,
        'Pesanan Selesai! (${result.paymentMethod.toUpperCase()}: RM ${grandTotal.toStringAsFixed(2)})',
        customColor: const Color(0xFF00C853),
      );

      if (_selectedMember != null) {
        try {
          await MembershipService().recordVisit(
            phone: _selectedMember!.phone,
            memberId: _selectedMember!.id,
            amountSpent: result.amount,
          );
        } catch (_) {}
      }

      await _handlePostOrderSuccess(
        syncedOnline: syncedOnline,
        itemsSnapshot: List<CartItem>.from(_cart),
        grandTotal: grandTotal,
        paymentMethodLabel: result.paymentMethod.toUpperCase(),
        customerName: customer,
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Gagal membuat pesanan: $e', isError: true);
    }
  }

  // Fast Cash 1-Click Tender (Square & Toast POS high-speed cashier feature)
  Future<void> _handleQuickCash(double cashTendered) async {
    if (_cart.isEmpty) return;
    final grandTotal = _grandTotal;
    final change = (cashTendered - grandTotal).clamp(0.0, double.infinity);
    final customer = _customerController.text.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF00C853).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: HugeIcon(icon: HugeIcons.strokeRoundedMoney03, color: greenAccent, size: 24),
              ),
              const SizedBox(width: 12),
              Text(
                'Bayaran Tunai Pantas',
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Jumlah Perlu Bayar:', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
                  Text(
                    'RM ${grandTotal.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Tunai Diterima:', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
                  Text(
                    'RM ${cashTendered.toStringAsFixed(2)}',
                    style: TextStyle(color: greenAccent, fontWeight: FontWeight.bold, fontSize: 16, fontFamily: 'monospace'),
                  ),
                ],
              ),
              Divider(color: NgamSurfaceTokens.divider(isDark), height: 24),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF00C853).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF00C853).withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('BAKI PULANGAN:', style: TextStyle(color: greenAccent, fontWeight: FontWeight.w800, fontSize: 13)),
                    Text(
                      'RM ${change.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: greenAccent,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C853),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text(
                'Selesai & Buka Laci',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      final modInfo = _modeNoteTag();
      String notes = '$modInfo [Terminal: TUNAI PANTAS] (Diterima: RM ${cashTendered.toStringAsFixed(2)}, Baki: RM ${change.toStringAsFixed(2)})';
      if (_appliedVoucherCode != null && _voucherDiscount > 0) {
        notes += ' [Baucar: $_appliedVoucherCode (-RM ${_voucherDiscount.toStringAsFixed(2)})]';
      }

      if (_manualDiscount > 0) {
        notes += ' [Diskaun Manual: ${_manualDiscountLabel ?? "Diskaun"} (-RM ${_manualDiscount.toStringAsFixed(2)})]';
      }

      final syncedOnline = await _service.submitOrder(
        items: _cart,
        total: grandTotal,
        customerName: customer.isNotEmpty ? customer : null,
        notes: notes,
        paymentSplits: [
          PaymentSplit(method: 'cash', amount: grandTotal),
        ],
      );

      if (_voucherId != null && _voucherDiscount > 0) {
        try {
          await VoucherService().recordVoucherUsage(
            voucherId: _voucherId!,
            discountAmount: _voucherDiscount,
            orderSubtotal: _cartTotal,
            customerPhone: _selectedMember?.phone ?? (_customerController.text.trim().isNotEmpty ? _customerController.text.trim() : null),
          );
        } catch (_) {}
      }

      if (!mounted) return;

      showGlassToast(
        context,
        'Tunai Selesai! Baki Pulangan: RM ${change.toStringAsFixed(2)}',
        customColor: const Color(0xFF00C853),
      );

      if (_selectedMember != null) {
        try {
          await MembershipService().recordVisit(
            phone: _selectedMember!.phone,
            memberId: _selectedMember!.id,
            amountSpent: grandTotal,
          );
        } catch (_) {}
      }

      await _handlePostOrderSuccess(
        syncedOnline: syncedOnline,
        itemsSnapshot: List<CartItem>.from(_cart),
        grandTotal: grandTotal,
        paymentMethodLabel: 'TUNAI PANTAS',
        customerName: customer,
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Gagal membuat pesanan: $e', isError: true);
    }
  }

  void _showCustomerDialog() {
    final nameCtrl = TextEditingController(text: _customerController.text);
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const HugeIcon(icon: HugeIcons.strokeRoundedUser, color: Color(0xFF42A5F5), size: 22),
              ),
              const SizedBox(width: 12),
              Text(
                'Maklumat Pelanggan',
                style: TextStyle(
                  color: NgamSurfaceTokens.textPrimary(isDark),
                  fontSize: 16,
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
                'Masukkan nama atau no. telefon pelanggan untuk rekod pesanan & poin:',
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Nama / No. Telefon Pelanggan',
                  labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                  hintText: 'En. Khairul / 012-3456789',
                  hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                  filled: true,
                  fillColor: NgamSurfaceTokens.subCardBg(isDark),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (_customerController.text.isNotEmpty)
              TextButton(
                onPressed: () {
                  _updatePosState(() => _customerController.clear());
                  Navigator.pop(ctx);
                },
                child: const Text('Padam', style: TextStyle(color: Colors.redAccent)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
            ),
            ElevatedButton(
              onPressed: () {
                _updatePosState(() {
                  _customerController.text = nameCtrl.text.trim();
                });
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  void _showTableNumberDialog() {
    final tableCtrl = TextEditingController(text: _tableNumber);
    final String titleText;
    final String hintSubtitle;
    final String fieldHint;
    final List<String> presets;

    switch (_vertical) {
      case BusinessVertical.fnb:
        titleText = 'pos.select_table'.tr();
        hintSubtitle = 'Pilih meja pantas atau taip nombor meja/token:';
        fieldHint = 'Cth: Meja 12 / Token 99';
        presets = const ['01', '02', '03', '04', '05', '06', '07', '08', 'VIP 1', 'Luar'];
        break;
      case BusinessVertical.beauty:
        titleText = 'pos.select_chair'.tr();
        hintSubtitle = 'pos.chair_hint'.tr();
        fieldHint = 'Cth: Kerusi 3 / Bilik VIP';
        presets = const ['01', '02', '03', '04', '05', 'VIP', 'Bilik 1', 'Bilik 2'];
        break;
      case BusinessVertical.retail:
        titleText = 'pos.select_counter'.tr();
        hintSubtitle = 'pos.counter_hint'.tr();
        fieldHint = 'Cth: Kaunter 2 / Giliran 15';
        presets = const ['01', '02', '03', '04', 'VIP', 'Ekspres', 'Bilik 1'];
        break;
      case BusinessVertical.services:
        titleText = 'pos.select_station'.tr();
        hintSubtitle = 'pos.station_hint'.tr();
        fieldHint = 'Cth: Stesen 2 / Giliran 15';
        presets = const ['01', '02', '03', '04', 'VIP', 'Stesen A', 'Bilik 1'];
        break;
    }

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: HugeIcon(icon: _stationIcon, color: const Color(0xFF42A5F5), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  titleText,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hintSubtitle,
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: presets.map((t) {
                  final isSel = _tableNumber == t;
                  return ChoiceChip(
                    label: Text(t),
                    selected: isSel,
                    selectedColor: const Color(0xFF42A5F5),
                    backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                    side: BorderSide(
                      color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                    ),
                    labelStyle: TextStyle(
                      color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                      fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                    onSelected: (selected) {
                      if (selected) {
                        _updatePosState(() => _tableNumber = t);
                        Navigator.pop(ctx);
                      }
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: tableCtrl,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                decoration: InputDecoration(
                  labelText: _isFnb ? 'pos.custom_table_label'.tr() : 'pos.custom_station_label'.tr(),
                  labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                  hintText: fieldHint,
                  hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                  filled: true,
                  fillColor: NgamSurfaceTokens.subCardBg(isDark),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('common.cancel'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
            ),
            ElevatedButton(
              onPressed: () {
                if (tableCtrl.text.trim().isNotEmpty) {
                  _updatePosState(() => _tableNumber = tableCtrl.text.trim());
                }
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showDynamicScanner() async {
    final result = await DynamicPosScannerModal.show(
      context: context,
      currentSubtotal: _cartTotal,
      availableProducts: _allProducts,
      currentMember: _selectedMember,
    );

    if (result == null || !mounted) return;

    switch (result.type) {
      case DynamicScanType.member:
        _updatePosState(() {
          _selectedMember = result.member;
          _customerController.text = '${result.member!.name} (${result.member!.phone})';
        });
        showGlassToast(
          context,
          'Ahli Dipautkan: ${result.member!.name} [${result.member!.tierBadge}]',
          customColor: const Color(0xFF00C853),
        );
        break;

      case DynamicScanType.freeRewardItem:
        final rewardProd = result.rewardProduct ??
            ProductModel(
              id: 'reward-${DateTime.now().millisecondsSinceEpoch}',
              name: result.rewardItemName ?? 'Ganjaran Percuma',
              itemType: 'product',
              price: 0.0,
            );

        _updatePosState(() {
          _cart.add(CartItem(
            product: rewardProd,
            quantity: 1,
            isReward: true,
            rewardDescription: 'Penebusan Ganjaran: ${result.rewardItemName}',
          ));
        });
        showGlassToast(
          context,
          result.message,
          customColor: const Color(0xFFFF9800),
        );
        break;

      case DynamicScanType.voucherDiscount:
        _updatePosState(() {
          _appliedVoucherCode = result.voucherCode;
          _voucherDiscount = result.discountAmount;
          _voucherId = result.voucherId;
        });
        showGlassToast(
          context,
          result.message,
          customColor: const Color(0xFF00C853),
        );
        break;
    }
  }

  void _showVoucherDialog() => _showDynamicScanner();

  void _openCartSheet() {
    ModalSheet.show(
      context: context,
      initialChildSize: 0.85,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      builder: (ctx, scrollController) {
        _cartSheetContext = ctx;
        return ValueListenableBuilder<int>(
          valueListenable: _cartUiRevision,
          builder: (sheetCtx, _, __) {
            final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
            return Column(
              children: [
                _buildOrderModeHeader(
                  isModalSheet: true,
                  onCloseSheet: () => Navigator.of(sheetCtx).pop(),
                ),
                _buildCustomerBar(),
                Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),
                Expanded(
                  child: _buildCartContent(scrollController: scrollController),
                ),
                _buildCartFooter(),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      _cartSheetContext = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Never use maxWidth > maxHeight here: when the mobile soft keyboard opens,
        // maxHeight shrinks below maxWidth on portrait phones and falsely triggers
        // the desktop side-by-side cart/payment panel.
        final isWide = constraints.maxWidth >= 680;

        if (isWide) {
          final double cartWidth = constraints.maxWidth >= 1100
              ? 380.0
              : (constraints.maxWidth >= 900
                  ? 350.0
                  : (constraints.maxWidth * 0.38).clamp(260.0, 330.0));
          return Row(
            children: [
              Expanded(flex: 3, child: _buildProductGrid()),
              const SizedBox(width: 16),
              SizedBox(
                width: cartWidth,
                child: _buildCart(),
              ),
            ],
          );
        }

        final safeBottom = MediaQuery.paddingOf(context).bottom.clamp(0.0, 60.0);
        final bottomClearance =
            (safeBottom > 0 ? safeBottom * 0.35 : 4.0) + 64.0;
        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildProductGrid(),
              if (_cart.isNotEmpty)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, bottomClearance),
                    child: RepaintBoundary(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openCartSheet,
                        child: _buildCartBadge(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProductGrid() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search bar + Quick Member/Voucher QR Scanner button
        Row(
          children: [
            Expanded(
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                    color: NgamSurfaceTokens.border(isDark),
                    width: 1.0,
                  ),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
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
                        controller: _searchController,
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: 'pos.search_product'.tr(),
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
            const SizedBox(width: 8),
            Tooltip(
              message: 'loyalty.scan_customer_qr_btn'.tr(),
              child: Material(
                color: _selectedMember != null
                    ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.14)
                    : NgamSurfaceTokens.cardBg(isDark),
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  onTap: _showDynamicScanner,
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: _selectedMember != null
                            ? const Color(0xFF10B981)
                            : const Color(0xFF42A5F5).withValues(alpha: 0.45),
                        width: 1.1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedQrCode,
                          color: _selectedMember != null
                              ? const Color(0xFF10B981)
                              : const Color(0xFF42A5F5),
                          size: 20,
                        ),
                        if (_selectedMember != null) ...[
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 72),
                            child: Text(
                              _selectedMember!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Enterprise POS Utility Bar (Hold Tabs, Recent/Void, Reprint, Auto-Print)
        _buildEnterpriseUtilityBar(),

        // Offline Queue Sync Banner (when offline orders exist)
        _buildOfflineQueueBanner(),

        // Stock Alert Banner if any products are out of stock or low stock
        _buildStockAlertBanner(),

        // Category chips
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: _categories
                .map((cat) => _buildCategoryChip(cat))
                .toList(),
          ),
        ),
        const SizedBox(height: 16),

        // Grid
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFF42A5F5),
                  ),
                )
              : _filteredProducts.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 300,
                          child: Center(
                            child: Text(
                              'No products found',
                              style: TextStyle(
                                color: NgamSurfaceTokens.textMuted(isDark),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : GridView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 120),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 175,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 1.05,
                      ),
                      itemCount: _filteredProducts.length,
                      itemBuilder: (context, i) =>
                          _buildProductCard(_filteredProducts[i]),
                    ),
        ),
      ],
    );
  }

  Widget _buildEnterpriseUtilityBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // 1. Open Tabs / Held Orders Button
            InkWell(
              onTap: _showHeldOrdersDialog,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: _heldOrders.isNotEmpty
                      ? Colors.amber.withValues(alpha: 0.16)
                      : NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _heldOrders.isNotEmpty
                        ? amberAccent.withValues(alpha: 0.45)
                        : NgamSurfaceTokens.border(isDark),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedPauseCircle,
                      size: 15,
                      color: _heldOrders.isNotEmpty
                          ? amberAccent
                          : NgamSurfaceTokens.iconMuted(isDark),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Tab Ditahan (${_heldOrders.length})',
                      style: TextStyle(
                        color: _heldOrders.isNotEmpty
                            ? amberAccent
                            : NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),

            // 2. Recent Orders & Void/Refund (Manager PIN)
            InkWell(
              onTap: _showRecentOrdersAndVoidDialog,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const HugeIcon(icon: HugeIcons.strokeRoundedClock01, size: 15, color: Color(0xFF42A5F5)),
                    const SizedBox(width: 6),
                    Text(
                      'Sejarah & Void/Refund',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),

            // 3. Reprint Last Receipt
            if (_lastCompletedReceipt != null) ...[
              InkWell(
                onTap: () => PosQuickThermalReceiptModal.show(context, _lastCompletedReceipt!),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedPrinter, size: 15, color: blueAccent),
                      const SizedBox(width: 6),
                      Text(
                        'Cetak Resit Terakhir',
                        style: TextStyle(
                          color: blueAccent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],

            // 4. Auto-Print Thermal Receipt Toggle
            InkWell(
              onTap: () {
                setState(() => _autoPrintReceipt = !_autoPrintReceipt);
                showGlassToast(
                  context,
                  _autoPrintReceipt
                      ? 'Auto-Cetak Resit Thermal DIAKTIFKAN setiap kali bayaran selesai.'
                      : 'Auto-Cetak Resit Thermal DIMATIKAN.',
                  customColor: _autoPrintReceipt ? const Color(0xFF00C853) : NgamSurfaceTokens.textMuted(isDark),
                );
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: _autoPrintReceipt
                      ? const Color(0xFF00C853).withValues(alpha: 0.15)
                      : NgamSurfaceTokens.cardBg(isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _autoPrintReceipt
                        ? greenAccent.withValues(alpha: 0.4)
                        : NgamSurfaceTokens.border(isDark),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HugeIcon(
                      icon: _autoPrintReceipt
                          ? HugeIcons.strokeRoundedCheckmarkCircle02
                          : HugeIcons.strokeRoundedPrinter,
                      size: 14,
                      color: _autoPrintReceipt
                          ? greenAccent
                          : NgamSurfaceTokens.iconMuted(isDark),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Auto-Cetak: ${_autoPrintReceipt ? "ON" : "OFF"}',
                      style: TextStyle(
                        color: _autoPrintReceipt
                            ? greenAccent
                            : NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineQueueBanner() {
    if (_offlineQueueCount <= 0) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedCloudUpload, color: blueAccent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Mod Luar Talian: $_offlineQueueCount pesanan disimpan di peranti menunggu penyelarasan.',
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _isSyncingOffline ? null : () => _syncOfflineQueue(silent: false),
            icon: _isSyncingOffline
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF42A5F5)),
                  )
                : HugeIcon(icon: HugeIcons.strokeRoundedRefresh, size: 15, color: blueAccent),
            label: Text(
              _isSyncingOffline ? 'Menyelaras...' : 'Sync Sekarang',
              style: TextStyle(color: blueAccent, fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStockAlertBanner() {
    final alertItems = _allProducts
        .where((p) => p.isProduct && p.trackInventory && (p.isLowStock || p.isOutOfStock))
        .toList();

    if (alertItems.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final warningText = NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark);
    final outOfStockCount = alertItems.where((p) => p.isOutOfStock).length;
    final lowStockCount = alertItems.where((p) => p.isLowStock).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFF9800).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFF9800).withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedAlert02, color: warningText, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Perhatian: ${outOfStockCount > 0 ? "$outOfStockCount habis stok, " : ""}$lowStockCount item stok rendah.',
              style: TextStyle(
                color: warningText,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: () => _showLowStockReviewSheet(alertItems),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFF9800).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Semak', style: TextStyle(color: warningText, fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 2),
                  HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01, color: warningText, size: 9),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showLowStockReviewSheet(List<ProductModel> alertItems) {
    showGlassModalBottomSheet(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final warningText = NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          constraints: const BoxConstraints(maxHeight: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedPackage, color: warningText, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Senarai Amaran Stok & Inventori',
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedCancel01,
                      color: NgamSurfaceTokens.iconMuted(isDark),
                      size: 20,
                    ),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Item di bawah memerlukan penambahan stok segera untuk mengelakkan gangguan jualan.',
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.separated(
                  itemCount: alertItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, idx) {
                    final item = alertItems[idx];
                    final isOut = item.isOutOfStock;
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isOut
                              ? Colors.redAccent.withValues(alpha: 0.3)
                              : const Color(0xFFFF9800).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: (isOut ? Colors.redAccent : const Color(0xFFFF9800)).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: HugeIcon(
                              icon: isOut ? HugeIcons.strokeRoundedUnavailable : HugeIcons.strokeRoundedAlert02,
                              color: isOut ? Colors.redAccent : warningText,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'RM ${item.price.toStringAsFixed(2)} · Had Minima: ${item.lowStockThreshold} ${item.unit}',
                                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: (isOut ? Colors.redAccent : const Color(0xFFFF9800)).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isOut ? '0 (HABIS)' : '${item.stock} ${item.unit}',
                              style: TextStyle(
                                color: isOut ? Colors.redAccent : warningText,
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCategoryChip(String cat) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = _selectedCategory == cat;
    return GestureDetector(
      onTap: () {
        setState(() => _selectedCategory = cat);
        _applyFilter();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF42A5F5)
              : NgamSurfaceTokens.cardBg(isDark),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? const Color(0xFF42A5F5)
                : NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: Text(
          cat,
          style: TextStyle(
            color: selected ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final lowStockAccent = isDark ? const Color(0xFFFF9800) : const Color(0xFFB45309);
    final inCart = _cart
        .where((i) => i.product.id == product.id)
        .map((i) => i.quantity)
        .firstOrNull;

    final hasImage = product.imageUrl != null && product.imageUrl!.trim().isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _addToCart(product),
        onLongPress: () => _customizeCartItem(product),
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: inCart != null
                ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.14 : 0.10)
                : NgamSurfaceTokens.cardBg(isDark),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: inCart != null
                  ? const Color(0xFF42A5F5)
                  : NgamSurfaceTokens.border(isDark),
              width: inCart != null ? 1.5 : 1.0,
            ),
            boxShadow: inCart != null
                ? [
                    BoxShadow(
                      color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : (isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.045),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ]),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Stack(
              children: [
                if (hasImage) ...[
                  // Card with Image
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Image
                      Expanded(
                        flex: 5,
                        child: SizedBox(
                          width: double.infinity,
                          child: NgamNetworkImage(
                            imageUrl: product.imageUrl!,
                            cacheWidth: 480,
                            fit: BoxFit.cover,
                            preserveTransparentCutout: true,
                            errorBuilder: (_) => Center(
                              child: HugeIcon(
                                icon: HugeIcons.strokeRoundedPackage,
                                color: NgamSurfaceTokens.iconMuted(isDark),
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Bottom Details
                      Expanded(
                        flex: 4,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                product.name,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            product.formattedMinPrice,
                                            maxLines: 1,
                                            style: TextStyle(
                                              color: blueAccent,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (product.isProduct && product.trackInventory)
                                          Text(
                                            product.isOutOfStock ? 'Habis stok' : '${product.effectiveTotalStock} dlm stok',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: product.isOutOfStock
                                                  ? Colors.redAccent
                                                  : (product.isLowStock
                                                      ? lowStockAccent
                                                      : NgamSurfaceTokens.textMuted(isDark)),
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.all(2.5),
                                    decoration: BoxDecoration(
                                      color: inCart != null
                                          ? const Color(0xFF42A5F5)
                                          : const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    child: HugeIcon(
                                      icon: inCart != null ? HugeIcons.strokeRoundedTick01 : HugeIcons.strokeRoundedAdd01,
                                      size: 13,
                                      color: inCart != null ? Colors.white : const Color(0xFF42A5F5),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  // Card without Image (Clean, compact POS tile)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header row: category pill or icon
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (product.category != null && product.category!.trim().isNotEmpty)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    product.category!,
                                    style: TextStyle(
                                      color: blueAccent,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.subCardBg(isDark),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: HugeIcon(
                                  icon: HugeIcons.strokeRoundedStore01,
                                  size: 14,
                                  color: NgamSurfaceTokens.iconMuted(isDark),
                                ),
                              ),
                            const SizedBox(width: 24), // Leave space for cart badge if inCart
                          ],
                        ),
                        // Middle: Product Name (occupies remaining height cleanly)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              product.name,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                height: 1.25,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        // Bottom row: Price and Add button
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      product.formattedMinPrice,
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: blueAccent,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (product.isProduct && product.trackInventory)
                                    Text(
                                      product.isOutOfStock
                                          ? 'Habis stok'
                                          : (product.isLowStock
                                              ? 'Tinggal ${product.effectiveTotalStock} ${product.unit}'
                                              : 'Baki: ${product.effectiveTotalStock} ${product.unit}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: product.isOutOfStock
                                            ? Colors.redAccent
                                            : (product.isLowStock
                                                ? lowStockAccent
                                                : NgamSurfaceTokens.textMuted(isDark)),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: inCart != null
                                    ? const Color(0xFF42A5F5)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                shape: BoxShape.circle,
                              ),
                              child: HugeIcon(
                                icon: inCart != null ? HugeIcons.strokeRoundedTick01 : HugeIcons.strokeRoundedAdd01,
                                size: 15,
                                color: inCart != null ? Colors.white : NgamSurfaceTokens.iconMuted(isDark),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // Out of stock dark tint overlay
                if (product.isProduct && product.trackInventory && product.isOutOfStock)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                  ),

                // Out of Stock Badge at Top-Left
                if (product.isProduct && product.trackInventory && product.isOutOfStock)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.redAccent.withValues(alpha: 0.4),
                            blurRadius: 5,
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HugeIcon(icon: HugeIcons.strokeRoundedUnavailable, size: 9, color: Colors.white),
                          SizedBox(width: 3),
                          Text(
                            'HABIS STOK',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                // Low Stock Badge at Top-Left
                else if (product.isProduct && product.trackInventory && product.isLowStock)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF9800).withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF9800).withValues(alpha: 0.35),
                            blurRadius: 5,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedAlert02, size: 9, color: Colors.white),
                          const SizedBox(width: 3),
                          Text(
                            'Tinggal ${product.stock}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // In-Cart Badge at Top-Right
                if (inCart != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF42A5F5),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF42A5F5).withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: Text(
                        '$inCart',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCart() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.cardBg(isDark),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: NgamSurfaceTokens.border(isDark),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              // 1. Order Type Switcher & Ticket Header
              _buildOrderModeHeader(),

              // 2. Customer VIP / Walk-in Bar
              _buildCustomerBar(),

              Divider(
                height: 1,
                color: NgamSurfaceTokens.divider(isDark),
              ),

              // 3. Cart Items (Scrollable)
              Expanded(child: _buildCartContent()),

              // 4. Enterprise Breakdown, Fast Cash Chips & Emerald Pay Button
              _buildCartFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderModeHeader({
    bool isModalSheet = false,
    VoidCallback? onCloseSheet,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);

    return Container(
      padding: EdgeInsets.fromLTRB(
        isModalSheet ? 4 : 14,
        isModalSheet ? 4 : 14,
        isModalSheet ? 4 : 14,
        10,
      ),
      decoration: BoxDecoration(
        color: isModalSheet
            ? Colors.transparent
            : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.03, lightAlpha: 0.025),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Segmented order type switcher
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.subCardBg(isDark),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                  ),
                  child: Row(
                    children: [
                      _orderTypeChip('dine_in', _orderTypeLabel('dine_in'), _orderTypeIcon('dine_in')),
                      _orderTypeChip('takeaway', _orderTypeLabel('takeaway'), _orderTypeIcon('takeaway')),
                      _orderTypeChip('delivery', _orderTypeLabel('delivery'), _orderTypeIcon('delivery')),
                    ],
                  ),
                ),
              ),
              if (isModalSheet && onCloseSheet != null) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCloseSheet,
                  child: Tooltip(
                    message: 'pos.close_sheet'.tr(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: NgamSurfaceTokens.border(isDark),
                        ),
                      ),
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        color: NgamSurfaceTokens.iconMuted(isDark),
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),

          // Sub-bar: Ticket No, Table / Station / Mode Pill, Clear
          Row(
            children: [
              // Ticket Tag (Official NP reference)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.subCardBg(isDark),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _activeTicketRef,
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Table/Station or Pickup/Delivery Pill
              if (_orderType == 'dine_in')
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _showTableNumberDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(icon: _stationIcon, color: blueAccent, size: 13),
                        const SizedBox(width: 4),
                        Text(
                          _stationChipLabel(_tableNumber),
                          style: TextStyle(
                            color: blueAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 3),
                        HugeIcon(icon: HugeIcons.strokeRoundedPencilEdit02, color: blueAccent, size: 10),
                      ],
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: amberAccent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    _orderType == 'takeaway'
                        ? (_isFnb ? 'pos.type_takeaway_badge'.tr() : 'pos.type_pickup_badge'.tr())
                        : (_isFnb ? 'pos.type_delivery_badge'.tr() : 'pos.type_delivery_general_badge'.tr()),
                    style: TextStyle(
                      color: amberAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

              const Spacer(),

              // Hold Order (Tahan Bil) button
              if (_cart.isNotEmpty) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _holdCurrentOrder,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: amberAccent.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(icon: HugeIcons.strokeRoundedPause, size: 12, color: amberAccent),
                        const SizedBox(width: 3),
                        Text(
                          'pos.hold_bill'.tr(),
                          style: TextStyle(
                            color: amberAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (_heldOrders.isNotEmpty) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _showHeldOrdersDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: amberAccent.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      'pos.held_tab_short'.tr(args: [_heldOrders.length.toString()]),
                      style: TextStyle(
                        color: amberAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],

              // Clear button
              if (_cart.isNotEmpty)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _updatePosState(() {
                      _cart = [];
                      _appliedVoucherCode = null;
                      _voucherDiscount = 0.0;
                      _voucherId = null;
                      _manualDiscount = 0.0;
                      _manualDiscountLabel = null;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.25)),
                    ),
                    child: Text(
                      'pos.clear_cart_btn'.tr(),
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _orderTypeChip(String type, String label, List<List<dynamic>> icon) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSel = _orderType == type;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _updatePosState(() => _orderType = type),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: isSel ? const Color(0xFF42A5F5) : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              HugeIcon(
                icon: icon,
                size: 13,
                color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 11.5,
                    fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amberAccent = isDark ? Colors.amber : const Color(0xFFB45309);
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);

    final hasCustomer = _customerController.text.trim().isNotEmpty || _selectedMember != null;
    final displayName = _selectedMember != null
        ? _selectedMember!.name
        : (_customerController.text.trim().isNotEmpty
            ? _customerController.text.trim()
            : 'pos.walkin_guest'.tr());

    final subtitle = _selectedMember != null
        ? 'pos.member_status_line'.tr(args: [
            _selectedMember!.tierBadge,
            _selectedMember!.stamps.toString(),
            _selectedMember!.totalStampsRequired.toString(),
            _selectedMember!.points.toString(),
          ])
        : (hasCustomer
            ? 'pos.customer_order_record'.tr()
            : 'pos.tap_or_scan_member'.tr());

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _selectedMember != null
            ? (_selectedMember!.isVip
                ? Colors.amber.withValues(alpha: 0.1)
                : const Color(0xFF00C853).withValues(alpha: 0.08))
            : (hasCustomer
                ? const Color(0xFF42A5F5).withValues(alpha: 0.08)
                : NgamSurfaceTokens.subCardBg(isDark)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _selectedMember != null
              ? (_selectedMember!.isVip ? amberAccent.withValues(alpha: 0.35) : greenAccent.withValues(alpha: 0.3))
              : (hasCustomer ? const Color(0xFF42A5F5).withValues(alpha: 0.25) : NgamSurfaceTokens.border(isDark)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _selectedMember != null
                  ? (_selectedMember!.isVip ? Colors.amber.withValues(alpha: 0.2) : const Color(0xFF00C853).withValues(alpha: 0.2))
                  : (hasCustomer
                      ? const Color(0xFF42A5F5).withValues(alpha: 0.2)
                      : NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.08, lightAlpha: 0.06)),
              shape: BoxShape.circle,
            ),
            child: HugeIcon(
              icon: _selectedMember != null ? HugeIcons.strokeRoundedSparkles : HugeIcons.strokeRoundedUser,
              size: 15,
              color: _selectedMember != null
                  ? (_selectedMember!.isVip ? amberAccent : greenAccent)
                  : (hasCustomer ? blueAccent : NgamSurfaceTokens.iconMuted(isDark)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _showCustomerDialog,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 12,
                      fontWeight: hasCustomer ? FontWeight.bold : FontWeight.normal,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: _selectedMember != null
                          ? (_selectedMember!.isVip ? amberAccent : greenAccent)
                          : (hasCustomer ? blueAccent : NgamSurfaceTokens.textMuted(isDark)),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Dynamic Scanner Quick Action
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showDynamicScanner,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF00C853),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00C853).withValues(alpha: 0.25),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const HugeIcon(icon: HugeIcons.strokeRoundedQrCode01, size: 13, color: Colors.black),
                  const SizedBox(width: 4),
                  Text(
                    'pos.smart_scan'.tr(),
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (hasCustomer) ...[
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _updatePosState(() {
                _customerController.clear();
                _selectedMember = null;
              }),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedCancel01,
                  size: 16,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCartContent({ScrollController? scrollController}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_cart.isEmpty) {
      return ListView(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 28),
          Center(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                shape: BoxShape.circle,
              ),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedShoppingCart02,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 36,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _isFnb ? 'pos.cart_empty'.tr() : 'pos.cart_empty_general'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'pos.cart_empty_sub'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: NgamSurfaceTokens.textMuted(isDark),
              fontSize: 11.5,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      itemCount: _cart.length,
      separatorBuilder: (_, __) =>
          Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
      itemBuilder: (_, i) => _buildCartRow(_cart[i]),
    );
  }

  Widget _buildCartRow(CartItem item) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final rewardAccent = NgamSurfaceTokens.readableAccent(const Color(0xFFFFB74D), isDark);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Product name and unit price
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (item.isReward) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF9800).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFF9800).withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          'pos.reward_badge'.tr(),
                          style: TextStyle(
                            color: rewardAccent,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        item.product.name,
                        style: TextStyle(
                          color: item.isReward ? rewardAccent : NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (item.hasCustomizations) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.customizationSummary,
                    style: TextStyle(
                      color: blueAccent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.isReward
                            ? 'pos.reward_redemption_free'.tr()
                            : 'RM ${item.unitPriceWithAddons.toStringAsFixed(2)} / unit',
                        style: TextStyle(
                          color: item.isReward ? rewardAccent : NgamSurfaceTokens.textMuted(isDark),
                          fontSize: 11,
                          fontFamily: item.isReward ? null : 'monospace',
                          fontWeight: item.isReward ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                    if (!item.isReward) ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _customizeCartItem(item.product, existingItem: item),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.subCardBg(isDark),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              HugeIcon(icon: HugeIcons.strokeRoundedFilterHorizontal, size: 10, color: blueAccent),
                              const SizedBox(width: 3),
                              Text(
                                item.hasCustomizations
                                    ? 'pos.edit_options'.tr()
                                    : 'pos.add_variant_note'.tr(),
                                style: TextStyle(
                                  color: blueAccent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          // Stepper [-] count [+]
          Row(
            children: [
              _cartBtn(
                HugeIcons.strokeRoundedRemove01,
                () => _removeFromCart(item),
              ),
              Container(
                constraints: const BoxConstraints(minWidth: 26),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '${item.quantity}',
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              _cartBtn(
                HugeIcons.strokeRoundedAdd01,
                () {
                  if (item.product.isProduct &&
                      item.product.trackInventory &&
                      item.quantity >= item.product.stock) {
                    showGlassToast(
                      context,
                      'pos.max_stock_reached'.tr(args: [
                        item.product.stock.toString(),
                        item.product.unit,
                      ]),
                      isError: true,
                    );
                    return;
                  }
                  _updatePosState(() => item.quantity++);
                },
              ),
            ],
          ),
          const SizedBox(width: 10),

          // Line subtotal
          Text(
            item.isReward ? 'RM 0.00' : 'RM ${item.subtotal.toStringAsFixed(2)}',
            style: TextStyle(
              color: item.isReward ? rewardAccent : NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
              fontFamily: 'monospace',
            ),
          ),

          const SizedBox(width: 2),
          // Delete icon
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _deleteFromCart(item),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCancel01,
                color: NgamSurfaceTokens.iconMuted(isDark),
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartBtn(List<List<dynamic>> icon, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.subCardBg(isDark),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: NgamSurfaceTokens.border(isDark),
          ),
        ),
        child: HugeIcon(icon: icon, color: NgamSurfaceTokens.textPrimary(isDark), size: 15),
      ),
    );
  }

  Widget _buildCartFooter() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final greenAccent = isDark ? const Color(0xFF00C853) : const Color(0xFF059669);
    final blueAccent = isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0);
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
    final itemCountLabel = _cartCount == 1
        ? 'pos.cart_badge_item_singular'.tr(args: [_cartCount.toString()])
        : 'pos.cart_badge_item_plural'.tr(args: [_cartCount.toString()]);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.03, lightAlpha: 0.02),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
        border: Border(
          top: BorderSide(
            color: NgamSurfaceTokens.divider(isDark),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Financial Breakdown (Subtotal, Voucher, Rounding, Grand Total)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.subCardBg(isDark),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
            ),
            child: Column(
              children: [
                // Subtotal
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${'pos.subtotal'.tr()} ($itemCountLabel)',
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                    ),
                    Text(
                      fmt.format(_cartTotal),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontFamily: 'monospace'),
                    ),
                  ],
                ),
                const SizedBox(height: 5),

                // Voucher Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'pos.voucher_promo_label'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                    ),
                    if (_appliedVoucherCode != null && _voucherDiscount > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '-RM ${_voucherDiscount.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: greenAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _updatePosState(() {
                                _appliedVoucherCode = null;
                                _voucherDiscount = 0.0;
                                _voucherId = null;
                              });
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: HugeIcon(icon: HugeIcons.strokeRoundedCancelCircle, size: 14, color: Colors.redAccent),
                            ),
                          ),
                        ],
                      )
                    else
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _showVoucherDialog,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                          child: Text(
                            'pos.redeem_code_btn'.tr(),
                            style: TextStyle(
                              color: blueAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 5),

                // Manual / Staff Discount Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _manualDiscountLabel != null
                            ? 'pos.manual_discount_applied'.tr(args: [_manualDiscountLabel!])
                            : 'pos.manual_discount_label'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_manualDiscount > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '-RM ${_manualDiscount.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: greenAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _updatePosState(() {
                                _manualDiscount = 0.0;
                                _manualDiscountLabel = null;
                              });
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: HugeIcon(icon: HugeIcons.strokeRoundedCancelCircle, size: 14, color: Colors.redAccent),
                            ),
                          ),
                        ],
                      )
                    else
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _showManualDiscountDialog,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                          child: Text(
                            'pos.add_discount_btn'.tr(),
                            style: TextStyle(
                              color: blueAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                // Rounding row (if non-zero)
                if (_roundingAmount.abs() > 0.001) ...[
                  const SizedBox(height: 5),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'pos.rounding_5sen'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                      ),
                      Text(
                        '${_roundingAmount >= 0 ? '+' : ''}RM ${_roundingAmount.toStringAsFixed(2)}',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ],

                Divider(color: NgamSurfaceTokens.divider(isDark), height: 16),

                // Grand Total
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'pos.grand_total_upper'.tr(),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          'pos.including_sst'.tr(),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      fmt.format(_grandTotal),
                      style: TextStyle(
                        color: greenAccent,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. Fast Cash Tender Chips (1-Click Drawer Open)
          if (_cart.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'pos.fast_cash_header'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                  Text(
                    'pos.one_click_settle'.tr(),
                    style: TextStyle(
                      color: greenAccent.withValues(alpha: 0.9),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _quickCashOptions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final opt = _quickCashOptions[i];
                  final isExact = (opt - _grandTotal).abs() < 0.01;
                  return InkWell(
                    onTap: () => _handleQuickCash(opt),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isExact
                            ? const Color(0xFF00C853).withValues(alpha: isDark ? 0.18 : 0.14)
                            : NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isExact
                              ? greenAccent.withValues(alpha: 0.45)
                              : NgamSurfaceTokens.border(isDark),
                        ),
                      ),
                      child: Text(
                        isExact
                            ? 'pos.exact_cash_chip'.tr(args: [opt.toStringAsFixed(2)])
                            : 'RM ${opt.toStringAsFixed(0)}',
                        style: TextStyle(
                          color: isExact ? greenAccent : NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
          ],

          // 3. Primary Pay Button (Emerald Green #00C853 Corporate)
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _cart.isEmpty
                  ? null
                  : () => _openPaymentTerminal(initialStep: TerminalStep.chooseMethod),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C853),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFF00C853).withValues(alpha: 0.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 3,
                shadowColor: const Color(0xFF00C853).withValues(alpha: 0.35),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const HugeIcon(icon: HugeIcons.strokeRoundedCreditCard, color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'pos.pay_now_btn'.tr(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          _cart.isEmpty
                              ? 'pos.select_product_first'.tr()
                              : 'pos.choose_payment_method'.tr(),
                          style: TextStyle(
                            fontSize: 9.5,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      fmt.format(_grandTotal),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // 4. Bar Pintasan Kaedah Bayaran (Quick Payment Methods Bar)
          Row(
            children: [
              if (ChipPaymentService.onlinePaymentEnabled) ...[
                _quickMethodBtn(
                  'DuitNow',
                  HugeIcons.strokeRoundedQrCode,
                  _cart.isEmpty ? null : () => _openPaymentTerminal(initialStep: TerminalStep.showQr),
                ),
                const SizedBox(width: 6),
              ],
              _quickMethodBtn(
                'pos.quick_cash'.tr(),
                HugeIcons.strokeRoundedMoney03,
                _cart.isEmpty ? null : () => _openPaymentTerminal(initialStep: TerminalStep.cashTender),
              ),
              const SizedBox(width: 6),
              _quickMethodBtn(
                'pos.quick_split'.tr(),
                HugeIcons.strokeRoundedRoute01,
                _cart.isEmpty ? null : _checkout,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickMethodBtn(String label, List<List<dynamic>> icon, VoidCallback? onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: SizedBox(
        height: 36,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            foregroundColor: NgamSurfaceTokens.textSecondary(isDark),
            side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              HugeIcon(icon: icon, size: 12, color: const Color(0xFF42A5F5)),
              const SizedBox(width: 3),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCartBadge() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fmt = NumberFormat.currency(locale: 'ms_MY', symbol: 'RM ');
    final itemCountText = _cartCount == 1
        ? 'pos.cart_badge_item_singular'.tr(args: [_cartCount.toString()])
        : 'pos.cart_badge_item_plural'.tr(args: [_cartCount.toString()]);
    final modeLabel = _orderTypeLabel(_orderType);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      const Color(0xFF42A5F5).withValues(alpha: 0.42),
                      const Color(0xFF1E88E5).withValues(alpha: 0.34),
                      const Color(0xFF1565C0).withValues(alpha: 0.48),
                    ]
                  : [
                      const Color(0xFF2196F3).withValues(alpha: 0.92),
                      const Color(0xFF1E88E5).withValues(alpha: 0.90),
                      const Color(0xFF1565C0).withValues(alpha: 0.95),
                    ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFF90CAF9).withValues(alpha: isDark ? 0.55 : 0.65),
              width: 1.25,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E88E5).withValues(alpha: isDark ? 0.32 : 0.28),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF64B5F6).withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                child: const HugeIcon(icon: HugeIcons.strokeRoundedShoppingCart01,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$itemCountText • $modeLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                  ),
                ),
                child: Text(
                  fmt.format(_grandTotal),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 14.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const HugeIcon(icon: HugeIcons.strokeRoundedArrowUp01,
                color: Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
