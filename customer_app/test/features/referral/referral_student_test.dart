import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/core/services/install_attribution.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/order_summary_screen.dart';
import 'package:pezvo_app/features/profile/data/profile_repository.dart';
import 'package:pezvo_app/features/profile/presentation/screens/student_verify_screen.dart';
import 'package:pezvo_app/features/referral/data/referral_repository.dart';
import 'package:pezvo_app/features/referral/domain/models/referral_model.dart';
import 'package:pezvo_app/features/referral/presentation/screens/refer_screen.dart';

/// Answers applyCode like the API would, and remembers what was sent.
class _FakeReferralRepository extends ReferralRepository {
  _FakeReferralRepository(this.reply) : super(Dio());
  final ApiResponse<String> reply;
  final sent = <String>[];

  @override
  Future<ApiResponse<String>> applyCode(String code) async {
    sent.add(code);
    return reply;
  }
}

Widget _host(Widget child, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

// Unmount and let Riverpod's autoDispose timers run before the test ends.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  group('referral data from the API', () {
    test('my-code response fills the code and counts', () {
      final stats = ReferralStats.fromJson({
        'referralCode': 'TE8U87YG',
        'totalReferrals': 4,
        'completedReferrals': 3,
        'totalCoinsEarned': 1500,
        'totalEarnedRupees': 100.0,
        'onHoldRupees': 200,
        'rewardRupees': 100,
        'minOrderRupees': 299,
        'creditOn': 'delivered',
      });
      expect(stats.code, 'TE8U87YG');
      expect(stats.referredCount, 4);
      expect(stats.totalEarnedRupees, 100);
      expect(stats.onHoldRupees, 200);
      expect(stats.minOrderRupees, 299);
    });

    test('my-code from an older server: no rupee fields, no crash', () {
      final stats = ReferralStats.fromJson({'referralCode': 'AB12CD34'});
      expect(stats.totalEarnedRupees, 0);
      expect(stats.rewardRupees, isNull);
      expect(stats.creditOn, isNull);
    });

    test('friends response parses every status', () {
      final m = ReferralFriendsModel.fromJson({
        'referralCode': 'AB12CD34',
        'rewardRupees': 100,
        'friendRewardRupees': 0,
        'minOrderRupees': 299,
        'creditOn': 'delivered',
        'totalEarnedRupees': 100,
        'onHoldRupees': 200,
        'friends': [
          {
            'friendName': 'Riya Shah',
            'status': 'joined_no_order',
            'rewardRupees': 100,
          },
          {
            'friendName': null,
            'status': 'ordered_below_min',
            'orderAmount': 240,
          },
          {
            'friendName': 'Om',
            'status': 'credited',
            'creditedAt': '2026-12-10T10:00:00Z',
          },
          {'friendName': 'X', 'status': 'something_new', 'statusText': 'Hi'},
        ],
      });
      expect(m.onHoldRupees, 200);
      expect(m.friends.length, 4);
      expect(m.friends[0].firstName, 'Riya');
      expect(m.friends[1].name, 'A friend');
      expect(m.friends[1].orderAmount, 240);
      expect(m.friends[2].isCredited, isTrue);
    });

    test('history: Completed is paid, a missing name reads "A friend"', () {
      final done = ReferralHistory.fromJson({
        'referredUserName': 'Esha Test',
        'status': 'Completed',
        'coinsEarned': 500,
        'createdAt': '2026-12-10T16:24:10Z',
      });
      final waiting = ReferralHistory.fromJson({
        'referredUserName': null,
        'status': 'Pending',
        'coinsEarned': 0,
      });
      expect(done.isPaid, isTrue);
      expect(waiting.isPaid, isFalse);
      expect(waiting.referredUserName, 'A friend');
    });

    test('codes are cleaned before sending; validator reasons are shown', () {
      expect(normalizeReferralCode(' te8u 87yg '), 'TE8U87YG');
      expect(
        referralErrorMessage({
          'message': 'Validation failed',
          'errors': ['Referral code must be 8 characters'],
        }),
        'Referral code must be 8 characters',
      );
      expect(
        referralErrorMessage({'message': 'Invalid referral code'}),
        'Invalid referral code',
      );
    });
  });

  group('friend status lines on My friends', () {
    ReferralFriend friend(
      String status, {
      int? amount,
      String? reason,
      String? credited,
    }) => ReferralFriend.fromJson({
      'friendName': 'Riya Shah',
      'status': status,
      'rewardRupees': 100,
      'orderAmount': amount,
      'rejectionReason': reason,
      'creditedAt': credited,
    });

    String line(ReferralFriend f, {String creditOn = 'delivered'}) =>
        friendStatusLine(
          f,
          minOrderRupees: 299,
          creditOn: creditOn,
          formatDate: (d) => '${d.day} Dec',
        );

    test('joined, no order yet: says when the reward comes', () {
      expect(
        line(friend('joined_no_order'), creditOn: 'placed'),
        "No order placed yet. You'll get ₹100 when Riya places an order of "
        '₹299 or more.',
      );
      expect(
        line(friend('joined_no_order')),
        contains("once Riya's order of ₹299 or more is delivered"),
      );
    });

    test('below minimum, in progress, checking, credited, rejected', () {
      expect(
        line(friend('ordered_below_min', amount: 240)),
        'Ordered ₹240, below ₹299. Their next order of ₹299+ unlocks your ₹100.',
      );
      expect(
        line(friend('order_in_progress', amount: 480)),
        "Ordered ₹480. ₹100 comes to you when it's delivered.",
      );
      expect(line(friend('waiting_check')), "We're checking this referral.");
      expect(
        line(friend('credited', credited: '2026-12-10T10:00:00Z')),
        '+₹100 credited on 10 Dec',
      );
      expect(
        line(friend('rejected', reason: 'Same mobile number as yours')),
        'Same mobile number as yours',
      );
    });

    test('old history without rewardStatus maps to the new statuses', () {
      ReferralHistory h(String status) => ReferralHistory.fromJson({
        'referredUserName': 'Esha',
        'status': status,
        'createdAt': '2026-12-10T16:24:10Z',
      });
      expect(h('Completed').toFriend().status, FriendStatus.credited);
      expect(h('AwaitingCheck').toFriend().status, FriendStatus.waitingCheck);
      expect(h('Pending').toFriend().status, FriendStatus.joinedNoOrder);
      expect(h('Expired').toFriend().rejectionReason, 'Expired');
    });

    testWidgets('a friend with no order can be reminded on WhatsApp', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          FriendCard(
            friend: friend('joined_no_order'),
            rules: const ReferralRules(
              rewardRupees: 100,
              friendRewardRupees: 0,
              minOrderRupees: 299,
              creditOn: 'placed',
              welcomeRupees: 300,
            ),
          ),
          const [],
        ),
      );
      await tester.pump();
      expect(find.text('Remind Riya on WhatsApp'), findsOneWidget);
      expect(find.text('On hold ₹100'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('refer texts', () {
    const rules = ReferralRules(
      rewardRupees: 100,
      friendRewardRupees: 0,
      minOrderRupees: 299,
      creditOn: 'delivered',
      welcomeRupees: 300,
    );

    test('headline and subline use the configured amounts', () {
      expect(rules.headline, 'Get ₹100 for every friend who orders');
      expect(
        rules.subline,
        'Your friend gets ₹300 welcome money. You get ₹100 once their order '
        'of ₹299+ is delivered.',
      );
    });

    test('welcome after signing up with a code', () {
      expect(
        referralWelcomeText(welcomeRupees: 300, referrerFirstName: 'Riya'),
        'Welcome! ₹300 is in your Pezvo Cash. Riya invited you.',
      );
      expect(
        referralWelcomeText(welcomeRupees: 300),
        'Welcome! ₹300 is in your Pezvo Cash.',
      );
    });
  });

  group('sharing', () {
    test('share text uses the configured reward and store links', () {
      const rules = ReferralRules(
        rewardRupees: 100,
        friendRewardRupees: 0,
        minOrderRupees: 299,
        creditOn: 'delivered',
        welcomeRupees: 300,
      );
      final text = referralShareText(code: 'TE8U87YG', rules: rules);
      expect(text, contains('TE8U87YG'));
      expect(text, contains('₹300 welcome money'));
      expect(text, isNot(contains('coin')));
      // Admin text (refer_share_text) wins when it has {code}.
      expect(
        referralShareText(
          code: 'TE8U87YG',
          rules: rules,
          template: 'Use {code} on Pezvo',
        ),
        startsWith('Use TE8U87YG on Pezvo'),
      );
      expect(text, contains('play.google.com'));
      expect(text, contains('apps.apple.com'));
    });

    test('the Android link brings the code back at signup', () {
      final link = Uri.parse(referralInstallLink('TE8U87YG'));
      final referrer = link.queryParameters['referrer']!;
      expect(referralCodeFromCampaign(sanitizeCampaign(referrer)), 'TE8U87YG');
      // Ordinary campaigns are not referral codes.
      expect(
        referralCodeFromCampaign('utm_source=instagram&utm_content=TE8U87YG'),
        isNull,
      );
      expect(referralCodeFromCampaign(''), isNull);
    });
  });

  group("friend's code card", () {
    testWidgets('sends the typed code and confirms', (tester) async {
      final repo = _FakeReferralRepository(
        ApiResponse(success: true, data: 'ok'),
      );
      await tester.pumpWidget(
        _host(const ApplyFriendCodeCard(ownCode: 'MYCODE12'), [
          referralRepositoryProvider.overrideWithValue(repo),
        ]),
      );
      await tester.tap(find.text('Have a friend’s code?'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('friend-code-field')),
        'te8u87yg',
      );
      await tester.tap(find.byKey(const Key('friend-code-apply')));
      await tester.pumpAndSettle();
      expect(repo.sent, ['TE8U87YG']);
      expect(find.textContaining('is in your Pezvo Cash'), findsOneWidget);
    });

    testWidgets('own or short codes are stopped before the server', (
      tester,
    ) async {
      final repo = _FakeReferralRepository(
        ApiResponse(success: true, data: 'ok'),
      );
      await tester.pumpWidget(
        _host(const ApplyFriendCodeCard(ownCode: 'MYCODE12'), [
          referralRepositoryProvider.overrideWithValue(repo),
        ]),
      );
      await tester.tap(find.text('Have a friend’s code?'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('friend-code-field')),
        'mycode12',
      );
      await tester.tap(find.byKey(const Key('friend-code-apply')));
      await tester.pump();
      expect(find.textContaining('your own code'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('friend-code-field')), 'AB1');
      await tester.tap(find.byKey(const Key('friend-code-apply')));
      await tester.pump();
      expect(find.textContaining('8 letters and numbers'), findsOneWidget);
      expect(repo.sent, isEmpty);
    });

    testWidgets("shows the server's reason", (tester) async {
      final repo = _FakeReferralRepository(
        ApiResponse(
          success: false,
          message: 'Referral codes can only be used before your first order',
        ),
      );
      await tester.pumpWidget(
        _host(const ApplyFriendCodeCard(), [
          referralRepositoryProvider.overrideWithValue(repo),
        ]),
      );
      await tester.tap(find.text('Have a friend’s code?'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('friend-code-field')),
        'TE8U87YG',
      );
      await tester.tap(find.byKey(const Key('friend-code-apply')));
      await tester.pumpAndSettle();
      expect(
        find.text('Referral codes can only be used before your first order'),
        findsOneWidget,
      );
    });
  });

  group('student discount', () {
    test('bill line wording', () {
      expect(
        studentDiscountLabel(
          discount: 47.4,
          hasCoupon: false,
          awaitingCount: false,
        ),
        '-\u{20B9}47',
      );
      expect(
        studentDiscountLabel(
          discount: 0,
          hasCoupon: true,
          awaitingCount: false,
        ),
        'Coupon used instead',
      );
      expect(
        studentDiscountLabel(
          discount: 0,
          hasCoupon: false,
          awaitingCount: true,
        ),
        'Applied after the count',
      );
    });

    Future<void> pumpVerify(
      WidgetTester tester,
      StudentVerificationStatus status,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentVerificationStatusProvider.overrideWith(
              (ref) async => status,
            ),
            currentUserProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const StudentVerifyScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a rejected request shows the reason and the upload again', (
      tester,
    ) async {
      await pumpVerify(
        tester,
        const StudentVerificationStatus(
          isVerified: false,
          status: 'Rejected',
          reviewNote: 'Photo blurry',
        ),
      );
      expect(find.byKey(const Key('student-rejected')), findsOneWidget);
      expect(find.textContaining('Photo blurry'), findsOneWidget);
      expect(find.text('Submit for Verification'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a pending request shows under review, not the form', (
      tester,
    ) async {
      await pumpVerify(
        tester,
        const StudentVerificationStatus(isVerified: false, status: 'Pending'),
      );
      expect(find.text('Under review'), findsOneWidget);
      expect(find.text('Submit for Verification'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('a verified student sees verified, not the form', (
      tester,
    ) async {
      await pumpVerify(
        tester,
        const StudentVerificationStatus(isVerified: true, status: 'Approved'),
      );
      expect(find.byKey(const Key('student-verified')), findsOneWidget);
      expect(find.text('Submit for Verification'), findsNothing);
      await _unmount(tester);
    });
  });
}
