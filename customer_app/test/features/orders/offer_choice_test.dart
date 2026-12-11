import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/errors/app_exception.dart';
import 'package:pezvo_app/core/services/fcm_service.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/data/auth_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/order_preview_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';

class _UnusedRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Signed in; a verified student or not.
class _Auth extends AuthNotifier {
  _Auth({required bool student}) : super(_UnusedRepository(), FcmService()) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'u1',
        phone: '9999999999',
        name: 'Esha',
        role: 'customer',
        referralCode: 'AB12CD34',
        isStudentVerified: student,
      ),
    );
  }
}

const _address = AddressModel(
  id: 'a1',
  label: 'Home',
  addressLine1: 'Flat 302, Sector 15',
  city: 'Vashi',
  pincode: '400703',
  isDefault: true,
  type: 'home',
);

SlotModel _tomorrowSlot() {
  final t = DateTime.now().add(const Duration(days: 1));
  final date =
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  return SlotModel(
    id: 's1',
    date: date,
    startTime: '08:00:00',
    endTime: '10:00:00',
    available: true,
  );
}

const _try10 = ActivePromo(
  code: 'TRY10',
  title: '₹10 off',
  type: 'FlatDiscount',
  value: 10,
  minOrderAmount: 0,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  group('the order request follows the choice', () {
    CreateOrderFlowNotifier flowWithCoupon(ProviderContainer c) {
      return c.read(createOrderFlowProvider.notifier)
        ..setSlot(_tomorrowSlot())
        ..setAddress(_address)
        ..setCouponCode('try10');
    }

    test('a verified student sends no coupon until they pick it', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final flow = flowWithCoupon(c);
      expect(flow.buildRequest(studentVerified: true).couponCode, isNull);
      flow.chooseCouponOverStudent(true);
      expect(flow.buildRequest(studentVerified: true).couponCode, 'TRY10');
      // Pricing the other option without changing the choice.
      expect(
        flow
            .buildRequest(studentVerified: true, couponOverStudent: false)
            .couponCode,
        isNull,
      );
      // A different code starts on the student discount again.
      flow.setCouponCode('PEZVO20');
      expect(flow.buildRequest(studentVerified: true).couponCode, isNull);
      // The same code again keeps the choice.
      flow
        ..chooseCouponOverStudent(true)
        ..setCouponCode('pezvo20');
      expect(flow.buildRequest(studentVerified: true).couponCode, 'PEZVO20');
    });

    test('everyone else sends the coupon as before', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(flowWithCoupon(c).buildRequest().couponCode, 'TRY10');
    });
  });

  group('order summary: student discount or coupon', () {
    late List<CreateOrderRequest> priced;

    /// Fake POST /api/orders/preview: 20% student discount without a code,
    /// TRY10 takes ₹10, BIGMIN is refused like the API refuses it.
    Future<OrderPreview?> fakePreview(CreateOrderRequest r) async {
      priced.add(r);
      if (r.couponCode == 'BIGMIN') {
        throw const AppException(
          message: 'Minimum order amount for this coupon is ₹999.',
          statusCode: 400,
        );
      }
      final sub = r.items.isEmpty ? 0.0 : 240.0;
      final student = r.couponCode == null ? sub * 0.20 : 0.0;
      final coupon = r.couponCode == 'TRY10' && sub > 0 ? 10.0 : 0.0;
      return OrderPreview(
        itemsSubtotal: sub,
        subTotal: sub,
        studentDiscount: student,
        couponDiscount: coupon,
        totalAmount: sub - student - coupon,
        isAwaitingCount: r.items.isEmpty,
      );
    }

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required String code,
      bool withItems = true,
      bool student = true,
    }) async {
      priced = [];
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Auth(student: student)),
          orderPreviewFetcherProvider.overrideWithValue(fakePreview),
          bookableServicesProvider.overrideWith(
            (ref) async => kFallbackServices,
          ),
          couponsProvider.overrideWith((ref) async => const []),
          carePreferencesProvider.overrideWith((ref) async => const []),
          activePromosProvider.overrideWith((ref) async => const [_try10]),
        ],
      );
      addTearDown(c.dispose);
      final flow =
          c.read(createOrderFlowProvider.notifier)
            ..setSlot(_tomorrowSlot())
            ..setAddress(_address);
      if (withItems) {
        final svc = kFallbackServices.firstWhere((s) => s.isActive);
        flow
          ..addService(svc)
          ..setGarmentCount(
            serviceId: svc.id,
            garmentTypeId: svc.garmentTypes.first.id,
            count: 5,
          );
      }
      flow.setCouponCode(code);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const OrderSummaryScreen(),
          ),
        ),
      );
      await settle(tester);
      return c;
    }

    testWidgets('both savings shown, student applied until they switch', (
      tester,
    ) async {
      final c = await pump(tester, code: 'TRY10');
      expect(tester.takeException(), isNull);

      final card = find.byKey(const Key('offer-choice'));
      expect(card, findsOneWidget);
      Finder inCard(String text) =>
          find.descendant(of: card, matching: find.text(text));
      expect(inCard('Student discount 20%'), findsOneWidget);
      expect(inCard('saves \u{20B9}48'), findsOneWidget);
      expect(inCard('Coupon TRY10'), findsOneWidget);
      expect(inCard('saves \u{20B9}10'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('offer-student')),
          matching: find.text('Applied'),
        ),
        findsOneWidget,
      );
      // Both options were priced by the server; the bill uses the student one.
      expect(priced.map((r) => r.couponCode).toSet(), {null, 'TRY10'});
      expect(find.text('-\u{20B9}48'), findsOneWidget);
      expect(find.text('Coupon (TRY10)'), findsNothing);
      expect(c.read(createOrderFlowProvider).couponOverStudent, isFalse);

      await tester.tap(find.byKey(const Key('offer-switch')));
      await settle(tester);
      expect(c.read(createOrderFlowProvider).couponOverStudent, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('offer-coupon')),
          matching: find.text('Applied'),
        ),
        findsOneWidget,
      );
      expect(find.text('Coupon (TRY10)'), findsOneWidget);
      expect(find.text('Coupon used instead'), findsOneWidget);
      expect(find.byKey(const Key('offer-better')), findsOneWidget);
      expect(
        find.text('Student discount saves \u{20B9}38 more'),
        findsOneWidget,
      );

      // Back to the student discount by tapping it.
      await tester.tap(find.byKey(const Key('offer-student')));
      await settle(tester);
      expect(c.read(createOrderFlowProvider).couponOverStudent, isFalse);
      await unmount(tester);
    });

    testWidgets('a coupon the server refuses says why and cannot be picked', (
      tester,
    ) async {
      final c = await pump(tester, code: 'BIGMIN');
      expect(
        find.text(
          'Can’t be used: Minimum order amount for this coupon is ₹999.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('offer-switch')), findsNothing);
      await tester.tap(find.byKey(const Key('offer-coupon')));
      await settle(tester);
      expect(c.read(createOrderFlowProvider).couponOverStudent, isFalse);
      await unmount(tester);
    });

    testWidgets(
      'rider-count order: both described, coupon sent only if chosen',
      (tester) async {
        final c = await pump(tester, code: 'TRY10', withItems: false);
        expect(find.byKey(const Key('offer-choice')), findsOneWidget);
        expect(find.text('20% off your bill after the count'), findsOneWidget);
        expect(find.text('\u{20B9}10 off, after the count'), findsOneWidget);
        final flow = c.read(createOrderFlowProvider.notifier);
        expect(flow.buildRequest(studentVerified: true).couponCode, isNull);
        await tester.tap(find.byKey(const Key('offer-switch')));
        await settle(tester);
        expect(flow.buildRequest(studentVerified: true).couponCode, 'TRY10');
        await unmount(tester);
      },
    );

    testWidgets('not a student: the coupon is simply applied', (tester) async {
      await pump(tester, code: 'TRY10', student: false);
      expect(find.byKey(const Key('offer-choice')), findsNothing);
      expect(find.text('TRY10 applied'), findsOneWidget);
      expect(priced.last.couponCode, 'TRY10');
      await unmount(tester);
    });
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 1));
}
