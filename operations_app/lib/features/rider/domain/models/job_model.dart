import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';

class RiderJobsResponse {
  final List<AssignmentModel> pickupJobs;
  final List<AssignmentModel> toDropJobs;
  final List<AssignmentModel> atFacilityJobs;
  final List<AssignmentModel> deliveryJobs;
  final int completedToday;
  final int pendingCount;

  RiderJobsResponse({
    required this.pickupJobs,
    required this.toDropJobs,
    required this.atFacilityJobs,
    required this.deliveryJobs,
    required this.completedToday,
    required this.pendingCount,
  });

  factory RiderJobsResponse.fromJson(Map<String, dynamic> json) {
    return RiderJobsResponse(
      pickupJobs:
          (json['pickupJobs'] as List<dynamic>?)
              ?.map((e) => AssignmentModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      toDropJobs:
          (json['toDropJobs'] as List<dynamic>?)
              ?.map((e) => AssignmentModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      atFacilityJobs:
          (json['atFacilityJobs'] as List<dynamic>?)
              ?.map((e) => AssignmentModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      deliveryJobs:
          (json['deliveryJobs'] as List<dynamic>?)
              ?.map((e) => AssignmentModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      completedToday: json['completedToday'] as int? ?? 0,
      pendingCount: json['pendingCount'] as int? ?? 0,
    );
  }
}

class AssignmentModel {
  final String id;
  final String type;
  final String status;
  final DateTime? assignedAt;
  final DateTime? riderArrivedAt;
  final DateTime? completedAt;
  final AssignmentOrderModel? order;
  final CustomerModel? customer;
  final AddressModel? address;
  final DateTime? offerExpiresAt;
  final int? secondsRemaining;
  final double? payoutAmount;

  AssignmentModel({
    required this.id,
    required this.type,
    required this.status,
    this.assignedAt,
    this.riderArrivedAt,
    this.completedAt,
    this.order,
    this.customer,
    this.address,
    this.offerExpiresAt,
    this.secondsRemaining,
    this.payoutAmount,
  });

  bool get isOffered => status == 'Offered';

  factory AssignmentModel.fromJson(Map<String, dynamic> json) {
    return AssignmentModel(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      status: json['status'] as String? ?? '',
      assignedAt: json['assignedAt'] != null
          ? DateTime.tryParse(json['assignedAt'] as String)
          : null,
      riderArrivedAt: json['riderArrivedAt'] != null
          ? DateTime.tryParse(json['riderArrivedAt'] as String)
          : null,
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'] as String)
          : null,
      order: json['order'] != null
          ? AssignmentOrderModel.fromJson(json['order'] as Map<String, dynamic>)
          : null,
      customer: json['customer'] != null
          ? CustomerModel.fromJson(json['customer'] as Map<String, dynamic>)
          : null,
      address: json['address'] != null
          ? AddressModel.fromJson(json['address'] as Map<String, dynamic>)
          : null,
      offerExpiresAt: json['offerExpiresAt'] != null
          ? DateTime.tryParse(json['offerExpiresAt'] as String)
          : null,
      secondsRemaining: json['secondsRemaining'] as int?,
      payoutAmount: (json['payoutAmount'] as num?)?.toDouble(),
    );
  }
}

class NearestFacilityModel {
  final String id;
  final String name;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double distanceKm;
  final int etaMinutes;

  NearestFacilityModel({
    required this.id,
    required this.name,
    this.address,
    this.latitude,
    this.longitude,
    required this.distanceKm,
    required this.etaMinutes,
  });

  factory NearestFacilityModel.fromJson(Map<String, dynamic> json) {
    final line1 = json['addressLine1'] as String?;
    final line2 = json['addressLine2'] as String?;
    String? composed;
    if (line1 != null && line1.isNotEmpty) {
      composed = (line2 != null && line2.isNotEmpty) ? '$line1, $line2' : line1;
    }
    return NearestFacilityModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: composed ?? json['address'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0,
      etaMinutes: json['etaMinutes'] as int? ?? 0,
    );
  }
}

class AssignmentOrderModel {
  final String id;
  final String orderNumber;
  final String status;
  final int garmentCount;
  final String? serviceSummary;
  final String? specialInstructions;
  final bool hasShoeItems;
  final bool isExpressDelivery;
  final bool isUrgent;
  final String? pickupSlotDisplay;
  // When the customer booked, and the pickup slot as local date + times.
  final DateTime? bookedAt;
  final String? pickupDate; // "2026-12-07"
  final String? pickupStart; // "08:00"
  final String? pickupEnd; // "10:00"
  // Delivery slot as local date + times (null when not set / older API).
  final String? deliveryDate; // "2026-12-22"
  final String? deliveryStart; // "10:00"
  final String? deliveryEnd; // "12:00"
  final List<ShoeItemModel> shoeItems;
  final List<String> pickupPhotoUrls;
  // Facility pipeline telemetry — lets the rider history tracker expand the
  // InProcess bucket into Washing / Ironing / Ready so the rider sees the
  // same live view the customer and facility apps see.
  final String? facilityStage;
  final DateTime? facilityReceivedAt;
  final DateTime? processingStartedAt;
  final DateTime? readyAt;
  final DateTime? outForDeliveryAt;
  final DateTime? deliveredAt;
  // True when the customer skipped items at booking and this rider should
  // add items at pickup. When true the confirm-count screen swaps to the
  // "Add items" builder UI.
  final bool isAwaitingCount;
  final List<AssignmentItemModel> items;
  // Bill + payment state so the rider can collect cash/UPI at the door.
  // paymentMethod is null until recorded ("Cash"/"Upi").
  final double totalAmount;
  final String paymentStatus;
  final String? paymentMethod;
  // Wallet money already applied to the bill. totalAmount already excludes
  // it, so totalAmount is what the rider collects.
  final double walletDiscount;
  // Golden-hour pickup: the customer earns goldenHourCoins on delivery.
  final bool isGoldenHour;
  final int goldenHourCoins;
  // Care level the customer chose ("regular" | "premium" | "express").
  // Null on older orders: no tag, plain prices.
  final String? careLevelCode;
  final String? careLevelName;
  // Promised turnaround for the level; null = standard hours.
  final int? careTurnaroundHours;
  // Ops list tags from the API (older API: derived / defaults).
  final String? area;
  final CareKind careKind;
  final int premiumItemCount;
  final int totalItemCount;
  // TEST chip + the order's own alarm (Normal / Silent / Off).
  final OrderAlarmTags alarm;

  AssignmentOrderModel({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.garmentCount,
    this.serviceSummary,
    this.specialInstructions,
    this.hasShoeItems = false,
    this.isExpressDelivery = false,
    this.isUrgent = false,
    this.pickupSlotDisplay,
    this.bookedAt,
    this.pickupDate,
    this.pickupStart,
    this.pickupEnd,
    this.deliveryDate,
    this.deliveryStart,
    this.deliveryEnd,
    this.shoeItems = const [],
    this.pickupPhotoUrls = const [],
    this.facilityStage,
    this.facilityReceivedAt,
    this.processingStartedAt,
    this.readyAt,
    this.outForDeliveryAt,
    this.deliveredAt,
    this.isAwaitingCount = false,
    this.items = const [],
    this.totalAmount = 0,
    this.paymentStatus = 'Pending',
    this.paymentMethod,
    this.walletDiscount = 0,
    this.isGoldenHour = false,
    this.goldenHourCoins = 0,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
    this.area,
    this.careKind = CareKind.regular,
    this.premiumItemCount = 0,
    this.totalItemCount = 0,
    this.alarm = OrderAlarmTags.none,
  });

  /// Pickup slot (null when unscheduled).
  OpsSlot? get pickupSlot =>
      OpsSlot.parse(date: pickupDate, start: pickupStart, end: pickupEnd);

  /// Delivery slot (null when not set).
  OpsSlot? get deliverySlot =>
      OpsSlot.parse(date: deliveryDate, start: deliveryStart, end: deliveryEnd);

  /// Premium pieces: from the API, else counted from the lines.
  int get premiumCount => premiumItemCount > 0
      ? premiumItemCount
      : items
          .where((i) => i.careLevelCode == 'premium' || i.careLevelCode == 'express')
          .fold(0, (a, i) => a + i.quantity);

  int get totalCount => totalItemCount > 0 ? totalItemCount : garmentCount;

  /// True when the bill is still unpaid (no captured payment recorded).
  bool get isUnpaid => paymentStatus.toLowerCase() != 'captured';

  /// Single source of truth for rider UIs. Returns the facility sub-stage
  /// when the order is mid-process so a "Washing" / "Ironing" / "Ready" tick
  /// surfaces on the tracker rather than the generic "InProcess" bucket.
  String get effectiveStatus {
    if (status == 'InProcess' &&
        facilityStage != null &&
        facilityStage!.isNotEmpty) {
      return facilityStage!;
    }
    return status;
  }

  factory AssignmentOrderModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseTs(String key) {
      final v = json[key];
      return v is String ? DateTime.tryParse(v) : null;
    }

    return AssignmentOrderModel(
      id: json['id'] as String? ?? '',
      orderNumber: json['orderNumber'] as String? ?? '',
      status: json['status'] as String? ?? '',
      garmentCount: json['garmentCount'] as int? ?? 0,
      serviceSummary: json['serviceSummary'] as String?,
      specialInstructions: json['specialInstructions'] as String?,
      hasShoeItems: json['hasShoeItems'] as bool? ?? false,
      isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
      isUrgent: json['isUrgent'] as bool? ?? false,
      pickupSlotDisplay: json['pickupSlotDisplay'] as String?,
      bookedAt: parseTs('bookedAt')?.toLocal(),
      pickupDate: json['pickupDate'] as String?,
      pickupStart: json['pickupStart'] as String?,
      pickupEnd: json['pickupEnd'] as String?,
      deliveryDate: _optStr(json['deliveryDate']),
      deliveryStart: _optStr(json['deliveryStart']),
      deliveryEnd: _optStr(json['deliveryEnd']),
      shoeItems:
          (json['shoeItems'] as List<dynamic>?)
              ?.map((e) => ShoeItemModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      pickupPhotoUrls:
          (json['pickupPhotoUrls'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      facilityStage: json['facilityStage'] as String?,
      facilityReceivedAt: parseTs('facilityReceivedAt'),
      processingStartedAt: parseTs('processingStartedAt'),
      readyAt: parseTs('readyAt'),
      outForDeliveryAt: parseTs('outForDeliveryAt'),
      deliveredAt: parseTs('deliveredAt'),
      isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
      items:
          (json['items'] as List<dynamic>?)
              ?.map(
                (e) => AssignmentItemModel.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const [],
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      paymentStatus: json['paymentStatus'] as String? ?? 'Pending',
      paymentMethod: json['paymentMethod'] as String?,
      walletDiscount: (json['walletDiscount'] as num?)?.toDouble() ?? 0,
      isGoldenHour: json['isGoldenHour'] as bool? ?? false,
      goldenHourCoins: (json['goldenHourCoins'] as num?)?.toInt() ?? 0,
      careLevelCode: normalizeCareLevelCode(json['careLevelCode']),
      careLevelName: json['careLevelName'] as String?,
      careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
      area: normalizeArea(json['area'] as String?),
      careKind: computeCareKind(
        apiCareKind: json['careKind'],
        isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
        orderLevel: normalizeCareLevelCode(json['careLevelCode']),
        lineLevels: [
          for (final e in (json['items'] as List<dynamic>? ?? const []))
            if (e is Map) normalizeCareLevelCode(e['careLevelCode']),
        ],
      ),
      premiumItemCount: (json['premiumItemCount'] as num?)?.toInt() ?? 0,
      totalItemCount: (json['totalItemCount'] as num?)?.toInt() ?? 0,
      alarm: OrderAlarmTags.fromJson(json),
    );
  }
}

String? _optStr(dynamic v) {
  if (v is! String) return null;
  final s = v.trim();
  return s.isEmpty ? null : s;
}

class AssignmentItemModel {
  final String serviceId;
  final String? garmentTypeId;
  final String? serviceTreatmentId;
  final String serviceName;
  final String garmentTypeName;
  final String? treatmentName;
  final int quantity;
  final double pricePerPiece;
  // Level this line is priced at (null for services without levels / old orders).
  final String? careLevelCode;

  const AssignmentItemModel({
    required this.serviceId,
    this.garmentTypeId,
    this.serviceTreatmentId,
    required this.serviceName,
    required this.garmentTypeName,
    this.treatmentName,
    required this.quantity,
    required this.pricePerPiece,
    this.careLevelCode,
  });

  factory AssignmentItemModel.fromJson(Map<String, dynamic> json) {
    return AssignmentItemModel(
      serviceId: json['serviceId'] as String? ?? '',
      garmentTypeId: json['garmentTypeId'] as String?,
      serviceTreatmentId: json['serviceTreatmentId'] as String?,
      serviceName: json['serviceName'] as String? ?? 'Service',
      garmentTypeName: json['garmentTypeName'] as String? ?? 'Garment',
      treatmentName: json['treatmentName'] as String?,
      quantity: json['quantity'] as int? ?? 0,
      pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble() ?? 0,
      careLevelCode: normalizeCareLevelCode(json['careLevelCode']),
    );
  }
}

class CustomerModel {
  final String name;
  final String maskedPhone;

  /// Real, dialable customer phone. Null when the backend has nothing callable
  /// (email signup / deleted account). Display uses [maskedPhone]; only this
  /// value is ever dialed.
  final String? phone;

  CustomerModel({required this.name, required this.maskedPhone, this.phone});

  factory CustomerModel.fromJson(Map<String, dynamic> json) {
    return CustomerModel(
      name: json['name'] as String? ?? '',
      maskedPhone: json['maskedPhone'] as String? ?? '',
      phone: json['phone'] as String?,
    );
  }
}

class AddressModel {
  final String? label;
  final String addressLine1;
  final String? addressLine2;
  final String? city;
  final String? pincode;
  final double? latitude;
  final double? longitude;

  AddressModel({
    this.label,
    required this.addressLine1,
    this.addressLine2,
    this.city,
    this.pincode,
    this.latitude,
    this.longitude,
  });

  String get fullAddress {
    final parts = <String>[addressLine1];
    if (addressLine2 != null && addressLine2!.isNotEmpty)
      parts.add(addressLine2!);
    if (city != null && city!.isNotEmpty) parts.add(city!);
    if (pincode != null && pincode!.isNotEmpty) parts.add(pincode!);
    return parts.join(', ');
  }

  /// True only when coordinates are present AND not the (0,0) "null island"
  /// default that the backend stores for addresses saved without geocoding.
  /// Navigation must fall back to the text address when this is false.
  bool get hasValidCoordinates =>
      latitude != null &&
      longitude != null &&
      !(latitude!.abs() < 0.0001 && longitude!.abs() < 0.0001);

  factory AddressModel.fromJson(Map<String, dynamic> json) {
    return AddressModel(
      label: json['label'] as String?,
      addressLine1: json['addressLine1'] as String? ?? '',
      addressLine2: json['addressLine2'] as String?,
      city: json['city'] as String?,
      pincode: json['pincode'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }
}

/// Response payload from POST /api/riders/me/job/{id}/start-drop.
/// The rider displays [otp] to facility staff, who types it into the
/// facility app to verify receipt of the bag.
class DropOtpModel {
  final String otp;
  final DateTime expiresAt;
  final int secondsRemaining;

  const DropOtpModel({
    required this.otp,
    required this.expiresAt,
    required this.secondsRemaining,
  });

  factory DropOtpModel.fromJson(Map<String, dynamic> json) {
    return DropOtpModel(
      otp: json['otp'] as String? ?? '',
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      secondsRemaining: json['secondsRemaining'] as int? ?? 0,
    );
  }
}

class ShoeItemModel {
  final String id;
  final String? shoeType;
  final String? treatmentType;
  final int pairCount;
  final String? specialInstructions;
  final String? bagLabel;
  final double unitPrice;
  final double subtotal;
  final String? status;
  final List<String> photoUrls;

  ShoeItemModel({
    required this.id,
    this.shoeType,
    this.treatmentType,
    this.pairCount = 1,
    this.specialInstructions,
    this.bagLabel,
    this.unitPrice = 0,
    this.subtotal = 0,
    this.status,
    this.photoUrls = const [],
  });

  factory ShoeItemModel.fromJson(Map<String, dynamic> json) {
    return ShoeItemModel(
      id: json['id'] as String? ?? '',
      shoeType: json['shoeType'] as String?,
      treatmentType: json['treatmentType'] as String?,
      pairCount: json['pairCount'] as int? ?? 1,
      specialInstructions: json['specialInstructions'] as String?,
      bagLabel: json['bagLabel'] as String?,
      unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String?,
      photoUrls:
          (json['photoUrls'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
    );
  }
}
