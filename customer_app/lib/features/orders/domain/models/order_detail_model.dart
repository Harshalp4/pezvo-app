import 'package:pezvo_app/core/utils/slot_format.dart';
import 'package:pezvo_app/features/orders/domain/care_promise.dart';
import 'package:pezvo_app/features/orders/domain/models/order_garment_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_item_model.dart';

export 'package:pezvo_app/features/orders/domain/models/order_garment_model.dart';

class OrderDetailModel {
  final String id;
  final String orderNumber;
  final String status;
  final String paymentStatus;
  final double subTotal;
  // Legacy: coins taken off an OLD order (before Pezvo Cash). Show
  // "Coins used" only when > 0; new orders always send 0.
  final double coinDiscount;
  final double studentDiscount;
  final double adminDiscount;
  // Coupon / promo-code discount applied at checkout, plus the code that was
  // used. The backend resolves a single CouponCode to either a reward Coupon
  // or an admin PromoCode and returns the resulting discount here.
  final double couponDiscount;
  // "Pezvo Cash used" (already deducted from totalAmount by the API).
  final double walletDiscount;
  // Customer chose "Use Pezvo Cash" at booking. For a rider-counts order
  // nothing is taken until the final bill exists.
  final bool walletRequested;
  // Booked in the day's golden-hour slot: bonus ₹ credited on delivery.
  final bool isGoldenHour;
  final int goldenHourRupees;
  // Cashback credited to Pezvo Cash on delivery (0 before delivery).
  final double cashbackAmount;
  final String? appliedCouponCode;
  final double expressCharge;
  final double totalAmount;
  final bool isExpressDelivery;
  final String? specialInstructions;
  final List<String> pickupPhotoUrls;
  final String? razorpayOrderId;
  final DateTime? pickedUpAt;
  final DateTime? deliveredAt;
  // Facility sub-stage + stage timestamps returned by the backend. Used to
  // drive the customer tracker past "At facility" into Processing / Ready /
  // Out for delivery. Stage is one of "AtFacility" / "Washing" / "Ironing"
  // / "Ready" (null when the order hasn't reached the facility yet).
  final String? facilityStage;
  final DateTime? facilityReceivedAt;
  final DateTime? processingStartedAt;
  final DateTime? readyAt;
  final DateTime? outForDeliveryAt;
  // 4-digit pickup OTP. The UI renders its banner for as long as the backend
  // keeps returning a non-empty value (RiderAssigned / PickupInProgress,
  // until the order is PickedUp) so it stays discoverable mid-doorstep.
  final String? pickupOtp;
  // 4-digit plaintext delivery OTP, surfaced only while the order is
  // OutForDelivery so the customer can show it to the rider at the door.
  final String? deliveryOtp;
  // True when items were skipped at booking — bill is TBD until rider
  // adds items at pickup. UI shows a placeholder instead of ₹0.
  final bool isAwaitingCount;
  // True when the customer chose an ASAP / urgent pickup (no scheduled slot).
  final bool isUrgent;
  // Care level booked for the order (e.g. "premium" / "Premium") and its
  // turnaround in hours (null = the standard hours).
  final String? careLevelCode;
  final String? careLevelName;
  final int? careTurnaroundHours;
  final DateTime createdAt;
  final OrderAddressInfo? address;
  final OrderSlotInfo? pickupSlot;
  final List<OrderItemModel> items;
  final List<OrderAssignment> assignments;
  final OrderFacilityInfo? facilityInfo;

  // ─── Delivery time ────────────────────────────────────────────────────
  // Day + window the clothes come back in (null = not chosen yet). Older
  // servers send none of these.
  final String? deliveryDate; // YYYY-MM-DD
  final OrderSlotInfo? deliverySlot;
  // false once out for delivery / delivered / cancelled.
  final bool canChangeDeliverySlot;
  final String? earliestDeliveryDate;
  // When the clothes are promised ready (UTC from the server).
  final DateTime? promisedBy;

  // ─── Intake ───────────────────────────────────────────────────────────
  // The shop finished checking the garments in ("We received your garments").
  final DateTime? garmentsReceivedAt;
  final int? garmentsReceivedCount;
  // Each garment tagged at intake (empty until then / on older servers).
  final List<OrderGarment> garments;

