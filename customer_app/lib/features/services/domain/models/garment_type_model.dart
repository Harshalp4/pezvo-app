class GarmentTypeModel {
  final String id;
  final String serviceId;
  final String name;
  final String? emoji;
  final double? priceOverride;
  final int sortOrder;
  final bool isActive;

  /// Final per-item price at each care level, keyed by level code
  /// ("regular" / "premium" / "express"). null when the service has no levels.
  final Map<String, double>? carePrices;

  const GarmentTypeModel({
    required this.id,
    required this.serviceId,
    required this.name,
    this.emoji,
    this.priceOverride,
    required this.sortOrder,
    this.isActive = true,
    this.carePrices,
  });

  factory GarmentTypeModel.fromJson(Map<String, dynamic> json) {
    return GarmentTypeModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      serviceId: json['serviceId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      emoji: json['emoji'] as String?,
      priceOverride: (json['priceOverride'] as num?)?.toDouble(),
      sortOrder: json['sortOrder'] as int? ?? 0,
      isActive: json['isActive'] as bool? ?? true,
      carePrices: _parseCarePrices(json['carePrices']),
    );
  }

  static Map<String, double>? _parseCarePrices(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, double>{};
    raw.forEach((k, v) {
      if (v is num) out[k.toString().toLowerCase()] = v.toDouble();
    });
    return out.isEmpty ? null : out;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'serviceId': serviceId,
      'name': name,
      if (emoji != null) 'emoji': emoji,
      if (priceOverride != null) 'priceOverride': priceOverride,
      'sortOrder': sortOrder,
      'isActive': isActive,
      if (carePrices != null) 'carePrices': carePrices,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GarmentTypeModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'GarmentTypeModel(id: $id, name: $name, serviceId: $serviceId)';
}
