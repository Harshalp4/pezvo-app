import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';

class FacilityOrderDetailModel {
  final String id;
  // TEST chip + the order's own alarm (Normal / Silent / Off).
  final OrderAlarmTags alarm;
  final String orderNumber;
  final String customerName;
  final String status;
  final DateTime createdAt;
  final String? specialInstructions;
  final String? facilityNotes;
  final bool hasShoeItems;
  final bool isExpressDelivery;
  final int garmentCount;
  // True when the rider never submitted items at pickup. Facility staff can
  // add items via the fallback "Add items" CTA.
  final bool isAwaitingCount;
  // Garment barcode tagging is on for this order.
  final bool garmentTrackingEnabled;
  final List<OrderItemModel> items;
  final List<ShoeItemModel> shoeItems;
  final List<String> pickupPhotoUrls;
  final List<TimelineEntry> timeline;
  final String? pickupSlotDisplay;
  // Delivery time: date "yyyy-MM-dd", "HH:mm" start/end, "10:00-12:00" range.
  // Null when not set (or on an older API).
  final String? deliveryDate;
  final String? deliveryStart;
  final String? deliveryEnd;
  final String? deliverySlot;
  // Bill: totalAmount already excludes walletDiscount (paid from the wallet).
  final double totalAmount;
  final double walletDiscount;
  final String paymentStatus;
  // Golden-hour pickup: the customer earns goldenHourCoins on delivery.
  final bool isGoldenHour;
  final int goldenHourCoins;
  // Care level ("regular" | "premium" | "express"); null on older orders.
  final String? careLevelCode;
  final String? careLevelName;
  final int? careTurnaroundHours;

  FacilityOrderDetailModel({
    required this.id,
    this.alarm = OrderAlarmTags.none,
    required this.orderNumber,
    required this.customerName,
    required this.status,
    required this.createdAt,
    this.specialInstructions,
    this.facilityNotes,
    this.hasShoeItems = false,
    this.isExpressDelivery = false,
    required this.garmentCount,
    this.isAwaitingCount = false,
    this.garmentTrackingEnabled = false,
    required this.items,
    required this.shoeItems,
    required this.pickupPhotoUrls,
    required this.timeline,
    this.pickupSlotDisplay,
    this.deliveryDate,
    this.deliveryStart,
    this.deliveryEnd,
    this.deliverySlot,
    this.totalAmount = 0,
    this.walletDiscount = 0,
    this.paymentStatus = 'Pending',
    this.isGoldenHour = false,
    this.goldenHourCoins = 0,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
  });

  /// Delivery slot (null = no delivery time set).
  OpsSlot? get deliveryOpsSlot => OpsSlot.parse(
        date: deliveryDate,
        start: deliveryStart,
        end: deliveryEnd,
        range: deliverySlot,
      );

  /// Staff can set / change the delivery time until the order is closed.
  bool get canSetDeliveryTime =>
      status != 'Delivered' && status != 'Cancelled';

  /// Whole-order care look (same rule as the board list / API careKind).
  CareKind get careKind => computeCareKind(
        isExpressDelivery: isExpressDelivery,
        orderLevel: careLevelCode,
        lineLevels: items.map((i) => i.careLevelCode),
      );

  /// Premium + express pieces, for "N of M premium".
  int get premiumItemCount => items
      .where((i) => i.careLevelCode == 'premium' || i.careLevelCode == 'express')
      .fold(0, (a, i) => a + i.quantity);

  /// When the bag was collected from the customer (timeline), device-local.
  DateTime? get pickedUpAt {
    for (final status in const ['PickedUp', 'AtFacility']) {
      for (final t in timeline) {
        if (t.status == status) return t.timestamp.toLocal();
      }
    }
    return null;
  }

