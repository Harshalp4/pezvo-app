import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/theme/app_theme.dart';
import 'package:pezvo_operations/core/widgets/brand_logo.dart';
import 'package:pezvo_operations/features/auth/presentation/screens/change_password_screen.dart';
import 'package:pezvo_operations/features/auth/presentation/screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The logo would otherwise ask the API for settings; tests stay offline.
Widget _wrap(Widget child) => ProviderScope(
      overrides: [brandLogoUrlProvider.overrideWithValue(null)],
      child: MaterialApp(theme: AppTheme.light, home: child),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('login opens on phone + password, can switch to email code', (tester) async {
    await tester.pumpWidget(_wrap(const LoginScreen()));
    await tester.pump();

    expect(find.text('Mobile number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Email address'), findsNothing);

    await tester.tap(find.text('Use email code instead'));
    await tester.pump();
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Send OTP'), findsOneWidget);
    expect(find.text('Mobile number'), findsNothing);

    await tester.tap(find.text('Use phone & password instead'));
    await tester.pump();
    expect(find.text('Mobile number'), findsOneWidget);
  });

  testWidgets('login checks the phone number before calling the server', (tester) async {
    await tester.pumpWidget(_wrap(const LoginScreen()));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '12345');
    await tester.tap(find.text('Login'));
    await tester.pump();
    expect(find.text('Enter your 10-digit mobile number'), findsOneWidget);
  });

  testWidgets('change password validates length and match', (tester) async {
    await tester.pumpWidget(_wrap(const ChangePasswordScreen()));
    await tester.pump();
    expect(find.text('Change password'), findsOneWidget);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3)); // current, new, confirm
    await tester.enterText(fields.at(0), 'temp-pass-1');
    await tester.enterText(fields.at(1), 'short');
    await tester.enterText(fields.at(2), 'short');
    await tester.tap(find.text('Save password'));
    await tester.pump();
    expect(find.text('New password must be at least 8 characters.'), findsOneWidget);

    await tester.enterText(fields.at(1), 'new-pass-123');
    await tester.enterText(fields.at(2), 'new-pass-124');
    await tester.tap(find.text('Save password'));
    await tester.pump();
    expect(find.text("The two new passwords don't match."), findsOneWidget);
  });
}
