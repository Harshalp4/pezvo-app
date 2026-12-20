import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/ops_filter_bar.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/domain/rider_job_tags.dart';

/// A simple row for the generic helpers.
class _Row {
  final String id;
  final OpsTags tags;
  const _Row(this.id, this.tags);
}

OpsSlot _slot(String start, String end, {String? date}) =>
    OpsSlot.parse(date: date, start: start, end: end)!;

_Row _r(
  String id, {
  CareKind care = CareKind.regular,
  OpsSlot? slot,
  String? area,
}) =>
    _Row(id, OpsTags(care: care, slot: slot, area: area));

List<String> _ids(Iterable<_Row> rows) => [for (final r in rows) r.id];
OpsTags _t(_Row r) => r.tags;

void main() {
  // 2:30 PM on 20 Dec 2026.
  final now = DateTime(2026, 12, 20, 14, 30);
  const today = '2026-12-20';

  group('care kind', () {
    test('express delivery wins', () {
      expect(
        computeCareKind(isExpressDelivery: true, lineLevels: ['regular']),
        CareKind.express,
      );
    });

    test('any express line makes the order Express', () {
      expect(
        computeCareKind(lineLevels: ['regular', 'premium', 'Express']),
        CareKind.express,
      );
    });

    test('any premium line makes it Premium, else Regular', () {
      expect(computeCareKind(lineLevels: ['regular', 'premium']), CareKind.premium);
      expect(computeCareKind(lineLevels: ['regular', null]), CareKind.regular);
      expect(computeCareKind(), CareKind.regular);
    });

    test('before counting, the booked level decides', () {
      expect(computeCareKind(orderLevel: 'premium'), CareKind.premium);
      expect(computeCareKind(orderLevel: 'express'), CareKind.express);
      // Counted lines override the booked level.
      expect(
        computeCareKind(orderLevel: 'premium', lineLevels: ['regular']),
        CareKind.regular,
      );
    });

    test('API careKind is used when sent; unknown values fall back', () {
      expect(computeCareKind(apiCareKind: 'premium'), CareKind.premium);
      expect(
        computeCareKind(apiCareKind: 'banana', lineLevels: ['express']),
        CareKind.express,
      );
    });

    test('rank and cues', () {
      expect(careKindRank(CareKind.express) < careKindRank(CareKind.premium), isTrue);
      expect(careKindRank(CareKind.premium) < careKindRank(CareKind.regular), isTrue);
      expect(careHandlingCue(CareKind.premium, CareCueFor.riderPickup),
          "Use garment bag · hang, don't fold");
      expect(careHandlingCue(CareKind.premium, CareCueFor.riderDelivery),
          'Premium delivery · handle with care');
      expect(careHandlingCue(CareKind.premium, CareCueFor.shop),
          'Hand finish · separate rack');
      expect(careHandlingCue(CareKind.regular, CareCueFor.shop), isNull);
      expect(premiumCountLine(3, 5), '3 of 5 premium');
      expect(premiumCountLine(0, 5), isNull);
      expect(premiumCountLine(2, 0), isNull);
    });
  });

  group('models read the new fields and survive old responses', () {
    test('facility order with new fields', () {
      final o = FacilityOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Washing',
        'careKind': 'premium',
        'area': '  dombivli   east ',
        'premiumItemCount': 3,
        'totalItemCount': 5,
        'pickupDate': today,
        'pickupStart': '14:00',
        'pickupEnd': '16:00',
      });
      expect(o.careKind, CareKind.premium);
      expect(o.area, 'Dombivli East');
      expect(o.opsTags.premiumCount, 3);
      expect(o.slot!.timeLabel, '2–4 PM');
    });

    test('old facility response: no new fields, 24h slot range', () {
      final o = FacilityOrderModel.fromJson({
        'id': 'o1',
        'orderNumber': 'PZV-1',
        'status': 'Washing',
        'isExpressDelivery': true,
        'pickupSlot': '08:00-10:00',
      });
      expect(o.careKind, CareKind.express);
      expect(o.area, isNull);
      expect(o.slot!.timeLabel, '8–10 AM');
    });

    test('rider job: careKind from lines when the API has none', () {
      final job = AssignmentModel.fromJson({
        'id': 'a1',
        'type': 'Pickup',
        'status': 'Accepted',
        'order': {
          'id': 'o1',
          'orderNumber': 'PZV-1',
          'status': 'RiderAssigned',
          'garmentCount': 4,
          'pickupDate': today,
          'pickupStart': '14:00',
          'pickupEnd': '16:00',
          'items': [
            {'serviceId': 's', 'serviceName': 'Iron', 'quantity': 3, 'careLevelCode': 'premium'},
            {'serviceId': 's', 'serviceName': 'Iron', 'quantity': 1, 'careLevelCode': 'regular'},
          ],
        },
        'address': {'addressLine1': 'A-1', 'city': 'Kalyan', 'addressLine2': 'khadakpada'},
      });
      final tags = riderJobTags(job, 'pickup');
      expect(tags.care, CareKind.premium);
      expect(tags.premiumCount, 3);
      expect(tags.totalCount, 4);
      // "Kalyan" is just the city, so the locality wins.
      expect(tags.area, 'Khadakpada');
      expect(tags.slot!.timeLabel, '2–4 PM');
      // Deliveries / bags already collected have no slot.
      expect(riderJobTags(job, 'delivery').slot, isNull);
    });
  });

  group('area', () {
    test('normalises case and spaces', () {
      expect(normalizeArea('  DOMBIVLI   east, '), 'Dombivli East');
      expect(normalizeArea('   '), isNull);
    });

    test('prefers the API area, then a non-generic city, then line 2', () {
      expect(deriveArea(apiArea: 'thakurli', city: 'Kalyan'), 'Thakurli');
      expect(deriveArea(city: 'Dombivli East', addressLine2: 'x'), 'Dombivli East');
      expect(deriveArea(city: 'kalyan', addressLine2: 'Khadakpada'), 'Khadakpada');
      // Only a generic name: use it anyway.
      expect(deriveArea(city: 'Kalyan'), 'Kalyan');
      expect(deriveArea(), isNull);
    });
  });

  group('slots', () {
    test('labels', () {
      expect(slotRangeLabel(8 * 60, 10 * 60), '8–10 AM');
      expect(slotRangeLabel(14 * 60, 16 * 60), '2–4 PM');
      expect(slotRangeLabel(11 * 60, 13 * 60), '11 AM–1 PM');
      expect(slotRangeLabel(8 * 60 + 30, 10 * 60), '8:30–10 AM');
      expect(_slot('08:00', '10:00', date: '2026-12-21').label(now),
          'Tomorrow 8–10 AM');
      expect(_slot('08:00', '10:00', date: '2026-12-25').label(now),
          '25 Dec 8–10 AM');
    });

    test('parse handles ranges and bad input', () {
      expect(OpsSlot.parse(range: '14:00-16:00')!.startMin, 14 * 60);
      expect(OpsSlot.parse(range: '14:00 – 16:00')!.endMin, 16 * 60);
      expect(OpsSlot.parse(start: 'soon'), isNull);
      expect(OpsSlot.parse(), isNull);
    });

    test('now and next slot', () {
      final slots = [
        _slot('08:00', '10:00', date: today),
        _slot('14:00', '16:00', date: today),
        _slot('16:00', '18:00', date: today),
        _slot('18:00', '20:00', date: today),
        _slot('14:00', '16:00', date: '2026-12-21'),
      ];
      final nn = nowAndNextSlot(slots, now);
      expect(nn.now!.timeLabel, '2–4 PM');
      expect(nn.next!.timeLabel, '4–6 PM');

      // Between slots: nothing running, next is the first still to start.
      final gap = nowAndNextSlot(slots, DateTime(2026, 12, 20, 11));
      expect(gap.now, isNull);
      expect(gap.next!.timeLabel, '2–4 PM');
    });

    test('due label', () {
      expect(dueTimeLabel(DateTime(2026, 12, 20, 18), now), '6 PM');
      expect(dueTimeLabel(DateTime(2026, 12, 21, 18, 30), now), 'Tomorrow 6:30 PM');
    });
  });

  final rows = [
    _r('reg-late', slot: _slot('08:00', '10:00', date: today), area: 'Thakurli'),
    _r('reg-now', slot: _slot('14:00', '16:00', date: today), area: 'Khadakpada'),
    _r('prem-next', care: CareKind.premium, slot: _slot('16:00', '18:00', date: today), area: 'Khadakpada'),
    _r('exp-later', care: CareKind.express, slot: _slot('18:00', '20:00', date: today), area: 'Thakurli'),
    _r('prem-now', care: CareKind.premium, slot: _slot('14:00', '16:00', date: today), area: 'Thakurli'),
    _r('reg-none', area: null),
    _r('reg-tomorrow', slot: _slot('08:00', '10:00', date: '2026-12-21'), area: 'Khadakpada'),
  ];

  group('sort', () {
    test('Express, then Premium, then slot start, then existing order', () {
      final sorted = sortOps(rows, _t, now);
      expect(_ids(sorted), [
        'exp-later',
        'prem-now',
        'prem-next',
        'reg-late',
        'reg-now',
        'reg-tomorrow',
        'reg-none',
      ]);
    });

    test('ties keep the list\'s own order (then comparator, then position)', () {
      final a = _r('a', slot: _slot('14:00', '16:00', date: today));
      final b = _r('b', slot: _slot('14:00', '16:00', date: today));
      expect(_ids(sortOps([a, b], _t, now)), ['a', 'b']);
      expect(
        _ids(sortOps([a, b], _t, now, then: (x, y) => y.id.compareTo(x.id))),
        ['b', 'a'],
      );
    });
  });

  group('filter', () {
    test('slot, area and care combine', () {
      final key = _slot('14:00', '16:00', date: today).key;
      expect(
        _ids(applyOpsFilter(rows, _t, OpsListFilter(slot: key), now)),
        ['reg-now', 'prem-now'],
      );
      expect(
        _ids(applyOpsFilter(rows, _t, OpsListFilter(slot: key, area: 'Thakurli'), now)),
        ['prem-now'],
      );
      expect(
        _ids(applyOpsFilter(rows, _t, const OpsListFilter(care: CareFilter.premium), now)),
        ['prem-next', 'prem-now'],
      );
      expect(
        _ids(applyOpsFilter(rows, _t, const OpsListFilter(care: CareFilter.express), now)),
        ['exp-later'],
      );
      // Rider "Premium only" includes Express.
      expect(
        _ids(applyOpsFilter(rows, _t, const OpsListFilter(care: CareFilter.premiumOrExpress), now)),
        ['prem-next', 'exp-later', 'prem-now'],
      );
    });

    test('"Now + next slot" = running slot and the following one, today', () {
      expect(
        _ids(applyOpsFilter(rows, _t, const OpsListFilter(slot: kNowNextSlot), now)),
        ['reg-now', 'prem-next', 'prem-now'],
      );
    });

    test('chip counts use the other groups\' choices', () {
      final opts = buildOpsFilterOptions(
        rows,
        _t,
        const OpsListFilter(area: 'Thakurli'),
        now,
      );
      // SLOT counts only Thakurli orders.
      expect(opts.slots.first.toString(), 'All (3)');
      expect(opts.slots[1].value, kNowNextSlot);
      expect(opts.slots[1].count, 1);
      expect(
        opts.slots.skip(2).map((o) => o.toString()),
        ['8–10 AM (1)', '2–4 PM (1)', '6–8 PM (1)'],
      );
      // AREA counts ignore the area choice itself.
      expect(opts.areas.map((o) => o.toString()),
          ['All (7)', 'Khadakpada (3)', 'Thakurli (3)']);
      // CARE counts within Thakurli.
      expect(opts.care.map((o) => o.toString()),
          ['All (3)', 'Premium (1)', 'Express (1)']);
    });

    test('a selected area stays visible with 0', () {
      final opts = buildOpsFilterOptions(
        rows,
        _t,
        const OpsListFilter(area: 'Gone Road'),
        now,
      );
      expect(opts.areas.any((o) => o.value == 'Gone Road' && o.count == 0), isTrue);
    });

    test('rider premium chip counts Premium + Express', () {
      final opts = buildOpsFilterOptions(rows, _t, const OpsListFilter(), now,
          premiumChip: CareFilter.premiumOrExpress);
      expect(opts.care[1].value, 'premiumOrExpress');
      expect(opts.care[1].count, 3);
    });
  });

  group('slot groups', () {
    test('late, now, next, later, no slot', () {
      final groups = groupBySlot(sortOps(rows, _t, now), _t, now);
      expect(groups.map((g) => g.title), [
        '8–10 AM · LATE · 1 JOB',
        '2–4 PM · NOW · 2 JOBS',
        '4–6 PM · NEXT · 1 JOB',
        'LATER · 2 JOBS',
        'NO SLOT · 1 JOB',
      ]);
      expect(_ids(groups[1].items), ['prem-now', 'reg-now']);
      expect(_ids(groups[3].items), ['exp-later', 'reg-tomorrow']);
    });

    test('empty list has no groups', () {
      expect(groupBySlot(<_Row>[], _t, now), isEmpty);
    });
  });

  group('alerts', () {
    test('titles match the server wording', () {
      expect(LocalNotificationsService.jobAlertTitle(urgent: false, careKind: 'premium', orderNumber: 'PZV-1'),
          '★ PREMIUM pickup · PZV-1');
      expect(LocalNotificationsService.jobAlertTitle(urgent: false, careKind: 'express'),
          '⚡ EXPRESS pickup');
      expect(LocalNotificationsService.jobAlertTitle(urgent: true, careKind: 'express', orderNumber: 'PZV-1'),
          '⚡ EXPRESS pickup · URGENT · PZV-1');
      expect(LocalNotificationsService.jobAlertTitle(urgent: true, orderNumber: 'PZV-1'),
          '⚡ URGENT pickup · PZV-1');
      expect(LocalNotificationsService.jobAlertTitle(urgent: false, orderNumber: 'PZV-1'),
          'New pickup · PZV-1');
    });

    test('test alerts are recognised (fake order id)', () {
      expect(LocalNotificationsService.isTestAlert(orderId: '00000000-0000-0000-0000-000000000000'), isTrue);
      expect(LocalNotificationsService.isTestAlert(orderId: 'TEST'), isTrue);
      expect(LocalNotificationsService.isTestAlert(test: 'true'), isTrue);
      expect(LocalNotificationsService.isTestAlert(orderId: '3f2a9c1e-0000-4000-8000-000000000001'), isFalse);
    });
  });

  testWidgets('premium chip, express due chip and premium lines render', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            CareKindChip(kind: CareKind.premium),
            CareKindChip(kind: CareKind.express, dueLabel: '6 PM'),
            CareKindLines(
              kind: CareKind.premium,
              cueFor: CareCueFor.shop,
              premiumCount: 3,
              totalCount: 5,
            ),
            CareKindLines(kind: CareKind.regular, cueFor: CareCueFor.shop),
          ],
        ),
      ),
    ));
    expect(find.text('PREMIUM'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsWidgets);
    expect(find.text('EXPRESS · DUE 6 PM'), findsOneWidget);
    expect(find.text('3 of 5 premium'), findsOneWidget);
    expect(find.text('Hand finish · separate rack'), findsOneWidget);
  });

  testWidgets('shop filter panel: chips select and report the new filter', (tester) async {
    OpsListFilter? changed;
    final opts = buildOpsFilterOptions(rows, _t, const OpsListFilter(), now);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360, // narrow: chips must wrap, not overflow
            child: ShopFilterPanel(
              options: opts,
              filter: const OpsListFilter(),
              onChanged: (f) => changed = f,
            ),
          ),
        ),
      ),
    ));
    expect(find.text('SLOT'), findsOneWidget);
    expect(find.text('Now + next slot'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('area-chip-Thakurli'))).height,
        greaterThanOrEqualTo(44));
    await tester.tap(find.byKey(const ValueKey('area-chip-Thakurli')));
    expect(changed?.area, 'Thakurli');
    await tester.tap(find.byKey(const ValueKey('care-chip-express')));
    expect(changed?.care, CareFilter.express);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rider filter bar: premium only toggles Premium + Express', (tester) async {
    OpsListFilter? changed;
    final opts = buildOpsFilterOptions(rows, _t, const OpsListFilter(), now,
        premiumChip: CareFilter.premiumOrExpress);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RiderFilterBar(
          options: opts,
          filter: const OpsListFilter(),
          onChanged: (f) => changed = f,
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('rider-premium-only')));
    expect(changed?.care, CareFilter.premiumOrExpress);
    await tester.tap(find.byKey(const ValueKey('rider-area')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('area-option-Khadakpada')));
    await tester.pumpAndSettle();
    expect(changed?.area, 'Khadakpada');
  });
}
