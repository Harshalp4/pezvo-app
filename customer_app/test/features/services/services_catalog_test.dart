import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/screens/services_catalog_screen.dart';

// Sample catalogue shaped like GET /api/services.
GarmentTypeModel _g(String sid, String id, String name, double price, int o) =>
    GarmentTypeModel(
      id: id,
      serviceId: sid,
      name: name,
      priceOverride: price,
      sortOrder: o,
    );

final _catalog = [
  ServiceModel(
    id: 'dc',
    name: 'Dry Clean',
    description: 'Premium dry cleaning for garments',
    category: 'clothes',
    pricePerPiece: 79,
    isActive: true,
    sortOrder: 1,
    garmentTypes: [
      _g('dc', 'g1', 'Shirt', 79, 1),
      _g('dc', 'g2', 'Saree (Normal)', 169, 2),
      _g('dc', 'g5', 'Saree (Heavy)', 209, 3),
      _g('dc', 'g3', 'Blazer', 249, 4),
    ],
  ),
  ServiceModel(
    id: 'hl',
    name: 'Home Linen',
    description: 'Blankets, bedsheets, curtains & covers',
    category: 'home_linen',
    pricePerPiece: 49,
    isActive: true,
    sortOrder: 2,
    garmentTypes: [_g('hl', 'g4', 'Curtain', 149, 1)],
  ),
  ServiceModel(
    id: 'sp',
    name: 'Steam Press',
    description: 'Crisp ironing',
    category: 'clothes',
    pricePerPiece: 15,
    isActive: true,
    sortOrder: 4,
    garmentTypes: [
      _g('sp', 'p1', 'Shirt', 15, 1),
      _g('sp', 'p2', 'Pant', 15, 2),
      _g('sp', 'p3', 'Kurta', 20, 3),
      _g('sp', 'p4', 'Saree', 60, 4),
      _g('sp', 'p5', 'Jeans', 18, 5),
    ],
  ),
  const ServiceModel(
    id: 'sh',
    name: 'Shoe Cleaning',
    description: 'Wash + deodorise',
    category: 'specialty',
    pricePerPiece: 249,
    isActive: true,
    sortOrder: 3,
    garmentTypes: [],
  ),
];

final _slot = SlotModel(
  id: 's1',
  date: DateTime.now()
      .add(const Duration(days: 1))
      .toIso8601String()
      .substring(0, 10),
  startTime: '08:00:00',
  endTime: '10:00:00',
  available: true,
);

