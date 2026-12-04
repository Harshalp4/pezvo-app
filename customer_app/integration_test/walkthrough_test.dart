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

  testWidgets('customer app walkthrough', (tester) async {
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

    // Time chips inside the booking card (the Book again card also says
    // "Tomorrow").
    final chips = find.descendant(
      of: find.byType(QuickBookCard),
      matching: find.textContaining('Tomorrow'),
    );
    if (chips.evaluate().length > 1) {
      await tap(chips.at(1));
      await shot('home-slot-picked');
    }

    // ── Summary ──
    // "Book pickup · …", or "Book a new pickup · …" when Book again shows.
    // "Book pickup · …" (new customer) or "Book again · …" (regular).
    await tap(find.textContaining(RegExp(r'Book (again|pickup) ·')));
    await waitFor(find.text('PICKUP DETAILS'));
    await shot('summary');

    await tap(find.text('What are you sending?'));
    await waitFor(find.text('Done'));
    await shot('sending-sheet');
    for (final name in ['Dry Clean', 'Home Linen']) {
      final chip = find.widgetWithText(FilterChip, name);
      if (chip.evaluate().isNotEmpty) await tap(chip);
    }
    await shot('sending-picked');
    await tap(find.text('Done'));
    await shot('summary-filled');

    final terms = find.byType(Checkbox);
    if (terms.evaluate().isNotEmpty) await tap(terms);

    // ── Book ──
    await tap(find.text('Confirm pickup'));
    await waitFor(find.text('Go Home'), seconds: 30);
    await wait(1500);
    await shot('booking-confirmed');
    await tap(find.text('Go Home'));
    await waitFor(find.byType(PezvoNavigationBar));

    // ── Orders ──
    await tap(nav('Orders'));
    await waitFor(find.text('My Orders'));
    await wait(2000);
    await shot('orders');

    final firstOrder = find.textContaining('PZV-');
    await waitFor(firstOrder);
    await tap(firstOrder);
    await waitFor(find.text('Order Detail'));
    await wait(1500);
    await shot('order-detail');

    final edit = find.text('Edit order');
    if (edit.evaluate().isNotEmpty) {
      await tap(edit);
      await waitFor(find.text('Change pickup time'));
      await shot('edit-order-sheet');
      await tap(find.text('Change address'));
      await waitFor(find.text('Change pickup address'));
      await wait(1000);
      await shot('change-address-sheet');
      await tap(find.text('Keep this address'));
    }
    await tap(find.byTooltip('Home'));
    await waitFor(find.byType(PezvoNavigationBar));

    // ── Services ──
    await tap(nav('Services'));
    await waitFor(find.text('Services & prices'));
    await wait(1500);
    await shot('services');

    await tester.enterText(find.byType(TextField).first, 'saree');
    await wait();
    await shot('services-search');
    await tester.enterText(find.byType(TextField).first, '');
    await wait();

    await tap(find.text('Dry Clean'));
    await waitFor(find.text('Add your items'));
    await shot('service-detail');
    await tap(find.text('Add').first);
    await wait();
    await shot('service-detail-item-added');
    await tester.pageBack();
    await wait();

    // ── Account & dark mode ──
    await tap(nav('Account'));
    await wait(1500);
    await shot('account');
    final dark = find.text('Dark');
    await tester.scrollUntilVisible(
      dark,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await wait();
    await shot('account-appearance');
    await tap(dark);
    await shot('account-dark');
    await tap(nav('Home'));
    await wait(1500);
    await shot('home-dark');

    // Put the theme back to Auto.
    await tap(nav('Account'));
    await tester.scrollUntilVisible(
      find.text('Auto'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.text('Auto'));
  });
}
