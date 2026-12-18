import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/settings/data/business_service.dart';
import '../../widgets/glass_toast.dart';

/// Unified "Sekat Tarikh" bottom sheet used by BOTH `AppointmentsPage` and
/// `StayRoomsManagementPage`.
///
/// Features:
/// - Selectable Room / Unit chips loaded from `business_settings.operating_hours['rooms']`
///   (zero manual typing / zero typo mismatch).
/// - Ngam-style inline monthly calendar date-range picker (tap Check-in -> tap Check-out)
///   with existing blocked dates highlighted.
/// - Syncs blocked ranges to BOTH `business_settings.operating_hours['rooms'][i]['blocked_dates']`
///   AND `public.bookings` (`source: 'manual_block'`) so Appointments, Stay Rooms, and
///   customer availability (`get_booked_slots`) stay 100% in sync.
/// - Optional iCal (.ics) auto-sync for Airbnb / Agoda / Booking.com.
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

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _UnifiedBlockDatesSheet(
      businessId: bizId,
      initialRooms: initialRooms,
      initialRoomIndex: initialRoomIndex,
      onRoomsUpdated: onRoomsUpdated,
      onBookingsChanged: onBookingsChanged,
    ),
  );
  return result == true;
}

class _UnifiedBlockDatesSheet extends StatefulWidget {
  final String businessId;
  final List<Map<String, dynamic>>? initialRooms;
  final int? initialRoomIndex;
  final Future<void> Function(List<Map<String, dynamic>> updatedRooms)? onRoomsUpdated;
  final VoidCallback? onBookingsChanged;

  const _UnifiedBlockDatesSheet({
    required this.businessId,
    this.initialRooms,
    this.initialRoomIndex,
    this.onRoomsUpdated,
    this.onBookingsChanged,
  });

  @override
  State<_UnifiedBlockDatesSheet> createState() => _UnifiedBlockDatesSheetState();
}

class _UnifiedBlockDatesSheetState extends State<_UnifiedBlockDatesSheet> {
  final _client = Supabase.instance.client;
  final _noteCtrl = TextEditingController();
  final _icalCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSyncingIcal = false;
  bool _showIcal = false;

  Map<String, dynamic> _operatingHours = {};
  List<Map<String, dynamic>> _rooms = [];
  // -1 = All Units (whole property), >= 0 = specific room index in _rooms
  int _selectedRoomIdx = -1;

