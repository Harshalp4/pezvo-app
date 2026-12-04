import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/orders/presentation/checkout_nav.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/rewards/domain/best_coupon.dart';
import 'package:pezvo_app/features/rewards/domain/models/rewards_models.dart';

CouponModel _c(
  String code,
  String type,
  double value, {
  double min = 0,
  bool used = false,
  int expiresInDays = 10,
}) => CouponModel(
  id: code,
  code: code,
  type: type,
  value: value,
  minOrderAmount: min,
  source: 'test',
  isUsed: used,
  expiresAt: DateTime(2026, 12, 1).add(Duration(days: expiresInDays)),
  createdAt: DateTime(2026, 11, 1),
);

void main() {
  final now = DateTime(2026, 12, 1);

  group('bestCoupon', () {
    test('picks the largest rupee saving when the bill is known', () {
      final best = bestCoupon(
        [
          _c('FLAT150', 'FlatDiscount', 150, min: 299),
          _c('PCT20', 'PercentDiscount', 20),
        ],
        base: 1000,
        now: now,
      );
      expect(best?.code, 'PCT20'); // 20% of 1000 = 200 > 150
    });

    test('skips coupons whose minimum is not met', () {
      final best = bestCoupon(
        [
          _c('FLAT150', 'FlatDiscount', 150, min: 299),
          _c('PCT10', 'PercentDiscount', 10),
        ],
        base: 200,
        now: now,
      );
      expect(best?.code, 'PCT10');
    });

    test('prefers flat discounts when the bill is unknown', () {
      final best = bestCoupon([
        _c('PCT50', 'PercentDiscount', 50),
        _c('FLAT100', '1', 100),
        _c('FLAT150', 'FlatDiscount', 150),
      ], now: now);
      expect(best?.code, 'FLAT150');
    });

    test('ignores used, expired and free-delivery coupons', () {
      final best = bestCoupon([
        _c('USED', 'FlatDiscount', 500, used: true),
        _c('OLD', 'FlatDiscount', 400, expiresInDays: -1),
        _c('SHIP', 'FreeDelivery', 0),
      ], now: now);
      expect(best, isNull);
    });
  });

  group('SlotModel.fromJson', () {
    test('accepts the API shape where available is a count', () {
      final s = SlotModel.fromJson({
        'id': 'd1',
        'date': '2026-12-01',
        'startTime': '18:00:00',
        'endTime': '20:00:00',
        'available': 10,
      });
      expect(s.available, isTrue);
      expect(s.remainingCount, 10);
      expect(s.shortLabel, '6–8 PM');
      expect(s.displayTime, '18:00 – 20:00');
    });

    test('a zero count is not bookable', () {
      final s = SlotModel.fromJson({
        'id': 'd2',
        'date': '2026-12-01',
        'startTime': '08:00:00',
        'endTime': '10:00:00',
        'available': 0,
      });
      expect(s.available, isFalse);
    });

    test('still accepts the legacy bool shape and 12-hour times', () {
      final s = SlotModel.fromJson({
        'id': 'd3',
        'date': '2026-12-01',
        'startTime': '11:00 AM',
        'endTime': '01:00 PM',
        'available': true,
      });
      expect(s.available, isTrue);
      expect(s.shortLabel, '11 AM–1 PM');
    });
  });

  group('CreateOrderRequest', () {
    const slotId = '6f1c2a10-1111-4b2b-9c3d-123456789abc';
    test('sends the pickup date with a real slot', () {
      final json =
          const CreateOrderRequest(
            addressId: 'a1',
            pickupSlotId: slotId,
            pickupDate: '2026-12-01',
            items: [],
          ).toJson();
      expect(json['pickupSlotId'], slotId);
      expect(json['pickupDate'], '2026-12-01');
    });

    test('sends neither slot nor date for a fallback slot', () {
      final json =
          const CreateOrderRequest(
            addressId: 'a1',
            pickupSlotId: 'fallback-2026-12-01-0',
            pickupDate: '2026-12-01',
            items: [],
          ).toJson();
      expect(json.containsKey('pickupSlotId'), isFalse);
      expect(json.containsKey('pickupDate'), isFalse);
    });
  });

  group('slotStillAhead', () {
    final now = DateTime(2026, 12, 1, 15, 30);
    test('a later slot today is still ahead', () {
      expect(slotStillAhead('2026-12-01', '16:00:00', now: now), isTrue);
    });
    test('a slot that already started is not', () {
      expect(slotStillAhead('2026-12-01', '14:00:00', now: now), isFalse);
      expect(slotStillAhead('2026-11-30', '18:00', now: now), isFalse);
    });
    test('12-hour times parse', () {
      expect(slotStillAhead('2026-12-01', '06:00 PM', now: now), isTrue);
      expect(slotStillAhead('2026-12-01', '10:00 AM', now: now), isFalse);
    });
  });
}
