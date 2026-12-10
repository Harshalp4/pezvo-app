import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_item_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_confirmed_screen.dart';

OrderDetailModel _order({String? level, int? hours}) => OrderDetailModel(
  id: 'o1',
  orderNumber: 'PZV-1',
  status: 'Pending',
  paymentStatus: 'Pending',
  subTotal: 200,
  totalAmount: 200,
  careLevelCode: level?.toLowerCase(),
  careLevelName: level,
  careTurnaroundHours: hours,
  createdAt: DateTime(2026, 12, 1),
  items: const [
    OrderItemModel(
      id: 'i1',
      serviceName: 'Ironing (Steam Press)',
      garmentTypeName: 'Shirt',
      quantity: 5,
      pricePerPiece: 40,
      subtotal: 200,
    ),
  ],
);

Future<void> _pump(WidgetTester tester, OrderDetailModel order) async {
  tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [orderDetailProvider('o1').overrideWith((ref) async => order)],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const OrderConfirmedScreen(orderId: 'o1'),
      ),
    ),
  );
  // Repeating animations: pump fixed frames, never pumpAndSettle.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('confirmed ticket shows the care level and its turnaround', (
    tester,
  ) async {
    await _pump(tester, _order(level: 'Premium', hours: 72));
    expect(find.text('Ironing (Steam Press)'), findsOneWidget);
    expect(find.text('Ironing · Premium'), findsOneWidget);
    expect(find.text('Ready in 3 days'), findsOneWidget);
    expect(find.textContaining('Fresh back in about 72 hrs'), findsOneWidget);
    // Let the celebration timers finish before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('no care level: services only', (tester) async {
    await _pump(tester, _order());
    expect(find.text('Ironing (Steam Press)'), findsOneWidget);
    expect(find.textContaining('Ready in'), findsNothing);
    expect(find.textContaining('Ironing ·'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