  late DateTime _displayMonth;
  DateTime? _checkIn;
  DateTime? _checkOut;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _displayMonth = DateTime(today.year, today.month, 1);
    _checkIn = today;
    _checkOut = today.add(const Duration(days: 1));
    _initData();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _icalCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    try {
      final row = await _client
          .from('business_settings')
          .select('operating_hours')
          .eq('business_id', widget.businessId)
          .maybeSingle();

      final op = row?['operating_hours'] is Map
          ? Map<String, dynamic>.from(row!['operating_hours'] as Map)
          : <String, dynamic>{};

      List<Map<String, dynamic>> rooms = [];
      if (widget.initialRooms != null && widget.initialRooms!.isNotEmpty) {
        rooms = widget.initialRooms!.map((r) => Map<String, dynamic>.from(r)).toList();
      } else if (op['rooms'] is List) {
        rooms = (op['rooms'] as List)
            .whereType<Map>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
      }

      int selectedIdx = -1;
      if (widget.initialRoomIndex != null &&
          widget.initialRoomIndex! >= 0 &&
          widget.initialRoomIndex! < rooms.length) {
        selectedIdx = widget.initialRoomIndex!;
      } else if (rooms.length == 1) {
        selectedIdx = 0;
      }

      if (mounted) {
        setState(() {
          _operatingHours = op;
          _rooms = rooms;
          _selectedRoomIdx = selectedIdx;
          _syncIcalField();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _syncIcalField() {
    if (_selectedRoomIdx >= 0 && _selectedRoomIdx < _rooms.length) {
      _icalCtrl.text = (_rooms[_selectedRoomIdx]['ical_url'] ?? '').toString();
    } else {
      _icalCtrl.text = '';
    }
  }

  String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime? _parseIso(String raw) {
    final s = raw.trim();
    if (s.length < 10) return null;
    return DateTime.tryParse(s.substring(0, 10));
  }

  List<Map<String, dynamic>> _currentBlockedRanges() {
    if (_selectedRoomIdx >= 0 && _selectedRoomIdx < _rooms.length) {
      final raw = _rooms[_selectedRoomIdx]['blocked_dates'];
      if (raw is List) {
        return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      return [];
    }
    // All units: aggregate unique ranges
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final r in _rooms) {
      final raw = r['blocked_dates'];
      if (raw is List) {
        for (final item in raw.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final key = '${m['start']}_${m['end']}';
          if (seen.add(key)) out.add(m);
        }
      }
    }
    return out;
  }

  bool _isDateBlocked(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    for (final r in _currentBlockedRanges()) {
      final s = _parseIso((r['start'] ?? '').toString());
      final e = _parseIso((r['end'] ?? '').toString());
      if (s == null || e == null) continue;
      if (!d.isBefore(s) && d.isBefore(e)) return true;
    }
    return false;
  }

  void _onDayTapped(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) return;

    setState(() {
      if (_checkIn == null || (_checkIn != null && _checkOut != null)) {
        _checkIn = day;
        _checkOut = null;
      } else {
        if (day.isAfter(_checkIn!)) {
          _checkOut = day;
        } else if (day.isAtSameMomentAs(_checkIn!)) {
          _checkOut = day.add(const Duration(days: 1));
        } else {
          _checkIn = day;
          _checkOut = null;
        }
      }
    });
  }

  Future<void> _persistRoomsToDb(List<Map<String, dynamic>> updatedRooms) async {
    if (widget.onRoomsUpdated != null) {
      await widget.onRoomsUpdated!(updatedRooms);
      return;
    }
    final merged = Map<String, dynamic>.from(_operatingHours);
    merged['rooms'] = updatedRooms;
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
  }

  Future<void> _saveBlockRange() async {
    if (_checkIn == null) return;
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));
    final nights = end.difference(start).inDays;
    final startStr = _fmtIso(start);
    final endStr = _fmtIso(end);
    final note = _noteCtrl.text.trim();

    setState(() => _isSaving = true);
    try {
      final updatedRooms = _rooms.map((r) => Map<String, dynamic>.from(r)).toList();
      final targetIndices = _selectedRoomIdx >= 0 && _selectedRoomIdx < updatedRooms.length
          ? [_selectedRoomIdx]
          : List.generate(updatedRooms.length, (i) => i);

      // 1. Update business_settings.operating_hours['rooms'][i]['blocked_dates']
      for (final idx in targetIndices) {
        final room = updatedRooms[idx];
        final totalUnits = (room['unit_count'] as num?)?.toInt() ?? 1;
        final existing = room['blocked_dates'] is List
            ? (room['blocked_dates'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];
        existing.add({
          'start': startStr,
          'end': endStr,
          'units_blocked': totalUnits,
          'source': 'manual',
          if (note.isNotEmpty) 'note': note,
        });
        room['blocked_dates'] = existing;
      }

      if (updatedRooms.isNotEmpty) {
        await _persistRoomsToDb(updatedRooms);
      }

      // 2. Also insert manual_block row(s) into public.bookings so Appointments & get_booked_slots stay 100% synced
      final bizName = (BusinessService.cachedProfile?['business_name'] ?? 'Homestay').toString();
      if (targetIndices.isEmpty) {
        await _client.from('bookings').insert({
          'business_id': widget.businessId,
          'customer_name': note.isNotEmpty ? note : 'Sekat Tarikh (Manual)',
          'service_name': '$bizName ($nights Malam)',
          'booking_date': startStr,
          'booking_time': '15:00',
          'status': 'confirmed',
          'total_price': 0,
          'pax': 1,
          'booking_metadata': {
            'source': 'manual_block',
            'check_in_date': startStr,
            'check_out_date': endStr,
            'nights_count': nights,
            if (note.isNotEmpty) 'notes': note,
          },
        });
      } else {
        for (final idx in targetIndices) {
          final room = updatedRooms[idx];
          final rId = (room['id'] ?? '').toString();
          final rName = (room['name'] ?? bizName).toString();
          await _client.from('bookings').insert({
            'business_id': widget.businessId,
            'customer_name': note.isNotEmpty ? note : 'Sekat Tarikh (Manual)',
            'service_name': '$rName ($nights Malam)',
            'booking_date': startStr,
            'booking_time': '15:00',
            'status': 'confirmed',
            'total_price': 0,
            'pax': 1,
            'booking_metadata': {
              'source': 'manual_block',
              if (rId.isNotEmpty) 'room_id': rId,
              'room_name': rName,
              'check_in_date': startStr,
              'check_out_date': endStr,
              'nights_count': nights,
              if (note.isNotEmpty) 'notes': note,
            },
          });
        }
      }

      if (mounted) {
        setState(() {
          _rooms = updatedRooms;
          _noteCtrl.clear();
          _isSaving = false;
        });
        widget.onBookingsChanged?.call();
        showGlassToast(
          context,
          'stay_rooms.block_dates_saved'.tr(),
          type: GlassToastType.success,
        );
      }
    } catch (e) {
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

  Future<void> _deleteBlockRange(Map<String, dynamic> range) async {
    final startStr = (range['start'] ?? '').toString();
    final endStr = (range['end'] ?? '').toString();
    setState(() => _isSaving = true);
    try {
      final updatedRooms = _rooms.map((r) => Map<String, dynamic>.from(r)).toList();
      final targetIndices = _selectedRoomIdx >= 0 && _selectedRoomIdx < updatedRooms.length
          ? [_selectedRoomIdx]
          : List.generate(updatedRooms.length, (i) => i);

      for (final idx in targetIndices) {
        final room = updatedRooms[idx];
        final existing = room['blocked_dates'] is List
            ? (room['blocked_dates'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];
        existing.removeWhere((e) =>
            (e['start'] ?? '').toString() == startStr &&
            (e['end'] ?? '').toString() == endStr);
        room['blocked_dates'] = existing;
      }

      if (updatedRooms.isNotEmpty) {
        await _persistRoomsToDb(updatedRooms);
      }

      // Cancel matching manual_block bookings on that start date
      await _client
          .from('bookings')
          .update({'status': 'cancelled'})
          .eq('business_id', widget.businessId)
          .eq('booking_date', startStr)
          .contains('booking_metadata', {'source': 'manual_block', 'check_out_date': endStr});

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
          'units_blocked': 1,
          'source': 'ical',
        });
      }
    }
    return result;
  }

  Future<void> _syncIcalNow() async {
    if (_selectedRoomIdx < 0 || _selectedRoomIdx >= _rooms.length) return;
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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final blockedRanges = _currentBlockedRanges();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF141826),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 12, 18, 16 + bottomInset),
          child: _isLoading
              ? const SizedBox(
                  height: 220,
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                  ),
                )
              : SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(100),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const HugeIcon(
                            icon: HugeIcons.strokeRoundedCalendarRemove01,
                            color: Color(0xFFF59E0B),
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'stay_rooms.block_dates_title'.tr(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'stay_rooms.block_dates_hint'.tr(),
                        style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.35),
                      ),
                      const SizedBox(height: 14),

