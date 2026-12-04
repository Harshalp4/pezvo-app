import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_detail_screen.dart';

// A booked (not yet picked up) order, as returned by GET /api/orders/{id}.
Map<String, dynamic> _json({String status = 'Pending'}) {
  final m =
      jsonDecode(
            File('test/features/orders/pending_order.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  return {...m, 'status': status};
}

const _addresses = [
  AddressModel(
    id: 'a1',
    label: 'Work',
    addressLine1: 'Test Tower 5',
    city: 'Dombivli',
    pincode: '421204',
    isDefault: false,
    type: 'work',
  ),
  AddressModel(
    id: 'a2',
    label: 'Home',
    addressLine1: 'urb, 123',
    city: 'Thane',
    pincode: '400706',
    isDefault: true,
    type: 'home',
  ),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  Future<void> pump(WidgetTester tester, String status) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderDetailProvider('o1').overrideWith(
            (ref) async => OrderDetailModel.fromJson(_json(status: status)),
          ),
          homeAddressesProvider.overrideWith((ref) async => _addresses),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const OrderDetailScreen(orderId: 'o1'),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a booked order offers Edit order with all options', (
    tester,
  ) async {
    await pump(tester, 'Pending');
    expect(find.text('Change'), findsNWidgets(2)); // time + address
    await tester.tap(find.text('Edit order'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Change pickup time'), findsOneWidget);
    expect(find.text('Change address'), findsOneWidget);
    expect(find.text('Add items'), findsOneWidget);
    expect(find.text('Cancel order'), findsOneWidget);
  });

  testWidgets('Change address lists saved addresses and Add new', (
    tester,
  ) async {
    await pump(tester, 'Pending');
    await tester.tap(find.text('Change').last);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Change pickup address'), findsOneWidget);
    expect(find.text('Current'), findsOneWidget);
    expect(find.text('Add new address'), findsOneWidget);
    expect(find.text('Keep this address'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pump();
    expect(find.text('Use this address'), findsOneWidget);
  });

  testWidgets('after pickup there is nothing to edit', (tester) async {
    await pump(tester, 'InProcess');
    expect(find.text('Edit order'), findsNothing);
    expect(find.text('Change'), findsNothing);
  });
}
