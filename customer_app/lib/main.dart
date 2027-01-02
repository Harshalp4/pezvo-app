import 'dart:async';
import 'core/router/pending_checkout.dart';
import 'features/orders/presentation/providers/saved_booking_provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'core/services/analytics.dart';
import 'core/widgets/web_frame.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/network/dio_client.dart';
import 'core/router/app_router.dart';
import 'core/services/error_reporter.dart';
import 'core/services/fcm_service.dart';
import 'core/services/install_attribution.dart';
import 'core/network/token_storage.dart';
import 'core/services/app_update_gate.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/orders/presentation/providers/order_provider.dart';
import 'core/config/api_env.dart';
import 'core/widgets/api_switch.dart';
import 'firebase_options.dart';

/// Root messenger so non-widget layers (e.g. the session-expiry handler)
/// can surface snackbars above whatever screen is currently visible.
final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() {
  // Everything (ensureInitialized + async init + runApp) runs inside the
  // guarded zone so the Flutter binding and the app share the same zone.
  // Splitting them across zones triggers a "Zone mismatch" warning and
  // makes zone-scoped callbacks behave unpredictably.
  runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      if (kIsWeb) InstallAttribution.startWebSession(Uri.base);
      // Debug-only: seed a demo session for store screenshots.
      const devAccess = String.fromEnvironment('DEV_ACCESS_TOKEN');
      const devRefresh = String.fromEnvironment('DEV_REFRESH_TOKEN');
      if (!kReleaseMode && devAccess.isNotEmpty) {
        await TokenStorage().write('access_token', devAccess);
        await TokenStorage().write('refresh_token', devRefresh);
      }

      // Local API in `flutter run`, live API in release builds (ApiEnv).
      await ApiEnv.load();

      // ── Error Reporter ───────────────────────────────────────────────
      await ErrorReporter().init();
      // Product analytics: queued customer actions, sent to our API.
      await Analytics().init();

      // Catch Flutter framework errors
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        ErrorReporter().report(
          error: details.exceptionAsString(),
          stackTrace: details.stack?.toString(),
          screen: details.library,
          severity: 'fatal',
        );
      };

      // ── Firebase ─────────────────────────────────────────────────────
      try {
        await _initFirebase();
      } catch (e) {
        debugPrint('[main] Firebase init skipped: $e');
      }

      // ── System UI ────────────────────────────────────────────────────
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: Colors.white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
      );

      // A guest's booking saved on this device (kept 7 days), so it's back
      // after the app closed or the web page reloaded.
      await PendingCheckout.restore();

      runApp(const ProviderScope(child: PezvoApp()));
      unawaited(InstallAttribution.initialize());
    },
    (error, stackTrace) {
      ErrorReporter().report(
        error: error.toString(),
        stackTrace: stackTrace.toString(),
        severity: 'error',
      );
    },
  );
}

/// Tries to initialise Firebase Core. FCM permissions and listeners are owned
/// by [FcmService] after the widget tree is running.
/// Wrapped in try/catch so the app still boots without a valid google-services
/// file (useful during early dev / CI).
Future<void> _initFirebase() async {
  await _tryFirebaseInit();
}

Future<void> _tryFirebaseInit() async {
  try {
    final firebase = await _FirebaseHelper.init();
    if (!firebase) return;
  } catch (e) {
    debugPrint('[Firebase] init error: $e');
  }
}

// ── Firebase helpers ──────────────────────────────────────────────────────────

class _FirebaseHelper {
  static bool _initialized = false;

  static Future<bool> init() async {
    if (_initialized) return true;
    try {
      const skipFirebase = bool.fromEnvironment(
        'SKIP_FIREBASE',
        defaultValue: false,
      );
      if (skipFirebase || !const bool.fromEnvironment('ENABLE_FIREBASE')) {
        debugPrint('[Firebase] SKIP_FIREBASE is set, skipping init');
        return false;
      }
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _initialized = true;
      debugPrint('[Firebase] initialized successfully');
      return true;
    } catch (e) {
      debugPrint('[Firebase] initializeApp failed: $e');
      return false;
    }
  }
}

// ── Root widget ────────────────────────────────────────────────────────────────

// One-shot guard so the soft "update available" sheet is only triggered once
// per app session (it also persists a per-build dismissal in prefs).
bool _softUpdateChecked = false;

