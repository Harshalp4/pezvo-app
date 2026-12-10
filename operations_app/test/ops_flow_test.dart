import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';

AssignmentModel _job(String type, String status, {double total = 0, String pay = 'Pending'}) =>
    AssignmentModel(
      id: 'a1',
      type: type,
      status: status,
      order: AssignmentOrderModel(
        id: 'o1',
        orderNumber: 'PZV-1',
        status: 'Confirmed',
        garmentCount: 3,
        totalAmount: total,
        paymentStatus: pay,
      ),
    );

FacilityOrderModel _order(String status,
        {DateTime? pickedUp, bool express = false}) =>
    FacilityOrderModel(
      id: 'o1',
      orderNumber: 'PZV-1',
      customerName: 'A',
      garmentCount: 2,
      serviceNames: const [],
      status: status,
      isExpressDelivery: express,
      pickupCompletedAt: pickedUp,
    );

void main() {
  group('riderNextStep', () {
    test('pickup steps follow assignment status', () {
      expect(riderNextStep(_job('Pickup', 'Offered')).route, '/rider/offer');
      final start = riderNextStep(_job('Pickup', 'Accepted'));
      expect(start.actionLabel, 'Start pickup');
      expect(start.progressLabel, 'Step 2 of 4');
      expect(start.route, '/rider/job/a1/navigate');
      expect(riderNextStep(_job('Pickup', 'InProgress')).route,
          '/rider/job/a1/garment-confirm');
      expect(riderNextStep(_job('Pickup', 'InTransitToFacility')).actionLabel,
          'Drop at shop');
      final done = riderNextStep(_job('Pickup', 'ReceivedAtFacility'));
      expect(done.isDone, isTrue);
      expect(done.hasAction, isFalse);
    });

    test('delivery steps and unpaid label', () {
      expect(riderNextStep(_job('Delivery', 'Accepted')).actionLabel,
          'Start delivery');
      expect(riderNextStep(_job('Delivery', 'InProgress')).actionLabel,
          'Get delivery OTP');
      expect(
          riderNextStep(_job('Delivery', 'InProgress', total: 250))
              .actionLabel,
          'Collect ₹250 & get code');
      expect(riderNextStep(_job('Delivery', 'Completed')).isDone, isTrue);
    });
  });

  group('shop flow', () {
    test('next action maps real statuses only', () {
      expect(shopNextAction('PickedUp').kind, ShopActionKind.checkIn);
      expect(shopNextAction('PickedUp', handedOver: false).hasAction, isFalse);
      expect(shopNextAction('AtFacility').targetStatus, 'Washing');
      expect(shopNextAction('Washing').targetStatus, 'Ironing');
      expect(shopNextAction('Ironing').targetStatus, 'Ready');
      expect(shopNextAction('Ready').kind, ShopActionKind.dispatch);
      expect(shopNextAction('OutForDelivery').hasAction, isFalse);
      expect(shopNextAction('Confirmed').hasAction, isFalse);
    });

    test('late and due today use standard vs express hours', () {
      const h = TurnaroundHours(standard: 48, express: 24);
      final now = DateTime(2026, 12, 10, 12);
      final std = _order('Washing', pickedUp: DateTime(2026, 12, 8, 14));
      expect(promisedBy(std, h), DateTime(2026, 12, 10, 14));
      expect(isPastPromise(std, h, now), isFalse);
      expect(isDueToday(std, h, now), isTrue);

      final exp = _order('Washing',
          pickedUp: DateTime(2026, 12, 9, 10), express: true);
      expect(isPastPromise(exp, h, now), isTrue);

      expect(isPastPromise(_order('Delivered', pickedUp: DateTime(2026, 12, 1)), h, now),
          isFalse);
      expect(promisedBy(_order('Confirmed'), h), isNull);
    });
  });
}
