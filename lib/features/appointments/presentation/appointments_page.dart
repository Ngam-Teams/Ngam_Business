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
import 'package:ngam_business/core/config/app_env_urls.dart';
import '../../../core/services/audit_service.dart';
import '../../../core/utils/ngam_ref.dart';
import '../../../widgets/glass_toast.dart';
import '../../../shared/widgets/unified_block_dates_sheet.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../settings/data/business_service.dart';
import '../../settings/models/business_capabilities.dart';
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

enum AppointmentStatus { pending, confirmed, inProgress, completed, cancelled, noShow, disputed }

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
  bool _isTimelineView = false;
  DateTime? _selectedDateFilter;
  String _selectedResourceFilter = 'all';
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  List<String> get _filters => [
        'common.all'.tr(),
        'appointments.status_pending'.tr(),
        'appointments.status_confirmed'.tr(),
        'appointments.status_completed'.tr(),
        'stay_mgmt.filter_cancelled'.tr(),
      ];

  BusinessCapabilities get _caps =>
      BusinessCapabilities.fromProfile(BusinessService.cachedProfile);

  bool get _isSportsBusiness => _caps.isSportsCourts;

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

  bool _isCourtAppt(Map<String, dynamic> appt) {
    final rawMeta = appt['raw_meta'];
    if (rawMeta is! Map) return false;
    final bt = (rawMeta['booking_type'] ?? '').toString().toLowerCase().trim();
    if (bt == 'facility' || bt == 'court' || bt == 'sports') return true;
    return (rawMeta['court_id'] ?? '').toString().trim().isNotEmpty ||
        (rawMeta['court_name'] ?? '').toString().trim().isNotEmpty;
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

    // Always show bookings paid in full or with verified deposit
    if (payStatus == 'paid' || payStatus == 'deposit_paid') return true;

    // Hide unpaid abandoned 'holding' drafts
    if (status == 'holding') return false;
    if (payStatus == 'pending' && status == 'cancelled') return false;
    if (payStatus == 'pending') return false;
    return true;
  }

  Map<String, dynamic> _mapSingleBookingRow(Map<String, dynamic> b) {
    final meta = b['booking_metadata'] is Map
        ? Map<String, dynamic>.from(b['booking_metadata'] as Map)
        : <String, dynamic>{};
    final rawStatus = (b['status'] as String? ?? 'pending').toLowerCase().trim();
    final String payStatus = (meta['payment_status']?.toString() ?? 'unpaid').toLowerCase().trim();
    final bool isPaidOnline = payStatus == 'paid';
    final bool isDepositPaid = payStatus == 'deposit_paid';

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
      case 'no_show':
        apptStatus = AppointmentStatus.noShow;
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

    final rawPrice = (b['total_price'] ?? meta['total_price'] ?? '0').toString();
    final double price = double.tryParse(rawPrice.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;

    double depositPaid = 0.0;
    if (isPaidOnline) {
      depositPaid = price;
    } else if (isDepositPaid) {
      final depCents = (meta['deposit_paid_cents'] as num?)?.toDouble() ?? 0.0;
      if (depCents > 0) {
        depositPaid = depCents / 100.0;
      } else {
        depositPaid = (meta['deposit'] as num?)?.toDouble() ??
            (meta['deposit_amount'] as num?)?.toDouble() ??
            0.0;
      }
    } else {
      depositPaid = (meta['deposit'] as num?)?.toDouble() ?? 0.0;
    }

    String serviceLabel = b['service_name']?.toString() ?? meta['category']?.toString() ?? 'appointments.service_default'.tr();
    final rawAddons = meta['addons_list'];
    if (rawAddons is List && rawAddons.isNotEmpty) {
      final addonsStr = rawAddons.map((a) => a.toString()).join(', ');
      if (!serviceLabel.contains(addonsStr)) {
        serviceLabel = '$serviceLabel + $addonsStr';
      }
    }

    final rawCheckIn = (meta['check_in_date'] ?? b['booking_date'] ?? '').toString().trim();
    final rawCheckOut = (meta['check_out_date'] ?? '').toString().trim();
    final nightsMeta = int.tryParse((meta['nights_count'] ?? '').toString()) ?? 0;
    final bool isStayMetaRow = rawCheckOut.isNotEmpty ||
        nightsMeta > 0 ||
        (meta['stay_kind'] ?? '').toString().trim().isNotEmpty;

    final List<String> noteParts = [];
    final String rawNotes = meta['notes']?.toString().trim() ?? '';
    if (rawNotes.isNotEmpty) {
      noteParts.add(rawNotes);
    }
    if (!isStayMetaRow && meta['estimated_duration_mins'] != null) {
      noteParts.add('${'appointments.duration_prefix'.tr()}: ~${meta['estimated_duration_mins']}m');
    }
    if (meta['payment_method'] != null) {
      noteParts.add('${'appointments.payment_prefix'.tr()}: ${meta['payment_method']}');
    }
    if (meta['cancellation_reason'] != null) {
      noteParts.add('${'appointments.cancel_reason_prefix'.tr()}: ${meta['cancellation_reason']}');
    }

    final rawMetaBookingRef = (meta['booking_id'] ?? meta['short_ref'])?.toString().trim();
    final bookingCreatedDt = DateTime.tryParse((b['created_at'] ?? '').toString());
    final formattedBookingRef = (rawMetaBookingRef != null && NgamRef.isValid(rawMetaBookingRef))
        ? rawMetaBookingRef.toUpperCase()
        : NgamRef.booking(b['id']?.toString(), bookingCreatedDt);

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
      formattedDateTime = '${b['booking_date'] ?? ''}, ${meta['time_range']}';
    } else {
      formattedDateTime = '${b['booking_date'] ?? ''}, ${b['booking_time'] ?? ''}';
    }

    return {
      'db_id': b['id'],
      'customer_id': (b['customer_id'] ?? b['user_id'] ?? meta['customer_auth_id'] ?? meta['customer_id'] ?? meta['user_id'] ?? '').toString(),
      'id': formattedBookingRef,
      'customerName': b['customer_name'] ?? meta['customer_name'] ?? 'appointments.customer_default'.tr(),
      'phone': (meta['phone'] != null && meta['phone'].toString().trim().isNotEmpty)
          ? meta['phone'].toString().trim()
          : '-',
      'service': serviceLabel,
      'dateTime': formattedDateTime,
      'raw_booking_date': b['booking_date']?.toString() ?? '',
      'raw_booking_time': b['booking_time']?.toString() ?? '',
      'staff_id': (b['staff_id'] ?? meta['staff_id'] ?? meta['assigned_staff_id'] ?? '').toString(),
      'court_id': (meta['court_id'] ?? '').toString(),
      'staff': meta['room_name'] ?? meta['court_name'] ?? meta['provider_name'] ?? 'appointments.staff_default'.tr(),
      'price': price,
      'deposit': depositPaid,
      'payment_status': payStatus,
      'payment_method': meta['payment_method']?.toString() ?? 'appointments.pay_at_shop_default'.tr(),
      'pax': b['pax'] ?? meta['pax'] ?? 1,
      'raw_meta': meta,
      'status': apptStatus,
      'notes': noteParts.isNotEmpty ? noteParts.join(' • ') : 'appointments.via_ngam_app'.tr(),
    };
  }

  void _applyRawBookings(List<Map<String, dynamic>> rawRows) {
    final bizId = _businessId;
    if (!mounted || bizId == null || bizId.isEmpty) return;

    final relevantBookings = rawRows
        .where((b) => _isBookingVisibleToMerchant(b, bizId))
        .toList();

    final liveList = relevantBookings.map(_mapSingleBookingRow).toList();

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
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> get _availableResources {
    final set = <String>{};
    for (final a in _appointments) {
      final s = (a['staff'] ?? '').toString().trim();
      if (s.isNotEmpty) set.add(s);
    }
    return set.toList()..sort();
  }

  bool _matchesDateFilter(Map<String, dynamic> a, DateTime targetDay) {
    final targetIso = DateFormat('yyyy-MM-dd').format(targetDay);
    final rawDate = (a['raw_booking_date'] ?? '').toString().trim();
    if (rawDate.length >= 10 && rawDate.substring(0, 10) == targetIso) {
      return true;
    }
    final meta = a['raw_meta'] is Map ? a['raw_meta'] as Map : const {};
    final inStr = (meta['check_in_date'] ?? '').toString().trim();
    final outStr = (meta['check_out_date'] ?? '').toString().trim();
    if (inStr.length >= 10 && outStr.length >= 10) {
      final inDt = DateTime.tryParse(inStr.substring(0, 10));
      final outDt = DateTime.tryParse(outStr.substring(0, 10));
      if (inDt != null && outDt != null) {
        final td = DateTime(targetDay.year, targetDay.month, targetDay.day);
        return !td.isBefore(DateTime(inDt.year, inDt.month, inDt.day)) &&
            td.isBefore(DateTime(outDt.year, outDt.month, outDt.day));
      }
    }
    return false;
  }

  List<Map<String, dynamic>> get _filteredAppointments {
    Iterable<Map<String, dynamic>> list = _appointments;

    if (_selectedFilterIndex == 1) {
      list = list.where((a) => a['status'] == AppointmentStatus.pending);
    } else if (_selectedFilterIndex == 2) {
      list = list.where((a) =>
          a['status'] == AppointmentStatus.confirmed ||
          a['status'] == AppointmentStatus.inProgress);
    } else if (_selectedFilterIndex == 3) {
      list = list.where((a) => a['status'] == AppointmentStatus.completed);
    } else if (_selectedFilterIndex == 4) {
      list = list.where((a) =>
          a['status'] == AppointmentStatus.cancelled ||
          a['status'] == AppointmentStatus.noShow);
    }

    if (_selectedDateFilter != null) {
      list = list.where((a) => _matchesDateFilter(a, _selectedDateFilter!));
    }

    if (_selectedResourceFilter != 'all') {
      list = list.where((a) => (a['staff'] ?? '').toString().trim() == _selectedResourceFilter);
    }

    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((a) {
        final blob = [
          a['id'],
          a['customerName'],
          a['phone'],
          a['service'],
          a['staff'],
          a['notes'],
        ].map((v) => (v ?? '').toString().toLowerCase()).join(' ');
        return blob.contains(q);
      });
    }

    return list.toList();
  }

  void _callCustomer(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri.parse('tel:$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      if (mounted) showGlassToast(context, 'appointments.dialer_failed'.tr(), isError: true);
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
      case AppointmentStatus.noShow:
        return 'no_show';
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

  double _securityDepositAmount(Map<String, dynamic> appt) {
    final rawMeta = appt['raw_meta'] is Map ? appt['raw_meta'] as Map : const {};
    final depRaw = (rawMeta['security_deposit'] ?? '').toString().trim();
    return double.tryParse(depRaw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
  }

  String _securityDepositStatus(Map<String, dynamic> appt) {
    final rawMeta = appt['raw_meta'] is Map ? appt['raw_meta'] as Map : const {};
    return (rawMeta['security_deposit_status'] ?? 'pending')
        .toString()
        .toLowerCase()
        .trim();
  }

  String _securityDepositStatusLabel(String st) {
    switch (st) {
      case 'collected':
        return 'appointments.sec_dep_status_collected'.tr();
      case 'refunded':
        return 'appointments.sec_dep_status_refunded'.tr();
      case 'forfeited':
        return 'appointments.sec_dep_status_forfeited'.tr();
      default:
        return 'appointments.sec_dep_status_pending'.tr();
    }
  }

  Future<void> _handleAcceptBooking(Map<String, dynamic> appt) async {
    final isStay = _isStayAppt(appt);
    final paySt = (appt['payment_status'] ?? 'unpaid').toString().toLowerCase().trim();
    final price = (appt['price'] as num?)?.toDouble() ?? 0.0;

    // Non-stay bookings or stays that already have deposit/full payment confirm directly.
    if (!isStay || paySt == 'paid' || paySt == 'deposit_paid' || price <= 0) {
      await _updateStatus(appt, AppointmentStatus.confirmed);
      return;
    }

    final secDep = _securityDepositAmount(appt);
    final defaultDep = ((price * 0.30) / 5).round() * 5.0;
    final initialDep = defaultDep > 0 && defaultDep < price
        ? defaultDep
        : double.parse((price * 0.30).toStringAsFixed(2));
    final depositCtrl = TextEditingController(
      text: initialDep == initialDep.roundToDouble()
          ? initialDep.toInt().toString()
          : initialDep.toStringAsFixed(2),
    );
    bool isFullMode = false;
    String selectedMethod = 'bank_transfer';
    bool collectSecDepNow = secDep > 0;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        final textPrimary = NgamSurfaceTokens.textPrimary(isDark);
        final textSecondary = NgamSurfaceTokens.textSecondary(isDark);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Widget methodChip(String code, String label) {
              final active = selectedMethod == code;
              return ChoiceChip(
                label: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : textSecondary,
                  ),
                ),
                selected: active,
                selectedColor: const Color(0xFF42A5F5),
                backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                side: BorderSide(
                  color: active
                      ? const Color(0xFF42A5F5)
                      : NgamSurfaceTokens.divider(isDark),
                ),
                onSelected: (_) => setModalState(() => selectedMethod = code),
              );
            }

            return AlertDialog(
              backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                'appointments.confirm_stay_payment_title'.tr(),
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'appointments.confirm_stay_payment_desc'.tr(),
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: NgamSurfaceTokens.subCardDecoration(
                        isDark: isDark,
                        radius: 14,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${appt['id']} • ${appt['customerName']}',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'RM ${price.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setModalState(() => isFullMode = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: !isFullMode
                                    ? const Color(0xFF42A5F5).withValues(alpha: 0.16)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: !isFullMode
                                      ? const Color(0xFF42A5F5)
                                      : NgamSurfaceTokens.divider(isDark),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  'appointments.mode_booking_deposit'.tr(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: !isFullMode
                                        ? const Color(0xFF42A5F5)
                                        : textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setModalState(() => isFullMode = true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isFullMode
                                    ? const Color(0xFF10B981).withValues(alpha: 0.16)
                                    : NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isFullMode
                                      ? const Color(0xFF10B981)
                                      : NgamSurfaceTokens.divider(isDark),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  'appointments.mode_full_payment'.tr(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: isFullMode
                                        ? const Color(0xFF10B981)
                                        : textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!isFullMode) ...[
                      const SizedBox(height: 12),
                      Text(
                        'appointments.deposit_amount_label'.tr(),
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: depositCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                        decoration: InputDecoration(
                          prefixText: 'RM ',
                          filled: true,
                          fillColor: NgamSurfaceTokens.subCardBg(isDark),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: NgamSurfaceTokens.divider(isDark)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: NgamSurfaceTokens.divider(isDark)),
                          ),
                        ),
                      ),
                    ] else if (secDep > 0) ...[
                      const SizedBox(height: 10),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: const Color(0xFF10B981),
                        value: collectSecDepNow,
                        onChanged: (v) =>
                            setModalState(() => collectSecDepNow = v ?? false),
                        title: Text(
                          'appointments.also_collect_sec_dep'
                              .tr(args: [secDep.toStringAsFixed(2)]),
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'appointments.payment_method_label'.tr(),
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        methodChip('bank_transfer', 'appointments.method_bank_transfer'.tr()),
                        methodChip('duitnow_qr', 'appointments.method_duitnow_qr'.tr()),
                        methodChip('cash', 'appointments.method_cash'.tr()),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(
                    'common.cancel'.tr(),
                    style: TextStyle(color: textSecondary),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isFullMode
                        ? const Color(0xFF10B981)
                        : const Color(0xFF42A5F5),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    double depVal = price;
                    if (!isFullMode) {
                      depVal = double.tryParse(depositCtrl.text.trim()) ?? 0.0;
                      if (depVal <= 0 || depVal >= price) {
                        showGlassToast(
                          context,
                          'appointments.deposit_invalid_toast'.tr(),
                          isError: true,
                        );
                        return;
                      }
                    }
                    Navigator.pop(dialogCtx, {
                      'isFull': isFullMode,
                      'depositAmount': depVal,
                      'method': selectedMethod,
                      'collectSecDep': isFullMode && secDep > 0 && collectSecDepNow,
                    });
                  },
                  child: Text(
                    'appointments.confirm_record_btn'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    depositCtrl.dispose();
    if (result == null || !mounted) return;

    final bool isFull = result['isFull'] == true;
    final double paidAmt = (result['depositAmount'] as num).toDouble();
    final double balAmt = (price - paidAmt).clamp(0.0, double.infinity);
    final String methodCode = (result['method'] ?? 'bank_transfer').toString();
    final bool secDepCollected = result['collectSecDep'] == true;
    final String methodLabel = methodCode == 'duitnow_qr'
        ? 'appointments.method_duitnow_qr'.tr()
        : (methodCode == 'cash'
            ? 'appointments.method_cash'.tr()
            : 'appointments.method_bank_transfer'.tr());
    final String newPayStatus = isFull ? 'paid' : 'deposit_paid';
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    final String bookingRef = (appt['id'] ?? '').toString();

    final rawMeta = (appt['raw_meta'] is Map)
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : <String, dynamic>{};
    final updatedMeta = <String, dynamic>{
      ...rawMeta,
      'payment_status': newPayStatus,
      'payment_method': methodLabel,
      'deposit_paid_cents': (paidAmt * 100).round(),
      'balance_due_cents': isFull ? 0 : (balAmt * 100).round(),
      if (isFull) 'paid_cents': (price * 100).round(),
      if (isFull) 'paid_at': nowIso else 'deposit_paid_at': nowIso,
      if (secDepCollected) 'security_deposit_status': 'collected',
      if (secDepCollected) 'security_deposit_collected_at': nowIso,
    };

    final oldStatus = appt['status'] as AppointmentStatus?;
    final oldPayStatus = (appt['payment_status'] ?? 'unpaid').toString();
    final oldDeposit = appt['deposit'];
    final oldMethod = appt['payment_method'];

    setState(() {
      appt['status'] = AppointmentStatus.confirmed;
      appt['payment_status'] = newPayStatus;
      appt['deposit'] = paidAmt;
      appt['payment_method'] = methodLabel;
      appt['raw_meta'] = updatedMeta;
    });

    final dbId = appt['db_id'];
    if (dbId != null) {
      try {
        var query = Supabase.instance.client.from('bookings').update({
          'status': 'confirmed',
          'total_price': price,
          'booking_metadata': updatedMeta,
        }).eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;

        final changes = AuditService.computeDiff(
          {
            'status': _appointmentStatusToDb(oldStatus),
            'payment_status': oldPayStatus,
          },
          {
            'status': 'confirmed',
            'payment_status': newPayStatus,
          },
        );
        unawaited(AuditService.log(
          action: 'BOOKING_CONFIRMED_WITH_PAYMENT',
          severity: 'info',
          targetType: 'booking',
          targetId: dbId.toString(),
          description:
              'Tempahan $bookingRef disahkan (RM ${paidAmt.toStringAsFixed(2)}, $methodLabel).',
          metadata: {
            'target_label': bookingRef,
            'booking_ref': bookingRef,
            'changes': changes,
          },
        ));

        final bizName =
            (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
        unawaited(_notifyCustomerBookingStatus(
          appt,
          title: 'Tempahan Disahkan • $bizName',
          message: isFull
              ? 'Bayaran penuh RM ${price.toStringAsFixed(2)} untuk $bookingRef diterima dan tempahan disahkan.'
              : 'Deposit RM ${paidAmt.toStringAsFixed(2)} untuk $bookingRef diterima dan tempahan disahkan. Baki RM ${balAmt.toStringAsFixed(2)} perlu dijelaskan sebelum daftar masuk.',
        ));
      } catch (e) {
        if (mounted) {
          setState(() {
            appt['status'] = oldStatus;
            appt['payment_status'] = oldPayStatus;
            appt['deposit'] = oldDeposit;
            appt['payment_method'] = oldMethod;
            appt['raw_meta'] = rawMeta;
          });
          showGlassToast(context, 'Gagal mengemas kini tempahan: $e', isError: true);
        }
        return;
      }
    }

    if (!mounted) return;
    showGlassToast(
      context,
      isFull
          ? 'appointments.stay_confirmed_paid_toast'.tr(args: [bookingRef])
          : 'appointments.stay_confirmed_deposit_toast'
              .tr(args: [bookingRef, paidAmt.toStringAsFixed(2)]),
      customColor: const Color(0xFF10B981),
    );
  }

  Future<void> _handleCheckInTap(Map<String, dynamic> appt) async {
    final isStay = _isStayAppt(appt);
    if (!isStay) {
      await _updateStatus(appt, AppointmentStatus.inProgress);
      return;
    }

    final paySt = (appt['payment_status'] ?? 'unpaid').toString().toLowerCase().trim();
    final price = (appt['price'] as num?)?.toDouble() ?? 0.0;
    final deposit = (appt['deposit'] as num?)?.toDouble() ?? 0.0;
    final balanceDue = (price - deposit).clamp(0.0, double.infinity);
    final secDep = _securityDepositAmount(appt);
    final secDepStatus = _securityDepositStatus(appt);

    final bool needsRentPayment = paySt != 'paid' && balanceDue > 0.009;
    final bool needsSecDep = secDep > 0 && secDepStatus != 'collected';

    if (!needsRentPayment && !needsSecDep) {
      await _updateStatus(appt, AppointmentStatus.inProgress);
      return;
    }

    bool secDepConfirmed = !needsSecDep;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        final textPrimary = NgamSurfaceTokens.textPrimary(isDark);
        final textSecondary = NgamSurfaceTokens.textSecondary(isDark);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                'appointments.checkin_payment_required_title'.tr(),
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'appointments.checkin_payment_required_desc'.tr(),
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: NgamSurfaceTokens.subCardDecoration(
                      isDark: isDark,
                      radius: 14,
                    ),
                    child: Column(
                      children: [
                        if (needsRentPayment)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'appointments.outstanding_balance_label'.tr(),
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'RM ${balanceDue.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: Color(0xFFF59E0B),
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        if (needsRentPayment && needsSecDep)
                          const SizedBox(height: 8),
                        if (needsSecDep)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'appointments.sec_dep_required_label'.tr(),
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'RM ${secDep.toStringAsFixed(2)}',
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.amberAccent
                                      : const Color(0xFFB45309),
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (needsSecDep) ...[
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: const Color(0xFF10B981),
                      value: secDepConfirmed,
                      onChanged: (v) =>
                          setModalState(() => secDepConfirmed = v ?? false),
                      title: Text(
                        'appointments.sec_dep_confirm_checkbox'
                            .tr(args: [secDep.toStringAsFixed(2)]),
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(
                    'common.cancel'.tr(),
                    style: TextStyle(color: textSecondary),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFED1164),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    if (needsSecDep && !secDepConfirmed) {
                      showGlassToast(
                        context,
                        'appointments.sec_dep_must_confirm_toast'.tr(),
                        isError: true,
                      );
                      return;
                    }
                    Navigator.pop(
                      dialogCtx,
                      needsRentPayment ? 'pay_and_checkin' : 'sec_dep_only_checkin',
                    );
                  },
                  child: Text(
                    needsRentPayment
                        ? 'appointments.collect_and_checkin_btn'.tr()
                        : 'appointments.confirm_sec_dep_and_checkin_btn'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (action == null || !mounted) return;

    if (action == 'pay_and_checkin') {
      await _payAppointmentAtPos(
        appt,
        targetStatus: AppointmentStatus.inProgress,
        collectSecurityDeposit: needsSecDep,
      );
      return;
    }

    // Rent already paid full; mark security deposit collected and check in!
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rawMeta = (appt['raw_meta'] is Map)
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : <String, dynamic>{};
    final updatedMeta = <String, dynamic>{
      ...rawMeta,
      'security_deposit_status': 'collected',
      'security_deposit_collected_at': nowIso,
    };
    setState(() {
      appt['raw_meta'] = updatedMeta;
      appt['status'] = AppointmentStatus.inProgress;
    });
    final dbId = appt['db_id'];
    if (dbId != null) {
      try {
        var query = Supabase.instance.client.from('bookings').update({
          'status': 'in_progress',
          'booking_metadata': updatedMeta,
        }).eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;
      } catch (e) {
        if (mounted) {
          showGlassToast(context, 'Gagal merekod deposit & daftar masuk: $e', isError: true);
        }
        return;
      }
    }
    if (!mounted) return;
    showGlassToast(
      context,
      'stay_mgmt.checkin_success_toast'.tr(args: [(appt['id'] ?? '').toString()]),
      customColor: const Color(0xFF10B981),
    );
  }

  Future<void> _handleCompleteOrCheckoutTap(Map<String, dynamic> appt) async {
    final isStay = _isStayAppt(appt);
    final paySt = (appt['payment_status'] ?? 'unpaid').toString().toLowerCase().trim();
    final price = (appt['price'] as num?)?.toDouble() ?? 0.0;
    final deposit = (appt['deposit'] as num?)?.toDouble() ?? 0.0;
    final balanceDue = (price - deposit).clamp(0.0, double.infinity);

    // STRICT: Zero unpaid completion for both Stay and Services!
    if (paySt != 'paid' && balanceDue > 0.009) {
      final proceedPay = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) {
          final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
          final textPrimary = NgamSurfaceTokens.textPrimary(isDark);
          final textSecondary = NgamSurfaceTokens.textSecondary(isDark);
          return AlertDialog(
            backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            title: Text(
              'appointments.checkout_payment_required_title'.tr(),
              style: TextStyle(
                color: textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              'appointments.checkout_payment_required_desc'
                  .tr(args: [balanceDue.toStringAsFixed(2)]),
              style: TextStyle(
                color: textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx, false),
                child: Text(
                  'common.cancel'.tr(),
                  style: TextStyle(color: textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFED1164),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => Navigator.pop(dialogCtx, true),
                child: Text(
                  'appointments.collect_and_complete_btn'.tr(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          );
        },
      );
      if (proceedPay == true && mounted) {
        await _payAppointmentAtPos(
          appt,
          targetStatus: AppointmentStatus.completed,
          promptSecurityDepositRefundIfCollected: isStay,
        );
      }
      return;
    }

    final secDep = _securityDepositAmount(appt);
    final secDepStatus = _securityDepositStatus(appt);
    if (isStay && secDep > 0 && secDepStatus == 'collected') {
      await _promptSecurityDepositRefundAndComplete(appt);
      return;
    }

    await _updateStatus(appt, AppointmentStatus.completed);
  }

  Future<void> _promptSecurityDepositRefundAndComplete(Map<String, dynamic> appt) async {
    final secDep = _securityDepositAmount(appt);
    bool isRefundFull = true;
    final reasonCtrl = TextEditingController();

    final choice = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        final textPrimary = NgamSurfaceTokens.textPrimary(isDark);
        final textSecondary = NgamSurfaceTokens.textSecondary(isDark);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                'appointments.sec_dep_refund_title'.tr(),
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'appointments.sec_dep_refund_desc'
                          .tr(args: [secDep.toStringAsFixed(2)]),
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFF10B981),
                      value: true,
                      groupValue: isRefundFull,
                      onChanged: (v) => setModalState(() => isRefundFull = v ?? true),
                      title: Text(
                        'appointments.sec_dep_refund_full'.tr(),
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFFF59E0B),
                      value: false,
                      groupValue: isRefundFull,
                      onChanged: (v) => setModalState(() => isRefundFull = v ?? false),
                      title: Text(
                        'appointments.sec_dep_forfeit_option'.tr(),
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!isRefundFull) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: reasonCtrl,
                        maxLines: 2,
                        style: TextStyle(color: textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'appointments.sec_dep_forfeit_reason_hint'.tr(),
                          hintStyle: TextStyle(color: textSecondary, fontSize: 12),
                          filled: true,
                          fillColor: NgamSurfaceTokens.subCardBg(isDark),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: NgamSurfaceTokens.divider(isDark)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text('common.cancel'.tr(), style: TextStyle(color: textSecondary)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.pop(dialogCtx, {
                    'status': isRefundFull ? 'refunded' : 'forfeited',
                    'note': reasonCtrl.text.trim(),
                  }),
                  child: Text(
                    'appointments.sec_dep_complete_checkout_btn'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    reasonCtrl.dispose();
    if (choice == null || !mounted) return;

    final String depOutcome = (choice['status'] ?? 'refunded').toString();
    final String depNote = (choice['note'] ?? '').toString();
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    final String bookingRef = (appt['id'] ?? '').toString();
    final rawMeta = (appt['raw_meta'] is Map)
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : <String, dynamic>{};
    final updatedMeta = <String, dynamic>{
      ...rawMeta,
      'security_deposit_status': depOutcome,
      'security_deposit_settled_at': nowIso,
      if (depNote.isNotEmpty) 'security_deposit_note': depNote,
    };

    setState(() {
      appt['raw_meta'] = updatedMeta;
      appt['status'] = AppointmentStatus.completed;
    });

    final dbId = appt['db_id'];
    if (dbId != null) {
      try {
        var query = Supabase.instance.client.from('bookings').update({
          'status': 'completed',
          'booking_metadata': updatedMeta,
        }).eq('id', dbId);
        if (_businessId != null && _businessId!.isNotEmpty) {
          query = query.eq('business_id', _businessId!);
        }
        await query;
        final bizName =
            (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
        unawaited(_notifyCustomerBookingStatus(
          appt,
          title: 'Daftar Keluar Selesai • $bizName',
          message: depOutcome == 'refunded'
              ? 'Daftar keluar $bookingRef selesai dan deposit keselamatan RM ${secDep.toStringAsFixed(2)} telah disahkan dipulangkan. Terima kasih!'
              : 'Daftar keluar $bookingRef selesai. Deposit keselamatan RM ${secDep.toStringAsFixed(2)} ditahan${depNote.isNotEmpty ? ' ($depNote)' : ''}.',
        ));
      } catch (e) {
        if (mounted) {
          showGlassToast(context, 'Gagal mengemas kini daftar keluar: $e', isError: true);
        }
        return;
      }
    }

    if (!mounted) return;
    showGlassToast(
      context,
      'stay_mgmt.checkout_success_toast'.tr(args: [bookingRef]),
      customColor: const Color(0xFF44CF6C),
    );
  }

  Future<void> _payAppointmentAtPos(
    Map<String, dynamic> appt, {
    AppointmentStatus? targetStatus,
    bool collectSecurityDeposit = false,
    bool promptSecurityDepositRefundIfCollected = false,
  }) async {
    if (appt['payment_status'] == 'paid') {
      showGlassToast(context, 'Tempahan ini sudah dibayar penuh.');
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
      final oldStatus = appt['status'] as AppointmentStatus?;
      final oldStatusStr = _appointmentStatusToDb(oldStatus);
      final oldPaymentStatus = (appt['payment_status'] ?? 'unpaid').toString();
      final oldPaymentMethod = appt['payment_method']?.toString();
      final newPaymentMethod = 'POS (${result.paymentMethod.toUpperCase()})';
      final bookingRef = (appt['id'] ?? '').toString();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final secDep = _securityDepositAmount(appt);
      final secDepStatus = _securityDepositStatus(appt);

      // Determine next status:
      // - Respect explicit targetStatus if provided (e.g. completed from checkout, or inProgress from check-in)
      // - Never regress an already-completed booking back to inProgress!
      // - If Stay still needs security deposit collected and wasn't confirmed in this step, keep confirmed until collected.
      final bool stayStillNeedsSecDep =
          isStay && secDep > 0 && secDepStatus != 'collected' && !collectSecurityDeposit;
      final AppointmentStatus nextStatus = targetStatus ??
          (oldStatus == AppointmentStatus.completed
              ? AppointmentStatus.completed
              : (isStay
                  ? (stayStillNeedsSecDep
                      ? AppointmentStatus.confirmed
                      : AppointmentStatus.inProgress)
                  : AppointmentStatus.completed));
      final String nextStatusDb = _appointmentStatusToDb(nextStatus);

      final rawMeta = (appt['raw_meta'] is Map)
          ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
          : <String, dynamic>{};
      final updatedMeta = <String, dynamic>{
        ...rawMeta,
        'payment_status': 'paid',
        'payment_method': newPaymentMethod,
        'paid_cents': (price * 100).round(),
        'balance_due_cents': 0,
        'paid_at': nowIso,
        if (collectSecurityDeposit) 'security_deposit_status': 'collected',
        if (collectSecurityDeposit) 'security_deposit_collected_at': nowIso,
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
            action: nextStatus == AppointmentStatus.inProgress
                ? 'BOOKING_PAID_CHECKED_IN'
                : 'BOOKING_COMPLETED',
            severity: 'info',
            targetType: 'booking',
            targetId: dbId.toString(),
            description:
                'Tempahan $bookingRef selesai dibayar (RM ${amount.toStringAsFixed(2)}): ${AuditService.summarizeChanges(changes)}.',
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
          final bizName =
              (BusinessService.cachedProfile?['business_name'] ?? 'Ngam').toString().trim();
          unawaited(_notifyCustomerBookingStatus(
            appt,
            title: nextStatus == AppointmentStatus.inProgress
                ? 'Bayaran & Daftar Masuk • $bizName'
                : 'Bayaran Diterima • $bizName',
            message: nextStatus == AppointmentStatus.inProgress
                ? 'Bayaran penuh RM ${amount.toStringAsFixed(2)} untuk tempahan $bookingRef diterima dan anda telah didaftar masuk.'
                : 'Bayaran RM ${amount.toStringAsFixed(2)} untuk tempahan $bookingRef telah selesai. Terima kasih!',
          ));
        } catch (_) {}
      }

      if (!mounted) return;
      if (promptSecurityDepositRefundIfCollected &&
          isStay &&
          secDep > 0 &&
          _securityDepositStatus(appt) == 'collected') {
        await _promptSecurityDepositRefundAndComplete(appt);
        return;
      }

      showGlassToast(
        context,
        nextStatus == AppointmentStatus.inProgress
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
    final ticketUrl = AppEnvUrls.bookingTicketUrl(shareToken: shareToken);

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
          .select('id, user_id, name, role, is_bookable')
          .eq('business_id', _businessId!)
          .inFilter('status', ['active', 'pending_invite']);
      final staffList = (staffRows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((s) => s['is_bookable'] != false && (s['name']?.toString().trim().isNotEmpty ?? false))
          .toList();
      if (staffList.isEmpty) {
        if (mounted) showGlassToast(context, 'appointments.no_active_staff'.tr());
        return;
      }

      if (!mounted) return;
      final selected = await showGlassModalBottomSheet<Map<String, dynamic>>(
        context: context,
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
                  'appointments.assign_staff_title'.tr(),
                  style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...staffList.map((s) => ListTile(
                  leading: const HugeIcon(icon: HugeIcons.strokeRoundedUser, color: Color(0xFF42A5F5)),
                  title: Text(s['name'] ?? 'appointments.staff_default'.tr(), style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark))),
                  subtitle: Text((s['role'] ?? 'staff').toString().toUpperCase(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11)),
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
      if (matched['_raw_booking_row'] is Map) {
        final rawRow = Map<String, dynamic>.from(matched['_raw_booking_row'] as Map);
        _showBookingDetailsModal(_mapSingleBookingRow(rawRow));
      } else {
        _showBookingDetailsModal(matched);
      }
    }
  }

  Future<void> _openMerchantRescheduleSheet(Map<String, dynamic> appt) async {
    final dbId = appt['db_id']?.toString() ?? '';
    if (dbId.isEmpty) return;

    final rawDateStr = (appt['raw_booking_date'] ?? '').toString().trim();
    final now = DateTime.now();
    DateTime pickedDate = DateTime.tryParse(rawDateStr.length >= 10 ? rawDateStr.substring(0, 10) : rawDateStr) ?? now;
    if (pickedDate.isBefore(DateTime(now.year, now.month, now.day))) {
      pickedDate = DateTime(now.year, now.month, now.day);
    }

    final slotList = List.generate(32, (i) {
      final mins = 8 * 60 + i * 30;
      final h = (mins ~/ 60).toString().padLeft(2, '0');
      final m = (mins % 60).toString().padLeft(2, '0');
      return '$h:$m';
    });

    String rawTime = (appt['raw_booking_time'] ?? '').toString().trim();
    String selectedTime = slotList.contains(rawTime) ? rawTime : '10:00';
    bool isSaving = false;

    await showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          return Container(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(modalCtx).viewInsets.bottom + 24),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
                  const SizedBox(height: 16),
                  Text(
                    'appointments.reschedule_title'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${appt['id']} • ${appt['customerName']}',
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: modalCtx,
                        initialDate: pickedDate,
                        firstDate: DateTime(now.year, now.month, now.day),
                        lastDate: DateTime(now.year + 1, now.month, now.day),
                      );
                      if (d != null) setModalState(() => pickedDate = d);
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Row(
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, color: Color(0xFF42A5F5), size: 18),
                          const SizedBox(width: 10),
                          Text(
                            DateFormat('EEE, d MMM yyyy').format(pickedDate),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textPrimary(isDark),
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'appointments.select_new_time'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: slotList.map((slot) {
                      final isSel = selectedTime == slot;
                      return ChoiceChip(
                        label: Text(
                          slot,
                          style: TextStyle(
                            color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        selected: isSel,
                        selectedColor: const Color(0xFF42A5F5),
                        backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                        onSelected: (_) => setModalState(() => selectedTime = slot),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF42A5F5),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              setModalState(() => isSaving = true);
                              try {
                                final newDateIso = DateFormat('yyyy-MM-dd').format(pickedDate);
                                final staffId = (appt['staff_id'] ?? '').toString().trim();
                                await Supabase.instance.client.rpc(
                                  'reschedule_customer_booking',
                                  params: {
                                    'p_booking_id': dbId,
                                    'p_new_date': newDateIso,
                                    'p_new_time': selectedTime,
                                    if (staffId.isNotEmpty) 'p_new_staff_id': staffId,
                                  },
                                );
                                if (modalCtx.mounted) Navigator.pop(modalCtx);
                                unawaited(_fetchBookingsHttp(silent: true));
                                if (mounted) {
                                  showGlassToast(
                                    context,
                                    'appointments.reschedule_success'.tr(args: [newDateIso, selectedTime]),
                                    customColor: const Color(0xFF10B981),
                                  );
                                }
                              } catch (e) {
                                setModalState(() => isSaving = false);
                                if (mounted) {
                                  final errStr = e.toString();
                                  final isOverlap = errStr.contains('23P01') || errStr.contains('23505');
                                  showGlassToast(
                                    context,
                                    isOverlap
                                        ? 'appointments.slot_overlap_error'.tr()
                                        : 'common.error_prefix'.tr(args: [errStr]),
                                    isError: true,
                                  );
                                }
                              }
                            },
                      child: isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Text(
                              'appointments.reschedule_confirm_btn'.tr(),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
  }

  Future<void> _openChangeCourtDialog(Map<String, dynamic> appt) async {
    final dbId = appt['db_id']?.toString() ?? '';
    if (dbId.isEmpty) return;

    final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
    final settings = profile?['settings'];
    final op = (settings is Map && settings['operating_hours'] is Map)
        ? settings['operating_hours'] as Map
        : const {};
    final rawCourts = op['courts'];
    final courts = <Map<String, dynamic>>[];
    if (rawCourts is List) {
      for (final c in rawCourts) {
        if (c is Map && c['is_active'] != false) {
          courts.add(Map<String, dynamic>.from(c));
        }
      }
    }
    if (courts.isEmpty) {
      if (mounted) showGlassToast(context, 'appointments.no_active_courts'.tr(), isError: true);
      return;
    }

    if (!mounted) return;
    final selected = await showGlassModalBottomSheet<Map<String, dynamic>>(
      context: context,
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
                'appointments.change_court_title'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              ...courts.map((c) {
                final cName = (c['name'] ?? '').toString();
                final sport = (c['sport_type'] ?? '').toString();
                return ListTile(
                  leading: const HugeIcon(icon: HugeIcons.strokeRoundedChampion, color: Color(0xFF10B981)),
                  title: Text(cName, style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w600)),
                  subtitle: sport.isNotEmpty
                      ? Text(sport.toUpperCase(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11))
                      : null,
                  onTap: () => Navigator.pop(ctx, c),
                );
              }),
            ],
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    final newCourtId = (selected['id'] ?? '').toString().trim();
    final newCourtName = (selected['name'] ?? '').toString().trim();
    final rawMeta = appt['raw_meta'] is Map
        ? Map<String, dynamic>.from(appt['raw_meta'] as Map)
        : <String, dynamic>{};
    final updatedMeta = <String, dynamic>{
      ...rawMeta,
      'court_id': newCourtId,
      'court_name': newCourtName,
      'provider_name': newCourtName,
    };

    try {
      var q = Supabase.instance.client.from('bookings').update({
        'booking_metadata': updatedMeta,
      }).eq('id', dbId);
      if (_businessId != null && _businessId!.isNotEmpty) {
        q = q.eq('business_id', _businessId!);
      }
      await q;
      if (mounted) {
        setState(() {
          appt['raw_meta'] = updatedMeta;
          appt['court_id'] = newCourtId;
          appt['staff'] = newCourtName;
        });
        showGlassToast(
          context,
          'appointments.change_court_success'.tr(args: [newCourtName]),
          customColor: const Color(0xFF10B981),
        );
      }
    } catch (e) {
      if (mounted) {
        final isOverlap = e.toString().contains('23P01') || e.toString().contains('23505');
        showGlassToast(
          context,
          isOverlap ? 'appointments.slot_overlap_error'.tr() : 'common.error_prefix'.tr(args: ['$e']),
          isError: true,
        );
      }
    }
  }

  Future<void> _openBlockTimeSlotsSheet() async {
    final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
    if (profile == null || !mounted) return;
    final settings = profile['settings'] is Map
        ? Map<String, dynamic>.from(profile['settings'] as Map)
        : <String, dynamic>{};
    final op = settings['operating_hours'] is Map
        ? Map<String, dynamic>.from(settings['operating_hours'] as Map)
        : <String, dynamic>{};

    final existingBlocks = <Map<String, dynamic>>[];
    if (op['blocked_slots'] is List) {
      for (final b in op['blocked_slots'] as List) {
        if (b is Map) existingBlocks.add(Map<String, dynamic>.from(b));
      }
    }

    // Load Courts or Staff as target resources
    final resources = <Map<String, String>>[
      {'id': '', 'name': 'appointments.block_all_resources'.tr()},
    ];
    if (_isSportsBusiness && op['courts'] is List) {
      for (final c in op['courts'] as List) {
        if (c is Map && c['is_active'] != false) {
          resources.add({
            'id': (c['id'] ?? '').toString(),
            'name': (c['name'] ?? '').toString(),
          });
        }
      }
    } else if (_businessId != null && _businessId!.isNotEmpty) {
      try {
        final staffRows = await Supabase.instance.client
            .from('team_members')
            .select('id, name, is_bookable')
            .eq('business_id', _businessId!)
            .inFilter('status', ['active', 'pending_invite']);
        for (final s in (staffRows as List)) {
          if (s is Map && s['is_bookable'] != false && (s['name']?.toString().trim().isNotEmpty ?? false)) {
            resources.add({
              'id': (s['id'] ?? '').toString(),
              'name': (s['name'] ?? '').toString(),
            });
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    final now = DateTime.now();
    DateTime blockDate = DateTime(now.year, now.month, now.day);
    String startTime = '12:00';
    String endTime = '14:00';
    String selectedResId = '';
    String selectedResName = resources.first['name']!;
    final reasonCtrl = TextEditingController();
    bool isSaving = false;

    final timeOptions = List.generate(33, (i) {
      final mins = 8 * 60 + i * 30;
      return '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
    });

    await showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          Future<void> persistBlocks() async {
            setModalState(() => isSaving = true);
            try {
              final bizId = (_businessId ?? profile['id']?.toString() ?? '').trim();
              if (bizId.isEmpty) return;
              final nextOp = Map<String, dynamic>.from(op);
              nextOp['blocked_slots'] = existingBlocks;
              await BusinessService().saveBusinessSettings(bizId, {'operating_hours': nextOp});
              op['blocked_slots'] = existingBlocks;
              if (mounted) {
                showGlassToast(context, 'appointments.block_slots_saved'.tr(), customColor: const Color(0xFF10B981));
              }
            } catch (e) {
              if (mounted) {
                showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
              }
            } finally {
              if (modalCtx.mounted) setModalState(() => isSaving = false);
            }
          }

          return Container(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(modalCtx).viewInsets.bottom + 24),
            constraints: BoxConstraints(maxHeight: MediaQuery.of(modalCtx).size.height * 0.88),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
                  const SizedBox(height: 14),
                  Text(
                    'appointments.block_slots_title'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'appointments.block_slots_subtitle'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                  ),
                  const SizedBox(height: 14),

                  // Date picker
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: modalCtx,
                        initialDate: blockDate,
                        firstDate: DateTime(now.year, now.month, now.day),
                        lastDate: DateTime(now.year + 1, now.month, now.day),
                      );
                      if (d != null) setModalState(() => blockDate = d);
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: NgamSurfaceTokens.subCardBg(isDark),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      child: Row(
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, color: Color(0xFFF59E0B), size: 17),
                          const SizedBox(width: 8),
                          Text(
                            DateFormat('EEE, d MMM yyyy').format(blockDate),
                            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Start / End dropdowns
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: startTime,
                          dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
                          decoration: InputDecoration(
                            labelText: 'appointments.block_start_time'.tr(),
                            filled: true,
                            fillColor: NgamSurfaceTokens.subCardBg(isDark),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                          items: timeOptions.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => startTime = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: endTime,
                          dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
                          decoration: InputDecoration(
                            labelText: 'appointments.block_end_time'.tr(),
                            filled: true,
                            fillColor: NgamSurfaceTokens.subCardBg(isDark),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                          items: timeOptions.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => endTime = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Resource selector
                  if (resources.length > 1) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: resources.map((r) {
                        final isSel = selectedResId == r['id'];
                        return ChoiceChip(
                          label: Text(
                            r['name']!,
                            style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFFF59E0B),
                          backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                          onSelected: (_) => setModalState(() {
                            selectedResId = r['id']!;
                            selectedResName = r['name']!;
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],

                  TextField(
                    controller: reasonCtrl,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'appointments.block_slot_reason_hint'.tr(),
                      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subCardBg(isDark),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              if (endTime.compareTo(startTime) <= 0) {
                                showGlassToast(context, 'appointments.block_invalid_range'.tr(), isError: true);
                                return;
                              }
                              final newBlock = <String, dynamic>{
                                'id': 'blk_${DateTime.now().millisecondsSinceEpoch}',
                                'date': DateFormat('yyyy-MM-dd').format(blockDate),
                                'start_time': startTime,
                                'end_time': endTime,
                                if (selectedResId.isNotEmpty)
                                  (_isSportsBusiness ? 'court_id' : 'staff_id'): selectedResId,
                                'resource_name': selectedResName,
                                'reason': reasonCtrl.text.trim(),
                              };
                              setModalState(() {
                                existingBlocks.insert(0, newBlock);
                                reasonCtrl.clear();
                              });
                              await persistBlocks();
                            },
                      child: isSaving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                          : Text('appointments.block_slot_add_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),

                  if (existingBlocks.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      'appointments.blocked_slots_active'.tr(args: ['${existingBlocks.length}']),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    ...List.generate(existingBlocks.length, (idx) {
                      final b = existingBlocks[idx];
                      final label = '${b['date'] ?? ''} • ${b['start_time'] ?? ''}–${b['end_time'] ?? ''}';
                      final sub = [
                        if ((b['resource_name'] ?? '').toString().isNotEmpty) b['resource_name'].toString(),
                        if ((b['reason'] ?? '').toString().isNotEmpty) b['reason'].toString(),
                      ].join(' • ');
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subCardBg(isDark),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(label, style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w700, fontSize: 12.5)),
                                  if (sub.isNotEmpty)
                                    Text(sub, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Colors.redAccent, size: 18),
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      setModalState(() => existingBlocks.removeAt(idx));
                                      await persistBlocks();
                                    },
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    reasonCtrl.dispose();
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
                                value:
                                    'RM ${depositVal.toStringAsFixed(2)} • ${_securityDepositStatusLabel(_securityDepositStatus(appt))}',
                                valueColor: _securityDepositStatus(appt) == 'collected' ||
                                        _securityDepositStatus(appt) == 'refunded'
                                    ? const Color(0xFF44CF6C)
                                    : (isDark ? Colors.amberAccent : const Color(0xFFB45309)),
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
                                  ? 'appointments.status_paid_full'.tr()
                                  : (appt['payment_status'] == 'deposit_paid'
                                      ? 'appointments.status_deposit_paid_balance'.tr(args: [
                                          ((price - ((appt['deposit'] as num?)?.toDouble() ?? 0.0))
                                                  .clamp(0.0, double.infinity))
                                              .toStringAsFixed(2),
                                        ])
                                      : (appt['payment_status'] == 'refund_pending'
                                          ? 'appointments.status_refund_pending'.tr()
                                          : 'appointments.status_unpaid_counter'.tr())),
                              valueColor: appt['payment_status'] == 'paid'
                                  ? const Color(0xFF44CF6C)
                                  : (appt['payment_status'] == 'deposit_paid'
                                      ? const Color(0xFF42A5F5)
                                      : (isDark ? Colors.orangeAccent : const Color(0xFFD97706))),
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
                    final isCourt = _isCourtAppt(appt);
                    return <Widget>[
                      if ((status == AppointmentStatus.pending || status == AppointmentStatus.confirmed) && !isStay) ...[
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF42A5F5),
                                  side: BorderSide(color: const Color(0xFF42A5F5).withValues(alpha: 0.5)),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: () {
                                  Navigator.pop(modalCtx);
                                  _openMerchantRescheduleSheet(appt);
                                },
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, size: 16),
                                label: Text(
                                  'appointments.reschedule_btn'.tr(),
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                ),
                              ),
                            ),
                            if (isCourt) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF10B981),
                                    side: BorderSide(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(modalCtx);
                                    _openChangeCourtDialog(appt);
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedChampion, size: 16),
                                  label: Text(
                                    'appointments.change_court_btn'.tr(),
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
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
                                child: Text('appointments.cancel_booking'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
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
                                  _handleAcceptBooking(appt);
                                },
                                child: Text('appointments.accept_booking'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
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
                                    if (isStay && status == AppointmentStatus.confirmed) {
                                      _handleCheckInTap(appt);
                                    } else {
                                      _payAppointmentAtPos(appt);
                                    }
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 18),
                                  label: Text('appointments.pay_pos_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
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
                                    _handleCheckInTap(appt);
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
                                      _handleCompleteOrCheckoutTap(appt);
                                    },
                                    icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                                    label: Text('appointments.mark_completed_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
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
                                    _handleCompleteOrCheckoutTap(appt);
                                  },
                                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                                  label: Text(
                                    isStay ? 'stay_mgmt.checkout_btn'.tr() : 'appointments.mark_completed_btn'.tr(),
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ],
                          ] else if (status == AppointmentStatus.completed && appt['payment_status'] != 'paid') ...[
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFED1164),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () {
                                  Navigator.pop(modalCtx);
                                  _payAppointmentAtPos(
                                    appt,
                                    targetStatus: AppointmentStatus.completed,
                                  );
                                },
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 18),
                                label: Text('appointments.pay_pos_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ] else ...[
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () => Navigator.pop(modalCtx),
                                child: Text('common.close'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (status == AppointmentStatus.confirmed || status == AppointmentStatus.inProgress) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFF59E0B),
                                  side: BorderSide(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: () {
                                  Navigator.pop(modalCtx);
                                  _updateStatus(appt, AppointmentStatus.noShow);
                                },
                                child: Text(
                                  'appointments.mark_no_show_btn'.tr(),
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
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
    final priceCtrl = TextEditingController(text: '0.00');
    final depositCtrl = TextEditingController(text: '0.00');
    final notesCtrl = TextEditingController();

    final now = DateTime.now();
    DateTime walkInDate = DateTime(now.year, now.month, now.day);
    final List<String> walkInSlots24h = List.generate(31, (i) {
      final mins = 8 * 60 + i * 30;
      return '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
    });
    String selectedTime24h = '10:00';
    double selectedCourtDurationHrs = 1.0;
    int selectedServiceDurationMins = 60;
    String? selectedServiceId;
    String? selectedStaffId;
    String? selectedStaffName;
    int selectedCourtIdx = 0;

    // Load active Stay rooms, Sports courts, Services, and Bookable Staff from Supabase
    List<Map<String, dynamic>> stayRooms = [];
    List<Map<String, dynamic>> sportsCourts = [];
    List<Map<String, dynamic>> dbServices = [];
    List<Map<String, dynamic>> dbStaff = [];
    final bool isStayBiz = _isStayBusiness;
    final bool isSportsBiz = _isSportsBusiness;
    if (_businessId != null && _businessId!.isNotEmpty) {
      try {
        final sRow = await Supabase.instance.client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', _businessId!)
            .maybeSingle();
        final oh = sRow?['operating_hours'];
        if (oh is Map) {
          if (isStayBiz && oh['rooms'] is List) {
            stayRooms = (oh['rooms'] as List)
                .whereType<Map>()
                .map((r) => Map<String, dynamic>.from(r))
                .where((r) => r['is_active'] != false && (r['name'] ?? '').toString().trim().isNotEmpty)
                .toList();
          }
          if (isSportsBiz && oh['courts'] is List) {
            sportsCourts = (oh['courts'] as List)
                .whereType<Map>()
                .map((c) => Map<String, dynamic>.from(c))
                .where((c) => c['is_active'] != false && (c['name'] ?? '').toString().trim().isNotEmpty)
                .toList();
          }
        }
      } catch (_) {}

      if (!isStayBiz && !isSportsBiz) {
        try {
          final prodRows = await Supabase.instance.client
              .from('business_products')
              .select('id, name, price, duration_minutes, item_type, is_active')
              .eq('shop_id', _businessId!)
              .eq('is_active', true)
              .order('created_at', ascending: true);
          final allActive = (prodRows as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .where((r) => (r['name']?.toString().trim().isNotEmpty ?? false))
              .toList();
          final svcsOnly = allActive
              .where((r) => (r['item_type']?.toString().toLowerCase() ?? '') == 'service')
              .toList();
          dbServices = svcsOnly.isNotEmpty ? svcsOnly : allActive;
        } catch (_) {}

        try {
          final staffRows = await Supabase.instance.client
              .from('team_members')
              .select('id, name, role, is_bookable')
              .eq('business_id', _businessId!)
              .inFilter('status', ['active', 'pending_invite']);
          dbStaff = (staffRows as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .where((s) => s['is_bookable'] != false && (s['name']?.toString().trim().isNotEmpty ?? false))
              .toList();
        } catch (_) {}
      }
    }

    final bool useStayMode = isStayBiz && stayRooms.isNotEmpty;
    final bool useCourtMode = !useStayMode && isSportsBiz && sportsCourts.isNotEmpty;

    double computeWalkInCourtPrice(Map<String, dynamic> court, DateTime dt, String start24, double hrs) {
      final isWeekend = dt.weekday == DateTime.saturday || dt.weekday == DateTime.sunday;
      final startHour = int.tryParse(start24.split(':').first) ?? 10;
      final nightStart = (court['night_start_hour'] as num?)?.toInt() ?? 18;
      final dayRate = (court['day_rate'] as num?)?.toDouble() ??
          (court['hourly_rate'] as num?)?.toDouble() ??
          (court['price_per_hour'] as num?)?.toDouble() ??
          60.0;
      final nightRate = (court['night_rate'] as num?)?.toDouble() ?? dayRate;
      final weekendRate = (court['weekend_rate'] as num?)?.toDouble() ?? 0.0;
      double rate = startHour >= nightStart ? nightRate : dayRate;
      if (isWeekend && weekendRate > rate) rate = weekendRate;
      return rate * hrs;
    }

    if (useCourtMode) {
      final c = sportsCourts[0];
      serviceCtrl.text = (c['name'] ?? '').toString();
      priceCtrl.text = computeWalkInCourtPrice(c, walkInDate, selectedTime24h, selectedCourtDurationHrs).toStringAsFixed(2);
    } else if (!useStayMode && dbServices.isNotEmpty) {
      final s = dbServices.first;
      selectedServiceId = s['id']?.toString();
      serviceCtrl.text = (s['name'] ?? '').toString().trim();
      selectedServiceDurationMins = (s['duration_minutes'] as num?)?.toInt() ?? 60;
      priceCtrl.text = ((s['price'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    }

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
                      hintText: 'Amirul Hakim / Syarikat ABC',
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
                      hintText: '01115892468',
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
                  ] else if (useCourtMode) ...[
                    // Court Mode Walk-In
                    Text(
                      'appointments.walkin_select_court'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(sportsCourts.length, (i) {
                          final c = sportsCourts[i];
                          final isSel = selectedCourtIdx == i;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                (c['name'] ?? 'Court ${i + 1}').toString(),
                                style: TextStyle(
                                  color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              selected: isSel,
                              selectedColor: const Color(0xFF10B981),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() {
                                selectedCourtIdx = i;
                                serviceCtrl.text = (c['name'] ?? '').toString();
                                priceCtrl.text = computeWalkInCourtPrice(
                                  c,
                                  walkInDate,
                                  selectedTime24h,
                                  selectedCourtDurationHrs,
                                ).toStringAsFixed(2);
                              }),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Date Picker
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: modalCtx,
                          initialDate: walkInDate,
                          firstDate: DateTime(now.year, now.month, now.day),
                          lastDate: DateTime(now.year + 1, now.month, now.day),
                        );
                        if (picked != null) {
                          setModalState(() {
                            walkInDate = DateTime(picked.year, picked.month, picked.day);
                            priceCtrl.text = computeWalkInCourtPrice(
                              sportsCourts[selectedCourtIdx],
                              walkInDate,
                              selectedTime24h,
                              selectedCourtDurationHrs,
                            ).toStringAsFixed(2);
                          });
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: Row(
                          children: [
                            const HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, color: Color(0xFF42A5F5), size: 17),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('EEE, d MMM yyyy').format(walkInDate),
                              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Duration Selector (1h / 1.5h / 2h / 3h)
                    Text(
                      'appointments.walkin_duration'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [1.0, 1.5, 2.0, 3.0].map((hrs) {
                        final isSel = selectedCourtDurationHrs == hrs;
                        final label = hrs % 1 == 0 ? '${hrs.toInt()}h' : '${hrs}h';
                        return ChoiceChip(
                          label: Text(label, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.bold)),
                          selected: isSel,
                          selectedColor: const Color(0xFF42A5F5),
                          backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                          onSelected: (_) => setModalState(() {
                            selectedCourtDurationHrs = hrs;
                            priceCtrl.text = computeWalkInCourtPrice(
                              sportsCourts[selectedCourtIdx],
                              walkInDate,
                              selectedTime24h,
                              selectedCourtDurationHrs,
                            ).toStringAsFixed(2);
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),

                    // 24h Start Time Slots
                    Text(
                      'appointments.walkin_start_time'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: walkInSlots24h.map((t) {
                          final isSel = selectedTime24h == t;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(t, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5, fontWeight: FontWeight.bold)),
                              selected: isSel,
                              selectedColor: const Color(0xFF10B981),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() {
                                selectedTime24h = t;
                                priceCtrl.text = computeWalkInCourtPrice(
                                  sportsCourts[selectedCourtIdx],
                                  walkInDate,
                                  selectedTime24h,
                                  selectedCourtDurationHrs,
                                ).toStringAsFixed(2);
                              }),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ] else ...[
                    // Service Mode Walk-In (Real DB services & real bookable staff)
                    TextField(
                      controller: serviceCtrl,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                      onChanged: (v) {
                        final match = dbServices.where(
                          (s) => (s['name']?.toString().trim().toLowerCase() ?? '') == v.trim().toLowerCase(),
                        );
                        setModalState(() {
                          selectedServiceId = match.isNotEmpty ? match.first['id']?.toString() : null;
                        });
                      },
                      decoration: InputDecoration(
                        labelText: 'appointments.walkin_service_label'.tr(),
                        hintText: 'appointments.walkin_service_hint'.tr(),
                        hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                        labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                        filled: true,
                        fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                    if (dbServices.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: dbServices.map((srv) {
                            final sid = srv['id']?.toString();
                            final sname = (srv['name'] ?? '').toString().trim();
                            final dur = (srv['duration_minutes'] as num?)?.toInt() ?? 60;
                            final pr = (srv['price'] as num?)?.toDouble() ?? 0.0;
                            final isSel = selectedServiceId == sid;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  '$sname (${dur}m)',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                                selected: isSel,
                                selectedColor: const Color(0xFF42A5F5),
                                backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                                side: BorderSide(color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark)),
                                onSelected: (_) => setModalState(() {
                                  selectedServiceId = sid;
                                  serviceCtrl.text = sname;
                                  selectedServiceDurationMins = dur;
                                  if (pr > 0) priceCtrl.text = pr.toStringAsFixed(2);
                                }),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Staff Picker from Real DB bookable team_members
                    Text(
                      'appointments.walkin_staff_label'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    if (dbStaff.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text(
                              'queue.any_staff'.tr(),
                              style: TextStyle(
                                color: selectedStaffId == null ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 12,
                              ),
                            ),
                            selected: selectedStaffId == null,
                            selectedColor: const Color(0xFF42A5F5),
                            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            onSelected: (_) => setModalState(() {
                              selectedStaffId = null;
                              selectedStaffName = null;
                            }),
                          ),
                          ...dbStaff.map((s) {
                            final id = s['id']?.toString() ?? '';
                            final nm = s['name']?.toString() ?? '';
                            final isSel = selectedStaffId == id;
                            return ChoiceChip(
                              label: Text(nm, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                              selected: isSel,
                              selectedColor: const Color(0xFF42A5F5),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() {
                                selectedStaffId = id;
                                selectedStaffName = nm;
                              }),
                            );
                          }),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      TextField(
                        controller: staffCtrl,
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'appointments.walkin_staff_hint'.tr(),
                          hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                          filled: true,
                          fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Full Date Picker
                    Text(
                      'appointments.walkin_date_time_label'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: modalCtx,
                          initialDate: walkInDate,
                          firstDate: DateTime(now.year, now.month, now.day),
                          lastDate: DateTime(now.year + 1, now.month, now.day),
                        );
                        if (picked != null) {
                          setModalState(() => walkInDate = DateTime(picked.year, picked.month, picked.day));
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: Row(
                          children: [
                            const HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, color: Color(0xFF42A5F5), size: 17),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('EEE, d MMM yyyy').format(walkInDate),
                              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 24h Time Slots (HH:mm)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: walkInSlots24h.map((t) {
                          final isSel = selectedTime24h == t;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(t, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5, fontWeight: FontWeight.bold)),
                              selected: isSel,
                              selectedColor: const Color(0xFF10B981),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              onSelected: (_) => setModalState(() => selectedTime24h = t),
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
                            labelText: 'appointments.walkin_price_label'.tr(),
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
                            labelText: 'appointments.walkin_deposit_label'.tr(),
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

                  // 7. Notes
                  TextField(
                    controller: notesCtrl,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'appointments.walkin_notes_label'.tr(),
                      hintText: 'appointments.walkin_notes_hint'.tr(),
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
                          showGlassToast(context, 'appointments.enter_customer_name'.tr(), isError: true);
                          return;
                        }

                        final bookingId = NgamRef.booking();
                        String service;
                        String bookingDateIso;
                        String bookingTimeStr;
                        String? staffIdToSave;
                        Map<String, dynamic> rawMeta;

                        String formatEndTime(String start24, int addMins) {
                          final parts = start24.split(':');
                          final startMins = (int.tryParse(parts[0]) ?? 10) * 60 + (int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0);
                          final endMins = (startMins + addMins) % (24 * 60);
                          return '${(endMins ~/ 60).toString().padLeft(2, '0')}:${(endMins % 60).toString().padLeft(2, '0')}';
                        }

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
                            'payment_status': (deposit >= priceVal && priceVal > 0)
                                ? 'paid'
                                : (deposit > 0 ? 'deposit_paid' : 'unpaid'),
                            if (deposit > 0 && deposit < priceVal)
                              'deposit_paid_cents': (deposit * 100).round(),
                            'payment_method': 'Walk-In Counter',
                            'notes': notes,
                          };
                        } else if (useCourtMode) {
                          final court = sportsCourts[selectedCourtIdx];
                          final courtId = (court['id'] ?? '').toString().trim();
                          final courtName = (court['name'] ?? '').toString().trim();
                          final durMins = (selectedCourtDurationHrs * 60).round();
                          final endTimeStr = formatEndTime(selectedTime24h, durMins);
                          bookingDateIso = DateFormat('yyyy-MM-dd').format(walkInDate);
                          bookingTimeStr = selectedTime24h;
                          service = courtName;
                          rawMeta = <String, dynamic>{
                            'booking_id': bookingId,
                            'short_ref': bookingId,
                            'source': 'walk_in',
                            'booking_type': 'facility',
                            'phone': phone,
                            'court_id': courtId,
                            'court_name': courtName,
                            'sport_type': (court['sport_type'] ?? '').toString(),
                            'provider_name': courtName,
                            'duration_hours': selectedCourtDurationHrs,
                            'estimated_duration_mins': durMins,
                            'time_range': '$selectedTime24h – $endTimeStr',
                            'total_price': priceVal,
                            'deposit': deposit,
                            'payment_status': (deposit >= priceVal && priceVal > 0)
                                ? 'paid'
                                : (deposit > 0 ? 'deposit_paid' : 'unpaid'),
                            if (deposit > 0 && deposit < priceVal)
                              'deposit_paid_cents': (deposit * 100).round(),
                            'payment_method': 'Walk-In Counter',
                            'notes': notes,
                          };
                        } else {
                          service = serviceCtrl.text.trim();
                          final staffDisplay = selectedStaffName ??
                              (staffCtrl.text.trim().isEmpty ? 'appointments.staff_default'.tr() : staffCtrl.text.trim());
                          if (service.isEmpty) {
                            showGlassToast(context, 'appointments.enter_service_name'.tr(), isError: true);
                            return;
                          }
                          bookingDateIso = DateFormat('yyyy-MM-dd').format(walkInDate);
                          bookingTimeStr = selectedTime24h;
                          staffIdToSave = selectedStaffId;
                          final endTimeStr = formatEndTime(selectedTime24h, selectedServiceDurationMins);
                          rawMeta = <String, dynamic>{
                            'booking_id': bookingId,
                            'short_ref': bookingId,
                            'source': 'walk_in',
                            'booking_type': 'service',
                            'phone': phone,
                            if (selectedServiceId != null) 'service_id': selectedServiceId,
                            if (selectedStaffId != null) 'staff_id': selectedStaffId,
                            if (selectedStaffId != null) 'assigned_staff_id': selectedStaffId,
                            'provider_name': staffDisplay,
                            'estimated_duration_mins': selectedServiceDurationMins,
                            'time_range': '$selectedTime24h – $endTimeStr',
                            'total_price': priceVal,
                            'deposit': deposit,
                            'payment_status': (deposit >= priceVal && priceVal > 0)
                                ? 'paid'
                                : (deposit > 0 ? 'deposit_paid' : 'unpaid'),
                            if (deposit > 0 && deposit < priceVal)
                              'deposit_paid_cents': (deposit * 100).round(),
                            'payment_method': 'Walk-In Counter',
                            'notes': notes,
                          };
                        }

                        // Persist directly to Supabase bookings table
                        try {
                          final profile = await BusinessService().getBusinessProfile();
                          final bId = profile?['id']?.toString() ?? _businessId;
                          if (bId == null || bId.isEmpty) {
                            if (mounted) showGlassToast(context, 'appointments.profile_not_found'.tr(), isError: true);
                            return;
                          }
                          final insertPayload = <String, dynamic>{
                            'business_id': bId,
                            'customer_name': name,
                            'service_name': service,
                            'booking_date': bookingDateIso,
                            'booking_time': bookingTimeStr,
                            'pax': useStayMode ? walkInPax : 1,
                            'total_price': priceVal,
                            'status': 'confirmed',
                            'booking_metadata': rawMeta,
                            if (staffIdToSave != null && staffIdToSave.isNotEmpty) 'staff_id': staffIdToSave,
                          };
                          await Supabase.instance.client.from('bookings').insert(insertPayload).select().single();

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                          unawaited(_fetchBookingsHttp(silent: true));
                          if (mounted) {
                            showGlassToast(
                              context,
                              'appointments.walkin_created_toast'.tr(args: [bookingId]),
                              customColor: const Color(0xFF10B981),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            final errStr = e.toString();
                            final isOverlap = errStr.contains('23P01') || errStr.contains('23505');
                            final msg = isOverlap
                                ? (useStayMode ? 'stay_mgmt.walkin_overlap_error'.tr() : 'appointments.slot_overlap_error'.tr())
                                : 'common.error_prefix'.tr(args: [errStr]);
                            showGlassToast(context, msg, isError: true);
                          }
                        }
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                          const SizedBox(width: 8),
                          Text('appointments.confirm_booking_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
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
      case AppointmentStatus.noShow:
        return const Color(0xFFF59E0B);
      case AppointmentStatus.cancelled:
        return Colors.redAccent;
      case AppointmentStatus.disputed:
        return const Color(0xFFF97316);
    }
  }

  String _statusLabel(AppointmentStatus status) {
    switch (status) {
      case AppointmentStatus.pending:
        return 'appointments.status_pending'.tr();
      case AppointmentStatus.confirmed:
        return 'appointments.status_confirmed'.tr();
      case AppointmentStatus.inProgress:
        return 'appointments.status_in_progress'.tr();
      case AppointmentStatus.completed:
        return 'appointments.status_completed'.tr();
      case AppointmentStatus.noShow:
        return 'appointments.status_no_show'.tr();
      case AppointmentStatus.cancelled:
        return 'appointments.status_cancelled'.tr();
      case AppointmentStatus.disputed:
        return 'appointments.status_disputed'.tr();
    }
  }

  Future<void> _shareDirectBookingLink() async {
    try {
      final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
      final bizId = (_businessId ?? profile?['id']?.toString() ?? '').trim();
      if (bizId.isEmpty) return;
      final handle = (profile?['business_handle'] ?? profile?['handle'] ?? '').toString().trim();
      final url = AppEnvUrls.storeUrl(handle: handle, businessId: bizId);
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
    if (_isStayBusiness) {
      await showUnifiedBlockDatesSheet(
        context,
        onBookingsChanged: () => _fetchBookingsHttp(silent: true),
      );
    } else {
      await _openBlockTimeSlotsSheet();
    }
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

  int _parseBookingStartMinutes(String raw) {
    final clean = raw.trim().toUpperCase();
    final m12 = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$').firstMatch(clean);
    if (m12 != null) {
      int h = int.tryParse(m12.group(1)!) ?? 0;
      final min = int.tryParse(m12.group(2)!) ?? 0;
      final ap = m12.group(3)!;
      if (ap == 'PM' && h < 12) h += 12;
      if (ap == 'AM' && h == 12) h = 0;
      return h * 60 + min;
    }
    final m24 = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(clean);
    if (m24 != null) {
      final h = int.tryParse(m24.group(1)!) ?? 0;
      final min = int.tryParse(m24.group(2)!) ?? 0;
      return h * 60 + min;
    }
    return 9 * 60;
  }

  Widget _buildTimelineSchedule(bool isDark) {
    final targetDate = _selectedDateFilter ?? DateTime.now();
    final dayBookings = _filteredAppointments
        .where((a) => _matchesDateFilter(a, targetDate))
        .toList()
      ..sort((a, b) => _parseBookingStartMinutes((a['raw_booking_time'] ?? '').toString())
          .compareTo(_parseBookingStartMinutes((b['raw_booking_time'] ?? '').toString())));

    final hours = List.generate(16, (i) => 8 + i); // 08:00 .. 23:00
    final hPad = widget.isEmbedded ? 0.0 : 20.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Timeline Date Header Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.14 : 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                IconButton(
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                  onPressed: () => setState(() => _selectedDateFilter = targetDate.subtract(const Duration(days: 1))),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01, color: Color(0xFF42A5F5), size: 18),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${DateFormat('EEE, d MMM yyyy').format(targetDate)} • ${'appointments.timeline_count'.tr(args: ['${dayBookings.length}'])}',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                  onPressed: () => setState(() => _selectedDateFilter = targetDate.add(const Duration(days: 1))),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedArrowRight01, color: Color(0xFF42A5F5), size: 18),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (dayBookings.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: NgamSurfaceTokens.border(isDark)),
              ),
              child: Column(
                children: [
                  HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, size: 40, color: NgamSurfaceTokens.textMuted(isDark)),
                  const SizedBox(height: 10),
                  Text(
                    'appointments.timeline_empty_day'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
            )
          else
            ...hours.map((hr) {
              final hourLabel = '${hr.toString().padLeft(2, '0')}:00';
              final slotAppts = dayBookings.where((a) {
                final mins = _parseBookingStartMinutes((a['raw_booking_time'] ?? '').toString());
                return mins >= hr * 60 && mins < (hr + 1) * 60;
              }).toList();

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 52,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          hourLabel,
                          style: TextStyle(
                            color: slotAppts.isNotEmpty
                                ? const Color(0xFF42A5F5)
                                : NgamSurfaceTokens.textMuted(isDark),
                            fontSize: 12,
                            fontWeight: slotAppts.isNotEmpty ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: slotAppts.isEmpty
                          ? Container(
                              height: 28,
                              alignment: Alignment.centerLeft,
                              child: Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                            )
                          : Column(
                              children: slotAppts.map((appt) {
                                final status = appt['status'] as AppointmentStatus;
                                final sColor = NgamSurfaceTokens.readableAccent(_statusColor(status), isDark);
                                final meta = appt['raw_meta'] is Map ? appt['raw_meta'] as Map : const {};
                                final timeWindow = (meta['time_range'] ?? appt['raw_booking_time'] ?? '').toString();
                                return GestureDetector(
                                  onTap: () => _showBookingDetailsModal(appt),
                                  child: Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: sColor.withValues(alpha: isDark ? 0.14 : 0.1),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border(
                                        left: BorderSide(color: sColor, width: 4),
                                        top: BorderSide(color: sColor.withValues(alpha: 0.25)),
                                        right: BorderSide(color: sColor.withValues(alpha: 0.25)),
                                        bottom: BorderSide(color: sColor.withValues(alpha: 0.25)),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${appt['customerName']} • ${appt['service']}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              _statusLabel(status),
                                              style: TextStyle(color: sColor, fontSize: 10.5, fontWeight: FontWeight.w800),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            HugeIcon(icon: HugeIcons.strokeRoundedClock01, size: 12, color: NgamSurfaceTokens.textSecondary(isDark)),
                                            const SizedBox(width: 4),
                                            Text(
                                              timeWindow,
                                              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5, fontWeight: FontWeight.w600),
                                            ),
                                            const SizedBox(width: 10),
                                            HugeIcon(
                                              icon: _isCourtAppt(appt) ? HugeIcons.strokeRoundedChampion : HugeIcons.strokeRoundedUser,
                                              size: 12,
                                              color: NgamSurfaceTokens.textSecondary(isDark),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                (appt['staff'] ?? '').toString(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAppointmentCard(Map<String, dynamic> appt, bool isDark) {
    final status = appt['status'] as AppointmentStatus;
    final color = NgamSurfaceTokens.readableAccent(_statusColor(status), isDark);
    final isStay = _isStayAppt(appt);
    final isCourt = _isCourtAppt(appt);
    final rMeta = appt['raw_meta'] is Map ? appt['raw_meta'] as Map : const {};
    final double priceVal = (appt['price'] as num?)?.toDouble() ?? 0.0;
    final double depPaidVal = (appt['deposit'] as num?)?.toDouble() ?? 0.0;
    final String paySt = (appt['payment_status'] ?? 'unpaid').toString();
    final double balanceDue = (priceVal - depPaidVal).clamp(0.0, double.infinity);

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
                HugeIcon(
                  icon: isCourt ? HugeIcons.strokeRoundedChampion : HugeIcons.strokeRoundedBookmark01,
                  size: 15,
                  color: isCourt ? const Color(0xFF10B981) : const Color(0xFF42A5F5),
                ),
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
                if (!isStay) ...[
                  const SizedBox(width: 12),
                  HugeIcon(
                    icon: isCourt ? HugeIcons.strokeRoundedLocation01 : HugeIcons.strokeRoundedUser,
                    size: 14,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                  ),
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

            // Niche Metadata Pills (Stay / Court / Discount)
            ...() {
              final roomsCnt = int.tryParse((rMeta['rooms_count'] ?? '1').toString()) ?? 1;
              final assignedNo = (rMeta['checkin_room_no'] ?? '').toString().trim();
              final vCode = (rMeta['voucher_code'] ?? '').toString().trim();
              final discVal = (rMeta['discount_amount'] as num?)?.toDouble() ??
                  double.tryParse((rMeta['discount_amount'] ?? '').toString()) ??
                  0.0;
              final depRaw = (rMeta['security_deposit'] ?? '').toString().trim();
              final secDepVal = double.tryParse(depRaw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
              final paxNum = int.tryParse((appt['pax'] ?? '1').toString()) ?? 1;
              final sportType = (rMeta['sport_type'] ?? '').toString().trim();
              final courtName = (rMeta['court_name'] ?? '').toString().trim();
              final durHrs = (rMeta['duration_hours'] as num?)?.toDouble();

              final pills = <Widget>[];
              if (isStay) {
                pills.add(_buildStayMiniChip('stay_mgmt.rooms_unit'.tr(args: ['$roomsCnt']), const Color(0xFF42A5F5)));
                pills.add(_buildStayMiniChip('$paxNum Pax', const Color(0xFF10B981)));
                if (assignedNo.isNotEmpty) {
                  pills.add(_buildStayMiniChip('#$assignedNo', const Color(0xFF00E5FF)));
                }
                if (secDepVal > 0) {
                  final secDepSt = _securityDepositStatus(appt);
                  pills.add(_buildStayMiniChip(
                    '${'stay_mgmt.security_deposit'.tr()}: RM${secDepVal.toStringAsFixed(0)} (${_securityDepositStatusLabel(secDepSt)})',
                    secDepSt == 'collected' || secDepSt == 'refunded'
                        ? const Color(0xFF10B981)
                        : (isDark ? Colors.amberAccent : const Color(0xFFB45309)),
                  ));
                }
              }
              if (isCourt) {
                if (courtName.isNotEmpty) {
                  pills.add(_buildStayMiniChip(courtName, const Color(0xFF10B981)));
                }
                if (sportType.isNotEmpty) {
                  pills.add(_buildStayMiniChip(sportType.toUpperCase(), const Color(0xFF42A5F5)));
                }
                if (durHrs != null && durHrs > 0) {
                  final dLabel = durHrs % 1 == 0 ? '${durHrs.toInt()}h' : '${durHrs}h';
                  pills.add(_buildStayMiniChip(dLabel, const Color(0xFFA78BFA)));
                }
              }
              if (discVal > 0) {
                pills.add(_buildStayMiniChip(
                  vCode.isNotEmpty ? '$vCode (-RM${discVal.toStringAsFixed(2)})' : '-RM${discVal.toStringAsFixed(2)}',
                  const Color(0xFF38BDF8),
                ));
              }
              if (pills.isEmpty) return const <Widget>[];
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
                  'appointments.notes_prefix'.tr(args: ['${appt['notes']}']),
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

            // Price & Payment Status Badge Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'RM ${priceVal.toStringAsFixed(2)}',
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
                    color: (paySt == 'paid'
                            ? const Color(0xFF44CF6C)
                            : (paySt == 'deposit_paid' ? const Color(0xFF42A5F5) : const Color(0xFFF59E0B)))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: (paySt == 'paid'
                              ? const Color(0xFF44CF6C)
                              : (paySt == 'deposit_paid' ? const Color(0xFF42A5F5) : const Color(0xFFF59E0B)))
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    paySt == 'paid'
                        ? 'appointments.paid_full_badge'.tr()
                        : (paySt == 'deposit_paid'
                            ? 'appointments.deposit_balance_badge'.tr(args: [depPaidVal.toStringAsFixed(2), balanceDue.toStringAsFixed(2)])
                            : 'appointments.unpaid_badge'.tr()),
                    style: TextStyle(
                      color: NgamSurfaceTokens.readableAccent(
                        paySt == 'paid'
                            ? const Color(0xFF44CF6C)
                            : (paySt == 'deposit_paid' ? const Color(0xFF42A5F5) : const Color(0xFFF59E0B)),
                        isDark,
                      ),
                      fontSize: 11,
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
                  tooltip: 'appointments.call_phone_tooltip'.tr(),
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
                  tooltip: 'appointments.wa_reminder_tooltip'.tr(),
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
                      onPressed: () => _handleAcceptBooking(appt),
                      child: Text('appointments.accept_short'.tr(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    ),
                  )
                else if (status == AppointmentStatus.confirmed || status == AppointmentStatus.inProgress) ...[
                  if (paySt != 'paid') ...[
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFED1164),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        onPressed: () {
                          if (isStay && status == AppointmentStatus.confirmed) {
                            _handleCheckInTap(appt);
                          } else {
                            _payAppointmentAtPos(appt);
                          }
                        },
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 15),
                        label: Text('appointments.pay_pos_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (status == AppointmentStatus.confirmed)
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _handleCheckInTap(appt),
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
                        onPressed: () => _handleCompleteOrCheckoutTap(appt),
                        child: Text(
                          isStay ? 'stay_mgmt.checkout_btn'.tr() : 'appointments.complete_short'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                      ),
                    ),
                ] else if (status == AppointmentStatus.completed && paySt != 'paid') ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFED1164),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      onPressed: () => _payAppointmentAtPos(
                        appt,
                        targetStatus: AppointmentStatus.completed,
                      ),
                      icon: const HugeIcon(icon: HugeIcons.strokeRoundedFlash, size: 15),
                      label: Text('appointments.pay_pos_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final hPad = widget.isEmbedded ? 0.0 : 20.0;
    final topHeaderClearance = widget.isEmbedded ? 4.0 : (MediaQuery.of(context).padding.top + 68.0);
    final resources = _availableResources;
    final filtered = _filteredAppointments;

    final scrollBody = RefreshIndicator(
      color: const Color(0xFF42A5F5),
      displacement: topHeaderClearance + 16,
      triggerMode: RefreshIndicatorTriggerMode.anywhere,
      onRefresh: () => _fetchBookingsHttp(silent: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: topHeaderClearance)),

          // Quick Merchant Action Row: Block Dates/Slots + Share Booking Link
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
              child: Row(
                children: [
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
                                _isStayBusiness
                                    ? 'appointments.block_dates_btn'.tr()
                                    : 'appointments.block_slots_btn'.tr(),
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
          ),

          // QR Check-In Bar & Manual New Booking Button
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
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
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedQrCode01,
                              color: isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7),
                              size: 17,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'appointments.scan_qr_btn'.tr(),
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
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Search + Date Filter + List/Timeline Toggle Row
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
              child: Column(
                children: [
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'appointments.search_hint'.tr(),
                      hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12.5),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: HugeIcon(icon: HugeIcons.strokeRoundedSearch01, size: 17, color: NgamSurfaceTokens.iconMuted(isDark)),
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 16, color: NgamSurfaceTokens.iconMuted(isDark)),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: NgamSurfaceTokens.cardBg(isDark),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      // Date Filter Pill
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _selectedDateFilter ?? now,
                              firstDate: DateTime(now.year - 1),
                              lastDate: DateTime(now.year + 2),
                            );
                            if (picked != null && mounted) {
                              setState(() => _selectedDateFilter = DateTime(picked.year, picked.month, picked.day));
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: _selectedDateFilter != null
                                  ? const Color(0xFF42A5F5).withValues(alpha: 0.14)
                                  : NgamSurfaceTokens.cardBg(isDark),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _selectedDateFilter != null
                                    ? const Color(0xFF42A5F5)
                                    : NgamSurfaceTokens.border(isDark),
                              ),
                            ),
                            child: Row(
                              children: [
                                HugeIcon(
                                  icon: HugeIcons.strokeRoundedCalendar03,
                                  size: 15,
                                  color: _selectedDateFilter != null
                                      ? const Color(0xFF42A5F5)
                                      : NgamSurfaceTokens.iconMuted(isDark),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _selectedDateFilter != null
                                        ? DateFormat('d MMM yyyy').format(_selectedDateFilter!)
                                        : 'appointments.filter_all_dates'.tr(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _selectedDateFilter != null
                                          ? const Color(0xFF42A5F5)
                                          : NgamSurfaceTokens.textSecondary(isDark),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (_selectedDateFilter != null)
                                  GestureDetector(
                                    onTap: () => setState(() => _selectedDateFilter = null),
                                    child: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 14, color: Color(0xFF42A5F5)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // List / Timeline Segmented Switcher
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.cardBg(isDark),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              onTap: () => setState(() => _isTimelineView = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: !_isTimelineView ? const Color(0xFF42A5F5) : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  'appointments.view_list'.tr(),
                                  style: TextStyle(
                                    color: !_isTimelineView ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() {
                                _isTimelineView = true;
                                _selectedDateFilter ??= DateTime.now();
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _isTimelineView ? const Color(0xFF42A5F5) : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  'appointments.view_schedule'.tr(),
                                  style: TextStyle(
                                    color: _isTimelineView ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Status Filter Chips
          SliverToBoxAdapter(
            child: SizedBox(
              height: 40,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: hPad),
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
          ),

          // Staff / Court Filter Chips (when multiple resources exist)
          if (resources.length > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            _isSportsBusiness ? 'appointments.all_courts'.tr() : 'appointments.all_staff'.tr(),
                            style: TextStyle(
                              color: _selectedResourceFilter == 'all' ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 11.5,
                            ),
                          ),
                          selected: _selectedResourceFilter == 'all',
                          selectedColor: const Color(0xFF10B981),
                          backgroundColor: NgamSurfaceTokens.cardBg(isDark),
                          onSelected: (_) => setState(() => _selectedResourceFilter = 'all'),
                        ),
                      ),
                      ...resources.map((resName) {
                        final isSel = _selectedResourceFilter == resName;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              resName,
                              style: TextStyle(
                                color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 11.5,
                              ),
                            ),
                            selected: isSel,
                            selectedColor: const Color(0xFF10B981),
                            backgroundColor: NgamSurfaceTokens.cardBg(isDark),
                            onSelected: (_) => setState(() => _selectedResourceFilter = resName),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 14)),

          // Body Content (Loading / Timeline / Empty / List)
          if (_isInitialLoading && _appointments.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: SkeletonBox.cardList(),
              ),
            )
          else if (_isTimelineView)
            SliverToBoxAdapter(child: _buildTimelineSchedule(isDark))
          else if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedCalendar03, size: 48, color: NgamSurfaceTokens.textMuted(isDark)),
                      const SizedBox(height: 14),
                      Text(
                        'appointments.empty_title'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'appointments.empty_subtitle'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 110),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _buildAppointmentCard(filtered[index], isDark),
                  childCount: filtered.length,
                ),
              ),
            ),
        ],
      ),
    );

    if (widget.isEmbedded) {
      return Material(
        type: MaterialType.transparency,
        child: scrollBody,
      );
    }

    final scaffold = Scaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      body: Stack(
        children: [
          scrollBody,
          FloatingTopBar(
            title: 'appointments.title'.tr(),
            subtitle: 'appointments.subtitle'.tr(),
            fallbackRoute: '/home',
          ),
        ],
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
