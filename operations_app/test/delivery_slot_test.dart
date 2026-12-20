import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/features/facility/domain/models/delivery_slot_options.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/domain/rider_job_tags.dart';

// Monday 21 Dec 2026, 9:00.
final now = DateTime(2026, 12, 21, 9);

AssignmentModel job(
  String id, {
  String type = 'Delivery',
  String status = 'Accepted',
  Map<String, dynamic> order = const {},
}) =>
    AssignmentModel.fromJson({
      'id': id,
      'type': type,
      'status': status,
      'order': {
        'id': 'o-$id',
        'orderNumber': 'PZV-$id',
        'status': 'OutForDelivery',
        ...order,
      },
    });

FacilityOrderModel shopOrder(String status, [Map<String, dynamic> extra = const {}]) =>
    FacilityOrderModel.fromJson({
      'id': 'f1',
      'orderNumber': 'PZV-9',
      'status': status,
      'pickupDate': '2026-12-21',
      'pickupSlot': '08:00-10:00',
      ...extra,
    });

void main() {
  group('rider job model', () {
    test('parses delivery date + slot', () {
      final j = job('1', order: {
        'deliveryDate': '2026-12-22',
        'deliveryStart': '10:00',
        'deliveryEnd': '12:00',
      });
      expect(j.order!.deliveryDate, '2026-12-22');
      expect(j.order!.deliveryStart, '10:00');
      expect(j.order!.deliveryEnd, '12:00');
      final s = j.order!.deliverySlot!;
      expect(s.date, '2026-12-22');
      expect(s.fullLabel(now), 'Tomorrow · 10 AM–12 PM');
      expect(deliverSlotLine(s, DateTime(2026, 12, 19)),
          'Deliver: Tue 22 Dec · 10 AM–12 PM');
    });

    test('older API / null fields: no delivery slot', () {
      expect(job('1').order!.deliverySlot, isNull);
      final j = job('2', order: {
        'deliveryDate': null,
        'deliveryStart': null,
        'deliveryEnd': null,
      });
      expect(j.order!.deliverySlot, isNull);
      // A date without a time is not a slot.
      expect(job('3', order: {'deliveryDate': '2026-12-22'}).order!.deliverySlot,
          isNull);
    });
  });

  group('rider list grouping', () {
    final pickup = job('p', type: 'Pickup', order: {
      'status': 'RiderAssigned',
      'pickupDate': '2026-12-21',
      'pickupStart': '08:00',
      'pickupEnd': '10:00',
      // A delivery time on a pickup job must not move it.
      'deliveryDate': '2026-12-24',
      'deliveryStart': '16:00',
      'deliveryEnd': '18:00',
    });
    final deliverNext = job('d1', order: {
      // Pickup slot is ignored for deliveries.
      'pickupDate': '2026-12-19',
      'pickupStart': '08:00',
      'pickupEnd': '10:00',
      'deliveryDate': '2026-12-21',
      'deliveryStart': '10:00',
      'deliveryEnd': '12:00',
    });
    final deliverTomorrow = job('d2', order: {
      'deliveryDate': '2026-12-22',
      'deliveryStart': '10:00',
      'deliveryEnd': '12:00',
    });
    final deliverNone = job('d3', order: {
      'pickupDate': '2026-12-21',
      'pickupStart': '08:00',
      'pickupEnd': '10:00',
    });

    test('tags: delivery jobs use the delivery slot, pickups the pickup slot', () {
      expect(riderJobTags(pickup, 'pickup').slot!.startMin, 8 * 60);
      expect(riderJobTags(deliverNext, 'delivery').slot!.startMin, 10 * 60);
      expect(riderJobTags(deliverNext, 'delivery').slot!.date, '2026-12-21');
      expect(riderJobTags(deliverNone, 'delivery').slot, isNull);
      // Bags at the shop: no slot.
      expect(riderJobTags(pickup, 'atFacility').slot, isNull);
    });

    test('groups by slot; deliveries without a time go under No slot', () {
      final rows = [
        (deliverNone, 'delivery'),
        (deliverTomorrow, 'delivery'),
        (deliverNext, 'delivery'),
        (pickup, 'pickup'),
      ];
      final groups =
          groupBySlot(rows, (r) => riderJobTags(r.$1, r.$2), now);
      expect(groups.map((g) => g.kind).toList(), [
        SlotGroupKind.now,
        SlotGroupKind.next,
        SlotGroupKind.later,
        SlotGroupKind.noSlot,
      ]);
      expect(groups[0].items.single.$1.id, 'p');
      expect(groups[0].title, '8–10 AM · NOW · 1 JOB');
      expect(groups[1].items.single.$1.id, 'd1');
      expect(groups[1].title, '10 AM–12 PM · NEXT · 1 JOB');
      expect(groups[2].items.single.$1.id, 'd2');
      expect(groups[3].items.single.$1.id, 'd3');
      expect(groups[3].title, 'NO SLOT · 1 JOB');
    });

    test('a passed delivery slot shows as LATE', () {
      final late = job('d4', order: {
        'deliveryDate': '2026-12-20',
        'deliveryStart': '16:00',
        'deliveryEnd': '18:00',
      });
      final groups = groupBySlot(
          [late], (AssignmentModel j) => riderJobTags(j, 'delivery'), now);
      expect(groups.single.kind, SlotGroupKind.late);
      expect(groups.single.title, startsWith('Yesterday 4–6 PM · LATE'));
    });
  });

  group('shop board slot rule', () {
    const delivery = {
      'deliveryDate': '2026-12-22',
      'deliveryStart': '10:00',
      'deliveryEnd': '12:00',
      'deliverySlot': '10:00-12:00',
    };

    test('pre-ready stages use the pickup slot', () {
      for (final st in ['PickedUp', 'AtFacility', 'Washing', 'Ironing', 'InProcess']) {
        final o = shopOrder(st, delivery);
        expect(o.isDeliveryStage, isFalse, reason: st);
        expect(o.opsTags.slot!.startMin, 8 * 60, reason: st);
        expect(o.opsTags.slot!.date, '2026-12-21', reason: st);
      }
    });

    test('Ready / out for delivery use the delivery slot', () {
      for (final st in ['Ready', 'ReadyForDelivery', 'OutForDelivery', 'Delivered']) {
        final o = shopOrder(st, delivery);
        expect(o.isDeliveryStage, isTrue, reason: st);
        expect(o.opsTags.slot!.startMin, 10 * 60, reason: st);
        expect(o.opsTags.slot!.date, '2026-12-22', reason: st);
      }
    });

    test('Ready without a delivery time has no slot (not the pickup one)', () {
      final o = shopOrder('Ready');
      expect(o.deliveryOpsSlot, isNull);
      expect(o.opsTags.slot, isNull);
      // Pickup slot still there for the pickup line.
      expect(o.slot, isNotNull);
    });

    test('range-only delivery slot (older shape) still parses', () {
      final o = shopOrder('Ready', {
        'deliveryDate': '2026-12-22',
        'deliverySlot': '14:00-16:00',
      });
      expect(o.deliveryOpsSlot!.fullLabel(now), 'Tomorrow · 2–4 PM');
    });

    test('slot filter picks the delivery slot for Ready cards', () {
      final ready = shopOrder('Ready', delivery);
      final washing = shopOrder('Washing', delivery);
      final key = ready.deliveryOpsSlot!.key;
      final shown = applyOpsFilter(
        [ready, washing],
        (FacilityOrderModel o) => o.opsTags,
        OpsListFilter(slot: key),
        now,
      );
      expect(shown, [ready]);
    });
  });

  group('order detail', () {
    Map<String, dynamic> base(String status) => {
          'id': 'o1',
          'orderNumber': 'PZV-1',
          'customerName': 'Asha',
          'status': status,
          'createdAt': '2026-12-20T05:00:00Z',
        };

    test('parses delivery time, absent on older API', () {
      final d = FacilityOrderDetailModel.fromJson({
        ...base('Ready'),
        'deliveryDate': '2026-12-22',
        'deliveryStart': '10:00',
        'deliveryEnd': '12:00',
        'deliverySlot': '10:00-12:00',
      });
      expect(d.deliveryOpsSlot!.fullLabel(now), 'Tomorrow · 10 AM–12 PM');
      expect(d.canSetDeliveryTime, isTrue);
      final old = FacilityOrderDetailModel.fromJson(base('Washing'));
      expect(old.deliveryOpsSlot, isNull);
      expect(old.deliveryDate, isNull);
    });

    test('cannot set on delivered / cancelled', () {
      expect(FacilityOrderDetailModel.fromJson(base('Delivered')).canSetDeliveryTime,
          isFalse);
      expect(FacilityOrderDetailModel.fromJson(base('Cancelled')).canSetDeliveryTime,
          isFalse);
    });
  });

  group('operator card', () {
    test('carries the delivery slot from shop and rider data', () {
      final o = OperatorOrder.fromFacilityOrder(shopOrder('Ready', {
        'deliveryDate': '2026-12-22',
        'deliveryStart': '10:00',
        'deliveryEnd': '12:00',
      }));
      expect(o.deliverySlot!.startMin, 600);
      final d = OperatorOrder.fromDeliveryAssignment(job('x', order: {
        'deliveryDate': '2026-12-22',
        'deliveryStart': '10:00',
        'deliveryEnd': '12:00',
      }));
      expect(d.deliverySlot, isNotNull);
    });
  });

  group('delivery slot options', () {
    Map<String, dynamic> payload({
      String? selectedDate,
      String? selectedSlotId,
      Map<String, dynamic>? suggested,
      bool canChange = true,
    }) =>
        {
          'earliestDate': '2026-12-21',
          'earliestAt': '2026-12-21T08:30:00Z',
          'canChange': canChange,
          'reason': canChange ? null : 'Order is delivered',
          'selectedDate': selectedDate,
          'selectedSlotId': selectedSlotId,
          'suggested': suggested,
          'days': [
            {
              'date': '2026-12-21',
              'label': 'Today',
              'slots': [
                {
                  'id': 'a',
                  'startTime': '10:00',
                  'endTime': '12:00',
                  'available': false,
                  'isFull': false,
                  'isTooEarly': true,
                  'isEarliest': false,
                },
                {
                  'id': 'b',
                  'startTime': '16:00',
                  'endTime': '18:00',
                  'available': false,
                  'isFull': true,
                  'isTooEarly': false,
                  'isEarliest': false,
                },
              ],
            },
            {
              'date': '2026-12-22',
              'label': 'Tomorrow',
              'slots': [
                {
                  'id': 'c',
                  'startTime': '10:00',
                  'endTime': '12:00',
                  'available': true,
                  'isEarliest': true,
                },
              ],
            },
          ],
        };

    test('parses days, slots and notes', () {
      final o = DeliverySlotOptions.fromJson(payload());
      expect(o.days.length, 2);
      expect(o.days.first.label, 'Today');
      final a = o.days.first.slots[0];
      final b = o.days.first.slots[1];
      expect(a.note, 'Before ready time');
      expect(b.note, 'Full');
      expect(o.days[1].slots.single.note, isNull);
      expect(o.days[1].slots.single.isEarliest, isTrue);
      expect(o.days[1].slots.single.label, '10 AM–12 PM');
      expect(o.hasCurrent, isFalse);
      expect(o.earliestAt, isNotNull);
    });

    test('empty / missing payload is tolerated', () {
      final o = DeliverySlotOptions.fromJson(const {});
      expect(o.days, isEmpty);
      expect(o.canChange, isTrue);
      expect(o.initialSelection(), (date: null, slotId: null));
      expect(o.canSave(null, null), isFalse);
    });

    test('initial selection: current, then suggested, then first open', () {
      expect(
        DeliverySlotOptions.fromJson(
          payload(selectedDate: '2026-12-21', selectedSlotId: 'b'),
        ).initialSelection(),
        (date: '2026-12-21', slotId: 'b'),
      );
      expect(
        DeliverySlotOptions.fromJson(
          payload(suggested: {'date': '2026-12-22', 'slotId': 'c'}),
        ).initialSelection(),
        (date: '2026-12-22', slotId: 'c'),
      );
      // No current / suggestion: first available slot (skips full + early).
      expect(DeliverySlotOptions.fromJson(payload()).initialSelection(),
          (date: '2026-12-22', slotId: 'c'));
    });

    test('canSave: needs a real slot, a change, and canChange', () {
      final o = DeliverySlotOptions.fromJson(
        payload(selectedDate: '2026-12-22', selectedSlotId: 'c'),
      );
      expect(o.canSave('2026-12-22', 'c'), isFalse); // unchanged
      expect(o.canSave('2026-12-21', 'b'), isTrue); // full: staff override
      expect(o.canSave('2026-12-21', null), isFalse);
      expect(o.canSave('2026-12-21', 'c'), isFalse); // slot not on that day
      final locked = DeliverySlotOptions.fromJson(payload(canChange: false));
      expect(locked.canSave('2026-12-22', 'c'), isFalse);
      expect(locked.reason, 'Order is delivered');
    });
  });

  group('slot labels', () {
    test('dayLabel / fullLabel', () {
      final s = OpsSlot.parse(date: '2026-12-24', start: '10:00', end: '12:00')!;
      expect(s.dayLabel(now), 'Thu 24 Dec');
      expect(s.fullLabel(now), 'Thu 24 Dec · 10 AM–12 PM');
      final today = OpsSlot.parse(date: '2026-12-21', start: '08:00', end: '10:00')!;
      expect(today.fullLabel(now), 'Today · 8–10 AM');
      final undated = OpsSlot.parse(start: '08:00', end: '10:00')!;
      expect(undated.dayLabel(now), isNull);
      expect(undated.fullLabel(now), '8–10 AM');
    });
  });
}
