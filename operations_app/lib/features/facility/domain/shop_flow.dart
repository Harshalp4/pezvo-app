// Shop board rules: which column an order sits in, the ONE next action staff
// take on it, and when it was promised back to the customer.
//
// Mapped onto the real API states only (api Domain/Enums/OrderStatus.cs plus
// the facility sub-stage the API sends as the wire status):
//   Pending / Confirmed / RiderAssigned / PickupInProgress / PickedUp (not yet
//     handed over)                                   -> Incoming (no action)
//   PickedUp, handed over to the shop                -> Incoming: Check in
//   InProcess: AtFacility -> Washing -> Ironing      -> Cleaning: next stage
//   ReadyForDelivery (wire "Ready")                  -> Ready: Send for delivery
//   OutForDelivery                                   -> Out for delivery
//   Delivered                                        -> (shown under Out for delivery)

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';

enum ShopColumn { incoming, cleaning, ready, outForDelivery }

extension ShopColumnLabel on ShopColumn {
  String get label => switch (this) {
        ShopColumn.incoming => 'Incoming',
        ShopColumn.cleaning => 'Cleaning',
        ShopColumn.ready => 'Ready',
        ShopColumn.outForDelivery => 'Out for delivery',
      };
}

enum ShopActionKind {
  /// PATCH /facility/orders/{id}/status with [ShopAction.targetStatus].
  advance,

  /// Open the intake (check-in) screen.
  checkIn,

  /// Open the dispatch screen to pick a delivery rider.
  dispatch,

  /// Nothing for the shop to do right now.
  none,
}

class ShopAction {
  final ShopActionKind kind;
  final String label;

  /// Question for the confirm sheet, e.g. "Start washing #PZV-…?".
  final String confirmTitle;
  final String hint;
  final IconData icon;
  final Color color;
  final String? targetStatus;

  const ShopAction({
    required this.kind,
    required this.label,
    required this.confirmTitle,
    required this.hint,
    required this.icon,
    required this.color,
    this.targetStatus,
  });

  bool get hasAction => kind != ShopActionKind.none;
}

/// [handedOver] = true when the order came from the shop's "active" list
/// (rider already handed the bag over), false when it came from "incoming".
ShopAction shopNextAction(String wireStatus, {bool handedOver = true}) {
  switch (wireStatus) {
    case 'PickedUp':
      if (!handedOver) {
        return const ShopAction(
          kind: ShopActionKind.none,
          label: 'Rider on the way',
          confirmTitle: '',
          hint: 'The rider has the bag and is coming to the shop. '
              'Check it in when they hand it over.',
          icon: Icons.delivery_dining,
          color: PezvoTokens.purple,
        );
      }
      return const ShopAction(
        kind: ShopActionKind.checkIn,
        label: 'Check in bag',
        confirmTitle: 'Check in this bag?',
        hint: 'Count the items and confirm the bag is at the shop.',
        icon: Icons.fact_check_outlined,
        color: PezvoTokens.primary,
      );
    case 'InProcess':
      return const ShopAction(
        kind: ShopActionKind.advance,
        label: 'Mark at shop',
        confirmTitle: 'Mark as at the shop?',
        hint: 'Moves the order to "At shop", ready for washing.',
        icon: Icons.storefront_outlined,
        color: PezvoTokens.primary,
        targetStatus: 'AtFacility',
      );
    case 'AtFacility':
      return const ShopAction(
        kind: ShopActionKind.advance,
        label: 'Start washing',
        confirmTitle: 'Start washing?',
        hint: 'Moves the order to "Washing". The customer sees it live.',
        icon: Icons.local_laundry_service_outlined,
        color: PezvoTokens.blue,
        targetStatus: 'Washing',
      );
    case 'Washing':
      return const ShopAction(
        kind: ShopActionKind.advance,
        label: 'Move to ironing',
        confirmTitle: 'Move to ironing?',
        hint: 'Washing is done. Moves the order to "Ironing".',
        icon: Icons.iron_outlined,
        color: PezvoTokens.amber,
        targetStatus: 'Ironing',
      );
    case 'Ironing':
      return const ShopAction(
        kind: ShopActionKind.advance,
        label: 'Mark ready',
        confirmTitle: 'Mark as ready?',
        hint: 'Packed and labelled. The customer gets a "ready" message.',
        icon: Icons.inventory_2_outlined,
        color: PezvoTokens.green,
        targetStatus: 'Ready',
      );
    case 'Ready':
    case 'ReadyForDelivery':
      return const ShopAction(
        kind: ShopActionKind.dispatch,
        label: 'Send for delivery',
        confirmTitle: 'Send for delivery',
        hint: 'Choose a rider to take this order to the customer.',
        icon: Icons.send_outlined,
        color: PezvoTokens.green,
      );
    case 'OutForDelivery':
      return const ShopAction(
        kind: ShopActionKind.none,
        label: 'With delivery rider',
        confirmTitle: '',
        hint: 'A rider is taking this order to the customer.',
        icon: Icons.local_shipping_outlined,
        color: PezvoTokens.purple,
      );
    case 'Delivered':
      return const ShopAction(
        kind: ShopActionKind.none,
        label: 'Delivered',
        confirmTitle: '',
        hint: 'This order is done.',
        icon: Icons.task_alt,
        color: PezvoTokens.green,
      );
    case 'Cancelled':
      return const ShopAction(
        kind: ShopActionKind.none,
        label: 'Cancelled',
        confirmTitle: '',
        hint: 'This order was cancelled.',
        icon: Icons.block,
        color: PezvoTokens.red,
      );
    default: // Pending / Confirmed / RiderAssigned / PickupInProgress
      return const ShopAction(
        kind: ShopActionKind.none,
        label: 'Waiting for pickup',
        confirmTitle: '',
        hint: 'Not picked up yet. Nothing to do until the rider brings it in.',
        icon: Icons.schedule,
        color: PezvoTokens.amber,
      );
  }
}

