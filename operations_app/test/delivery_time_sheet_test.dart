import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/delivery_slot_options.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/presentation/widgets/delivery_time_sheet.dart';

class _FakeRepo extends FacilityRepository {
  _FakeRepo() : super(Dio());

  final puts = <(String, String?, String?)>[];

  @override
  Future<DeliverySlotOptions> getDeliverySlots(String orderId) async =>
      DeliverySlotOptions.fromJson({
        'canChange': true,
        'selectedDate': '2026-12-22',
        'selectedSlotId': 'c',
        'days': [
          {
            'date': '2026-12-21',
            'label': 'Today',
            'slots': [
              {
                'id': 'b',
                'startTime': '16:00',
                'endTime': '18:00',
                'available': false,
                'isFull': true,
              },
            ],
          },
          {
            'date': '2026-12-22',
            'label': 'Tomorrow',
            'slots': [
              {'id': 'c', 'startTime': '10:00', 'endTime': '12:00', 'available': true},
            ],
          },
        ],
      });

  @override
  Future<FacilityOrderDetailModel?> setDeliverySlot(
    String orderId, {
    required String? date,
    required String? slotId,
  }) async {
    puts.add((orderId, date, slotId));
    return null;
  }

  @override
  Future<List<FacilityOrderModel>> getOrders({
    String? storeId,
    String? date,
    String? status,
  }) async =>
      const [];
}

void main() {
  testWidgets('pick a full slot (staff override) and save', (tester) async {
    final repo = _FakeRepo();
    bool? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [facilityRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDeliveryTimeSheet(
                    context,
                    orderId: 'o1',
                    orderNumber: 'PZV-1',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Delivery time · PZV-1'), findsOneWidget);
    // Opens on the current time; unchanged → Save disabled.
    FilledButton save() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('delivery-time-save')));
    expect(save().onPressed, isNull);
    expect(find.text('Remove delivery time'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('delivery-day-2026-12-21')));
    await tester.pumpAndSettle();
    expect(find.text('Full'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delivery-slot-b')));
    await tester.pumpAndSettle();
    expect(save().onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('delivery-time-save')));
    await tester.pumpAndSettle();
    expect(repo.puts, [('o1', '2026-12-21', 'b')]);
    expect(result, isTrue);
    expect(find.text('Delivery time · PZV-1'), findsNothing);

    // Dispose the scope so the board's refresh timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });
}
