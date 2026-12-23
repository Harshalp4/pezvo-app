import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';
import 'package:pezvo_operations/core/services/alarm_quiet_hours.dart';
import 'package:pezvo_operations/core/alarms/order_alarm.dart';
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
import 'package:pezvo_operations/core/widgets/daily_alarm_check_card.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/services/battery_exemption.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/services/signalr_service.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/incoming_alert_screen.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/operator/domain/ops_alerts.dart';
import 'package:pezvo_operations/features/operator/presentation/widgets/ops_alerts_sheet.dart';
import 'package:pezvo_operations/features/operator/presentation/widgets/ops_filters.dart';
import 'package:pezvo_operations/features/operator/presentation/providers/operator_provider.dart';

class OperatorDashboardScreen extends ConsumerStatefulWidget {
  const OperatorDashboardScreen({super.key});

  @override
  ConsumerState<OperatorDashboardScreen> createState() =>
      _OperatorDashboardScreenState();
}

class _OperatorDashboardScreenState
    extends ConsumerState<OperatorDashboardScreen>
    with WidgetsBindingObserver {
  SignalRService? _signalRService;

  // Unread new-job alerts, shown as a badge on the app-bar bell. Cleared when
  // the operator taps the bell.
  final ValueNotifier<int> _unreadCount = ValueNotifier<int>(0);

  // orderId currently mid-action, so we can show a spinner on that one card
  // and block double taps.
  String? _busyOrderId;

  // Status filter tab. One of: 'All', 'Pickup', 'Facility', 'Delivery'.
  String _filter = 'All';

  // List order: newest booking first (default), or by pickup time for
  // planning the route.
  bool _byPickupTime = false;

  // Search + filter sheet, on top of the stage tabs.
  OpsFilters _filters = const OpsFilters();
  final _searchCtrl = TextEditingController();

  // Bell: pushes kept on the phone + alerts worked out from live orders.
  AlertInbox _inbox = const AlertInbox([], {});
  Timer? _alertTimer;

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
    _reloadInbox();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) BatteryExemption.askIfNeeded(context);
    });
    // Re-check every minute: "pickup in 15 min" and "overdue" become true
    // with time, not only when the list changes.
    _alertTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _checkReminders(),
    );
  }

  Future<void> _reloadInbox() async {
    final inbox = await AlertInbox.load();
    if (mounted) setState(() => _inbox = inbox);
  }

  /// Rings the phone once when a pickup is 15 min away, its window opens, or
  /// it goes overdue (and once for an urgent job nobody has taken).
  Future<void> _checkReminders() async {
    if (!mounted) return;
    setState(() {}); // refresh "in 12 min" / "overdue by" text
    final orders = ref.read(operatorProvider).orders;
    final live = liveAlerts(orders);
    final testMode = await AlarmQuietStore.testOrderMode();
    for (final a in live) {
      // The order's own alarm: Off = no reminder, Silent = shown quietly.
      final order = orders.where((o) => o.orderId == a.orderId).firstOrNull;
      final alarm = order?.alarm.effective(testMode) ?? OrderAlarm.ring;
      if (alarm == OrderAlarm.off) continue;
      if (a.level == AlertLevel.info) continue;
      final soonButNotYet =
          a.id.startsWith('soon:') &&
          !a.title.contains(RegExp(r'in (1[0-5]|[1-9]) min'));
      if (soonButNotYet) continue; // only ring inside the last 15 minutes
      if (await AlertInbox.firstTime(a.id)) {
        LocalNotificationsService.instance.showJobAlert(
          isUrgent: a.level == AlertLevel.critical,
          title: a.title,
          body: a.body,
          orderId: a.orderId,
          forceQuiet: alarm == OrderAlarm.silent,
        );
      }
    }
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
      // Alarm off for this order (set by the shop / a test order): the list
      // refresh above is all; no alert, no inbox entry.
      if (orderAlarmFrom(notification['alarmMode']) == OrderAlarm.off) return;
      final urgent =
          notification['urgent'] == true || notification['urgent'] == 'true';
      final area = notification['area'] as String?;
      final orderNumber = notification['orderNumber'] as String?;
      final orderId = notification['orderId'] as String?;
      // Full lines (who / when / what). Quiet hours: posted silently.
      final rang = LocalNotificationsService.instance
          .showJobAlertFromData({...notification, 'type': 'NewJob'});
      _unreadCount.value = _unreadCount.value + 1;
      AlertInbox.add(
        OpsAlert(
          id: 'push:${orderId ?? orderNumber}:${DateTime.now().millisecondsSinceEpoch}',
          level: urgent ? AlertLevel.critical : AlertLevel.info,
          title: urgent ? 'Urgent pickup booked' : 'New pickup booked',
          body: [
            if (orderNumber != null) '#$orderNumber',
            if (area != null) area,
          ].join(' · '),
          orderId: orderId,
          orderNumber: orderNumber,
          time: DateTime.now(),
        ),
      ).then((_) => _reloadInbox());
      // Urgent: take over with the incoming-call alert (it owns the looping
      // siren + can only be cleared by a button) — unless it's quiet hours.
      rang.then((ok) {
        if (urgent && ok && mounted) {
          context.push('/alert',
              extra: IncomingAlertArgs.fromData(notification, urgent: true));
        }
      });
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
    _alertTimer?.cancel();
    _searchCtrl.dispose();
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
    final filtered =
        (_filter == 'All'
              ? [...orders]
              : orders.where((o) => _bucketOf(o) == _filter).toList())
          ..retainWhere((o) => _filters.matches(o))
          ..sort(_compare);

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
        label: const Text(
          'Counter order',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: PhoneColumn(
        child: RefreshIndicator(
          color: PezvoTokens.primary,
          onRefresh: () => ref.read(operatorProvider.notifier).load(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 80),
            children: [
              const DailyAlarmCheckCard(accountRoute: '/operator/account'),
              if (orders.isNotEmpty) _statusTabs(orders),
              if (orders.isNotEmpty) _searchBar(orders),
              if (orders.isNotEmpty) _sortBar(filtered.length),
              if (state.isLoading && orders.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: PezvoTokens.primary,
                    ),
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
                      _filters.activeCount > 0 || _filters.search.isNotEmpty
                          ? 'No orders match these filters.'
                          : 'No orders in "$_filter" right now.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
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
                        horizontal: 6,
                        vertical: 1,
                      ),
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
                            'All access',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('open-lookup'),
                      icon: const Icon(
                        Icons.manage_search,
                        color: PezvoTokens.primary,
                        size: 26,
                      ),
                      tooltip: 'Scan lookup',
                      onPressed: () => context.push('/lookup'),
                    ),
                    // Bell: what needs action now + recent pushes.
                    _bell(),
                    IconButton(
                      icon: Icon(
                        Icons.person_outline,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      tooltip: 'Account',
                      onPressed: () => context.push('/operator/account'),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.logout,
                        color: AppColors.textHint,
                        size: 18,
                      ),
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
  Widget _bell() {
    final live = liveAlerts(ref.watch(operatorProvider).orders);
    final critical = live.any((a) => a.level == AlertLevel.critical);
    final unreadLive = live
        .where(
          (a) => a.level != AlertLevel.info && !_inbox.readIds.contains(a.id),
        )
        .length;
    final unreadPush = _inbox.items
        .where((a) => !_inbox.readIds.contains(a.id))
        .length;
    final count = unreadLive + unreadPush;
    final color = critical ? AppColors.red : AppColors.primary;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: Icon(
            count > 0
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            color: color,
            size: 23,
          ),
          tooltip: count > 0 ? '$count new alerts' : 'Alerts',
          onPressed: () async {
            UrgentAlarmService.instance.stop();
            _unreadCount.value = 0;
            final picked = await showOpsAlertsSheet(
              context,
              live: live,
              inbox: _inbox,
            );
            await AlertInbox.markRead([
              ...live.map((a) => a.id),
              ..._inbox.items.map((a) => a.id),
            ]);
            await _reloadInbox();
            if (picked != null && mounted) {
              // Jump to that order: search for it across all stages.
              _searchCtrl.text = picked;
              setState(() {
                _filter = 'All';
                _filters = OpsFilters(search: picked);
              });
            }
          },
        ),
        if (count > 0)
          Positioned(
            right: 4,
            top: 4,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                constraints: const BoxConstraints(minWidth: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  count > 99 ? '99+' : '$count',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _searchBar(List<OperatorOrder> orders) {
    final n = _filters.activeCount;
    final overdue = orders.where((o) => o.isPickupOverdue).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) =>
                        setState(() => _filters = _filters.copyWith(search: v)),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search order, name, phone, area',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _filters.search.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(
                                  () =>
                                      _filters = _filters.copyWith(search: ''),
                                );
                              },
                            ),
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppColors.border),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final next = await showOpsFilterSheet(
                      context,
                      current: _filters,
                      orders: orders,
                    );
                    if (next != null && mounted)
                      setState(() => _filters = next);
                  },
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: Text(
                    n == 0 ? 'Filter' : 'Filter · $n',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: n == 0
                        ? AppColors.textPrimary
                        : Colors.white,
                    backgroundColor: n == 0
                        ? AppColors.surface
                        : AppColors.primary,
                    side: BorderSide(
                      color: n == 0 ? AppColors.border : AppColors.primary,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          // One-tap shortcut to the jobs that are already late.
          if (overdue > 0 && _filters.when != WhenFilter.overdue)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                color: AppColors.red.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() {
                    _filter = 'All';
                    _filters = _filters.copyWith(when: WhenFilter.overdue);
                  }),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.red,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$overdue pickup${overdue == 1 ? ' is' : 's are'} overdue',
                            style: TextStyle(
                              color: AppColors.red,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          'Show',
                          style: TextStyle(
                            color: AppColors.red,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: AppColors.red),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Urgent ASAP pickups always lead. Then either the newest booking first,
  // or (pickup-time mode) overdue → earliest slot → no slot.
  int _compare(OperatorOrder a, OperatorOrder b) {
    // Express first, then Premium, then the chosen order.
    final care = careKindRank(a.careKind).compareTo(careKindRank(b.careKind));
    if (care != 0) return care;
    final urgent = (b.isUrgent ? 1 : 0) - (a.isUrgent ? 1 : 0);
    if (urgent != 0) return urgent;
    if (_byPickupTime) {
      final ap = a.pickupFrom, bp = b.pickupFrom;
      if (ap != null && bp != null && ap != bp) return ap.compareTo(bp);
      if (ap != null && bp == null) return -1;
      if (ap == null && bp != null) return 1;
    }
    final an = a.newestKey, bn = b.newestKey;
    if (an != null && bn != null && an != bn) return bn.compareTo(an);
    if (an != null && bn == null) return -1;
    if (an == null && bn != null) return 1;
    return b.orderNumber.compareTo(a.orderNumber);
  }

  Widget _sortBar(int count) {
    Widget option(String label, bool selected, VoidCallback onTap) => Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.primary.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 10, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$count order${count == 1 ? '' : 's'}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Icon(Icons.sort_rounded, size: 16, color: AppColors.textHint),
          const SizedBox(width: 4),
          option(
            'Newest',
            !_byPickupTime,
            () => setState(() => _byPickupTime = false),
          ),
          option(
            'Pickup time',
            _byPickupTime,
            () => setState(() => _byPickupTime = true),
          ),
        ],
      ),
    );
  }

  static final _dayFmt = DateFormat('dd MMM');
  static final _timeFmt = DateFormat('h:mm a');

  String _day(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = that.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
    return '${DateFormat('EEE').format(d)} ${_dayFmt.format(d)}';
  }

  String _hour(DateTime d) => DateFormat(
    d.minute == 0 ? 'h a' : 'h:mm a',
  ).format(d).replaceAll(' ', ' ');

  /// The big "when" line: what the person on this job must plan around.
  (String, Color, IconData) _when(OperatorOrder o) {
    if (o.isPickupStage) {
      if (o.isUrgent && o.pickupFrom == null) {
        return ('ASAP · urgent pickup', AppColors.red, Icons.bolt_rounded);
      }
      if (o.pickupFrom != null && o.pickupTo != null) {
        final slot =
            '${_day(o.pickupFrom!)}, ${_hour(o.pickupFrom!)}–${_hour(o.pickupTo!)}';
        if (o.isPickupOverdue) {
          return (
            'Overdue · pickup was $slot',
            AppColors.red,
            Icons.warning_amber_rounded,
          );
        }
        return ('Pickup $slot', AppColors.primary, Icons.schedule_rounded);
      }
      if (o.pickupSlot != null && o.pickupSlot!.isNotEmpty) {
        return (
          'Pickup ${o.pickupSlot}',
          AppColors.primary,
          Icons.schedule_rounded,
        );
      }
      return (
        'No pickup time set · call customer',
        AppColors.amber,
        Icons.help_outline_rounded,
      );
    }
    if (o.step == OperatorStep.deliver) {
      return (
        o.deliverySlot != null
            ? 'Out for delivery · ${o.deliverySlot!.fullLabel(DateTime.now())}'
            : 'Out for delivery',
        AppColors.purple,
        Icons.local_shipping_outlined,
      );
    }
    if (o.step == OperatorStep.receiveAtFacility) {
      return (
        'Picked up · bring to facility',
        PezvoTokens.blue,
        Icons.inventory_2_outlined,
      );
    }
    if (o.step == OperatorStep.takeForDelivery) {
      return (
        o.deliverySlot != null
            ? 'Ready · deliver ${o.deliverySlot!.fullLabel(DateTime.now())}'
            : 'Ready · take out for delivery',
        AppColors.green,
        Icons.check_circle_outline_rounded,
      );
    }
    if (o.updatedAt != null) {
      return (
        '${_human(o.displayStatus)} since ${_day(o.updatedAt!)}, ${_timeFmt.format(o.updatedAt!)}',
        AppColors.textSecondary,
        Icons.history_rounded,
      );
    }
    return (
      _human(o.displayStatus),
      AppColors.textSecondary,
      Icons.info_outline_rounded,
    );
  }

  /// "PickedUp" → "Picked up", "ReadyForDelivery" → "Ready for delivery".
  String _human(String status) {
    final words = status
        .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ')
        .toLowerCase();
    return words.isEmpty ? status : words[0].toUpperCase() + words.substring(1);
  }

  Widget _orderCard(OperatorOrder o) {
    final busy = _busyOrderId == o.orderId;
    final (chipLabel, chipColor) = _chip(o);
    final (whenText, whenColor, whenIcon) = _when(o);
    // Call / Map only matter at the customer's door (pickup or delivery).
    final atDoor = o.isPickupStage || o.step == OperatorStep.deliver;
    final hasPhone = atDoor && o.phone != null && o.phone!.isNotEmpty;
    final hasAddress = o.addressLine != null && o.addressLine!.isNotEmpty;
    final canMap = atDoor && hasAddress;
    final name = o.customerName.trim().isEmpty
        ? 'Customer'
        : o.customerName.trim();
    final meta = [
      '${o.garmentCount} item${o.garmentCount == 1 ? '' : 's'}',
      if (o.services != null && o.services!.isNotEmpty) o.services!,
    ].join(' · ');

    return PezvoCard(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      border: CareKindColors.border(o.careKind),
      background: CareKindColors.tint(o.careKind),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Order number + stage chips.
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${o.orderNumber}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .2,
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
            ],
          ),
          // Same ★ PREMIUM / EXPRESS look as rider jobs and the shop board.
          if (o.careKind != CareKind.regular) ...[
            const SizedBox(height: 8),
            CareKindChip(kind: o.careKind),
            CareKindLines(
              kind: o.careKind,
              cueFor: o.step == OperatorStep.deliver
                  ? CareCueFor.riderDelivery
                  : (o.isPickupStage ? CareCueFor.riderPickup : CareCueFor.shop),
              premiumCount: o.premiumItemCount,
              totalCount: o.totalItemCount,
            ),
          ],
          // TEST chip + "Alarm off · by X · reason".
          OrderAlarmTagsRow(tags: o.alarm),
          const SizedBox(height: 10),

          // When — the line that decides the day's plan.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: whenColor.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(whenIcon, size: 18, color: whenColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    whenText,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: whenColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Who and what.
          Text(
            name,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            meta,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (hasAddress)
            _infoRow(Icons.location_on_outlined, o.addressLine!, maxLines: 3),
          if (o.instructions != null && o.instructions!.trim().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.sticky_note_2_outlined,
                    size: 15,
                    color: AppColors.amber,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      o.instructions!.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Booked time + money at the door.
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (o.bookedAt != null)
                  Text(
                    'Booked ${_day(o.bookedAt!)}, ${_timeFmt.format(o.bookedAt!)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textHint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (o.amountToCollect != null && o.step == OperatorStep.deliver)
                  Text(
                    'Collect ₹${o.amountToCollect!.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.green,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Call + Map, then the one next step.
          if (hasPhone || canMap) ...[
            Row(
              children: [
                if (hasPhone)
                  Expanded(
                    child: _quickButton(
                      Icons.call_rounded,
                      'Call',
                      () => _call(o.phone!),
                    ),
                  ),
                if (hasPhone && canMap) const SizedBox(width: 8),
                if (canMap)
                  Expanded(
                    child: _quickButton(
                      Icons.map_outlined,
                      'Map',
                      () => _openMap(o),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          _actionButton(o, busy),
        ],
      ),
    );
  }

  Widget _quickButton(
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => SizedBox(
    height: 44,
    child: OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );

  Future<void> _openMap(OperatorOrder o) async {
    final uri = (o.latitude != null && o.longitude != null)
        ? Uri.parse(
            'https://www.google.com/maps/dir/?api=1&destination=${o.latitude},${o.longitude}',
          )
        : Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(o.addressLine ?? '')}',
          );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Widget _infoRow(
    IconData icon,
    String text, {
    VoidCallback? onTap,
    int maxLines = 1,
    bool highlight = false,
  }) {
    final row = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 15,
            color: highlight ? AppColors.primary : AppColors.textHint,
          ),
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
          if (onTap != null)
            Icon(Icons.call, size: 15, color: AppColors.primary),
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
                  strokeWidth: 2,
                  color: Colors.white,
                ),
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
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
            content: Text(
              conflictMessage ?? apiErrorMessage(e, fallback: 'Action failed'),
            ),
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
          Icons.warehouse_outlined,
        );
      case OperatorStep.startProcessing:
        return (
          'Start processing',
          AppColors.primary,
          Icons.fact_check_outlined,
        );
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
          Icon(
            Icons.inbox_outlined,
            size: 60,
            color: PezvoTokens.textHint.withValues(alpha: .6),
          ),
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
              color: PezvoTokens.textSecondary,
              fontSize: 12,
            ),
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