/// Plain-English name of a wire status.
String shopStatusLabel(String wireStatus) => switch (wireStatus) {
      'Pending' || 'Confirmed' => 'Waiting for rider',
      'RiderAssigned' => 'Rider assigned',
      'PickupInProgress' => 'Rider at customer',
      'PickedUp' => 'Picked up',
      'InProcess' || 'AtFacility' => 'At shop',
      'Washing' => 'Washing',
      'Ironing' => 'Ironing',
      'Ready' || 'ReadyForDelivery' => 'Ready',
      'OutForDelivery' => 'Out for delivery',
      'Delivered' => 'Delivered',
      'Cancelled' => 'Cancelled',
      _ => wireStatus,
    };

// ── Promised time ──────────────────────────────────────────────────────────

class TurnaroundHours {
  final int standard;
  final int express;
  const TurnaroundHours({this.standard = 48, this.express = 24});
}

/// delivery_hours_standard / delivery_hours_express from the public
/// /api/config. Falls back to 48h / 24h if the call fails.
final turnaroundHoursProvider = FutureProvider<TurnaroundHours>((ref) async {
  final Dio dio = ref.watch(dioProvider);
  try {
    final res = await dio.get('/api/config');
    final data = res.data is Map ? (res.data as Map)['data'] : null;
    if (data is! Map) return const TurnaroundHours();
    int read(String key, int fallback) =>
        int.tryParse('${data[key] ?? ''}') ?? fallback;
    return TurnaroundHours(
      standard: read('delivery_hours_standard', 48),
      express: read('delivery_hours_express', 24),
    );
  } catch (_) {
    return const TurnaroundHours();
  }
});

/// When the order was promised back: pickup time + the care level's
/// turnaround hours when the order has one, else standard/express hours.
/// Null before pickup (pickup lateness is shown separately) or when the API
/// didn't send timestamps.
DateTime? promisedBy(FacilityOrderModel o, TurnaroundHours h) {
  final base = o.pickupCompletedAt ?? o.facilityReceivedAt;
  if (base == null) return null;
  final careHours = o.careTurnaroundHours;
  final hours = careHours != null && careHours > 0
      ? careHours
      : (o.isExpressDelivery ? h.express : h.standard);
  return base.add(Duration(hours: hours));
}

bool _finished(FacilityOrderModel o) =>
    o.status == 'Delivered' || o.status == 'Cancelled';

/// Past the promised time and not delivered yet.
bool isPastPromise(FacilityOrderModel o, TurnaroundHours h, [DateTime? now]) {
  final p = promisedBy(o, h);
  if (p == null || _finished(o)) return false;
  return (now ?? DateTime.now()).isAfter(p);
}

/// Promised by the end of today (includes already-late orders).
bool isDueToday(FacilityOrderModel o, TurnaroundHours h, [DateTime? now]) {
  final p = promisedBy(o, h);
  if (p == null || _finished(o)) return false;
  final n = now ?? DateTime.now();
  final endOfToday = DateTime(n.year, n.month, n.day).add(const Duration(days: 1));
  return p.isBefore(endOfToday);
}

/// "2h 15m" / "3d 4h" style duration for late / due labels.
String shortDuration(Duration d) {
  final m = d.inMinutes.abs();
  if (m < 60) return '${m}m';
  final hours = m ~/ 60;
  if (hours < 24) {
    final rem = m % 60;
    return rem == 0 ? '${hours}h' : '${hours}h ${rem}m';
  }
  final days = hours ~/ 24;
  final remH = hours % 24;
  return remH == 0 ? '${days}d' : '${days}d ${remH}h';
}
