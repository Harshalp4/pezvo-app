/// One order bag label (GET /api/facility/orders/{id}/bag-label). Stuck on
/// the bag so any scanner finds the whole order: the QR holds only
/// `pezvo:v1:order:<id>`. Parsing is tolerant: a missing field prints less,
/// it never fails.
class BagLabelData {
  final String orderId;
  final String orderNumber;

  /// QR content, e.g. "pezvo:v1:order:<32 hex>". Falls back to the order
  /// number (lookup accepts it too).
  final String payload;
  final String? customerFirstName;
  final int garmentCount;

  /// "PREMIUM" / "EXPRESS", or null for regular.
  final String? careLabel;
  final bool isExpressDelivery;

  /// "20 Dec" — already formatted by the server; null when unknown.
  final String? pickupDateLabel;

  const BagLabelData({
    required this.orderId,
    required this.orderNumber,
    required this.payload,
    this.customerFirstName,
    this.garmentCount = 0,
    this.careLabel,
    this.isExpressDelivery = false,
    this.pickupDateLabel,
  });

  static String? _s(Object? v) {
    if (v == null) return null;
    final t = (v is String ? v : v.toString()).trim();
    return t.isEmpty ? null : t;
  }

  static int _i(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  factory BagLabelData.fromJson(Map<String, dynamic> j) {
    final number = _s(j['orderNumber']) ?? '';
    final careKind = _s(j['careKind'])?.toLowerCase();
    var care = _s(j['careLabel'])?.toUpperCase();
    care ??= switch (careKind) {
      'premium' => 'PREMIUM',
      'express' => 'EXPRESS',
      _ => null,
    };
    final express = j['isExpressDelivery'] == true;
    if (care == null && express) care = 'EXPRESS';
    var dateLabel = _s(j['pickupDateLabel']);
    if (dateLabel == null) {
      final d = DateTime.tryParse(_s(j['pickupDate']) ?? '');
      if (d != null) dateLabel = '${d.day} ${_months[d.month - 1]}';
    }
    return BagLabelData(
      orderId: _s(j['orderId']) ?? '',
      orderNumber: number,
      payload: _s(j['payload']) ?? number,
      customerFirstName: _s(j['customerFirstName']),
      garmentCount: _i(j['garmentCount']),
      careLabel: care,
      isExpressDelivery: express,
      pickupDateLabel: dateLabel,
    );
  }

  /// "5 garments" / "1 garment"; null when unknown (0).
  String? get garmentsText => garmentCount <= 0
      ? null
      : '$garmentCount garment${garmentCount == 1 ? '' : 's'}';

  /// "Picked 20 Dec"; null when unknown.
  String? get pickupText =>
      pickupDateLabel == null ? null : 'Picked $pickupDateLabel';

  /// The big number on the bag: the last part of the order number
  /// ("PZV-20261220-0010" → "0010"), which is what staff call out. The full
  /// number is printed small underneath.
  String get bigNumber {
    final parts = orderNumber.split('-');
    final last = parts.isEmpty ? '' : parts.last.trim();
    return last.isEmpty ? orderNumber : last;
  }

  /// EXPRESS prints inverted so it stands out on the rack.
  bool get isExpressMark => careLabel == 'EXPRESS';
}
