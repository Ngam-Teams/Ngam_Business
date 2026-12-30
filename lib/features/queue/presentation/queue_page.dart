import 'package:easy_localization/easy_localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/queue_service.dart';
import '../models/queue_ticket_model.dart';
import 'widgets/issue_ticket_modal.dart';
import '../../pos/presentation/widgets/payment_terminal_modal.dart';
import '../../settings/data/business_service.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/ngam_switch.dart';
import '../../../core/theme/ngam_surface_tokens.dart';
import '../../../widgets/glass_nav_button.dart';

class QueuePage extends StatefulWidget {
  final bool isEmbedded;
  const QueuePage({super.key, this.isEmbedded = false});

  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  final QueueService _queueService = QueueService();
  final BusinessService _businessService = BusinessService();
  List<QueueTicketModel> _tickets = [];
  bool _loading = true;
  bool _allowRemoteJoin = true;
  bool _savingRemoteSetting = false;
  String _selectedTab = 'waiting'; // 'all' | 'waiting' | 'calling' | 'serving' | 'completed'
  StreamSubscription<List<QueueTicketModel>>? _subscription;

  @override
  void initState() {
    super.initState();
    _initStream();
    _loadQueueSettings();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _loadQueueSettings() async {
    try {
      final profile = BusinessService.cachedProfile ?? await _businessService.getBusinessProfile();
      final settings = profile?['settings'];
      final op = (settings is Map && settings['operating_hours'] is Map)
          ? settings['operating_hours'] as Map
          : null;
      if (op != null && op.containsKey('allow_remote_queue_join') && mounted) {
        setState(() => _allowRemoteJoin = op['allow_remote_queue_join'] != false);
      }
    } catch (_) {}
  }

  Future<void> _toggleAllowRemoteJoin(bool value) async {
    if (_savingRemoteSetting) return;
    final previous = _allowRemoteJoin;
    setState(() {
      _allowRemoteJoin = value;
      _savingRemoteSetting = true;
    });
    try {
      final profile = await _businessService.getBusinessProfile();
      final settings = profile?['settings'] is Map
          ? Map<String, dynamic>.from(profile!['settings'] as Map)
          : <String, dynamic>{};
      final op = settings['operating_hours'] is Map
          ? Map<String, dynamic>.from(settings['operating_hours'] as Map)
          : <String, dynamic>{};
      final bizId = profile?['id']?.toString() ?? '';
      if (bizId.isEmpty) return;
      op['allow_remote_queue_join'] = value;
      await _businessService.saveBusinessSettings(bizId, {'operating_hours': op});
      if (!mounted) return;
      showGlassToast(
        context,
        value ? 'queue.remote_join_enabled_toast'.tr() : 'queue.remote_join_qr_only_toast'.tr(),
        customColor: const Color(0xFF42A5F5),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _allowRemoteJoin = previous);
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    } finally {
      if (mounted) setState(() => _savingRemoteSetting = false);
    }
  }

  void _initStream() {
    setState(() => _loading = true);
    _subscription = _queueService.streamQueueTickets().listen((tickets) {
      if (!mounted) return;
      setState(() {
        _tickets = tickets;
        _loading = false;
      });
    }, onError: (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    });
  }

  int get _waitingCount => _tickets.where((t) => t.status == 'waiting').length;
  int get _callingCount => _tickets.where((t) => t.status == 'calling').length;
  int get _servingCount => _tickets.where((t) => t.status == 'serving').length;
  int get _completedCount => _tickets.where((t) => t.status == 'completed').length;

  List<QueueTicketModel> get _filteredTickets {
    if (_selectedTab == 'all') return _tickets;
    return _tickets.where((t) => t.status == _selectedTab).toList();
  }

  QueueTicketModel? get _nextWaitingTicket {
    final waiting = _tickets.where((t) => t.status == 'waiting').toList();
    return waiting.isNotEmpty ? waiting.first : null;
  }

  Future<void> _callSpecificTicket(QueueTicketModel ticket, {bool isRecall = false}) async {
    try {
      await _queueService.callTicket(ticket.id);
      if (!mounted) return;
      showGlassToast(
        context,
        isRecall
            ? 'queue.recalled_toast'.tr(args: [ticket.ticketNumber])
            : 'queue.calling_toast'.tr(args: [ticket.ticketNumber, ticket.customerName]),
        customColor: const Color(0xFF42A5F5),
      );
      if (!isRecall && ticket.phoneNumber != null && ticket.phoneNumber!.isNotEmpty) {
        _sendWhatsAppReminder(ticket);
      }
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    }
  }

  Future<void> _callNextTicket() async {
    final next = _nextWaitingTicket;
    if (next == null) {
      showGlassToast(context, 'queue.no_waiting_title'.tr());
      return;
    }
    await _callSpecificTicket(next);
  }

  Future<void> _startServing(QueueTicketModel ticket) async {
    try {
      await _queueService.startServingTicket(ticket.id);
      if (!mounted) return;
      showGlassToast(
        context,
        'queue.start_service_toast'.tr(args: [ticket.ticketNumber]),
        customColor: const Color(0xFF10B981),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    }
  }

  Future<void> _completeTicket(QueueTicketModel ticket) async {
    try {
      await _queueService.completeTicket(ticket.id);
      if (!mounted) return;
      showGlassToast(
        context,
        'queue.ticket_completed_toast'.tr(args: [ticket.ticketNumber]),
        customColor: const Color(0xFF44CF6C),
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    }
  }

  Future<void> _completeAndPayPos(QueueTicketModel ticket) async {
    double amount = 0.0;
    try {
      if (ticket.serviceId != null && ticket.serviceId!.isNotEmpty) {
        final row = await Supabase.instance.client
            .from('business_products')
            .select('price')
            .eq('id', ticket.serviceId!)
            .maybeSingle();
        amount = (row?['price'] as num?)?.toDouble() ?? 0.0;
      } else if (ticket.serviceName != null && ticket.serviceName!.isNotEmpty) {
        final row = await Supabase.instance.client
            .from('business_products')
            .select('price')
            .eq('shop_id', ticket.businessId)
            .ilike('name', ticket.serviceName!.trim())
            .maybeSingle();
        amount = (row?['price'] as num?)?.toDouble() ?? 0.0;
      }
    } catch (_) {}

    if (!mounted) return;

    // Ask merchant to confirm or enter service price if RM 0
    if (amount <= 0) {
      final ctrl = TextEditingController();
      final entered = await showDialog<double>(
        context: context,
        builder: (ctx) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: NgamSurfaceTokens.dialogBg(isDark),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Text(
              'queue.pos_enter_amount_title'.tr(),
              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark)),
              decoration: InputDecoration(
                prefixText: 'RM ',
                hintText: '0.00',
                filled: true,
                fillColor: NgamSurfaceTokens.subCardBg(isDark),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('common.cancel'.tr()),
              ),
              ElevatedButton(
                onPressed: () {
                  final parsed = double.tryParse(ctrl.text.trim()) ?? 0.0;
                  Navigator.pop(ctx, parsed);
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF42A5F5), foregroundColor: Colors.white),
                child: Text('common.continue'.tr()),
              ),
            ],
          );
        },
      );
      ctrl.dispose();
      if (entered == null || entered <= 0 || !mounted) return;
      amount = entered;
    }

    final result = await PaymentTerminalModal.show(
      context: context,
      amount: amount,
      orderTitle: '${'queue.title'.tr()} ${ticket.ticketNumber} (${ticket.serviceName ?? "queue.service_general".tr()})',
      customerName: ticket.customerName,
      reference: ticket.ticketNumber,
      itemLines: ['1x ${ticket.serviceName ?? "queue.service_general".tr()} | RM ${amount.toStringAsFixed(2)}'],
    );

    if (result == null || !result.isSuccess || !mounted) return;

    try {
      await Supabase.instance.client.from('orders').insert({
        'business_id': ticket.businessId,
        'customer_name': ticket.customerName,
        'source': 'pos',
        'status': 'completed',
        'payment_status': 'paid',
        'payment_method': result.paymentMethod,
        'total_amount': amount,
        'paid_at': DateTime.now().toUtc().toIso8601String(),
        'notes': 'Queue ${ticket.ticketNumber} • ${ticket.serviceName ?? ""}',
      });
    } catch (e) {
      debugPrint('[QueuePage] POS order insert warning: $e');
    }

    await _completeTicket(ticket);
  }

  Future<void> _cancelTicket(QueueTicketModel ticket, {bool isNoShow = false}) async {
    try {
      await _queueService.cancelTicket(ticket.id, isNoShow: isNoShow);
      if (!mounted) return;
      showGlassToast(
        context,
        isNoShow ? 'queue.no_show_toast'.tr() : 'queue.ticket_cancelled_toast'.tr(),
        isError: true,
      );
    } catch (e) {
      if (!mounted) return;
      showGlassToast(context, 'common.error_prefix'.tr(args: ['$e']), isError: true);
    }
  }

  void _sendWhatsAppReminder(QueueTicketModel ticket) async {
    if (ticket.phoneNumber == null || ticket.phoneNumber!.isEmpty) {
      showGlassToast(context, 'queue.no_phone_error'.tr(), isError: true);
      return;
    }

    String phone = ticket.phoneNumber!.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.startsWith('0')) phone = '6$phone';

    final chairInfo = ticket.stationOrChair != null ? ' (${ticket.stationOrChair})' : '';
    final message = Uri.encodeComponent(
      'queue.wa_reminder_template'.tr(args: [ticket.customerName, ticket.ticketNumber, chairInfo]),
    );
    final url = Uri.parse('https://wa.me/$phone?text=$message');

    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      showGlassToast(context, 'queue.wa_open_failed'.tr(), isError: true);
    }
  }

  Widget _buildRemoteJoinToggleCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NgamSurfaceTokens.border(isDark)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.16 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: HugeIcon(
              icon: _allowRemoteJoin ? HugeIcons.strokeRoundedSmartPhone01 : HugeIcons.strokeRoundedQrCode,
              color: const Color(0xFF42A5F5),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'queue.remote_join_title'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textPrimary(isDark),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _allowRemoteJoin ? 'queue.remote_join_desc_on'.tr() : 'queue.remote_join_desc_off'.tr(),
                  style: TextStyle(
                    color: NgamSurfaceTokens.textMuted(isDark),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          NgamSwitch(
            value: _allowRemoteJoin,
            activeColor: const Color(0xFF42A5F5),
            onChanged: _savingRemoteSetting ? null : _toggleAllowRemoteJoin,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final content = _loading
        ? const Center(child: CircularProgressIndicator(color: Color(0xFF42A5F5)))
        : RefreshIndicator(
            onRefresh: () async {
              final t = await _queueService.fetchQueueTickets();
              if (mounted) setState(() => _tickets = t);
            },
            color: const Color(0xFF42A5F5),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: widget.isEmbedded
                  ? const EdgeInsets.fromLTRB(0, 4, 0, 112)
                  : const EdgeInsets.fromLTRB(16, 68, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.isEmbedded) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          _buildEmbeddedActionPill(
                            icon: HugeIcons.strokeRoundedTicket01,
                            label: 'queue.issue_ticket'.tr(),
                            isPrimary: true,
                            onTap: () => IssueTicketModal.show(
                              context: context,
                              queueService: _queueService,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildEmbeddedActionPill(
                            icon: HugeIcons.strokeRoundedTv01,
                            label: 'store_hub.tool_tv'.tr(),
                            onTap: () => context.push('/queue/tv'),
                          ),
                          const SizedBox(width: 8),
                          _buildEmbeddedActionPill(
                            icon: HugeIcons.strokeRoundedQrCode,
                            label: 'store_hub.tool_qr'.tr(),
                            onTap: () => context.push('/qr-generator'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Metrics Row
                  _buildMetricsGrid(),
                  const SizedBox(height: 12),

                  // Remote Join vs On-Premise QR Toggle
                  _buildRemoteJoinToggleCard(isDark),
                  const SizedBox(height: 14),

                  // Call Next Hero Banner
                  _buildCallNextBanner(),
                  const SizedBox(height: 16),

                  // Filter Tabs
                  _buildFilterTabs(),
                  const SizedBox(height: 14),

                  // Tickets List
                  if (_filteredTickets.isEmpty)
                    _buildEmptyState()
                  else
                    ..._filteredTickets.map(_buildTicketCard),
                ],
              ),
            ),
          );

    if (widget.isEmbedded) {
      return content;
    }

    return GlassScaffold(
      backgroundColor: NgamSurfaceTokens.scaffoldBg(isDark),
      title: 'queue.title'.tr(),
      subtitle: 'queue.subtitle'.tr(),
      actionItems: [
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedQrCode,
          tooltip: 'queue.qr_standee'.tr(),
          onTap: () => context.push('/qr-generator'),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedTv01,
          tooltip: 'queue.open_tv_display'.tr(),
          onTap: () => context.push('/queue/tv'),
        ),
        GlassNavPillItem(
          icon: HugeIcons.strokeRoundedTicket01,
          tooltip: 'queue.issue_ticket'.tr(),
          onTap: () => IssueTicketModal.show(context: context, queueService: _queueService),
        ),
      ],
      body: content,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => IssueTicketModal.show(context: context, queueService: _queueService),
        backgroundColor: const Color(0xFF42A5F5),
        icon: const HugeIcon(icon: HugeIcons.strokeRoundedTicket01, color: Colors.white),
        label: Text(
          'queue.issue_ticket'.tr(),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildEmbeddedActionPill({
    required dynamic icon,
    required String label,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgColor = isPrimary ? Colors.white : NgamSurfaceTokens.textPrimary(isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            gradient: isPrimary
                ? const LinearGradient(
                    colors: [Color(0xFF42A5F5), Color(0xFF2563EB)],
                  )
                : null,
            color: isPrimary ? null : NgamSurfaceTokens.subtleFill(isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isPrimary
                  ? Colors.white.withValues(alpha: 0.25)
                  : NgamSurfaceTokens.border(isDark),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HugeIcon(icon: icon, color: fgColor, size: 15),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fgColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsGrid() {
    return Row(
      children: [
        Expanded(
          child: _buildMetricTile(
            label: 'common.pending'.tr(),
            value: '$_waitingCount',
            icon: HugeIcons.strokeRoundedHourglass,
            color: const Color(0xFFF59E0B),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            label: 'queue.ticket_called'.tr(),
            value: '$_callingCount',
            icon: HugeIcons.strokeRoundedMegaphone01,
            color: const Color(0xFF42A5F5),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            label: 'queue.serve'.tr(),
            value: '$_servingCount',
            icon: HugeIcons.strokeRoundedScissor01,
            color: const Color(0xFF10B981),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildMetricTile(
            label: 'common.completed'.tr(),
            value: '$_completedCount',
            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
            color: const Color(0xFFA78BFA),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required List<List<dynamic>> icon,
    required Color color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readableColor = NgamSurfaceTokens.readableAccent(color, isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(14),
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
              Text(
                label,
                style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11, fontWeight: FontWeight.w600),
              ),
              HugeIcon(icon: icon, color: readableColor, size: 16),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildCallNextBanner() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final next = _nextWaitingTicket;
    final blueReadable = isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  const Color(0xFF42A5F5).withValues(alpha: 0.25),
                  NgamSurfaceTokens.cardBg(true),
                ]
              : [
                  const Color(0xFF42A5F5).withValues(alpha: 0.14),
                  NgamSurfaceTokens.cardBg(false),
                ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.5 : 0.35)),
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF42A5F5).withValues(alpha: isDark ? 0.3 : 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'queue.next_turn_badge'.tr(),
                        style: TextStyle(color: blueReadable, fontSize: 10, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (next != null) ...[
                  Text(
                    '${next.ticketNumber} — ${next.customerName}',
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 17, fontWeight: FontWeight.w800),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${next.serviceName ?? "queue.service_general".tr()} • ${'queue.waiting_min'.tr(args: [DateTime.now().difference(next.createdAt).inMinutes.toString()])}',
                    style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 12),
                  ),
                ] else ...[
                  Text(
                    'queue.no_waiting_title'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'queue.no_waiting_subtitle'.tr(),
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: next == null ? null : _callNextTicket,
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedMegaphone01, size: 18),
            label: Text('queue.call_action'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF42A5F5),
              foregroundColor: Colors.white,
              disabledBackgroundColor: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.12, lightAlpha: 0.08),
              disabledForegroundColor: NgamSurfaceTokens.textMuted(isDark),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tabs = [
      {'key': 'waiting', 'label': '${'common.pending'.tr()} $_waitingCount'},
      {'key': 'calling', 'label': '${'queue.ticket_called'.tr()} $_callingCount'},
      {'key': 'serving', 'label': '${'queue.serve'.tr()} $_servingCount'},
      {'key': 'completed', 'label': 'common.completed'.tr()},
      {'key': 'all', 'label': '${'common.all'.tr()} ${_tickets.length}'},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((t) {
          final isSel = _selectedTab == t['key'];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                t['label']!,
                style: TextStyle(
                  color: isSel ? Colors.white : NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 12,
                ),
              ),
              selected: isSel,
              selectedColor: const Color(0xFF42A5F5),
              backgroundColor: NgamSurfaceTokens.cardBg(isDark),
              side: BorderSide(color: isSel ? const Color(0xFF42A5F5) : NgamSurfaceTokens.border(isDark)),
              onSelected: (val) {
                if (val) setState(() => _selectedTab = t['key']!);
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTicketCard(QueueTicketModel ticket) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final waitMinutes = DateTime.now().difference(ticket.createdAt).inMinutes;
    final statusColor = _getStatusColor(ticket.status, isDark);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.cardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _getStatusBorderColor(ticket.status, isDark),
          width: ticket.status == 'calling' ? 1.5 : 1,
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Ticket badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.2 : 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  ticket.ticketNumber,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),

              // Status Chip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.15 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _getStatusText(ticket.status),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Customer info
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ticket.customerName,
                      style: TextStyle(color: NgamSurfaceTokens.textPrimary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        ticket.serviceName ?? 'queue.service_general'.tr(),
                        if (ticket.assignedStaffName != null && ticket.assignedStaffName!.isNotEmpty)
                          ticket.assignedStaffName!,
                        ticket.stationOrChair ?? 'queue.station_counter'.tr(),
                      ].join(' • '),
                      style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 13),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'queue.waiting_min'.tr(args: [waitMinutes.toString()]),
                    style: TextStyle(
                      color: waitMinutes > 20 ? Colors.redAccent : NgamSurfaceTokens.textMuted(isDark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    DateFormat('HH:mm').format(ticket.createdAt),
                    style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                  ),
                ],
              ),
            ],
          ),

          if (ticket.notes != null && ticket.notes!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: NgamSurfaceTokens.subCardBg(isDark),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'queue.note_prefix'.tr(args: [ticket.notes!]),
                style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 11),
              ),
            ),
          ],

          Divider(height: 20, color: NgamSurfaceTokens.divider(isDark)),

          // Action Buttons Bar
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              // WhatsApp reminder
              if (ticket.phoneNumber != null && ticket.phoneNumber!.isNotEmpty)
                IconButton(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedWhatsapp, color: Color(0xFF25D366), size: 20),
                  tooltip: 'queue.wa_customer_tooltip'.tr(),
                  onPressed: () => _sendWhatsAppReminder(ticket),
                ),

              // Contextual stage buttons
              if (ticket.status == 'waiting') ...[
                OutlinedButton(
                  onPressed: () => _cancelTicket(ticket, isNoShow: false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  child: Text('common.cancel'.tr(), style: const TextStyle(fontSize: 12)),
                ),
                ElevatedButton.icon(
                  onPressed: () => _callSpecificTicket(ticket),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedMegaphone01, size: 16),
                  label: Text('queue.call_action'.tr(), style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF42A5F5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ] else if (ticket.status == 'calling') ...[
                OutlinedButton(
                  onPressed: () => _cancelTicket(ticket, isNoShow: true),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  child: Text('queue.mark_no_show_action'.tr(), style: const TextStyle(fontSize: 12)),
                ),
                OutlinedButton(
                  onPressed: () => _callSpecificTicket(ticket, isRecall: true),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF42A5F5),
                    side: const BorderSide(color: Color(0xFF42A5F5)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  child: Text('queue.recall_action'.tr(), style: const TextStyle(fontSize: 12)),
                ),
                ElevatedButton.icon(
                  onPressed: () => _startServing(ticket),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedScissor01, size: 16),
                  label: Text('queue.start_serve_action'.tr(), style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ] else if (ticket.status == 'serving') ...[
                OutlinedButton.icon(
                  onPressed: () => _completeAndPayPos(ticket),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCashier, size: 16),
                  label: Text('queue.complete_pay_pos'.tr(), style: const TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF42A5F5),
                    side: const BorderSide(color: Color(0xFF42A5F5)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => _completeTicket(ticket),
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02, size: 16),
                  label: Text('queue.mark_complete_action'.tr(), style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF44CF6C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
              ] else ...[
                Text(
                  'queue.completed_at'.tr(args: [ticket.completedAt != null ? DateFormat("HH:mm").format(ticket.completedAt!) : "-"]),
                  style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 11),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        children: [
          HugeIcon(icon: HugeIcons.strokeRoundedTicket01, color: NgamSurfaceTokens.iconMuted(isDark), size: 56),
          const SizedBox(height: 12),
          Text(
            'queue.no_waiting'.tr(),
            style: TextStyle(color: NgamSurfaceTokens.textSecondary(isDark), fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'queue.empty_hint'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(color: NgamSurfaceTokens.textMuted(isDark), fontSize: 12),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => context.push('/qr-generator'),
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedQrCode, color: Color(0xFF42A5F5), size: 16),
            label: Text(
              'queue.qr_standee'.tr(),
              style: const TextStyle(color: Color(0xFF42A5F5), fontWeight: FontWeight.bold, fontSize: 12),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: const Color(0xFF42A5F5).withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status, bool isDark) {
    switch (status) {
      case 'waiting':
        return isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
      case 'calling':
        return isDark ? const Color(0xFF42A5F5) : const Color(0xFF0284C7);
      case 'serving':
        return isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
      case 'completed':
        return NgamSurfaceTokens.readableAccent(const Color(0xFFA78BFA), isDark);
      default:
        return NgamSurfaceTokens.textMuted(isDark);
    }
  }

  Color _getStatusBorderColor(String status, bool isDark) {
    if (status == 'calling') return const Color(0xFF42A5F5);
    if (status == 'serving') return const Color(0xFF10B981).withValues(alpha: 0.4);
    return NgamSurfaceTokens.border(isDark);
  }

  String _getStatusText(String status) {
    switch (status) {
      case 'waiting':
        return 'queue.status_waiting'.tr();
      case 'calling':
        return 'queue.status_calling'.tr();
      case 'serving':
        return 'queue.status_serving'.tr();
      case 'completed':
        return 'queue.status_completed'.tr();
      case 'no_show':
        return 'queue.status_no_show'.tr();
      case 'cancelled':
        return 'queue.status_cancelled'.tr();
      default:
        return status.toUpperCase();
    }
  }
}
