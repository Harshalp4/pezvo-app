// Guest booking is kept after login, checked on a simulator in two runs:
//
//   PHASE=1  signed out → Explore as guest → add 3 items → "Log in".
//            The login screen shows the saved booking. (Close and reopen
//            the app with simctl to see it kept: `flutter drive` itself
//            reinstalls the app, which wipes its data.)
//   PHASE=2  the same, then log in with the LOCAL test account → lands on
//            the booking (choose a time), not a fresh Home. Never places
//            an order.
//
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/guest_booking_check_test.dart \
//     --dart-define-from-file=config/pezvo.local.json --dart-define=PHASE=1 \
//     -d <simulator-id>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pezvo_app/core/network/token_storage.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

const _phase = int.fromEnvironment('PHASE', defaultValue: 1);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('guest booking survives closing the app and login', (
    tester,
  ) async {
    Future<void> wait([int ms = 1200]) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> waitFor(Finder f, {int seconds = 25}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 200));
        if (f.evaluate().isNotEmpty) {
          await wait(600);
          return;
        }
      }
      throw TestFailure('Timed out waiting for $f');
    }

    Future<void> shot(String name) async {
      await wait(500);
      await binding.takeScreenshot('guest-$_phase-$name');
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first, warnIfMissed: false);
      await wait(900);
    }

    final email = find.byKey(const ValueKey('login-email'));

    // Opened again by hand after PHASE=1 (`flutter drive --keep-app-running`,
    // then `xcrun simctl terminate` + `xcrun simctl launch`): just start the
    // app without clearing anything, to see the booking kept.
    final prefs0 = await SharedPreferences.getInstance();
    if (prefs0.getBool('guest_check_reopen') == true) {
      await prefs0.remove('guest_check_reopen');
      app.main();
      await wait(60000);
      return;
    }

    if (_phase >= 1) {
      await TokenStorage().delete('access_token');
      await TokenStorage().delete('refresh_token');
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('saved_booking_v1');
      await prefs.remove('order_draft_garment_counts');
      await prefs.remove('order_draft_services');
    }

    app.main();
    await binding.convertFlutterSurfaceToImage().catchError((_) {});

    final skip = find.text('Skip');
    final end = DateTime.now().add(const Duration(seconds: 25));
    while (DateTime.now().isBefore(end) && email.evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 200));
      if (skip.evaluate().isNotEmpty) await tap(skip);
    }
    await waitFor(email);

    {
      await tap(find.text('Explore as guest  →'));
      await waitFor(find.text('Services & prices'));
      await tap(find.byType(PremiumCard));
      await waitFor(find.text('Add'));
      await tap(find.text('Add'));
      await tap(find.bySemanticsLabel(RegExp('^Add one')));
      await tap(find.bySemanticsLabel(RegExp('^Add one')));
      await shot('items');
      await tester.pageBack();
      await wait(1200);
      await shot('catalog');
      await tap(find.text('Log in'));
      await waitFor(email);
      expect(find.textContaining('Your booking is saved'), findsOneWidget);
      await shot('login');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('saved_booking_v1'), isNotNull);
      if (_phase == 1) {
        await prefs.setBool('guest_check_reopen', true);
        return;
      }
    }

    // Phase 2: log in with the local test account.
    await tester.enterText(email, 'test@pezvo.com');
    await tap(find.text('Send OTP'));
    final otp = find.byKey(const ValueKey('login-otp'));
    await waitFor(otp);
    await tester.enterText(otp, '123456');
    await wait(800);
    final verify = find.text('Verify & continue');
    if (verify.evaluate().isNotEmpty) await tap(verify);
    final cont = find.text('Continue');
    await wait(3000);
    if (cont.evaluate().isNotEmpty) await tap(cont);
    await wait(5000);
    await shot('after-login');
  });
}