                      // 1. Selectable Unit / Room Chips (Zero Typing!)
                      if (_rooms.isNotEmpty) ...[
                        Text(
                          'stay_rooms.select_unit_label'.tr(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              if (_rooms.length > 1)
                                _buildUnitChip(
                                  label: 'stay_rooms.all_units_chip'.tr(),
                                  selected: _selectedRoomIdx == -1,
                                  onTap: () => setState(() {
                                    _selectedRoomIdx = -1;
                                    _syncIcalField();
                                  }),
                                ),
                              ...List.generate(_rooms.length, (i) {
                                final name = (_rooms[i]['name'] ?? 'Unit ${i + 1}').toString();
                                return _buildUnitChip(
                                  label: name,
                                  selected: _selectedRoomIdx == i,
                                  onTap: () => setState(() {
                                    _selectedRoomIdx = i;
                                    _syncIcalField();
                                  }),
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 2. Ngam-Style Inline Monthly Calendar Range Picker
                      _buildInlineCalendar(),
                      const SizedBox(height: 12),

                      // Selected range summary pill
                      if (_checkIn != null) _buildSelectedRangePill(),
                      const SizedBox(height: 12),

                      // 3. Optional Note / Guest Name
                      TextField(
                        controller: _noteCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: 'stay_rooms.block_note_hint'.tr(),
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. Primary Confirm Block Button
                      SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: (_isSaving || _checkIn == null) ? null : _saveBlockRange,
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
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),

                      // 5. Collapsible iCal Sync (only when a specific room is selected)
                      if (_selectedRoomIdx >= 0 && _selectedRoomIdx < _rooms.length) ...[
                        const SizedBox(height: 12),
                        GestureDetector(
                          onTap: () => setState(() => _showIcal = !_showIcal),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.22),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const HugeIcon(
                                      icon: HugeIcons.strokeRoundedRefresh,
                                      color: Color(0xFF00E5FF),
                                      size: 16,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'stay_rooms.ical_sync_title'.tr(),
                                        style: const TextStyle(
                                          color: Color(0xFF00E5FF),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    HugeIcon(
                                      icon: _showIcal
                                          ? HugeIcons.strokeRoundedArrowUp01
                                          : HugeIcons.strokeRoundedArrowDown01,
                                      color: const Color(0xFF00E5FF),
                                      size: 16,
                                    ),
                                  ],
                                ),
                                if (_showIcal) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _icalCtrl,
                                    style: const TextStyle(color: Colors.white, fontSize: 13),
                                    decoration: InputDecoration(
                                      hintText: 'stay_rooms.ical_url_hint'.tr(),
                                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                                      filled: true,
                                      fillColor: Colors.white.withValues(alpha: 0.06),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide.none,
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
                        ),
                      ],

                      // 6. Existing Blocked Ranges List
                      if (blockedRanges.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'stay_rooms.blocked_list_title'.tr(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...blockedRanges.map((r) {
                          final s = (r['start'] ?? '').toString();
                          final e = (r['end'] ?? '').toString();
                          final noteText = (r['note'] ?? '').toString();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                            ),
                            child: Row(
                              children: [
                                const HugeIcon(
                                  icon: HugeIcons.strokeRoundedCalendar03,
                                  color: Color(0xFFF59E0B),
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$s → $e',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (noteText.isNotEmpty)
                                        Text(
                                          noteText,
                                          style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: _isSaving ? null : () => _deleteBlockRange(r),
                                  icon: const HugeIcon(
                                    icon: HugeIcons.strokeRoundedDelete02,
                                    color: Color(0xFFEF4444),
                                    size: 18,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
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
    );
  }

  Widget _buildUnitChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFFF59E0B)
                : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? const Color(0xFFF59E0B)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black : Colors.white70,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedRangePill() {
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));
    final nights = end.difference(start).inDays;
    final fmt = DateFormat('d MMM yyyy');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const HugeIcon(
            icon: HugeIcons.strokeRoundedMoon02,
            color: Color(0xFFF59E0B),
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${fmt.format(start)} → ${fmt.format(end)} ($nights ${'stay_rooms.nights_unit'.tr()})',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineCalendar() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstOfMonth = DateTime(_displayMonth.year, _displayMonth.month, 1);
    final daysInMonth = DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;
    final leadingBlanks = (firstOfMonth.weekday - 1) % 7; // Mon = 0
    final totalCells = leadingBlanks + daysInMonth;
    const weekdays = ['Is', 'Se', 'Ra', 'Kh', 'Ju', 'Sa', 'Ah'];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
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
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowLeft01,
                  color: Colors.white70,
                  size: 18,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
              Text(
                DateFormat('MMMM yyyy').format(_displayMonth),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                onPressed: () {
                  setState(() {
                    _displayMonth = DateTime(_displayMonth.year, _displayMonth.month + 1, 1);
                  });
                },
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: Colors.white70,
                  size: 18,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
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
                          style: const TextStyle(
                            color: Colors.white38,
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
              mainAxisSpacing: 4,
              crossAxisSpacing: 2,
              childAspectRatio: 1.15,
            ),
            itemCount: totalCells,
            itemBuilder: (ctx, idx) {
              if (idx < leadingBlanks) return const SizedBox.shrink();
              final dayNum = idx - leadingBlanks + 1;
              final date = DateTime(_displayMonth.year, _displayMonth.month, dayNum);
              final isPast = date.isBefore(today);
              final isBlocked = _isDateBlocked(date);
              final isStart = _checkIn != null && date.isAtSameMomentAs(_checkIn!);
              final isEnd = _checkOut != null && date.isAtSameMomentAs(_checkOut!);
              final isInRange = _checkIn != null &&
                  _checkOut != null &&
                  date.isAfter(_checkIn!) &&
                  date.isBefore(_checkOut!);

              Color bg = Colors.transparent;
              Color fg = isPast ? Colors.white24 : Colors.white;
              if (isStart || isEnd) {
                bg = const Color(0xFFF59E0B);
                fg = Colors.black;
              } else if (isInRange) {
                bg = const Color(0xFFF59E0B).withValues(alpha: 0.24);
                fg = Colors.white;
              }

              return GestureDetector(
                onTap: isPast ? null : () => _onDayTapped(date),
                child: Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        '$dayNum',
                        style: TextStyle(
                          color: fg,
                          fontSize: 12.5,
                          fontWeight: (isStart || isEnd) ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      if (isBlocked && !isStart && !isEnd)
                        Positioned(
                          bottom: 3,
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: const BoxDecoration(
                              color: Color(0xFFEF4444),
                              shape: BoxShape.circle,
                            ),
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
