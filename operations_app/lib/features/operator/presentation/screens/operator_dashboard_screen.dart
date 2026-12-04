// Operator dashboard — the entire UI for a solo staff member who runs the
// whole order cycle (pickup → facility → delivery) from ONE screen.
//
// This screen owns NO pickup/delivery/OTP/payment/facility-stage UI of its
// own. Every "next step" button either:
//   • calls one of the three operator-only endpoints (self-assign /
//     receive-direct / self-deliver) inline, or
//   • PUSHES an existing rider/facility screen with the right id.
// See the OperatorStep → action mapping below.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/services/signalr_service.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/incoming_alert_screen.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/core/theme/theme_mode_provider.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/operator/presentation/providers/operator_provider.dart';

class OperatorDashboardScreen extends ConsumerStatefulWidget {
  const OperatorDashboardScreen({super.key});

  @override
  ConsumerState<OperatorDashboardScreen> createState() =>
      _OperatorDashboardScreenState();
}

class _OperatorDashboardScreenState
    extends ConsumerState<OperatorDashboardScreen> with WidgetsBindingObserver {
  SignalRService? _signalRService;

  // Unread new-job alerts, shown as a badge on the app-bar bell. Cleared when
  // the operator taps the bell.
  final ValueNotifier<int> _unreadCount = ValueNotifier<int>(0);

  // orderId currently mid-action, so we can show a spinner on that one card
  // and block double taps.
  String? _busyOrderId;

  // Status filter tab. One of: 'All', 'Pickup', 'Facility', 'Delivery'.
  String _filter = 'All';

  // Which stage bucket an order falls in, for the filter tabs.
  String _bucketOf(OperatorOrder o) {
    switch (o.step) {
      case OperatorStep.startPickup:
      case OperatorStep.goToPickup:
        return 'Pickup';
      case OperatorStep.receiveAtFacility:
      case OperatorStep.startProcessing:
      case OperatorStep.advanceStage:
        return 'Facility';
      case OperatorStep.takeForDelivery:
      case OperatorStep.deliver:
        return 'Delivery';
      case OperatorStep.none:
        return 'Facility';
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectSignalR();
  }

  Future<void> _connectSignalR() async {
    final token = await AuthTokenStorage.read();
    if (token == null || token.isEmpty || !mounted) return;
    final signalR = ref.read(signalRServiceProvider);
    _signalRService = signalR;
    await signalR.connect(token);
    if (!mounted) return;
    signalR.onNotification(_onSignalRNotification);
    // After a transparent reconnect the socket may have missed pushes while it
    // was down — pull a fresh list so the dashboard can't stay stale.
    signalR.onReconnected(_onSignalRReconnected);
  }

  void _onSignalRNotification(Map<String, dynamic> notification) {
    if (!mounted) return;
    // Any push (new order, status change, delivery transition) → refresh.
    ref.read(operatorProvider.notifier).load(silent: true);

    // A new pickup landed → raise a real heads-up/full-screen alert + sound so
    // the operator is actually notified (SignalR alone has no OS alert). Urgent
    // orders get the loud full-screen channel.
    if (notification['_event'] == 'NewJobAvailable') {
      final urgent = notification['urgent'] == true ||
          notification['urgent'] == 'true';
      final area = notification['area'] as String?;
      final orderNumber = notification['orderNumber'] as String?;
      final orderId = notification['orderId'] as String?;
      LocalNotificationsService.instance.showJobAlert(
        isUrgent: urgent,
        title: urgent ? '⚡ URGENT pickup available' : 'New pickup available',
        body: urgent
            ? '${area ?? 'A customer'} needs a pickup now — accept before someone else does.'
            : 'Order ${orderNumber ?? ''} is ready to pick up.',
        orderId: orderId,
      );
      _unreadCount.value = _unreadCount.value + 1;
      // Urgent: take over with the incoming-call alert (it owns the looping
      // siren + can only be cleared by a button). Normal pickups just get the
      // heads-up notification above.
      if (urgent && mounted) {
        context.push('/alert',
            extra: IncomingAlertArgs(
                orderId: orderId,
                orderNumber: orderNumber,
                area: area,
                address: notification['address'] as String?,
                itemCount: (notification['itemCount'] as num?)?.toInt(),
                urgent: true));
      }
    }
  }

  void _onSignalRReconnected() {
    if (!mounted) return;
    ref.read(operatorProvider.notifier).load(silent: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // A socket may have died while backgrounded and pushes were missed; pull a
    // fresh list on foreground. (Poll + reconnect hook are the other backstops.)
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(operatorProvider.notifier).load(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _signalRService?.removeListener(_onSignalRNotification);
    _signalRService?.removeReconnectedListener(_onSignalRReconnected);
    _unreadCount.dispose();
    super.dispose();
  }

  String _initials(String? name) {
    if (name == null || name.trim().isEmpty) return 'O';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(operatorProvider);
    final orders = state.orders;
    final filtered = (_filter == 'All'
        ? [...orders]
        : orders.where((o) => _bucketOf(o) == _filter).toList())
      // Urgent (ASAP) orders float to the top; then newest first. Order numbers
      // are PZV-YYYYMMDD-NNNN, so a descending string sort = most recent first.
      ..sort((a, b) {
        final urgent = (b.isUrgent ? 1 : 0) - (a.isUrgent ? 1 : 0);
        if (urgent != 0) return urgent;
        return b.orderNumber.compareTo(a.orderNumber);
      });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _appBar(),
      // Walk-in / counter order: create an order for a customer who dropped
      // items at the shop directly (no app/account needed).
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/operator/counter-order'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Counter order', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: PhoneColumn(
        child: RefreshIndicator(
          color: PezvoTokens.primary,
          onRefresh: () => ref.read(operatorProvider.notifier).load(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 80),
            children: [
              if (orders.isNotEmpty) _statusTabs(orders),
              if (state.isLoading && orders.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: Center(
                    child:
                        CircularProgressIndicator(color: PezvoTokens.primary),
                  ),
                )
              else if (state.error != null && orders.isEmpty)
                _error(state.error!)
              else if (orders.isEmpty)
                _empty()
              else if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: Center(
                    child: Text(
                      'No orders in "$_filter" right now.',
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 13),
                    ),
                  ),
                )
              else
                ...filtered.map(_orderCard),
            ],
          ),
        ),
      ),
    );
  }

  // Horizontal status filter tabs with live counts (All / Pickup / Facility /
  // Delivery) — mirrors the rider dashboard so operators can triage by stage.
  Widget _statusTabs(List<OperatorOrder> orders) {
    final counts = <String, int>{
      'All': orders.length,
      'Pickup': orders.where((o) => _bucketOf(o) == 'Pickup').length,
      'Facility': orders.where((o) => _bucketOf(o) == 'Facility').length,
      'Delivery': orders.where((o) => _bucketOf(o) == 'Delivery').length,
    };
    const labels = {
      'All': 'All',
      'Pickup': 'Pickup',
      'Facility': 'At facility',
      'Delivery': 'Delivery',
    };
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        children: counts.keys.map((key) {
          final active = _filter == key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => setState(() => _filter = key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: active ? AppColors.primary : AppColors.border,
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      labels[key]!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: active ? Colors.white : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: active
                            ? Colors.white.withValues(alpha: 0.25)
                            : AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '${counts[key]}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: active ? Colors.white : AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ── App bar ─────────────────────────────────────────────────────────────
  PreferredSizeWidget _appBar() {
    final name = ref.watch(authProvider).userName ?? 'Operator';
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    return PreferredSize(
      preferredSize: const Size.fromHeight(72),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
        ),
        child: SafeArea(
          bottom: false,
          child: PhoneColumn(
            background: AppColors.surface,
            child: SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: PezvoTokens.primary.withValues(alpha: .12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _initials(name),
                        style: const TextStyle(
                          color: PezvoTokens.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Operator · full cycle',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Notification bell with an unread-new-job badge.
                    ValueListenableBuilder<int>(
                      valueListenable: _unreadCount,
                      builder: (context, count, _) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          IconButton(
                            icon: Icon(Icons.notifications_none_rounded,
                                color: AppColors.primary, size: 22),
                            tooltip: 'Notifications',
                            onPressed: () {
                              _unreadCount.value = 0;
                              UrgentAlarmService.instance.stop();
                              ref
                                  .read(operatorProvider.notifier)
                                  .load(silent: true);
                            },
                          ),
                          if (count > 0)
                            Positioned(
                              right: 6,
                              top: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
                                constraints: const BoxConstraints(minWidth: 16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEF4444),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  count > 9 ? '9+' : '$count',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        color: AppColors.primary,
                        size: 21,
                      ),
                      tooltip: isDark ? 'Use light mode' : 'Use dark mode',
                      onPressed: () =>
                          ref.read(themeModeProvider.notifier).toggle(),
                    ),
                    IconButton(
                      icon: Icon(Icons.person_outline,
                          color: AppColors.primary, size: 22),
                      tooltip: 'Account',
                      onPressed: () => context.push('/operator/account'),
                    ),
                    IconButton(
                      icon: Icon(Icons.logout,
                          color: AppColors.textHint, size: 18),
                      tooltip: 'Log out',
                      onPressed: () async {
                        await ref.read(authProvider.notifier).logout();
                        if (mounted) context.go('/login');
                      },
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

  // ── Order card ──────────────────────────────────────────────────────────
  Widget _orderCard(OperatorOrder o) {
    final busy = _busyOrderId == o.orderId;
    final (chipLabel, chipColor) = _chip(o);

    return PezvoCard(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${o.orderNumber}',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (o.isUrgent) ...[
                const PezvoChip(
                  label: 'URGENT',
                  color: PezvoChipColor.red,
                  icon: Icons.bolt,
                ),
                const SizedBox(width: 6),
              ],
              PezvoChip(label: chipLabel, color: chipColor),
              if (o.isExpressDelivery) ...[
                const SizedBox(width: 6),
                const PezvoChip(
                  label: 'EXPRESS',
                  color: PezvoChipColor.red,
                  icon: Icons.bolt,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            o.customerName,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('📦 ', style: TextStyle(fontSize: 13)),
              Text(
                '${o.garmentCount} garments',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          // Operational details useful to the rider/operator on this leg.
          // Always show the pickup schedule — with an ASAP label when the order
          // has no scheduled slot (urgent / walk-in) so the line is never blank.
          _infoRow(
            o.isUrgent ? Icons.bolt_rounded : Icons.schedule_rounded,
            (o.pickupSlot != null && o.pickupSlot!.isNotEmpty)
                ? o.pickupSlot!
                : (o.isUrgent ? 'ASAP — urgent pickup' : 'No slot scheduled'),
            highlight: o.isUrgent,
          ),
          if (o.addressLine != null && o.addressLine!.isNotEmpty)
            _infoRow(Icons.location_on_outlined, o.addressLine!, maxLines: 2),
          if (o.phone != null && o.phone!.isNotEmpty)
            _infoRow(Icons.phone_outlined, o.phone!, onTap: () => _call(o.phone!), highlight: true),
          const SizedBox(height: 14),
          _actionButton(o, busy),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String text, {VoidCallback? onTap, int maxLines = 1, bool highlight = false}) {
    final row = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: highlight ? AppColors.primary : AppColors.textHint),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: highlight ? AppColors.primary : AppColors.textSecondary,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (onTap != null) Icon(Icons.call, size: 15, color: AppColors.primary),
        ],
      ),
    );
    return onTap == null ? row : GestureDetector(onTap: onTap, child: row);
  }

  Future<void> _call(String phone) async {
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    try {
      if (await canLaunchUrl(uri)) await launchUrl(uri);
    } catch (_) {}
  }

  Widget _actionButton(OperatorOrder o, bool busy) {
    final (label, color, icon) = _action(o.step);
    if (label == null) {
      return Text(
        'Waiting…',
        style: TextStyle(
          fontSize: 12,
          color: AppColors.textHint,
          fontWeight: FontWeight.w500,
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton.icon(
        onPressed: busy ? null : () => _onStep(o),
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : Icon(icon, size: 20),
        label: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color.withValues(alpha: 0.5),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  /// Drives the order to its next step. Endpoint-backed steps run inline (with
  /// a spinner + toast); flow steps PUSH the matching existing screen.
  Future<void> _onStep(OperatorOrder o) async {
    // The operator is acting on a job — silence the urgent siren.
    UrgentAlarmService.instance.stop();
    final notifier = ref.read(operatorProvider.notifier);
    switch (o.step) {
      case OperatorStep.startPickup:
        // POST /api/riders/me/job/self-assign → new assignment. Drop straight
        // into the existing pickup door flow with the returned assignmentId.
        await _run(o.orderId, () async {
          final assignment = await notifier.startPickup(o.orderId);
          if (mounted) context.push('/rider/job/${assignment.id}');
        }, conflictMessage: 'Already taken by someone else.');
        break;

      case OperatorStep.goToPickup:
        // Existing pickup flow: job detail → navigate/arrived → photos →
        // count → confirm-pickup. All rider screens, reused unchanged.
        if (o.assignmentId != null) {
          context.push('/rider/job/${o.assignmentId}');
        }
        break;

      case OperatorStep.receiveAtFacility:
        // POST /api/facility/orders/{id}/receive-direct (skips drop-OTP).
        await _run(o.orderId, () => notifier.receiveAtFacility(o.orderId));
        break;

      case OperatorStep.startProcessing:
        // Existing facility intake screen (POST accept-intake).
        context.push('/facility/order/${o.orderId}/intake');
        break;

      case OperatorStep.advanceStage:
        // Existing facility status update screen (PATCH .../status).
        context.push('/facility/order/${o.orderId}/status');
        break;

      case OperatorStep.takeForDelivery:
        // POST /api/facility/orders/{id}/self-deliver → OutForDelivery + OTP.
        await _run(o.orderId, () => notifier.takeForDelivery(o.orderId));
        break;

      case OperatorStep.deliver:
        // Existing delivery door flow: delivery → OTP → COD collect.
        if (o.assignmentId != null) {
          context.push('/rider/delivery/${o.assignmentId}');
        }
        break;

      case OperatorStep.none:
        break;
    }
  }

  /// Runs an endpoint-backed step with a per-card spinner, refreshing afterward
  /// and surfacing any failure (including 409/400) as a snackbar.
  Future<void> _run(
    String orderId,
    Future<void> Function() action, {
    String? conflictMessage,
  }) async {
    setState(() => _busyOrderId = orderId);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        // Refresh so a 409 "already taken" self-heals the list.
        ref.read(operatorProvider.notifier).load(silent: true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(conflictMessage ??
                apiErrorMessage(e, fallback: 'Action failed')),
            backgroundColor: AppColors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  // ── Presentation helpers ──────────────────────────────────────────────────
  (String, PezvoChipColor) _chip(OperatorOrder o) {
    switch (o.step) {
      case OperatorStep.startPickup:
        return ('NEW', PezvoChipColor.amber);
      case OperatorStep.goToPickup:
        return ('PICKUP', PezvoChipColor.teal);
      case OperatorStep.receiveAtFacility:
        return ('TO FACILITY', PezvoChipColor.blue);
      case OperatorStep.startProcessing:
        return ('RECEIVED', PezvoChipColor.blue);
      case OperatorStep.advanceStage:
        return (o.displayStatus.toUpperCase(), PezvoChipColor.grey);
      case OperatorStep.takeForDelivery:
        return ('READY', PezvoChipColor.green);
      case OperatorStep.deliver:
        return ('OUT FOR DELIVERY', PezvoChipColor.purple);
      case OperatorStep.none:
        return (o.displayStatus.toUpperCase(), PezvoChipColor.grey);
    }
  }

  (String?, Color, IconData) _action(OperatorStep step) {
    switch (step) {
      case OperatorStep.startPickup:
        return ('Start pickup', AppColors.primary, Icons.play_arrow);
      case OperatorStep.goToPickup:
        return ('Navigate / Arrived', AppColors.primary, Icons.navigation);
      case OperatorStep.receiveAtFacility:
        return (
          'Receive at facility',
          PezvoTokens.blue,
          Icons.warehouse_outlined
        );
      case OperatorStep.startProcessing:
        return ('Start processing', AppColors.primary, Icons.fact_check_outlined);
      case OperatorStep.advanceStage:
        return ('Advance stage', AppColors.amber, Icons.arrow_forward);
      case OperatorStep.takeForDelivery:
        return ('Take for delivery', AppColors.green, Icons.local_shipping);
      case OperatorStep.deliver:
        return ('Collect & deliver', AppColors.purple, Icons.check_circle);
      case OperatorStep.none:
        return (null, AppColors.textHint, Icons.hourglass_empty);
    }
  }

  Widget _empty() => Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox_outlined,
                  size: 60, color: PezvoTokens.textHint.withValues(alpha: .6)),
              const SizedBox(height: 14),
              const Text(
                'No active orders',
                style: TextStyle(
                  fontSize: 13,
                  color: PezvoTokens.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Pull down to refresh',
                style: TextStyle(fontSize: 11, color: PezvoTokens.textHint),
              ),
            ],
          ),
        ),
      );

  Widget _error(String message) => Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: PezvoTokens.red, size: 44),
              const SizedBox(height: 10),
              Text(
                message,
                style: const TextStyle(
                    color: PezvoTokens.textSecondary, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              BtnPrimary(
                label: 'Retry',
                onPressed: () => ref.read(operatorProvider.notifier).load(),
              ),
            ],
          ),
        ),
      );
}
