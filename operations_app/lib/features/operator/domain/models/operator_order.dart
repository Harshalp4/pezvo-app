import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

/// Compose a single-line pickup address from the address parts.
String? _composeAddress(AddressModel? a) {
  if (a == null) return null;
  final parts = [
    a.addressLine1,
    if (a.addressLine2 != null && a.addressLine2!.isNotEmpty) a.addressLine2,
    if (a.city != null && a.city!.isNotEmpty) a.city,
    if (a.pincode != null && a.pincode!.isNotEmpty) a.pincode,
  ].where((p) => p != null && p.trim().isNotEmpty).toList();
  return parts.isEmpty ? null : parts.join(', ');
}

DateTime? _slotTime(String? date, String? hhmm) {
  if (date == null || hhmm == null) return null;
  return DateTime.tryParse('${date}T$hhmm:00'); // local time
}

/// The single primary action an operator card exposes to advance an order to
/// the next step in the lifecycle. Exactly one is surfaced per card.
enum OperatorStep {
  /// Unassigned pickup order — grab it (POST self-assign). Needs [orderId].
  startPickup,

  /// Assigned pickup, pre-arrival — run the existing pickup door flow
  /// (navigate → arrived → photos → count → confirm). Needs [assignmentId].
  goToPickup,

  /// Bag is picked up and in transit — receive it at the facility
  /// (POST receive-direct, skips drop-OTP). Needs [orderId].
  receiveAtFacility,

  /// Received at facility, pre-intake — start processing / intake. [orderId].
  startProcessing,

  /// In process — advance the facility stage (Washing / Ironing / Ready)
  /// via the existing status update screen. Needs [orderId].
  advanceStage,

  /// Ready for delivery — take it out yourself (POST self-deliver). [orderId].
  takeForDelivery,

  /// Out for delivery — run the existing delivery door flow (OTP + COD).
  /// Needs [assignmentId].
  deliver,

  /// Nothing actionable right now (waiting on something external). No button.
  none,
}

/// A unified, source-agnostic view of one active order for the operator
/// dashboard. It is built either from a rider [AssignmentModel] (pickup /
/// delivery legs) or a facility [FacilityOrderModel] (on-floor legs), and it
/// resolves to exactly one [OperatorStep] so a single "next step" button can
/// drive it forward.
class OperatorOrder {
  final String orderId;
  // TEST chip + the order's own alarm (Normal / Silent / Off).
  final OrderAlarmTags alarm;
  final String orderNumber;
  final String customerName;
  final int garmentCount;

  /// The rider assignment id, when this order is on a pickup or delivery leg.
  /// Null while the order sits on the facility floor.
  final String? assignmentId;

  /// Raw order status (e.g. Pending / PickedUp / InProcess / ReadyForDelivery /
  /// OutForDelivery) as reported by the source.
  final String orderStatus;

  /// Sub-stage when InProcess (AtFacility / Washing / Ironing / Ready), else
  /// null. Used only for display + to pick the advance-stage label.
  final String? facilityStage;

  final bool isExpressDelivery;
  final bool isUrgent;
  // Care level ("regular" | "premium" | "express"); null on older orders.
  final String? careLevelCode;
  // Whole-order care look (Regular / Premium / Express) + "N of M premium".
  final CareKind careKind;
  final int premiumItemCount;
  final int totalItemCount;
  // Operational details surfaced on the dashboard card (available for pickup-
  // stage orders; null once on the facility floor).
  final String? pickupSlot; // e.g. "Today · 2–4 PM"
  final OpsSlot? deliverySlot; // agreed delivery time (null = not set)
  final String? area; // locality / city
  final String? addressLine; // full pickup address
  final String? phone; // customer phone (tap to call)
  final OperatorStep step;

  // Practical details for the person at the door / on the floor.
  final DateTime? bookedAt; // when the customer booked
  final DateTime? pickupFrom; // pickup slot start (local)
  final DateTime? pickupTo; // pickup slot end (local)
  final DateTime? updatedAt; // last status change (facility orders)
  final String? services; // "Dry clean, Steam press"
  final String? instructions; // customer's note
  final double? amountToCollect; // unpaid bill, when known
  final double? latitude;
  final double? longitude;

  const OperatorOrder({
    required this.orderId,
    this.alarm = OrderAlarmTags.none,
    required this.orderNumber,
    required this.customerName,
    required this.garmentCount,
    this.assignmentId,
    required this.orderStatus,
    this.facilityStage,
    this.isExpressDelivery = false,
    this.isUrgent = false,
    this.careLevelCode,
    this.careKind = CareKind.regular,
    this.premiumItemCount = 0,
    this.totalItemCount = 0,
    this.pickupSlot,
    this.deliverySlot,
    this.area,
    this.addressLine,
    this.phone,
    required this.step,
    this.bookedAt,
    this.pickupFrom,
    this.pickupTo,
    this.updatedAt,
    this.services,
    this.instructions,
    this.amountToCollect,
    this.latitude,
    this.longitude,
  });

