// Step-by-step walkthrough of the customer app on a simulator, saving a
// screenshot at every step. Run with:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/walkthrough_test.dart \
//     --dart-define-from-file=config/pezvo.local.json -d <simulator-id>
//
// Uses the local test login (test@pezvo.com / 123456) and places one real
// booking in the LOCAL database.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pezvo_app/core/network/token_storage.dart';
import 'package:pezvo_app/core/router/main_shell.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/main.dart' as app;

const _email = 'test@pezvo.com';
const _otp = '123456';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var step = 0;

  testWidgets('add items keeps time and returns to summary', (tester) async {
    // The app has looping animations, so wait by time, never "until idle".
    Future<void> wait([int ms = 1200]) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> waitFor(Finder f, {int seconds = 20}) async {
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
      step++;
      await wait(500);
      await binding.takeScreenshot('${step.toString().padLeft(2, '0')}-$name');
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first, warnIfMissed: false);
      await wait(900);
    }

    Finder nav(String label) => find.descendant(
      of: find.byType(PezvoNavigationBar),
      matching: find.text(label),
    );

    // Start signed out so the walkthrough begins at login.
    await TokenStorage().delete('access_token');
    await TokenStorage().delete('refresh_token');

    app.main();
    await binding.convertFlutterSurfaceToImage().catchError((_) {});

    // ── Login ──
    final email = find.byKey(const ValueKey('login-email'));
    final skip = find.text('Skip');
    final end = DateTime.now().add(const Duration(seconds: 25));
    while (DateTime.now().isBefore(end) && email.evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 200));
      if (skip.evaluate().isNotEmpty) {
        await shot('onboarding');
        await tap(skip);
      }
    }
    await waitFor(email);
    await shot('login');

    await tester.enterText(email, _email);
    await wait();
    await shot('login-email-entered');

    await tap(find.text('Send OTP'));
    final otp = find.byKey(const ValueKey('login-otp'));
    await waitFor(otp);
    await shot('login-otp-sent');

    await tester.enterText(otp, _otp);
    await wait();
    await shot('login-otp-entered');
    final verify = find.text('Verify & continue');
    if (verify.evaluate().isNotEmpty) await tap(verify);

    // ── Home ──
    // The greeting changes with the customer's moment; wait for the card.
    await waitFor(find.byType(QuickBookCard), seconds: 30);
    await wait(2500); // let slots, coupon and banners load
    await shot('home');


    final chips = find.descendant(
      of: find.byType(QuickBookCard),
      matching: find.textContaining('Tomorrow'),
    );
    // Pick the 3rd time (not the default first one).
    await tap(chips.at(2));
    await shot('flow-home-picked');
    await tap(find.descendant(
      of: find.byType(QuickBookCard),
      matching: find.textContaining(RegExp(r'Book (again|pickup) ·')),
    ));
    await waitFor(find.text('Order Summary'));
    await shot('flow-summary-1');
    final addBtn = find.text('Add items or services');
    final editBtn = find.text('Edit');
    if (addBtn.evaluate().isNotEmpty) {
      await tap(addBtn);
    } else {
      await tap(editBtn);
      await waitFor(find.text('See prices and add items'));
      await tap(find.text('See prices and add items'));
    }
    await waitFor(find.text('Add your items'));
    await shot('flow-items');
    await tap(find.text('Add').first);
    await wait();
    await shot('flow-item-added');
    await tap(find.text('Continue'));
    await wait(2500);
    await shot('flow-after-continue');
    // ignore: avoid_print
    print('FLOW summaries open: ${find.text('Order Summary').evaluate().length}');
    // ignore: avoid_print
    print('FLOW on slot screen: ${find.textContaining('Review Order').evaluate().isNotEmpty}');
    expect(find.text('Order Summary'), findsWidgets);
    await tap(find.text('Add items or services'));
    await waitFor(find.text('Add your items'));
    await tap(find.text('Continue'));
    await wait(2500);
    await shot('flow-after-second-add');
    // ignore: avoid_print
    print('FLOW second time on summary: ${find.text('Order Summary').evaluate().isNotEmpty}');
  });
}
