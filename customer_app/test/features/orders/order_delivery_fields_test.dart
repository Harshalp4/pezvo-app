import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/orders/domain/care_promise.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/delivery_time_picker.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/order_detail_extras.dart';

const _slotId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
const _slot2 = 'bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee';
const _pickupSlot = '99999999-bbbb-cccc-dddd-eeeeeeeeeeee';

Map<String, dynamic> _base([Map<String, dynamic> extra = const {}]) => {
  'id': 'o1',
  'orderNumber': 'PZV-1',
  'status': 'InProcess',
  'paymentStatus': 'Pending',
  'subTotal': 300,
  'totalAmount': 300,
  'createdAt': '2026-12-20T05:00:00Z',
  'items': [
    {
      'id': 'i1',
      'serviceName': 'Ironing',
      'garmentTypeName': 'Shirt',
      'quantity': 2,
      'pricePerPiece': 50,
      'careLevelCode': 'premium',
      'careLevelName': 'Premium',
      'carePromise': 'Hand finish · hung on separate rack',
    },
  ],
  ...extra,
};

OrderDetailModel _order(String status, {bool slot = false, bool can = true}) =>
    OrderDetailModel.fromJson(
      _base({
        'status': status,
        'canChangeDeliverySlot': can,
        if (slot) 'deliveryDate': '2026-12-22',
        if (slot)
          'deliverySlot': {
            'id': _slotId,
            'startTime': '10:00:00',
            'endTime': '12:00:00',
          },
      }),
    );

