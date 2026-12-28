import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/core/services/fcm_service.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/data/auth_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';
import 'package:pezvo_app/features/auth/presentation/after_login.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/data/saved_booking.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/saved_booking_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/saved_booking_widgets.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/screens/services_catalog_screen.dart';

class _UnusedRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthNotifier {
  _Auth() : super(_UnusedRepository(), FcmService());

  void signIn() => state = const AuthState(
    status: AuthStatus.authenticated,
    user: UserModel(
      id: 'u1',
      phone: '9999999999',
      name: 'Neha Shah',
      role: 'customer',
      referralCode: '',
    ),
  );

  void signOut() => state = const AuthState(status: AuthStatus.unauthenticated);
}

const _service = ServiceModel(
  id: 'sp',
  name: 'Steam Press',
  description: 'Crisp ironing',
  category: 'clothes',
  pricePerPiece: 15,
  isActive: true,
  sortOrder: 1,
  garmentTypes: [
    GarmentTypeModel(id: 'p1', serviceId: 'sp', name: 'Shirt', sortOrder: 1),
  ],
);

String _day(int addDays) => DateTime.now()
    .add(Duration(days: addDays))
    .toIso8601String()
    .substring(0, 10);

final _slot = SlotModel(
  id: 's1',
  date: _day(1),
  startTime: '10:00:00',
  endTime: '12:00:00',
  available: true,
);