  /// Time used for "newest first": the booking time, else the last update.
  DateTime? get newestKey => bookedAt ?? updatedAt;

  /// The pickup window has ended and the bag isn't collected yet.
  bool get isPickupOverdue =>
      (step == OperatorStep.startPickup || step == OperatorStep.goToPickup) &&
      pickupTo != null &&
      pickupTo!.isBefore(DateTime.now());

  bool get isPickupStage =>
      step == OperatorStep.startPickup || step == OperatorStep.goToPickup;

  /// The status shown on the card. Prefers the facility sub-stage when set.
  String get displayStatus =>
      (facilityStage != null && facilityStage!.isNotEmpty)
      ? facilityStage!
      : orderStatus;

  // ── Builders ──────────────────────────────────────────────────────────────

  /// Build from a rider pickup assignment. Covers the whole pickup leg:
  /// pre-arrival → in-progress → in-transit-to-facility.
  factory OperatorOrder.fromPickupAssignment(AssignmentModel a) {
    final order = a.order;
    final orderStatus = order?.status ?? a.status;
    final OperatorStep step;
    if (orderStatus == 'PickedUp' || a.status == 'InTransitToFacility') {
      // Bag collected, heading to the facility — next is receive-direct.
      step = OperatorStep.receiveAtFacility;
    } else {
      // Offered / accepted / arrived / mid-count — the existing pickup door
      // flow (job detail screen) owns every one of these transitions.
      step = OperatorStep.goToPickup;
    }
    return OperatorOrder(
      orderId: order?.id ?? '',
      orderNumber: order?.orderNumber ?? '--',
      customerName: a.customer?.name ?? 'Customer',
      garmentCount: order?.garmentCount ?? 0,
      assignmentId: a.id,
      orderStatus: orderStatus,
      isExpressDelivery: order?.isExpressDelivery ?? false,
      isUrgent: order?.isUrgent ?? false,
      careLevelCode: order?.careLevelCode,
      careKind: order?.careKind ?? CareKind.regular,
      alarm: order?.alarm ?? OrderAlarmTags.none,
      premiumItemCount: order?.premiumCount ?? 0,
      totalItemCount: order?.totalCount ?? 0,
      pickupSlot: order?.pickupSlotDisplay,
      area: _area(a),
      addressLine: _composeAddress(a.address),
      phone: a.customer?.phone ?? a.customer?.maskedPhone,
      bookedAt: a.order?.bookedAt,
      pickupFrom: _slotTime(a.order?.pickupDate, a.order?.pickupStart),
      pickupTo: _slotTime(a.order?.pickupDate, a.order?.pickupEnd),
      services: _services(a.order),
      instructions: a.order?.specialInstructions,
      amountToCollect:
          (a.order != null && a.order!.isUnpaid && a.order!.totalAmount > 0)
          ? a.order!.totalAmount
          : null,
      latitude: a.address?.hasValidCoordinates == true
          ? a.address!.latitude
          : null,
      longitude: a.address?.hasValidCoordinates == true
          ? a.address!.longitude
          : null,
      step: step,
    );
  }

  /// Build from a rider delivery assignment (OutForDelivery leg).
  factory OperatorOrder.fromDeliveryAssignment(AssignmentModel a) {
    return OperatorOrder(
      orderId: a.order?.id ?? '',
      orderNumber: a.order?.orderNumber ?? '--',
      customerName: a.customer?.name ?? 'Customer',
      garmentCount: a.order?.garmentCount ?? 0,
      assignmentId: a.id,
      orderStatus: a.order?.status ?? 'OutForDelivery',
      isExpressDelivery: a.order?.isExpressDelivery ?? false,
      isUrgent: a.order?.isUrgent ?? false,
      careLevelCode: a.order?.careLevelCode,
      careKind: a.order?.careKind ?? CareKind.regular,
      alarm: a.order?.alarm ?? OrderAlarmTags.none,
      premiumItemCount: a.order?.premiumCount ?? 0,
      totalItemCount: a.order?.totalCount ?? 0,
      pickupSlot: a.order?.pickupSlotDisplay,
      area: _area(a),
      addressLine: _composeAddress(a.address),
      phone: a.customer?.phone ?? a.customer?.maskedPhone,
      bookedAt: a.order?.bookedAt,
      pickupFrom: _slotTime(a.order?.pickupDate, a.order?.pickupStart),
      pickupTo: _slotTime(a.order?.pickupDate, a.order?.pickupEnd),
      services: _services(a.order),
      instructions: a.order?.specialInstructions,
      amountToCollect:
          (a.order != null && a.order!.isUnpaid && a.order!.totalAmount > 0)
          ? a.order!.totalAmount
          : null,
      latitude: a.address?.hasValidCoordinates == true
          ? a.address!.latitude
          : null,
      longitude: a.address?.hasValidCoordinates == true
          ? a.address!.longitude
          : null,
      deliverySlot: a.order?.deliverySlot,
      step: OperatorStep.deliver,
    );
  }

