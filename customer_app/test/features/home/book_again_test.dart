import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';

/// One delivered order (Dry Clean, picked up 4–6 PM, ₹257) and one cancelled.
class _Repo extends OrdersRepository {
  _Repo({this.delivered = true}) : super(Dio());
  final bool delivered;

  @override
  Future<PaginatedResponse<OrderModel>> getOrders({
    int page = 1,
    int pageSize = 20,
    String? statusFilter,
  }) async => PaginatedResponse(
    items: [
      OrderModel(
        id: 'o2',
        orderNumber: 'PZV-2',
        status: 'Cancelled',
        paymentStatus: 'Pending',
        totalAmount: 0,
        isExpressDelivery: false,
        createdAt: DateTime(2026, 11, 30),
        pickupSlotDisplay: '',
      ),
      OrderModel(
        id: 'o1',
        orderNumber: 'PZV-1',
        status: delivered ? 'Delivered' : 'InProcess',
        paymentStatus: 'Paid',
        totalAmount: 257,
        isExpressDelivery: false,
        createdAt: DateTime(2026, 11, 28),
        pickupSlotDisplay: '',
      ),
    ],
    totalCount: 2,
    page: 1,
    pageSize: 20,
  );

  @override
  Future<OrderDetailModel> getOrderDetail(String id) async =>
      OrderDetailModel.fromJson({
        'id': id,
        'orderNumber': 'PZV-1',
        'status': 'Delivered',
        'totalAmount': 257,
        'address': {
          'id': 'a1',
          'label': 'Home',
          'addressLine1': 'Flat 302',
          'city': 'Vashi',
        },
        'pickupDate': '2026-11-28',
        'pickupSlot': {
          'id': 's',
          'startTime': '16:00:00',
          'endTime': '18:00:00',
        },
        'items': [
          {
            'id': 'i1',
            'serviceName': kFallbackServices.first.name,
            'garmentTypeName': 'Shirt',
            'quantity': 2,
            'pricePerPiece': 79,
          },
        ],
      });
}

final _tomorrow = DateTime.now()
    .add(const Duration(days: 1))
    .toIso8601String()
    .substring(0, 10);
SlotModel _s(String id, String start, String end) => SlotModel(
  id: id,
  date: _tomorrow,
  startTime: start,
  endTime: end,
  available: true,
);

void _noop() {}
void _noopBool(bool _) {}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  Future<ProviderContainer> pump(WidgetTester tester, _Repo repo) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        ordersRepositoryProvider.overrideWithValue(repo),
        bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
        homeAddressesProvider.overrideWith(
          (ref) async => const [
            AddressModel(
              id: 'a1',
              label: 'Home',
              addressLine1: 'Flat 302',
              city: 'Vashi',
              pincode: '400703',
              isDefault: true,
              type: 'home',
            ),
          ],
        ),
        couponsProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith((ref) async => const []),
        rewardsSummaryProvider.overrideWith((ref) async => null),
        nextSlotsProvider.overrideWith(
          (ref) async => [
            _s('m', '08:00:00', '10:00:00'),
            _s('e', '16:00:00', '18:00:00'),
          ],
        ),
      ],
    );
    addTearDown(c.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, __) => const Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: QuickBookCard(
                    onMoreTimes: _noop,
                    onContinue: _noopBool,
                  ),
                ),
              ),
        ),
        GoRoute(
          path: '/order/summary',
          builder: (_, __) => const Scaffold(body: Text('SUMMARY')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('repeats the last delivered order at the usual time', (
    tester,
  ) async {
    final c = await pump(tester, _Repo());
    final service = kFallbackServices.first.name;
    expect(
      find.textContaining('Same as last time', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining(service, findRichText: true), findsOneWidget);
    // Last pickup was 4–6 PM, so it offers 4–6 PM, not the earlier 8–10 AM.
    expect(find.text('Book again · Tomorrow 4–6 PM'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Book again · Tomorrow 4–6 PM'));
    await tester.pumpAndSettle();
    expect(find.text('SUMMARY'), findsOneWidget);
    final draft = c.read(createOrderFlowProvider);
    expect(draft.selectedSlot?.id, 'e');
    expect(draft.selectedAddress?.id, 'a1');
    expect(draft.selectedServices.map((s) => s.name), [service]);
  });

  testWidgets('one card, one Book button: other times live inside it', (
    tester,
  ) async {
    final c = await pump(tester, _Repo());
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.text('8–10 AM'));
    await tester.pumpAndSettle();
    expect(find.text('Book again · Tomorrow 8–10 AM'), findsOneWidget);
    await tester.tap(find.text('Book again · Tomorrow 8–10 AM'));
    await tester.pumpAndSettle();
    expect(c.read(createOrderFlowProvider).selectedSlot?.id, 'm');
  });

  testWidgets('plain booking card until an order has been delivered', (
    tester,
  ) async {
    await pump(tester, _Repo(delivered: false));
    expect(
      find.textContaining('Same as last time', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('Book pickup ·'), findsOneWidget);
  });
}
