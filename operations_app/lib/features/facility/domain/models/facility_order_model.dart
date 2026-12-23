import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';

class FacilityOrderModel {
  final String id;
  // TEST chip + the order's own alarm (Normal / Silent / Off).
  final OrderAlarmTags alarm;
  final String orderNumber;
  final String customerName;
  final int garmentCount;
  final List<String> serviceNames;
  final String status;
  final DateTime? statusUpdatedAt;
  final bool hasShoeItems;
  final String? specialInstructions;
  final String? facilityNotes;
  final bool isExpressDelivery;
  final bool isUrgent;
  final bool isGoldenHour;
  final int goldenHourCoins;

  /// Scheduled pickup date as `yyyy-MM-dd` (null when not scheduled).
  final String? pickupDate;

  /// Pickup slot such as `09:00-11:00` (null when not scheduled).
  final String? pickupSlot;
  final String? pincode;

  /// Garment barcode tagging is on for this order (AppConfig mode).
  final bool garmentTrackingEnabled;
  final bool isAwaitingCount;

  // Lifecycle timestamps (device-local). Null on older API builds.
  final DateTime? createdAt;
  final DateTime? pickupCompletedAt;
  final DateTime? facilityReceivedAt;
  final DateTime? readyAt;
  final DateTime? outForDeliveryAt;
  final DateTime? deliveredAt;

  // Care level ("regular" | "premium" | "express"); null on older orders.
  final String? careLevelCode;
  final String? careLevelName;
  // Promised turnaround for the level; null = standard/express hours.
  final int? careTurnaroundHours;

  // Ops list tags (older API: derived here / defaults).
  /// Slot start/end as "HH:mm" (null on older API; [pickupSlot] is used then).
  final String? pickupStart;
  final String? pickupEnd;

  /// Delivery date `yyyy-MM-dd`, start/end "HH:mm" and range "10:00-12:00".
  /// All null when no delivery time is set (or on an older API).
  final String? deliveryDate;
  final String? deliveryStart;
  final String? deliveryEnd;
  final String? deliverySlot;

  /// Locality for the AREA filter ("Dombivli East").
  final String? area;

  /// Whole-order care look: Regular / Premium / Express.
  final CareKind careKind;
  final int premiumItemCount;
  final int totalItemCount;

  /// Garments reported missing (open) / found after delivery, waiting to
  /// go back to the customer. 0 on older servers.
  final int missingItems;
  final int returnItems;

  FacilityOrderModel({
    required this.id,
    this.alarm = OrderAlarmTags.none,
    required this.orderNumber,
    required this.customerName,
    required this.garmentCount,
    required this.serviceNames,
    required this.status,
    this.statusUpdatedAt,
    this.hasShoeItems = false,
    this.specialInstructions,
    this.facilityNotes,
    this.isExpressDelivery = false,
    this.isUrgent = false,
    this.isGoldenHour = false,
    this.goldenHourCoins = 0,
    this.pickupDate,
    this.pickupSlot,
    this.pincode,
    this.garmentTrackingEnabled = false,
    this.isAwaitingCount = false,
    this.createdAt,
    this.pickupCompletedAt,
    this.facilityReceivedAt,
    this.readyAt,
    this.outForDeliveryAt,
    this.deliveredAt,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
    this.pickupStart,
    this.pickupEnd,
    this.deliveryDate,
    this.deliveryStart,
    this.deliveryEnd,
    this.deliverySlot,
    this.area,
    this.careKind = CareKind.regular,
    this.premiumItemCount = 0,
    this.totalItemCount = 0,
    this.missingItems = 0,
    this.returnItems = 0,
  });

  /// Pickup slot for filters, sort and grouping (null = no slot).
  OpsSlot? get slot => OpsSlot.parse(
        date: pickupDate,
        start: pickupStart,
        end: pickupEnd,
        range: pickupSlot,
      );