  const OrderDetailModel({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.paymentStatus,
    required this.subTotal,
    this.coinDiscount = 0.0,
    this.studentDiscount = 0.0,
    this.adminDiscount = 0.0,
    this.couponDiscount = 0.0,
    this.walletDiscount = 0.0,
    this.walletRequested = false,
    this.isGoldenHour = false,
    this.goldenHourRupees = 0,
    this.cashbackAmount = 0,
    this.appliedCouponCode,
    this.expressCharge = 0.0,
    required this.totalAmount,
    this.isExpressDelivery = false,
    this.specialInstructions,
    this.pickupPhotoUrls = const [],
    this.razorpayOrderId,
    this.pickedUpAt,
    this.deliveredAt,
    this.facilityStage,
    this.facilityReceivedAt,
    this.processingStartedAt,
    this.readyAt,
    this.outForDeliveryAt,
    this.pickupOtp,
    this.deliveryOtp,
    this.isAwaitingCount = false,
    this.isUrgent = false,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
    required this.createdAt,
    this.address,
    this.pickupSlot,
    this.items = const [],
    this.assignments = const [],
    this.facilityInfo,
    this.deliveryDate,
    this.deliverySlot,
    this.canChangeDeliverySlot = false,
    this.earliestDeliveryDate,
    this.promisedBy,
    this.garmentsReceivedAt,
    this.garmentsReceivedCount,
    this.garments = const [],
  });

  static String? _optStr(Object? v) {
    if (v is! String) return null;
    final s = v.trim();
    return s.isEmpty ? null : s;
  }

  static DateTime? _optDate(Object? v) {
    final s = _optStr(v);
    return s == null ? null : DateTime.tryParse(s);
  }

