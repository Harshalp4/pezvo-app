import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tspl.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

const _ironId = '60000000-0000-0000-0000-000000000002';
const _washId = 'wash';
const _shirt = 'g-shirt';
const _trouser = 'g-trouser';

Map<String, dynamic> _level(
  String code,
  String name,
  double perPiece, {
  int? hours,
  bool isDefault = false,
  int sort = 0,
}) => {
  'id': 'l-$code',
  'code': code,
  'name': name,
  'benefits': 'b',
  'priceMultiplier': 1,
  'turnaroundHours': hours,
  'coinMultiplier': 1,
  'isDefault': isDefault,
  'badgeText': null,
  'sortOrder': sort,
  'pricePerPiece': perPiece,
  'fromPrice': perPiece,
};

/// GET /api/services shaped like the seeded catalogue: ironing has levels,
/// wash doesn't (and is an "older" response without any care fields).
final _services = <Map<String, dynamic>>[
  {
    'id': _ironId,
    'name': 'Steam Press',
    'displayName': 'Ironing (Steam Press)',
    'pricePerPiece': 19,
    'careLevelsEnabled': true,
    'careLevels': [
      _level('regular', 'Regular', 15, hours: 48, sort: 1),
      _level('premium', 'Premium', 22, hours: 48, isDefault: true, sort: 2),
      _level('express', 'Premium Express', 32, hours: 24, sort: 3),
    ],
    'garmentTypes': [
      {
        'id': _shirt,
        'name': 'Shirt',
        'priceOverride': null,
        'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
      },
      {
        'id': _trouser,
        'name': 'Trouser',
        'priceOverride': 25,
        'carePrices': {'regular': 20, 'premium': 29, 'express': 43},
      },
    ],
  },
  {
    'id': _washId,
    'name': 'Wash & Fold',
    'pricePerPiece': 40,
    'garmentTypes': [
      {'id': 'g-towel', 'name': 'Towel', 'priceOverride': 30},
    ],
  },
];

