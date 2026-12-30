import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/audit_service.dart';
import '../../core/theme/ngam_surface_tokens.dart';
import '../../features/settings/data/business_service.dart';
import '../../widgets/glass_nav_button.dart';
import '../../widgets/glass_toast.dart';
import '../../widgets/ngam_switch.dart';

/// Opens the dedicated, full-screen Ngam-style **Sekat Tarikh** page
/// ([BlockDatesPage]) used by BOTH `AppointmentsPage` and
/// `StayRoomsManagementPage`.
Future<bool> showUnifiedBlockDatesSheet(
  BuildContext context, {
  String? businessId,
  List<Map<String, dynamic>>? initialRooms,
  int? initialRoomIndex,
  Future<void> Function(List<Map<String, dynamic>> updatedRooms)? onRoomsUpdated,
  VoidCallback? onBookingsChanged,
}) async {
  final bizId = businessId ?? BusinessService.cachedProfile?['id']?.toString();
  if (bizId == null || bizId.isEmpty) return false;

  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => BlockDatesPage(
        businessId: bizId,
        initialRooms: initialRooms,
        initialRoomIndex: initialRoomIndex,
        onRoomsUpdated: onRoomsUpdated,
        onBookingsChanged: onBookingsChanged,
      ),
    ),
  );
  return result == true;
}

class BlockDatesPage extends StatefulWidget {
  final String businessId;
  final List<Map<String, dynamic>>? initialRooms;
  final int? initialRoomIndex;
  final Future<void> Function(List<Map<String, dynamic>> updatedRooms)? onRoomsUpdated;
  final VoidCallback? onBookingsChanged;

  const BlockDatesPage({
    super.key,
    required this.businessId,
    this.initialRooms,
    this.initialRoomIndex,
    this.onRoomsUpdated,
    this.onBookingsChanged,
  });

  @override
  State<BlockDatesPage> createState() => _BlockDatesPageState();
}

class _BlockDatesPageState extends State<BlockDatesPage> {
  final _client = Supabase.instance.client;
  final _noteCtrl = TextEditingController();
  final _icalCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSyncingIcal = false;
  bool _showIcal = false;
  bool _blockAllRooms = false;

  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _activeBookings = [];

  int _selectedRoomIdx = 0;
  bool _appliedInitialRoom = false;
  late DateTime _displayMonth;
  DateTime? _checkIn;
  DateTime? _checkOut;
  int _unitsToBlock = 1;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _displayMonth = DateTime(today.year, today.month, 1);
    _loadData();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _icalCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final results = await Future.wait<dynamic>([
        _client
            .from('business_settings')
            .select('operating_hours')
            .eq('business_id', widget.businessId)
            .maybeSingle(),
        _client
            .from('bookings')
            .select('id, service_name, booking_date, status, created_at, booking_metadata')
            .eq('business_id', widget.businessId)
            .not('status', 'in', '("cancelled","rejected","no_show")'),
      ]);

