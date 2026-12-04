import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';

OrderModel _o(String status, double total, {bool awaiting = false}) =>
    OrderModel(
      id: 'o',
      orderNumber: 'PZV-1',
      status: status,
      paymentStatus: 'Pending',
      totalAmount: total,
      isExpressDelivery: false,
      createdAt: DateTime(2026, 12, 2),
      pickupSlotDisplay: '',
      isAwaitingCount: awaiting,
    );

void main() {
  test('order card says what the bill is instead of ₹0', () {
    expect(_o('Pending', 0).amountLabel, 'Bill after pickup');
    expect(_o('RiderAssigned', 0).amountLabel, 'Bill after pickup');
    expect(_o('Pending', 0, awaiting: true).amountLabel, 'Bill after pickup');
    expect(
      _o('PickedUp', 257, awaiting: true).amountLabel,
      'Bill being counted',
    );
    expect(_o('Cancelled', 0, awaiting: true).amountLabel, 'No charge');
    expect(_o('Delivered', 257).amountLabel, '₹257');
    expect(_o('Pending', 450).amountLabel, '₹450'); // items added at booking
    expect(_o('Delivered', 0).amountLabel, '₹0'); // a fully free order
  });

  test('no invoice until items are counted', () {
    final booked = OrderDetailModel.fromJson({'id': 'o1', 'items': []});
    expect(booked.hasBill, isFalse);
    final counted = OrderDetailModel.fromJson({
      'id': 'o1',
      'items': [
        {
          'id': 'i',
          'serviceName': 'Dry Clean',
          'quantity': 1,
          'pricePerPiece': 79,
        },
      ],
    });
    expect(counted.hasBill, isTrue);
    final confirming = OrderDetailModel.fromJson({
      'id': 'o1',
      'isAwaitingCount': true,
      'items': [
        {
          'id': 'i',
          'serviceName': 'Dry Clean',
          'quantity': 1,
          'pricePerPiece': 79,
        },
      ],
    });
    expect(confirming.hasBill, isFalse);
  });
}
