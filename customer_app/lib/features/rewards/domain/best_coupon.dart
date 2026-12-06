import 'models/rewards_models.dart';

/// Mirror of the backend's OrderService.ComputeRewardDiscount so previews match,
/// to the rupee, what the API charges when the order already has items.
/// `base` is the bill after coins + student discounts.
double couponDiscountFor(CouponModel c, double base) {
  switch (c.type) {
    case '0':
    case 'PercentDiscount':
      // Round to 2dp to match the server's Math.Round(base * value / 100, 2).
      return double.parse((base * c.value / 100).toStringAsFixed(2));
    case '2':
    case 'FreeDelivery':
      // Delivery is already free in the app, so no rupee discount to show.
      return 0;
    case '1':
    case 'FlatDiscount':
    default:
      return c.value < base ? c.value : base;
  }
}

bool _isFreeDelivery(CouponModel c) =>
    c.type == '2' || c.type == 'FreeDelivery';

bool _isPercent(CouponModel c) => c.type == '0' || c.type == 'PercentDiscount';

/// Picks the coupon that saves the customer the most.
///
/// * With a known [base] (itemised order): only coupons whose minimum is met,
///   ranked by the exact rupee discount.
/// * Without a base (count-at-pickup booking): the bill is unknown, so flat
///   discounts rank by their value first, then percentage coupons by percent.
///
/// Used, expired and free-delivery coupons (delivery is already free) are
/// never chosen. Returns null when nothing qualifies.
CouponModel? bestCoupon(
  Iterable<CouponModel> coupons, {
  double? base,
  double? itemsTotal,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final usable =
      coupons
          .where((c) => !c.isUsed && c.expiresAt.isAfter(at))
          .where((c) => !_isFreeDelivery(c) && c.value > 0)
          // The free order (stamp card) is kept for when the customer
          // chooses it, never auto-applied to a small bill.
          .where((c) => c.source != 'loyalty')
          .toList();
  if (usable.isEmpty) return null;

  if (base != null) {
    CouponModel? best;
    var bestSaving = 0.0;
    for (final c in usable) {
      // The minimum is checked on the items total, like the API.
      if ((itemsTotal ?? base) < c.minOrderAmount) continue;
      final saving = couponDiscountFor(c, base);
      if (saving > bestSaving) {
        best = c;
        bestSaving = saving;
      }
    }
    return best;
  }

  final flats =
      usable.where((c) => !_isPercent(c)).toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  if (flats.isNotEmpty) return flats.first;
  final percents =
      usable.where(_isPercent).toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  return percents.isEmpty ? null : percents.first;
}
