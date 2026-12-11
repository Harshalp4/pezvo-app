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
      });
      expect(stats.code, 'TE8U87YG');
      expect(stats.referredCount, 4);
      expect(stats.coinsEarned, 1500);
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

  group('referral status on Refer & Earn', () {
    ReferralHistory entry(String status, {int coins = 0, String? reason}) =>
        ReferralHistory.fromJson({
          'referredUserName': 'Esha Test',
          'status': status,
          'coinsEarned': coins,
          'createdAt': '2026-12-10T16:24:10Z',
          'rejectionReason': reason,
        });

    Future<void> pumpRow(WidgetTester tester, ReferralHistory e) async {
      await tester.pumpWidget(_host(ReferralRow(entry: e), const []));
      await tester.pump();
    }

    testWidgets('delivered first order waits for the review', (tester) async {
      await pumpRow(tester, entry('AwaitingCheck'));
      expect(
        find.text('Order delivered \u2014 reward under review'),
        findsOneWidget,
      );
      expect(find.text('Under review'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a paid referral shows the coins', (tester) async {
      await pumpRow(tester, entry('Completed', coins: 500));
      expect(find.text('Rewarded +500'), findsOneWidget);
      expect(find.text('Joined 10 Dec'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a rejected referral shows the reason', (tester) async {
      await pumpRow(
        tester,
        entry('Rejected', reason: 'Same mobile number as yours'),
      );
      expect(
        find.text('Not rewarded: Same mobile number as yours'),
        findsOneWidget,
      );
      expect(find.text('Not rewarded'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('before the first delivery it is pending', (tester) async {
      await pumpRow(tester, entry('Pending'));
      expect(find.text('Waiting for their first delivery'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      await _unmount(tester);
    });

    test('reason is only kept when there is one', () {
      expect(entry('Rejected', reason: '  ').rejectionReason, isNull);
      expect(entry('Rejected').detail(''), 'Not rewarded');
      expect(entry('AwaitingCheck').isPaid, isFalse);
    });
  });

  group('sharing', () {
    test('share text uses the configured reward and store links', () {
      final text = referralShareText(
        code: 'TE8U87YG',
        bonusCoins: 1000,
        coinValueRupees: 0.1,
      );
      expect(text, contains('TE8U87YG'));
      expect(text, contains('1000 Pezvo coins'));
      expect(text, contains('₹100'));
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
        _host(const ApplyFriendCodeCard(bonusCoins: 500, ownCode: 'MYCODE12'), [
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
      expect(find.textContaining('You both get 500 coins'), findsOneWidget);
    });

    testWidgets('own or short codes are stopped before the server', (
      tester,
    ) async {
      final repo = _FakeReferralRepository(
        ApiResponse(success: true, data: 'ok'),
      );
      await tester.pumpWidget(
        _host(const ApplyFriendCodeCard(bonusCoins: 500, ownCode: 'MYCODE12'), [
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
        _host(const ApplyFriendCodeCard(bonusCoins: 500), [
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