void main() {
  group('care level models', () {
    test('rider assignment order + items parse care fields', () {
      final o = AssignmentOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Confirmed',
        'careLevelCode': 'Premium',
        'careLevelName': 'Premium',
        'careTurnaroundHours': 48,
        'items': [
          {
            'serviceId': _ironId,
            'garmentTypeId': _shirt,
            'quantity': 2,
            'pricePerPiece': 22,
            'careLevelCode': 'premium',
          },
        ],
      });
      expect(o.careLevelCode, 'premium');
      expect(o.careLevelName, 'Premium');
      expect(o.careTurnaroundHours, 48);
      expect(o.items.single.careLevelCode, 'premium');
    });

    test('older payloads without care fields still parse', () {
      final o = AssignmentOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Confirmed',
        'items': [
          {'serviceId': _ironId, 'quantity': 1, 'pricePerPiece': 19},
        ],
      });
      expect(o.careLevelCode, isNull);
      expect(o.careTurnaroundHours, isNull);
      expect(o.items.single.careLevelCode, isNull);

      final f = FacilityOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Washing',
      });
      expect(f.careLevelCode, isNull);

      final p = PieceModel.fromJson({'id': 'p1'});
      expect(p.careLevel, isNull);
    });

    test('facility list / detail / piece / garment line parse care fields', () {
      final f = FacilityOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Washing',
        'careLevelCode': 'express',
        'careLevelName': 'Premium Express',
        'careTurnaroundHours': 24,
      });
      expect(f.careLevelCode, 'express');
      expect(f.careLevelName, 'Premium Express');
      expect(f.careTurnaroundHours, 24);

      final d = FacilityOrderDetailModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'customerName': 'Priya',
        'status': 'Washing',
        'createdAt': '2026-12-08T10:00:00Z',
        'careLevelCode': 'regular',
        'careLevelName': 'Regular',
        'careTurnaroundHours': null,
        'items': [
          {
            'serviceName': 'Steam Press',
            'garmentTypeName': 'Shirt',
            'quantity': 1,
            'careLevelCode': 'regular',
          },
        ],
      });
      expect(d.careLevelCode, 'regular');
      expect(d.careTurnaroundHours, isNull);
      expect(d.items.single.careLevelCode, 'regular');

      expect(
        PieceModel.fromJson({'id': 'p1', 'careLevel': 'premium'}).careLevel,
        'premium',
      );
      expect(
        GarmentLine.fromJson({
          'orderItemId': 'i1',
          'careLevelCode': 'express',
        }).careLevelCode,
        'express',
      );
    });
  });

  group('operator dashboard orders', () {
    test('every source carries the care level for the card tag', () {
      AssignmentModel a(String status) => AssignmentModel.fromJson({
        'id': 'as1',
        'type': 'Pickup',
        'status': status,
        'order': {
          'id': 'o1',
          'orderNumber': 'PZV-1',
          'status': 'Confirmed',
          'careLevelCode': 'Premium',
        },
      });
      expect(
        OperatorOrder.fromPickupAssignment(a('Accepted')).careLevelCode,
        'premium',
      );
      expect(
        OperatorOrder.fromAvailablePickup(a('Pending')).careLevelCode,
        'premium',
      );
      expect(
        OperatorOrder.fromDeliveryAssignment(a('Accepted')).careLevelCode,
        'premium',
      );
      expect(
        OperatorOrder.fromFacilityOrder(
          FacilityOrderModel.fromJson({
            'id': 'o1',
            'orderNumber': 'PZV-1',
            'status': 'Washing',
            'careLevelCode': 'express',
          }),
        ).careLevelCode,
        'express',
      );
      expect(
        OperatorOrder.fromFacilityOrder(
          FacilityOrderModel.fromJson({
            'id': 'o1',
            'orderNumber': 'PZV-1',
            'status': 'Washing',
          }),
        ).careLevelCode,
        isNull,
      );
    });
  });

  group('catalogue pricing', () {
    final catalog = CareCatalog.fromServices(_services);

    test('parses levels, display name and per-garment level prices', () {
      final iron = catalog[_ironId]!;
      expect(iron.hasLevels, isTrue);
      expect(iron.label, 'Ironing (Steam Press)');
      expect(iron.levels.map((l) => l.code), ['regular', 'premium', 'express']);
      expect(iron.defaultLevel!.code, 'premium');
      expect(catalog[_washId]!.hasLevels, isFalse);
      expect(catalog.levels.length, 3);
    });

    test('level price, plain price and fallbacks', () {
      expect(
        catalog.price(serviceId: _ironId, garmentTypeId: _shirt, levelCode: 'premium'),
        22,
      );
      expect(
        catalog.price(serviceId: _ironId, garmentTypeId: _trouser, levelCode: 'regular'),
        20,
      );
      // No level: plain (priceOverride ?? service price).
      expect(catalog.price(serviceId: _ironId, garmentTypeId: _shirt), 19);
      expect(catalog.price(serviceId: _ironId, garmentTypeId: _trouser), 25);
      // No garment type: the level's per-piece rate.
      expect(catalog.price(serviceId: _ironId, levelCode: 'express'), 32);
      // Services without levels ignore any level.
      expect(
        catalog.price(serviceId: _washId, garmentTypeId: 'g-towel', levelCode: 'premium'),
        30,
      );
      // Unknown service: fallback.
      expect(catalog.price(serviceId: 'x', fallback: 7), 7);
    });

    test('care levels disabled -> no levels even if the list is sent', () {
      final c = CareCatalog.fromServices([
        {..._services.first, 'careLevelsEnabled': false},
      ]);
      expect(c.anyLevels, isFalse);
    });

    test('totals re-price levelled lines only', () {
      final lines = [
        const CareLine(serviceId: _ironId, garmentTypeId: _shirt, quantity: 8, levelCode: 'premium', fallbackPrice: 22),
        const CareLine(serviceId: _ironId, garmentTypeId: _trouser, quantity: 5, levelCode: 'premium', fallbackPrice: 29),
        const CareLine(serviceId: _washId, garmentTypeId: 'g-towel', quantity: 2, fallbackPrice: 30),
      ];
      expect(careTotal(catalog, lines), 8 * 22 + 5 * 29 + 60);
      expect(careTotal(catalog, lines, atLevel: 'regular'), 8 * 15 + 5 * 20 + 60);
      expect(careTotal(catalog, lines, atLevel: 'express'), 8 * 32 + 5 * 43 + 60);
    });

    test('legacy lines (no level) keep their booked price', () {
      const line = CareLine(serviceId: _ironId, garmentTypeId: _shirt, quantity: 3, fallbackPrice: 18);
      expect(careTotal(catalog, [line]), 54);
    });

    test('effective line level: switch wins, else line, else order', () {
      expect(
        effectiveLineLevel(catalog: catalog, serviceId: _ironId, lineLevel: 'premium', orderLevel: 'premium', orderLevelOverride: 'regular'),
        'regular',
      );
      expect(
        effectiveLineLevel(catalog: catalog, serviceId: _ironId, lineLevel: 'express', orderLevel: 'premium'),
        'express',
      );
      expect(
        effectiveLineLevel(catalog: catalog, serviceId: _ironId, orderLevel: 'premium'),
        'premium',
      );
      expect(
        effectiveLineLevel(catalog: catalog, serviceId: _ironId),
        isNull,
      );
      expect(
        effectiveLineLevel(catalog: catalog, serviceId: _washId, orderLevel: 'premium'),
        isNull,
      );
    });

    test('item payload carries careLevel only for levelled services', () {
      expect(
        careItemPayload(catalog: catalog, serviceId: _ironId, garmentTypeId: _shirt, quantity: 8, levelCode: 'regular'),
        {'serviceId': _ironId, 'garmentTypeId': _shirt, 'quantity': 8, 'careLevel': 'regular'},
      );
      expect(
        careItemPayload(catalog: catalog, serviceId: _washId, garmentTypeId: 'g-towel', quantity: 2, levelCode: 'regular'),
        {'serviceId': _washId, 'garmentTypeId': 'g-towel', 'quantity': 2},
      );
      expect(
        careItemPayload(catalog: catalog, serviceId: _ironId, garmentTypeId: _shirt, quantity: 1),
        isNot(contains('careLevel')),
      );
    });

    test('tag text per code', () {
      expect(careLevelTagText('regular'), 'REGULAR');
      expect(careLevelTagText('Premium'), 'PREMIUM');
      expect(careLevelTagText('express'), 'EXPRESS');
      expect(careLevelTagText(null), isNull);
      expect(careLevelTagText(''), isNull);
    });
  });

  group('shop promised-by', () {
    FacilityOrderModel order({int? careHours, bool express = false}) =>
        FacilityOrderModel(
          id: 'o1',
          orderNumber: 'PZV-1',
          customerName: 'A',
          garmentCount: 2,
          serviceNames: const [],
          status: 'Washing',
          isExpressDelivery: express,
          pickupCompletedAt: DateTime(2026, 12, 8, 10),
          careTurnaroundHours: careHours,
        );
    const h = TurnaroundHours(standard: 48, express: 24);

    test('uses the care level hours when present', () {
      expect(promisedBy(order(careHours: 24, express: true), h), DateTime(2026, 12, 9, 10));
      expect(promisedBy(order(careHours: 72), h), DateTime(2026, 12, 11, 10));
    });

    test('falls back to standard / express hours', () {
      expect(promisedBy(order(), h), DateTime(2026, 12, 10, 10));
      expect(promisedBy(order(express: true), h), DateTime(2026, 12, 9, 10));
    });
  });

  group('garment tag labels', () {
    PieceModel piece(String? level) => PieceModel.fromJson({
      'id': 'p1',
      'pieceCode': 'G-7KQ2MX',
      'payload': 'pezvo:v1:piece:p1',
      'orderNumber': 'PZV-20261208-0001',
      'serviceName': 'Steam Press',
      'garmentTypeName': 'Shirt',
      'routeAbbrev': 'I',
      'careLevel': level,
    });

    test('label data carries the level short text, none for null', () {
      final t = TagLabelData.fromPiece(piece('premium'));
      expect(t.careLevelText, 'PREMIUM');
      expect(t.isExpressCare, isFalse);
      expect(TagLabelData.fromPiece(piece('express')).isExpressCare, isTrue);
      expect(TagLabelData.fromPiece(piece(null)).careLevelText, isNull);
    });

    test('TSPL prints the level on the order line; EXPRESS inverted', () {
      const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
      final premium = b.label(TagLabelData.fromPiece(piece('premium')));
      expect(premium, contains('"PREMIUM"'));
      expect(premium, contains('"#PZV-20261208-0001"'));
      expect(premium, isNot(contains('REVERSE')));

      final express = b.label(TagLabelData.fromPiece(piece('express')));
      expect(express, contains('"EXPRESS"'));
      expect(express, contains(RegExp(r'^REVERSE \d+,\d+,\d+,22\r$', multiLine: true)));

      final plain = b.label(TagLabelData.fromPiece(piece(null)));
      expect(plain, isNot(contains('REGULAR')));
      expect(plain, isNot(contains('PREMIUM')));
      expect(plain, isNot(contains('EXPRESS')));
    });

    test('TSPL level stays inside narrow labels and keeps the order tail', () {
      const b = TsplLabelBuilder(widthMm: 38, heightMm: 25);
      final l = b.label(TagLabelData.fromPiece(piece('regular')));
      expect(l, contains('"REGULAR"'));
      // Order number shortened from the front: the tail tells orders apart.
      expect(l, contains(RegExp(r'"#\S*-0001"')));
      for (final m in RegExp(r'^TEXT (\d+),(\d+),"2",0,1,1,"([^"]*)"', multiLine: true).allMatches(l)) {
        final x = int.parse(m[1]!);
        expect(x + m[3]!.length * 12, lessThanOrEqualTo(b.widthDots), reason: m[0]);
      }
    });

    test('PDF label builds with and without a level', () async {
      final bytes = await buildTagPdf(
        [
          TagLabelData.fromPiece(piece('express')),
          TagLabelData.fromPiece(piece(null)),
        ],
        LabelSpec.fallback,
      );
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'/Type\s*/Page[^s]').allMatches(text).length, 2);
    });
  });

  group('CareLevelTag', () {
    testWidgets('renders the short text, nothing for older orders', (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CareLevelTag(code: 'premium'),
                CareLevelTag(code: 'express'),
                CareLevelTag(code: null),
              ],
            ),
          ),
        ),
      );
      expect(find.text('PREMIUM'), findsOneWidget);
      expect(find.text('EXPRESS'), findsOneWidget);
      expect(find.text('REGULAR'), findsNothing);
      expect(find.byIcon(Icons.bolt), findsOneWidget);
    });
  });
}