  factory FacilityOrderDetailModel.fromJson(Map<String, dynamic> json) {
    return FacilityOrderDetailModel(
      id: json['id'] as String,
      alarm: OrderAlarmTags.fromJson(json),
      orderNumber: json['orderNumber'] as String,
      customerName: json['customerName'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      specialInstructions: json['specialInstructions'] as String?,
      facilityNotes: json['facilityNotes'] as String?,
      hasShoeItems: json['hasShoeItems'] as bool? ?? false,
      isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
      garmentCount: json['garmentCount'] as int? ?? 0,
      isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
      garmentTrackingEnabled:
          json['garmentTrackingEnabled'] as bool? ?? false,
      items: (json['items'] as List<dynamic>?)
              ?.map((e) => OrderItemModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      shoeItems: (json['shoeItems'] as List<dynamic>?)
              ?.map((e) => ShoeItemModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      pickupPhotoUrls: (json['pickupPhotoUrls'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      timeline: (json['timeline'] as List<dynamic>?)
              ?.map((e) => TimelineEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      pickupSlotDisplay: json['pickupSlotDisplay'] as String?,
      deliveryDate: _optStr(json['deliveryDate']),
      deliveryStart: _optStr(json['deliveryStart']),
      deliveryEnd: _optStr(json['deliveryEnd']),
      deliverySlot: _optStr(json['deliverySlot']),
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      walletDiscount: (json['walletDiscount'] as num?)?.toDouble() ?? 0,
      paymentStatus: json['paymentStatus'] as String? ?? 'Pending',
      isGoldenHour: json['isGoldenHour'] as bool? ?? false,
      goldenHourCoins: (json['goldenHourCoins'] as num?)?.toInt() ?? 0,
      careLevelCode: normalizeCareLevelCode(json['careLevelCode']),
      careLevelName: json['careLevelName'] as String?,
      careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
    );
  }
}

String? _optStr(dynamic v) {
  if (v is! String) return null;
  final s = v.trim();
  return s.isEmpty ? null : s;
}

class OrderItemModel {
  final String serviceName;
  final String garmentTypeName;
  final int quantity;
  final double pricePerPiece;
  final double subtotal;
  final String? treatmentName;
  final String? careLevelCode;

  OrderItemModel({
    required this.serviceName,
    required this.garmentTypeName,
    required this.quantity,
    required this.pricePerPiece,
    required this.subtotal,
    this.treatmentName,
    this.careLevelCode,
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    return OrderItemModel(
      serviceName: json['serviceName'] as String,
      garmentTypeName: json['garmentTypeName'] as String,
      quantity: json['quantity'] as int? ?? 1,
      pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble() ?? 0.0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0.0,
      treatmentName: json['treatmentName'] as String?,
      careLevelCode: normalizeCareLevelCode(json['careLevelCode']),
    );
  }
}

class ShoeItemModel {
  final String id;
  final String shoeType;
  final String treatmentType;
  final int pairCount;
  final String? specialInstructions;
  final String? bagLabel;
  final double unitPrice;
  final double subtotal;
  final String status;
  final List<String> photoUrls;

  ShoeItemModel({
    required this.id,
    required this.shoeType,
    required this.treatmentType,
    required this.pairCount,
    this.specialInstructions,
    this.bagLabel,
    required this.unitPrice,
    required this.subtotal,
    required this.status,
    required this.photoUrls,
  });

  factory ShoeItemModel.fromJson(Map<String, dynamic> json) {
    return ShoeItemModel(
      id: json['id'] as String,
      shoeType: json['shoeType'] as String,
      treatmentType: json['treatmentType'] as String,
      pairCount: json['pairCount'] as int? ?? 1,
      specialInstructions: json['specialInstructions'] as String?,
      bagLabel: json['bagLabel'] as String?,
      unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0.0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0.0,
      status: json['status'] as String? ?? 'Pending',
      photoUrls: (json['photoUrls'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
    );
  }
}

class TimelineEntry {
  final String status;
  final DateTime timestamp;
  final String? note;

  TimelineEntry({
    required this.status,
    required this.timestamp,
    this.note,
  });

  factory TimelineEntry.fromJson(Map<String, dynamic> json) {
    return TimelineEntry(
      status: json['status'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      note: json['note'] as String?,
    );
  }
}
