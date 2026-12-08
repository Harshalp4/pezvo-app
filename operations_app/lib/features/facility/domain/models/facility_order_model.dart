class FacilityOrderModel {
  final String id;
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

  FacilityOrderModel({
    required this.id,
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
  });

  /// Parsed [pickupDate], or null if missing / malformed.
  DateTime? get pickupDateTime {
    final raw = pickupDate;
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static String? _optString(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  factory FacilityOrderModel.fromJson(Map<String, dynamic> json) {
    return FacilityOrderModel(
      id: json['id'] as String,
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
    );
  }
}