      final settingsRow = results[0] as Map<String, dynamic>?;
      final bookingsRows = (results[1] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[];

      final op = settingsRow?['operating_hours'] is Map
          ? Map<String, dynamic>.from(settingsRow!['operating_hours'] as Map)
          : <String, dynamic>{};

      List<Map<String, dynamic>> rooms = [];
      if (op['rooms'] is List && (op['rooms'] as List).isNotEmpty) {
        rooms = (op['rooms'] as List)
            .whereType<Map>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
      } else if (widget.initialRooms != null && widget.initialRooms!.isNotEmpty) {
        rooms = widget.initialRooms!.map((r) => Map<String, dynamic>.from(r)).toList();
      }

      int idx = _selectedRoomIdx;
      if (!_appliedInitialRoom &&
          widget.initialRoomIndex != null &&
          widget.initialRoomIndex! >= 0 &&
          widget.initialRoomIndex! < rooms.length) {
        idx = widget.initialRoomIndex!;
        _appliedInitialRoom = true;
      } else if (idx >= rooms.length) {
        idx = 0;
      }

      if (mounted) {
        setState(() {
          _operatingHours = op;
          _rooms = rooms;
          _activeBookings = bookingsRows;
          _selectedRoomIdx = idx;
          _syncIcalField();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _syncIcalField() {
    if (_rooms.isNotEmpty && _selectedRoomIdx >= 0 && _selectedRoomIdx < _rooms.length) {
      _icalCtrl.text = (_rooms[_selectedRoomIdx]['ical_url'] ?? '').toString();
    } else {
      _icalCtrl.text = '';
    }
  }

  Map<String, dynamic>? get _currentRoom =>
      (_rooms.isNotEmpty && _selectedRoomIdx >= 0 && _selectedRoomIdx < _rooms.length)
          ? _rooms[_selectedRoomIdx]
          : null;

  /// Effective bookable units count for [r], respecting `unit_list`
  /// `cleaning`, `maintenance`, and `inactive` statuses.
  int _effectiveUnitsForRoom(Map<String, dynamic> r) {
    final rawList = r['unit_list'];
    if (rawList is List && rawList.isNotEmpty) {
      int avail = 0;
      for (final u in rawList) {
        if (u is Map) {
          final st = (u['status'] ?? 'available').toString().trim().toLowerCase();
          if (st != 'maintenance' && st != 'cleaning' && st != 'inactive') {
            avail++;
          }
        } else {
          avail++;
        }
      }
      return avail;
    }
    final raw = (r['units_count'] as num?)?.toInt() ??
        (r['unit_count'] as num?)?.toInt() ??
        1;
    return raw.clamp(1, 99);
  }

  int get _totalUnits {
    final r = _currentRoom;
    if (r == null) return 1;
    return _effectiveUnitsForRoom(r);
  }

  String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime? _parseIso(String raw) {
    final s = raw.trim();
    if (s.length < 10) return null;
    final p = DateTime.tryParse(s.substring(0, 10));
    if (p == null) return null;
    return DateTime(p.year, p.month, p.day);
  }

  List<Map<String, dynamic>> _blockedRangesForRoom(Map<String, dynamic>? r) {
    if (r == null) return [];
    final raw = r['blocked_dates'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  List<Map<String, dynamic>> _currentBlockedRanges() =>
      _blockedRangesForRoom(_currentRoom);

  /// Counts how many units of [room] are manually/iCal blocked on [day].
  int _blockedUnitsForRoom(Map<String, dynamic>? room, DateTime day) {
    if (room == null) return 0;
    final d = DateTime(day.year, day.month, day.day);
    final totalCap = _effectiveUnitsForRoom(room);
    int total = 0;
    for (final r in _blockedRangesForRoom(room)) {
      final s = _parseIso((r['start'] ?? r['from'] ?? '').toString());
      final e = _parseIso((r['end'] ?? r['to'] ?? r['start'] ?? r['from'] ?? '').toString());
      if (s == null || e == null) continue;
      final bool inRange = !d.isBefore(s) && (s.isAtSameMomentAs(e) ? !d.isAfter(e) : d.isBefore(e));
      if (inRange) {
        final u = (r['units'] as num?)?.toInt() ??
            (r['units_blocked'] as num?)?.toInt() ??
            (totalCap > 0 ? totalCap : 1);
        total += u.clamp(1, 99);
      }
    }
    return total;
  }

  bool _bookingMatchesRoom(
    Map<String, dynamic> b,
    Map<String, dynamic> meta,
    Map<String, dynamic>? room,
  ) {
    if (room == null) return true;
    final roomId = (room['id'] ?? '').toString().trim().toLowerCase();
    final roomName = (room['name'] ?? '').toString().trim().toLowerCase();
    final bRoomId = (meta['room_id'] ?? '').toString().trim().toLowerCase();
    final bRoomName = (meta['room_name'] ?? '').toString().trim().toLowerCase();
    final bService = (b['service_name'] ?? '').toString().trim().toLowerCase();
    if (bRoomId.isNotEmpty) {
      return roomId.isNotEmpty && bRoomId == roomId;
    }
    if (bRoomName.isNotEmpty) {
      return roomName.isNotEmpty && bRoomName == roomName;
    }
    if (_rooms.length == 1) return true;
    return roomName.isNotEmpty && bService == roomName;
  }

  bool _isActiveCustomerBookingRow(
    Map<String, dynamic> b,
    Map<String, dynamic> meta,
    DateTime start,
    DateTime end,
  ) {
    if (meta['source']?.toString().toLowerCase() == 'manual_block') return false;
    final st = (b['status'] ?? '').toString().toLowerCase().trim();
    if (st == 'cancelled' || st == 'rejected' || st == 'no_show') return false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Keep ongoing stays even if host marked them 'completed' before check-out date
    if (st == 'completed' && !today.isBefore(end)) {
      return false;
    }

    // Honor active non-expired 'holding' holds (payment_expires_at or created_at + 10m)
    if (st == 'holding') {
      final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();
      if (paySt != 'paid') {
        final nowUtc = now.toUtc();
        final expStr = (meta['payment_expires_at'] ?? '').toString().trim();
        DateTime? expDt = expStr.isNotEmpty ? DateTime.tryParse(expStr)?.toUtc() : null;
        if (expDt == null) {
          final created = DateTime.tryParse((b['created_at'] ?? '').toString())?.toUtc();
          if (created != null) expDt = created.add(const Duration(minutes: 10));
        }
        if (expDt != null && expDt.isBefore(nowUtc)) {
          return false;
        }
      }
    }
    return true;
  }

  /// Counts how many real customer bookings overlap [day] for [room].
  int _bookedUnitsForRoom(Map<String, dynamic>? room, DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    int count = 0;
    for (final b in _activeBookings) {
      final meta = b['booking_metadata'] is Map
          ? Map<String, dynamic>.from(b['booking_metadata'] as Map)
          : const <String, dynamic>{};
      final start = _parseIso((meta['check_in_date'] ?? b['booking_date'] ?? '').toString());
      if (start == null) continue;
      DateTime? end = _parseIso((meta['check_out_date'] ?? '').toString());
      if (end == null || !end.isAfter(start)) {
        final nights = int.tryParse('${meta['nights_count'] ?? 1}') ?? 1;
        end = DateTime(start.year, start.month, start.day + nights.clamp(1, 365));
      }
      if (!_isActiveCustomerBookingRow(b, meta, start, end)) continue;
      if (!_bookingMatchesRoom(b, meta, room)) continue;

      if (!d.isBefore(start) && d.isBefore(end)) {
        final qty = (meta['rooms_count'] as num?)?.toInt() ?? 1;
        count += qty.clamp(1, 99);
      }
    }
    return count;
  }

  int _remainingUnitsForRoom(Map<String, dynamic>? room, DateTime day) {
    if (room == null) return 0;
    final cap = _effectiveUnitsForRoom(room);
    if (cap <= 0) return 0;
    final used = _bookedUnitsForRoom(room, day) + _blockedUnitsForRoom(room, day);
    return (cap - used).clamp(0, cap);
  }

  int _remainingUnitsOn(DateTime day) => _remainingUnitsForRoom(_currentRoom, day);

  int _minRemainingForRoomInRange(
    Map<String, dynamic> room,
    DateTime start,
    DateTime end,
  ) {
    final cap = _effectiveUnitsForRoom(room);
    if (cap <= 0) return 0;
    int minRem = cap;
    for (DateTime cur = start; cur.isBefore(end); cur = DateTime(cur.year, cur.month, cur.day + 1)) {
      final rem = _remainingUnitsForRoom(room, cur);
      if (rem < minRem) minRem = rem;
      if (minRem <= 0) return 0;
    }
    return minRem;
  }

  /// Minimum remaining units across every night in [_checkIn, _checkOut).
  int _minRemainingInSelection() {
    if (_checkIn == null || _currentRoom == null) return 0;
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : DateTime(start.year, start.month, start.day + 1);
    if (_blockAllRooms) {
      int totalRem = 0;
      for (final r in _rooms) {
        if (r['is_active'] == false) continue;
        totalRem += _minRemainingForRoomInRange(r, start, end);
      }
      return totalRem;
    }
    return _minRemainingForRoomInRange(_currentRoom!, start, end);
  }

  int _countOverlappingCustomerBookings(
    DateTime start,
    DateTime end, {
    required bool allRooms,
  }) {
    final targetRooms = allRooms
        ? _rooms.where((r) => r['is_active'] != false).toList()
        : (_currentRoom != null ? [_currentRoom!] : <Map<String, dynamic>>[]);
    final Set<String> matchingIds = {};
    for (final b in _activeBookings) {
      final meta = b['booking_metadata'] is Map
          ? Map<String, dynamic>.from(b['booking_metadata'] as Map)
          : const <String, dynamic>{};
      final bStart = _parseIso((meta['check_in_date'] ?? b['booking_date'] ?? '').toString());
      if (bStart == null) continue;
      DateTime? bEnd = _parseIso((meta['check_out_date'] ?? '').toString());
      if (bEnd == null || !bEnd.isAfter(bStart)) {
        final nights = int.tryParse('${meta['nights_count'] ?? 1}') ?? 1;
        bEnd = DateTime(bStart.year, bStart.month, bStart.day + nights.clamp(1, 365));
      }
      if (!_isActiveCustomerBookingRow(b, meta, bStart, bEnd)) continue;
      if (!(start.isBefore(bEnd) && bStart.isBefore(end))) continue;
      final matchesAny = targetRooms.any((r) => _bookingMatchesRoom(b, meta, r));
      if (matchesAny) {
        matchingIds.add(b['id']?.toString() ?? '${bStart}_$bEnd');
      }
    }
    return matchingIds.length;
  }

  void _onDayTapped(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) return;

    // Don't allow picking a completely full day as check-in (unless blocking whole property where another room may still have units)
    final bool hasSpaceOnDay = _blockAllRooms
        ? _rooms.any((r) => r['is_active'] != false && _remainingUnitsForRoom(r, day) > 0)
        : _remainingUnitsOn(day) > 0;

    if (_checkIn == null || (_checkIn != null && _checkOut != null)) {
      if (!hasSpaceOnDay) {
        showGlassToast(
          context,
          'stay_rooms.date_already_full'.tr(),
          type: GlassToastType.error,
        );
        return;
      }
      setState(() {
        _checkIn = day;
        _checkOut = null;
        _unitsToBlock = 1;
      });
      return;
    }

    // Picking check-out date
    if (day.isAfter(_checkIn!)) {
      if (!_blockAllRooms) {
        for (DateTime cur = _checkIn!; cur.isBefore(day); cur = DateTime(cur.year, cur.month, cur.day + 1)) {
          if (_remainingUnitsOn(cur) <= 0) {
            showGlassToast(
              context,
              'stay_rooms.range_contains_full_date'.tr(),
              type: GlassToastType.error,
            );
            return;
          }
        }
      }
      setState(() {
        _checkOut = day;
        final maxRem = _minRemainingInSelection();
        if (!_blockAllRooms && _unitsToBlock > maxRem) {
          _unitsToBlock = maxRem.clamp(1, _totalUnits > 0 ? _totalUnits : 1);
        }
      });
    } else if (day.isAtSameMomentAs(_checkIn!)) {
      setState(() {
        _checkOut = DateTime(day.year, day.month, day.day + 1);
        final maxRem = _minRemainingInSelection();
        if (!_blockAllRooms && _unitsToBlock > maxRem) {
          _unitsToBlock = maxRem.clamp(1, _totalUnits > 0 ? _totalUnits : 1);
        }
      });
    } else {
      if (!hasSpaceOnDay) {
        showGlassToast(
          context,
          'stay_rooms.date_already_full'.tr(),
          type: GlassToastType.error,
        );
        return;
      }
      setState(() {
        _checkIn = day;
        _checkOut = null;
        _unitsToBlock = 1;
      });
    }
  }

  /// Strips secret access credentials before persisting to public `business_settings`.
  List<Map<String, dynamic>> _stripSecretsFromRooms(List<Map<String, dynamic>> rooms) {
    return rooms.map((r) {
      final copy = Map<String, dynamic>.from(r);
      copy.remove('access_code');
      copy.remove('lockbox_code');
      copy.remove('lockbox_location');
      copy.remove('wifi_password');
      if (copy['unit_list'] is List) {
        copy['unit_list'] = (copy['unit_list'] as List).map((u) {
          if (u is! Map) return u;
          final um = Map<String, dynamic>.from(u);
          um.remove('pin');
          um.remove('lockbox_code');
          um.remove('lockbox_location');
          return um;
        }).toList();
      }
      return copy;
    }).toList();
  }

  Future<void> _persistRoomsToDb(List<Map<String, dynamic>> updatedRooms) async {
    final sanitizedRooms = _stripSecretsFromRooms(updatedRooms);
    if (widget.onRoomsUpdated != null) {
      await widget.onRoomsUpdated!(sanitizedRooms);
      BusinessService.invalidateCache();
      return;
    }
    final merged = Map<String, dynamic>.from(_operatingHours);
    if (merged['checkin_config'] is Map) {
      final cfg = Map<String, dynamic>.from(merged['checkin_config'] as Map);
      cfg.remove('access_code');
      cfg.remove('main_entrance_code');
      cfg.remove('lockbox_code');
      cfg.remove('lockbox_location');
      cfg.remove('wifi_password');
      merged['checkin_config'] = cfg;
    }
    merged['rooms'] = sanitizedRooms;
    final existing = await _client
        .from('business_settings')
        .select('business_id')
        .eq('business_id', widget.businessId)
        .maybeSingle();

    if (existing != null) {
      await _client
          .from('business_settings')
          .update({'operating_hours': merged})
          .eq('business_id', widget.businessId);
    } else {
      await _client.from('business_settings').insert({
        'business_id': widget.businessId,
        'operating_hours': merged,
      });
    }
    _operatingHours = merged;
    BusinessService.invalidateCache();
  }

  Future<void> _saveBlockRange() async {
    if (_checkIn == null || _currentRoom == null) return;
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : DateTime(start.year, start.month, start.day + 1);

    // Hard server-safe capacity check: NEVER exceed remaining units
    final maxRem = _minRemainingInSelection();
    if (maxRem <= 0) {
      showGlassToast(
        context,
        'stay_rooms.date_already_full'.tr(),
        type: GlassToastType.error,
      );
      return;
    }

    // Warn merchant if active customer bookings already exist in this date range
    final conflictCount = _countOverlappingCustomerBookings(
      start,
      end,
      allRooms: _blockAllRooms,
    );
    if (conflictCount > 0 && mounted) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'stay_mgmt.block_conflict_title'.tr(),
            style: TextStyle(
              color: NgamSurfaceTokens.textPrimary(isDark),
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          content: Text(
            'stay_mgmt.block_conflict_warning'.tr(args: ['$conflictCount']),
            style: TextStyle(
              color: NgamSurfaceTokens.textSecondary(isDark),
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF59E0B),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                'stay_mgmt.block_proceed'.tr(),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    final startStr = _fmtIso(start);
    final endStr = _fmtIso(end);
    final note = _noteCtrl.text.trim();

    setState(() => _isSaving = true);
    try {
      final updatedRooms = _rooms.map((r) => Map<String, dynamic>.from(r)).toList();
      int roomsAffected = 0;

      if (_blockAllRooms) {
        for (int i = 0; i < updatedRooms.length; i++) {
          final room = updatedRooms[i];
          if (room['is_active'] == false) continue;
          final roomRem = _minRemainingForRoomInRange(room, start, end);
          if (roomRem <= 0) continue; // Never overbook existing customers
          final existing = room['blocked_dates'] is List
              ? (room['blocked_dates'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
              : <Map<String, dynamic>>[];
          existing.add({
            'start': startStr,
            'end': endStr,
            'units': roomRem,
            'units_blocked': roomRem,
            'source': 'manual',
            if (note.isNotEmpty) 'note': note,
          });
          room['blocked_dates'] = existing;
          roomsAffected++;
        }
      } else {
        final qty = _unitsToBlock.clamp(1, maxRem);
        final room = updatedRooms[_selectedRoomIdx];
        final existing = room['blocked_dates'] is List
            ? (room['blocked_dates'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];

        existing.add({
          'start': startStr,
          'end': endStr,
          'units': qty,
          'units_blocked': qty,
          'source': 'manual',
          if (note.isNotEmpty) 'note': note,
        });
        room['blocked_dates'] = existing;
        roomsAffected = 1;
      }

      await _persistRoomsToDb(updatedRooms);
      AuditService.log(
        action: 'stay_dates_blocked',
        description: _blockAllRooms
            ? 'Blocked $startStr → $endStr across $roomsAffected room(s)'
            : 'Blocked $startStr → $endStr (${_currentRoom?['name'] ?? ''})',
        targetType: 'business_settings',
        targetId: widget.businessId,
        metadata: {
          'start': startStr,
          'end': endStr,
          'all_rooms': _blockAllRooms,
          'rooms_affected': roomsAffected,
          if (note.isNotEmpty) 'note': note,
        },
      );

      if (mounted) {
        setState(() {
          _rooms = updatedRooms;
          _noteCtrl.clear();
          _checkIn = null;
          _checkOut = null;
          _unitsToBlock = 1;
          _isSaving = false;
        });
        widget.onBookingsChanged?.call();
        showGlassToast(
          context,
          'stay_rooms.block_dates_saved'.tr(),
          type: GlassToastType.success,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
        showGlassToast(
          context,
          'stay_rooms.block_dates_failed'.tr(),
          type: GlassToastType.error,
        );
      }
    }
  }

  Future<void> _deleteBlockRange(int rangeIndex) async {
    if (_currentRoom == null) return;
    setState(() => _isSaving = true);
    try {
      final updatedRooms = _rooms.map((r) => Map<String, dynamic>.from(r)).toList();
      final room = updatedRooms[_selectedRoomIdx];
      final existing = room['blocked_dates'] is List
          ? (room['blocked_dates'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      Map<String, dynamic>? removed;
      if (rangeIndex >= 0 && rangeIndex < existing.length) {
        removed = existing.removeAt(rangeIndex);
      }
      room['blocked_dates'] = existing;
      await _persistRoomsToDb(updatedRooms);
      AuditService.log(
        action: 'stay_dates_unblocked',
        description: 'Removed blocked range ${removed?['start']} → ${removed?['end']} (${room['name'] ?? ''})',
        targetType: 'business_settings',
        targetId: widget.businessId,
      );

      if (mounted) {
        setState(() {
          _rooms = updatedRooms;
          _isSaving = false;
        });
        widget.onBookingsChanged?.call();
      }
    } catch (_) {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  List<Map<String, dynamic>> _parseIcalRanges(String icsBody) {
    final result = <Map<String, dynamic>>[];
    final blocks = icsBody.split('BEGIN:VEVENT');
    final dateRe = RegExp(r'DT(START|END)[^:]*:(\d{8})');
    for (var i = 1; i < blocks.length; i++) {
      String? startRaw;
      String? endRaw;
      for (final m in dateRe.allMatches(blocks[i])) {
        final kind = m.group(1);
        final ymd = m.group(2);
        if (ymd == null) continue;
        final iso = '${ymd.substring(0, 4)}-${ymd.substring(4, 6)}-${ymd.substring(6, 8)}';
        if (kind == 'START') startRaw = iso;
        if (kind == 'END') endRaw = iso;
      }
      if (startRaw != null && endRaw != null) {
        result.add({
          'start': startRaw,
          'end': endRaw,
          'units': 1,
          'units_blocked': 1,
          'source': 'ical',
        });
      }
    }
    return result;
  }

  Future<void> _syncIcalNow() async {
    if (_currentRoom == null) return;
    final urlStr = _icalCtrl.text.trim();
    final uri = Uri.tryParse(urlStr);
    if (uri == null || !uri.hasScheme) {
      showGlassToast(context, 'stay_rooms.ical_sync_failed'.tr(), type: GlassToastType.error);
      return;
    }
    setState(() => _isSyncingIcal = true);
    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final parsed = _parseIcalRanges(resp.body);
      final updatedRooms = _rooms.map((r) => Map<String, dynamic>.from(r)).toList();
      final existing = updatedRooms[_selectedRoomIdx]['blocked_dates'] is List
          ? (updatedRooms[_selectedRoomIdx]['blocked_dates'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      existing.removeWhere((r) => r['source'] == 'ical');
      existing.addAll(parsed);
      updatedRooms[_selectedRoomIdx]['ical_url'] = urlStr;
      updatedRooms[_selectedRoomIdx]['blocked_dates'] = existing;
      await _persistRoomsToDb(updatedRooms);
      if (mounted) {
        setState(() => _rooms = updatedRooms);
        showGlassToast(
          context,
          'stay_rooms.ical_sync_success'.tr(args: ['${parsed.length}']),
          type: GlassToastType.success,
        );
      }
    } catch (_) {
      if (mounted) {
        showGlassToast(context, 'stay_rooms.ical_sync_failed'.tr(), type: GlassToastType.error);
      }
    } finally {
      if (mounted) setState(() => _isSyncingIcal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    final cardBg = NgamSurfaceTokens.cardBg(isDark);
    final borderColor = NgamSurfaceTokens.border(isDark);
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF59E0B), isDark);

    final topInset = MediaQuery.of(context).padding.top;
    final blockedRanges = _currentBlockedRanges();
    final maxRem = _checkIn != null ? _minRemainingInSelection() : 0;

    return Scaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      body: Stack(
        children: [
          Positioned.fill(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(color: amberReadable),
                  )
                : _rooms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'stay_rooms.no_rooms_yet'.tr(),
                            style: TextStyle(color: secondaryText, fontSize: 14),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(16, topInset + 78, 16, 40),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 1. Room / Unit Selector
                                Text(
                                  'stay_rooms.select_unit_label'.tr(),
                                  style: TextStyle(
                                    color: secondaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 40,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: _rooms.length,
                                    itemBuilder: (_, i) {
                                      final r = _rooms[i];
                                      final name = (r['name'] ?? 'Unit ${i + 1}').toString();
                                      final uCount = _effectiveUnitsForRoom(r);
                                      final selected = !_blockAllRooms && _selectedRoomIdx == i;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: GestureDetector(
                                          onTap: () => setState(() {
                                            _blockAllRooms = false;
                                            _selectedRoomIdx = i;
                                            _checkIn = null;
                                            _checkOut = null;
                                            _unitsToBlock = 1;
                                            _syncIcalField();
                                          }),
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 160),
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? const Color(0xFFF59E0B)
                                                  : cardBg,
                                              borderRadius: BorderRadius.circular(999),
                                              border: Border.all(
                                                color: selected
                                                    ? const Color(0xFFF59E0B)
                                                    : NgamSurfaceTokens.borderStrong(isDark),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  name,
                                                  style: TextStyle(
                                                    color: selected ? Colors.black : primaryText,
                                                    fontSize: 12.5,
                                                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: selected
                                                        ? Colors.black.withValues(alpha: 0.18)
                                                        : NgamSurfaceTokens.subCardBg(isDark),
                                                    borderRadius: BorderRadius.circular(99),
                                                  ),
                                                  child: Text(
                                                    '$uCount',
                                                    style: TextStyle(
                                                      color: selected ? Colors.black : secondaryText,
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                if (_rooms.length > 1) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _blockAllRooms
                                          ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.14 : 0.10)
                                          : cardBg,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: _blockAllRooms
                                            ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
                                            : borderColor,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        HugeIcon(
                                          icon: HugeIcons.strokeRoundedBuilding03,
                                          color: amberReadable,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'stay_mgmt.block_all_rooms'.tr(),
                                                style: TextStyle(
                                                  color: primaryText,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'stay_mgmt.block_all_rooms_sub'.tr(),
                                                style: TextStyle(
                                                  color: secondaryText,
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        NgamSwitch(
                                          value: _blockAllRooms,
                                          activeColor: const Color(0xFFF59E0B),
                                          onChanged: (v) => setState(() {
                                            _blockAllRooms = v;
                                            _checkIn = null;
                                            _checkOut = null;
                                            _unitsToBlock = 1;
                                          }),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),

                                // 2. Ngam-style Inline Calendar with Live Remaining Units per Day
                                _buildInlineCalendar(isDark),
                                const SizedBox(height: 14),

                                // 3. Selection Summary + Unit Stepper
                                if (_checkIn != null) ...[
                                  _buildSelectionSummaryCard(maxRem, isDark),
                                  const SizedBox(height: 12),
                                ],

                                // 4. Optional Note
                                TextField(
                                  controller: _noteCtrl,
                                  style: TextStyle(color: primaryText, fontSize: 13.5),
                                  decoration: InputDecoration(
                                    hintText: 'stay_rooms.block_note_hint'.tr(),
                                    hintStyle: TextStyle(color: mutedText, fontSize: 13),
                                    filled: true,
                                    fillColor: isDark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : cardBg,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: borderColor),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: borderColor),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // 5. Primary Confirm Button
                                SizedBox(
                                  height: 50,
                                  child: ElevatedButton.icon(
                                    onPressed: (_isSaving || _checkIn == null || maxRem <= 0)
                                        ? null
                                        : _saveBlockRange,
                                    icon: _isSaving
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.black,
                                            ),
                                          )
                                        : const HugeIcon(
                                            icon: HugeIcons.strokeRoundedCalendarRemove01,
                                            color: Colors.black,
                                            size: 18,
                                          ),
                                    label: Text(
                                      'stay_rooms.confirm_block_btn'.tr(),
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFF59E0B),
                                      disabledBackgroundColor: isDark ? Colors.white12 : Colors.black12,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // 6. Collapsible iCal Sync
                                _buildIcalCard(isDark),
                                const SizedBox(height: 18),

                                // 7. Existing Blocked Dates List
                                if (blockedRanges.isNotEmpty) ...[
                                  Text(
                                    'stay_rooms.blocked_list_title'.tr(),
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  ...List.generate(blockedRanges.length, (idx) {
                                    final r = blockedRanges[idx];
                                    final s = (r['start'] ?? r['from'] ?? '').toString();
                                    final e = (r['end'] ?? r['to'] ?? '').toString();
                                    final u = (r['units'] as num?)?.toInt() ??
                                        (r['units_blocked'] as num?)?.toInt() ??
                                        1;
                                    final noteText = (r['note'] ?? '').toString();
                                    final isFull = u >= _totalUnits;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: borderColor),
                                      ),
                                      child: Row(
                                        children: [
                                          HugeIcon(
                                            icon: HugeIcons.strokeRoundedCalendar03,
                                            color: amberReadable,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '$s → $e',
                                                  style: TextStyle(
                                                    color: primaryText,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  isFull
                                                      ? '${'stay_rooms.full_label'.tr()} ($u/$_totalUnits)'
                                                      : '$u/$_totalUnits ${'stay_rooms.units_blocked_label'.tr()}',
                                                  style: TextStyle(
                                                    color: isFull
                                                        ? const Color(0xFFEF4444)
                                                        : amberReadable,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                if (noteText.isNotEmpty)
                                                  Text(
                                                    noteText,
                                                    style: TextStyle(color: secondaryText, fontSize: 11.5),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            onPressed: _isSaving ? null : () => _deleteBlockRange(idx),
                                            icon: const HugeIcon(
                                              icon: HugeIcons.strokeRoundedDelete02,
                                              color: Color(0xFFEF4444),
                                              size: 18,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
          ),

          // Ngam-style Floating Liquid Glass Top Header
          FloatingTopBar(
            isDark: isDark,
            leading: GlassNavButton.back(
              context: context,
              isDark: isDark,
              size: 44,
              iconSize: 20,
            ),
            title: 'stay_rooms.block_dates_title'.tr(),
            subtitle: _currentRoom != null
                ? '${_currentRoom!['name']} • $_totalUnits ${'stay_rooms.units_label'.tr()}'
                : null,
            actions: [
              GlassNavButton(
                icon: HugeIcons.strokeRoundedRefresh,
                isDark: isDark,
                size: 44,
                iconSize: 20,
                onTap: _loadData,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionSummaryCard(int maxRem, bool isDark) {
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));
    final nights = end.difference(start).inDays;
    final fmt = DateFormat('d MMM yyyy');
    final isFull = maxRem <= 0;
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF59E0B), isDark);
    final emeraldReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF10B981), isDark);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isFull ? const Color(0xFFEF4444) : const Color(0xFFF59E0B))
            .withValues(alpha: isDark ? 0.12 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isFull ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(
                icon: HugeIcons.strokeRoundedMoon02,
                color: isFull ? const Color(0xFFEF4444) : amberReadable,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${fmt.format(start)} → ${fmt.format(end)} ($nights ${'stay_rooms.nights_unit'.tr()})',
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  isFull
                      ? 'stay_rooms.date_already_full'.tr()
                      : '${'stay_rooms.remaining_units_label'.tr()}: $maxRem / $_totalUnits',
                  style: TextStyle(
                    color: isFull ? const Color(0xFFEF4444) : emeraldReadable,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!isFull && maxRem > 1)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _stepperBtn(
                      isDark: isDark,
                      icon: HugeIcons.strokeRoundedMinusSign,
                      onTap: _unitsToBlock > 1
                          ? () => setState(() => _unitsToBlock--)
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '$_unitsToBlock',
                        style: TextStyle(
                          color: primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _stepperBtn(
                      isDark: isDark,
                      icon: HugeIcons.strokeRoundedPlusSign,
                      onTap: _unitsToBlock < maxRem
                          ? () => setState(() => _unitsToBlock++)
                          : null,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepperBtn({
    required bool isDark,
    required List<List<dynamic>> icon,
    VoidCallback? onTap,
  }) {
    final enabledBg = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    final disabledBg = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: onTap != null ? enabledBg : disabledBg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: HugeIcon(
            icon: icon,
            size: 14,
            color: onTap != null
                ? NgamSurfaceTokens.textPrimary(isDark)
                : NgamSurfaceTokens.textMuted(isDark),
          ),
        ),
      ),
    );
  }

  Widget _buildIcalCard(bool isDark) {
    final cyanReadable = NgamSurfaceTokens.readableAccent(const Color(0xFF00E5FF), isDark);
    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    return GestureDetector(
      onTap: () => setState(() => _showIcal = !_showIcal),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: cyanReadable.withValues(alpha: isDark ? 0.06 : 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cyanReadable.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                HugeIcon(
                  icon: HugeIcons.strokeRoundedRefresh,
                  color: cyanReadable,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'stay_rooms.ical_sync_title'.tr(),
                    style: TextStyle(
                      color: cyanReadable,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                HugeIcon(
                  icon: _showIcal
                      ? HugeIcons.strokeRoundedArrowUp01
                      : HugeIcons.strokeRoundedArrowDown01,
                  color: cyanReadable,
                  size: 16,
                ),
              ],
            ),
            if (_showIcal) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _icalCtrl,
                style: TextStyle(color: primaryText, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'stay_rooms.ical_url_hint'.tr(),
                  hintStyle: TextStyle(color: mutedText, fontSize: 12.5),
                  filled: true,
                  fillColor: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: isDark
                        ? BorderSide.none
                        : BorderSide(color: NgamSurfaceTokens.border(false)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 38,
                child: ElevatedButton.icon(
                  onPressed: _isSyncingIcal ? null : _syncIcalNow,
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedRefresh,
                    color: Colors.white,
                    size: 15,
                  ),
                  label: Text(
                    'stay_rooms.ical_sync_btn'.tr(),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInlineCalendar(bool isDark) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstOfMonth = DateTime(_displayMonth.year, _displayMonth.month, 1);
    final daysInMonth = DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;
    final leadingBlanks = (firstOfMonth.weekday - 1) % 7;
    final totalCells = leadingBlanks + daysInMonth;
    const weekdays = ['Is', 'Se', 'Ra', 'Kh', 'Ju', 'Sa', 'Ah'];

    final primaryText = NgamSurfaceTokens.textPrimary(isDark);
    final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
    final mutedText = NgamSurfaceTokens.textMuted(isDark);
    final amberReadable = NgamSurfaceTokens.readableAccent(const Color(0xFFF59E0B), isDark);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: NgamSurfaceTokens.cardDecoration(isDark: isDark, radius: 20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () {
                  final prev = DateTime(_displayMonth.year, _displayMonth.month - 1, 1);
                  if (!prev.isBefore(DateTime(today.year, today.month, 1))) {
                    setState(() => _displayMonth = prev);
                  }
                },
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowLeft01,
                  color: secondaryText,
                  size: 18,
                ),
              ),
              Text(
                DateFormat('MMMM yyyy').format(_displayMonth),
                style: TextStyle(
                  color: primaryText,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                onPressed: () {
                  setState(() {
                    _displayMonth = DateTime(_displayMonth.year, _displayMonth.month + 1, 1);
                  });
                },
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: secondaryText,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: weekdays
                .map((w) => Expanded(
                      child: Center(
                        child: Text(
                          w,
                          style: TextStyle(
                            color: mutedText,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 5,
              crossAxisSpacing: 3,
              childAspectRatio: 0.92,
            ),
            itemCount: totalCells,
            itemBuilder: (ctx, idx) {
              if (idx < leadingBlanks) return const SizedBox.shrink();
              final dayNum = idx - leadingBlanks + 1;
              final date = DateTime(_displayMonth.year, _displayMonth.month, dayNum);
              final isPast = date.isBefore(today);
              final rem = isPast ? 0 : _remainingUnitsOn(date);
              final isFull = !isPast && rem <= 0;
              final isStart = _checkIn != null && date.isAtSameMomentAs(_checkIn!);
              final isEnd = _checkOut != null && date.isAtSameMomentAs(_checkOut!);
              final isInRange = _checkIn != null &&
                  _checkOut != null &&
                  date.isAfter(_checkIn!) &&
                  date.isBefore(_checkOut!);

              Color bg = Colors.transparent;
              Color fg = isPast
                  ? (isDark ? Colors.white24 : Colors.black26)
                  : primaryText;
              if (isStart || isEnd) {
                bg = const Color(0xFFF59E0B);
                fg = Colors.black;
              } else if (isInRange) {
                bg = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.24 : 0.20);
                fg = primaryText;
              } else if (isFull) {
                bg = const Color(0xFFEF4444).withValues(alpha: 0.14);
                fg = const Color(0xFFEF4444);
              }

              return GestureDetector(
                onTap: isPast ? null : () => _onDayTapped(date),
                child: Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$dayNum',
                        style: TextStyle(
                          color: fg,
                          fontSize: 12.5,
                          fontWeight: (isStart || isEnd) ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      if (!isPast)
                        Text(
                          isFull ? 'stay_rooms.full_short'.tr() : '$rem/$_totalUnits',
                          style: TextStyle(
                            color: (isStart || isEnd)
                                ? Colors.black87
                                : (isFull
                                    ? const Color(0xFFEF4444)
                                    : (rem < _totalUnits
                                        ? amberReadable
                                        : mutedText)),
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
