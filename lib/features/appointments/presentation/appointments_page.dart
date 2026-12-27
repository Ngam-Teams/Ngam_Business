import 'package:easy_localization/easy_localization.dart';
import 'package:hugeicons/hugeicons.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../widgets/skeleton_box.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import '../../../core/services/audit_service.dart';
import '../../../core/utils/ngam_ref.dart';
import '../../../widgets/glass_toast.dart';
import '../../../shared/widgets/unified_block_dates_sheet.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/stay_profile_config.dart';
import '../../pos/presentation/widgets/payment_terminal_modal.dart';
import '../../orders/presentation/widgets/order_pickup_qr_scanner_screen.dart';
import '../../inbox/data/merchant_dispute_service.dart';
import '../../inbox/presentation/merchant_dispute_room_page.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import 'widgets/merchant_pet_care_card.dart';

// ============================================================
// AppointmentsPage — Merchant Booking & Schedule Management
// ============================================================

enum AppointmentStatus { pending, confirmed, inProgress, completed, cancelled, disputed }

class AppointmentsPage extends StatefulWidget {
  final bool isEmbedded;
  final ValueChanged<int>? onActiveCountChanged;
  const AppointmentsPage({
    super.key,
    this.isEmbedded = false,
    this.onActiveCountChanged,
  });

  @override
  State<AppointmentsPage> createState() => _AppointmentsPageState();
}

class _AppointmentsPageState extends State<AppointmentsPage> with WidgetsBindingObserver {
  int _selectedFilterIndex = 0;
  List<String> get _filters => [
        'Semua',
        'Menunggu',
        'Disahkan',
        'Selesai',
        'stay_mgmt.filter_cancelled'.tr(),
      ];

  bool get _isStayBusiness {
    final p = BusinessService.cachedProfile;
    if (p != null) {
      final cfg = StayProfileConfig.resolve(
        businessType: p['business_type']?.toString(),
        categoryGroup: p['category_group']?.toString(),
        bookingMode: p['booking_mode']?.toString(),
        industry: p['business_industry']?.toString(),
      );
      if (cfg != null) return true;
    }
    return _appointments.any(_isStayAppt);
  }

  bool _isStayAppt(Map<String, dynamic> appt) {
    final rawMeta = appt['raw_meta'];
    if (rawMeta is! Map) return false;
    final bt = (rawMeta['booking_type'] ?? '').toString().toLowerCase().trim();
    if (bt == 'hospitality' || bt == 'pethotel') return true;
    if ((rawMeta['room_id'] ?? '').toString().trim().isNotEmpty ||
        (rawMeta['room_name'] ?? '').toString().trim().isNotEmpty ||
        (rawMeta['check_out_date'] ?? '').toString().trim().isNotEmpty ||
        (rawMeta['stay_kind'] ?? '').toString().trim().isNotEmpty) {
      return true;
    }
    final n = int.tryParse((rawMeta['nights_count'] ?? '').toString()) ?? 0;
    return n > 0;
  }

