import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_care_selector.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_preview_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/screens/services_catalog_screen.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart';

// GET /api/services shape with care levels on ironing (values as seeded).
const _ironId = '60000000-0000-0000-0000-000000000002';
const _shirt = '70000000-0000-0000-0000-000000000001';
const _pant = '70000000-0000-0000-0000-000000000002';

Map<String, dynamic> _level(
  String code,
  String name,
  double mult,
  int hours,
  double coins, {
  bool isDefault = false,
  String? badge,
  required int order,
  required double perPiece,
  required double from,
}) => {
  'id': 'lvl-$code',
  'code': code,
  'name': name,
  'benefits': '$name benefits',
  'priceMultiplier': mult,
  'turnaroundHours': hours,
  'coinMultiplier': coins,
  'isDefault': isDefault,
  'badgeText': badge,
  'sortOrder': order,
  'pricePerPiece': perPiece,
  'fromPrice': from,
};

final _ironJson = <String, dynamic>{
  'id': _ironId,
  'name': 'Steam Press',
  'displayName': 'Ironing (Steam Press)',
  'description': 'Crisp ironing',
  'category': 'clothes',
  'pricePerPiece': 19,
  'sortOrder': 1,
  'careLevelsEnabled': true,
  'careLevels': [
    _level(
      'express',
      'Premium Express',
      1.7,
      24,
      2,
      order: 3,
      perPiece: 32,
      from: 32,
    ),
    _level('regular', 'Regular', .8, 48, 1, order: 1, perPiece: 15, from: 15),
    _level(
      'premium',
      'Premium',
      1.15,
      48,
      2,
      isDefault: true,
      badge: 'Most chosen',
      order: 2,
      perPiece: 22,
      from: 22,
    ),
  ],
  'garmentTypes': [
    {
      'id': _shirt,
      'name': 'Shirt',
      'priceOverride': null,
      'sortOrder': 1,
      'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
    },
    {
      'id': _pant,
      'name': 'Pant',
      'priceOverride': null,
      'sortOrder': 2,
      'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
    },
  ],
  'treatments': [],
};

final _washJson = <String, dynamic>{
  'id': '60000000-0000-0000-0000-000000000003',
  'name': 'Wash & Fold',
  'description': 'Washed and folded',
  'category': 'clothes',
  'pricePerPiece': 30,
  'sortOrder': 2,
  'garmentTypes': [
    {
      'id': '70000000-0000-0000-0000-000000000009',
      'name': 'Towel',
      'priceOverride': 40,
      'sortOrder': 1,
    },
  ],
};

final _iron = ServiceModel.fromJson(_ironJson);
final _wash = ServiceModel.fromJson(_washJson);

const _guidAddress = AddressModel(
  id: '80000000-0000-0000-0000-000000000001',
  label: 'Home',
  addressLine1: 'Flat 302, Sector 15',
  city: 'Vashi',
  pincode: '400703',
  isDefault: true,
  type: 'home',
);