  /// Build from a facility-floor order (PickedUp received / InProcess / Ready).
  factory OperatorOrder.fromFacilityOrder(FacilityOrderModel o) {
    final status = o.status;
    final OperatorStep step;
    String? stage;
    switch (status) {
      case 'PickedUp':
        // Received but not yet taken into processing.
        step = OperatorStep.startProcessing;
        break;
      case 'AtFacility':
      case 'Washing':
      case 'Ironing':
        step = OperatorStep.advanceStage;
        stage = status;
        break;
      case 'InProcess':
        step = OperatorStep.advanceStage;
        break;
      case 'Ready':
      case 'ReadyForDelivery':
        step = OperatorStep.takeForDelivery;
        stage = status == 'Ready' ? 'Ready' : null;
        break;
      default:
        step = OperatorStep.none;
    }
    return OperatorOrder(
      orderId: o.id,
      orderNumber: o.orderNumber,
      customerName: o.customerName,
      garmentCount: o.garmentCount,
      orderStatus: status,
      facilityStage: stage,
      isExpressDelivery: o.isExpressDelivery,
      isUrgent: o.isUrgent,
      careLevelCode: o.careLevelCode,
      careKind: o.careKind,
      alarm: o.alarm,
      premiumItemCount: o.premiumItemCount,
      totalItemCount: o.opsTags.totalCount,
      area: o.area,
      updatedAt: o.statusUpdatedAt?.toLocal(),
      services: o.serviceNames.isEmpty ? null : o.serviceNames.join(', '),
      instructions: o.specialInstructions,
      deliverySlot: o.deliveryOpsSlot,
      step: step,
    );
  }

  /// Build from an available (unassigned) pickup order the operator can grab.
  factory OperatorOrder.fromAvailablePickup(AssignmentModel a) {
    return OperatorOrder(
      orderId: a.order?.id ?? '',
      orderNumber: a.order?.orderNumber ?? '--',
      customerName: a.customer?.name ?? 'Customer',
      garmentCount: a.order?.garmentCount ?? 0,
      orderStatus: a.order?.status ?? a.status,
      isExpressDelivery: a.order?.isExpressDelivery ?? false,
      isUrgent: a.order?.isUrgent ?? false,
      careLevelCode: a.order?.careLevelCode,
      careKind: a.order?.careKind ?? CareKind.regular,
      alarm: a.order?.alarm ?? OrderAlarmTags.none,
      premiumItemCount: a.order?.premiumCount ?? 0,
      totalItemCount: a.order?.totalCount ?? 0,
      pickupSlot: a.order?.pickupSlotDisplay,
      area: _area(a),
      addressLine: _composeAddress(a.address),
      phone: a.customer?.phone ?? a.customer?.maskedPhone,
      bookedAt: a.order?.bookedAt,
      pickupFrom: _slotTime(a.order?.pickupDate, a.order?.pickupStart),
      pickupTo: _slotTime(a.order?.pickupDate, a.order?.pickupEnd),
      services: _services(a.order),
      instructions: a.order?.specialInstructions,
      amountToCollect:
          (a.order != null && a.order!.isUnpaid && a.order!.totalAmount > 0)
          ? a.order!.totalAmount
          : null,
      latitude: a.address?.hasValidCoordinates == true
          ? a.address!.latitude
          : null,
      longitude: a.address?.hasValidCoordinates == true
          ? a.address!.longitude
          : null,
      step: OperatorStep.startPickup,
    );
  }
}

String? _area(AssignmentModel a) => deriveArea(
      apiArea: a.order?.area,
      city: a.address?.city,
      addressLine2: a.address?.addressLine2,
    );

String? _services(AssignmentOrderModel? o) {
  if (o == null) return null;
  if (o.serviceSummary != null && o.serviceSummary!.trim().isNotEmpty) {
    return o.serviceSummary;
  }
  final names = <String>{for (final i in o.items) i.serviceName}
    ..removeWhere((n) => n.trim().isEmpty);
  return names.isEmpty ? null : names.join(', ');
}