const _guestAddress = AddressModel(
  id: 'guest-1',
  label: 'Home',
  addressLine1: 'Casa Bella, Palava',
  city: 'Dombivli East',
  pincode: '421204',
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PendingCheckout.clear();
    PendingCheckout.onChanged = null;
  });

  group('SavedBooking', () {
    test('round-trips through JSON', () {
      final b = SavedBooking(
        savedAt: DateTime.utc(2026, 12, 28, 9),
        slot: _slot,
        express: true,
        address: _guestAddress,
        couponCode: 'WELCOME50',
        termsAccepted: true,
        next: '/order/summary',
      );
      final back = SavedBooking.tryParse(jsonEncode(b.toJson()))!;
      expect(back.savedAt, DateTime.utc(2026, 12, 28, 9));
      expect(back.slot!.id, 's1');
      expect(back.slot!.startTime, '10:00:00');
      expect(back.express, isTrue);
      expect(back.address!.id, 'guest-1');
      expect(back.address!.pincode, '421204');
      expect(back.couponCode, 'WELCOME50');
      expect(back.termsAccepted, isTrue);
      expect(back.next, '/order/summary');
    });

    test('ignores corrupt data, other versions and non-booking routes', () {
      expect(SavedBooking.tryParse('{not json'), isNull);
      expect(SavedBooking.tryParse('[]'), isNull);
      expect(
        SavedBooking.tryParse(jsonEncode({'v': 99, 'savedAt': '2026-01-01'})),
        isNull,
      );
      final b = SavedBooking.tryParse(
        jsonEncode({
          'v': 1,
          'savedAt': '2026-12-28T09:00:00Z',
          'next': '/home/profile',
        }),
      )!;
      expect(b.next, isNull);
    });
  });

  group('SavedBookingStore', () {
    test('saves and loads', () async {
      final now = DateTime(2026, 12, 28, 10);
      await SavedBookingStore.save(
        SavedBooking(savedAt: now, slot: _slot, next: '/order/address'),
      );
      final b = await SavedBookingStore.load(now: now);
      expect(b!.slot!.id, 's1');
      expect(b.next, '/order/address');
    });

    test('drops a booking older than 7 days, with its items', () async {
      final saved = DateTime(2026, 12, 1);
      SharedPreferences.setMockInitialValues({
        'order_draft_garment_counts': '{"sp_p1":3}',
      });
      await SavedBookingStore.save(SavedBooking(savedAt: saved, slot: _slot));
      expect(
        await SavedBookingStore.load(now: saved.add(const Duration(days: 6))),
        isNotNull,
      );
      expect(
        await SavedBookingStore.load(now: saved.add(const Duration(days: 8))),
        isNull,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SavedBookingStore.key), isNull);
      expect(prefs.getString('order_draft_garment_counts'), isNull);
    });

    test('removes corrupt saved data', () async {
      SharedPreferences.setMockInitialValues({
        SavedBookingStore.key: '{"v":1,"savedAt":',
      });
      expect(await SavedBookingStore.load(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SavedBookingStore.key), isNull);
    });

    test('restore fills the pending destination, terms and draft', () async {
      await SavedBookingStore.save(
        SavedBooking(
          savedAt: DateTime.now(),
          slot: _slot,
          address: _guestAddress,
          couponCode: 'WELCOME50',
          termsAccepted: true,
          next: '/order/summary',
        ),
      );
      await PendingCheckout.restore();
      expect(PendingCheckout.next, '/order/summary');
      expect(PendingCheckout.termsAccepted, isTrue);
      final c = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => _Auth())],
      );
      addTearDown(c.dispose);
      final flow = c.read(createOrderFlowProvider);
      expect(flow.selectedSlot!.id, 's1');
      expect(flow.selectedAddress!.id, 'guest-1');
      expect(flow.couponCode, 'WELCOME50');
      expect(c.read(savedBookingProvider), isTrue);
    });
  });

  group('next step after login', () {
    test('furthest valid step', () {
      const empty = CreateOrderFlowState();
      expect(PendingCheckout.stepFor(empty), isNull);
      const items = CreateOrderFlowState(
        selectedServices: [_service],
        garmentCounts: {'sp_p1': 3},
      );
      expect(PendingCheckout.stepFor(items), '/order/slots');
      expect(
        PendingCheckout.stepFor(items.copyWith(selectedSlot: _slot)),
        '/order/address',
      );
      expect(
        PendingCheckout.stepFor(
          items.copyWith(selectedSlot: _slot, selectedAddress: _guestAddress),
        ),
        '/order/summary',
      );
    });

    test('a saved booking is opened after login and welcomed', () {
      final flow = const CreateOrderFlowState(
        selectedServices: [_service],
        garmentCounts: {'sp_p1': 3},
      ).copyWith(selectedSlot: _slot, selectedAddress: _guestAddress);
      PendingCheckout.prepareAfterLogin(
        flow,
        hadSavedBooking: true,
        needsSetup: true,
      );
      expect(PendingCheckout.next, '/order/summary');
      expect(PendingCheckout.justLoggedIn, isTrue);
      expect(PendingCheckout.newCustomer, isTrue);
    });

    test('no booking: normal login to home', () {
      PendingCheckout.prepareAfterLogin(
        const CreateOrderFlowState(),
        hadSavedBooking: false,
        needsSetup: false,
      );
      expect(PendingCheckout.next, isNull);
      expect(PendingCheckout.justLoggedIn, isFalse);
    });

    testWidgets('goes to the booking step with Home underneath', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/auth/email',
        routes: [
          GoRoute(
            path: '/auth/email',
            builder:
                (context, _) => Scaffold(
                  body: TextButton(
                    onPressed: () => goHomeThenBooking(context),
                    child: const Text('done'),
                  ),
                ),
          ),
          GoRoute(path: '/home', builder: (_, _) => const Text('HOME')),
          GoRoute(
            path: '/order/summary',
            builder: (_, _) => const Text('SUMMARY'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      PendingCheckout.next = '/order/summary';
      await tester.tap(find.text('done'));
      await tester.pumpAndSettle();
      expect(find.text('SUMMARY'), findsOneWidget);
      expect(PendingCheckout.next, isNull);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });
  });

  group('pickup time re-check', () {
    test('a passed time is gone', () async {
      final past = SlotModel(
        id: 's0',
        date: _day(-1),
        startTime: '10:00:00',
        endTime: '12:00:00',
        available: true,
      );
      expect(await pickupSlotGone(past, (_) async => [past]), isTrue);
    });

    test('a full or missing time is gone; an open one is kept', () async {
      final full = SlotModel(
        id: 's1',
        date: _slot.date,
        startTime: '10:00:00',
        endTime: '12:00:00',
        available: false,
        remainingCount: 0,
      );
      expect(await pickupSlotGone(_slot, (_) async => [full]), isTrue);
      expect(await pickupSlotGone(_slot, (_) async => const []), isTrue);
      expect(await pickupSlotGone(_slot, (_) async => [_slot]), isFalse);
      // Can't check (offline): keep it, the server checks on booking.
      expect(
        await pickupSlotGone(_slot, (_) async => throw Exception('offline')),
        isFalse,
      );
    });

    test('message names the time and keeps everything else', () {
      expect(
        slotGoneMessage(_slot),
        endsWith(
          'is no longer available. Pick another time, everything else is kept.',
        ),
      );
    });
  });

  group('saving as the guest books', () {
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('saved while a guest, kept after login, cleared on order', () async {
      final auth = _Auth();
      final c = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => auth)],
      );
      addTearDown(c.dispose);
      c.read(savedBookingProvider);
      final flow = c.read(createOrderFlowProvider.notifier);
      flow.addService(_service);
      flow.setGarmentCount(serviceId: 'sp', garmentTypeId: 'p1', count: 3);
      flow.setSlot(_slot);
      flow.setAddress(_guestAddress);
      PendingCheckout.termsAccepted = true;
      await settle();
      expect(c.read(savedBookingProvider), isTrue);
      var saved = await SavedBookingStore.load();
      expect(saved!.slot!.id, 's1');
      expect(saved.address!.id, 'guest-1');
      expect(saved.termsAccepted, isTrue);

      // Login (guest → account) keeps the booking.
      auth.signIn();
      await settle();
      expect(c.read(createOrderFlowProvider).totalItemCount, 3);
      expect(c.read(savedBookingProvider), isTrue);

      // Order placed: the draft resets and the saved booking goes.
      flow.reset();
      await settle();
      expect(c.read(savedBookingProvider), isFalse);
      saved = await SavedBookingStore.load();
      expect(saved, isNull);
    });

    test('cleared on logout and on Remove', () async {
      final auth = _Auth()..signIn();
      final c = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => auth)],
      );
      addTearDown(c.dispose);
      await SavedBookingStore.save(
        SavedBooking(savedAt: DateTime.now(), slot: _slot),
      );
      c.read(savedBookingProvider);
      c.read(createOrderFlowProvider.notifier).setSlot(_slot);
      PendingCheckout.next = '/order/summary';
      auth.signOut();
      await settle();
      expect(await SavedBookingStore.load(), isNull);
      expect(PendingCheckout.next, isNull);

      // Remove (as a guest with a booking).
      c.read(createOrderFlowProvider.notifier).setSlot(_slot);
      await settle();
      expect(c.read(savedBookingProvider), isTrue);
      await c.read(savedBookingProvider.notifier).remove();
      await settle();
      expect(c.read(savedBookingProvider), isFalse);
      expect(c.read(createOrderFlowProvider).selectedSlot, isNull);
      expect(await SavedBookingStore.load(), isNull);
    });

    test('a signed-in customer without a saved booking is left alone', () async {
      final auth = _Auth()..signIn();
      final c = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => auth)],
      );
      addTearDown(c.dispose);
      c.read(savedBookingProvider);
      c.read(createOrderFlowProvider.notifier).setSlot(_slot);
      await settle();
      expect(c.read(savedBookingProvider), isFalse);
      expect(await SavedBookingStore.load(), isNull);
    });
  });

  test('label shows items and time', () {
    final flow = const CreateOrderFlowState(
      selectedServices: [_service],
      garmentCounts: {'sp_p1': 4},
    ).copyWith(selectedSlot: _slot);
    final label = savedBookingLabel(flow);
    expect(label, startsWith('4 items · '));
    expect(label, contains(_slot.shortLabel));
  });

  testWidgets('Log in from the guest catalog keeps the basket', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => _Auth()),
        bookableServicesProvider.overrideWith((ref) async => [_service]),
        nextSlotsProvider.overrideWith((ref) async => [_slot]),
        homeAddressesProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(c.dispose);
    c.read(savedBookingProvider);
    final flow = c.read(createOrderFlowProvider.notifier);
    flow.addService(_service);
    flow.setGarmentCount(serviceId: 'sp', garmentTypeId: 'p1', count: 3);
    final router = GoRouter(
      initialLocation: '/browse',
      routes: [
        GoRoute(
          path: '/browse',
          builder: (_, _) => const ServicesCatalogScreen(guest: true),
        ),
        GoRoute(
          path: '/auth/email',
          builder: (_, _) => const Scaffold(body: Text('LOGIN')),
        ),
      ],
    );
    addTearDown(router.dispose);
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
    expect(find.textContaining('Saved on this phone'), findsOneWidget);
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('LOGIN'), findsOneWidget);
    expect(PendingCheckout.next, '/order/slots');
    expect(c.read(createOrderFlowProvider).totalItemCount, 3);
    final saved = await tester.runAsync(SavedBookingStore.load);
    expect(saved!.next, '/order/slots');
  });
}
