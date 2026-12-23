// Incoming-call-style full-screen alert for a new/urgent pickup. Takes over the
// whole screen, loops the siren + vibrates, and can ONLY be dismissed by the
// rider tapping a button ("On the way" / "Dismiss") — so we know they saw it.
// Wakes the app even when closed/locked via the Android full-screen intent.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/router/app_router.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';

class IncomingAlertArgs {
  final String? orderId;
  final String? orderNumber;
  final String? area;
  final String? address; // full pickup address (where to go)
  final int? itemCount; // number of garments (what to expect)
  final bool urgent;
  // "regular" | "premium" | "express" (null on older pushes).
  final String? careKind;
  // Alarm self-test (fake order): buttons just go home.
  final bool isTest;
  // Who / when / what (newer pushes; null on older ones).
  final String? customerFirstName;
  final String? slotLabel; // "Today 2–4 PM" / "As soon as possible"
  final String? serviceSummary; // "Dry clean, Ironing"
  final String? amount; // "₹1,250"
  // Opened from a quiet-hours alert: show it, but don't start the siren.
  final bool quiet;
  // A test order (TEST chip). Not the alarm self-test ([isTest]).
  final bool isTestOrder;
  const IncomingAlertArgs({
    this.orderId,
    this.orderNumber,
    this.area,
    this.address,
    this.itemCount,
    this.urgent = true,
    this.careKind,
    this.isTest = false,
    this.customerFirstName,
    this.slotLabel,
    this.serviceSummary,
    this.amount,
    this.quiet = false,
    this.isTestOrder = false,
  });

  /// From a push / SignalR / notification-payload map (string or typed values).
  factory IncomingAlertArgs.fromData(Map<dynamic, dynamic> d, {bool? urgent, bool isTest = false}) {
    String? str(String k) {
      final v = d[k]?.toString().trim();
      return v == null || v.isEmpty ? null : v;
    }

    final u = d['urgent'];
    return IncomingAlertArgs(
      orderId: str('orderId'),
      orderNumber: str('orderNumber'),
      area: str('area'),
      address: str('address'),
      itemCount: int.tryParse(d['itemCount']?.toString() ?? ''),
      urgent: urgent ?? (u == true || u == 'true'),
      careKind: str('careKind'),
      isTest: isTest,
      customerFirstName: str('customerFirstName'),
      slotLabel: str('slotLabel'),
      serviceSummary: str('serviceSummary'),
      amount: str('amount'),
      // A Silent order (or test order on silent) never starts the siren.
      quiet: d['quiet'] == true || d['quiet'] == 'true' || orderAlarmFrom(d['alarmMode']) != OrderAlarm.ring,
      isTestOrder: isTestOrderFlag(d['isTest']),
    );
  }
}

class IncomingAlertScreen extends ConsumerStatefulWidget {
  final IncomingAlertArgs args;
  const IncomingAlertScreen({super.key, required this.args});

  @override
  ConsumerState<IncomingAlertScreen> createState() => _IncomingAlertScreenState();
}

