import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';

void main() {
  test('order date wins over reusable slot date', () {
    final order = OrderDetailModel.fromJson({
      'pickupDate': '2026-09-12',
      'pickupSlot': {
        'id': 'slot',
        'date': null,
        'startTime': '08:00',
        'endTime': '10:00',
      },
    });
    expect(order.pickupSlot?.date, '2026-09-12');
    expect(order.pickupSlot?.displayTime, '8–10 AM');
    expect(order.pickupSlot?.displayFull, endsWith('· 8–10 AM'));
  });
}
