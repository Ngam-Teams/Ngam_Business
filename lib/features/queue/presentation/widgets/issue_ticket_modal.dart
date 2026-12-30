import 'package:easy_localization/easy_localization.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../widgets/glass_toast.dart';
import '../../../settings/data/business_service.dart';
import '../../../settings/models/business_capabilities.dart';
import '../../data/queue_service.dart';
import '../../models/queue_ticket_model.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/glass_bottom_sheet.dart';

class IssueTicketModal extends StatefulWidget {
  final QueueService queueService;

  const IssueTicketModal({super.key, required this.queueService});

  static Future<QueueTicketModel?> show({
    required BuildContext context,
    required QueueService queueService,
  }) {
    return showGlassModalBottomSheet<QueueTicketModel>(
      context: context,
      isScrollControlled: true,
      builder: (_) => IssueTicketModal(queueService: queueService),
    );
  }

  @override
  State<IssueTicketModal> createState() => _IssueTicketModalState();
}

class _IssueTicketModalState extends State<IssueTicketModal> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _serviceCtrl = TextEditingController();
  final _chairCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _submitting = false;

  List<Map<String, dynamic>> _staffMembers = [];
  String? _selectedStaffId;
  String? _selectedStaffName;

  List<Map<String, dynamic>> _serviceItems = [];
  String? _selectedServiceId;

  List<String> _stationOptions = [];
  String _stationSectionTitleKey = 'queue.station_chair_choice';

  @override
  void initState() {
    super.initState();
    _stationOptions = [
      'queue.chair_prefix'.tr(args: ['1']),
      'queue.chair_prefix'.tr(args: ['2']),
      'queue.chair_prefix'.tr(args: ['3']),
      'queue.chair_prefix'.tr(args: ['4']),
      'queue.station_main_counter'.tr(),
    ];
    _chairCtrl.text = _stationOptions.first;
    _loadStoreServicesAndChairs();
  }

  String _stationLabelForIndex(String stationType, int index) {
    switch (stationType) {
      case 'bay':
        return 'queue.bay_prefix'.tr(args: ['$index']);
      case 'bilik':
        return 'queue.room_prefix'.tr(args: ['$index']);
      case 'meja':
        return 'queue.table_prefix'.tr(args: ['$index']);
      case 'gelanggang':
        return 'queue.court_prefix'.tr(args: ['$index']);
      case 'kaunter':
        return 'queue.counter_prefix'.tr(args: ['$index']);
      default:
        return 'queue.chair_prefix'.tr(args: ['$index']);
    }
  }

  String _stationHeaderKeyForType(String stationType) {
    switch (stationType) {
      case 'bay':
        return 'queue.station_bay_choice';
      case 'bilik':
        return 'queue.station_room_choice';
      case 'meja':
        return 'queue.station_table_choice';
      case 'gelanggang':
        return 'queue.station_court_choice';
      case 'kaunter':
        return 'queue.station_counter_choice';
      default:
        return 'queue.station_chair_choice';
    }
  }

  Future<void> _loadStoreServicesAndChairs() async {
    try {
      final profile = BusinessService.cachedProfile ?? await BusinessService().getBusinessProfile();
      if (profile == null) return;
      final shopId = profile['id']?.toString();
      final caps = BusinessCapabilities.fromProfile(profile);
      final stationType = caps.defaultStationType;

      // 1. Niche-adaptive station list based on total_chairs in settings
      int totalStations = 4;
      if (profile['settings'] is Map) {
        final settings = profile['settings'] as Map;
        final configured = (settings['total_chairs'] as num?)?.toInt() ?? 0;
        if (configured > 0) totalStations = configured.clamp(1, 12);
      }
      final stations = List.generate(
        totalStations,
        (i) => _stationLabelForIndex(stationType, i + 1),
      )..add('queue.station_main_counter'.tr());

      if (mounted) {
        setState(() {
          _stationOptions = stations;
          _stationSectionTitleKey = _stationHeaderKeyForType(stationType);
          _chairCtrl.text = stations.first;
        });
      }

      if (shopId != null && shopId.isNotEmpty) {
        // 2. Dynamic services filtered to item_type = 'service' (fallback to active items if none)
        final rows = await Supabase.instance.client
            .from('business_products')
            .select('id, name, item_type, is_active, price, duration_minutes')
            .eq('shop_id', shopId)
            .eq('is_active', true)
            .order('created_at', ascending: true);
        final allActive = (rows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((r) => (r['name']?.toString().trim().isNotEmpty ?? false))
            .toList();
        final servicesOnly = allActive
            .where((r) => (r['item_type']?.toString().toLowerCase() ?? '') == 'service')
            .toList();
        final pickedList = servicesOnly.isNotEmpty ? servicesOnly : allActive;

        if (pickedList.isNotEmpty && mounted) {
          setState(() {
            _serviceItems = pickedList;
            _selectedServiceId = pickedList.first['id']?.toString();
            _serviceCtrl.text = pickedList.first['name'].toString().trim();
          });
        }

        // 3. Dynamic bookable staff members (include both active & pending_invite)
        final staffRows = await Supabase.instance.client
            .from('team_members')
            .select('id, user_id, role, name, email, status, is_bookable')
            .eq('business_id', shopId)
            .inFilter('status', ['active', 'pending_invite']);
        final bookableStaff = (staffRows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((r) => r['is_bookable'] != false && (r['name']?.toString().trim().isNotEmpty ?? false))
            .toList();
        if (mounted) {
          setState(() {
            _staffMembers = bookableStaff;
          });
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _serviceCtrl.dispose();
    _chairCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      final ticket = await widget.queueService.issueTicket(
        customerName: _nameCtrl.text.trim(),
        phoneNumber: _phoneCtrl.text.trim(),
        serviceName: _serviceCtrl.text.trim(),
        serviceId: _selectedServiceId,
        stationOrChair: _chairCtrl.text.trim(),
        assignedStaffId: _selectedStaffId,
        assignedStaffName: _selectedStaffName,
        notes: _notesCtrl.text.trim(),
      );

      if (!mounted) return;
      showGlassToast(
        context,
        'queue.ticket_issued_toast'.tr(args: [ticket.ticketNumber]),
        customColor: const Color(0xFF44CF6C),
      );
      Navigator.pop(context, ticket);
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isLandscape = MediaQuery.of(context).size.width > MediaQuery.of(context).size.height;

    return Center(
      child: Container(
        constraints: BoxConstraints(
          maxWidth: isLandscape ? 580 : double.infinity,
          maxHeight: MediaQuery.of(context).size.height * (isLandscape ? 0.95 : 0.9),
        ),
        margin: EdgeInsets.only(bottom: bottomInset),
        decoration: BoxDecoration(
          color: NgamSurfaceTokens.cardBg(isDark),
          borderRadius: isLandscape
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: NgamSurfaceTokens.border(isDark)),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.handleColor(isDark),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'queue.register_walkin_title'.tr(),
                        style: TextStyle(
                          color: NgamSurfaceTokens.textPrimary(isDark),
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'queue.register_walkin_sub'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: NgamSurfaceTokens.iconMuted(isDark)),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Customer Name
                      _buildField(
                        controller: _nameCtrl,
                        label: 'queue.customer_name_req'.tr(),
                        hint: 'queue.name_placeholder'.tr(),
                        validator: (val) =>
                            (val == null || val.trim().isEmpty) ? 'queue.name_validation'.tr() : null,
                      ),
                      const SizedBox(height: 12),

                      // Phone Number
                      _buildField(
                        controller: _phoneCtrl,
                        label: 'queue.phone_wa_label'.tr(),
                        hint: 'queue.phone_placeholder'.tr(),
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 16),

                      // Staff Assignment
                      if (_staffMembers.isNotEmpty) ...[
                        Text(
                          'queue.assigned_staff'.tr(),
                          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text(
                                'queue.any_staff'.tr(),
                                style: TextStyle(
                                  color: _selectedStaffId == null ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 12,
                                ),
                              ),
                              selected: _selectedStaffId == null,
                              selectedColor: const Color(0xFF42A5F5),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              side: BorderSide(color: _selectedStaffId == null ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark)),
                              onSelected: (val) {
                                if (val) {
                                  setState(() {
                                    _selectedStaffId = null;
                                    _selectedStaffName = null;
                                  });
                                }
                              },
                            ),
                            ..._staffMembers.map((sm) {
                              final staffId = sm['id']?.toString() ?? '';
                              final staffName = sm['name']?.toString() ?? 'queue.staff_default'.tr();
                              final isSel = _selectedStaffId == staffId;
                              return ChoiceChip(
                                label: Text(staffName, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                                selected: isSel,
                                selectedColor: const Color(0xFF42A5F5),
                                backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                                side: BorderSide(color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark)),
                                onSelected: (val) {
                                  if (val) {
                                    setState(() {
                                      _selectedStaffId = staffId;
                                      _selectedStaffName = staffName;
                                    });
                                  }
                                },
                              );
                            }),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Service selector
                      Text(
                        'queue.service_requested'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      if (_serviceItems.isNotEmpty) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _serviceItems.map((srv) {
                            final srvId = srv['id']?.toString();
                            final srvName = srv['name']?.toString().trim() ?? '';
                            final dur = (srv['duration_minutes'] as num?)?.toInt();
                            final isSel = _selectedServiceId == srvId || (_selectedServiceId == null && _serviceCtrl.text == srvName);
                            final chipLabel = (dur != null && dur > 0) ? '$srvName (${dur}m)' : srvName;
                            return ChoiceChip(
                              label: Text(chipLabel, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                              selected: isSel,
                              selectedColor: const Color(0xFF42A5F5),
                              backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                              side: BorderSide(color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark)),
                              onSelected: (val) {
                                if (val) {
                                  setState(() {
                                    _selectedServiceId = srvId;
                                    _serviceCtrl.text = srvName;
                                  });
                                }
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextFormField(
                        controller: _serviceCtrl,
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 13),
                        onChanged: (v) {
                          final trimmed = v.trim().toLowerCase();
                          final match = _serviceItems.where((s) => (s['name']?.toString().trim().toLowerCase() ?? '') == trimmed);
                          setState(() {
                            _selectedServiceId = match.isNotEmpty ? match.first['id']?.toString() : null;
                          });
                        },
                        decoration: InputDecoration(
                          hintText: 'queue.custom_service_hint'.tr(),
                          hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                          filled: true,
                          fillColor: NgamSurfaceTokens.subCardBg(isDark),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Target station (niche-adaptive)
                      Text(
                        _stationSectionTitleKey.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _stationOptions.map((st) {
                          final isSel = _chairCtrl.text == st;
                          return ChoiceChip(
                            label: Text(st, style: TextStyle(color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark), fontSize: 12)),
                            selected: isSel,
                            selectedColor: const Color(0xFF10B981),
                            backgroundColor: NgamSurfaceTokens.subCardBg(isDark),
                            side: BorderSide(color: isSel ? const Color(0xFF10B981) : NgamSurfaceTokens.border(isDark)),
                            onSelected: (val) {
                              if (val) setState(() => _chairCtrl.text = st);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),

                      // Notes
                      _buildField(
                        controller: _notesCtrl,
                        label: 'queue.optional_notes'.tr(),
                        hint: 'queue.notes_placeholder'.tr(),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Submit button
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.cardBg(isDark),
                border: Border(top: BorderSide(color: NgamSurfaceTokens.divider(isDark))),
              ),
              child: SafeArea(
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submit,
                    icon: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : const HugeIcon(icon: HugeIcons.strokeRoundedTicket01, size: 20),
                    label: Text(
                      _submitting ? 'queue.processing'.tr() : 'queue.issue_ticket_btn'.tr(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF42A5F5),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    String? hint,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
          validator: validator,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 13),
            filled: true,
            fillColor: NgamSurfaceTokens.subCardBg(isDark),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
      ],
    );
  }
}
