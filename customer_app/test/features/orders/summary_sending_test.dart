import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  testWidgets('summary shows optional sending chips and friendly time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final date =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
        couponsProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(c.dispose);
    c.read(createOrderFlowProvider.notifier)
      ..setSlot(
        SlotModel(
          id: 's1',
          date: date,
          startTime: '08:00:00',
          endTime: '10:00:00',
          available: true,
        ),
      )
      ..setAddress(
        const AddressModel(
          id: 'a1',
          label: 'Home',
          addressLine1: 'Flat 302, Sector 15',
          city: 'Vashi',
          pincode: '400703',
          isDefault: true,
          type: 'home',
        ),
      );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const OrderSummaryScreen(),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    expect(find.text('Tomorrow · 8–10 AM'), findsOneWidget);
    // Pickup details come first; the sending row is compact.
    expect(
      tester.getTopLeft(find.text('PICKUP DETAILS')).dy,
      lessThan(tester.getTopLeft(find.text('OPTIONAL DETAILS')).dy),
    );
    expect(find.text('Not sure · optional'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);

    await tester.tap(find.text('What are you sending?'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('See prices and add items'), findsOneWidget);

    final first = kFallbackServices.firstWhere((s) => s.isActive);
    // "Not sure" starts selected; picking a service selects it instead.
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Not sure'))
          .selected,
      isTrue,
    );
    await tester.tap(find.widgetWithText(FilterChip, first.name));
    await tester.pump();
    expect(c.read(createOrderFlowProvider).selectedServices.map((s) => s.id), [
      first.id,
    ]);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Not sure'))
          .selected,
      isFalse,
    );

    await tester.tap(find.widgetWithText(FilterChip, 'Not sure'));
    await tester.pump();
    expect(c.read(createOrderFlowProvider).selectedServices, isEmpty);

    // Pick one again and close: the row shows the choice.
    await tester.tap(find.widgetWithText(FilterChip, first.name));
    await tester.pump();
    await tester.tap(find.text('Done'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(FilterChip), findsNothing);
    expect(find.text(first.name), findsOneWidget);
  });

  testWidgets('public offer code (PEZVO20) is taken off the total', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final date =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
        couponsProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith(
          (ref) async => const [
            ActivePromo(
              code: 'PEZVO20',
              title: '20% off',
              type: 'PercentDiscount',
              value: 20,
              minOrderAmount: 0,
              maxDiscountAmount: 100,
            ),
          ],
        ),
      ],
    );
    addTearDown(c.dispose);
    final svc = kFallbackServices.firstWhere((s) => s.isActive);
    final g = svc.garmentTypes.first;
    c.read(createOrderFlowProvider.notifier)
      ..setSlot(
        SlotModel(
          id: 's1',
          date: date,
          startTime: '08:00:00',
          endTime: '10:00:00',
          available: true,
        ),
      )
      ..setAddress(
        const AddressModel(
          id: 'a1',
          label: 'Home',
          addressLine1: 'Flat 302, Sector 15',
          city: 'Vashi',
          pincode: '400703',
          isDefault: true,
          type: 'home',
        ),
      )
      ..addService(svc)
      ..setGarmentCount(serviceId: svc.id, garmentTypeId: g.id, count: 5)
      ..setCouponCode('PEZVO20');
    final subtotal = c.read(createOrderFlowProvider).subtotal;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const OrderSummaryScreen(),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    final disc = (subtotal * 20 / 100).clamp(0, 100);
    expect(find.text('Coupon (PEZVO20)'), findsOneWidget);
    expect(find.text('-\u{20B9}${disc.toStringAsFixed(0)}'), findsOneWidget);
    expect(
      find.text('\u{20B9}${(subtotal - disc).toStringAsFixed(0)}'),
      findsWidgets,
    );
    expect(find.textContaining('on this order'), findsOneWidget);
    // The bill's own "You save ₹X" line (discounts + Pezvo Cash).
    expect(
      find.text('You save \u{20B9}${disc.toStringAsFixed(0)}'),
      findsOneWidget,
    );
  });

  testWidgets('wallet comes off last and shows as To pay', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final date =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    final c = ProviderContainer(
      overrides: [
        bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
        couponsProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith((ref) async => const []),
        rewardsSummaryProvider.overrideWith(
          (ref) async => const RewardsSummaryModel(
            walletBalance: 30,
            savedTotal: 0,
            deliveredOrders: 0,
            passportEarned: 0,
            passportRequired: 5,
            unrevealedScratchCards: 0,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    final svc = kFallbackServices.firstWhere((s) => s.isActive);
    final g = svc.garmentTypes.first;
    c.read(createOrderFlowProvider.notifier)
      ..setSlot(
        SlotModel(
          id: 's1',
          date: date,
          startTime: '08:00:00',
          endTime: '10:00:00',
          available: true,
        ),
      )
      ..setAddress(
        const AddressModel(
          id: 'a1',
          label: 'Home',
          addressLine1: 'Flat 302, Sector 15',
          city: 'Vashi',
          pincode: '400703',
          isDefault: true,
          type: 'home',
        ),
      )
      ..addService(svc)
      ..setGarmentCount(serviceId: svc.id, garmentTypeId: g.id, count: 5)
      ..setUseWallet(true);
    final subtotal = c.read(createOrderFlowProvider).subtotal;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const OrderSummaryScreen(),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    final used = subtotal < 30 ? subtotal : 30.0;
    expect(find.text('Pezvo Cash used'), findsOneWidget);
    expect(find.text('To pay'), findsOneWidget);
    expect(
      find.text('\u{20B9}${(subtotal - used).toStringAsFixed(0)}'),
      findsWidgets,
    );
    expect(find.textContaining('used on this bill'), findsOneWidget);
  });
  testWidgets(
    'coupon OR wallet: nudge applies coupon, parks wallet, switch brings it back',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final date =
          '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
      final c = ProviderContainer(
        overrides: [
          bookableServicesProvider.overrideWith(
            (ref) async => kFallbackServices,
          ),
          couponsProvider.overrideWith((ref) async => const []),
          carePreferencesProvider.overrideWith((ref) async => const []),
          activePromosProvider.overrideWith(
            (ref) async => const [
              ActivePromo(
                code: 'PEZVO20',
                title: '20% off',
                type: 'PercentDiscount',
                value: 20,
                minOrderAmount: 0,
                maxDiscountAmount: 100,
              ),
            ],
          ),
          rewardsSummaryProvider.overrideWith(
            (ref) async => const RewardsSummaryModel(
              walletBalance: 5000,
              savedTotal: 0,
              deliveredOrders: 0,
              passportEarned: 0,
              passportRequired: 5,
              unrevealedScratchCards: 0,
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      final svc = kFallbackServices.firstWhere((s) => s.isActive);
      final g = svc.garmentTypes.first;
      c.read(createOrderFlowProvider.notifier)
        ..setSlot(
          SlotModel(
            id: 's1',
            date: date,
            startTime: '08:00:00',
            endTime: '10:00:00',
            available: true,
          ),
        )
        ..setAddress(
          const AddressModel(
            id: 'a1',
            label: 'Home',
            addressLine1: 'Flat 302, Sector 15',
            city: 'Vashi',
            pincode: '400703',
            isDefault: true,
            type: 'home',
          ),
        )
        ..addService(svc)
        ..setGarmentCount(serviceId: svc.id, garmentTypeId: g.id, count: 5)
        ..setUseWallet(true);
      final subtotal = c.read(createOrderFlowProvider).subtotal;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const OrderSummaryScreen(),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      final disc = (subtotal * 20 / 100).clamp(0, 100);
      expect(
        find.text('Save \u{20B9}${disc.toStringAsFixed(0)} with PEZVO20'),
        findsOneWidget,
      );
      expect(find.textContaining('instead of Pezvo Cash'), findsOneWidget);
      await tester.tap(find.text('APPLY').first);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Coupon (PEZVO20)'), findsOneWidget);
      expect(find.textContaining('Pezvo Cash saved for later'), findsOneWidget);
      expect(find.textContaining('not used with a coupon'), findsOneWidget);
      expect(find.text('Pezvo Cash used'), findsNothing); // no wallet line
      expect(c.read(createOrderFlowProvider).useWallet, isFalse);

      // Turning the wallet back on takes the coupon off.
      await tester.tap(find.byType(Switch).last);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.read(createOrderFlowProvider).couponCode, isNull);
      expect(c.read(createOrderFlowProvider).useWallet, isTrue);
      expect(find.text('Pezvo Cash used'), findsOneWidget);
      expect(find.textContaining('not both'), findsOneWidget);
    },
  );
}
