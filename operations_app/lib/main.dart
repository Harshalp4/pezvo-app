import 'core/config/api_env.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/constants/app_colors.dart';
import 'core/network/dio_client.dart';
import 'core/router/app_router.dart';
import 'core/services/fcm_service.dart';
import 'core/services/local_notifications_service.dart';
import 'core/services/urgent_alarm_service.dart';
import 'core/services/app_update_gate.dart';
import 'core/services/staff_alert_routing.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'core/widgets/pezvo_ui.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/rider/data/photo_upload_queue.dart';
import 'features/rider/presentation/screens/incoming_alert_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Local API in `flutter run`, live API in release builds (ApiEnv).
  await ApiEnv.load();

  // Allow both portrait and landscape so the app is usable on phones as well
  // as tablets (operations staff at facilities often use iPads).
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Notification display layer (channels + heads-up/full-screen alerts). Used
  // by both FCM (closed-app) and SignalR (app-open), so riders get an alert
  // either way. Guarded — safe even before the Firebase config is added.
  await LocalNotificationsService.instance.init();

  runApp(const ProviderScope(child: PezvoOperationsApp()));
}

// FCM registered for the signed-in user in this app run (see build).
bool _fcmRegisteredThisRun = false;

// One-shot guard so the soft "update available" sheet triggers once per session.
bool _opsSoftUpdateChecked = false;

/// Decode a local-notification payload (JSON) into incoming-alert args. Tolerant
/// of a bare orderId string (older payloads) and of malformed JSON.
IncomingAlertArgs? _parseAlertPayload(String? payload) {
  if (payload == null || payload.isEmpty) return null;
  try {
    final decoded = jsonDecode(payload);
    if (decoded is Map) {
      final u = decoded['urgent'];
      return IncomingAlertArgs(
        orderId: decoded['orderId']?.toString(),
        orderNumber: decoded['orderNumber']?.toString(),
        area: decoded['area']?.toString(),
        address: decoded['address']?.toString(),
        itemCount: (decoded['itemCount'] as num?)?.toInt(),
        urgent: u == true || u == 'true',
        careKind: decoded['careKind']?.toString(),
        isTest: LocalNotificationsService.isTestAlert(
          orderId: decoded['orderId']?.toString(),
          test: decoded['test'],
        ),
      );
    }
  } catch (_) {
    // Legacy payload was a bare orderId — treat as a non-urgent job.
    return IncomingAlertArgs(orderId: payload, urgent: false);
  }
  return null;
}

class PezvoOperationsApp extends ConsumerWidget {
  const PezvoOperationsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    // Keep the photo upload queue alive for the lifetime of the app so
    // background retries continue working even when the rider is off the
    // PhotoCaptureScreen.
    ref.watch(photoUploadQueueProvider);
    // Re-check the minimum ops build each time the app comes back to the front.
    ref.watch(opsUpdateResumeProvider);

    // When the Dio refresh flow gives up (refresh token missing/expired), clear
    // the auth session so the router guard redirects to /login.
    DioClient.onSessionExpired = () {
      ref.read(authProvider.notifier).logout();
    };

    // A saved session (app reopened, no login screen) must still wire FCM:
    // foreground alerts, token refresh and tap handling are set up by
    // registerWithApi, which used to run only after a fresh login. Safe to
    // call more than once (FcmService guards its own setup).
    void registerFcmIfSignedIn(bool signedIn) {
      if (signedIn && !_fcmRegisteredThisRun) {
        _fcmRegisteredThisRun = true;
        Future.microtask(
          () => ref.read(fcmServiceProvider).registerWithApi(ref.read(dioProvider)),
        );
      } else if (!signedIn) {
        _fcmRegisteredThisRun = false;
      }
    }

    registerFcmIfSignedIn(ref.read(authProvider).isAuthenticated);
    ref.listen(authProvider, (_, next) => registerFcmIfSignedIn(next.isAuthenticated));

