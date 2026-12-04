import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/core/router/main_shell.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/home/presentation/widgets/pezvo_home_view.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/rewards/domain/models/rewards_models.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';

// Sample data only — mirrors the shapes the API returns.
final _tomorrow = DateTime.now().add(const Duration(days: 1));
String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

final _slots = [
  SlotModel(
    id: 's1',
    date: _d(_tomorrow),
    startTime: '08:00:00',
    endTime: '10:00:00',
    available: true,
  ),
  SlotModel(
    id: 's2',
    date: _d(_tomorrow),
    startTime: '10:00:00',
    endTime: '12:00:00',
    available: true,
  ),
  SlotModel(
    id: 's3',
    date: _d(_tomorrow),
    startTime: '18:00:00',
    endTime: '20:00:00',
    available: true,
  ),
];

final _coupon = CouponModel(
  id: 'c1',
  code: 'WELCOME150',
  type: '1',
  value: 150,
  minOrderAmount: 299,
  source: 'welcome',
  isUsed: false,
  expiresAt: DateTime.now().add(const Duration(days: 20)),
  createdAt: DateTime.now(),
);

const _address = AddressModel(
  id: 'a1',
  label: 'Home',
  addressLine1: 'Flat 302, Sector 15',
  city: 'Vashi',
  pincode: '400703',
  isDefault: true,
  type: 'home',
);

const _services = [
  ServiceItem(
    id: '1',
    name: 'Dry Clean',
    emoji: '',
    priceLabel: '₹79',
    unit: 'per piece',
    startingPrice: 79,
  ),
  ServiceItem(
    id: '2',
    name: 'Wash + Iron',
    emoji: '',
    priceLabel: '₹29',
    unit: 'per piece',
    startingPrice: 29,
  ),
  ServiceItem(
    id: '3',
    name: 'Iron Only',
    emoji: '',
    priceLabel: '₹12',
    unit: 'per piece',
    startingPrice: 12,
  ),
  ServiceItem(
    id: '4',
    name: 'Shoe Cleaning',
    emoji: '',
    priceLabel: '₹199',
    unit: 'per pair',
    startingPrice: 199,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Widget app(
    ProviderContainer container, {
    double scale = 1,
    bool dark = false,
    void Function(bool)? onContinue,
  }) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
      home: Scaffold(
        body: PezvoHomeView(
          name: 'Aarav',
          onBook: () {},
          onServices: () {},
          onOrders: () {},
          onAddress: () {},
          onSupport: () {},
          onCare: () {},
          onCart: () {},
          onRefresh: () async {},
          header: HomeAddressHeader(onAddress: () {}, onSupport: () {}),
          bookingCard: QuickBookCard(
            onMoreTimes: () {},
            onContinue: onContinue ?? (_) {},
          ),
          serviceTiles: HomeServiceTiles(onTap: (_) {}),
        ),
        bottomNavigationBar: PezvoNavigationBar(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
        ),
      ),
    ),
  );

  ProviderContainer container() => ProviderContainer(
    overrides: [
      nextSlotsProvider.overrideWith((ref) async => _slots),
      homeAddressesProvider.overrideWith((ref) async => const [_address]),
      couponsProvider.overrideWith((ref) async => [_coupon]),
      activePromosProvider.overrideWith((ref) async => const []),
      servicesListProvider.overrideWith((ref) async => _services),
    ],
  );

  for (final scale in [1.0, 1.6]) {
    testWidgets('A+B home renders without overflow at ${scale}x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = container();
      addTearDown(c.dispose);
      await tester.pumpWidget(app(c, scale: scale));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Hi Aarav, when should we come?'), findsOneWidget);
      expect(find.text('Home'), findsWidgets);
      expect(find.textContaining('WELCOME150'), findsOneWidget);
      expect(
        find.textContaining('Book pickup · Tomorrow 8–10 AM'),
        findsOneWidget,
      );
      expect(find.text('₹79/pc', findRichText: true), findsOneWidget);

      if (scale == 1.0) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/aplusb_home.png'),
        );
      }
    });
  }

  testWidgets('booking saves slot, address and best coupon', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = container();
    addTearDown(c.dispose);
    bool? continuedWithAddress;
    await tester.pumpWidget(
      app(c, onContinue: (has) => continuedWithAddress = has),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tomorrow').at(2));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Book pickup · Tomorrow 6–8 PM'),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('Book pickup'));
    await tester.pumpAndSettle();

    final draft = c.read(createOrderFlowProvider);
    expect(draft.selectedSlot?.id, 's3');
    expect(draft.selectedAddress?.id, 'a1');
    expect(draft.couponCode, 'WELCOME150');
    expect(continuedWithAddress, isTrue);
  });

  testWidgets('A+B home renders in dark mode', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(c, dark: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/aplusb_home_dark.png'),
    );
  });
}
