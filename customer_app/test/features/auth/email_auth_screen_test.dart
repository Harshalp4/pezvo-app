import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/router/app_router.dart';
import 'package:pezvo_app/core/services/fcm_service.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/data/auth_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/auth/presentation/screens/email_auth_screen.dart';
import 'package:pezvo_app/features/auth/presentation/widgets/concierge_hero.dart';

class _UnusedRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthNotifier {
  _Auth() : super(_UnusedRepository(), FcmService());
  String? sendError;
  String? verifyError;
  Completer<String?>? pendingSend;
  bool incomplete = false;
  int sends = 0;
  int verifies = 0;
  String? submittedCode;

  @override
  Future<String?> sendEmailOtp(String email) async {
    sends++;
    return pendingSend != null ? await pendingSend!.future : sendError;
  }

  @override
  Future<void> loginWithEmailOtp(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    verifies++;
    submittedCode = otp;
    state =
        verifyError != null
            ? AuthState(status: AuthStatus.error, errorMessage: verifyError)
            : AuthState(
              status: AuthStatus.authenticated,
              user: UserModel(
                id: 'test',
                phone: incomplete ? '' : '9999999999',
                name: incomplete ? null : 'Test',
                role: 'customer',
                referralCode: '',
              ),
            );
  }
}

void main() {
  final email = find.byKey(const ValueKey('login-email'));
  final otp = find.byKey(const ValueKey('login-otp'));

  Future<GoRouter> mount(
    WidgetTester tester,
    _Auth auth, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
    double keyboard = 0,
    bool reduced = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/auth/email',
      routes: [
        GoRoute(
          path: '/auth/email',
          builder: (_, _) => const EmailAuthScreen(),
        ),
        for (final route in ['/home', '/auth/setup', '/browse'])
          GoRoute(path: route, builder: (_, _) => Scaffold(body: Text(route))),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((_) => auth)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: reduced,
                  viewInsets: EdgeInsets.only(bottom: keyboard),
                ),
                child: child!,
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> send(WidgetTester tester) async {
    await tester.enterText(email, 'you@example.com');
    await tester.pump();
    await tester.ensureVisible(find.text('Send OTP'));
    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();
  }

  testWidgets('email entry replaces namaste even without a software keyboard', (
    tester,
  ) async {
    await mount(tester, _Auth());
    expect(
      tester.widget<ConciergeHero>(find.byType(ConciergeHero)).stage,
      ConciergeStage.welcome,
    );
    await tester.enterText(email, 'you@example.com');
    await tester.pumpAndSettle();
    final hero = tester.widget<ConciergeHero>(find.byType(ConciergeHero));
    expect(hero.stage, ConciergeStage.email);
    expect(hero.paused, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(
      tester.widget<ConciergeHero>(find.byType(ConciergeHero)).stage,
      ConciergeStage.email,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'validates email, guards duplicate sends, and exposes server errors',
    (tester) async {
      final auth = _Auth()..pendingSend = Completer<String?>();
      await mount(tester, auth);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(email, 'wrong');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(auth.sends, 0);
      await tester.enterText(email, 'you@example.com');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(auth.sends, 1);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      auth.pendingSend!.complete('Unable to send. Try again.');
      await tester.pumpAndSettle();
      expect(find.text('Unable to send. Try again.'), findsOneWidget);
      expect(email, findsOneWidget);
      expect(otp, findsNothing);
    },
  );

  testWidgets('pasted OTP verifies once and welcomes only after success', (
    tester,
  ) async {
    final auth = _Auth()..verifyError = 'That code has expired.';
    final router = await mount(tester, auth);
    await send(tester);
    expect(find.text('Check your email.'), findsOneWidget);
    await tester.enterText(otp, '123456');
    await tester.pump();
    await tester.ensureVisible(find.text('Verify & continue'));
    await tester.tap(find.text('Verify & continue'));
    await tester.pumpAndSettle();
    expect(auth.submittedCode, '123456');
    expect(find.text('That code has expired.'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/auth/email');
    auth.verifyError = null;
    await tester.tap(find.text('Verify & continue'));
    await tester.pump();
    expect(find.text("You're in. Welcome to Pezvo."), findsOneWidget);
    expect(
      tester.widget<ConciergeHero>(find.byType(ConciergeHero)).stage,
      ConciergeStage.success,
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/home');
    expect(auth.verifies, 2);
  });

  testWidgets(
    'failed resend retains code step; changing email cancels countdown',
    (tester) async {
      final auth = _Auth();
      await mount(tester, auth);
      await send(tester);
      await tester.enterText(otp, '123');
      await tester.pump(const Duration(seconds: 31));
      auth.sendError = 'Please try later.';
      await tester.ensureVisible(find.text('Resend code'));
      await tester.tap(find.text('Resend code'));
      await tester.pumpAndSettle();
      expect(otp, findsOneWidget);
      expect(tester.widget<TextField>(otp).controller!.text, '123');
      expect(find.text('Please try later.'), findsOneWidget);
      await tester.ensureVisible(find.text('Change email'));
      await tester.tap(find.text('Change email'));
      await tester.pumpAndSettle();
      expect(email, findsOneWidget);
      expect(
        tester.widget<TextFormField>(email).controller!.text,
        'you@example.com',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('incomplete profile continues to setup with reduced motion', (
    tester,
  ) async {
    final auth = _Auth()..incomplete = true;
    final router = await mount(tester, auth, reduced: true);
    await send(tester);
    await tester.enterText(otp, '123456');
    await tester.pump();
    await tester.ensureVisible(find.text('Verify & continue'));
    await tester.tap(find.text('Verify & continue'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/auth/setup');
  });

  testWidgets('switching system appearance keeps login buttons stable', (
    tester,
  ) async {
    final auth = _Auth();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((_) => auth)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          home: const EmailAuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final brightness in [Brightness.dark, Brightness.light]) {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Send OTP'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('guest entry requires no authentication', (tester) async {
    final auth = _Auth();
    await mount(tester, auth);
    await tester.ensureVisible(find.text('Explore as guest  →'));
    await tester.tap(find.text('Explore as guest  →'));
    await tester.pumpAndSettle();
    expect(find.text('/browse'), findsOneWidget);
    expect(auth.sends, 0);
    expect(auth.verifies, 0);
  });

  testWidgets(
    'real router welcomes new users then protects home until profile setup',
    (tester) async {
      final auth = _Auth()..incomplete = true;
      final container = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => auth)],
      );
      addTearDown(container.dispose);
      final router = container.read(appRouterProvider);
      addTearDown(router.dispose);
      router.go('/auth/email');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await send(tester);
      await tester.enterText(otp, '123456');
      await tester.pump();
      await tester.ensureVisible(find.text('Verify & continue'));
      await tester.tap(find.text('Verify & continue'));
      await tester.pump();
      expect(find.text("You're in. Welcome to Pezvo."), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.routeInformationProvider.value.uri.path, '/auth/setup');
      router.go('/home');
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.routeInformationProvider.value.uri.path, '/auth/setup');
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(375, 812), const Size(812, 375)]) {
    for (final dark in [false, true]) {
      testWidgets('layout $size dark=$dark with large text and keyboard', (
        tester,
      ) async {
        await mount(
          tester,
          _Auth(),
          size: size,
          dark: dark,
          scale: 2.5,
          keyboard: 260,
          reduced: true,
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(email, 'you@example.com');
        await tester.pump();
        await tester.ensureVisible(find.text('Send OTP'));
        await tester.tap(find.text('Send OTP'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.enterText(otp, '123456');
        await tester.pump();
        await tester.ensureVisible(find.text('Verify & continue'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