    // Deep-link a notification tap to the relevant job/order. Guarded so it's a
    // no-op when Firebase isn't configured (no config file present yet).
    FcmService.onNotificationTap = (data) {
      final orderId = data['orderId']?.toString();
      final assignmentId = data['assignmentId']?.toString();
      final isUrgent = data['urgent'] == 'true' || data['urgent'] == true;
      final auth = ref.read(authProvider);
      // Test alarm: fake order, so just open the home screen.
      if (LocalNotificationsService.isTestAlert(
        orderId: orderId,
        test: data['test'],
      )) {
        UrgentAlarmService.instance.stop();
        router.go(homeRouteForRole(auth.role));
        return;
      }
      // Missing garment etc.: open the order, not the accept-pickup alert.
      if (StaffAlertRouting.opensOrder(data['type']?.toString())) {
        UrgentAlarmService.instance.stop();
        LocalNotificationsService.instance.cancelJobAlert(orderId);
        router.push(StaffAlertRouting.routeFor(
            orderId: orderId, role: auth.role, home: homeRouteForRole(auth.role)));
        return;
      }
      // Urgent pickup → the incoming-call alert (it re-arms the siren so the
      // rider still has to acknowledge it, even opened from a tap).
      if (isUrgent && (auth.isRider || auth.isOperator)) {
        router.push(
          '/alert',
          extra: IncomingAlertArgs(
            orderId: orderId,
            orderNumber: data['orderNumber'] as String?,
            area: data['area'] as String?,
            address: data['address'] as String?,
            itemCount: int.tryParse(data['itemCount']?.toString() ?? ''),
            careKind: data['careKind']?.toString(),
            urgent: true,
          ),
        );
        return;
      }
      if (assignmentId != null && assignmentId.isNotEmpty && auth.isRider) {
        router.push('/rider/job/$assignmentId');
      } else if (orderId != null &&
          orderId.isNotEmpty &&
          auth.isFacilityStaff) {
        router.push('/facility/order/$orderId');
      }
    };

    // Tapping (or full-screen-launching) a local job alert. The payload is the
    // JSON blob from LocalNotificationsService.encodePayload. Urgent → open the
    // incoming-call alert screen; a normal pickup just lands on the pickup pool.
    LocalNotificationsService.onTap = (payload) {
      final args = _parseAlertPayload(payload);
      final auth = ref.read(authProvider);
      // Test alarm (any role): fake order, so just open the home screen.
      if (args != null && args.isTest) {
        UrgentAlarmService.instance.stop();
        LocalNotificationsService.instance.cancelJobAlert(args.orderId);
        router.go(homeRouteForRole(auth.role));
        return;
      }
      final kind = LocalNotificationsService.payloadKind(payload);
      if (StaffAlertRouting.opensOrder(kind)) {
        UrgentAlarmService.instance.stop();
        LocalNotificationsService.instance.cancelJobAlert(args?.orderId);
        router.push(StaffAlertRouting.routeFor(
            orderId: args?.orderId, role: auth.role, home: homeRouteForRole(auth.role)));
        return;
      }
      if (!(auth.isRider || auth.isOperator)) return;
      if (args != null && args.urgent) {
        router.push('/alert', extra: args);
      } else {
        UrgentAlarmService.instance.stop();
        router.go(auth.isOperator ? '/operator/dashboard' : '/rider/dashboard');
      }
    };

    // Cold-start: if the app was launched by a full-screen / tapped job alert,
    // route to it once the first frame is up (auth + router are ready).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final payload = LocalNotificationsService.instance.takeLaunchPayload();
      if (payload == null) return;
      final args = _parseAlertPayload(payload);
      final auth = ref.read(authProvider);
      if (StaffAlertRouting.opensOrder(LocalNotificationsService.payloadKind(payload))) {
        router.push(StaffAlertRouting.routeFor(
            orderId: args?.orderId, role: auth.role, home: homeRouteForRole(auth.role)));
        return;
      }
      if (args != null &&
          args.urgent &&
          !args.isTest &&
          (auth.isRider || auth.isOperator)) {
        router.push('/alert', extra: args);
      }
    });

    final isDark = themeMode == ThemeMode.dark;
    AppColors.setBrightness(isDark ? Brightness.dark : Brightness.light);

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: isDark
            ? const Color(0xFF021E25)
            : Colors.white,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
      ),
    );

    return MaterialApp.router(
      title: 'Pezvo Operations',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
      // Global responsive frame: caps the whole app (including AppBar and
      // bottom nav) to a phone-shaped column on tablets/desktops. The
      // wireframes are designed for a ~400px phone, so rather than have
      // every individual screen stretch edge-to-edge on iPad (which makes
      // forms, cards and buttons look broken), the entire UI is centered
      // inside a readable max-width column with a soft gutter background.
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // Force-update gate: hard-block installs below ops_min_supported_build.
        if (ref.watch(opsForceUpdateProvider)) return const OpsUpdateRequiredScreen();
        // Soft "update available" nudge — dismissible, once per recommended build.
        if (!_opsSoftUpdateChecked && ref.watch(opsSoftUpdateProvider)) {
          _opsSoftUpdateChecked = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final navCtx = router.routerDelegate.navigatorKey.currentContext;
            if (navCtx != null) maybeShowOpsSoftUpdate(navCtx, ref);
          });
        }
        final width = MediaQuery.of(context).size.width;
        // Below the tablet breakpoint, phones fill the screen as usual.
        if (width < PezvoBreakpoints.tablet) return child;
        final cap = PezvoBreakpoints.bodyMaxWidth(context);
        return ColoredBox(
          color: isDark ? const Color(0xFF01141A) : const Color(0xFFD8E3E1),
          child: Center(
            child: ClipRect(
              child: SizedBox(width: cap, child: child),
            ),
          ),
        );
      },
    );
  }
}
