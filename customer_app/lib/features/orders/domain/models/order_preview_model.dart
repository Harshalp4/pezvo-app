/// The bill exactly as the server would compute it for an order
/// (POST /api/orders/preview — same body as POST /api/orders, nothing saved):
/// minimum-order top-up, discounts, Pezvo Cash and care levels included.
class OrderPreview {
  final double itemsSubtotal;
  final double minOrderValue;
  final double minOrderTopUp;
  final double subTotal;
  final double studentDiscount;
  final double adminDiscount;
  final double couponDiscount;
  final double expressCharge;
  final double urgentFee;
  final double walletDiscount;

  /// What the customer pays (after Pezvo Cash).
  final double totalAmount;
  final bool isExpressDelivery;
  final bool isAwaitingCount;
  final bool isGoldenHour;

  /// Golden hour bonus (₹) this booking earns on delivery (0 = none).
  final int goldenHourRupees;

  /// Cashback (whole ₹) this bill earns on delivery, and the current %.
  final int cashbackToEarn;
  final double cashbackPercent;
  final String? careLevelCode;
  final String? careLevelName;
  final int? careTurnaroundHours;
  final List<OrderPreviewLine> lines;

  const OrderPreview({
    this.itemsSubtotal = 0,
    this.minOrderValue = 0,
    this.minOrderTopUp = 0,
    this.subTotal = 0,
    this.studentDiscount = 0,
    this.adminDiscount = 0,
    this.couponDiscount = 0,
    this.expressCharge = 0,
    this.urgentFee = 0,
    this.walletDiscount = 0,
    this.totalAmount = 0,
    this.isExpressDelivery = false,
    this.isAwaitingCount = false,
    this.isGoldenHour = false,
    this.goldenHourRupees = 0,
    this.cashbackToEarn = 0,
    this.cashbackPercent = 0,
    this.careLevelCode,
    this.careLevelName,
    this.careTurnaroundHours,
    this.lines = const [],
  });

  /// The bill before the wallet comes off.
  double get totalBeforeWallet => totalAmount + walletDiscount;

  static double _d(Object? v) => (v as num?)?.toDouble() ?? 0;

  factory OrderPreview.fromJson(Map<String, dynamic> json) => OrderPreview(
    itemsSubtotal: _d(json['itemsSubtotal']),
    minOrderValue: _d(json['minOrderValue']),
    minOrderTopUp: _d(json['minOrderTopUp']),
    subTotal: _d(json['subTotal']),
    studentDiscount: _d(json['studentDiscount']),
    adminDiscount: _d(json['adminDiscount']),
    couponDiscount: _d(json['couponDiscount']),
    expressCharge: _d(json['expressCharge']),
    urgentFee: _d(json['urgentFee']),
    walletDiscount: _d(json['walletDiscount']),
    totalAmount: _d(json['totalAmount']),
    isExpressDelivery: json['isExpressDelivery'] as bool? ?? false,
    isAwaitingCount: json['isAwaitingCount'] as bool? ?? false,
    isGoldenHour: json['isGoldenHour'] as bool? ?? false,
    goldenHourRupees: (json['goldenHourRupees'] as num?)?.floor() ?? 0,
    cashbackToEarn: (json['cashbackToEarn'] as num?)?.floor() ?? 0,
    cashbackPercent: _d(json['cashbackPercent']),
    careLevelCode: json['careLevelCode'] as String?,
    careLevelName: json['careLevelName'] as String?,
    careTurnaroundHours: (json['careTurnaroundHours'] as num?)?.toInt(),
    lines:
        (json['lines'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderPreviewLine.fromJson)
            .toList(),
  );
}

class OrderPreviewLine {
  final String serviceId;
  final String? garmentTypeId;
  final String serviceName;
  final String? garmentTypeName;
  final String? careLevelCode;
  final String? careLevelName;
  final int quantity;
  final double pricePerPiece;
  final double subtotal;

  const OrderPreviewLine({
    required this.serviceId,
    this.garmentTypeId,
    this.serviceName = '',
    this.garmentTypeName,
    this.careLevelCode,
    this.careLevelName,
    this.quantity = 0,
    this.pricePerPiece = 0,
    this.subtotal = 0,
  });

  factory OrderPreviewLine.fromJson(Map<String, dynamic> json) =>
      OrderPreviewLine(
        serviceId: json['serviceId']?.toString() ?? '',
        garmentTypeId: json['garmentTypeId']?.toString(),
        serviceName: json['serviceName'] as String? ?? '',
        garmentTypeName: json['garmentTypeName'] as String?,
        careLevelCode: json['careLevelCode'] as String?,
        careLevelName: json['careLevelName'] as String?,
        quantity: (json['quantity'] as num?)?.toInt() ?? 0,
        pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble() ?? 0,
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
      );
}
