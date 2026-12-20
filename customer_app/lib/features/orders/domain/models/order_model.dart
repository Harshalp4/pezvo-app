import 'package:pezvo_app/core/utils/slot_format.dart';

class OrderModel {
  final String id;
  final String orderNumber;
  final String status;
  final String paymentStatus;
  final double totalAmount;
  final bool isExpressDelivery;
  final DateTime createdAt;
  final String pickupSlotDisplay;
  final int itemCount;
  final String serviceSummary;
  // Facility sub-stage shipped alongside [status] so the history list can
  // expand InProcess into Washing/Ironing/Ready without a detail fetch.
  final String? facilityStage;
  // True when the customer skipped items at booking — the bill will be
  // calculated when the rider/facility adds items at pickup. UI shows a
  // placeholder instead of ₹0.
  final bool isAwaitingCount;
  // Care level booked for the order (e.g. "premium" / "Premium") and its
  // turnaround in hours (null = the standard hours).
  final String? careLevelCode;
  final String? careLevelName;
  final int? careTurnaroundHours;
  // Delivery day ("2026-12-22") and window ("10:00 AM – 12:00 PM"), when
  // chosen. Older servers send neither.
  final String? deliveryDate;
  final String? deliverySlotDisplay;

  const OrderModel({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.paymentStatus,
    required this.totalAmount,
    required this.isExpressDelivery,
    required this.createdAt,
    required this.pickupSlotDisplay,
    this.itemCount = 0,
    this.serviceSummary = '',
    this.facilityStage,
    this.isAwaitingCount = false,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
    this.deliveryDate,
    this.deliverySlotDisplay,
  });

  /// "Tomorrow · 10:00 AM – 12:00 PM" / "Mon 22 Dec", or null when no
  /// delivery day is known.
  String? get deliveryLabel {
    final raw = deliveryDate?.trim();
    final d = raw == null || raw.isEmpty ? null : DateTime.tryParse(raw);
    if (d == null) return null;
    final window = deliverySlotDisplay?.trim();
    final day = friendlyDay(d);
    return window == null || window.isEmpty ? day : '$day · $window';
  }

  /// Same logic as [OrderDetailModel.effectiveStatus] — collapses the
  /// coarse "InProcess" bucket into the live facility sub-stage so the
  /// history list mini-tracker lines up with the tracker screen.
  String get effectiveStatus {
    final s = status.toLowerCase();
    if ((s == 'inprocess' || s == 'in_process') &&
        facilityStage != null &&
        facilityStage!.isNotEmpty) {
      return facilityStage!.toLowerCase();
    }
    return s;
  }

  /// Amount shown on the order card. Before pickup a count-at-pickup order
  /// has no bill yet (₹0), and while the count is being confirmed the total
  /// isn't final, so say that instead of showing "₹0".
  String get amountLabel {
    const prePickup = {
      'pending',
      'confirmed',
      'riderassigned',
      'rider_assigned',
      'pickupinprogress',
    };
    final s = status.toLowerCase();
    // Count-at-pickup orders carry isAwaitingCount from booking onwards, so
    // the stage decides the wording.
    if (prePickup.contains(s) && (isAwaitingCount || totalAmount <= 0)) {
      return 'Bill after pickup';
    }
    if (s == 'cancelled' && totalAmount <= 0) return 'No charge';
    if (isAwaitingCount) return 'Bill being counted';
    final whole = totalAmount == totalAmount.roundToDouble();
    return '₹${totalAmount.toStringAsFixed(whole ? 0 : 2)}';
  }

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    return OrderModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      orderNumber: json['orderNumber'] as String? ?? '',
      status: json['status'] as String? ?? 'pending',
      paymentStatus: json['paymentStatus'] as String? ?? 'pending',
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
      isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
      createdAt:
          json['createdAt'] != null
              ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
              : DateTime.now(),
      pickupSlotDisplay:
          json['pickupSlotDisplay'] as String? ??
          _buildSlotDisplay(json['pickupSlot'] as Map<String, dynamic>?),
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      serviceSummary: json['serviceSummary'] as String? ?? '',
      facilityStage: json['facilityStage'] as String?,
      isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
      careLevelCode: json['careLevelCode'] as String?,
      careLevelName: json['careLevelName'] as String?,
      careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
      deliveryDate:
          json['deliveryDate'] is String
              ? json['deliveryDate'] as String
              : null,
      deliverySlotDisplay:
          json['deliverySlotDisplay'] is String
              ? json['deliverySlotDisplay'] as String
              : null,
    );
  }

  static String _buildSlotDisplay(Map<String, dynamic>? slot) {
    if (slot == null) return '';
    final date = slot['date'] as String? ?? '';
    final start = slot['startTime'] as String? ?? '';
    final end = slot['endTime'] as String? ?? '';
    if (date.isEmpty) return '$start – $end';
    return '$date · $start – $end';
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'orderNumber': orderNumber,
      'status': status,
      'paymentStatus': paymentStatus,
      'totalAmount': totalAmount,
      'isExpressDelivery': isExpressDelivery,
      'createdAt': createdAt.toIso8601String(),
      'pickupSlotDisplay': pickupSlotDisplay,
      'itemCount': itemCount,
      'serviceSummary': serviceSummary,
    };
  }

  OrderModel copyWith({
    String? id,
    String? orderNumber,
    String? status,
    String? paymentStatus,
    double? totalAmount,
    bool? isExpressDelivery,
    DateTime? createdAt,
    String? pickupSlotDisplay,
    int? itemCount,
    String? serviceSummary,
  }) {
    return OrderModel(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      totalAmount: totalAmount ?? this.totalAmount,
      isExpressDelivery: isExpressDelivery ?? this.isExpressDelivery,
      createdAt: createdAt ?? this.createdAt,
      pickupSlotDisplay: pickupSlotDisplay ?? this.pickupSlotDisplay,
      itemCount: itemCount ?? this.itemCount,
      serviceSummary: serviceSummary ?? this.serviceSummary,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OrderModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'OrderModel(id: $id, orderNumber: $orderNumber, status: $status)';
}