void main() {
  group('OrderDetailModel new fields', () {
    test('present', () {
      final o = OrderDetailModel.fromJson(
        _base({
          'deliveryDate': '2026-12-22',
          'deliverySlot': {
            'id': _slotId,
            'date': '2026-12-22',
            'startTime': '10:00:00',
            'endTime': '12:00:00',
            'available': 4,
            'isGoldenHour': false,
            'goldenHourCoins': 0,
          },
          'canChangeDeliverySlot': true,
          'earliestDeliveryDate': '2026-12-21',
          'promisedBy': '2026-12-22T12:30:00Z',
          'garmentsReceivedAt': '2026-12-20T09:00:00Z',
          'garmentsReceivedCount': 7,
          'garments': [
            {
              'id': 'g1',
              'pieceCode': 'G-7KQ2M',
              'label': 'Suit',
              'componentLabel': 'Jacket',
              'colour': 'Navy',
              'description': 'Wool blend',
              'careNotes': 'Light starch',
              'conditionNotes': 'Small stain on left cuff',
              'careLevelCode': 'Premium',
              'photoUrls': ['https://cdn.example/a.jpg', '', 'not-a-url'],
            },
          ],
        }),
      );
      expect(o.deliveryDate, '2026-12-22');
      expect(o.deliverySlot!.id, _slotId);
      expect(o.deliverySlot!.date, '2026-12-22');
      expect(o.canChangeDeliverySlot, isTrue);
      expect(o.earliestDeliveryDate, '2026-12-21');
      expect(o.promisedBy, DateTime.utc(2026, 12, 22, 12, 30));
      expect(o.garmentsReceivedAt, DateTime.utc(2026, 12, 20, 9));
      expect(o.garmentsReceivedCount, 7);
      final g = o.garments.single;
      expect(g.pieceCode, 'G-7KQ2M');
      expect(g.title, 'Suit · Jacket');
      expect(g.careLevelCode, 'premium');
      expect(g.photoUrls, ['https://cdn.example/a.jpg']);
      expect(o.items.single.carePromise, startsWith('Hand finish'));
      expect(o.items.single.careLevelName, 'Premium');
      expect(o.deliveryDisplay, contains('10 AM–12 PM'));
    });

    test('missing (older server)', () {
      final o = OrderDetailModel.fromJson({
        'id': 'o1',
        'status': 'ReadyForDelivery',
      });
      expect(o.deliveryDate, isNull);
      expect(o.deliverySlot, isNull);
      expect(o.canChangeDeliverySlot, isFalse);
      expect(o.promisedBy, isNull);
      expect(o.garmentsReceivedAt, isNull);
      expect(o.garmentsReceivedCount, isNull);
      expect(o.garments, isEmpty);
      expect(o.deliveryDisplay, isNull);
      expect(o.needsDeliveryChoice, isFalse);
    });

    test('malformed values are ignored', () {
      final o = OrderDetailModel.fromJson(
        _base({
          'deliveryDate': 'soon',
          'deliverySlot': 'x',
          'canChangeDeliverySlot': 'yes',
          'promisedBy': 12,
          'garmentsReceivedAt': 'nope',
          'garmentsReceivedCount': 'seven',
          'garments': {'id': 'g1'},
          'items': [
            {'id': 'i1', 'carePromise': 5, 'careLevelName': '  '},
          ],
        }),
      );
      expect(o.deliveryDate, isNull);
      expect(o.deliverySlot, isNull);
      expect(o.canChangeDeliverySlot, isFalse);
      expect(o.promisedBy, isNull);
      expect(o.garmentsReceivedAt, isNull);
      expect(o.garmentsReceivedCount, isNull);
      expect(o.garments, isEmpty);
      expect(o.items.single.carePromise, isNull);
      expect(o.items.single.careLevelName, isNull);
    });

    test('garment list skips junk entries', () {
      final list = OrderGarment.listFrom([
        null,
        'g',
        {'label': 'Shirt'}, // no id / code
        {'pieceCode': 'G-1', 'label': 'Shirt', 'componentLabel': 'Shirt'},
      ]);
      expect(list, hasLength(1));
      expect(list.single.id, 'G-1');
      expect(list.single.title, 'Shirt');
    });

    test('order list delivery fields', () {
      final m = OrderModel.fromJson({
        'id': 'o1',
        'deliveryDate': '2026-12-22',
        'deliverySlotDisplay': '10:00 AM – 12:00 PM',
      });
      expect(m.deliveryLabel, endsWith('· 10:00 AM – 12:00 PM'));
      expect(OrderModel.fromJson({'id': 'o1'}).deliveryLabel, isNull);
      expect(
        OrderModel.fromJson({'id': 'o1', 'deliveryDate': 7}).deliveryLabel,
        isNull,
      );
    });
  });

  group('"Choose a delivery time" card rule', () {
    test('ready + no slot → shown', () {
      expect(_order('ReadyForDelivery').needsDeliveryChoice, isTrue);
    });
    test('facility stage Ready counts as ready', () {
      final o = OrderDetailModel.fromJson(
        _base({
          'status': 'InProcess',
          'facilityStage': 'Ready',
          'canChangeDeliverySlot': true,
        }),
      );
      expect(o.needsDeliveryChoice, isTrue);
    });
    test('ready with a slot → hidden', () {
      expect(_order('ReadyForDelivery', slot: true).needsDeliveryChoice, false);
    });
    test('not ready → hidden', () {
      expect(_order('InProcess').needsDeliveryChoice, isFalse);
      expect(_order('OutForDelivery').needsDeliveryChoice, isFalse);
    });
    test('server says it can\'t change → hidden', () {
      expect(_order('ReadyForDelivery', can: false).needsDeliveryChoice, false);
    });
  });

  group('premium header', () {
    test('any premium/express line or the order level', () {
      expect(_order('InProcess').hasPremiumCare, isTrue);
      expect(
        OrderDetailModel.fromJson({
          'id': 'o',
          'careLevelCode': 'express',
        }).hasPremiumCare,
        isTrue,
      );
      expect(
        OrderDetailModel.fromJson({
          'id': 'o',
          'careLevelCode': 'regular',
          'items': [
            {'id': 'i', 'careLevelCode': 'regular'},
          ],
        }).hasPremiumCare,
        isFalse,
      );
    });
  });

  group('care promise', () {
    test('server wording wins', () {
      expect(
        carePromiseFor(promise: ' Ready by 6 PM ', code: 'express'),
        'Ready by 6 PM',
      );
    });
    test('fallbacks', () {
      expect(carePromiseFor(code: 'regular'), regularCarePromise);
      expect(carePromiseFor(code: 'Premium', promise: ''), premiumCarePromise);
      expect(
        carePromiseFor(code: 'express', turnaroundHours: 24),
        'Ready in 24 hrs',
      );
      final local = DateTime(2026, 12, 22, 18);
      expect(
        carePromiseFor(code: 'express', promisedBy: local),
        'Ready by 6:00 PM, 22 Dec',
      );
      expect(carePromiseFor(code: 'express'), isNull);
      expect(carePromiseFor(code: null), isNull);
      expect(carePromiseFor(code: 'gold'), isNull);
    });
    test('names', () {
      expect(careLevelDisplayName('premium'), 'Premium');
      expect(
        careLevelDisplayName('express', 'Premium Express'),
        'Premium Express',
      );
      expect(careLevelDisplayName(null), isNull);
    });
  });

  group('create request delivery fields', () {
    test('included when chosen', () {
      const r = CreateOrderRequest(
        addressId: 'a',
        items: [],
        delivery: DeliveryChoice(date: '2026-12-22', slotId: _slotId),
      );
      final j = r.toJson();
      expect(j['deliveryDate'], '2026-12-22');
      expect(j['deliverySlotId'], _slotId);
    });
    test('omitted when not chosen or not a real slot id', () {
      const none = CreateOrderRequest(addressId: 'a', items: []);
      expect(none.toJson().containsKey('deliveryDate'), isFalse);
      expect(none.toJson().containsKey('deliverySlotId'), isFalse);
      const bad = CreateOrderRequest(
        addressId: 'a',
        items: [],
        delivery: DeliveryChoice(date: '2026-12-22', slotId: 'fallback-1'),
      );
      expect(bad.toJson().containsKey('deliverySlotId'), isFalse);
    });

    test('flow sends the window only for the booking it was picked for', () {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n =
          c.read(createOrderFlowProvider.notifier)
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
            )
            ..setSlot(
              const SlotModel(
                id: _pickupSlot,
                date: '2026-12-21',
                startTime: '08:00:00',
                endTime: '10:00:00',
                available: true,
              ),
            );
      expect(n.buildRequest().toJson().containsKey('deliveryDate'), isFalse);

      final q = c.read(createOrderFlowProvider).deliveryQuery()!;
      expect(q.pickupDate, '2026-12-21');
      expect(q.pickupSlotId, _pickupSlot);
      n.setDeliveryChoice(
        const DeliveryChoice(date: '2026-12-22', slotId: _slotId),
        query: q,
      );
      expect(n.buildRequest().toJson()['deliverySlotId'], _slotId);

      // Pickup moved: the old window is stale and isn't sent.
      n.setSlot(
        const SlotModel(
          id: _slot2,
          date: '2026-12-23',
          startTime: '08:00:00',
          endTime: '10:00:00',
          available: true,
        ),
      );
      expect(n.buildRequest().toJson().containsKey('deliverySlotId'), isFalse);

      n.clearDeliveryChoice();
      expect(c.read(createOrderFlowProvider).deliveryChoice, isNull);
    });
  });

  group('widgets', () {
    final options = DeliveryOptions.fromJson({
      'suggested': {'date': '2026-12-22', 'slotId': _slotId},
      'days': [
        {
          'date': '2026-12-22',
          'label': 'Tomorrow',
          'slots': [
            {
              'id': _slotId,
              'startTime': '10:00',
              'endTime': '12:00',
              'isEarliest': true,
            },
            {
              'id': _slot2,
              'startTime': '12:00',
              'endTime': '14:00',
              'isFull': true,
            },
          ],
        },
        {
          'date': '2026-12-23',
          'label': 'Wed 23 Dec',
          'slots': [
            {
              'id': _slot2,
              'startTime': '16:00',
              'endTime': '18:00',
              'isTooEarly': true,
            },
          ],
        },
      ],
    });

    testWidgets('picker shows only selectable windows, tags the earliest', (
      tester,
    ) async {
      DeliveryChoice? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: DeliverySlotPicker(
              options: options,
              selected: options.initialChoice,
              onChanged: (c) => picked = c,
            ),
          ),
        ),
      );
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('Wed 23 Dec'), findsNothing); // only a too-early slot
      expect(find.text('10 AM–12 PM'), findsOneWidget);
      expect(find.text('12–2 PM'), findsNothing); // full
      expect(find.text('Earliest available'), findsOneWidget);
      await tester.tap(find.text('10 AM–12 PM'));
      expect(picked?.slotId, _slotId);
    });

    testWidgets('choose-delivery card and garments render', (tester) async {
      final order = OrderDetailModel.fromJson(
        _base({
          'garments': [
            {
              'id': 'g1',
              'pieceCode': 'G-7KQ2M',
              'label': 'Shirt',
              'colour': 'White',
              'conditionNotes': 'Button missing',
              'careLevelCode': 'premium',
            },
          ],
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  const ChooseDeliveryCard(orderId: 'o1'),
                  GarmentsSection(garments: order.garments),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Your clothes are ready'), findsOneWidget);
      expect(find.text('Shirt'), findsOneWidget);
      expect(find.text('White · Tag G-7KQ2M'), findsOneWidget);
      expect(find.text('Noted at intake: Button missing'), findsOneWidget);
      expect(find.text('★ Premium'), findsOneWidget);
    });
  });
}
