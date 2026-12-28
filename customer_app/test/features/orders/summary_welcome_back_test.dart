import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/core/services/fcm_service.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/data/auth_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';

class _UnusedRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthNotifier {
  _Auth() : super(_UnusedRepository(), FcmService()) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'u1',
        phone: '9999999999',
        name: 'Neha Shah',
        role: 'customer',
        referralCode: '',
      ),
    );
  }
}

const _address = AddressModel(
  id: 'a1',
  label: 'Home',
  addressLine1: 'Casa Bella, Palava',
  city: 'Dombivli East',
  pincode: '421204',
);

final _slot = SlotModel(
  id: 's1',
  date: DateTime.now()
      .add(const Duration(days: 1))
      .toIso8601String()
      .substring(0, 10),
  startTime: '10:00:00',
  endTime: '12:00:00',
  available: true,
);

void main() {
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PendingCheckout.clear();
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required List<SlotModel> daySlots,
    double welcome = 0,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        orderPreviewFetcherProvider.overrideWithValue((_) async => null),
        bookableServicesProvider.overrideWith((ref) async => kFallbackServices),
        couponsProvider.overrideWith((ref) async => const []),
        carePreferencesProvider.overrideWith((ref) async => const []),
        activePromosProvider.overrideWith((ref) async => const []),
        slotsProvider.overrideWith((ref, date) async => daySlots),
        walletProvider.overrideWith(
          (ref) async => WalletModel(
            balance: welcome,
            transactions: const [],
            welcomeRemaining: welcome,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    final svc = kFallbackServices.firstWhere((s) => s.isActive);
    c.read(createOrderFlowProvider.notifier)
      ..setSlot(_slot)
      ..setAddress(_address)
      ..addService(svc)
      ..setGarmentCount(
        serviceId: svc.id,
        garmentTypeId: svc.garmentTypes.first.id,
        count: 4,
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
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    });
    return c;
  }

  testWidgets('back from login: welcome and the welcome cash in the wallet', (
    tester,
  ) async {
    PendingCheckout.justLoggedIn = true;
    PendingCheckout.newCustomer = true;
    final c = await pump(tester, daySlots: [_slot], welcome: 300);
    expect(tester.takeException(), isNull);
    expect(
      find.text('Welcome, Neha! Your booking is just as you left it.'),
      findsOneWidget,
    );
    expect(find.text('₹300 Pezvo Cash added'), findsOneWidget);
    expect(c.read(createOrderFlowProvider).selectedSlot?.id, 's1');
    expect(PendingCheckout.justLoggedIn, isFalse);
  });

  testWidgets('no welcome cash in the wallet: not mentioned', (tester) async {
    PendingCheckout.justLoggedIn = true;
    PendingCheckout.newCustomer = true;
    await pump(tester, daySlots: [_slot]);
    expect(find.textContaining('Your booking is just as you left it'), findsOneWidget);
    expect(find.textContaining('Pezvo Cash added'), findsNothing);
  });

  testWidgets('the time is full now: say so, keep the rest, choose time', (
    tester,
  ) async {
    PendingCheckout.justLoggedIn = true;
    final full = SlotModel(
      id: 's1',
      date: _slot.date,
      startTime: '10:00:00',
      endTime: '12:00:00',
      available: false,
      remainingCount: 0,
    );
    final c = await pump(tester, daySlots: [full]);
    expect(
      find.textContaining(
        'is no longer available. Pick another time, everything else is kept.',
      ),
      findsOneWidget,
    );
    expect(find.text('Choose time'), findsOneWidget);
    final flow = c.read(createOrderFlowProvider);
    expect(flow.selectedSlot, isNull);
    expect(flow.totalItemCount, 4);
    expect(flow.selectedAddress?.id, 'a1');
  });

  testWidgets('a normal visit shows no welcome', (tester) async {
    await pump(tester, daySlots: [_slot]);
    expect(find.textContaining('just as you left it'), findsNothing);
  });
}
