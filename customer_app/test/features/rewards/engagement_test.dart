import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_engagement.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:pezvo_app/features/rewards/data/rewards_repository.dart';
import 'package:pezvo_app/features/rewards/domain/models/rewards_models.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/rewards/presentation/screens/passport_screen.dart';
import 'package:pezvo_app/features/rewards/presentation/screens/wallet_screen.dart';
import 'package:pezvo_app/features/referral/domain/models/referral_model.dart';
import 'package:pezvo_app/features/referral/presentation/providers/referral_provider.dart';

// Sample data shaped like GET /api/wallet, /api/rewards/summary, /passport.
final _wallet = WalletModel.fromJson({
  'balance': 320,
  'transactions': [
    {
      'id': '1',
      'amount': 50,
      'type': 'ScratchWin',
      'description': 'Scratch card win · PRE-20261201-0006',
      'createdAt': '2026-12-02T10:00:00Z',
    },
    {
      'id': '2',
      'amount': -80,
      'type': 'OrderPayment',
      'description': 'Used on PZV-20261201-0011',
      'createdAt': '2026-12-01T10:00:00Z',
    },
  ],
});
final _summary = RewardsSummaryModel.fromJson({
  'walletBalance': 320,
  'savedTotal': 1240,
  'deliveredOrders': 9,
  'passportEarned': 3,
  'passportRequired': 5,
  'unrevealedScratchCards': 1,
});
final _passport = PassportModel.fromJson({
  'required': 5,
  'earnedCount': 3,
  'rewardIssued': false,
  'stamps': [
    {'serviceId': 'a', 'serviceName': 'Dry Clean', 'earned': true},
    {'serviceId': 'b', 'serviceName': 'Steam Press', 'earned': true},
    {'serviceId': 'c', 'serviceName': 'Home Linen', 'earned': true},
    {'serviceId': 'd', 'serviceName': 'Shoe Cleaning', 'earned': false},
    {'serviceId': 'e', 'serviceName': 'Leather Care', 'earned': false},
  ],
});

class _FakeRewards extends RewardsRepository {
  _FakeRewards() : super(dio: Dio());
  int reveals = 0;
  @override
  Future<ApiResponse<ScratchRevealModel>> revealScratchCard(
    String cardId,
  ) async {
    reveals++;
    return ApiResponse.success(
      const ScratchRevealModel(
        rewardType: 'WalletCredit',
        rewardValue: 50,
        message: '₹50 added to your wallet',
      ),
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  group('pure helpers', () {
    test('rupees uses Indian grouping', () {
      expect(rupees(320), '₹320');
      expect(rupees(1240), '₹1,240');
      expect(rupees(125000), '₹1,25,000');
      expect(rupees(-80), '−₹80');
    });

    test('greeting follows the customer moment', () {
      expect(
        homeGreeting(HomeMoment.newCustomer, 'Aarav'),
        'Hi Aarav, when should we come?',
      );
      expect(
        homeGreeting(HomeMoment.inProgress, 'Aarav'),
        'Need another pickup, Aarav?',
      );
      expect(
        homeGreeting(HomeMoment.deliveredToday, 'Aarav'),
        'Your clothes are back, Aarav',
      );
      expect(homeGreeting(HomeMoment.lapsed, 'Aarav'), 'Welcome back, Aarav');
      expect(homeGreeting(null, ''), 'When should we come?');
    });

    test('golden-hour slot fields parse and survive copyWith', () {
      final s = SlotModel.fromJson({
        'id': 's',
        'date': '2026-12-04',
        'startTime': '14:00:00',
        'endTime': '16:00:00',
        'available': 6,
        'isGoldenHour': true,
        'goldenHourRupees': 10,
        // Legacy coin field from old servers is ignored.
        'goldenHourCoins': 20,
      });
      expect(s.isGoldenHour, isTrue);
      expect(s.goldenHourRupees, 10);
      expect(s.copyWith(isExpired: true).isGoldenHour, isTrue);
    });

    test('order request sends useWallet only when on', () {
      const base = CreateOrderRequest(addressId: 'a', items: []);
      expect(base.toJson().containsKey('useWallet'), isFalse);
      const on = CreateOrderRequest(addressId: 'a', items: [], useWallet: true);
      expect(on.toJson()['useWallet'], isTrue);
    });
  });

  Widget wrap(
    Widget child, {
    List<Override> overrides = const [],
    bool dark = false,
  }) => ProviderScope(
    overrides: [
      walletProvider.overrideWith((ref) async => _wallet),
      rewardsSummaryProvider.overrideWith((ref) async => _summary),
      passportProvider.overrideWith((ref) async => _passport),
      referralFriendsProvider.overrideWith(
        (ref) async => const ReferralFriendsModel(onHoldRupees: 200),
      ),
      ...overrides,
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: child,
    ),
  );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  for (final dark in [false, true]) {
    testWidgets('wallet screen shows balance and history (dark=$dark)', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(wrap(const WalletScreen(), dark: dark));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('₹320'), findsOneWidget);
      expect(find.text('+₹50'), findsOneWidget);
      expect(find.text('−₹80'), findsOneWidget);
      expect(find.text('Pezvo Cash'), findsOneWidget);
      expect(find.text('On hold (referrals) ₹200'), findsOneWidget);
      expect(find.textContaining('coin'), findsNothing);
      expect(find.byType(GoldEdge), findsOneWidget);
    });
  }

  testWidgets('passport shows earned stamps and what is left', (t) async {
    phone(t);
    await t.pumpWidget(wrap(const PassportScreen()));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(
      find.text('Try 2 more kinds of care for a free order'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(3));
    expect(find.text('Leather Care'), findsOneWidget);
  });

  testWidgets('reward tiles and wallet pill read the summary', (t) async {
    phone(t);
    await t.pumpWidget(
      wrap(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              children: [WalletPill(), SizedBox(height: 12), EngagementTiles()],
            ),
          ),
        ),
      ),
    );
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('₹320'), findsOneWidget); // pill
    expect(find.text('₹1,240'), findsOneWidget);
    expect(find.text('2 more to a free order'), findsOneWidget);
    expect(find.text('Next jar at ₹1,500'), findsOneWidget); // savings jar
  });

  testWidgets('scratch card reveals through the API', (t) async {
    phone(t);
    final repo = _FakeRewards();
    await t.pumpWidget(
      wrap(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: DeliveredScratchCard(),
          ),
        ),
        overrides: [
          rewardsRepositoryProvider.overrideWithValue(repo),
          scratchCardsProvider.overrideWith(
            (ref) async => [
              ScratchCardModel(
                id: 'card1',
                orderNumber: 'PRE-20261201-0006',
                isRevealed: false,
                createdAt: DateTime(2026, 12, 2),
              ),
            ],
          ),
        ],
      ),
    );
    await settle(t);
    expect(find.text('Scratch to reveal'), findsOneWidget);
    expect(find.text('Scratch card · PRE-20261201-0006'), findsOneWidget);

    // Drag across the foil: the first touch asks the API for the reward.
    await t.drag(find.text('Scratch to reveal'), const Offset(120, 0));
    await settle(t);
    expect(repo.reveals, 1);
    expect(find.text('+₹50'), findsOneWidget);
    expect(find.text('₹50 added to your wallet'), findsOneWidget);
  });
}
