/// GET /api/users/savings: what the customer saved with Pezvo, in rupees.
class SavingsModel {
  final double totalSaved;

  /// Legacy: coins taken off OLD orders (before Pezvo Cash). Shown only when
  /// > 0.
  final double coinSavings;
  final double studentSavings;
  final double adminSavings;
  final int orderCount;

  const SavingsModel({
    required this.totalSaved,
    this.coinSavings = 0,
    this.studentSavings = 0,
    this.adminSavings = 0,
    this.orderCount = 0,
  });

  /// Coupons and Pezvo Cash used: the rest of the total.
  double get otherSavings =>
      (totalSaved - coinSavings - studentSavings - adminSavings).clamp(
        0,
        double.infinity,
      );

  factory SavingsModel.fromJson(Map<String, dynamic> json) {
    double d(Object? v) => (v as num?)?.toDouble() ?? 0.0;
    return SavingsModel(
      totalSaved: d(json['totalSaved']),
      coinSavings: d(json['coinSavings']),
      studentSavings: d(json['studentSavings']),
      adminSavings: d(json['adminSavings']),
      orderCount: (json['orderCount'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  String toString() => 'SavingsModel(totalSaved: $totalSaved)';
}
