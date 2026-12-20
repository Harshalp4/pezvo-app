class OrderItemModel {
  final String id;
  final String serviceName;
  final String garmentTypeName;
  final String? treatmentName;
  final int quantity;
  final double pricePerPiece;
  final double subtotal;
  // Care level of this line ("regular" / "premium" / "express"); the level's
  // name is in [treatmentName]. null for services without care levels.
  final String? careLevelCode;
  // "Premium" etc. and the level's short promise ("Hand finish · …"), when
  // the server sends them. See care_promise.dart for the fallbacks.
  final String? careLevelName;
  final String? carePromise;

  const OrderItemModel({
    required this.id,
    required this.serviceName,
    required this.garmentTypeName,
    this.treatmentName,
    required this.quantity,
    required this.pricePerPiece,
    required this.subtotal,
    this.careLevelCode,
    this.careLevelName,
    this.carePromise,
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    final qty = json['quantity'] as int? ?? 1;
    final price = (json['pricePerPiece'] as num?)?.toDouble() ?? 0.0;
    return OrderItemModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      serviceName: json['serviceName'] as String? ?? '',
      garmentTypeName: json['garmentTypeName'] as String? ?? '',
      treatmentName: json['treatmentName'] as String?,
      quantity: qty,
      pricePerPiece: price,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? (price * qty),
      careLevelCode: json['careLevelCode'] as String?,
      careLevelName: _optString(json['careLevelName']),
      carePromise: _optString(json['carePromise']),
    );
  }

  static String? _optString(Object? v) {
    if (v is! String) return null;
    final s = v.trim();
    return s.isEmpty ? null : s;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'serviceName': serviceName,
      'garmentTypeName': garmentTypeName,
      'treatmentName': treatmentName,
      'quantity': quantity,
      'pricePerPiece': pricePerPiece,
      'subtotal': subtotal,
      if (careLevelCode != null) 'careLevelCode': careLevelCode,
      if (careLevelName != null) 'careLevelName': careLevelName,
      if (carePromise != null) 'carePromise': carePromise,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OrderItemModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'OrderItemModel(id: $id, service: $serviceName, garment: $garmentTypeName, qty: $quantity)';
}
