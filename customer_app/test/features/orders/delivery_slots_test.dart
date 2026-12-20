import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';

const _s1 = '11111111-1111-1111-1111-111111111111';
const _s2 = '22222222-2222-2222-2222-222222222222';
const _s3 = '33333333-3333-3333-3333-333333333333';

Map<String, dynamic> _slot(
  String id,
  String start,
  String end, {
  bool full = false,
  bool early = false,
  bool earliest = false,
}) => {
  'id': id,
  'startTime': start,
  'endTime': end,
  'available': full ? 0 : 5,
  'isFull': full,
  'isTooEarly': early,
  'isEarliest': earliest,
};

Map<String, dynamic> _json({Map<String, dynamic>? suggested}) => {
  'earliestDate': '2026-12-22',
  'earliestAt': '2026-12-22T04:30:00Z',
  'canChange': true,
  'reason': null,
  'selectedDate': null,
  'selectedSlotId': null,
  'suggested': suggested ?? {'date': '2026-12-22', 'slotId': _s2},
  'days': [
    {
      'date': '2026-12-21',
      'label': 'Today',
      'slots': [
        _slot(_s1, '10:00', '12:00', early: true),
        _slot(_s2, '16:00', '18:00', early: true),
      ],
    },
    {
      'date': '2026-12-22',
      'label': 'Tomorrow',
      'slots': [
        _slot(_s1, '10:00', '12:00', full: true),
        _slot(_s2, '16:00', '18:00', earliest: true),
        _slot(_s3, '18:00', '20:00'),
      ],
    },
  ],
};

void main() {
  group('DeliveryOptions parsing', () {
    test('reads every field', () {
      final o = DeliveryOptions.fromJson(_json());
      expect(o.earliestDate, '2026-12-22');
      expect(o.earliestAt, DateTime.utc(2026, 12, 22, 4, 30));
      expect(o.canChange, isTrue);
      expect(o.suggestedDate, '2026-12-22');
      expect(o.suggestedSlotId, _s2);
      expect(o.days, hasLength(2));
      expect(o.days[1].label, 'Tomorrow');
      expect(o.days[1].slots[0].isFull, isTrue);
      expect(o.days[1].slots[1].isEarliest, isTrue);
      expect(o.days[1].slots[1].label, '4–6 PM');
    });

    test('missing fields → safe defaults', () {
      final o = DeliveryOptions.fromJson(const {});
      expect(o.days, isEmpty);
      expect(o.canChange, isTrue);
      expect(o.suggestedChoice, isNull);
      expect(o.initialChoice, isNull);
      expect(o.hasChoices, isFalse);
    });

    test('malformed entries are skipped, not fatal', () {
      final o = DeliveryOptions.fromJson({
        'canChange': 'false',
        'suggested': 'oops',
        'days': [
          42,
          {'date': 'not a date', 'slots': []},
          {
            'date': '2026-12-23T00:00:00',
            'slots': [
              'x',
              {'startTime': '10:00'}, // no id
              _slot(_s1, '10:00', '12:00'),
            ],
          },
        ],
      });
      expect(o.canChange, isFalse);
      expect(o.suggestedDate, isNull);
      expect(o.days, hasLength(1));
      expect(o.days.single.date, '2026-12-23');
      expect(o.days.single.label, isNotEmpty); // friendly fallback
      expect(o.days.single.slots.single.id, _s1);
    });
  });

  group('offerable slots', () {
    test('drops full and too-early windows and empty days', () {
      final days = DeliveryOptions.fromJson(_json()).offerableDays;
      expect(days.map((d) => d.date), ['2026-12-22']);
      expect(days.single.slots.map((s) => s.id), [_s2, _s3]);
    });
  });

  group('pre-selection', () {
    test('suggested window is pre-selected and marked earliest', () {
      final c = DeliveryOptions.fromJson(_json()).initialChoice!;
      expect(c.date, '2026-12-22');
      expect(c.slotId, _s2);
      expect(c.isEarliest, isTrue);
      expect(c.startTime, '16:00');
    });

    test('an unofferable suggestion falls back to the earliest flag', () {
      final o = DeliveryOptions.fromJson(
        _json(suggested: {'date': '2026-12-22', 'slotId': _s1}), // full
      );
      expect(o.suggestedChoice!.slotId, _s2);
    });

    test('order\'s current window wins when still offered', () {
      final o = DeliveryOptions.fromJson({
        ..._json(),
        'selectedDate': '2026-12-22',
        'selectedSlotId': _s3,
      });
      expect(o.initialChoice!.slotId, _s3);
      expect(o.initialChoice!.isEarliest, isFalse);
    });

    test('resolve: untouched follows the suggestion', () {
      final o = DeliveryOptions.fromJson(_json());
      const old = DeliveryChoice(date: '2026-12-22', slotId: _s3);
      expect(resolveDeliveryChoice(o, current: old)!.slotId, _s2);
    });

    test('resolve: a picked window is kept while offered', () {
      final o = DeliveryOptions.fromJson(_json());
      const mine = DeliveryChoice(date: '2026-12-22', slotId: _s3);
      expect(
        resolveDeliveryChoice(o, current: mine, userPicked: true)!.slotId,
        _s3,
      );
      const gone = DeliveryChoice(date: '2026-12-22', slotId: _s1); // full
      expect(
        resolveDeliveryChoice(o, current: gone, userPicked: true)!.slotId,
        _s2,
      );
    });

    test('resolve: nothing offered / no options → no window', () {
      expect(resolveDeliveryChoice(null), isNull);
      expect(
        resolveDeliveryChoice(DeliveryOptions.fromJson(const {'days': []})),
        isNull,
      );
    });
  });

  group('query', () {
    test('query parameters and value equality', () {
      const a = DeliveryOptionsQuery(
        pickupDate: '2026-12-21',
        pickupSlotId: _s1,
        careLevel: 'premium',
      );
      expect(a.toQueryParameters(), {
        'pickupDate': '2026-12-21',
        'pickupSlotId': _s1,
        'careLevel': 'premium',
        'express': false,
        'urgent': false,
      });
      expect(
        a,
        const DeliveryOptionsQuery(
          pickupDate: '2026-12-21',
          pickupSlotId: _s1,
          careLevel: 'premium',
        ),
      );
      expect(
        const DeliveryOptionsQuery(
          pickupDate: '2026-12-21',
          urgent: true,
        ).toQueryParameters().containsKey('pickupSlotId'),
        isFalse,
      );
    });

    test('care level of a mixed basket is the slowest one', () {
      expect(deliveryCareLevelOf(const []), isNull);
      expect(
        deliveryCareLevelOf(const [
          (code: 'express', hours: 24),
          (code: 'regular', hours: null),
        ]),
        'regular',
      );
      expect(
        deliveryCareLevelOf(const [
          (code: 'regular', hours: 48),
          (code: 'premium', hours: 72),
        ]),
        'premium',
      );
      expect(
        deliveryCareLevelOf(const [
          (code: 'regular', hours: null),
          (code: 'Premium', hours: 48),
        ]),
        'premium',
      );
    });
  });

  test('choice label', () {
    const c = DeliveryChoice(
      date: '2026-12-22',
      slotId: _s1,
      startTime: '10:00:00',
      endTime: '12:00:00',
    );
    expect(
      c.displayLabel(now: DateTime(2026, 12, 1)),
      'Tue 22 Dec · 10 AM–12 PM',
    );
  });
}