const _home = AddressModel(
  id: 'a1',
  label: 'Home',
  addressLine1: 'Flat 302, Sector 15',
  city: 'Vashi',
  pincode: '400703',
  isDefault: true,
  type: 'home',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  late ProviderContainer c;

  Future<void> pump(WidgetTester tester, String start) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => _catalog),
        nextSlotsProvider.overrideWith((ref) async => [_slot]),
        homeAddressesProvider.overrideWith((ref) async => const [_home]),
      ],
    );
    addTearDown(c.dispose);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/home/services',
          builder: (_, __) => const ServicesCatalogScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder:
                  (_, s) =>
                      ServiceDetailScreen(serviceId: s.pathParameters['id']!),
            ),
          ],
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
  }

  testWidgets('catalog lists services with from-prices and turnaround', (
    tester,
  ) async {
    await pump(tester, '/home/services');
    expect(tester.takeException(), isNull);
    expect(find.text('Services & prices'), findsOneWidget);
    expect(find.text('₹79/pc', findRichText: true), findsOneWidget);
    // Cheapest item, not the base price.
    expect(find.text('₹149/pc', findRichText: true), findsOneWidget);
    expect(find.textContaining('48 hrs'), findsWidgets);
    expect(find.textContaining('3 days'), findsOneWidget); // specialty
  });

  testWidgets('grid is the default; the switch shows the list and sticks', (
    tester,
  ) async {
    await pump(tester, '/home/services');
    expect(find.byType(PremiumCard), findsNWidgets(4));
    final gridTile = tester.getSize(find.byType(PremiumCard).first).width;
    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    final listRow = tester.getSize(find.byType(PremiumCard).first).width;
    expect(listRow, greaterThan(gridTile * 1.6)); // full-width rows
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('services_view_grid'), isFalse);
  });

  testWidgets('search finds services by item name and shows its price', (
    tester,
  ) async {
    await pump(tester, '/home/services');
    await tester.enterText(find.byType(TextField), 'saree');
    await tester.pump();
    expect(find.text('Dry Clean'), findsOneWidget);
    expect(find.text('Home Linen'), findsNothing);
    expect(find.textContaining('Saree (Normal) ₹169'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'tuxedo');
    await tester.pump();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
  });

  testWidgets('category chips filter the list', (tester) async {
    await pump(tester, '/home/services');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Specialty'));
    await tester.pump();
    expect(find.text('Shoe Cleaning'), findsOneWidget);
    expect(find.text('Dry Clean'), findsNothing);
  });

  testWidgets('detail books with the service ticked when nothing is added', (
    tester,
  ) async {
    await pump(tester, '/home/services/dc');
    expect(find.text('Ready in 48 hrs'), findsOneWidget);
    expect(find.text('₹249/pc', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Book pickup with Dry Clean'));
    await tester.pumpAndSettle();
    expect(find.text('SUMMARY'), findsOneWidget);
    final draft = c.read(createOrderFlowProvider);
    expect(draft.selectedServices.map((s) => s.id), ['dc']);
    expect(draft.selectedSlot?.id, 's1');
    expect(draft.selectedAddress?.id, 'a1');
  });

  testWidgets('variants fold into one row with type chips', (tester) async {
    await pump(tester, '/home/services/dc');
    // One "Saree" row, not one row per type.
    expect(find.text('Saree'), findsOneWidget);
    expect(find.text('Saree (Heavy)'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Normal · ₹169'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Heavy · ₹209'), findsOneWidget);
  });

  testWidgets('add items on the service page and continue with them', (
    tester,
  ) async {
    await pump(tester, '/home/services/dc');
    // 2 shirts.
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Add one Shirt'));
    await tester.pumpAndSettle();
    // 1 heavy saree.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Heavy · ₹209'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();

    expect(find.text('3 items · ₹367'), findsOneWidget); // 2×79 + 209
    expect(find.text('Added: Heavy ×1'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('SUMMARY'), findsOneWidget);
    final draft = c.read(createOrderFlowProvider);
    expect(draft.garmentCounts, {'dc_g1': 2, 'dc_g5': 1});
    expect(draft.isSkippingItems, isFalse);
  });

  testWidgets('switch service on the page and keep one basket', (tester) async {
    await pump(tester, '/home/services/dc');
    await tester.tap(find.text('Add').first); // 1 Dry Clean shirt
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Dry Clean · 1'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Steam Press'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Steam Press'));
    await tester.pumpAndSettle();
    expect(find.text('Kurta'), findsOneWidget); // Steam Press items, same page
    await tester.tap(find.text('Add').first); // 1 Steam Press shirt
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, 'Steam Press · 1'), findsOneWidget);
    expect(find.text('2 items · ₹94'), findsOneWidget);
    expect(find.text('Across 2 services · estimate'), findsOneWidget);
    expect(c.read(createOrderFlowProvider).garmentCounts, {
      'dc_g1': 1,
      'sp_p1': 1,
    });
  });

  testWidgets('item search, added-only and price sort filters', (tester) async {
    await pump(tester, '/home/services/sp');
    await tester.enterText(find.byType(TextField), 'kur');
    await tester.pumpAndSettle();
    expect(find.text('Kurta'), findsOneWidget);
    expect(find.text('Pant'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No items match “zzz”.'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Pant'), findsOneWidget);

    await tester.tap(find.text('Add').at(1)); // 1 Pant
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Added (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Pant'), findsOneWidget);
    expect(find.text('Kurta'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All items'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(ChoiceChip, 'Price: high to low'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Price: high to low'));
    await tester.pumpAndSettle();
    final sareeY = tester.getTopLeft(find.text('Saree')).dy;
    final shirtY = tester.getTopLeft(find.text('Shirt')).dy;
    expect(sareeY, lessThan(shirtY)); // ₹60 before ₹15
  });
}
