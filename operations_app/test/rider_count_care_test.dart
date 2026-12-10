import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/features/rider/data/photo_upload_queue.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/garment_count_confirm_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _iron = 'iron';
const _wash = 'wash';

final _services = <Map<String, dynamic>>[
  {
    'id': _iron,
    'name': 'Steam Press',
    'pricePerPiece': 19,
    'careLevelsEnabled': true,
    'careLevels': [
      for (final (code, name, pp, sort) in [
        ('regular', 'Regular', 15, 1),
        ('premium', 'Premium', 22, 2),
        ('express', 'Premium Express', 32, 3),
      ])
        {
          'code': code,
          'name': name,
          'pricePerPiece': pp,
          'sortOrder': sort,
          'isDefault': code == 'premium',
        },
    ],
    'garmentTypes': [
      {
        'id': 'shirt',
        'name': 'Shirt',
        'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
      },
    ],
  },
  {
    'id': _wash,
    'name': 'Wash & Fold',
    'pricePerPiece': 40,
    'garmentTypes': [
      {'id': 'towel', 'name': 'Towel', 'priceOverride': 30},
    ],
  },
];

class _FakeRepo extends RiderRepository {
  _FakeRepo(this.job) : super(Dio());
  final AssignmentModel job;
  List<Map<String, dynamic>>? sentItems;
  String? sentLevel;
  bool submitted = false;

  @override
  Future<AssignmentModel> getJobDetail(String assignmentId) async => job;

  @override
  Future<List<Map<String, dynamic>>> getServices() async => _services;

  @override
  Future<void> submitItems(
    String assignmentId,
    List<Map<String, dynamic>> items, {
    String? careLevel,
  }) async {
    submitted = true;
    sentItems = items;
    sentLevel = careLevel;
  }

  @override
  Future<List<String>> uploadPhotos(assignmentId, files) async => const [];
}

AssignmentModel _job({
  String? level,
  List<AssignmentItemModel> items = const [],
  String status = 'InProgress',
}) =>
    AssignmentModel(
      id: 'a1',
      type: 'Pickup',
      status: status,
      order: AssignmentOrderModel(
        id: 'o1',
        orderNumber: 'PZV-1',
        status: 'Confirmed',
        garmentCount: 0,
        isAwaitingCount: true,
        careLevelCode: level,
        careLevelName: level == null ? null : 'Premium',
        items: items,
      ),
    );

Future<_FakeRepo> _pump(WidgetTester t, AssignmentModel job) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(1080, 4000);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final repo = _FakeRepo(job);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        riderRepositoryProvider.overrideWithValue(repo),
        jobDetailProvider.overrideWith((ref, id) async => job),
        // The real provider disposes its notifier twice on teardown.
        photoUploadQueueProvider.overrideWith(
          (ref) => PhotoUploadQueueNotifier(repo),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const GarmentCountConfirmScreen(assignmentId: 'a1'),
            ),
            GoRoute(
              path: '/rider/job/:id/otp',
              builder: (_, _) => const Text('OTP step'),
            ),
          ],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return repo;
}

void main() {
  const shirts = AssignmentItemModel(
    serviceId: _iron,
    garmentTypeId: 'shirt',
    serviceName: 'Steam Press',
    garmentTypeName: 'Shirt',
    quantity: 10,
    pricePerPiece: 22,
    careLevelCode: 'premium',
  );

  testWidgets('premium order: info, level total, switch re-prices and sends level', (t) async {
    final repo = await _pump(t, _job(level: 'premium', items: [shirts]));

    expect(find.textContaining('Customer chose Premium (₹22/pc)'), findsOneWidget);
    expect(find.text('10 items · Premium'), findsOneWidget);
    expect(find.text('₹220'), findsOneWidget);
    expect(find.text('Switch to Regular · ₹150'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('care-switch-regular')));
    await t.pumpAndSettle();
    expect(find.text('10 items · Regular'), findsOneWidget);
    expect(find.text('₹150'), findsOneWidget);

    await t.tap(find.textContaining('Confirm 10 items'));
    await t.pumpAndSettle();
    expect(repo.sentLevel, 'regular');
    expect(repo.sentItems!.single['careLevel'], 'regular');
    expect(find.text('OTP step'), findsOneWidget);
  });

  testWidgets('shows Step 3 of 4 · Photos & count even before arrival', (
    t,
  ) async {
    await _pump(t, _job(status: 'Accepted'));
    expect(
      find.textContaining('Step 3 of 4  ·  Photos & count', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Go to customer', findRichText: true),
        findsNothing);
  });

  testWidgets('legacy order: plain prices, no careLevel sent', (t) async {
    const legacy = AssignmentItemModel(
      serviceId: _iron,
      garmentTypeId: 'shirt',
      serviceName: 'Steam Press',
      garmentTypeName: 'Shirt',
      quantity: 2,
      pricePerPiece: 19,
    );
    final repo = await _pump(t, _job(items: [legacy]));
    expect(find.textContaining('Customer chose'), findsNothing);
    expect(find.text('₹38'), findsOneWidget);

    await t.tap(find.textContaining('Confirm 2 items'));
    await t.pumpAndSettle();
    expect(repo.sentLevel, isNull);
    expect(repo.sentItems!.single.containsKey('careLevel'), isFalse);
  });

  testWidgets('legacy order: rider may pick a level explicitly', (t) async {
    const legacy = AssignmentItemModel(
      serviceId: _iron,
      garmentTypeId: 'shirt',
      serviceName: 'Steam Press',
      garmentTypeName: 'Shirt',
      quantity: 2,
      pricePerPiece: 19,
    );
    final repo = await _pump(t, _job(items: [legacy]));
    await t.tap(find.byKey(const ValueKey('care-switch-premium')));
    await t.pumpAndSettle();
    expect(find.text('2 items · Premium'), findsOneWidget);
    expect(find.text('₹44'), findsOneWidget);
    await t.tap(find.textContaining('Confirm 2 items'));
    await t.pumpAndSettle();
    expect(repo.sentLevel, 'premium');
    expect(repo.sentItems!.single['careLevel'], 'premium');
  });
}