SlotModel _slot() {
  final t = DateTime.now().add(const Duration(days: 1));
  return SlotModel(
    id: '90000000-0000-0000-0000-000000000001',
    date:
        '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}',
    startTime: '08:00:00',
    endTime: '10:00:00',
    available: true,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // These tests are about ironing; the terms are ticked already (the
    // required-tick test below turns this off).
    PendingCheckout.termsAccepted = true;
  });
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  group('parsing', () {
    test('care fields parse and survive a round trip', () {
      expect(_iron.label, 'Ironing (Steam Press)');
      expect(_iron.name, 'Steam Press');
      expect(_iron.hasCareLevels, isTrue);
      expect(_iron.sortedCareLevels.map((l) => l.code), [
        'regular',
        'premium',
        'express',
      ]);
      expect(_iron.defaultCareLevel!.code, 'premium');
      expect(_iron.defaultCareLevel!.badgeText, 'Most chosen');
      expect(_iron.defaultCareLevel!.coinMultiplierLabel, '2×');
      expect(_iron.garmentTypes.first.carePrices, {
        'regular': 15.0,
        'premium': 22.0,
        'express': 32.0,
      });
      final again = ServiceModel.fromJson(
        jsonDecode(jsonEncode(_iron.toJson())) as Map<String, dynamic>,
      );
      expect(again.label, 'Ironing (Steam Press)');
      expect(again.careLevels.length, 3);
      expect(again.garmentTypes.first.carePrices!['express'], 32);
    });

    test('old responses without care fields still parse', () {
      expect(_wash.label, 'Wash & Fold');
      expect(_wash.hasCareLevels, isFalse);
      expect(_wash.defaultCareLevel, isNull);
      expect(_wash.garmentTypes.first.carePrices, isNull);
      expect(_wash.priceAt(_wash.garmentTypes.first, 'premium'), 40);
    });

    test('order care fields parse', () {
      final o = OrderDetailModel.fromJson({
        'id': 'o1',
        'totalAmount': 88,
        'careLevelCode': 'premium',
        'careLevelName': 'Premium',
        'careTurnaroundHours': 48,
        'items': [
          {
            'id': 'i1',
            'serviceName': 'Steam Press',
            'garmentTypeName': 'Shirt',
            'treatmentName': 'Premium',
            'careLevelCode': 'premium',
            'quantity': 4,
            'pricePerPiece': 22,
          },
        ],
      });
      expect(o.careLevelName, 'Premium');
      expect(o.careTurnaroundHours, 48);
      expect(o.items.single.careLevelCode, 'premium');
    });
  });

  group('pricing', () {
    CreateOrderFlowState flow({String? level, int shirts = 3, int pants = 1}) =>
        CreateOrderFlowState(
          selectedServices: [_iron, _wash],
          garmentCounts: {
            '${_iron.id}_$_shirt': shirts,
            '${_iron.id}_$_pant': pants,
          },
          careLevels: {if (level != null) _iron.id: level},
        );

    test('prices switch with the level; default is Premium', () {
      expect(flow().subtotal, 88); // 4 × ₹22
      expect(flow(level: 'regular').subtotal, 60);
      expect(flow(level: 'express').subtotal, 128);
      final items = flow(level: 'regular').orderItems;
      expect(items.map((i) => i.careLevel).toSet(), {'regular'});
      expect(items.first.toJson()['careLevel'], 'regular');
    });

    test('upgrade difference from Regular to Premium', () {
      final f = flow(level: 'regular');
      final target = f.upgradeTargetFor(_iron)!;
      expect(target.code, 'premium');
      expect(f.upgradeDifference(_iron, target), 28); // 4 × (22 − 15)
      expect(flow().upgradeTargetFor(_iron), isNull);
      expect(flow(level: 'express').upgradeTargetFor(_iron), isNull);
    });

    test('express base leaves out care lines; coins weighted by money', () {
      final f = CreateOrderFlowState(
        selectedServices: [_iron, _wash],
        garmentCounts: {
          '${_iron.id}_$_shirt': 4, // ₹88 at Premium (2× coins)
          '${_wash.id}_${_wash.garmentTypes.first.id}': 1, // ₹40 (1×)
        },
        isExpressDelivery: true,
      );
      expect(f.plainSubtotal, 40);
      expect(f.expressBase(), 40);
      expect(f.allCareLines, isFalse);
      expect(f.effectiveExpress, isTrue);
      expect(f.coinMultiplier, closeTo((88 * 2 + 40) / 128, 1e-9));
      // Only care lines: the separate express option is off.
      final careOnly = flow().copyWith(isExpressDelivery: true);
      expect(careOnly.allCareLines, isTrue);
      expect(careOnly.effectiveExpress, isFalse);
      expect(careOnly.expressBase(), 0);
    });

    test('minimum order raises item orders only', () {
      expect(flow().billSubtotal(minOrderValue: 299), 299);
      expect(flow().minOrderTopUp(minOrderValue: 299), 211);
      const empty = CreateOrderFlowState();
      expect(empty.billSubtotal(minOrderValue: 299), 0);
      // The express % runs on the raised amount minus care lines (as the API).
      expect(flow(level: 'express').expressBase(minOrderValue: 299), 299 - 128);
    });

    test('estimate helpers use API rates', () {
      final premium = _iron.careLevelOrDefault(null)!;
      expect(perPieceRates(_iron, premium), 'Shirt ₹22 · Pant ₹22');
      expect(typicalPiecePrice(_iron, premium), 22);
      expect(estimateRange(ClothesCount.tenTo20, 22), '₹220–₹440');
      expect(firstCareService([_wash, _iron])?.id, _iron.id);
      expect(firstCareService([_wash]), isNull);
    });
  });

  testWidgets('service page: level cards switch item prices live', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => [_iron, _wash]),
        nextSlotsProvider.overrideWith((ref) async => [_slot()]),
        homeAddressesProvider.overrideWith((ref) async => const [_guidAddress]),
      ],
    );
    addTearDown(c.dispose);
    final router = GoRouter(
      initialLocation: '/home/services/$_ironId',
      routes: [
        GoRoute(
          path: '/home/services/:id',
          builder:
              (_, s) => ServiceDetailScreen(serviceId: s.pathParameters['id']!),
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
    expect(tester.takeException(), isNull);
    expect(find.text('Ironing (Steam Press)'), findsWidgets);
    expect(find.text('Regular'), findsOneWidget);
    expect(find.text('Premium Express'), findsOneWidget);
    expect(find.text('MOST CHOSEN'), findsOneWidget);
    // Premium (default) prices.
    expect(find.text('₹22/pc', findRichText: true), findsNWidgets(2));
    await tester.tap(find.text('Regular'));
    await tester.pumpAndSettle();
    expect(c.read(createOrderFlowProvider).careLevels[_ironId], 'regular');
    expect(find.text('₹15/pc', findRichText: true), findsNWidgets(2));
    expect(find.text('₹22/pc', findRichText: true), findsNothing);
  });

  Future<ProviderContainer> pumpSummary(
    WidgetTester tester, {
    Map<String, String> config = const {},
    OrderPreview? preview,
    Map<String, int> counts = const {},
    String? level,
    List<ServiceModel> sending = const [],
    String? lastTime,
  }) async {
    SharedPreferences.setMockInitialValues({
      'app_config_cache': jsonEncode(config),
    });
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => [_iron, _wash]),
        couponsProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith((ref) async => const []),
        orderPreviewFetcherProvider.overrideWithValue((_) async => preview),
      ],
    );
    addTearDown(c.dispose);
    final n =
        c.read(createOrderFlowProvider.notifier)
          ..setSlot(_slot())
          ..setAddress(_guidAddress)
          ..setUseWallet(false);
    if (counts.isNotEmpty) n.addService(_iron);
    counts.forEach(
      (g, q) =>
          n.setGarmentCount(serviceId: _ironId, garmentTypeId: g, count: q),
    );
    if (level != null) n.setCareLevel(_ironId, level);
    for (final svc in sending) {
      n.addService(svc);
    }
    if (lastTime != null) n.suggestCareLevel(_ironId, lastTime, lastTime: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const OrderSummaryScreen()),
              // A guest who has ticked everything is sent to sign in.
              GoRoute(
                path: '/auth/email',
                builder: (_, _) => const Scaffold(body: Text('Sign in')),
              ),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return c;
  }

  testWidgets('summary: Regular lines offer a one-tap Premium upgrade', (
    tester,
  ) async {
    final c = await pumpSummary(
      tester,
      counts: {_shirt: 3, _pant: 1},
      level: 'regular',
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Ironing (Steam Press) · Regular'), findsOneWidget);
    expect(find.text('Make it Premium for ₹28 more'), findsOneWidget);
    expect(find.textContaining('Double cashback'), findsOneWidget);
    expect(find.textContaining('Regular · Ready in 48 hrs'), findsOneWidget);
    await tester.tap(find.text('Upgrade all to Premium'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.read(createOrderFlowProvider).careLevels[_ironId], 'premium');
    expect(find.text('Make it Premium for ₹28 more'), findsNothing);
    expect(find.text('Ironing (Steam Press) · Premium'), findsOneWidget);
  });

  testWidgets('summary: no items → one level for the pickup', (tester) async {
    final c = await pumpSummary(tester);
    expect(tester.takeException(), isNull);
    // No modal when the summary opens: a plain ironing message instead.
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(
      find.textContaining('Ironing in this order: Premium.'),
      findsOneWidget,
    );
    // Persistent, tappable ironing row instead of a wall of cards.
    expect(find.text('Ironing: Premium · ₹22/shirt'), findsOneWidget);
    expect(find.text('Confirm pickup · Premium'), findsOneWidget);
    // Near the button: what Premium is and that it can change at the door.
    expect(
      find.text('Ironing · Premium: Premium benefits · Ready in 48 hrs'),
      findsOneWidget,
    );
    expect(
      find.text(
        'You can change the level at the door before the rider counts.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('10–20'));
    await tester.pump();
    // The selected count chip is brand teal, not Material's default purple.
    final seg = tester.widget<SegmentedButton<ClothesCount>>(
      find.byType(SegmentedButton<ClothesCount>),
    );
    expect(
      seg.style?.backgroundColor?.resolve({WidgetState.selected}),
      AppColors.primary,
    );
    expect(
      find.text(
        "Estimate ₹220–₹440 at Premium. Final bill after the rider's count.",
      ),
      findsOneWidget,
    );
    // Change → the sheet → Regular.
    await tester.tap(find.text('Ironing: Premium · ₹22/shirt'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    expect(
      find.text(
        'Prices shown for a shirt. Other items vary. Final bill after the '
        'rider counts; you approve it.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Regular'));
    await tester.pump();
    await tester.tap(find.text('Confirm Regular'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm pickup · Regular'), findsOneWidget);
    expect(c.read(createOrderFlowProvider).careLevelConfirmed, isTrue);
    final req = c
        .read(createOrderFlowProvider.notifier)
        .buildRequest(careService: _iron);
    expect(req.toJson()['careLevel'], 'regular');
    expect(req.toJson()['careServiceId'], _ironId);
    expect(req.items, isEmpty);
  });

  testWidgets('home quick-book goes through the summary and the level sheet', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => [_iron, _wash]),
        nextSlotsProvider.overrideWith((ref) async => [_slot()]),
        homeAddressesProvider.overrideWith((ref) async => const [_guidAddress]),
        couponsProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
        bookAgainProvider.overrideWith((ref) async => null),
        orderPreviewFetcherProvider.overrideWithValue((_) async => null),
      ],
    );
    addTearDown(c.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (context, _) => Scaffold(
                body: QuickBookCard(
                  onMoreTimes: () {},
                  // Same as HomeScreen: quick-book always opens the summary.
                  onContinue: (_) => context.push('/order/summary'),
                ),
              ),
        ),
        GoRoute(
          path: '/order/summary',
          builder: (_, _) => const OrderSummaryScreen(),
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
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Home's header keeps the saved addresses loaded.
    c.listen(homeAddressesProvider, (_, _) {});
    await tester.runAsync(() => c.read(homeAddressesProvider.future));
    await tester.tap(find.textContaining('Book pickup ·'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(OrderSummaryScreen), findsOneWidget);
    expect(find.text('Ironing: Premium · ₹22/shirt'), findsOneWidget);
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
  });

  testWidgets('Confirm pickup asks for the ironing level once', (tester) async {
    final c = await pumpSummary(tester);
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    expect(
      find.text(
        'Care levels are for ironing only. Dry clean, home linen, shoes and '
        'other services are priced as listed.',
      ),
      findsOneWidget,
    );
    expect(find.text('Not sending ironing'), findsOneWidget);
    await tester.tap(find.text('Confirm Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(c.read(createOrderFlowProvider).careLevelConfirmed, isTrue);
    // Confirmed: the booking goes on (a guest is sent to sign in).
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('terms tick is required on every order, before the level', (
    tester,
  ) async {
    PendingCheckout.termsAccepted = false;
    final c = await pumpSummary(tester);
    expect(find.textContaining("I've read and agree to the "), findsOneWidget);
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(
      find.text('Please accept the terms to place your order'),
      findsOneWidget,
    );
    expect(find.text('How should we iron your clothes?'), findsNothing);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    expect(c.read(createOrderFlowProvider).careLevelConfirmed, isFalse);
  });

  testWidgets('closing the level modal books nothing', (tester) async {
    final c = await pumpSummary(tester);
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    // A tap outside does nothing: it's a modal the customer has to answer.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to order'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(c.read(createOrderFlowProvider).careLevelConfirmed, isFalse);
  });

  testWidgets('"Not sending ironing" books without a level', (tester) async {
    final c = await pumpSummary(tester);
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not sending ironing'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ironing: '), findsNothing);
    final req = c
        .read(createOrderFlowProvider.notifier)
        .buildRequest(careService: _iron);
    expect(req.toJson()['careLevel'], isNull);
  });

  testWidgets('no sheet and no level row when ironing is not being sent', (
    tester,
  ) async {
    final c = await pumpSummary(tester, sending: [_wash]);
    expect(find.textContaining('Ironing: '), findsNothing);
    expect(
      find.textContaining('Ironing is not included in this order.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'You can change the level at the door before the rider counts.',
      ),
      findsNothing,
    );
    await tester.tap(find.text('Confirm pickup'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    // No extra popup: the message on the summary is enough.
    expect(find.text('Ironing is not included'), findsNothing);
    expect(
      c
          .read(createOrderFlowProvider.notifier)
          .buildRequest(careService: _iron)
          .toJson()['careLevel'],
      isNull,
    );
  });

  testWidgets('ironing items: the row shows and the sheet asks on confirm', (
    tester,
  ) async {
    await pumpSummary(tester, counts: {_shirt: 3});
    expect(find.text('Ironing: Premium · ₹22/shirt'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm pickup'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
  });

  testWidgets('Book again pre-selects last time\'s level and still asks', (
    tester,
  ) async {
    final c = await pumpSummary(tester, lastTime: 'regular');
    expect(find.text('Ironing: Regular · ₹15/shirt'), findsOneWidget);
    expect(find.text('Same as last time: Regular'), findsOneWidget);
    expect(c.read(createOrderFlowProvider).careLevelConfirmed, isFalse);
    await tester.tap(find.text('Confirm pickup · Regular'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    expect(find.text('Same as last time: Regular'), findsNWidgets(2));
    expect(find.text('Confirm Regular'), findsOneWidget);
  });

  // ─── Admin: Booking questions (care_level_prompt / no-ironing reminder) ──

  group('booking question settings', () {
    test('prompt parses with always as the default', () {
      expect(CareLevelPrompt.parse(null), CareLevelPrompt.always);
      expect(CareLevelPrompt.parse('always'), CareLevelPrompt.always);
      expect(
        CareLevelPrompt.parse(' If_Not_Chosen '),
        CareLevelPrompt.ifNotChosen,
      );
      expect(CareLevelPrompt.parse('off'), CareLevelPrompt.off);
      expect(CareLevelPrompt.parse('nonsense'), CareLevelPrompt.always);
      const empty = AppConfigState();
      expect(empty.careLevelPrompt, CareLevelPrompt.always);
      expect(empty.careNoIroningReminder, isTrue);
      const set = AppConfigState(
        values: {'care_level_prompt': 'off', 'care_no_ironing_reminder': 'off'},
      );
      expect(set.careLevelPrompt, CareLevelPrompt.off);
      expect(set.careNoIroningReminder, isFalse);
    });

    test('when the level modal is due, per mode', () {
      const fresh = CreateOrderFlowState();
      final picked = fresh.copyWith(careLevelConfirmed: true);
      final answered = picked.copyWith(careLevelAsked: true);
      // Always: until the modal itself was answered, even after a Home pick.
      expect(fresh.shouldAskCareLevel(_iron, CareLevelPrompt.always), isTrue);
      expect(picked.shouldAskCareLevel(_iron, CareLevelPrompt.always), isTrue);
      expect(
        answered.shouldAskCareLevel(_iron, CareLevelPrompt.always),
        isFalse,
      );
      // If not chosen: a pick anywhere skips it.
      expect(
        fresh.shouldAskCareLevel(_iron, CareLevelPrompt.ifNotChosen),
        isTrue,
      );
      expect(
        picked.shouldAskCareLevel(_iron, CareLevelPrompt.ifNotChosen),
        isFalse,
      );
      // Off: never.
      expect(fresh.shouldAskCareLevel(_iron, CareLevelPrompt.off), isFalse);
      // No ironing in the order: no level modal in any mode.
      final declined = fresh.copyWith(ironingDeclined: true);
      for (final m in CareLevelPrompt.values) {
        expect(declined.shouldAskCareLevel(_iron, m), isFalse);
      }
    });
  });

  testWidgets('prompt always: asks once even after a Home pick', (
    tester,
  ) async {
    final c = await pumpSummary(tester, level: 'express');
    await tester.pumpAndSettle();
    // Never on open; on Confirm pickup, with the Home pick pre-selected.
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(
      find.textContaining("You'll confirm the level before booking."),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirm pickup · Premium Express'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    expect(find.text('Confirm Premium Express'), findsOneWidget);
    await tester.tap(find.text('Confirm Premium Express'));
    await tester.pumpAndSettle();
    expect(c.read(createOrderFlowProvider).careLevelAsked, isTrue);
    // Asked once, then the booking goes on.
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('prompt if_not_chosen: a Home pick skips the modal', (
    tester,
  ) async {
    await pumpSummary(
      tester,
      config: {'care_level_prompt': 'if_not_chosen'},
      level: 'express',
    );
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(find.text('Ironing: Premium Express · ₹32/shirt'), findsOneWidget);
    await tester.tap(find.text('Confirm pickup · Premium Express'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
  });

  testWidgets('prompt if_not_chosen: no pick yet still asks', (tester) async {
    await pumpSummary(tester, config: {'care_level_prompt': 'if_not_chosen'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
  });

  testWidgets('prompt off: never asks, the level row stays', (tester) async {
    final c = await pumpSummary(tester, config: {'care_level_prompt': 'off'});
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(find.text('Ironing: Premium · ₹22/shirt'), findsOneWidget);
    expect(
      find.textContaining('Ironing in this order: Premium.'),
      findsOneWidget,
    );
    expect(find.textContaining("You'll confirm the level"), findsNothing);
    // The customer can still change it from the row.
    await tester.tap(find.text('Ironing: Premium · ₹22/shirt'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm pickup · Premium'));
    await tester.pumpAndSettle();
    expect(find.text('How should we iron your clothes?'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    // The pre-selected level is booked.
    expect(
      c
          .read(createOrderFlowProvider.notifier)
          .buildRequest(careService: _iron)
          .toJson()['careLevel'],
      'premium',
    );
  });

  testWidgets('no-ironing reminder off: no "not included" card', (
    tester,
  ) async {
    await pumpSummary(
      tester,
      config: {'care_no_ironing_reminder': 'off'},
      sending: [_wash],
    );
    // The summary card is off; there is no popup either.
    expect(
      find.textContaining('Ironing is not included in this order.'),
      findsNothing,
    );
    await tester.tap(find.text('Confirm pickup'));
    await tester.pumpAndSettle();
    expect(find.text('Ironing is not included'), findsNothing);
    expect(find.text('How should we iron your clothes?'), findsNothing);
  });

  testWidgets('summary fallback: below the minimum shows the top-up', (
    tester,
  ) async {
    await pumpSummary(
      tester,
      config: {'min_order_value': '299'},
      counts: {_shirt: 3, _pant: 1},
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Minimum order top-up'), findsOneWidget);
    expect(find.text('+₹211'), findsOneWidget); // 299 − 88
    expect(find.text('₹299'), findsWidgets); // total on the raised amount
  });

  testWidgets('summary uses the server preview figures', (tester) async {
    await pumpSummary(
      tester,
      config: {'min_order_value': '299'},
      counts: {_shirt: 3, _pant: 1},
      preview: const OrderPreview(
        itemsSubtotal: 76,
        minOrderValue: 299,
        minOrderTopUp: 223,
        subTotal: 299,
        walletDiscount: 59,
        totalAmount: 240,
        cashbackToEarn: 2,
        cashbackPercent: 1,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('₹76'), findsOneWidget);
    expect(find.text('+₹223'), findsOneWidget);
    expect(find.text('-₹59'), findsOneWidget);
    expect(find.text('To pay'), findsOneWidget);
    expect(find.text('₹240'), findsWidgets);
    expect(find.text("You'll get ₹2 back after delivery"), findsOneWidget);
    expect(find.text('Pezvo Cash used'), findsOneWidget);
  });

  testWidgets('home selector stores the level for the booking', (tester) async {
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => [_wash, _iron]),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: HomeCareSelector()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('How should we care for your clothes?'), findsOneWidget);
    expect(find.text('from ₹15'), findsOneWidget);
    expect(find.text('from ₹22'), findsOneWidget);
    await tester.tap(find.text('Premium Express'));
    await tester.pump();
    expect(c.read(createOrderFlowProvider).careLevels[_ironId], 'express');
  });

  testWidgets('home selector hides without care levels', (tester) async {
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => [_wash]),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: HomeCareSelector())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('How should we care for your clothes?'), findsNothing);
  });
}