  /// "2026-12-22" / "2026-12-22T00:00:00" → "2026-12-22"; else null.
  static String? _optDay(Object? v) {
    final d = _optDate(v);
    if (d == null) return null;
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  factory OrderDetailModel.fromJson(Map<String, dynamic> json) {
    final photos =
        json['pickupPhotoUrls'] as List<dynamic>? ??
        json['pickupPhotos'] as List<dynamic>? ??
        [];
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    final assignmentsJson = json['assignments'] as List<dynamic>? ?? [];
    final deliveryDate = _optDay(json['deliveryDate']);
    final rawDeliverySlot = json['deliverySlot'];
    final receivedCount = json['garmentsReceivedCount'];

    return OrderDetailModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      orderNumber: json['orderNumber'] as String? ?? '',
      status: json['status'] as String? ?? 'pending',
      paymentStatus: json['paymentStatus'] as String? ?? 'pending',
      subTotal:
          (json['subTotal'] as num?)?.toDouble() ??
          (json['subtotal'] as num?)?.toDouble() ??
          0.0,
      coinDiscount: (json['coinDiscount'] as num?)?.toDouble() ?? 0.0,
      studentDiscount: (json['studentDiscount'] as num?)?.toDouble() ?? 0.0,
      adminDiscount: (json['adminDiscount'] as num?)?.toDouble() ?? 0.0,
      couponDiscount: (json['couponDiscount'] as num?)?.toDouble() ?? 0.0,
      walletDiscount: (json['walletDiscount'] as num?)?.toDouble() ?? 0.0,
      walletRequested: json['walletRequested'] as bool? ?? false,
      isGoldenHour: json['isGoldenHour'] as bool? ?? false,
      goldenHourRupees: (json['goldenHourRupees'] as num?)?.floor() ?? 0,
      cashbackAmount: (json['cashbackAmount'] as num?)?.toDouble() ?? 0.0,
      appliedCouponCode: json['appliedCouponCode'] as String?,
      expressCharge: (json['expressCharge'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
      isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
      specialInstructions: json['specialInstructions'] as String?,
      pickupPhotoUrls: photos.map((e) => e.toString()).toList(),
      razorpayOrderId: json['razorpayOrderId'] as String?,
      pickedUpAt:
          json['pickedUpAt'] != null
              ? DateTime.tryParse(json['pickedUpAt'] as String)
              : null,
      deliveredAt:
          json['deliveredAt'] != null
              ? DateTime.tryParse(json['deliveredAt'] as String)
              : null,
      facilityStage: json['facilityStage'] as String?,
      facilityReceivedAt:
          json['facilityReceivedAt'] != null
              ? DateTime.tryParse(json['facilityReceivedAt'] as String)
              : null,
      processingStartedAt:
          json['processingStartedAt'] != null
              ? DateTime.tryParse(json['processingStartedAt'] as String)
              : null,
      readyAt:
          json['readyAt'] != null
              ? DateTime.tryParse(json['readyAt'] as String)
              : null,
      outForDeliveryAt:
          json['outForDeliveryAt'] != null
              ? DateTime.tryParse(json['outForDeliveryAt'] as String)
              : null,
      pickupOtp: json['pickupOtp'] as String?,
      deliveryOtp: json['deliveryOtp'] as String?,
      isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
      isUrgent: json['isUrgent'] as bool? ?? false,
      careLevelCode: json['careLevelCode'] as String?,
      careLevelName: json['careLevelName'] as String?,
      careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
      createdAt:
          json['createdAt'] != null
              ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
              : DateTime.now(),
      address:
          json['address'] != null
              ? OrderAddressInfo.fromJson(
                json['address'] as Map<String, dynamic>,
              )
              : null,
      pickupSlot:
          json['pickupSlot'] != null
              ? OrderSlotInfo.fromJson({
                ...json['pickupSlot'] as Map<String, dynamic>,
                if (json['pickupDate'] != null) 'date': json['pickupDate'],
              })
              : null,
      items:
          itemsJson
              .map((e) => OrderItemModel.fromJson(e as Map<String, dynamic>))
              .toList(),
      assignments:
          assignmentsJson
              .map((e) => OrderAssignment.fromJson(e as Map<String, dynamic>))
              .toList(),
      facilityInfo:
          json['facilityInfo'] != null
              ? OrderFacilityInfo.fromJson(
                json['facilityInfo'] as Map<String, dynamic>,
              )
              : null,
      deliveryDate: deliveryDate,
      deliverySlot:
          rawDeliverySlot is Map
              ? OrderSlotInfo.fromJson({
                ...Map<String, dynamic>.from(rawDeliverySlot),
                if (deliveryDate != null) 'date': deliveryDate,
              })
              : null,
      canChangeDeliverySlot: json['canChangeDeliverySlot'] == true,
      earliestDeliveryDate: _optDay(json['earliestDeliveryDate']),
      promisedBy: _optDate(json['promisedBy']),
      garmentsReceivedAt: _optDate(json['garmentsReceivedAt']),
      garmentsReceivedCount:
          receivedCount is num ? receivedCount.toInt() : null,
      garments: OrderGarment.listFrom(json['garments']),
    );
  }

  bool get _isReadyForDelivery {
    final s = status.toLowerCase();
    return s == 'readyfordelivery' ||
        s == 'ready_for_delivery' ||
        effectiveStatus == 'ready';
  }

  /// "Your clothes are ready — choose a delivery time": ready, no window
  /// chosen yet, and the server lets the customer choose one.
  bool get needsDeliveryChoice =>
      _isReadyForDelivery && deliverySlot == null && canChangeDeliverySlot;

  /// "Mon 22 Dec · 10 AM–12 PM", or just the day when there's no window,
  /// or null when no delivery day is known.
  String? get deliveryDisplay {
    final slot = deliverySlot;
    if (slot != null && slot.date.isNotEmpty) return slot.displayFull;
    if (deliveryDate != null) {
      final d = DateTime.tryParse(deliveryDate!);
      if (d != null) return friendlyDay(d);
    }
    return null;
  }

  /// The order (or any line) is at a premium care level (Premium or
  /// Premium Express) → "★ Premium care" on the header.
  bool get hasPremiumCare =>
      isPremiumCare(careLevelCode) ||
      items.any((i) => isPremiumCare(i.careLevelCode)) ||
      garments.any((g) => isPremiumCare(g.careLevelCode));

  int get totalItemCount => items.fold(0, (sum, item) => sum + item.quantity);

  /// True once there's a real bill: the rider (or customer) has counted items
  /// and the count isn't still being confirmed. Before that there's nothing
  /// to invoice.
  bool get hasBill => items.isNotEmpty && !isAwaitingCount;

  /// Collapses the raw [status] + [facilityStage] returned by the backend
  /// into a single lowercase key the UI can switch on. The API returns the
  /// OrderStatus enum on customer endpoints (e.g. "InProcess"), plus the
  /// facility sub-stage as a separate field. Callers in the tracker /
  /// detail / history screens should use this rather than [status] directly
  /// so the InProcess bucket expands into its washing / ironing / ready
  /// children and stays in sync with the facility + rider apps.
  String get effectiveStatus {
    final s = status.toLowerCase();
    if ((s == 'inprocess' || s == 'in_process') &&
        facilityStage != null &&
        facilityStage!.isNotEmpty) {
      return facilityStage!.toLowerCase();
    }
    return s;
  }

  String get statusLabel {
    switch (effectiveStatus) {
      case 'pending':
        return 'Pending';
      case 'confirmed':
        return 'Confirmed';
      case 'riderassigned':
      case 'rider_assigned':
        return 'Rider Assigned';
      case 'pickupinprogress':
        return 'Pickup in Progress';
      case 'picked_up':
      case 'pickedup':
        return 'Picked Up';
      case 'at_facility':
      case 'atfacility':
        return 'At Facility';
      case 'washing':
        return 'Washing';
      case 'ironing':
        return 'Ironing';
      case 'processing':
      case 'inprocess':
      case 'in_process':
        return 'Processing';
      case 'ready':
      case 'readyfordelivery':
      case 'ready_for_delivery':
        return 'Ready for Delivery';
      case 'out_for_delivery':
      case 'outfordelivery':
        return 'Out for Delivery';
      case 'delivered':
        return 'Delivered';
      case 'cancelled':
        return 'Cancelled';
      default:
        return status;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OrderDetailModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'OrderDetailModel(id: $id, orderNumber: $orderNumber, status: $status)';
}

class OrderAddressInfo {
  final String id;
  final String label;
  final String addressLine1;
  final String? addressLine2;
  final String city;
  final String? pincode;

  const OrderAddressInfo({
    required this.id,
    required this.label,
    required this.addressLine1,
    this.addressLine2,
    required this.city,
    this.pincode,
  });

  factory OrderAddressInfo.fromJson(Map<String, dynamic> json) {
    return OrderAddressInfo(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      // fullLine1 = flat, wing, building + street (newer API); else line 1.
      addressLine1:
          json['fullLine1'] as String? ??
          json['addressLine1'] as String? ??
          json['line1'] as String? ??
          '',
      addressLine2: json['addressLine2'] as String? ?? json['line2'] as String?,
      city: json['city'] as String? ?? '',
      pincode: json['pincode'] as String? ?? json['postalCode'] as String?,
    );
  }

  String get fullAddress {
    final parts = [addressLine1, if (addressLine2 != null) addressLine2!, city];
    return parts.join(', ');
  }
}

class OrderSlotInfo {
  final String id;
  final String date;
  final String startTime;
  final String endTime;

  const OrderSlotInfo({
    required this.id,
    required this.date,
    required this.startTime,
    required this.endTime,
  });

  factory OrderSlotInfo.fromJson(Map<String, dynamic> json) {
    return OrderSlotInfo(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      date: json['date'] as String? ?? '',
      startTime: json['startTime'] as String? ?? '',
      endTime: json['endTime'] as String? ?? '',
    );
  }

  String get displayTime =>
      friendlyTimeRange(startTime, endTime) ?? '$startTime – $endTime';

  /// "Sat 6 Dec · 8–10 AM".
  String get displayFull => friendlySlot(date, startTime, endTime);
}

class OrderAssignment {
  final String id;
  final String role;
  final String agentName;
  final String? agentPhone;
  final String? vehicleNumber;
  final double? rating;
  final String? profilePhotoUrl;

  const OrderAssignment({
    required this.id,
    required this.role,
    required this.agentName,
    this.agentPhone,
    this.vehicleNumber,
    this.rating,
    this.profilePhotoUrl,
  });

  factory OrderAssignment.fromJson(Map<String, dynamic> json) {
    return OrderAssignment(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      role: json['role'] as String? ?? 'rider',
      agentName:
          json['agentName'] as String? ?? json['name'] as String? ?? 'Agent',
      agentPhone: json['agentPhone'] as String? ?? json['phone'] as String?,
      vehicleNumber: json['vehicleNumber'] as String?,
      rating: (json['rating'] as num?)?.toDouble(),
      profilePhotoUrl: json['profilePhotoUrl'] as String?,
    );
  }
}

class OrderFacilityInfo {
  final String id;
  final String name;
  final String? address;
  final String? phone;

  const OrderFacilityInfo({
    required this.id,
    required this.name,
    this.address,
    this.phone,
  });

  factory OrderFacilityInfo.fromJson(Map<String, dynamic> json) {
    return OrderFacilityInfo(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String?,
      phone: json['phone'] as String?,
    );
  }
}
