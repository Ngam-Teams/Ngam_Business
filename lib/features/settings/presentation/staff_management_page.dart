import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:go_router/go_router.dart';
import '../../../core/services/audit_service.dart';
import '../../../core/services/ngam_teams_service.dart';
import '../../../core/services/r2_storage_service.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_toast.dart';
import '../data/business_service.dart';
import '../../../widgets/glass_nav_button.dart';
import '../../../widgets/glass_bottom_sheet.dart';
import '../../../widgets/ngam_network_image.dart';
import '../../../widgets/ngam_switch.dart';

class StaffManagementPage extends StatefulWidget {
  const StaffManagementPage({super.key});

  @override
  State<StaffManagementPage> createState() => _StaffManagementPageState();
}

class _StaffManagementPageState extends State<StaffManagementPage> with SingleTickerProviderStateMixin {
  final _client = Supabase.instance.client;
  final _businessService = BusinessService();

  late final TabController _tabController;

  bool _isLoading = true;
  String? _businessId;
  String _businessName = '';
  List<Map<String, dynamic>> _staffList = [];
  List<Map<String, dynamic>> _businessServices = [];
  List<Map<String, dynamic>> _leaveList = [];
  List<Map<String, dynamic>> _attendanceList = [];
  List<Map<String, dynamic>> _announcementList = [];
  bool _isLoadingLeave = false;
  bool _isLoadingAttendance = false;
  bool _isLoadingAnnouncements = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadAllData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAllData() async {
    await _loadStaff();
    if (_businessId != null) {
      await Future.wait([
        _loadBusinessServices(),
        _loadLeaves(),
        _loadAttendance(),
        _loadAnnouncements(),
      ]);
    }
  }

  Future<void> _loadBusinessServices() async {
    if (_businessId == null) return;
    try {
      final res = await _client
          .from('business_products')
          .select('id, name, duration_minutes, price')
          .eq('shop_id', _businessId!)
          .eq('item_type', 'service')
          .eq('is_active', true)
          .order('name', ascending: true);
      if (mounted) {
        setState(() {
          _businessServices = (res as List)
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList();
        });
      }
    } catch (e) {
      debugPrint('Error loading business services: $e');
    }
  }

