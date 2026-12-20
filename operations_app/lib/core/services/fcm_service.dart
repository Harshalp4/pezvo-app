import 'dart:developer' as dev;

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_operations/core/constants/api_constants.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/staff_alert_routing.dart';

/// FCM client for the operations app — mirrors the customer app so riders and
/// facility staff get closed-app push notifications.
///
/// Everything is guarded: until a `GoogleService-Info.plist` (iOS) /
/// `google-services.json` (Android) is added for `in.pezvo.pezvoOperations`,
/// Firebase init fails cleanly and push is simply disabled — the app keeps
/// working via SignalR. Once the config file is in place it activates with no
/// further code changes.
/// Top-level background message handler. MUST be a top-level or static
/// function (FCM isolates it). Defensive: wrapped so a missing Firebase config
/// never crashes the isolate. Notification display is handled by the OS; we
/// only need this registered so data messages wake the app in the background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
    dev.log('[FCM] background message: ${message.messageId}', name: 'FCM');
    // Backgrounded / killed app: render our own notification so urgent jobs get
    // the full-screen incoming-call intent (which the OS raises even from a
    // killed state). Requires the backend to send a DATA message (no
    // `notification` block) so the OS doesn't also draw a plain one.
    final data = message.data;
    if (data.isEmpty) return;
    final isUrgent = data['urgent'] == 'true' || data['urgent'] == true;
    // Render for job pushes ("NewJob") + pickup reminders / escalations. Anything
    // clearly unrelated (e.g. a future "chat") is left to the OS.
    // Also staff alerts: garment_missing, pickup_no_accept.
    final type = (data['type'] ?? '').toString().toLowerCase();
    if (!StaffAlertRouting.isOurPushType(type)) return;
    await LocalNotificationsService.instance.showJobAlert(
      isUrgent: isUrgent,
      title: (data['title'] as String?)?.isNotEmpty == true
          ? data['title'] as String
          : (message.notification?.title ??
              LocalNotificationsService.jobAlertTitle(
                  urgent: isUrgent, careKind: data['careKind'] as String?)),
      body: (data['body'] as String?)?.isNotEmpty == true
          ? data['body'] as String
          : (message.notification?.body ??
              (data['area'] != null
                  ? '${data['area']} needs a pickup now — accept before someone else does.'
                  : 'A new pickup is ready.')),
      orderId: data['orderId'] as String?,
      orderNumber: data['orderNumber'] as String?,
      area: data['area'] as String?,
      address: data['address'] as String?,
      itemCount: int.tryParse(data['itemCount']?.toString() ?? ''),
      careKind: data['careKind'] as String?,
      isTest: data['test'] == 'true',
      kind: type,
    );
  } catch (e) {
    dev.log('[FCM] background handler skipped: $e', name: 'FCM');
  }
}

class FcmService {
  bool _firebaseReady = false;
  bool _setupDone = false;
  String? _currentToken;
  Dio? _dio;

  String? get currentToken => _currentToken;

  /// Invoked when the user taps a notification. Wired to the router in main so
  /// a tap can deep-link to the relevant job/order. Receives the message data
  /// map. Kept nullable + guarded so FCM being absent is a no-op.
  static void Function(Map<String, dynamic> data)? onNotificationTap;

  /// Initialize Firebase if it isn't already. Returns true when Firebase is
  /// available. Uses Firebase.apps to avoid the [core/duplicate-app] error.
  Future<bool> _ensureFirebase() async {
    if (_firebaseReady) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseReady = true;
      dev.log('[FCM] Firebase initialized', name: 'FCM');
    } catch (e) {
      dev.log('[FCM] Firebase init skipped (no config?): $e', name: 'FCM');
    }
    return _firebaseReady;
  }

  /// Request permission, fetch the token, wire message handlers, and listen for
  /// refreshes. Safe to call repeatedly; no-op if Firebase isn't configured.
  /// Everything is wrapped in try/catch so a missing config can't crash login.
  Future<String?> _setup() async {
    if (!_firebaseReady) return null;
    if (_setupDone) return _currentToken;
    _setupDone = true;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      dev.log('[FCM] Permission: ${settings.authorizationStatus}', name: 'FCM');

      _currentToken = await FirebaseMessaging.instance.getToken();
      dev.log(
        '[FCM] Token: ${_currentToken?.substring(0, 10) ?? "null"}...',
        name: 'FCM',
      );

      // Rotated tokens must be re-registered with the backend or push silently
      // stops reaching the device.
      FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
        _currentToken = t;
        dev.log('[FCM] Token refreshed', name: 'FCM');
        await _patchToken(t);
      });

      _wireMessageHandlers();
    } catch (e) {
      dev.log('[FCM] setup failed: $e', name: 'FCM');
    }
    return _currentToken;
  }

  /// Foreground / tap / cold-start message handling. Guarded so it's inert when
  /// Firebase isn't initialized.
  void _wireMessageHandlers() {
    try {
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );

      FirebaseMessaging.onMessage.listen((message) {
        dev.log('[FCM] foreground message: ${message.messageId}', name: 'FCM');
        // Android does NOT display FCM messages while the app is foregrounded,
        // so we render our own heads-up / full-screen alert. Urgent jobs use
        // the loud channel.
        final data = message.data;
        final isUrgent = data['urgent'] == 'true';
        LocalNotificationsService.instance.showJobAlert(
          isUrgent: isUrgent,
          title: (data['title'] as String?)?.isNotEmpty == true
              ? data['title'] as String
              : (message.notification?.title ??
                  LocalNotificationsService.jobAlertTitle(
                      urgent: isUrgent, careKind: data['careKind'])),
          body: (data['body'] as String?)?.isNotEmpty == true
              ? data['body'] as String
              : (message.notification?.body ?? 'Tap to view the job.'),
          orderId: data['orderId'],
          orderNumber: data['orderNumber'],
          area: data['area'],
          address: data['address'],
          itemCount: int.tryParse(data['itemCount']?.toString() ?? ''),
          careKind: data['careKind'],
          isTest: data['test'] == 'true',
          kind: data['type']?.toString(),
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _handleTap(message);
      });

      // App launched from terminated by tapping a notification.
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) _handleTap(message);
      });
    } catch (e) {
      dev.log('[FCM] handler wiring skipped: $e', name: 'FCM');
    }
  }

  void _handleTap(RemoteMessage message) {
    try {
      onNotificationTap?.call(message.data);
    } catch (e) {
      dev.log('[FCM] tap handling failed: $e', name: 'FCM');
    }
  }

  Future<void> _patchToken(String token) async {
    final dio = _dio;
    if (dio == null) return;
    try {
      await dio.patch(ApiConstants.fcmToken, data: {'token': token});
      dev.log('[FCM] token registered with API', name: 'FCM');
    } catch (e) {
      dev.log('[FCM] token register failed: $e', name: 'FCM');
    }
  }

  /// Fetch the FCM token and register it with the API. Fire-and-forget — call
  /// after a successful login. The [dio] must carry the user's auth header.
  Future<void> registerWithApi(Dio dio) async {
    _dio = dio;
    if (!await _ensureFirebase()) return;
    final token = await _setup();
    if (token == null) return;
    await _patchToken(token);
  }
}

final fcmServiceProvider = Provider<FcmService>((ref) => FcmService());