class _IncomingAlertScreenState extends ConsumerState<IncomingAlertScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
    // Ring until the rider acts (siren + vibration loop, with a safety cap).
    // Not when opened from a quiet-hours alert (they tapped it; no noise).
    if (!widget.args.quiet) UrgentAlarmService.instance.start();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _stopAndClose() {
    UrgentAlarmService.instance.stop();
    // Clear the sticky incoming-call notification now that it's acknowledged.
    LocalNotificationsService.instance.cancelJobAlert(widget.args.orderId);
  }

  void _onTheWay() {
    _stopAndClose();
    final auth = ref.read(authProvider);
    if (widget.args.isTest) {
      context.go(homeRouteForRole(auth.role));
      return;
    }
    // Route to the pickup pool so the rider/operator can grab/start it.
    if (auth.isOperator) {
      context.go('/operator/dashboard');
    } else {
      context.go('/rider/dashboard');
    }
  }

  /// The order's alarm was stopped: silence this phone and leave the alert.
  void _closeAfterStop() {
    _stopAndClose();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      final auth = ref.read(authProvider);
      context.go(auth.isOperator ? '/operator/dashboard' : '/rider/dashboard');
    }
  }

  Future<void> _dismiss() async {
    // Confirm so an urgent job isn't lost to an accidental tap. The siren keeps
    // ringing behind the dialog until they actually confirm.
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF03222A),
        title: const Text('Dismiss this pickup?',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        content: Text(
          'It will stay in the pickup pool for someone else to take. You can still grab it from your dashboard.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Keep alert',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Dismiss',
                style: TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    _stopAndClose();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      final auth = ref.read(authProvider);
      context.go(auth.isOperator ? '/operator/dashboard' : '/rider/dashboard');
    }
  }

  Widget _alertInfoRow(IconData icon, String text, Color accent, {bool big = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: big ? 22 : 18, color: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
                color: Colors.white,
                fontSize: big ? 19 : 16,
                fontWeight: big ? FontWeight.w800 : FontWeight.w600,
                height: 1.35),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final urgent = widget.args.urgent;
    final care = parseCareKind(widget.args.careKind) ?? CareKind.regular;
    final accent = care == CareKind.express
        ? CareKindColors.orange
        : care == CareKind.premium
            ? CareKindColors.gold
            : (urgent ? const Color(0xFFEF4444) : AppColors.primary);
    final title = widget.args.isTest
        ? 'Test alarm'
        : switch (care) {
            CareKind.express => '⚡ EXPRESS pickup',
            CareKind.premium => '★ PREMIUM pickup',
            CareKind.regular => urgent ? '⚡ URGENT pickup' : 'New pickup',
          };
    final area = widget.args.area;
    final orderNo = widget.args.orderNumber;
    // Prefer the full address; fall back to the area/locality.
    final where = (widget.args.address != null && widget.args.address!.isNotEmpty)
        ? widget.args.address!
        : (area ?? '');
    final items = widget.args.itemCount ?? 0;
    final name = widget.args.customerFirstName;
    final who = [
      if (name != null && name.isNotEmpty) name,
      if (area != null && area.isNotEmpty && area != where) area,
    ].join(', ');
    final slot = widget.args.slotLabel ?? (urgent ? 'As soon as possible' : null);
    final what = [
      if (items > 0) '$items ${items == 1 ? 'item' : 'items'}',
      if ((widget.args.serviceSummary ?? '').isNotEmpty) widget.args.serviceSummary!,
      if ((widget.args.amount ?? '').isNotEmpty) widget.args.amount!,
    ].join(' · ');
    // Biggest first: when, then who, where, what.
    final rows = <Widget>[
      if (slot != null && slot.isNotEmpty)
        _alertInfoRow(Icons.schedule_rounded, 'Pickup: $slot', accent, big: true),
      if (who.isNotEmpty) _alertInfoRow(Icons.person_rounded, who, accent),
      if (where.isNotEmpty) _alertInfoRow(Icons.location_on_rounded, where, accent),
      if (what.isNotEmpty) _alertInfoRow(Icons.checkroom_rounded, what, accent),
      if (care != CareKind.regular)
        _alertInfoRow(Icons.info_outline_rounded, careHandlingCue(care, CareCueFor.riderPickup)!, accent),
      if (orderNo != null && orderNo.isNotEmpty)
        _alertInfoRow(Icons.receipt_long_rounded, 'Order #$orderNo', accent),
    ];

    return PopScope(
      canPop: false, // can't back out — must choose a button
      child: Scaffold(
        backgroundColor: const Color(0xFF01161B),
        body: SafeArea(
          // Scrolls on small phones / landscape tablets so the buttons stay
          // reachable when the alert has many lines.
          child: LayoutBuilder(builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                const Spacer(flex: 2),
                // Pulsing ring + icon
                ScaleTransition(
                  scale: Tween(begin: 0.94, end: 1.08).animate(
                    CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                  ),
                  child: Container(
                    width: 128,
                    height: 128,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: 0.15),
                      border: Border.all(color: accent, width: 2),
                      boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 40, spreadRadius: 4)],
                    ),
                    child: Icon(urgent ? Icons.bolt_rounded : Icons.local_shipping_rounded, color: accent, size: 60),
                  ),
                ),
                const SizedBox(height: 34),
                if (widget.args.isTestOrder) ...[
                  const OrderTestChip(onDark: true),
                  const SizedBox(height: 10),
                ],
                if (care != CareKind.regular) ...[
                  CareKindChip(kind: care, large: true),
                  const SizedBox(height: 10),
                ],
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  urgent
                      ? 'Respond before someone else does'
                      : 'A new pickup is ready',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 14),
                ),
                const SizedBox(height: 20),
                // At-a-glance detail card: where to go + what to expect.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        rows[i],
                      ],
                    ],
                  ),
                ),
                const Spacer(flex: 3),
                // Primary action — stops the siren, we know they saw it.
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _onTheWay,
                    icon: const Icon(Icons.two_wheeler_rounded),
                    label: const Text('On the way'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                ),
                // Stop the alarm for this order on every phone (Silent / Off).
                // Only with the alarms.stop_order permission.
                if (!widget.args.isTest && (widget.args.orderId ?? '').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: StopOrderAlarmButton(
                      orderId: widget.args.orderId!,
                      orderNumber: widget.args.orderNumber,
                      onDark: true,
                      onChanged: (_) => _closeAfterStop(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _dismiss,
                  child: Text('Dismiss', style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 15)),
                ),
                const SizedBox(height: 8),
              ],
            ),
          )),
            ),
          )),
        ),
      ),
    );
  }
}