  late List<Map<String, dynamic>> _appointments;
  StreamSubscription<List<Map<String, dynamic>>>? _bookingsSub;
  RealtimeChannel? _bookingsChannel;
  Timer? _periodicRefreshTimer;
  Timer? _debounceRefreshTimer;
  String? _businessId;
  Set<String> _knownBookingIds = {};
  bool _isFirstLoad = true;
  bool _isInitialLoading = true;
  int _lastReportedActiveCount = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    BusinessService.profileNotifier.addListener(_onProfileUpdated);
    _appointments = [];
    _subscribeToLiveBookings();
    _periodicRefreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _businessId != null && _businessId!.isNotEmpty) {
        _fetchBookingsHttp(silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _fetchBookingsHttp(silent: true);
    }
  }

  void _onProfileUpdated() {
    if (!mounted) return;
    final nextBizId = BusinessService.profileNotifier.value?['id']?.toString();
    if (nextBizId != null && nextBizId.isNotEmpty && nextBizId != _businessId) {
      _subscribeToLiveBookings();
    }
  }

  void _scheduleSilentHttpRefresh() {
    _debounceRefreshTimer?.cancel();
    _debounceRefreshTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _fetchBookingsHttp(silent: true);
    });
  }

  static bool _isBookingVisibleToMerchant(Map<String, dynamic> b, String bizId) {
    if ((b['business_id']?.toString() ?? '') != bizId) return false;
    final status = (b['status'] ?? '').toString().toLowerCase().trim();
    final meta = b['booking_metadata'] is Map ? b['booking_metadata'] as Map : const {};
    final payStatus = (meta['payment_status'] ?? '').toString().toLowerCase().trim();

    // PENTING: Jika tempahan sudah DIBAYAR (paid), SENTIASA paparkan kepada peniaga
    // walaupun status masih 'holding' (cth: webhook CHIP baru sahkan bayaran).
    if (payStatus == 'paid') return true;

    // Sembunyikan draf 'holding' yang belum selesai bayar
    if (status == 'holding') return false;
    if (payStatus == 'pending' && status == 'cancelled') return false;
    if (payStatus == 'pending') return false;
    return true;
  }

  void _applyRawBookings(List<Map<String, dynamic>> rawRows) {
    final bizId = _businessId;
    if (!mounted || bizId == null || bizId.isEmpty) return;

    final relevantBookings = rawRows
        .where((b) => _isBookingVisibleToMerchant(b, bizId))
        .toList();

    final liveList = relevantBookings.map((b) {
      final meta = b['booking_metadata'] is Map
          ? Map<String, dynamic>.from(b['booking_metadata'] as Map)
          : <String, dynamic>{};
      final rawStatus = (b['status'] as String? ?? 'pending').toLowerCase().trim();
      final String payStatus = (meta['payment_status']?.toString() ?? 'unpaid').toLowerCase().trim();
      final bool isPaidOnline = payStatus == 'paid';

      AppointmentStatus apptStatus;
      switch (rawStatus) {
        case 'confirmed':
          apptStatus = AppointmentStatus.confirmed;
          break;
        case 'in_progress':
        case 'preparing':
          apptStatus = AppointmentStatus.inProgress;
          break;
        case 'completed':
          apptStatus = AppointmentStatus.completed;
          break;
        case 'cancelled':
          apptStatus = AppointmentStatus.cancelled;
          break;
        case 'disputed':
          apptStatus = AppointmentStatus.disputed;
          break;
        case 'holding':
        case 'pending':
        default:
          apptStatus = AppointmentStatus.pending;
          break;
      }

      double price = 0.0;
      final rawPrice = (b['total_price'] ?? meta['total_price'] ?? '0').toString();
      price = double.tryParse(rawPrice.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;

      String serviceLabel = b['service_name']?.toString() ?? meta['category']?.toString() ?? 'Perkhidmatan';
      final rawAddons = meta['addons_list'];
      if (rawAddons is List && rawAddons.isNotEmpty) {
        final addonsStr = rawAddons.map((a) => a.toString()).join(', ');
        if (!serviceLabel.contains(addonsStr)) {
          serviceLabel = '$serviceLabel + $addonsStr';
        }
      }

      final List<String> noteParts = [];
      final String rawNotes = meta['notes']?.toString().trim() ?? '';
      if (rawNotes.isNotEmpty) {
        noteParts.add(rawNotes);
      }
      if (meta['estimated_duration_mins'] != null) {
        noteParts.add('Tempoh: ~${meta['estimated_duration_mins']} min');
      }
      if (meta['payment_method'] != null) {
        noteParts.add('Bayaran: ${meta['payment_method']}');
      }
      if (meta['cancellation_reason'] != null) {
        noteParts.add('Sebab Batal: ${meta['cancellation_reason']}');
      }

      final rawMetaBookingRef = (meta['booking_id'] ?? meta['short_ref'])?.toString().trim();
      final bookingCreatedDt = DateTime.tryParse((b['created_at'] ?? '').toString());
      final formattedBookingRef = (rawMetaBookingRef != null && NgamRef.isValid(rawMetaBookingRef))
          ? rawMetaBookingRef.toUpperCase()
          : NgamRef.booking(b['id']?.toString(), bookingCreatedDt);

      final rawCheckIn = (meta['check_in_date'] ?? b['booking_date'] ?? '').toString().trim();
      final rawCheckOut = (meta['check_out_date'] ?? '').toString().trim();
      final nightsMeta = int.tryParse((meta['nights_count'] ?? '').toString()) ?? 0;
      String formattedDateTime;
      if (rawCheckIn.isNotEmpty && (rawCheckOut.isNotEmpty || nightsMeta > 0)) {
        final inDt = DateTime.tryParse(rawCheckIn.length >= 10 ? rawCheckIn.substring(0, 10) : rawCheckIn);
        DateTime? outDt = rawCheckOut.isNotEmpty
            ? DateTime.tryParse(rawCheckOut.length >= 10 ? rawCheckOut.substring(0, 10) : rawCheckOut)
            : null;
        if (outDt == null && inDt != null && nightsMeta > 0) {
          outDt = inDt.add(Duration(days: nightsMeta));
        }
        if (inDt != null && outDt != null && outDt.isAfter(inDt)) {
          final effN = nightsMeta > 0 ? nightsMeta : outDt.difference(inDt).inDays;
          formattedDateTime =
              '${DateFormat('d MMM').format(inDt)} → ${DateFormat('d MMM').format(outDt)} (${'stay_mgmt.nights_unit'.tr(args: ['$effN'])})';
        } else {
          formattedDateTime = '$rawCheckIn, ${b['booking_time'] ?? ''}';
        }
      } else if (meta['time_range'] != null && meta['time_range'].toString().trim().isNotEmpty) {
        formattedDateTime = '${b['booking_date'] ?? 'Hari Ini'}, ${meta['time_range']}';
      } else {
        formattedDateTime = '${b['booking_date'] ?? 'Hari Ini'}, ${b['booking_time'] ?? ''}';
      }

      return {
        'db_id': b['id'],
        'customer_id': (b['customer_id'] ?? b['user_id'] ?? meta['customer_auth_id'] ?? meta['customer_id'] ?? meta['user_id'] ?? '').toString(),
        'id': formattedBookingRef,
        'customerName': b['customer_name'] ?? meta['customer_name'] ?? 'Pelanggan Ngam',
        'phone': (meta['phone'] != null && meta['phone'].toString().trim().isNotEmpty)
            ? meta['phone'].toString().trim()
            : '-',
        'service': serviceLabel,
        'dateTime': formattedDateTime,
        'raw_booking_date': b['booking_date']?.toString() ?? '',
        'staff': meta['room_name'] ?? meta['court_name'] ?? meta['provider_name'] ?? 'Staff',
        'price': price,
        'deposit': isPaidOnline ? price : 0.0,
        'payment_status': payStatus,
        'payment_method': meta['payment_method']?.toString() ?? 'Bayar Tunai di Kedai',
        'pax': b['pax'] ?? meta['pax'] ?? 1,
        'raw_meta': meta,
        'status': apptStatus,
        'notes': noteParts.isNotEmpty ? noteParts.join(' • ') : 'Tempahan melalui Aplikasi Ngam',
      };
    }).toList();

    final activeCount = liveList.where((a) {
      final st = a['status'] as AppointmentStatus;
      return st == AppointmentStatus.pending ||
          st == AppointmentStatus.confirmed ||
          st == AppointmentStatus.inProgress;
    }).length;

    setState(() {
      _appointments = liveList;
      _isInitialLoading = false;
    });

    if (widget.onActiveCountChanged != null && activeCount != _lastReportedActiveCount) {
      _lastReportedActiveCount = activeCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onActiveCountChanged?.call(activeCount);
      });
    }

    _checkForNewBookings(relevantBookings);
  }

  Future<void> _fetchBookingsHttp({bool silent = false}) async {
    try {
      String? bizId = _businessId;
      if (bizId == null || bizId.isEmpty) {
        final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
        bizId = profile?['id']?.toString();
        _businessId = bizId;
      }
      if (bizId == null || bizId.isEmpty) {
        if (mounted && !silent) setState(() => _isInitialLoading = false);
        return;
      }

      final rows = await Supabase.instance.client
          .from('bookings')
          .select('*')
          .eq('business_id', bizId)
          .order('created_at', ascending: false)
          .limit(150);

      final parsed = (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _applyRawBookings(parsed);
    } catch (e) {
      debugPrint('[AppointmentsPage] HTTP bookings fetch error: $e');
      if (mounted && _isInitialLoading) {
        setState(() => _isInitialLoading = false);
      }
    }
  }

  void _subscribeToLiveBookings() async {
    try {
      final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
      _businessId = profile?['id']?.toString();
      if (_businessId == null || _businessId!.isEmpty) {
        final liveProfile = await BusinessService().getBusinessProfile(forceRefresh: true);
        _businessId = liveProfile?['id']?.toString();
      }
      if (_businessId == null || _businessId!.isEmpty) {
        if (mounted) setState(() => _isInitialLoading = false);
        return;
      }

      // 1. Segera tarik data melalui HTTP REST API (dijamin muncul walaupun WebSocket tersekat!)
      await _fetchBookingsHttp(silent: false);
      if (!mounted) return;

      final bizId = _businessId!;

      // 2. Pasang saluran Postgres Changes Realtime (INSERT / UPDATE / DELETE)
      try {
        await _bookingsChannel?.unsubscribe();
        _bookingsChannel = Supabase.instance.client
            .channel('appointments_page_bookings_$bizId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'bookings',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'business_id',
                value: bizId,
              ),
              callback: (_) => _scheduleSilentHttpRefresh(),
            )
            .subscribe();
      } catch (e) {
        debugPrint('[AppointmentsPage] Realtime channel warning: $e');
      }

      // 3. Pasang Supabase Stream sebagai lapisan pendengar tambahan
      _bookingsSub?.cancel();
      _bookingsSub = Supabase.instance.client
          .from('bookings')
          .stream(primaryKey: ['id'])
          .eq('business_id', bizId)
          .order('created_at', ascending: false)
          .listen((data) {
        if (!mounted) return;
        _applyRawBookings(data);
      }, onError: (e) {
        debugPrint('[AppointmentsPage] Stream warning (HTTP fallback active): $e');
        if (mounted) {
          Future.delayed(const Duration(seconds: 6), () {
            if (mounted) _fetchBookingsHttp(silent: true);
          });
        }
      });
    } catch (e) {
      debugPrint('[AppointmentsPage] Error subscribing to bookings: $e');
      if (mounted) setState(() => _isInitialLoading = false);
    }
  }

  void _checkForNewBookings(List<Map<String, dynamic>> rawBookings) {
    final currentIds = rawBookings.map((b) => b['id'].toString()).toSet();
    if (_isFirstLoad) {
      _knownBookingIds = currentIds;
      _isFirstLoad = false;
      return;
    }

    final newlyAdded = currentIds.difference(_knownBookingIds);
    if (newlyAdded.isNotEmpty) {
      final hasNewPending = rawBookings.any((b) {
        final st = (b['status'] ?? '').toString().toLowerCase();
        final meta = b['booking_metadata'] is Map ? b['booking_metadata'] as Map : const {};
        final paySt = (meta['payment_status'] ?? '').toString().toLowerCase();
        return newlyAdded.contains(b['id'].toString()) &&
            (st.isEmpty || st == 'pending' || st == 'confirmed' || (st == 'holding' && paySt == 'paid'));
      });

      if (hasNewPending) {
        try {
          FlutterRingtonePlayer().playNotification();
        } catch (_) {}

        if (mounted) {
          showGlassToast(
            context,
            'Tempahan Baru Diterima!',
            type: GlassToastType.success,
            customIcon: HugeIcons.strokeRoundedCalendar03,
          );
        }
      }
    }
    _knownBookingIds = currentIds;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    BusinessService.profileNotifier.removeListener(_onProfileUpdated);
    _periodicRefreshTimer?.cancel();
    _debounceRefreshTimer?.cancel();
    _bookingsChannel?.unsubscribe();
    _bookingsSub?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> get _filteredAppointments {
    if (_selectedFilterIndex == 0) return _appointments;
    if (_selectedFilterIndex == 2) {
      return _appointments
          .where((a) =>
              a['status'] == AppointmentStatus.confirmed ||
              a['status'] == AppointmentStatus.inProgress)
          .toList();
    }
    if (_selectedFilterIndex == 4) {
      return _appointments
          .where((a) => a['status'] == AppointmentStatus.cancelled)
          .toList();
    }
    final targetStatus = _selectedFilterIndex == 1
        ? AppointmentStatus.pending
        : AppointmentStatus.completed;
    return _appointments.where((a) => a['status'] == targetStatus).toList();
  }

  void _callCustomer(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri.parse('tel:$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      if (mounted) showGlassToast(context, 'Could not launch phone dialer', isError: true);
    }
  }

  Future<void> _openDisputeRoomForAppointment(Map<String, dynamic> appt) async {
    final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
    final bizId = _businessId ?? profile?['id']?.toString() ?? '';
    final bizName = (profile?['business_name'] ?? 'Ngam Business').toString();
    final dbId = appt['db_id']?.toString();
    final bookingRef = appt['id']?.toString();

    final dispute = await MerchantDisputeService.fetchDisputeByBooking(
      bookingId: dbId,
      bookingRef: bookingRef,
    );
    if (!mounted) return;
    if (dispute != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MerchantDisputeRoomPage(
            initialDispute: dispute,
            businessName: bizName,
          ),
        ),
      );
      return;
    }
    if (bizId.isNotEmpty) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MerchantDisputesListPage(
            businessId: bizId,
            businessName: bizName,
          ),
        ),
      );
    }
  }

  String _appointmentStatusToDb(AppointmentStatus? status) {
    switch (status) {
      case AppointmentStatus.confirmed:
        return 'confirmed';
      case AppointmentStatus.inProgress:
        return 'in_progress';
      case AppointmentStatus.completed:
        return 'completed';
      case AppointmentStatus.cancelled:
        return 'cancelled';
      case AppointmentStatus.disputed:
        return 'disputed';
      case AppointmentStatus.pending:
      default:
        return 'pending';
    }
  }

  Future<void> _notifyCustomerBookingStatus(
    Map<String, dynamic> appt, {
    required String title,
    required String message,
  }) async {
    final custId = (appt['customer_id'] ?? '').toString().trim();
    if (custId.isEmpty) return;
    try {
      await Supabase.instance.client.from('notifications').insert({
        'user_id': custId,
        if (_businessId != null && _businessId!.isNotEmpty) 'business_id': _businessId,
        'title': title,
        'message': message,
        'type': 'tempahan',
      });
    } catch (_) {}
  }

  Future<void> _updateStatus(Map<String, dynamic> appt, AppointmentStatus newStatus) async {
    final oldStatus = appt['status'] as AppointmentStatus?;
    final oldStatusStr = _appointmentStatusToDb(oldStatus);
    final statusStr = _appointmentStatusToDb(newStatus);
    final bookingRef = (appt['id'] ?? '').toString();
    final isStay = _isStayAppt(appt);
    final bizName = (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();

    setState(() {
      appt['status'] = newStatus;
    });

    final dbId = appt['db_id'];
    if (dbId != null) {
      try {
        var query = Supabase.instance.client
            .from('bookings')
            .update({'status': statusStr})
            .eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;

        if (oldStatusStr != statusStr) {
          final changes = [
            AuditService.singleChange(
              field: 'status',
              from: oldStatusStr,
              to: statusStr,
            ),
          ];
          unawaited(AuditService.log(
            action: newStatus == AppointmentStatus.cancelled
                ? 'BOOKING_CANCELLED'
                : (newStatus == AppointmentStatus.disputed
                    ? 'BOOKING_DISPUTED'
                    : 'BOOKING_STATUS_UPDATED'),
            severity: (newStatus == AppointmentStatus.cancelled ||
                    newStatus == AppointmentStatus.disputed)
                ? 'warning'
                : 'info',
            targetType: 'booking',
            targetId: dbId.toString(),
            description: 'Tempahan $bookingRef: ${AuditService.summarizeChanges(changes)}.',
            metadata: {
              'target_label': bookingRef,
              'booking_ref': bookingRef,
              'changes': changes,
            },
          ));

          // Notify customer on status transition
          final String notifTitle;
          final String notifBody;
          if (newStatus == AppointmentStatus.confirmed) {
            notifTitle = 'Tempahan Disahkan • $bizName';
            notifBody = 'Tempahan $bookingRef (${appt['service']}) pada ${appt['dateTime']} telah disahkan.';
          } else if (newStatus == AppointmentStatus.inProgress) {
            notifTitle = 'Daftar Masuk Berjaya • $bizName';
            notifBody = 'Anda telah didaftar masuk untuk tempahan $bookingRef. Selamat menikmati penginapan/servis!';
          } else if (newStatus == AppointmentStatus.completed) {
            notifTitle = isStay ? 'Daftar Keluar Selesai • $bizName' : 'Tempahan Selesai • $bizName';
            notifBody = 'Tempahan $bookingRef di $bizName telah selesai. Terima kasih!';
          } else {
            notifTitle = 'Status Tempahan Dikemas Kini • $bizName';
            notifBody = 'Status tempahan $bookingRef kini: $statusStr.';
          }
          unawaited(_notifyCustomerBookingStatus(appt, title: notifTitle, message: notifBody));
        }
      } catch (e) {
        debugPrint('Error updating booking status: $e');
        if (mounted && oldStatus != null) {
          setState(() => appt['status'] = oldStatus);
          showGlassToast(context, 'Gagal mengemas kini status tempahan: $e', isError: true);
        }
        return;
      }
    }

    if (!mounted) return;
    if (newStatus == AppointmentStatus.inProgress) {
      showGlassToast(
        context,
        'stay_mgmt.checkin_success_toast'.tr(args: [bookingRef]),
        customColor: const Color(0xFF10B981),
      );
    } else if (newStatus == AppointmentStatus.completed && isStay) {
      showGlassToast(
        context,
        'stay_mgmt.checkout_success_toast'.tr(args: [bookingRef]),
        customColor: const Color(0xFF44CF6C),
      );
    } else {
      final statusLabel = newStatus == AppointmentStatus.confirmed
          ? 'Disahkan'
          : newStatus == AppointmentStatus.completed
              ? 'Selesai'
              : 'Dibatalkan';
      showGlassToast(context, 'Tempahan ${appt['id']} ditandakan sebagai $statusLabel');
    }
  }

  Future<void> _payAppointmentAtPos(Map<String, dynamic> appt) async {
    if (appt['payment_status'] == 'paid') {
      showGlassToast(context, 'Tempahan ini sudah dibayar penuh secara atas talian.');
      return;
    }
    final price = (appt['price'] as num?)?.toDouble() ?? 0.0;
    final deposit = (appt['deposit'] as num?)?.toDouble() ?? 0.0;
    final amount = (price - deposit).clamp(0.0, double.infinity);
    if (amount <= 0) {
      showGlassToast(context, 'Tiada baki bayaran tertunggak untuk tempahan ini.');
      return;
    }

    final result = await PaymentTerminalModal.show(
      context: context,
      amount: amount,
      orderTitle: 'Tempahan ${appt['id']} (${appt['service']})',
      customerName: appt['customerName'],
      itemLines: ['1x ${appt['service']} | RM ${amount.toStringAsFixed(2)}'],
      initialStep: TerminalStep.chooseMethod,
    );

    if (result == null || !result.isSuccess || !mounted) return;

    try {
      final isStay = _isStayAppt(appt);
      final oldStatusStr = _appointmentStatusToDb(appt['status'] as AppointmentStatus?);
      final oldPaymentStatus = (appt['payment_status'] ?? 'unpaid').toString();
      final oldPaymentMethod = appt['payment_method']?.toString();
      final newPaymentMethod = 'POS (${result.paymentMethod.toUpperCase()})';
      final bookingRef = (appt['id'] ?? '').toString();
      // Stay bookings advance to Checked-In (in_progress) when paid at front desk, NOT completed!
      final AppointmentStatus nextStatus =
          isStay ? AppointmentStatus.inProgress : AppointmentStatus.completed;
      final String nextStatusDb = isStay ? 'in_progress' : 'completed';

      final rawMeta = (appt['raw_meta'] is Map)
          ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
          : <String, dynamic>{};
      final updatedMeta = <String, dynamic>{
        ...rawMeta,
        'payment_status': 'paid',
        'payment_method': newPaymentMethod,
      };

      setState(() {
        appt['payment_status'] = 'paid';
        appt['payment_method'] = newPaymentMethod;
        appt['deposit'] = price;
        appt['raw_meta'] = updatedMeta;
        appt['status'] = nextStatus;
      });
      final dbId = appt['db_id'];
      if (dbId != null) {
        try {
          var query = Supabase.instance.client.from('bookings').update({
            'status': nextStatusDb,
            'total_price': price,
            'booking_metadata': updatedMeta,
          }).eq('id', dbId);
          if (_businessId != null && _businessId!.isNotEmpty) {
            query = query.eq('business_id', _businessId!);
          }
          await query;

          final changes = AuditService.computeDiff(
            {
              'status': oldStatusStr,
              'payment_status': oldPaymentStatus,
              'payment_method': oldPaymentMethod,
            },
            {
              'status': nextStatusDb,
              'payment_status': 'paid',
              'payment_method': newPaymentMethod,
            },
          );
          unawaited(AuditService.log(
            action: isStay ? 'BOOKING_PAID_CHECKED_IN' : 'BOOKING_COMPLETED',
            severity: 'info',
            targetType: 'booking',
            targetId: dbId.toString(),
            description: 'Tempahan $bookingRef selesai dibayar (RM ${amount.toStringAsFixed(2)}): ${AuditService.summarizeChanges(changes)}.',
            metadata: {
              'target_label': bookingRef,
              'booking_ref': bookingRef,
              'changes': changes,
              'details': {
                'amount': amount,
                if (appt['customerName'] != null) 'customer_name': appt['customerName'],
              },
            },
          ));
          final bizName = (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
          unawaited(_notifyCustomerBookingStatus(
            appt,
            title: isStay ? 'Bayaran & Daftar Masuk • $bizName' : 'Bayaran Diterima • $bizName',
            message: isStay
                ? 'Bayaran RM ${amount.toStringAsFixed(2)} untuk tempahan $bookingRef diterima dan anda telah didaftar masuk.'
                : 'Bayaran RM ${amount.toStringAsFixed(2)} untuk tempahan $bookingRef telah selesai. Terima kasih!',
          ));
        } catch (_) {}
      }

      if (!mounted) return;
      showGlassToast(
        context,
        isStay
            ? 'stay_mgmt.paid_checked_in_toast'.tr()
            : 'Bayaran Tempahan ${appt['id']} Selesai (RM ${amount.toStringAsFixed(2)})!',
        customColor: const Color(0xFF44CF6C),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'Ralat merekod bayaran tempahan: $e', isError: true);
    }
  }

  String _buildBookingShareMessage(Map<String, dynamic> appt) {
    final bizName =
        (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
    final customerName = (appt['customerName'] ?? 'Pelanggan').toString().trim();
    final refCode = (appt['id'] ?? '').toString().trim();
    final dateTime = (appt['dateTime'] ?? '').toString().trim();
    final service = (appt['service'] ?? '').toString().trim();
    final price = (appt['price'] as double? ?? 0.0).toStringAsFixed(2);
    final status = appt['status'];
    final isConfirmed = status == AppointmentStatus.confirmed ||
        status == AppointmentStatus.inProgress;
    final statusLine = isConfirmed
        ? 'Tempahan anda di $bizName telah *DISAHKAN*! 🎉'
        : 'Butiran tempahan anda di $bizName:';

    final rawMeta = appt['raw_meta'] is Map
        ? appt['raw_meta'] as Map
        : (appt['booking_metadata'] is Map ? appt['booking_metadata'] as Map : const {});
    final shareToken = (rawMeta['share_token'] ?? '').toString().trim();
    final ticketUrl = shareToken.isNotEmpty
        ? 'https://ngam.dev/t/$shareToken'
        : 'https://ngam.dev/bookings';

    return '''
Hai $customerName,
$statusLine

• Rujukan: #$refCode
• Unit / Servis: $service
• Tarikh & Masa: $dateTime
• Jumlah: RM $price

Lihat tiket tempahan & lokasi premis anda di sini (boleh dibuka tanpa log masuk):
$ticketUrl

Terima kasih!
''';
  }

  Future<void> _sendWhatsAppReminder(Map<String, dynamic> appt) async {
    final message = _buildBookingShareMessage(appt);
    final rawPhone = appt['phone']?.toString() ?? '';
    String cleanPhone = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '6$cleanPhone';
    } else if (!cleanPhone.startsWith('60') && cleanPhone.length >= 9) {
      cleanPhone = '60$cleanPhone';
    }

    if (cleanPhone.isEmpty || cleanPhone.length < 8) {
      await Clipboard.setData(ClipboardData(text: message));
      if (mounted) {
        showGlassToast(
          context,
          'Mesej & link tiket disalin ke papan keratan (tiada nombor WhatsApp).',
          type: GlassToastType.success,
        );
      }
      return;
    }

    final waUri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(waUri)) {
      await launchUrl(waUri, mode: LaunchMode.externalApplication);
    } else {
      Clipboard.setData(ClipboardData(text: message));
      if (mounted) showGlassToast(context, 'Teks peringatan telah disalin ke papan keratan!');
    }
  }

  Widget _buildDetailRow({
    required List<List<dynamic>> icon,
    required String label,
    required String value,
    Color? valueColor,
    bool isBold = false,
    Widget? trailing,
  }) {
    final isDark = context.isDarkMode;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        HugeIcon(icon: icon, size: 16, color: NgamSurfaceTokens.iconMuted(isDark)),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: valueColor != null
                  ? NgamSurfaceTokens.readableAccent(valueColor, isDark)
                  : NgamSurfaceTokens.textPrimary(isDark),
              fontSize: 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );
  }

  Future<void> _reassignStaff(Map<String, dynamic> appt) async {
    if (_businessId == null || _businessId!.isEmpty) return;
    try {
      final staffRows = await Supabase.instance.client
          .from('team_members')
          .select('id, user_id, name, role')
          .eq('business_id', _businessId!)
          .eq('status', 'active');
      final staffList = (staffRows as List).cast<Map<String, dynamic>>();
      if (staffList.isEmpty) {
        if (mounted) showGlassToast(context, 'Tiada krew aktif ditemui untuk ditugaskan.');
        return;
      }

      if (!mounted) return;
      final selected = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tugaskan Krew untuk Tempahan',
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...staffList.map((s) => ListTile(
                  leading: const HugeIcon(icon: HugeIcons.strokeRoundedLocation01, color: Color(0xFF42A5F5)),
                  title: Text(s['name'] ?? 'Krew', style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark))),
                  subtitle: Text((s['role'] ?? 'krew').toString().toUpperCase(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11)),
                  onTap: () => Navigator.pop(ctx, s),
                )),
              ],
            ),
          );
        },
      );

      if (selected == null || !mounted) return;
      final newStaffName = (selected['name'] ?? 'Krew').toString();
      final assignedUserId = selected['user_id']?.toString();
      final bookingRef = (appt['id'] ?? '').toString();

      final rawMeta = (appt['raw_meta'] is Map)
          ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
          : <String, dynamic>{};
      final oldStaffName = (rawMeta['provider_name'] ?? appt['staff'] ?? 'Belum Ditugaskan').toString();
      final updatedMeta = <String, dynamic>{
        ...rawMeta,
        'provider_name': newStaffName,
        'assigned_staff_id': selected['id'],
      };

      final dbId = appt['db_id'];
      if (dbId != null) {
        var query = Supabase.instance.client.from('bookings').update({
          'staff_id': selected['id'],
          'booking_metadata': updatedMeta,
        }).eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;

        if (oldStaffName != newStaffName) {
          final changes = [
            AuditService.singleChange(
              field: 'provider_name',
              from: oldStaffName,
              to: newStaffName,
            ),
          ];
          unawaited(AuditService.log(
            action: 'BOOKING_STAFF_ASSIGNED',
            severity: 'info',
            targetType: 'booking',
            targetId: dbId.toString(),
            description: 'Tempahan $bookingRef: ${AuditService.summarizeChanges(changes)}.',
            metadata: {
              'target_label': bookingRef,
              'booking_ref': bookingRef,
              'changes': changes,
            },
          ));
        }

        if (assignedUserId != null && assignedUserId.isNotEmpty) {
          try {
            await Supabase.instance.client.from('notifications').insert({
              'user_id': assignedUserId,
              'business_id': _businessId,
              'title': 'Tugasan Tempahan Baharu',
              'message': 'Anda telah ditugaskan untuk tempahan ${appt['id']} (${appt['service']}) pada ${appt['dateTime']}.',
              'type': 'tempahan',
            });
          } catch (_) {}
        }
      }

      setState(() {
        appt['staff'] = newStaffName;
        appt['raw_meta'] = updatedMeta;
      });

      if (mounted) {
        showGlassToast(context, 'Krew $newStaffName berjaya ditugaskan!', customColor: const Color(0xFF10B981));
      }
    } catch (e) {
      if (mounted) showGlassToast(context, 'Ralat menugaskan krew: $e', isError: true);
    }
  }

  Future<void> _rejectWithReason(Map<String, dynamic> appt) async {
    String selectedReason = 'Slot penuh pada waktu tersebut';
    final reasons = [
      'Slot penuh pada waktu tersebut',
      'Kakitangan / Pakar sedang bercuti',
      'Kedai tutup awal / kecemasan',
      'Perkhidmatan tidak tersedia buat sementara',
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: Text(
              'Sebab Penolakan / Pembatalan',
              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: reasons.map((r) {
                final sel = selectedReason == r;
                return RadioListTile<String>(
                  value: r,
                  groupValue: selectedReason,
                  activeColor: Colors.redAccent,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    r,
                    style: TextStyle(
                      color: sel ? NgamSurfaceTokens.textPrimary(isDark) : NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 13,
                      fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  onChanged: (v) {
                    if (v != null) setModal(() => selectedReason = v);
                  },
                );
              }).toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Batal', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Sahkan Batal', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true) return;

    final oldStatus = appt['status'] as AppointmentStatus?;
    final oldStatusStr = _appointmentStatusToDb(oldStatus);
    final oldPaymentStatus = (appt['payment_status'] ?? 'unpaid').toString();
    final bookingRef = (appt['id'] ?? '').toString();
    final isPaid = oldPaymentStatus == 'paid';
    final rawMeta = (appt['raw_meta'] is Map)
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : <String, dynamic>{};
    final updatedMeta = <String, dynamic>{
      ...rawMeta,
      'cancellation_reason': selectedReason,
      'cancelled_by_merchant': true,
      'cancelled_at': DateTime.now().toUtc().toIso8601String(),
      if (isPaid) 'payment_status': 'refund_pending',
    };

    setState(() {
      appt['status'] = AppointmentStatus.cancelled;
      appt['raw_meta'] = updatedMeta;
      if (isPaid) appt['payment_status'] = 'refund_pending';
    });

    final dbId = appt['db_id'];
    if (dbId != null) {
      try {
        var query = Supabase.instance.client.from('bookings').update({
          'status': 'cancelled',
          'booking_metadata': updatedMeta,
        }).eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;

        final changes = AuditService.computeDiff(
          {
            'status': oldStatusStr,
            'payment_status': oldPaymentStatus,
          },
          {
            'status': 'cancelled',
            'payment_status': isPaid ? 'refund_pending' : oldPaymentStatus,
          },
        );
        unawaited(AuditService.log(
          action: 'BOOKING_CANCELLED',
          severity: isPaid ? 'critical' : 'warning',
          targetType: 'booking',
          targetId: dbId.toString(),
          description: 'Tempahan $bookingRef dibatalkan oleh peniaga ($selectedReason).',
          metadata: {
            'target_label': bookingRef,
            'booking_ref': bookingRef,
            'changes': changes,
            'details': {
              'reason': selectedReason,
            },
          },
        ));
        final bizName = (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
        unawaited(_notifyCustomerBookingStatus(
          appt,
          title: 'Tempahan Dibatalkan • $bizName',
          message: isPaid
              ? 'Tempahan $bookingRef dibatalkan ($selectedReason). Pemulangan wang sedang diproses.'
              : 'Tempahan $bookingRef dibatalkan oleh peniaga ($selectedReason).',
        ));
      } catch (e) {
        debugPrint('Error rejecting booking: $e');
        if (mounted && oldStatus != null) {
          setState(() {
            appt['status'] = oldStatus;
            appt['raw_meta'] = rawMeta;
            appt['payment_status'] = oldPaymentStatus;
          });
          showGlassToast(context, 'Gagal membatalkan tempahan: $e', isError: true);
        }
        return;
      }
    }
    if (mounted) {
      showGlassToast(context, 'Tempahan ${appt['id']} telah dibatalkan ($selectedReason).');
    }
  }

  Future<void> _openBookingQrCheckIn() async {
    final matched = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => OrderPickupQrScannerScreen.booking(
          appointments: _appointments,
        ),
      ),
    );

    if (matched != null && mounted) {
      _showBookingDetailsModal(matched);
    }
  }

  Future<void> _openChangeRoomDialog(Map<String, dynamic> appt) async {
    final dbId = appt['db_id']?.toString() ?? '';
    if (dbId.isEmpty) return;
    final rawMeta = appt['raw_meta'] is Map
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : (appt['booking_metadata'] is Map
            ? Map<String, dynamic>.from(appt['booking_metadata'] as Map)
            : <String, dynamic>{});
    final roomCtrl = TextEditingController(
      text: (rawMeta['checkin_room_no'] ?? '').toString().trim(),
    );
    final pinCtrl = TextEditingController(
      text: (rawMeta['checkin_access_code'] ?? '').toString().trim(),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dCtx) {
        final isDark = Theme.of(dCtx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'stay_rooms.change_room_title'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: roomCtrl,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
                decoration: InputDecoration(
                  hintText: 'stay_rooms.change_room_hint'.tr(),
                  hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                  filled: true,
                  fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.06, lightAlpha: 0.05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pinCtrl,
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
                decoration: InputDecoration(
                  hintText: 'stay_rooms.change_room_pin_hint'.tr(),
                  hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                  filled: true,
                  fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.06, lightAlpha: 0.05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: Text('common.cancel'.tr()),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: Text('stay_rooms.save_changes_btn'.tr()),
            ),
          ],
        );
      },
    );
    final newRoom = roomCtrl.text.trim();
    final newPin = pinCtrl.text.trim();
    roomCtrl.dispose();
    pinCtrl.dispose();
    if (saved != true) return;

    final updatedMeta = Map<String, dynamic>.from(rawMeta);
    if (newRoom.isNotEmpty) {
      updatedMeta['checkin_room_no'] = newRoom;
    } else {
      updatedMeta.remove('checkin_room_no');
    }
    if (newPin.isNotEmpty) {
      updatedMeta['checkin_access_code'] = newPin;
    } else {
      updatedMeta.remove('checkin_access_code');
    }
    try {
      var query = Supabase.instance.client
          .from('bookings')
          .update({'booking_metadata': updatedMeta})
          .eq('id', dbId);
      if (_businessId != null && _businessId!.isNotEmpty) {
        query = query.eq('business_id', _businessId!);
      }
      await query;
      appt['raw_meta'] = updatedMeta;
      if (mounted) {
        showGlassToast(context, 'stay_rooms.change_room_saved'.tr());
        setState(() {});
      }
    } catch (e) {
      debugPrint('[AppointmentsPage] change room error: $e');
      if (mounted) {
        showGlassToast(context, 'Gagal mengemas kini bilik/PIN: $e', isError: true);
      }
    }
  }

  void _showBookingDetailsModal(Map<String, dynamic> appt) {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          final status = appt['status'] as AppointmentStatus;
          final color = NgamSurfaceTokens.readableAccent(_statusColor(status), isDark);
          final price = (appt['price'] as num?)?.toDouble() ?? 0.0;
          final phone = appt['phone']?.toString() ?? '';
          final bookingId = appt['id']?.toString() ?? '';
          final customerName = appt['customerName']?.toString() ?? 'Pelanggan Ngam';
          final service = appt['service']?.toString() ?? 'Perkhidmatan';
          final dateTime = appt['dateTime']?.toString() ?? '';
          final staff = appt['staff']?.toString() ?? 'Staff';
          final notes = appt['notes']?.toString() ?? '';
          final paymentMethod = appt['payment_method']?.toString() ?? 'Bayar Tunai di Kedai';
          final pax = appt['pax']?.toString() ?? '1';
          final div = Divider(color: NgamSurfaceTokens.divider(isDark), height: 20);

          return Container(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(
                top: BorderSide(color: NgamSurfaceTokens.border(isDark), width: 1),
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle bar
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.handleColor(isDark),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Top Header: Title, ID & Status
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Butiran Tempahan',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: NgamSurfaceTokens.textPrimary(isDark),
                            ),
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: bookingId));
                              showGlassToast(context, 'ID Tempahan disalin!');
                            },
                            child: Row(
                              children: [
                                Text(
                                  bookingId,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF42A5F5),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, size: 14, color: Color(0xFF42A5F5)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: color.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          _statusLabel(status),
                          style: TextStyle(
                            color: color,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Customer Profile Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Center(
                            child: HugeIcon(icon: HugeIcons.strokeRoundedUser, color: Color(0xFF42A5F5), size: 24),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                customerName,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                phone,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedCall, color: Colors.blueAccent, size: 20),
                          tooltip: 'Panggil Telefon',
                          onPressed: () => _callCustomer(phone),
                        ),
                        IconButton(
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedMessage01, color: Color(0xFF25D366), size: 20),
                          tooltip: 'WhatsApp Peringatan',
                          onPressed: () => _sendWhatsAppReminder(appt),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Booking Info Box (Key-Value rows)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.04, lightAlpha: 0.04),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    ),
                    child: Column(
                      children: [
                        ...() {
                          final isStay = _isStayAppt(appt);
                          final rMeta = appt['raw_meta'] is Map
                              ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
                              : const <String, dynamic>{};
                          final sk = (rMeta['stay_kind'] ?? '').toString().trim().toLowerCase();
                          final bt = (rMeta['booking_type'] ?? '').toString().trim().toLowerCase();
                          final isPetStay = sk == 'pet_hotel' ||
                              sk == 'cat_hotel' ||
                              bt == 'pethotel' ||
                              (rMeta['pet_profiles'] is List &&
                                  (rMeta['pet_profiles'] as List).isNotEmpty);
                          final nightsVal = int.tryParse((rMeta['nights_count'] ?? '').toString()) ?? 0;
                          final roomsVal = int.tryParse((rMeta['rooms_count'] ?? '1').toString()) ?? 1;
                          final stayAdults = int.tryParse((rMeta['stay_adults'] ?? '').toString()) ?? 0;
                          final stayChildren = int.tryParse((rMeta['stay_children'] ?? '').toString()) ?? 0;
                          final vehiclePlate = (rMeta['stay_guest_vehicle_plate'] ?? '').toString().trim();
                          final assignedNo = (rMeta['checkin_room_no'] ?? '').toString().trim();
                          final voucherCode = (rMeta['voucher_code'] ?? '').toString().trim();
                          final discountVal = (rMeta['discount_amount'] as num?)?.toDouble() ??
                              double.tryParse((rMeta['discount_amount'] ?? '').toString()) ??
                              0.0;
                          final depositRaw = (rMeta['security_deposit'] ?? '').toString().trim();
                          final depositVal = double.tryParse(depositRaw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
                          final stayEta = (rMeta['stay_eta'] ?? '').toString().trim();
                          final stayReqsRaw = rMeta['stay_special_requests'];
                          final stayReqs = stayReqsRaw is List
                              ? stayReqsRaw
                                  .map((e) {
                                    final key = e.toString().trim();
                                    if (key.isEmpty) return '';
                                    final trKey = 'pet_stay.$key';
                                    final translated = trKey.tr();
                                    return translated != trKey
                                        ? translated
                                        : key
                                            .replaceFirst('pet_req_', '')
                                            .replaceFirst('req_', '')
                                            .replaceAll('_', ' ');
                                  })
                                  .where((s) => s.isNotEmpty)
                                  .toList()
                              : const <String>[];

                          return <Widget>[
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedBookmark01,
                              label: isStay
                                  ? (isPetStay
                                      ? 'stay_mgmt.walkin_select_cabin'.tr()
                                      : 'stay_mgmt.walkin_select_room'.tr())
                                  : 'Perkhidmatan',
                              value: isStay ? (rMeta['room_name']?.toString().trim().isNotEmpty == true ? rMeta['room_name'].toString() : service) : service,
                            ),
                            div,
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedCalendar03,
                              label: isStay ? 'stay_mgmt.stay_dates_label'.tr() : 'Tarikh & Masa',
                              value: dateTime,
                            ),
                            if (isStay && (nightsVal > 0 || roomsVal > 0)) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedBedDouble,
                                label: isPetStay
                                    ? 'stay_mgmt.walkin_cabins_count'.tr()
                                    : 'stay_mgmt.walkin_rooms_count'.tr(),
                                value: [
                                  (isPetStay
                                          ? 'stay_mgmt.cabins_unit'
                                          : 'stay_mgmt.rooms_unit')
                                      .tr(args: ['$roomsVal']),
                                  if (nightsVal > 0) 'stay_mgmt.nights_unit'.tr(args: ['$nightsVal']),
                                  if (assignedNo.isNotEmpty) '#$assignedNo',
                                ].join(' • '),
                              ),
                            ],
                            if (!isStay) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedUserIdVerification,
                                label: 'Kakitangan / Staf',
                                value: staff,
                                trailing: InkWell(
                                  onTap: () async {
                                    Navigator.pop(modalCtx);
                                    await _reassignStaff(appt);
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
                                    ),
                                    child: const Text('Tukar', style: TextStyle(color: Color(0xFF42A5F5), fontSize: 11, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ),
                            ],
                            div,
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedUserGroup,
                              label: isPetStay
                                  ? 'pet_stay.summary_card_title'.tr()
                                  : 'Bilangan Pax',
                              value: isPetStay
                                  ? 'stay_mgmt.pet_pax_unit'.tr(args: ['$pax'])
                                  : (isStay && stayChildren > 0 && stayAdults > 0
                                      ? 'stay_mgmt.adults_children_val'
                                          .tr(args: ['$stayAdults', '$stayChildren'])
                                      : (isStay
                                          ? 'stay_mgmt.guest_pax_unit'.tr(args: ['$pax'])
                                          : '$pax Orang')),
                            ),
                            if (isStay && !isPetStay && vehiclePlate.isNotEmpty) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedCar01,
                                label: 'stay_mgmt.vehicle_plate_label'.tr(),
                                value: vehiclePlate,
                              ),
                            ],
                            if (isStay && stayEta.isNotEmpty) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedClock01,
                                label: 'stay_mgmt.guest_eta'.tr(),
                                value: stayEta,
                              ),
                            ],
                            if (isStay && stayReqs.isNotEmpty) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedNoteEdit,
                                label: 'stay_mgmt.special_requests'.tr(),
                                value: stayReqs.join(', '),
                              ),
                            ],
                            if (discountVal > 0) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedTicket02,
                                label: voucherCode.isNotEmpty
                                    ? 'stay_mgmt.voucher_applied'.tr(args: [voucherCode])
                                    : 'stay_mgmt.discount_label'.tr(),
                                value: '-RM ${discountVal.toStringAsFixed(2)}',
                                valueColor: const Color(0xFF38BDF8),
                              ),
                            ],
                            if (isStay && depositVal > 0) ...[
                              div,
                              _buildDetailRow(
                                icon: HugeIcons.strokeRoundedShield01,
                                label: 'stay_mgmt.security_deposit'.tr(),
                                value: 'RM ${depositVal.toStringAsFixed(2)}',
                                valueColor: isDark ? Colors.amberAccent : const Color(0xFFB45309),
                              ),
                            ],
                            div,
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedMoney03,
                              label: 'Jumlah Harga',
                              value: 'RM ${price.toStringAsFixed(2)}',
                              valueColor: const Color(0xFF44CF6C),
                              isBold: true,
                            ),
                            div,
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedWallet01,
                              label: 'Kaedah Bayaran',
                              value: paymentMethod,
                            ),
                            div,
                            _buildDetailRow(
                              icon: HugeIcons.strokeRoundedCheckmarkBadge01,
                              label: 'Status Bayaran',
                              value: appt['payment_status'] == 'paid'
                                  ? 'SUDAH DIBAYAR PENUH ONLINE'
                                  : (appt['payment_status'] == 'refund_pending'
                                      ? 'PEMULANGAN WANG DIPROSES'
                                      : 'BELUM DIBAYAR BAYAR DI KEDAI'),
                              valueColor: appt['payment_status'] == 'paid'
                                  ? const Color(0xFF44CF6C)
                                  : (isDark ? Colors.orangeAccent : const Color(0xFFD97706)),
                              isBold: true,
                            ),
                          ];
                        }(),
                      ],
                    ),
                  ),

                  if (appt['raw_meta'] is Map &&
                      (appt['raw_meta'] as Map)['pet_profiles'] is List &&
                      ((appt['raw_meta'] as Map)['pet_profiles'] as List).isNotEmpty) ...[
                    const SizedBox(height: 14),
                    MerchantPetCareCard(
                      rawMeta: Map<String, dynamic>.from(appt['raw_meta'] as Map),
                      isDark: isDark,
                    ),
                  ],

                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.03, lightAlpha: 0.04),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              HugeIcon(icon: HugeIcons.strokeRoundedNote, size: 16, color: NgamSurfaceTokens.iconMuted(isDark)),
                              const SizedBox(width: 6),
                              Text(
                                'Catatan / Nota Pelanggan:',
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            notes,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (status == AppointmentStatus.disputed) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.orange.withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              HugeIcon(icon: HugeIcons.strokeRoundedAlert02, color: isDark ? Colors.orangeAccent : const Color(0xFFD97706), size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'dispute.dispute_banner_desc'.tr(),
                                  style: TextStyle(
                                    color: isDark ? Colors.orangeAccent : const Color(0xFFD97706),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                              onPressed: () {
                                Navigator.pop(modalCtx);
                                _openDisputeRoomForAppointment(appt);
                              },
                              icon: const HugeIcon(icon: HugeIcons.strokeRoundedMessageMultiple01, size: 17),
                              label: Text(
                                'dispute.open_room_btn'.tr(),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  ...() {
                    final rMeta = appt['raw_meta'] is Map
                        ? appt['raw_meta'] as Map
                        : const {};
                    if (!_isStayAppt(appt)) return const <Widget>[];
                    final assignedNo = (rMeta['checkin_room_no'] ?? '').toString().trim();
                    final cyanAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF00E5FF), isDark);
                    return <Widget>[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cyanAccent,
                            side: BorderSide(
                              color: cyanAccent.withValues(alpha: 0.45),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(modalCtx);
                            _openChangeRoomDialog(appt);
                          },
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedKey01, size: 17),
                          label: Text(
                            assignedNo.isNotEmpty
                                ? '${'stay_rooms.change_room_btn'.tr()} ($assignedNo)'
                                : 'stay_rooms.change_room_btn'.tr(),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ),
                    ];
                  }(),

                  const SizedBox(height: 20),

                  // Bottom Action Buttons in Modal
                  ...() {
                    final isStay = _isStayAppt(appt);
                    return <Widget>[
                      Row(
                        children: [
                          if (status == AppointmentStatus.pending) ...[
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.redAccent,
                                  side: const BorderSide(color: Colors.redAccent),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () {
                                  Navigator.pop(modalCtx);
                                  _rejectWithReason(appt);
                                },
                                child: const Text('Tolak / Batal', style: TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () {
                                  Navigator.pop(modalCtx);
                                  _updateStatus(appt, AppointmentStatus.confirmed);
                                },
                                child: const Text('Terima Tempahan', style: TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ] else if (status == AppointmentStatus.confirmed || status == AppointmentStatus.inProgress) ...[
                            if (appt['payment_status'] != 'paid') ...[
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(modalCtx);
                                    _payAppointmentAtPos(appt);
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 18),
                                  label: const Text('Bayar POS', style: TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            if (status == AppointmentStatus.confirmed) ...[
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(modalCtx);
                                    _updateStatus(appt, AppointmentStatus.inProgress);
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedQrCode01, size: 18),
                                  label: Text(
                                    'stay_mgmt.checkin_btn'.tr(),
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                              if (!isStay && appt['payment_status'] == 'paid') ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(modalCtx);
                                      _updateStatus(appt, AppointmentStatus.completed);
                                    },
                                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                                    label: const Text('Tanda Selesai', style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ] else ...[
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(modalCtx);
                                    _updateStatus(appt, AppointmentStatus.completed);
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                                  label: Text(
                                    isStay ? 'stay_mgmt.checkout_btn'.tr() : 'Tanda Selesai',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ],
                          ] else ...[
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () => Navigator.pop(modalCtx),
                                child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (status == AppointmentStatus.confirmed || status == AppointmentStatus.inProgress) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.45)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () {
                              Navigator.pop(modalCtx);
                              _rejectWithReason(appt);
                            },
                            child: Text(
                              'stay_mgmt.cancel_booking_btn'.tr(),
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ];
                  }(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openNewAppointmentModal() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final serviceCtrl = TextEditingController();
    final staffCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: '50.00');
    final depositCtrl = TextEditingController(text: '0.00');
    final notesCtrl = TextEditingController();

    String selectedDateText = 'Hari Ini';
    String selectedTimeText = '02:30 PM';

    final sampleServices = [
      'Konsultasi / Khidmat',
      'Servis / Rawatan',
      'Tempahan Meja / Bilik',
      'Penyelenggaraan / Baik Pulih',
    ];

    // Load active Stay rooms when business is a Stay/Hospitality property
    List<Map<String, dynamic>> stayRooms = [];
    final bool isStayBiz = _isStayBusiness;
    if (isStayBiz && _businessId != null && _businessId!.isNotEmpty) {
      try {
        final sRow = await Supabase.instance.client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', _businessId!)
            .maybeSingle();
        final oh = sRow?['operating_hours'];
        if (oh is Map && oh['rooms'] is List) {
          stayRooms = (oh['rooms'] as List)
              .whereType<Map>()
              .map((r) => Map<String, dynamic>.from(r))
              .where((r) => r['is_active'] != false && (r['name'] ?? '').toString().trim().isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }
    final bool useStayMode = isStayBiz && stayRooms.isNotEmpty;
    final now = DateTime.now();
    DateTime walkInCheckIn = DateTime(now.year, now.month, now.day);
    DateTime walkInCheckOut = DateTime(now.year, now.month, now.day + 1);
    int selectedRoomIdx = 0;
    int walkInRoomsCount = 1;
    int walkInPax = 2;

    double computeWalkInStayPrice(Map<String, dynamic> room, DateTime ci, DateTime co, int rc) {
      final nights = co.difference(ci).inDays.clamp(1, 30);
      final nightRate = (room['night_rate'] as num?)?.toDouble() ??
          double.tryParse((room['night_rate'] ?? '0').toString()) ??
          0.0;
      final weekendRate = (room['weekend_rate'] as num?)?.toDouble() ??
          double.tryParse((room['weekend_rate'] ?? '0').toString()) ??
          0.0;
      double total = 0.0;
      for (int i = 0; i < nights; i++) {
        final d = DateTime(ci.year, ci.month, ci.day + i);
        final isWknd = d.weekday == DateTime.friday || d.weekday == DateTime.saturday;
        total += (isWknd && weekendRate > 0) ? weekendRate : nightRate;
      }
      return double.parse((total * rc).toStringAsFixed(2));
    }

    int effectiveRoomUnits(Map<String, dynamic> room) {
      final rawUnits = room['unit_list'];
      if (rawUnits is List && rawUnits.isNotEmpty) {
        int c = 0;
        for (final u in rawUnits) {
          if (u is Map) {
            final st = (u['status'] ?? 'available').toString().trim().toLowerCase();
            if (st != 'maintenance' && st != 'cleaning' && st != 'inactive') c++;
          } else {
            c++;
          }
        }
        return c;
      }
      return ((room['units_count'] as num?)?.toInt() ?? 1).clamp(1, 99);
    }

    int walkInRemainingUnits(Map<String, dynamic> room, DateTime ci, DateTime co) {
      final cap = effectiveRoomUnits(room);
      if (cap <= 0) return 0;
      final roomId = (room['id'] ?? '').toString().trim().toLowerCase();
      final roomName = (room['name'] ?? '').toString().trim().toLowerCase();
      final rawBlocked = room['blocked_dates'] is List ? (room['blocked_dates'] as List) : const [];
      int minRem = cap;
      for (DateTime d = ci; d.isBefore(co); d = DateTime(d.year, d.month, d.day + 1)) {
        int blocked = 0;
        for (final entry in rawBlocked.whereType<Map>()) {
          final s = DateTime.tryParse((entry['start'] ?? entry['from'] ?? '').toString().trim());
          final e = DateTime.tryParse((entry['end'] ?? entry['to'] ?? entry['start'] ?? '').toString().trim());
          if (s == null || e == null) continue;
          final ps = DateTime(s.year, s.month, s.day);
          final pe = DateTime(e.year, e.month, e.day);
          if ((ps == pe && d == ps) || (pe.isAfter(ps) && !d.isBefore(ps) && d.isBefore(pe))) {
            final u = (entry['units'] as num?)?.toInt() ?? (entry['units_blocked'] as num?)?.toInt() ?? cap;
            blocked += u.clamp(1, 99);
          }
        }
        int booked = 0;
        for (final a in _appointments) {
          final st = a['status'] as AppointmentStatus?;
          if (st == AppointmentStatus.cancelled) continue;
          final m = a['raw_meta'] is Map ? a['raw_meta'] as Map : const {};
          if (m['source']?.toString() == 'manual_block') continue;
          final bRid = (m['room_id'] ?? '').toString().trim().toLowerCase();
          final bRname = (m['room_name'] ?? a['service'] ?? '').toString().trim().toLowerCase();
          final sameRoom = (bRid.isNotEmpty && bRid == roomId) ||
              (bRid.isEmpty && bRname.isNotEmpty && bRname == roomName);
          if (!sameRoom) continue;
          final bStartRaw = (m['check_in_date'] ?? a['raw_booking_date'] ?? '').toString().trim();
          final bStart = bStartRaw.length >= 10 ? DateTime.tryParse(bStartRaw.substring(0, 10)) : null;
          if (bStart == null) continue;
          final pbs = DateTime(bStart.year, bStart.month, bStart.day);
          final bOutRaw = (m['check_out_date'] ?? '').toString().trim();
          DateTime? bEnd = bOutRaw.length >= 10 ? DateTime.tryParse(bOutRaw.substring(0, 10)) : null;
          if (bEnd == null || !bEnd.isAfter(pbs)) {
            final n = int.tryParse((m['nights_count'] ?? '1').toString()) ?? 1;
            bEnd = DateTime(pbs.year, pbs.month, pbs.day + n.clamp(1, 365));
          }
          final pbe = DateTime(bEnd.year, bEnd.month, bEnd.day);
          if (st == AppointmentStatus.completed && !DateTime(now.year, now.month, now.day).isBefore(pbe)) {
            continue;
          }
          if (!d.isBefore(pbs) && d.isBefore(pbe)) {
            final rc = (m['rooms_count'] as num?)?.toInt() ?? 1;
            booked += rc.clamp(1, 99);
          }
        }
        final rem = (cap - blocked - booked).clamp(0, cap);
        if (rem < minRem) minRem = rem;
        if (minRem <= 0) return 0;
      }
      return minRem;
    }

    if (useStayMode) {
      final r = stayRooms[0];
      serviceCtrl.text = (r['name'] ?? '').toString();
      final p = computeWalkInStayPrice(r, walkInCheckIn, walkInCheckOut, walkInRoomsCount);
      priceCtrl.text = p.toStringAsFixed(2);
    }

    if (!mounted) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      serviceCtrl.dispose();
      staffCtrl.dispose();
      priceCtrl.dispose();
      depositCtrl.dispose();
      notesCtrl.dispose();
      return;
    }

    await showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          void syncStayPrice() {
            if (!useStayMode) return;
            final r = stayRooms[selectedRoomIdx];
            serviceCtrl.text = (r['name'] ?? '').toString();
            final p = computeWalkInStayPrice(r, walkInCheckIn, walkInCheckOut, walkInRoomsCount);
            priceCtrl.text = p.toStringAsFixed(2);
          }

          return Container(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Cipta Tempahan / Temu Janji Baharu',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: NgamSurfaceTokens.textPrimary(isDark)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sesuai untuk sebarang khidmat, konsultasi, meja, ruang atau slot servis',
                    style: TextStyle(fontSize: 12, color: NgamSurfaceTokens.textSecondary(isDark)),
                  ),
                  const SizedBox(height: 20),

                  // 1. Nama Pelanggan
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Nama Pelanggan *',
                      hintText: 'Cth: Amirul Hakim / Syarikat ABC',
                      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. Nombor Telefon (WhatsApp)
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Nombor Telefon WhatsApp *',
                      hintText: 'Cth: 01115892468',
                      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                      prefixIcon: const HugeIcon(icon: HugeIcons.strokeRoundedCall, color: Color(0xFF25D366), size: 18),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (useStayMode) ...[
                    // Stay Room Type Selector
                    Text(
                      'stay_mgmt.walkin_select_room'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(stayRooms.length, (i) {
                          final r = stayRooms[i];
                          final isSel = selectedRoomIdx == i;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                (r['name'] ?? 'Bilik ${i + 1}').toString(),
                                style: TextStyle(
                                  color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              selected: isSel,
                              selectedColor: const Color(0xFF42A5F5),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() {
                                selectedRoomIdx = i;
                                final maxU = effectiveRoomUnits(stayRooms[i]).clamp(1, 20);
                                if (walkInRoomsCount > maxU) walkInRoomsCount = maxU;
                                syncStayPrice();
                              }),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Check-In & Check-Out Date Pickers
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: modalCtx,
                                initialDate: walkInCheckIn,
                                firstDate: DateTime(now.year, now.month, now.day),
                                lastDate: DateTime(now.year + 1, now.month, now.day),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  walkInCheckIn = DateTime(picked.year, picked.month, picked.day);
                                  if (!walkInCheckOut.isAfter(walkInCheckIn)) {
                                    walkInCheckOut = DateTime(walkInCheckIn.year, walkInCheckIn.month, walkInCheckIn.day + 1);
                                  }
                                  syncStayPrice();
                                });
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('stay_mgmt.walkin_checkin'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11)),
                                  const SizedBox(height: 3),
                                  Text(
                                    DateFormat('d MMM yyyy').format(walkInCheckIn),
                                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final minOut = DateTime(walkInCheckIn.year, walkInCheckIn.month, walkInCheckIn.day + 1);
                              final picked = await showDatePicker(
                                context: modalCtx,
                                initialDate: walkInCheckOut.isBefore(minOut) ? minOut : walkInCheckOut,
                                firstDate: minOut,
                                lastDate: DateTime(walkInCheckIn.year, walkInCheckIn.month, walkInCheckIn.day + 30),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  walkInCheckOut = DateTime(picked.year, picked.month, picked.day);
                                  syncStayPrice();
                                });
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('stay_mgmt.walkin_checkout'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11)),
                                  const SizedBox(height: 3),
                                  Text(
                                    DateFormat('d MMM yyyy').format(walkInCheckOut),
                                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Rooms Count & Pax Steppers
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('stay_mgmt.walkin_rooms_count'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5)),
                                Row(
                                  children: [
                                    IconButton(
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                      onPressed: walkInRoomsCount > 1
                                          ? () => setModalState(() {
                                                walkInRoomsCount--;
                                                syncStayPrice();
                                              })
                                          : null,
                                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle, size: 20, color: Color(0xFF42A5F5)),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Text('$walkInRoomsCount', style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold)),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                      onPressed: walkInRoomsCount < effectiveRoomUnits(stayRooms[selectedRoomIdx]).clamp(1, 20)
                                          ? () => setModalState(() {
                                                walkInRoomsCount++;
                                                syncStayPrice();
                                              })
                                          : null,
                                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedAddCircle, size: 20, color: Color(0xFF42A5F5)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Pax', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5)),
                                Row(
                                  children: [
                                    IconButton(
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                      onPressed: walkInPax > 1 ? () => setModalState(() => walkInPax--) : null,
                                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedRemoveCircle, size: 20, color: Color(0xFF10B981)),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Text('$walkInPax', style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold)),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                      onPressed: walkInPax < 30 ? () => setModalState(() => walkInPax++) : null,
                                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedAddCircle, size: 20, color: Color(0xFF10B981)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ] else ...[
                    // 3. Nama Servis / Perkhidmatan / Meja
                    TextField(
                      controller: serviceCtrl,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Servis / Perkhidmatan / Meja *',
                        hintText: 'Cth: Konsultasi / Servis Kereta / Gunting Rambut / Meja VIP',
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Quick service suggestions chips
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: sampleServices.map((sample) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(sample, style: TextStyle(fontSize: 11, color: NgamSurfaceTokens.textSecondary(isDark))),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              side: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                              onPressed: () {
                                setModalState(() {
                                  serviceCtrl.text = sample;
                                });
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4. Staf / Meja / Bilik
                    TextField(
                      controller: staffCtrl,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Penyedia Khidmat Meja Bilik Pilihan',
                        hintText: 'Cth: En. Farid / Meja 04 / Bilik 2 / Mana-mana staf sedia ada',
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 5. Tarikh & Masa Row
                    Text('Tarikh & Masa Slot', style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ['Hari Ini', 'Esok', 'Lusa'].map((d) {
                          final isSel = selectedDateText == d;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(d, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: isSel,
                              selectedColor: const Color(0xFF42A5F5),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() => selectedDateText = d),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Time Slots
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ['10:00 AM', '11:30 AM', '02:30 PM', '04:00 PM', '05:30 PM', '08:00 PM'].map((t) {
                          final isSel = selectedTimeText == t;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(t, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: isSel,
                              selectedColor: const Color(0xFF10B981),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() => selectedTimeText = t),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // 6. Harga Penuh & Deposit Row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                          decoration: InputDecoration(
                            labelText: 'Harga Servis RM *',
                            labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                            prefixText: 'RM ',
                            prefixStyle: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold),
                            filled: true,
                            fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: depositCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                          decoration: InputDecoration(
                            labelText: 'Deposit Diterima RM',
                            labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                            prefixText: 'RM ',
                            prefixStyle: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold),
                            filled: true,
                            fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 7. Catatan
                  TextField(
                    controller: notesCtrl,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'Catatan Tambahan Pilihan',
                      hintText: 'Cth: Permintaan khas pelanggan / sebarang butiran penting',
                      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Submit Button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        final phone = phoneCtrl.text.trim();
                        final priceVal = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                        final deposit = double.tryParse(depositCtrl.text.trim()) ?? 0.0;
                        final notes = notesCtrl.text.trim();

                        if (name.isEmpty) {
                          showGlassToast(context, 'Sila masukkan nama pelanggan', isError: true);
                          return;
                        }

                        final bookingId = NgamRef.booking();
                        String service;
                        String bookingDateIso;
                        String bookingTimeStr;
                        Map<String, dynamic> rawMeta;

                        if (useStayMode) {
                          final room = stayRooms[selectedRoomIdx];
                          final rem = walkInRemainingUnits(room, walkInCheckIn, walkInCheckOut);
                          if (rem < walkInRoomsCount) {
                            showGlassToast(context, 'stay_mgmt.walkin_overlap_error'.tr(), isError: true);
                            return;
                          }
                          final roomId = (room['id'] ?? '').toString();
                          final roomName = (room['name'] ?? '').toString();
                          final nightsCount = walkInCheckOut.difference(walkInCheckIn).inDays.clamp(1, 30);
                          bookingDateIso = DateFormat('yyyy-MM-dd').format(walkInCheckIn);
                          final checkOutIso = DateFormat('yyyy-MM-dd').format(walkInCheckOut);
                          bookingTimeStr = (room['check_in_time'] ?? '15:00').toString().trim();
                          service = '$roomName (${'stay_mgmt.nights_unit'.tr(args: ['$nightsCount'])})';
                          rawMeta = <String, dynamic>{
                            'booking_id': bookingId,
                            'short_ref': bookingId,
                            'source': 'walk_in',
                            'booking_type': 'hospitality',
                            'phone': phone,
                            'room_id': roomId,
                            'room_name': roomName,
                            'provider_name': roomName,
                            'check_in_date': bookingDateIso,
                            'check_out_date': checkOutIso,
                            'nights_count': nightsCount,
                            'rooms_count': walkInRoomsCount,
                            'pax': walkInPax,
                            'total_price': priceVal,
                            'deposit': deposit,
                            'payment_status': (deposit >= priceVal && priceVal > 0) ? 'paid' : 'unpaid',
                            'payment_method': 'Walk-In / Kaunter',
                            'notes': notes,
                          };
                        } else {
                          service = serviceCtrl.text.trim();
                          final staff = staffCtrl.text.trim().isEmpty ? 'Kakitangan Bertugas' : staffCtrl.text.trim();
                          if (service.isEmpty) {
                            showGlassToast(context, 'Sila masukkan jenis servis / perkhidmatan / meja', isError: true);
                            return;
                          }
                          final int addDays = selectedDateText == 'Hari Ini' ? 0 : (selectedDateText == 'Esok' ? 1 : 2);
                          bookingDateIso = DateFormat('yyyy-MM-dd').format(DateTime.now().add(Duration(days: addDays)));
                          bookingTimeStr = selectedTimeText;
                          rawMeta = <String, dynamic>{
                            'booking_id': bookingId,
                            'short_ref': bookingId,
                            'source': 'walk_in',
                            'phone': phone,
                            'provider_name': staff,
                            'total_price': priceVal,
                            'deposit': deposit,
                            'payment_status': 'unpaid',
                            'notes': notes,
                          };
                        }

                        // Persist directly to Supabase bookings table
                        try {
                          final profile = await BusinessService().getBusinessProfile();
                          final bId = profile?['id']?.toString() ?? _businessId;
                          if (bId == null || bId.isEmpty) {
                            showGlassToast(context, 'Profil perniagaan tidak dijumpai.', isError: true);
                            return;
                          }
                          await Supabase.instance.client.from('bookings').insert({
                            'business_id': bId,
                            'customer_name': name,
                            'service_name': service,
                            'booking_date': bookingDateIso,
                            'booking_time': bookingTimeStr,
                            'pax': useStayMode ? walkInPax : 1,
                            'total_price': priceVal,
                            'status': 'confirmed',
                            'booking_metadata': rawMeta,
                          }).select().single();

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                          unawaited(_fetchBookingsHttp(silent: true));
                          if (mounted) {
                            showGlassToast(context, 'Tempahan $bookingId berjaya didaftarkan!', customColor: const Color(0xFF10B981));
                          }
                        } catch (e) {
                          if (mounted) {
                            final msg = e.toString().contains('23505')
                                ? 'stay_mgmt.walkin_overlap_error'.tr()
                                : 'Ralat mendaftar tempahan: $e';
                            showGlassToast(context, msg, isError: true);
                          }
                        }
                      },
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                          SizedBox(width: 8),
                          Text('Sahkan Tempahan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    serviceCtrl.dispose();
    staffCtrl.dispose();
    priceCtrl.dispose();
    depositCtrl.dispose();
    notesCtrl.dispose();
  }

  Color _statusColor(AppointmentStatus status) {
    switch (status) {
      case AppointmentStatus.pending:
        return const Color(0xFFF9C80E);
      case AppointmentStatus.confirmed:
        return const Color(0xFF42A5F5);
      case AppointmentStatus.inProgress:
        return const Color(0xFF9C27B0);
      case AppointmentStatus.completed:
        return const Color(0xFF44CF6C);
      case AppointmentStatus.cancelled:
        return Colors.redAccent;
      case AppointmentStatus.disputed:
        return const Color(0xFFF97316);
    }
  }

  String _statusLabel(AppointmentStatus status) {
    switch (status) {
      case AppointmentStatus.pending:
        return 'Menunggu';
      case AppointmentStatus.confirmed:
        return 'Disahkan';
      case AppointmentStatus.inProgress:
        return 'Sedang Berjalan';
      case AppointmentStatus.completed:
        return 'Selesai';
      case AppointmentStatus.cancelled:
        return 'Dibatalkan';
      case AppointmentStatus.disputed:
        return 'Pertikaian';
    }
  }

  Future<void> _shareDirectBookingLink() async {
    try {
      final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
      final bizId = (_businessId ?? profile?['id']?.toString() ?? '').trim();
      if (bizId.isEmpty) return;
      final handle = (profile?['business_handle'] ?? profile?['handle'] ?? '').toString().trim();
      final url = handle.isNotEmpty
          ? 'ngam.dev/@$handle'
          : 'ngam.dev/store/${Uri.encodeComponent(bizId)}';
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      showGlassToast(
        context,
        'appointments.share_booking_link_copied'.tr(),
        type: GlassToastType.success,
      );
    } catch (e) {
      debugPrint('[AppointmentsPage] share booking link error: $e');
    }
  }

  Future<void> _openBlockDatesSheet() async {
    await showUnifiedBlockDatesSheet(
      context,
      onBookingsChanged: () => _fetchBookingsHttp(silent: true),
    );
    return;
    // Legacy sheet below (unreachable)
    DateTime checkIn = DateTime.now();
    DateTime checkOut = DateTime.now().add(const Duration(days: 1));
    final unitCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    bool isSaving = false;

    String fmtIso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final nights = checkOut.difference(checkIn).inDays.clamp(1, 365);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const HugeIcon(
                        icon: HugeIcons.strokeRoundedCalendarBlock01,
                        color: Color(0xFFF59E0B),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'appointments.block_dates_title'.tr(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'appointments.block_dates_subtitle'.tr(),
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: checkIn,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (picked != null) {
                              setModalState(() {
                                checkIn = picked;
                                if (!checkOut.isAfter(checkIn)) {
                                  checkOut = checkIn.add(const Duration(days: 1));
                                }
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'appointments.block_checkin_label'.tr(),
                                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  fmtIso(checkIn),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: checkOut.isAfter(checkIn)
                                  ? checkOut
                                  : checkIn.add(const Duration(days: 1)),
                              firstDate: checkIn.add(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 366)),
                            );
                            if (picked != null) {
                              setModalState(() => checkOut = picked);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'appointments.block_checkout_label'.tr(),
                                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  fmtIso(checkOut),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: unitCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'appointments.block_unit_hint'.tr(),
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'appointments.block_note_hint'.tr(),
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final bizId = _businessId ?? BusinessService.cachedProfile?['id']?.toString();
                              if (bizId == null || bizId.isEmpty) return;
                              setModalState(() => isSaving = true);
                              try {
                                final unitName = unitCtrl.text.trim();
                                final note = noteCtrl.text.trim();
                                final inStr = fmtIso(checkIn);
                                final outStr = fmtIso(checkOut);
                                await Supabase.instance.client.from('bookings').insert({
                                  'business_id': bizId,
                                  'customer_name': note.isNotEmpty
                                      ? note
                                      : 'appointments.block_dates_default_note'.tr(),
                                  'service_name': unitName.isNotEmpty
                                      ? unitName
                                      : 'appointments.block_dates_default_note'.tr(),
                                  'booking_date': inStr,
                                  'booking_time': '03:00 PM',
                                  'status': 'confirmed',
                                  'pax': 1,
                                  'total_price': 0,
                                  'booking_metadata': {
                                    'source': 'manual_block',
                                    'payment_status': 'unpaid',
                                    'check_in_date': inStr,
                                    'check_out_date': outStr,
                                    'nights_count': nights,
                                    if (unitName.isNotEmpty) 'room_name': unitName,
                                    if (note.isNotEmpty) 'notes': note,
                                  },
                                });
                                if (ctx.mounted) Navigator.pop(ctx);
                                await _fetchBookingsHttp(silent: true);
                                if (mounted) {
                                  showGlassToast(
                                    context,
                                    'appointments.block_dates_success'.tr(args: [nights.toString()]),
                                    type: GlassToastType.success,
                                  );
                                }
                              } catch (e) {
                                debugPrint('[AppointmentsPage] block dates error: $e');
                                setModalState(() => isSaving = false);
                                if (mounted) {
                                  showGlassToast(
                                    context,
                                    'appointments.block_dates_failed'.tr(),
                                    isError: true,
                                  );
                                }
                              }
                            },
                      child: isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : Text(
                              'appointments.block_dates_save'.tr(),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    unitCtrl.dispose();
    noteCtrl.dispose();
  }

  Widget _buildCompactActionIcon({
    required List<List<dynamic>> icon,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.28)),
          ),
          alignment: Alignment.center,
          child: HugeIcon(icon: icon, color: color, size: 18),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final contentColumn = Column(
      children: [
        // Quick Homestay / Merchant Action Row: Block Dates + Share Booking Link
        Padding(
          padding: EdgeInsets.fromLTRB(widget.isEmbedded ? 0 : 20, 4, widget.isEmbedded ? 0 : 20, 8),
          child: Row(
            children: [
              if (_isStayBusiness) ...[
                Expanded(
                  child: InkWell(
                    onTap: _openBlockDatesSheet,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedCalendarBlock01,
                            color: isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309),
                            size: 15,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'appointments.block_dates_btn'.tr(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309),
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: InkWell(
                  onTap: _shareDirectBookingLink,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedShare08,
                          color: isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'appointments.share_booking_link_btn'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // QR Check-In Bar & Manual New Appointment Button
        Padding(
          padding: EdgeInsets.fromLTRB(widget.isEmbedded ? 0 : 20, 0, widget.isEmbedded ? 0 : 20, 10),
          child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: _openBookingQrCheckIn,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  HugeIcon(icon: HugeIcons.strokeRoundedQrCode01, color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7), size: 17),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Imbas QR',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _openNewAppointmentModal,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  const Color(0xFF42A5F5).withValues(alpha: 0.9),
                                  const Color(0xFF1976D2).withValues(alpha: 0.95),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF42A5F5).withValues(alpha: 0.25),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Colors.white, size: 17),
                                const SizedBox(width: 4),
                                Text(
                                  'appointments.new_booking'.tr(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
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
                  // Filter Chips
            SizedBox(
              height: 40,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: widget.isEmbedded ? 0 : 20),
                itemCount: _filters.length,
                itemBuilder: (context, idx) {
                  final isSelected = _selectedFilterIndex == idx;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedFilterIndex = idx),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(right: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF42A5F5)
                            : (isDark ? Colors.white.withValues(alpha: 0.05) : NgamSurfaceTokens.cardBg(isDark)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          _filters[idx],
                          style: TextStyle(
                            color: isSelected ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 16),

            // Appointments List
            Expanded(
              child: _isInitialLoading && _appointments.isEmpty
                  ? SkeletonBox.cardList()
                  : RefreshIndicator(
                      color: const Color(0xFF42A5F5),
                      displacement: 20,
                      triggerMode: RefreshIndicatorTriggerMode.anywhere,
                      onRefresh: () => _fetchBookingsHttp(silent: true),
                      child: _filteredAppointments.isEmpty
                          ? LayoutBuilder(
                              builder: (context, constraints) => SingleChildScrollView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                child: SizedBox(
                                  height: constraints.maxHeight,
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, size: 48, color: NgamSurfaceTokens.textMuted(isDark)),
                                        const SizedBox(height: 14),
                                        Text(
                                          'Tiada tempahan dijumpai',
                                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Tempahan pelanggan baharu akan dipaparkan di sini.',
                                          style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                              padding: EdgeInsets.fromLTRB(widget.isEmbedded ? 0 : 20, 0, widget.isEmbedded ? 0 : 20, 110),
                              itemCount: _filteredAppointments.length,
                              itemBuilder: (context, index) {
                        final appt = _filteredAppointments[index];
                        final status = appt['status'] as AppointmentStatus;
                        final color = NgamSurfaceTokens.readableAccent(_statusColor(status), isDark);

                        return GestureDetector(
                          onTap: () => _showBookingDetailsModal(appt),
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white.withValues(alpha: 0.04) : NgamSurfaceTokens.cardBg(isDark),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                              boxShadow: isDark
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.04),
                                        blurRadius: 12,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top Header: ID & Status Badge
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          appt['id'],
                                          style: const TextStyle(
                                            color: Color(0xFF42A5F5),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01, size: 12, color: NgamSurfaceTokens.textMuted(isDark)),
                                      ],
                                    ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: color.withValues(alpha: 0.4)),
                                    ),
                                    child: Text(
                                      _statusLabel(status),
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 12),

                              // Customer & Service
                              Text(
                                appt['customerName'],
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const HugeIcon(icon: HugeIcons.strokeRoundedBookmark01, size: 15, color: Color(0xFF42A5F5)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      appt['service'],
                                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  HugeIcon(icon: HugeIcons.strokeRoundedClock01, size: 14, color: NgamSurfaceTokens.iconMuted(isDark)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      (appt['dateTime'] ?? '').toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                                    ),
                                  ),
                                  if (!_isStayAppt(appt)) ...[
                                    const SizedBox(width: 12),
                                    HugeIcon(icon: HugeIcons.strokeRoundedUser, size: 14, color: NgamSurfaceTokens.iconMuted(isDark)),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        (appt['staff'] ?? '').toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ],
                              ),

                              ...() {
                                final isStay = _isStayAppt(appt);
                                final rMeta = appt['raw_meta'] is Map
                                    ? appt['raw_meta'] as Map
                                    : const {};
                                final roomsCnt = int.tryParse((rMeta['rooms_count'] ?? '1').toString()) ?? 1;
                                final assignedNo = (rMeta['checkin_room_no'] ?? '').toString().trim();
                                final vCode = (rMeta['voucher_code'] ?? '').toString().trim();
                                final discVal = (rMeta['discount_amount'] as num?)?.toDouble() ??
                                    double.tryParse((rMeta['discount_amount'] ?? '').toString()) ??
                                    0.0;
                                final depRaw = (rMeta['security_deposit'] ?? '').toString().trim();
                                final depVal = double.tryParse(depRaw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
                                final paxNum = int.tryParse((appt['pax'] ?? '1').toString()) ?? 1;
                                if (!isStay && discVal <= 0) return const <Widget>[];
                                final pills = <Widget>[];
                                if (isStay) {
                                  pills.add(_buildStayMiniChip(
                                    'stay_mgmt.rooms_unit'.tr(args: ['$roomsCnt']),
                                    const Color(0xFF42A5F5),
                                  ));
                                  pills.add(_buildStayMiniChip(
                                    '$paxNum Pax',
                                    const Color(0xFF10B981),
                                  ));
                                  if (assignedNo.isNotEmpty) {
                                    pills.add(_buildStayMiniChip(
                                      '#$assignedNo',
                                      const Color(0xFF00E5FF),
                                    ));
                                  }
                                  if (depVal > 0) {
                                    pills.add(_buildStayMiniChip(
                                      '${'stay_mgmt.security_deposit'.tr()}: RM${depVal.toStringAsFixed(0)}',
                                      isDark ? Colors.amberAccent : const Color(0xFFB45309),
                                    ));
                                  }
                                }
                                if (discVal > 0) {
                                  pills.add(_buildStayMiniChip(
                                    vCode.isNotEmpty
                                        ? '$vCode (-RM${discVal.toStringAsFixed(2)})'
                                        : '-RM${discVal.toStringAsFixed(2)}',
                                    const Color(0xFF38BDF8),
                                  ));
                                }
                                return <Widget>[
                                  const SizedBox(height: 8),
                                  Wrap(spacing: 6, runSpacing: 6, children: pills),
                                ];
                              }(),

                              if ((appt['notes'] ?? '').toString().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.03, lightAlpha: 0.04),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Catatan: ${appt['notes']}',
                                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontStyle: FontStyle.italic),
                                  ),
                                ),
                              ],

                              if (status == AppointmentStatus.disputed) ...[
                                const SizedBox(height: 10),
                                GestureDetector(
                                  onTap: () => _openDisputeRoomForAppointment(appt),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.orange.withValues(alpha: 0.48)),
                                    ),
                                    child: Row(
                                      children: [
                                        HugeIcon(icon: HugeIcons.strokeRoundedMessageMultiple01, color: isDark ? Colors.orangeAccent : const Color(0xFFD97706), size: 18),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${'dispute.dispute_banner_desc'.tr()} (${'dispute.open_room_btn'.tr()})',
                                            style: TextStyle(color: isDark ? Colors.orangeAccent : const Color(0xFFD97706), fontSize: 11.5, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                        HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01, size: 12, color: isDark ? Colors.orangeAccent : const Color(0xFFD97706)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],

                              const SizedBox(height: 14),
                              Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                              const SizedBox(height: 14),

                              // Price & Deposit Row
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'RM ${((appt['price'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}',
                                    style: TextStyle(
                                      color: NgamSurfaceTokens.textPrimary(isDark),
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF44CF6C).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: const Color(0xFF44CF6C).withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Text(
                                      'Deposit: RM ${((appt['deposit'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}',
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Actions Row (never overflows)
                              Row(
                                children: [
                                  _buildCompactActionIcon(
                                    icon: HugeIcons.strokeRoundedCall,
                                    color: Colors.blueAccent,
                                    tooltip: 'Panggil Telefon',
                                    onTap: () => _callCustomer(appt['phone']),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildCompactActionIcon(
                                    icon: HugeIcons.strokeRoundedMessageMultiple01,
                                    color: NgamSurfaceTokens.readableAccent(const Color(0xFF38BDF8), isDark),
                                    tooltip: 'inbox.title'.tr(),
                                    onTap: () {
                                      final custId = (appt['customer_id'] ?? appt['user_id'] ?? '').toString().trim();
                                      context.push(
                                        '/merchant-inbox',
                                        extra: {
                                          if (custId.isNotEmpty) 'customerId': custId,
                                          'customerName': appt['customerName']?.toString(),
                                          'contextType': 'booking',
                                          'contextId': appt['db_id']?.toString(),
                                        },
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 8),
                                  _buildCompactActionIcon(
                                    icon: HugeIcons.strokeRoundedMessage01,
                                    color: const Color(0xFF25D366),
                                    tooltip: 'Hantar WhatsApp Peringatan',
                                    onTap: () => _sendWhatsAppReminder(appt),
                                  ),
                                  const SizedBox(width: 10),
                                  if (status == AppointmentStatus.pending)
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF42A5F5),
                                          foregroundColor: Colors.white,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        onPressed: () => _updateStatus(appt, AppointmentStatus.confirmed),
                                        child: const Text('Terima', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                      ),
                                    )
                                  else if (status == AppointmentStatus.confirmed || status == AppointmentStatus.inProgress) ...[
                                    if (appt['payment_status'] != 'paid') ...[
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFFED1164),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                            elevation: 0,
                                          ),
                                          onPressed: () => _payAppointmentAtPos(appt),
                                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 15),
                                          label: const Text('Bayar POS', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    if (_isStayAppt(appt) && status == AppointmentStatus.confirmed)
                                      Expanded(
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF42A5F5),
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                          onPressed: () => _updateStatus(appt, AppointmentStatus.inProgress),
                                          child: Text(
                                            'stay_mgmt.checkin_btn'.tr(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                                          ),
                                        ),
                                      )
                                    else
                                      Expanded(
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF44CF6C),
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                          onPressed: () => _updateStatus(appt, AppointmentStatus.completed),
                                          child: Text(
                                            _isStayAppt(appt) ? 'stay_mgmt.checkout_btn'.tr() : 'Selesai',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                                          ),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ),
      ],
    );

    if (widget.isEmbedded) {
      return Material(
        type: MaterialType.transparency,
        child: contentColumn,
      );
    }

    final scaffold = Scaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      body: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 68),
              child: contentColumn,
            ),
            const FloatingTopBar(
              title: 'Tempahan & Temu Janji',
              subtitle: 'Slot temu janji & servis',
              fallbackRoute: '/home',
            ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        GlassNavButton.safeNavBack(context, fallbackRoute: '/home');
      },
      child: scaffold,
    );
  }

  Widget _buildStayMiniChip(String label, Color color) {
    final isDark = context.isDarkMode;
    final effectiveColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: effectiveColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: effectiveColor.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: effectiveColor,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