  /// Delivery slot (null = no delivery time set).
  OpsSlot? get deliveryOpsSlot => OpsSlot.parse(
        date: deliveryDate,
        start: deliveryStart,
        end: deliveryEnd,
        range: deliverySlot,
      );

  /// Ready / out for delivery / delivered: the delivery time is what matters.
  bool get isDeliveryStage => isDeliveryStageStatus(status);

  /// Slot the shop board filters, sorts and groups by: the pickup slot until
  /// the order is ready, then the delivery slot.
  OpsSlot? get boardSlot => isDeliveryStage ? deliveryOpsSlot : slot;

  OpsTags get opsTags => OpsTags(
        care: careKind,
        slot: boardSlot,
        area: area,
        premiumCount: premiumItemCount,
        totalCount: totalItemCount > 0 ? totalItemCount : garmentCount,
      );

  /// Parsed [pickupDate], or null if missing / malformed.
  DateTime? get pickupDateTime {
    final raw = pickupDate;
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static DateTime? _ts(dynamic v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;

  static int _count(dynamic v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  static String? _optString(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  factory FacilityOrderModel.fromJson(Map<String, dynamic> json) {
    return FacilityOrderModel(
      id: json['id'] as String,
      alarm: OrderAlarmTags.fromJson(json),
      orderNumber: json['orderNumber'] as String,
      customerName: json['customerName'] as String? ?? 'Customer',
      garmentCount: (json['garmentCount'] as num?)?.toInt() ?? 0,
      serviceNames: (json['serviceNames'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      status: json['status'] as String,
      statusUpdatedAt: json['statusUpdatedAt'] is String
          ? DateTime.tryParse(json['statusUpdatedAt'] as String)
          : null,
      hasShoeItems: json['hasShoeItems'] as bool? ?? false,
      specialInstructions: json['specialInstructions'] as String?,
      facilityNotes: json['facilityNotes'] as String?,
      isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
      isUrgent: json['isUrgent'] as bool? ?? false,
      isGoldenHour: json['isGoldenHour'] as bool? ?? false,
      goldenHourCoins: (json['goldenHourCoins'] as num?)?.toInt() ?? 0,
      pickupDate: _optString(json['pickupDate']),
      pickupSlot: _optString(json['pickupSlot']),
      pincode: _optString(json['pincode']),
      garmentTrackingEnabled: json['garmentTrackingEnabled'] as bool? ?? false,
      isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
      createdAt: _ts(json['createdAt']),
      pickupCompletedAt: _ts(json['pickupCompletedAt']),
      facilityReceivedAt: _ts(json['facilityReceivedAt']),
      readyAt: _ts(json['readyAt']),
      outForDeliveryAt: _ts(json['outForDeliveryAt']),
      deliveredAt: _ts(json['deliveredAt']),
      careLevelCode: normalizeCareLevelCode(json['careLevelCode']),
      careLevelName: _optString(json['careLevelName']),
      careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
      pickupStart: _optString(json['pickupStart']),
      pickupEnd: _optString(json['pickupEnd']),
      deliveryDate: _optString(json['deliveryDate']),
      deliveryStart: _optString(json['deliveryStart']),
      deliveryEnd: _optString(json['deliveryEnd']),
      deliverySlot: _optString(json['deliverySlot']),
      area: deriveArea(apiArea: json['area'] as String?),
      careKind: computeCareKind(
        apiCareKind: json['careKind'],
        isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
        orderLevel: normalizeCareLevelCode(json['careLevelCode']),
      ),
      premiumItemCount: (json['premiumItemCount'] as num?)?.toInt() ?? 0,
      totalItemCount: (json['totalItemCount'] as num?)?.toInt() ?? 0,
      missingItems: _count(json['missingItems']),
      returnItems: _count(json['returnItems']),
    );
  }
}

/// Statuses where the order is waiting for / on its way back to the customer.
const _deliveryStageStatuses = {
  'Ready',
  'ReadyForDelivery',
  'OutForDelivery',
  'Delivered',
};

bool isDeliveryStageStatus(String status) =>
    _deliveryStageStatuses.contains(status);