  Future<void> _loadStaff() async {
    setState(() => _isLoading = true);

    try {
      final profile = await _businessService.getBusinessProfile();
      if (profile != null) {
        _businessId = profile['id'];
        _businessName = (profile['business_name'] ?? '').toString().trim();

        final res = await _client
            .from('team_members')
            .select()
            .eq('business_id', _businessId!)
            .order('created_at', ascending: false);

        if (mounted) {
          setState(() {
            _staffList = (res as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('Error loading staff: $e');
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadLeaves() async {
    if (_businessId == null) return;
    setState(() => _isLoadingLeave = true);
    try {
      final res = await _client
          .from('staff_leaves')
          .select()
          .eq('business_id', _businessId!)
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() {
          _leaveList = (res as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
          _isLoadingLeave = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading leaves: $e');
      if (mounted) setState(() => _isLoadingLeave = false);
    }
  }

  Future<void> _loadAttendance() async {
    if (_businessId == null) return;
    setState(() => _isLoadingAttendance = true);
    try {
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final res = await _client
          .from('staff_attendance')
          .select()
          .eq('business_id', _businessId!)
          .eq('date', todayStr)
          .order('check_in_time', ascending: false);
      if (mounted) {
        setState(() {
          _attendanceList = (res as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
          _isLoadingAttendance = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading attendance: $e');
      if (mounted) setState(() => _isLoadingAttendance = false);
    }
  }

  Future<void> _loadAnnouncements() async {
    if (_businessId == null) return;
    setState(() => _isLoadingAnnouncements = true);
    try {
      final res = await _client
          .from('business_announcements')
          .select()
          .eq('business_id', _businessId!)
          .order('is_pinned', ascending: false)
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() {
          _announcementList = (res as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
          _isLoadingAnnouncements = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading announcements: $e');
      if (mounted) setState(() => _isLoadingAnnouncements = false);
    }
  }

  String? _normalizeMyPhone(String? raw) {
    if (raw == null) return null;
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8) return null;
    if (digits.startsWith('0060')) {
      digits = digits.substring(2);
    } else if (digits.startsWith('0')) {
      digits = '6$digits';
    }
    return digits;
  }

  bool _hasDuplicateStaffPhone(String? rawPhone, {String? excludeStaffId}) {
    final norm = _normalizeMyPhone(rawPhone);
    if (norm == null) return false;
    for (final s in _staffList) {
      final sid = s['id']?.toString();
      if (excludeStaffId != null && sid == excludeStaffId) continue;
      final status = (s['status'] ?? '').toString().toLowerCase();
      if (status == 'terminated') continue;
      if (_normalizeMyPhone(s['phone']?.toString()) == norm) {
        return true;
      }
    }
    return false;
  }

  Future<void> _addStaff(Map<String, dynamic> staffData) async {
    if (_businessId == null) {
      showGlassToast(context, 'common.error'.tr(), isError: true);
      return;
    }

    try {
      final email = (staffData['email'] as String).trim();
      final phone = (staffData['phone'] ?? '').toString().trim();

      if (_hasDuplicateStaffPhone(phone)) {
        if (mounted) {
          showGlassToast(context, 'staff.phone_already_exists'.tr(), isError: true);
        }
        return;
      }

      // Guard duplicate email in team_members
      final existingMember = await _client
          .from('team_members')
          .select('id')
          .eq('business_id', _businessId!)
          .ilike('email', email)
          .maybeSingle();

      if (existingMember != null) {
        if (mounted) {
          showGlassToast(context, 'staff.email_already_exists'.tr(), isError: true);
        }
        return;
      }

      // Check if user already exists in auth.users by user_email to auto-link user_id
      String? matchedUserId;
      try {
        try {
          final rpcId = await _client.rpc(
            'lookup_user_id_by_email',
            params: {'p_email': email},
          );
          if (rpcId != null && rpcId.toString().trim().isNotEmpty) {
            matchedUserId = rpcId.toString().trim();
          }
        } catch (_) {
          final userCheck = await _client
              .from('users')
              .select('id')
              .ilike('user_email', email)
              .maybeSingle();
          if (userCheck != null) {
            matchedUserId = userCheck['id'] as String?;
          }
        }
      } catch (_) {}

      // Calculate max + 1 STF-XXX
      int maxNum = 0;
      final stfRegex = RegExp(r'STF-(\d+)', caseSensitive: false);
      for (final s in _staffList) {
        final code = s['staff_code']?.toString() ?? '';
        final match = stfRegex.firstMatch(code);
        if (match != null) {
          final n = int.tryParse(match.group(1) ?? '') ?? 0;
          if (n > maxNum) maxNum = n;
        }
      }
      final nextNum = maxNum > 0 ? maxNum + 1 : _staffList.length + 1;
      final autoCode = 'STF-${nextNum.toString().padLeft(3, '0')}';

      final avatarUrl = (staffData['avatar_url'] ?? '').toString().trim();
      final gender = (staffData['gender'] ?? '').toString().trim();
      final bio = (staffData['bio'] ?? '').toString().trim();
      final specialties = (staffData['specialties'] is List)
          ? (staffData['specialties'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : <String>[];
      final assignedServiceIds = (staffData['assigned_service_ids'] is List)
          ? (staffData['assigned_service_ids'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : <String>[];

      final payload = {
        'business_id': _businessId,
        'user_id': matchedUserId,
        'staff_code': staffData['staff_code']?.toString().isNotEmpty == true
            ? staffData['staff_code']
            : autoCode,
        'name': staffData['name'],
        'email': email,
        'phone': staffData['phone'] ?? '',
        'department': staffData['department'] ?? 'General',
        'designation': staffData['designation'] ?? 'Staff',
        'role': staffData['role'] ?? 'staff',
        'status': matchedUserId != null ? 'active' : 'pending_invite',
        'is_bookable': staffData['is_bookable'] == true,
        if (avatarUrl.isNotEmpty) 'avatar_url': avatarUrl,
        if (gender.isNotEmpty) 'gender': gender,
        if (bio.isNotEmpty) 'bio': bio,
        'specialties': specialties,
        'assigned_service_ids': assignedServiceIds,
      };

      await _client.from('team_members').insert(payload);

      final addedName = (staffData['name'] ?? email).toString();
      AuditService.log(
        action: 'STAFF_ADDED',
        severity: 'warning',
        targetType: 'staff',
        description: 'Staf baharu ditambah: "$addedName" (${staffData['role'] ?? 'staff'}).',
        metadata: {
          'target_label': addedName,
          'details': {
            'name': addedName,
            'email': email,
            'role': staffData['role'] ?? 'staff',
            'department': staffData['department'] ?? 'General',
            'designation': staffData['designation'] ?? 'Staff',
            'is_bookable': staffData['is_bookable'] == true,
          },
        },
      );

      if (mounted) {
        showGlassToast(
          context,
          'staff.staff_saved'.tr(),
        );
        _loadStaff();
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        final isDupPhone = e.code == '23505' &&
            (e.message.contains('idx_team_members_unique_business_phone') ||
                e.message.contains('phone'));
        showGlassToast(
          context,
          isDupPhone
              ? 'staff.phone_already_exists'.tr()
              : 'staff.add_failed'.tr(args: [e.message]),
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'staff.add_failed'.tr(args: ['$e']), isError: true);
      }
    }
  }

  Future<void> _updateStaff(String staffId, Map<String, dynamic> updates) async {
    try {
      if (updates.containsKey('phone') &&
          _hasDuplicateStaffPhone(
            updates['phone']?.toString(),
            excludeStaffId: staffId,
          )) {
        if (mounted) {
          showGlassToast(context, 'staff.phone_already_exists'.tr(), isError: true);
        }
        return;
      }

      Map<String, dynamic>? before;
      try {
        final row = await _client.from('team_members').select().eq('id', staffId).maybeSingle();
        if (row != null) before = Map<String, dynamic>.from(row);
      } catch (_) {}

      await _client.from('team_members').update(updates).eq('id', staffId);

      final changes = AuditService.computeDiff(before, updates);
      if (changes.isNotEmpty) {
        final staffName = (updates['name'] ?? before?['name'] ?? 'Staff').toString();
        final isSensitive = changes.any(
          (c) => c['field'] == 'role' || c['field'] == 'status' || c['field'] == 'salary',
        );
        AuditService.log(
          action: 'STAFF_UPDATED',
          severity: isSensitive ? 'warning' : 'info',
          targetType: 'staff',
          targetId: staffId,
          description: 'Maklumat staf "$staffName" dikemas kini: ${AuditService.summarizeChanges(changes)}.',
          metadata: {
            'target_label': staffName,
            'changes': changes,
          },
        );
      }

      if (mounted) {
        showGlassToast(context, 'staff.staff_saved'.tr());
        _loadStaff();
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        final isDupPhone = e.code == '23505' &&
            (e.message.contains('idx_team_members_unique_business_phone') ||
                e.message.contains('phone'));
        showGlassToast(
          context,
          isDupPhone
              ? 'staff.phone_already_exists'.tr()
              : 'staff.update_failed'.tr(args: [e.message]),
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'staff.update_failed'.tr(args: ['$e']), isError: true);
      }
    }
  }

  Future<void> _deleteStaff(String staffId, String staffName, [String? staffUserId, String? staffRole]) async {
    final currentUserId = _client.auth.currentUser?.id;
    if (staffUserId != null && staffUserId == currentUserId) {
      showGlassToast(context, 'staff.cannot_remove_self'.tr(), isError: true);
      return;
    }
    if (staffRole == 'owner' || staffRole == 'tenant_admin') {
      final biz = await _businessService.getBusinessProfile();
      if (!mounted) return;
      if (biz != null && biz['owner_user_id'] == staffUserId) {
        showGlassToast(context, 'staff.cannot_remove_owner'.tr(), isError: true);
        return;
      }
    }
    if (!mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('staff.remove_staff'.tr(), style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark))),
          content: Text(
            'staff.remove_confirm'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('common.cancel'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              child: Text('common.delete'.tr(), style: const TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await _client.from('team_members').delete().eq('id', staffId);

      AuditService.log(
        action: 'STAFF_REMOVED',
        severity: 'critical',
        targetType: 'staff',
        targetId: staffId,
        description: 'Staf "$staffName" telah dikeluarkan daripada perniagaan.',
        metadata: {
          'target_label': staffName,
          'details': {
            'name': staffName,
            if (staffRole != null && staffRole.isNotEmpty) 'role': staffRole,
          },
        },
      );

      if (mounted) {
        showGlassToast(context, 'staff.staff_removed'.tr());
        _loadStaff();
      }
    } catch (e) {
      if (mounted) showGlassToast(context, 'staff.remove_failed'.tr(args: ['$e']), isError: true);
    }
  }

  Future<void> _updateLeaveStatus(String leaveId, String status) async {
    try {
      final normalizedStatus = status.toLowerCase() == 'approved'
          ? 'Approved'
          : (status.toLowerCase() == 'rejected' ? 'Rejected' : 'Pending');

      Map<String, dynamic>? before;
      try {
        final row = await _client.from('staff_leaves').select().eq('id', leaveId).maybeSingle();
        if (row != null) before = Map<String, dynamic>.from(row);
      } catch (_) {}

      await _client
          .from('staff_leaves')
          .update({
            'status': normalizedStatus,
            'approved_by': _client.auth.currentUser?.id,
          })
          .eq('id', leaveId);

      final oldStatus = (before?['status'] ?? 'Pending').toString();
      if (oldStatus.toLowerCase() != normalizedStatus.toLowerCase()) {
        final staffName = (before?['staff_name'] ?? 'Staff').toString();
        final changes = [
          AuditService.singleChange(
            field: 'leave_status',
            from: oldStatus,
            to: normalizedStatus,
          ),
        ];
        AuditService.log(
          action: 'STAFF_LEAVE_UPDATED',
          severity: 'info',
          targetType: 'staff',
          targetId: leaveId,
          description: 'Permohonan cuti "$staffName": ${AuditService.summarizeChanges(changes)}.',
          metadata: {
            'target_label': staffName,
            'changes': changes,
            if (before?['leave_type'] != null)
              'details': {
                'leave_type': before!['leave_type'],
              },
          },
        );
      }

      if (mounted) {
        showGlassToast(context, 'staff.leave_status_updated'.tr());
        _loadLeaves();
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'staff.leave_status_failed'.tr(), isError: true);
      }
    }
  }

  Future<void> _addAnnouncement(String title, String content, String priority, bool isPinned) async {
    if (_businessId == null) return;
    try {
      String dbPriority = priority;
      if (!const ['Important', 'Info', 'Reminder', 'Notice'].contains(dbPriority)) {
        if (priority == 'high') {
          dbPriority = 'Important';
        } else if (priority == 'low') {
          dbPriority = 'Notice';
        } else {
          dbPriority = 'Info';
        }
      }

      await _client.from('business_announcements').insert({
        'business_id': _businessId!,
        'author_id': _client.auth.currentUser?.id,
        'author_name': 'staff.author_management'.tr(),
        'title': title,
        'body': content,
        'priority': dbPriority,
        'is_pinned': isPinned,
        'created_at': DateTime.now().toIso8601String(),
      });

      // Send notification to linked staff with valid type: 'sistem'
      final linkedStaff = _staffList.where((s) => s['user_id'] != null).toList();
      for (final staff in linkedStaff) {
        final uid = staff['user_id'] as String?;
        if (uid != null) {
          try {
            await _client.from('notifications').insert({
              'user_id': uid,
              'business_id': _businessId,
              'title': title,
              'message': content,
              'type': 'sistem',
              'created_at': DateTime.now().toIso8601String(),
            });
          } catch (_) {}
        }
      }

      if (mounted) {
        showGlassToast(context, 'staff.announcement_posted'.tr());
        _loadAnnouncements();
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'staff.announcement_post_failed'.tr(args: ['$e']), isError: true);
      }
    }
  }

  Future<void> _deleteAnnouncement(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('common.confirm'.tr(), style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark))),
          content: Text(
            'staff.announcement_delete_confirm'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('common.cancel'.tr(), style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark))),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              child: Text('common.delete'.tr(), style: const TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await _client.from('business_announcements').delete().eq('id', id);
      if (mounted) {
        showGlassToast(context, 'staff.announcement_deleted'.tr());
        _loadAnnouncements();
      }
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'staff.announcement_delete_failed'.tr(args: ['$e']), isError: true);
      }
    }
  }

  String _getStaffName(String? userId) {
    final fallback = 'staff.role_staff'.tr();
    if (userId == null) return fallback;
    final match = _staffList.firstWhere(
      (s) => s['user_id'] == userId,
      orElse: () => {'name': fallback},
    );
    return (match['name'] ?? fallback).toString();
  }

  void _showAddAnnouncementModal() {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AddAnnouncementSheet(
        onAdd: (title, content, priority, isPinned) {
          _addAnnouncement(title, content, priority, isPinned);
        },
      ),
    );
  }

  void _showInviteModal() {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => _InviteStaffSheet(
        availableServices: _businessServices,
      ),
    ).then((value) {
      if (value != null && value is Map<String, dynamic>) {
        _addStaff(value);
      }
    });
  }

  void _showEditStaffModal(Map<String, dynamic> staff) {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => _EditStaffSheet(
        staff: staff,
        availableServices: _businessServices,
      ),
    ).then((updates) {
      if (updates != null && updates is Map<String, dynamic>) {
        _updateStaff(staff['id'], updates);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLandscape = MediaQuery.of(context).size.width > MediaQuery.of(context).size.height ||
        MediaQuery.of(context).size.width > 700;

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'staff.title'.tr(),
      subtitle: _businessName.isNotEmpty ? _businessName : 'staff.subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedSmartPhone01,
          tooltip: 'staff.tooltip_teams_hub'.tr(),
          onTap: () => NgamTeamsService.showTeamsHubModal(
            context,
            businessName: _businessName.isNotEmpty ? _businessName : 'staff.default_business'.tr(),
          ),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedTask01,
          tooltip: 'staff.tooltip_audit_logs'.tr(),
          onTap: () => context.push('/audit-logs'),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedCoins01,
          tooltip: 'staff.tooltip_payroll'.tr(),
          onTap: () => context.push('/payroll'),
        ),
      ],
      bottomTabBar: TabBar(
        controller: _tabController,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelPadding: const EdgeInsets.symmetric(horizontal: 14),
        tabs: [
          Tab(text: 'staff.tab_crew'.tr()),
          Tab(text: 'staff.tab_leave'.tr()),
          Tab(text: 'staff.tab_attendance'.tr()),
          Tab(text: 'staff.tab_announcements'.tr()),
        ],
      ),
      floatingActionButton: _tabController.index == 0
          ? FloatingActionButton.extended(
              onPressed: _showInviteModal,
              backgroundColor: const Color(0xFF42A5F5),
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedUserAdd01, color: Colors.white, size: 20),
              label: Text(
                'staff.add_staff'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
              ),
            )
          : (_tabController.index == 3
              ? FloatingActionButton.extended(
                  onPressed: _showAddAnnouncementModal,
                  backgroundColor: const Color(0xFF42A5F5),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedNotification03, color: Colors.white, size: 20),
                  label: Text(
                    'staff.add_announcement'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                )
              : null),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)))
          : TabBarView(
              controller: _tabController,
              children: [
                _buildCrewTab(isLandscape),
                _buildLeaveTab(isLandscape),
                _buildAttendanceTab(isLandscape),
                _buildAnnouncementsTab(isLandscape),
              ],
            ),
    );
  }

  Widget _buildCrewTab(bool isLandscape) {
    return RefreshIndicator(
      color: const Color(0xFF42A5F5),
      onRefresh: _loadStaff,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 110, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildNgamTeamsBanner(),
                  _buildLinkingGuideBanner(),
                ],
              ),
            ),
          ),
          if (_staffList.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _buildEmptyState(),
            )
          else if (isLandscape)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 268,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _buildStaffCard(_staffList[index]),
                  childCount: _staffList.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _buildStaffCard(_staffList[index]),
                  childCount: _staffList.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLeaveTab(bool isLandscape) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isLoadingLeave) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)));
    }
    return RefreshIndicator(
      color: const Color(0xFF42A5F5),
      onRefresh: _loadLeaves,
      child: _leaveList.isEmpty
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedUmbrella,
                            color: NgamSurfaceTokens.textMuted(isDark),
                            size: 48,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'staff.no_leave_requests'.tr(),
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 110, 16, 120),
              itemCount: _leaveList.length,
              itemBuilder: (context, index) {
                final leave = _leaveList[index];
                final status = (leave['status'] as String? ?? 'pending').toLowerCase();
                final staffName = _getStaffName(leave['user_id']);
                final leaveType = leave['leave_type'] ?? 'staff.leave_annual'.tr();
                final reason = leave['reason'] ?? '-';
                final dates = '${leave['start_date'] ?? ''} - ${leave['end_date'] ?? ''}';

                Color statusColor = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
                String statusLabel = 'staff.leave_pending'.tr();
                if (status == 'approved') {
                  statusColor = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
                  statusLabel = 'staff.leave_approved'.tr();
                } else if (status == 'rejected') {
                  statusColor = const Color(0xFFFF5252);
                  statusLabel = 'staff.leave_rejected'.tr();
                }

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.cardBg(isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.045),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              staffName,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(color: statusColor, fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${'staff.leave_type'.tr()}: $leaveType  •  $dates',
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${'staff.leave_reason'.tr()}: $reason',
                        style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                      ),
                      if (status == 'pending') ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF44CF6C),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                ),
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedTick01, size: 16),
                                label: Text('staff.leave_approve'.tr(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                onPressed: () => _updateLeaveStatus(leave['id'], 'approved'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFFF5252),
                                  side: const BorderSide(color: Color(0xFFFF5252)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                ),
                                icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 16),
                                label: Text('staff.leave_reject'.tr(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                onPressed: () => _updateLeaveStatus(leave['id'], 'rejected'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildAttendanceTab(bool isLandscape) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final presentGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    if (_isLoadingAttendance) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)));
    }
    return RefreshIndicator(
      color: const Color(0xFF42A5F5),
      onRefresh: _loadAttendance,
      child: _attendanceList.isEmpty
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedClock01,
                            color: NgamSurfaceTokens.textMuted(isDark),
                            size: 48,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'staff.no_attendance_records'.tr(),
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 110, 16, 120),
              itemCount: _attendanceList.length,
              itemBuilder: (context, index) {
                final record = _attendanceList[index];
                final staffName = _getStaffName(record['user_id']);
                final checkInRaw = record['check_in_time'] as String?;
                final checkOutRaw = record['check_out_time'] as String?;

                String checkInFormatted = '-';
                if (checkInRaw != null) {
                  try {
                    checkInFormatted = DateFormat('hh:mm a').format(DateTime.parse(checkInRaw).toLocal());
                  } catch (_) {
                    checkInFormatted = checkInRaw;
                  }
                }

                String checkOutFormatted = 'staff.attendance_not_out'.tr();
                if (checkOutRaw != null) {
                  try {
                    checkOutFormatted = DateFormat('hh:mm a').format(DateTime.parse(checkOutRaw).toLocal());
                  } catch (_) {
                    checkOutFormatted = checkOutRaw;
                  }
                }

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.cardBg(isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.045),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                        child: const HugeIcon(icon: HugeIcons.strokeRoundedUser, color: Color(0xFF42A5F5), size: 18),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              staffName,
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${'staff.attendance_in'.tr()}: $checkInFormatted  •  ${'staff.attendance_out'.tr()}: $checkOutFormatted',
                              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: presentGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          (record['status'] as String? ?? 'staff.attendance_present'.tr()).toUpperCase(),
                          style: TextStyle(color: presentGreen, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildAnnouncementsTab(bool isLandscape) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isLoadingAnnouncements) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)));
    }
    return RefreshIndicator(
      color: const Color(0xFF42A5F5),
      onRefresh: _loadAnnouncements,
      child: _announcementList.isEmpty
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedMegaphone01,
                            color: NgamSurfaceTokens.textMuted(isDark),
                            size: 48,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'staff.no_announcements'.tr(),
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 110, 16, 120),
              itemCount: _announcementList.length,
              itemBuilder: (context, index) {
                final ann = _announcementList[index];
                final isPinned = ann['is_pinned'] == true;
                final priority = ann['priority'] as String? ?? 'Info';
                final createdRaw = ann['created_at'] as String?;
                String dateStr = '';
                if (createdRaw != null) {
                  try {
                    dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(createdRaw).toLocal());
                  } catch (_) {
                    dateStr = createdRaw;
                  }
                }

                Color pColor = const Color(0xFF42A5F5);
                if (priority == 'Important' || priority == 'high') pColor = const Color(0xFFFF5252);
                if (priority == 'Reminder') pColor = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
                if (priority == 'Notice' || priority == 'low') pColor = NgamSurfaceTokens.textMuted(isDark);

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.cardBg(isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isPinned
                          ? const Color(0xFF42A5F5).withValues(alpha: 0.45)
                          : NgamSurfaceTokens.border(isDark),
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.045),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (isPinned) ...[
                            const HugeIcon(icon: HugeIcons.strokeRoundedPin, color: Color(0xFF42A5F5), size: 16),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              ann['title'] ?? '',
                              style: TextStyle(
                                color: NgamSurfaceTokens.textPrimary(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: pColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              priority.toUpperCase(),
                              style: TextStyle(color: pColor, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: HugeIcon(
                              icon: HugeIcons.strokeRoundedDelete02,
                              color: NgamSurfaceTokens.iconMuted(isDark),
                              size: 18,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _deleteAnnouncement(ann['id']),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ann['body'] ?? ann['content'] ?? '',
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, height: 1.4),
                      ),
                      if (dateStr.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          dateStr,
                          style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildNgamTeamsBanner() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final violetAccent = NgamSurfaceTokens.readableAccent(const Color(0xFFA78BFA), isDark);
    final waGreen = isDark ? const Color(0xFF25D366) : const Color(0xFF15803D);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF6C5CE7).withValues(alpha: isDark ? 0.22 : 0.12),
            isDark ? const Color(0xFF3B82F6).withValues(alpha: 0.12) : NgamSurfaceTokens.cardBg(isDark),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF6C5CE7).withValues(alpha: isDark ? 0.35 : 0.28)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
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
                  color: const Color(0xFF6C5CE7).withValues(alpha: isDark ? 0.25 : 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedUserGroup,
                  color: violetAccent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'staff.teams_app_banner'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'staff.teams_app_desc'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textSecondary(isDark),
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                    elevation: 0,
                  ),
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedSmartPhone01,
                    color: Colors.white,
                    size: 15,
                  ),
                  label: Text(
                    'staff.open_app_btn'.tr(),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () => NgamTeamsService.launchTeamsApp(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: NgamSurfaceTokens.textPrimary(isDark),
                    side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  ),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedDownload04,
                    color: NgamSurfaceTokens.iconMuted(isDark),
                    size: 15,
                  ),
                  label: Text(
                    'staff.download_app_btn'.tr(),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () => NgamTeamsService.openDownloadReleases(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: waGreen,
                    side: BorderSide(color: waGreen.withValues(alpha: 0.45)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  ),
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedShare01,
                    color: waGreen,
                    size: 15,
                  ),
                  label: Text(
                    'staff.invite_btn'.tr(),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () => NgamTeamsService.copyStaffInvite(
                    context,
                    businessName: _businessName.isNotEmpty ? _businessName : 'staff.default_business'.tr(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLinkingGuideBanner() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.15 : 0.10),
            isDark ? const Color(0xFF2DD4BF).withValues(alpha: 0.08) : NgamSurfaceTokens.cardBg(isDark),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.3)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedShield01,
              color: Color(0xFF42A5F5),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'staff.linking_guide_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'staff.linking_guide_desc'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textSecondary(isDark),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const HugeIcon(
                icon: HugeIcons.strokeRoundedUserGroup,
                color: Color(0xFF42A5F5),
                size: 48,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'staff.empty_title'.tr(),
              style: TextStyle(
                color: NgamSurfaceTokens.textPrimary(isDark),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'staff.empty_desc'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _showInviteModal,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF42A5F5),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, color: Colors.white, size: 18),
              label: Text('staff.add_staff'.tr(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaffCard(Map<String, dynamic> staff) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final linkedGreen = NgamSurfaceTokens.readableAccent(const Color(0xFF44CF6C), isDark);
    final pendingAmber = NgamSurfaceTokens.readableAccent(const Color(0xFFF9C80E), isDark);
    final tealAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF2DD4BF), isDark);
    final violetAccent = NgamSurfaceTokens.readableAccent(const Color(0xFFA78BFA), isDark);

    final bool isLinked = staff['user_id'] != null;
    final bool isBookable = staff['is_bookable'] == true;
    final String avatarUrl = (staff['avatar_url'] ?? '').toString().trim();
    final String gender = (staff['gender'] ?? '').toString().toLowerCase().trim();
    final List<String> specialties = (staff['specialties'] is List)
        ? (staff['specialties'] as List).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const [];
    final List<String> assignedServiceIds = (staff['assigned_service_ids'] is List)
        ? (staff['assigned_service_ids'] as List).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const [];
    final String staffCode = staff['staff_code'] ?? 'STF';
    final String rawRole = (staff['role'] as String? ?? 'staff').toLowerCase();
    String displayRole = 'staff.role_staff'.tr();
    if (rawRole == 'cashier') {
      displayRole = 'staff.role_cashier'.tr();
    } else if (rawRole == 'manager') {
      displayRole = 'staff.role_manager'.tr();
    } else if (rawRole == 'owner') {
      displayRole = 'staff.role_owner'.tr();
    } else if (rawRole == 'tenant_admin') {
      displayRole = 'staff.role_admin'.tr();
    }
    final String designation = (staff['designation'] ?? 'staff.role_staff'.tr()).toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isLinked
              ? const Color(0xFF42A5F5).withValues(alpha: 0.35)
              : NgamSurfaceTokens.border(isDark),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _showEditStaffModal(staff),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Avatar (NgamNetworkImage when uploaded)
                  Container(
                    width: 46,
                    height: 46,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (isLinked ? linkedGreen : const Color(0xFF42A5F5)).withValues(alpha: 0.15),
                      border: Border.all(
                        color: (isBookable ? const Color(0xFF10B981) : NgamSurfaceTokens.border(isDark))
                            .withValues(alpha: 0.6),
                        width: isBookable ? 1.5 : 1,
                      ),
                    ),
                    child: avatarUrl.isNotEmpty
                        ? NgamNetworkImage(
                            imageUrl: avatarUrl,
                            cacheWidth: 160,
                            fit: BoxFit.cover,
                            errorBuilder: (_) => Center(
                              child: HugeIcon(
                                icon: HugeIcons.strokeRoundedUser,
                                color: isLinked ? linkedGreen : const Color(0xFF42A5F5),
                                size: 20,
                              ),
                            ),
                          )
                        : Center(
                            child: HugeIcon(
                              icon: HugeIcons.strokeRoundedUser,
                              color: isLinked ? linkedGreen : const Color(0xFF42A5F5),
                              size: 20,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                staff['name'] ?? 'staff.default_staff_name'.tr(),
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textPrimary(isDark),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: NgamSurfaceTokens.subCardBg(isDark),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                staffCode,
                                style: TextStyle(
                                  color: NgamSurfaceTokens.textSecondary(isDark),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${staff['email'] ?? '-'} • $designation',
                          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 10),

                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                displayRole,
                                style: const TextStyle(
                                  color: Color(0xFF42A5F5),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),

                            if (isBookable)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'staff.bookable_badge'.tr(),
                                  style: TextStyle(
                                    color: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),

                            if (gender == 'male' || gender == 'female' || gender == 'other')
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: violetAccent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'staff.gender_$gender'.tr(),
                                  style: TextStyle(
                                    color: violetAccent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),

                            if (assignedServiceIds.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: tealAccent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'staff.services_count_badge'.tr(args: ['${assignedServiceIds.length}']),
                                  style: TextStyle(
                                    color: tealAccent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),

                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: (isLinked ? linkedGreen : pendingAmber).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isLinked ? linkedGreen : pendingAmber,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    isLinked ? 'staff.teams_linked'.tr() : 'staff.awaiting_first_login'.tr(),
                                    style: TextStyle(
                                      color: isLinked ? linkedGreen : pendingAmber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        if (specialties.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            specialties.take(3).join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: NgamSurfaceTokens.textMuted(isDark),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          Container(
            height: 1,
            color: NgamSurfaceTokens.divider(isDark),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                _buildStaffActionBtn(
                  icon: HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: pendingAmber, size: 15),
                  label: 'staff.action_qr'.tr(),
                  color: pendingAmber,
                  tooltip: 'staff.tooltip_qr'.tr(),
                  onTap: () => _showStaffQrModal(staff),
                ),
                const SizedBox(width: 6),
                _buildStaffActionBtn(
                  icon: HugeIcon(icon: HugeIcons.strokeRoundedShare01, color: tealAccent, size: 15),
                  label: 'staff.invite_btn'.tr(),
                  color: tealAccent,
                  tooltip: 'staff.tooltip_invite'.tr(),
                  onTap: () => _copyStaffInvite(staff),
                ),
                const SizedBox(width: 6),
                _buildStaffActionBtn(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedEdit02, color: Color(0xFF42A5F5), size: 15),
                  label: 'common.edit'.tr(),
                  color: const Color(0xFF42A5F5),
                  tooltip: 'staff.edit_staff'.tr(),
                  onTap: () => _showEditStaffModal(staff),
                ),
                const SizedBox(width: 6),
                _buildStaffActionBtn(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02, color: Color(0xFFFF5252), size: 16),
                  label: 'common.delete'.tr(),
                  color: const Color(0xFFFF5252),
                  tooltip: 'staff.remove_staff'.tr(),
                  onTap: () => _deleteStaff(
                    staff['id'],
                    staff['name'] ?? 'staff.role_staff'.tr(),
                    staff['user_id'],
                    staff['role'],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffActionBtn({
    required Widget icon,
    required String label,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.22)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showStaffQrModal(Map<String, dynamic> staff) {
    final name = (staff['name'] ?? 'staff.role_staff'.tr()).toString();
    final code = (staff['staff_code'] ?? 'STF-001').toString().toUpperCase();
    final role = (staff['role'] ?? 'staff').toString().toUpperCase();
    final qrData = 'NGAM_STAFF:$code';

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: NgamSurfaceTokens.dialogBg(isDark).withValues(alpha: isDark ? 0.92 : 0.96),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF42A5F5).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedQrCode,
                                  color: Color(0xFF42A5F5),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: NgamSurfaceTokens.textPrimary(isDark),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      'staff.qr_quick_link_sub'.tr(args: [role]),
                                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: HugeIcon(
                            icon: HugeIcons.strokeRoundedCancel01,
                            color: NgamSurfaceTokens.iconMuted(isDark),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: isDark ? null : Border.all(color: NgamSurfaceTokens.border(isDark)),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.2 : 0.12),
                            blurRadius: 20,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: QrImageView(
                        data: qrData,
                        version: QrVersions.auto,
                        size: 200,
                        gapless: true,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'staff.qr_code_header'.tr(),
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 11,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: code));
                        showGlassToast(ctx, 'staff.code_copied_toast'.tr(args: [code]));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.subCardBg(isDark),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              code,
                              style: const TextStyle(
                                color: Color(0xFF42A5F5),
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const HugeIcon(icon: HugeIcons.strokeRoundedCopy01, color: Color(0xFF42A5F5), size: 16),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'staff.qr_instructions'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _copyStaffInvite(staff);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedShare01, color: Colors.white, size: 16),
                        label: Text('staff.share_wa_invite_btn'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _copyStaffInvite(Map<String, dynamic> staff) {
    final name = (staff['name'] ?? 'staff.role_staff'.tr()).toString();
    final code = (staff['staff_code'] ?? 'STF-001').toString();
    final email = (staff['email'] ?? '').toString();
    final biz = _businessName.isNotEmpty ? _businessName : 'staff.default_business'.tr();

    final msg = 'staff.invite_share_template'.tr(args: [
      name,
      biz,
      NgamTeamsService.apkDownloadUrl,
      code,
      email,
    ]);

    Clipboard.setData(ClipboardData(text: msg));
    showGlassToast(
      context,
      'staff.invite_copied_toast'.tr(args: [code]),
      customIcon: HugeIcons.strokeRoundedShare08,
      customColor: const Color(0xFF2DD4BF),
    );
  }
}

const List<String> _kStaffDepartments = [
  'General',
  'Salon',
  'Spa',
  'Barber',
  'Grooming',
  'Detailing',
  'Clinic',
  'Sports',
  'Service',
  'F&B',
  'Kitchen',
  'Counter',
  'Sales',
];

String _staffDepartmentLabel(String dept) {
  switch (dept) {
    case 'General':
      return 'staff.dept_general'.tr();
    case 'Salon':
      return 'staff.dept_salon'.tr();
    case 'Spa':
      return 'staff.dept_spa'.tr();
    case 'Barber':
      return 'staff.dept_barber'.tr();
    case 'Grooming':
      return 'staff.dept_grooming'.tr();
    case 'Detailing':
      return 'staff.dept_detailing'.tr();
    case 'Clinic':
      return 'staff.dept_clinic'.tr();
    case 'Sports':
      return 'staff.dept_sports'.tr();
    case 'Service':
      return 'staff.dept_service'.tr();
    case 'F&B':
      return 'staff.dept_fnb'.tr();
    case 'Kitchen':
      return 'staff.dept_kitchen'.tr();
    case 'Counter':
      return 'staff.dept_counter'.tr();
    case 'Sales':
      return 'staff.dept_sales'.tr();
    default:
      return dept;
  }
}

class _InviteStaffSheet extends StatelessWidget {
  final List<Map<String, dynamic>> availableServices;
  const _InviteStaffSheet({required this.availableServices});

  @override
  Widget build(BuildContext context) {
    return _StaffSpecialistFormSheet(
      isEdit: false,
      availableServices: availableServices,
    );
  }
}

class _EditStaffSheet extends StatelessWidget {
  final Map<String, dynamic> staff;
  final List<Map<String, dynamic>> availableServices;
  const _EditStaffSheet({
    required this.staff,
    required this.availableServices,
  });

  @override
  Widget build(BuildContext context) {
    return _StaffSpecialistFormSheet(
      isEdit: true,
      staff: staff,
      availableServices: availableServices,
    );
  }
}

class _StaffSpecialistFormSheet extends StatefulWidget {
  final bool isEdit;
  final Map<String, dynamic>? staff;
  final List<Map<String, dynamic>> availableServices;

  const _StaffSpecialistFormSheet({
    required this.isEdit,
    this.staff,
    required this.availableServices,
  });

  @override
  State<_StaffSpecialistFormSheet> createState() => _StaffSpecialistFormSheetState();
}

class _StaffSpecialistFormSheetState extends State<_StaffSpecialistFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _designationController;
  late final TextEditingController _staffCodeController;
  late final TextEditingController _specialtiesController;
  late final TextEditingController _bioController;

  late String _selectedRole;
  late String _selectedDepartment;
  late bool _isBookable;
  String? _selectedGender;
  String _avatarUrl = '';
  bool _isUploadingAvatar = false;
  late Set<String> _assignedServiceIds;

  List<Map<String, String>> get _roles => [
        {'id': 'staff', 'label': 'staff.role_staff'.tr()},
        {'id': 'cashier', 'label': 'staff.role_cashier_short'.tr()},
        {'id': 'manager', 'label': 'staff.role_manager'.tr()},
        {'id': 'tenant_admin', 'label': 'staff.role_admin'.tr()},
      ];

  @override
  void initState() {
    super.initState();
    final s = widget.staff;
    _nameController = TextEditingController(text: s?['name']?.toString() ?? '');
    _emailController = TextEditingController(text: s?['email']?.toString() ?? '');
    _phoneController = TextEditingController(text: s?['phone']?.toString() ?? '');
    _designationController = TextEditingController(
      text: s?['designation']?.toString() ?? (widget.isEdit ? 'Staff' : ''),
    );
    _staffCodeController = TextEditingController(text: s?['staff_code']?.toString() ?? '');

    final rawSpecs = s?['specialties'];
    final specText = rawSpecs is List
        ? rawSpecs.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).join(', ')
        : '';
    _specialtiesController = TextEditingController(text: specText);
    _bioController = TextEditingController(text: s?['bio']?.toString() ?? '');

    _selectedRole = (s?['role']?.toString() ?? 'staff').toLowerCase();
    if (!['staff', 'cashier', 'manager', 'tenant_admin'].contains(_selectedRole)) {
      _selectedRole = 'staff';
    }
    final rawDept = s?['department']?.toString() ?? 'General';
    _selectedDepartment = _kStaffDepartments.contains(rawDept) ? rawDept : 'General';
    _isBookable = s?['is_bookable'] == true;
    final rawGender = (s?['gender'] ?? '').toString().toLowerCase().trim();
    _selectedGender = ['male', 'female', 'other'].contains(rawGender) ? rawGender : null;
    _avatarUrl = (s?['avatar_url'] ?? '').toString().trim();

    final rawAssigned = s?['assigned_service_ids'];
    _assignedServiceIds = {
      if (rawAssigned is List)
        ...rawAssigned.map((e) => e.toString().trim()).where((e) => e.isNotEmpty),
    };
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _designationController.dispose();
    _staffCodeController.dispose();
    _specialtiesController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_isUploadingAvatar) return;
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() => _isUploadingAvatar = true);
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      final url = await R2StorageService().uploadMedia(
        bytes: bytes,
        fileName: picked.name,
        folder: 'staff_avatars',
        mimeType: mime,
      );
      if (!mounted) return;
      setState(() {
        _avatarUrl = url;
        _isUploadingAvatar = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isUploadingAvatar = false);
      showGlassToast(context, 'staff.avatar_upload_failed'.tr(), isError: true);
    }
  }

  List<String> _parseSpecialties() {
    return _specialtiesController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final result = <String, dynamic>{
      'name': _nameController.text.trim(),
      if (!widget.isEdit) 'email': _emailController.text.trim(),
      'phone': _phoneController.text.trim(),
      'designation': _designationController.text.trim().isNotEmpty
          ? _designationController.text.trim()
          : 'Staff',
      'staff_code': _staffCodeController.text.trim(),
      'department': _selectedDepartment,
      'role': _selectedRole,
      'is_bookable': _isBookable,
      'avatar_url': _avatarUrl.isNotEmpty ? _avatarUrl : null,
      'gender': _selectedGender,
      'bio': _bioController.text.trim().isNotEmpty ? _bioController.text.trim() : null,
      'specialties': _parseSpecialties(),
      'assigned_service_ids': _assignedServiceIds.toList(),
    };
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final parsedSpecs = _parseSpecialties();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
            decoration: BoxDecoration(
              color: NgamSurfaceTokens.dialogBg(isDark).withValues(alpha: isDark ? 0.95 : 0.98),
              border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
            ),
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: NgamSurfaceTokens.handleColor(isDark),
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          widget.isEdit ? 'staff.edit_staff'.tr() : 'staff.add_staff'.tr(),
                          style: TextStyle(
                            color: NgamSurfaceTokens.textPrimary(isDark),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: HugeIcon(
                            icon: HugeIcons.strokeRoundedCancel01,
                            color: NgamSurfaceTokens.iconMuted(isDark),
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    Text(
                      widget.isEdit
                          ? 'staff.editing_for_email'.tr(args: ['${widget.staff?['email'] ?? ''}'])
                          : 'staff.auto_link_hint'.tr(),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                    ),
                    const SizedBox(height: 18),

                    // Avatar Picker Row
                    Center(
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: _isUploadingAvatar ? null : _pickAndUploadAvatar,
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                Container(
                                  width: 82,
                                  height: 82,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                                    border: Border.all(
                                      color: _avatarUrl.isNotEmpty
                                          ? const Color(0xFF42A5F5)
                                          : NgamSurfaceTokens.border(isDark),
                                      width: 2,
                                    ),
                                  ),
                                  child: _isUploadingAvatar
                                      ? const Center(
                                          child: SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Color(0xFF42A5F5),
                                            ),
                                          ),
                                        )
                                      : (_avatarUrl.isNotEmpty
                                          ? NgamNetworkImage(
                                              imageUrl: _avatarUrl,
                                              cacheWidth: 160,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_) => const Center(
                                                child: HugeIcon(
                                                  icon: HugeIcons.strokeRoundedUser,
                                                  color: Color(0xFF42A5F5),
                                                  size: 30,
                                                ),
                                              ),
                                            )
                                          : const Center(
                                              child: HugeIcon(
                                                icon: HugeIcons.strokeRoundedCamera01,
                                                color: Color(0xFF42A5F5),
                                                size: 28,
                                              ),
                                            )),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF42A5F5),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: NgamSurfaceTokens.dialogBg(isDark),
                                      width: 2,
                                    ),
                                  ),
                                  child: const HugeIcon(
                                    icon: HugeIcons.strokeRoundedImageAdd01,
                                    color: Colors.white,
                                    size: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _avatarUrl.isNotEmpty
                                ? 'staff.avatar_change'.tr()
                                : 'staff.avatar_upload'.tr(),
                            style: TextStyle(
                              color: NgamSurfaceTokens.textSecondary(isDark),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Name
                    _buildField(
                      label: '${'staff.staff_name'.tr()} *',
                      controller: _nameController,
                      hint: 'staff.name_hint'.tr(),
                      validator: (val) =>
                          val == null || val.trim().isEmpty ? 'staff.name_required'.tr() : null,
                    ),
                    const SizedBox(height: 14),

                    if (!widget.isEdit) ...[
                      _buildField(
                        label: '${'staff.staff_email'.tr()} *',
                        controller: _emailController,
                        hint: 'staff.email_hint'.tr(),
                        keyboardType: TextInputType.emailAddress,
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return 'staff.email_required'.tr();
                          if (!val.contains('@')) return 'staff.email_invalid'.tr();
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                    ],

                    Row(
                      children: [
                        Expanded(
                          child: _buildField(
                            label: 'staff.staff_phone'.tr(),
                            controller: _phoneController,
                            hint: '+6012...',
                            keyboardType: TextInputType.phone,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildField(
                            label: 'staff.staff_code'.tr(),
                            controller: _staffCodeController,
                            hint: 'STF-001',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    Row(
                      children: [
                        Expanded(
                          child: _buildField(
                            label: 'staff.designation_label'.tr(),
                            controller: _designationController,
                            hint: 'staff.designation_hint'.tr(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 4, bottom: 6),
                                child: Text(
                                  'staff.department_label'.tr(),
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              DropdownButtonFormField<String>(
                                value: _selectedDepartment,
                                dropdownColor: NgamSurfaceTokens.elevatedBg(isDark),
                                style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: NgamSurfaceTokens.subtleFill(isDark),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                                  ),
                                ),
                                items: _kStaffDepartments
                                    .map((d) => DropdownMenuItem(
                                          value: d,
                                          child: Text(_staffDepartmentLabel(d)),
                                        ))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => _selectedDepartment = val);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Role
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 6),
                      child: Text(
                        'staff.role'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                      ),
                    ),
                    Row(
                      children: _roles.map((r) {
                        final isSelected = _selectedRole == r['id'];
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _selectedRole = r['id']!),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.2 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(isDark),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFF42A5F5)
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  r['label']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected
                                        ? (isDark ? const Color(0xFF42A5F5) : const Color(0xFF1976D2))
                                        : NgamSurfaceTokens.textSecondary(isDark),
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),

                    // Bookable Specialist Toggle
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: _isBookable
                            ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.14 : 0.10)
                            : NgamSurfaceTokens.subtleFill(isDark),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _isBookable
                              ? const Color(0xFF10B981).withValues(alpha: 0.45)
                              : NgamSurfaceTokens.border(isDark),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'staff.is_bookable_label'.tr(),
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textPrimary(isDark),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'staff.is_bookable_desc'.tr(),
                                  style: TextStyle(
                                    color: NgamSurfaceTokens.textSecondary(isDark),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          NgamSwitch(
                            value: _isBookable,
                            activeColor: const Color(0xFF10B981),
                            onChanged: (v) => setState(() => _isBookable = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Gender selector chips
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 6),
                      child: Text(
                        'staff.gender_label'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                      ),
                    ),
                    Row(
                      children: ['male', 'female', 'other'].map((g) {
                        final isSelected = _selectedGender == g;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _selectedGender = isSelected ? null : g;
                            }),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.22 : 0.14)
                                    : NgamSurfaceTokens.subtleFill(isDark),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFF8B5CF6)
                                      : NgamSurfaceTokens.border(isDark),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  'staff.gender_$g'.tr(),
                                  style: TextStyle(
                                    color: isSelected
                                        ? (isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9))
                                        : NgamSurfaceTokens.textSecondary(isDark),
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    // Specialties
                    _buildField(
                      label: 'staff.specialties_label'.tr(),
                      controller: _specialtiesController,
                      hint: 'staff.specialties_hint'.tr(),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (parsedSpecs.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: parsedSpecs.map((tag) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF42A5F5).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(100),
                              border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: 0.35)),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Bio
                    _buildField(
                      label: 'staff.bio_label'.tr(),
                      controller: _bioController,
                      hint: 'staff.bio_hint'.tr(),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 14),

                    // Assigned Services multi-select chips
                    if (widget.availableServices.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 6),
                        child: Text(
                          'staff.assigned_services_label'.tr(),
                          style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: widget.availableServices.map((svc) {
                          final svcId = (svc['id'] ?? '').toString();
                          final svcName = (svc['name'] ?? '').toString();
                          final isSelected = _assignedServiceIds.contains(svcId);
                          return FilterChip(
                            label: Text(
                              svcName,
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : NgamSurfaceTokens.textSecondary(isDark),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFF10B981),
                            checkmarkColor: Colors.white,
                            backgroundColor: NgamSurfaceTokens.subtleFill(isDark),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF10B981)
                                  : NgamSurfaceTokens.border(isDark),
                            ),
                            onSelected: (checked) {
                              setState(() {
                                if (checked) {
                                  _assignedServiceIds.add(svcId);
                                } else {
                                  _assignedServiceIds.remove(svcId);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 20),
                    ] else
                      const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF42A5F5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(
                          'common.save'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    String? hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
    String? Function(String?)? validator,
  }) {
    final isDark = context.isDarkMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(label, style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13)),
        ),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          onChanged: onChanged,
          validator: validator,
          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: NgamSurfaceTokens.textMuted(isDark)),
            filled: true,
            fillColor: NgamSurfaceTokens.subtleFill(isDark),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF42A5F5)),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddAnnouncementSheet extends StatefulWidget {
  final void Function(String title, String content, String priority, bool isPinned) onAdd;
  const _AddAnnouncementSheet({required this.onAdd});

  @override
  State<_AddAnnouncementSheet> createState() => _AddAnnouncementSheetState();
}

class _AddAnnouncementSheetState extends State<_AddAnnouncementSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  String _priority = 'Info';
  bool _isPinned = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _contentController = TextEditingController();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    widget.onAdd(
      _titleController.text.trim(),
      _contentController.text.trim(),
      _priority,
      _isPinned,
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: NgamSurfaceTokens.dialogBg(isDark).withValues(alpha: isDark ? 0.95 : 0.98),
            border: Border(top: BorderSide(color: NgamSurfaceTokens.border(isDark))),
          ),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'staff.add_announcement'.tr(),
                        style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: NgamSurfaceTokens.iconMuted(isDark)),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _titleController,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
                    decoration: InputDecoration(
                      labelText: 'staff.announcement_title'.tr(),
                      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.04),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                      ),
                    ),
                    validator: (val) => val == null || val.trim().isEmpty ? 'products.field_required'.tr() : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _contentController,
                    maxLines: 4,
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
                    decoration: InputDecoration(
                      labelText: 'staff.announcement_content'.tr(),
                      labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                      filled: true,
                      fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.04),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                      ),
                    ),
                    validator: (val) => val == null || val.trim().isEmpty ? 'products.field_required'.tr() : null,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _priority,
                          dropdownColor: NgamSurfaceTokens.dialogBg(isDark),
                          style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 14),
                          decoration: InputDecoration(
                            labelText: 'staff.announcement_priority'.tr(),
                            labelStyle: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark)),
                            filled: true,
                            fillColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.05, lightAlpha: 0.04),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: NgamSurfaceTokens.border(isDark)),
                            ),
                          ),
                          items: [
                            DropdownMenuItem(value: 'Info', child: Text('staff.priority_info'.tr())),
                            DropdownMenuItem(value: 'Important', child: Text('staff.priority_important'.tr())),
                            DropdownMenuItem(value: 'Reminder', child: Text('staff.priority_reminder'.tr())),
                            DropdownMenuItem(value: 'Notice', child: Text('staff.priority_notice'.tr())),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _priority = val);
                          },
                        ),
                      ),
                      const SizedBox(width: 14),
                      Row(
                        children: [
                          Text(
                            'staff.pin_announcement'.tr(),
                            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                          ),
                          NgamSwitch(
                            value: _isPinned,
                            activeColor: const Color(0xFF42A5F5),
                            onChanged: (val) => setState(() => _isPinned = val),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF42A5F5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _submit,
                      child: Text('common.submit'.tr(), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