class PezvoApp extends ConsumerStatefulWidget {
  const PezvoApp({super.key});

  @override
  ConsumerState<PezvoApp> createState() => _PezvoAppState();
}

class _PezvoAppState extends ConsumerState<PezvoApp> {
  FcmService? _fcmService;

  @override
  void initState() {
    super.initState();
    // Forced logout: fired by the Dio auth interceptor when a token refresh
    // fails or the backend reports the account as deactivated/deleted.
    // Clears the auth state + cached user and lands the user on the login
    // screen with an explanatory message.
    SessionExpiryHandler.instance.register(_handleSessionExpired);
    // Starts keeping a guest's booking on the device as they book.
    ref.read(savedBookingProvider);
    // Screen views for analytics, from the router's current location.
    final router = ref.read(appRouterProvider);
    router.routerDelegate.addListener(() {
      try {
        Analytics().screen(router.routerDelegate.currentConfiguration.uri.path);
      } catch (_) {}
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!const bool.fromEnvironment('ENABLE_FIREBASE')) return;
      final service = ref.read(fcmServiceProvider);
      _fcmService = service;
      service.onMessageOpened(_handleNotificationOpen);
      unawaited(service.initialize());
    });
  }

  Future<void> _handleSessionExpired() async {
    if (!mounted) return;
    // During cold-start validation the user isn't authenticated yet — the
    // splash screen already routes to login in that case, so only react to
    // sessions that visibly ended mid-use.
    if (!ref.read(authProvider).isAuthenticated) return;
    await ref.read(authProvider.notifier).logout();
    if (!mounted) return;
    ref.read(appRouterProvider).go('/auth/email');
    rootScaffoldMessengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Text('Your session has ended. Please log in again.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _handleNotificationOpen(RemoteMessage message) {
    if (!mounted) return;
    Analytics().track('push_opened', {
      'type': message.data['type'],
      'has_order': message.data['orderId'] != null,
    });
    final router = ref.read(appRouterProvider);
    final orderId = message.data['orderId']?.trim();
    if (orderId != null && orderId.isNotEmpty) {
      // The detail may be cached from earlier in the session: fetch it fresh
      // so "Your clothes are ready" opens on the ready order.
      ref.invalidate(orderDetailProvider(orderId));
      router.push('/order/$orderId/detail');
    } else {
      router.push('/profile/notifications');
    }
  }

  @override
  void dispose() {
    _fcmService?.removeMessageOpenedListener(_handleNotificationOpen);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'Pezvo',
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      // Overlay a non-dismissible "Update required" screen above every route
      // when the installed build is below the admin-set minimum. Driven by
      // remote config, so old clients can be force-gated without a new build.
      builder: (context, child) {
        // Adapt the status bar + navigation bar to the ACTIVE theme so auto
        // (system) mode looks right on both light and dark devices — light
        // devices get dark icons on a white nav bar, dark devices get light
        // icons on a dark nav bar.
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final overlay = SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Theme.of(context).scaffoldBackgroundColor,
          systemNavigationBarIconBrightness:
              isDark ? Brightness.light : Brightness.dark,
        );

        Widget content;
        final mustUpdate = ref.watch(forceUpdateRequiredProvider);
        if (mustUpdate) {
          content = const UpdateRequiredScreen();
        } else {
          // Soft "update available" nudge — a dismissible sheet shown once per
          // recommended build (below the hard minimum is handled above). Uses
          // the router's navigator context so the bottom sheet has a Navigator.
          if (!_softUpdateChecked && ref.watch(softUpdateAvailableProvider)) {
            _softUpdateChecked = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final navCtx = router.routerDelegate.navigatorKey.currentContext;
              if (navCtx != null) maybeShowSoftUpdate(navCtx, ref);
            });
          }
          // Global floating AI assistant bubble — sits above every route and
          // self-hides when the feature is off, the user is signed out, or on
          // pre-login screens. Opens the assistant as an in-place sheet.
          content = child ?? const SizedBox.shrink();
        }
        // Web on a laptop/tablet: show the app as a centred phone-width
        // column instead of stretching buttons edge to edge.
        if (kIsWeb) content = WebFrame(child: content);
        // Debug builds: small Local/Live API switch in the corner.
        if (ApiEnv.canSwitch) content = ApiSwitchOverlay(child: content);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: content,
        );
      },
    );
  }
}
