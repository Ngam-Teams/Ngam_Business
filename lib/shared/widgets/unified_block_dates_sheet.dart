import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/settings/data/business_service.dart';
import '../../widgets/glass_nav_button.dart';
import '../../widgets/glass_toast.dart';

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
            .select('id, service_name, booking_date, status, booking_metadata')
            .eq('business_id', widget.businessId)
            .not('status', 'in', '("cancelled","rejected","no_show","completed")'),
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

  int get _totalUnits {
    final r = _currentRoom;
    if (r == null) return 1;
    final raw = (r['units_count'] as num?)?.toInt() ??
        (r['unit_count'] as num?)?.toInt() ??
        1;
    return raw.clamp(1, 99);
  }

  String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime? _parseIso(String raw) {
    final s = raw.trim();
    if (s.length < 10) return null;
    return DateTime.tryParse(s.substring(0, 10));
  }

  List<Map<String, dynamic>> _currentBlockedRanges() {
    final r = _currentRoom;
    if (r == null) return [];
    final raw = r['blocked_dates'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  /// Counts how many units of the selected room are manually/iCal blocked on [day].
  int _blockedUnitsOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    int total = 0;
    for (final r in _currentBlockedRanges()) {
      final s = _parseIso((r['start'] ?? r['from'] ?? '').toString());
      final e = _parseIso((r['end'] ?? r['to'] ?? '').toString());
      if (s == null || e == null) continue;
      final bool inRange = !d.isBefore(s) && (s.isAtSameMomentAs(e) ? !d.isAfter(e) : d.isBefore(e));
      if (inRange) {
        final u = (r['units'] as num?)?.toInt() ??
            (r['units_blocked'] as num?)?.toInt() ??
            1;
        total += u.clamp(1, 99);
      }
    }
    return total;
  }

  /// Counts how many real customer bookings overlap [day] for the selected room.
  int _bookedUnitsOn(DateTime day) {
    final room = _currentRoom;
    final roomId = (room?['id'] ?? '').toString().trim();
    final roomName = (room?['name'] ?? '').toString().trim().toLowerCase();
    final d = DateTime(day.year, day.month, day.day);

    int count = 0;
    for (final b in _activeBookings) {
      final meta = b['booking_metadata'] is Map
          ? Map<String, dynamic>.from(b['booking_metadata'] as Map)
          : const <String, dynamic>{};
      // Skip legacy manual_block rows so we never double-count with blocked_dates
      if (meta['source']?.toString() == 'manual_block') continue;
      // Skip abandoned unpaid holding rows
      final st = (b['status'] ?? '').toString().toLowerCase().trim();
      final paySt = (meta['payment_status'] ?? '').toString().toLowerCase().trim();
      if (st == 'holding' && paySt != 'paid') continue;

      // Match room if multiple rooms exist
      if (_rooms.length > 1 && room != null) {
        final bRoomId = (meta['room_id'] ?? '').toString().trim();
        final bRoomName = (meta['room_name'] ?? '').toString().trim().toLowerCase();
        final bService = (b['service_name'] ?? '').toString().trim().toLowerCase();
        final matched = (roomId.isNotEmpty && bRoomId == roomId) ||
            (roomName.isNotEmpty && (bRoomName == roomName || bService.contains(roomName)));
        if (!matched) continue;
      }

      final start = _parseIso((meta['check_in_date'] ?? b['booking_date'] ?? '').toString());
      if (start == null) continue;
      DateTime? end = _parseIso((meta['check_out_date'] ?? '').toString());
      if (end == null) {
        final nights = int.tryParse('${meta['nights_count'] ?? 1}') ?? 1;
        end = start.add(Duration(days: nights.clamp(1, 365)));
      }
      if (!d.isBefore(start) && d.isBefore(end)) {
        final qty = (meta['rooms_count'] as num?)?.toInt() ?? 1;
        count += qty.clamp(1, 99);
      }
    }
    return count;
  }

  int _remainingUnitsOn(DateTime day) {
    final used = _bookedUnitsOn(day) + _blockedUnitsOn(day);
    return (_totalUnits - used).clamp(0, _totalUnits);
  }

  /// Minimum remaining units across every night in [_checkIn, _checkOut).
  int _minRemainingInSelection() {
    if (_checkIn == null) return 0;
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));
    int minRem = _totalUnits;
    for (DateTime cur = start; cur.isBefore(end); cur = cur.add(const Duration(days: 1))) {
      final rem = _remainingUnitsOn(cur);
      if (rem < minRem) minRem = rem;
    }
    return minRem;
  }

  void _onDayTapped(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) return;

    // Don't allow picking a completely full day as check-in
    if (_checkIn == null || (_checkIn != null && _checkOut != null)) {
      if (_remainingUnitsOn(day) <= 0) {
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
      // Verify every night in [_checkIn, day) has at least 1 unit remaining
      for (DateTime cur = _checkIn!; cur.isBefore(day); cur = cur.add(const Duration(days: 1))) {
        if (_remainingUnitsOn(cur) <= 0) {
          showGlassToast(
            context,
            'stay_rooms.range_contains_full_date'.tr(),
            type: GlassToastType.error,
          );
          return;
        }
      }
      setState(() {
        _checkOut = day;
        final maxRem = _minRemainingInSelection();
        if (_unitsToBlock > maxRem) _unitsToBlock = maxRem.clamp(1, _totalUnits);
      });
    } else if (day.isAtSameMomentAs(_checkIn!)) {
      setState(() {
        _checkOut = day.add(const Duration(days: 1));
        final maxRem = _minRemainingInSelection();
        if (_unitsToBlock > maxRem) _unitsToBlock = maxRem.clamp(1, _totalUnits);
      });
    } else {
      if (_remainingUnitsOn(day) <= 0) {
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
    if (_checkIn == null || _currentRoom == null) return;
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));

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
    final qty = _unitsToBlock.clamp(1, maxRem);
    final startStr = _fmtIso(start);
    final endStr = _fmtIso(end);
    final note = _noteCtrl.text.trim();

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

      existing.add({
        'start': startStr,
        'end': endStr,
        'units': qty,
        'units_blocked': qty,
        'source': 'manual',
        if (note.isNotEmpty) 'note': note,
      });
      room['blocked_dates'] = existing;

      await _persistRoomsToDb(updatedRooms);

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

      if (rangeIndex >= 0 && rangeIndex < existing.length) {
        existing.removeAt(rangeIndex);
      }
      room['blocked_dates'] = existing;
      await _persistRoomsToDb(updatedRooms);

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
    final topInset = MediaQuery.of(context).padding.top;
    final blockedRanges = _currentBlockedRanges();
    final maxRem = _checkIn != null ? _minRemainingInSelection() : 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0C0C0C),
      body: Stack(
        children: [
          Positioned.fill(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                  )
                : _rooms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'stay_rooms.no_rooms_yet'.tr(),
                            style: const TextStyle(color: Colors.white60, fontSize: 14),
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
                                  style: const TextStyle(
                                    color: Colors.white70,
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
                                      final uCount = ((r['units_count'] as num?)?.toInt() ??
                                              (r['unit_count'] as num?)?.toInt() ??
                                              1)
                                          .clamp(1, 99);
                                      final selected = _selectedRoomIdx == i;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: GestureDetector(
                                          onTap: () => setState(() {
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
                                                  : Colors.white.withValues(alpha: 0.06),
                                              borderRadius: BorderRadius.circular(999),
                                              border: Border.all(
                                                color: selected
                                                    ? const Color(0xFFF59E0B)
                                                    : Colors.white.withValues(alpha: 0.14),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  name,
                                                  style: TextStyle(
                                                    color: selected ? Colors.black : Colors.white,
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
                                                        : Colors.white.withValues(alpha: 0.1),
                                                    borderRadius: BorderRadius.circular(99),
                                                  ),
                                                  child: Text(
                                                    '$uCount',
                                                    style: TextStyle(
                                                      color: selected ? Colors.black : Colors.white70,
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
                                const SizedBox(height: 16),

                                // 2. Ngam-style Inline Calendar with Live Remaining Units per Day
                                _buildInlineCalendar(),
                                const SizedBox(height: 14),

                                // 3. Selection Summary + Unit Stepper
                                if (_checkIn != null) ...[
                                  _buildSelectionSummaryCard(maxRem),
                                  const SizedBox(height: 12),
                                ],

                                // 4. Optional Note
                                TextField(
                                  controller: _noteCtrl,
                                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                  decoration: InputDecoration(
                                    hintText: 'stay_rooms.block_note_hint'.tr(),
                                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.06),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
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
                                      disabledBackgroundColor: Colors.white12,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // 6. Collapsible iCal Sync
                                _buildIcalCard(),
                                const SizedBox(height: 18),

                                // 7. Existing Blocked Dates List
                                if (blockedRanges.isNotEmpty) ...[
                                  Text(
                                    'stay_rooms.blocked_list_title'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white70,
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
                                        color: Colors.white.withValues(alpha: 0.05),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                                      ),
                                      child: Row(
                                        children: [
                                          const HugeIcon(
                                            icon: HugeIcons.strokeRoundedCalendar03,
                                            color: Color(0xFFF59E0B),
                                            size: 18,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '$s → $e',
                                                  style: const TextStyle(
                                                    color: Colors.white,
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
                                                        : const Color(0xFFF59E0B),
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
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
            isDark: true,
            leading: GlassNavButton.back(
              context: context,
              isDark: true,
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
                isDark: true,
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

  Widget _buildSelectionSummaryCard(int maxRem) {
    final start = _checkIn!;
    final end = (_checkOut != null && _checkOut!.isAfter(start))
        ? _checkOut!
        : start.add(const Duration(days: 1));
    final nights = end.difference(start).inDays;
    final fmt = DateFormat('d MMM yyyy');
    final isFull = maxRem <= 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isFull ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)).withValues(alpha: 0.12),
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
                color: isFull ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${fmt.format(start)} → ${fmt.format(end)} ($nights ${'stay_rooms.nights_unit'.tr()})',
                  style: const TextStyle(
                    color: Colors.white,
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
                    color: isFull ? const Color(0xFFEF4444) : const Color(0xFF10B981),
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
                      icon: HugeIcons.strokeRoundedMinusSign,
                      onTap: _unitsToBlock > 1
                          ? () => setState(() => _unitsToBlock--)
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '$_unitsToBlock',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _stepperBtn(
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

  Widget _stepperBtn({required List<List<dynamic>> icon, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: onTap != null
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: HugeIcon(
            icon: icon,
            size: 14,
            color: onTap != null ? Colors.white : Colors.white24,
          ),
        ),
      ),
    );
  }

  Widget _buildIcalCard() {
    return GestureDetector(
      onTap: () => setState(() => _showIcal = !_showIcal),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF00E5FF).withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.22)),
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
                      fontSize: 12.5,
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
    );
  }

  Widget _buildInlineCalendar() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstOfMonth = DateTime(_displayMonth.year, _displayMonth.month, 1);
    final daysInMonth = DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;
    final leadingBlanks = (firstOfMonth.weekday - 1) % 7;
    final totalCells = leadingBlanks + daysInMonth;
    const weekdays = ['Is', 'Se', 'Ra', 'Kh', 'Ju', 'Sa', 'Ah'];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20),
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
              ),
              Text(
                DateFormat('MMMM yyyy').format(_displayMonth),
                style: const TextStyle(
                  color: Colors.white,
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
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: Colors.white70,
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
              Color fg = isPast ? Colors.white24 : Colors.white;
              if (isStart || isEnd) {
                bg = const Color(0xFFF59E0B);
                fg = Colors.black;
              } else if (isInRange) {
                bg = const Color(0xFFF59E0B).withValues(alpha: 0.24);
                fg = Colors.white;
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
                                        ? const Color(0xFFF59E0B)
                                        : Colors.white38)),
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
