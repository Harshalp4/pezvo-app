import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/delivery_slots_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';

const _pickupSlot = '99999999-bbbb-cccc-dddd-eeeeeeeeeeee';
const _deliverySlot = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

String _day(int offset) {
  final d = DateTime.now().add(Duration(days: offset));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Future<DeliveryOptions> Function(DeliveryOptionsQuery) fetch,
) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
      couponsProvider.overrideWith((ref) async => const []),
      carePreferencesProvider.overrideWith((ref) async => const []),
      bookingDeliveryOptionsProvider.overrideWith((ref, q) => fetch(q)),
    ],
  );
  addTearDown(c.dispose);
  c.read(createOrderFlowProvider.notifier)
    ..setSlot(
      SlotModel(
        id: _pickupSlot,
        date: _day(1),
        startTime: '08:00:00',
        endTime: '10:00:00',
        available: true,
      ),
    )
    ..setAddress(
      const AddressModel(
        id: 'a1',
        label: 'Home',
        addressLine1: 'Flat 1',
        city: 'Dombivli',
        pincode: '421204',
        isDefault: true,
        type: 'home',
      ),
    );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const OrderSummaryScreen(),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  testWidgets('summary pre-selects the earliest delivery time and sends it', (
    tester,
  ) async {
    DeliveryOptionsQuery? asked;
    final c = await _pump(tester, (q) async {
      asked = q;
      return DeliveryOptions.fromJson({
        'suggested': {'date': _day(3), 'slotId': _deliverySlot},
        'days': [
          {
            'date': _day(3),
            'slots': [
              {
                'id': _deliverySlot,
                'startTime': '10:00',
                'endTime': '12:00',
                'isEarliest': true,
              },
            ],
          },
        ],
      });
    });

    expect(tester.takeException(), isNull);
    expect(asked?.pickupDate, _day(1));
    expect(asked?.pickupSlotId, _pickupSlot);
    expect(find.text('Delivery time'), findsOneWidget);
    expect(find.text('Earliest available'), findsOneWidget);
    expect(find.textContaining('10 AM–12 PM'), findsOneWidget);

    final body =
        c.read(createOrderFlowProvider.notifier).buildRequest().toJson();
    expect(body['deliveryDate'], _day(3));
    expect(body['deliverySlotId'], _deliverySlot);
  });

  testWidgets('delivery time hidden and not sent when the fetch fails', (
    tester,
  ) async {
    final c = await _pump(tester, (q) async => throw Exception('offline'));

    expect(tester.takeException(), isNull);
    expect(find.text('Delivery time'), findsNothing);
    final body =
        c.read(createOrderFlowProvider.notifier).buildRequest().toJson();
    expect(body.containsKey('deliveryDate'), isFalse);
    expect(body.containsKey('deliverySlotId'), isFalse);
  });
}
