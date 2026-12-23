import 'dart:typed_data';
import 'dart:convert';
import 'dart:developer' as dev;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/services/alarm_quiet_hours.dart';
import 'package:pezvo_operations/core/services/job_alert_text.dart';

/// Displays heads-up / full-screen notifications for new & urgent jobs.
///
/// Why this exists: Android does NOT show FCM messages while the app is in the
/// foreground, and SignalR (app-open) events have no OS notification at all. So
/// both paths route through here to give riders an attention-grabbing alert —
/// exactly like Uber/Swiggy driver apps:
///   • `new_jobs`    — high importance, default sound (a normal pickup)
///   • `urgent_jobs` — MAX importance + full-screen intent + custom loud sound
///                     (lights up the screen like an incoming call)
///   • `quiet_jobs`  — LOW importance, no sound / vibration / full screen;
///                     used during quiet hours (see alarm_quiet_hours.dart)
///
/// Everything is guarded so a platform quirk never crashes the app.
class LocalNotificationsService {
  LocalNotificationsService._();
  static final LocalNotificationsService instance = LocalNotificationsService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const newJobsChannelId = 'new_jobs';
  static const urgentJobsChannelId = 'urgent_jobs';
  // New id on purpose: Android channel settings can't change once created.
  static const quietJobsChannelId = 'quiet_jobs';

  /// Called when a rider taps an alert (or one is auto-launched via full-screen
  /// intent) — wired to the router in main so it can deep-link to the alert /
  /// job. Receives the raw JSON payload string (see [_encodePayload]).
  static void Function(String? payload)? onTap;

  /// If the app was cold-started by tapping / full-screen-launching a job alert,
  /// this holds that notification's payload so the router can route to it once
  /// the app is up. Consumed (and cleared) by [takeLaunchPayload].
  String? _launchPayload;

  /// Returns and clears any payload the app was cold-launched with. Call once
  /// after the router is ready.
  String? takeLaunchPayload() {
    final p = _launchPayload;
    _launchPayload = null;
    return p;
  }

  Future<void> init() async {
    if (_ready) return;
    try {
      const androidInit =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        const InitializationSettings(android: androidInit, iOS: iosInit),
        onDidReceiveNotificationResponse: (resp) {
          try {
            onTap?.call(resp.payload);
          } catch (e) {
            dev.log('[LocalNotif] tap handler failed: $e', name: 'LocalNotif');
          }
        },
      );

      // Ask for notification permission FIRST and on its own: a channel
      // problem must never stop riders from being asked to allow alerts.
      try {
        await _requestAndroidPermissions();
      } catch (e) {
        dev.log('[LocalNotif] permission request failed: $e', name: 'LocalNotif');
      }
      try {
        await _createChannels();
      } catch (e) {
        dev.log('[LocalNotif] channel setup failed: $e', name: 'LocalNotif');
      }

      // Cold-start: if the app was launched by tapping / full-screen-launching a
      // job alert, stash its payload so the router can jump straight to /alert.
      try {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) {
          _launchPayload = launch?.notificationResponse?.payload;
        }
      } catch (_) {}

      _ready = true;
      dev.log('[LocalNotif] initialized', name: 'LocalNotif');
    } catch (e) {
      dev.log('[LocalNotif] init failed: $e', name: 'LocalNotif');
    }
  }

  /// Encode the alert's routing data into the notification payload. Kept as a
  /// small JSON blob so a tap / cold-start can rebuild the full-screen alert.
  static String encodePayload({
    required bool urgent,
    String? orderId,
    String? orderNumber,
    String? area,
    String? address,
    int? itemCount,
    String? careKind,
    bool isTest = false,
    String? kind,
    String? customerFirstName,
    String? slotLabel,
    String? serviceSummary,
    String? amount,
    bool quiet = false,
    bool isTestOrder = false,
  }) =>
      jsonEncode({
        'urgent': urgent,
        if (orderId != null) 'orderId': orderId,
        if (orderNumber != null) 'orderNumber': orderNumber,
        if (area != null) 'area': area,
        if (address != null && address.isNotEmpty) 'address': address,
        if (itemCount != null && itemCount > 0) 'itemCount': itemCount,
        if (careKind != null && careKind.isNotEmpty) 'careKind': careKind,
        if (isTest) 'test': true,
        if (kind != null && kind.isNotEmpty) 'kind': kind,
        if (customerFirstName != null && customerFirstName.isNotEmpty) 'customerFirstName': customerFirstName,
        if (slotLabel != null && slotLabel.isNotEmpty) 'slotLabel': slotLabel,
        if (serviceSummary != null && serviceSummary.isNotEmpty) 'serviceSummary': serviceSummary,
        if (amount != null && amount.isNotEmpty) 'amount': amount,
        // Shown during quiet hours: opening it must not start the siren.
        if (quiet) 'quiet': true,
        // Test order (TEST chip on the full-screen alert).
        if (isTestOrder) 'isTest': true,
      });

  /// The push type stored in a payload (e.g. garment_missing), or null.
  static String? payloadKind(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final d = jsonDecode(payload);
      if (d is Map && d['kind'] != null) return d['kind'].toString();
    } catch (_) {}
    return null;
  }

  /// Alert title, same wording as the server's new-job push:
  /// "★ PREMIUM pickup · PZV-…", "⚡ EXPRESS pickup · …", "New pickup · …".
  static String jobAlertTitle({required bool urgent, String? careKind, String? orderNumber}) =>
      JobAlertText.title(urgent: urgent, careKind: careKind, orderNumber: orderNumber);

  /// True for the alarm self-test (fake order): taps go home, not to a job.
  static bool isTestAlert({String? orderId, Object? test}) =>
      test == true ||
      test == 'true' ||
      orderId == 'TEST' ||
      (orderId != null && RegExp(r'^[0-]+$').hasMatch(orderId));

  Future<void> _createChannels() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    // Normal new-pickup channel — audible, high importance, default sound.
    await android.createNotificationChannel(const AndroidNotificationChannel(
      newJobsChannelId,
      'New pickups',
      description: 'Alerts when a new pickup becomes available.',
      importance: Importance.high,
      playSound: true,
    ));

    // Urgent channel — MAX importance so it heads-up over everything, its own
    // (loud) sound, and full-screen-capable. `res/raw/urgent_alert.wav` is
    // only referenced by name, so `res/raw/keep.xml` stops release builds
    // from stripping it (without it the alarm silently never shows).
    await android.createNotificationChannel(const AndroidNotificationChannel(
      urgentJobsChannelId,
      'Urgent pickups',
      description: 'Loud, full-screen alerts for urgent (ASAP) pickups.',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('urgent_alert'),
      enableVibration: true,
      enableLights: true,
    ));

    // Quiet hours — still listed in the shade with full details, but silent:
    // no sound, no vibration, no heads-up, no full-screen takeover.
    await android.createNotificationChannel(const AndroidNotificationChannel(
      quietJobsChannelId,
      'Quiet hours alerts',
      description: 'New jobs and alerts during quiet hours. No sound.',
      importance: Importance.low,
      playSound: false,
      enableVibration: false,
      enableLights: false,
    ));
  }

  Future<void> _requestAndroidPermissions() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    // Android 13+ needs runtime POST_NOTIFICATIONS.
    await android.requestNotificationsPermission();
  }

  /// Show a job alert. Rings like an incoming call (loud channel + full
  /// screen), unless it is quiet hours on this device (see
  /// [AlarmQuietStore.decideNow]): then it is posted silently on the quiet
  /// channel with the same text. [urgentForQuiet] = counts as urgent for
  /// quiet hours (defaults to urgent or Express). Test alarms always ring.
  /// Returns true when it rang.
  Future<bool> showJobAlert({
    required bool isUrgent,
    required String title,
    required String body,
    String? orderId,
    String? orderNumber,
    String? area,
    String? address,
    int? itemCount,
    String? careKind,
    bool isTest = false,
    String? kind,
    String? customerFirstName,
    String? slotLabel,
    String? serviceSummary,
    String? amount,
    bool? urgentForQuiet,
    bool forceQuiet = false,
    bool isTestOrder = false,
  }) async {
    if (!_ready) await init();
    final decision = await AlarmQuietStore.decideNow(
      urgent: urgentForQuiet ?? (isUrgent || careKind?.toLowerCase() == 'express'),
      isTest: isTest,
    );
    // forceQuiet: the order's alarm is Silent (set by the shop, or a test
    // order on silent). Shown with full text, never rings.
    final ring = decision.ring && !(forceQuiet && !isTest);
    try {
      // All lines visible when expanded; the first one shows when collapsed.
      final bigText = BigTextStyleInformation(body, contentTitle: title);
      // Every job alert rings like an incoming call, not only urgent ones:
      // riders don't watch the app, so a single "ding" is easy to miss. The
      // loud channel + full-screen intent light up the lock screen, and
      // FLAG_INSISTENT (4) repeats the sound until someone taps or clears it.
      // timeoutAfter stops it after 2 minutes in case nobody does.
      final androidDetails = !ring
          ? AndroidNotificationDetails(
              quietJobsChannelId,
              'Quiet hours alerts',
              channelDescription: 'New jobs and alerts during quiet hours. No sound.',
              importance: Importance.low,
              priority: Priority.low,
              playSound: false,
              enableVibration: false,
              styleInformation: bigText,
              autoCancel: true,
              visibility: NotificationVisibility.public,
            )
          : AndroidNotificationDetails(
        urgentJobsChannelId,
        'Urgent pickups',
        channelDescription: 'Loud, full-screen alerts for new pickups.',
        importance: Importance.max,
        priority: Priority.max,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.call,
        sound: const RawResourceAndroidNotificationSound('urgent_alert'),
        enableVibration: true,
        additionalFlags: Int32List.fromList(<int>[4]),
        timeoutAfter: 120000,
        ongoing: isUrgent,
        autoCancel: true,
        visibility: NotificationVisibility.public,
        styleInformation: bigText,
      );
      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: ring,
        sound: ring && isUrgent ? 'urgent_alert.caf' : null,
        // timeSensitive breaks through Focus/DND without needing Apple's
        // special critical-alert entitlement.
        interruptionLevel: !ring
            ? InterruptionLevel.passive
            : isUrgent
                ? InterruptionLevel.timeSensitive
                : InterruptionLevel.active,
      );
      await _plugin.show(
        // Stable-ish id per order so the same job doesn't stack; hashCode of
        // the orderId keeps it unique per job.
        orderId?.hashCode ?? DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: encodePayload(
          urgent: isUrgent,
          orderId: orderId,
          orderNumber: orderNumber,
          area: area,
          address: address,
          itemCount: itemCount,
          careKind: careKind,
          isTest: isTest,
          kind: kind,
          customerFirstName: customerFirstName,
          slotLabel: slotLabel,
          serviceSummary: serviceSummary,
          amount: amount,
          quiet: !ring,
          isTestOrder: isTestOrder,
        ),
      );
    } catch (e) {
      dev.log('[LocalNotif] show failed: $e', name: 'LocalNotif');
    }
    if (!ring) {
      dev.log('[LocalNotif] quiet: ${forceQuiet ? 'order alarm silent' : decision.reason}', name: 'LocalNotif');
    }
    return ring;
  }

  /// Show an alert straight from a push / SignalR data map. Uses the
  /// server's title + body when present (new servers send the full lines),
  /// else builds them here. Returns true when it rang.
  Future<bool> showJobAlertFromData(
    Map<String, dynamic> data, {
    String? fallbackTitle,
    String? fallbackBody,
  }) {
    String? str(String k) {
      final v = data[k]?.toString().trim();
      return v == null || v.isEmpty ? null : v;
    }

    final urgent = data['urgent'] == true || data['urgent'] == 'true';
    final kind = str('type') ?? str('kind');
    final selfTest = data['test'] == true || data['test'] == 'true';
    // Per-order alarm from the server: Off = show nothing, Silent = quiet.
    final presentation = alarmPresentationFromData(data, selfTest: selfTest);
    if (presentation == AlarmPresentation.none) {
      dev.log('[LocalNotif] alarm off for order ${str('orderNumber')}', name: 'LocalNotif');
      return Future.value(false);
    }
    final baseTitle = str('title') ??
        fallbackTitle ??
        jobAlertTitle(urgent: urgent, careKind: str('careKind'), orderNumber: str('orderNumber'));
    return showJobAlert(
      isUrgent: urgent,
      title: isTestOrderFlag(data['isTest']) && !selfTest ? 'TEST · $baseTitle' : baseTitle,
      body: str('body') ?? fallbackBody ?? JobAlertText.bodyFromData(data),
      orderId: str('orderId'),
      orderNumber: str('orderNumber'),
      area: str('area'),
      address: str('address'),
      itemCount: int.tryParse(data['itemCount']?.toString() ?? ''),
      careKind: str('careKind'),
      isTest: data['test'] == true || data['test'] == 'true',
      kind: kind,
      customerFirstName: str('customerFirstName'),
      slotLabel: str('slotLabel'),
      serviceSummary: str('serviceSummary'),
      amount: str('amount'),
      urgentForQuiet: JobAlertText.urgentForQuietHours({...data, 'type': kind ?? ''}),
      forceQuiet: presentation == AlarmPresentation.quiet,
      isTestOrder: isTestOrderFlag(data['isTest']) && !selfTest,
    );
  }

  /// Are notifications allowed for this app? Null when unknown (platform
  /// without a check, or the check failed).
  Future<bool?> notificationsEnabled() async {
    if (!_ready) await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) return await android.areNotificationsEnabled();
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) return (await ios.checkPermissions())?.isEnabled;
    } catch (e) {
      dev.log('[LocalNotif] permission check failed: $e', name: 'LocalNotif');
    }
    return null;
  }

  /// Ask for notification permission again. Returns the new state (false
  /// when the user blocked it for good; they must turn it on in Settings).
  Future<bool?> requestPermission() async {
    if (!_ready) await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        await android.requestNotificationsPermission();
        await _createChannels();
        return await android.areNotificationsEnabled();
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return await ios.requestPermissions(alert: true, badge: true, sound: true);
      }
    } catch (e) {
      dev.log('[LocalNotif] permission request failed: $e', name: 'LocalNotif');
    }
    return null;
  }

  /// Cancel the ongoing urgent alert notification for [orderId] (called once the
  /// rider acknowledges it, so the sticky incoming-call notification clears).
  Future<void> cancelJobAlert(String? orderId) async {
    if (orderId == null) return;
    try {
      await _plugin.cancel(orderId.hashCode);
    } catch (_) {}
  }
}

final localNotificationsServiceProvider =
    Provider<LocalNotificationsService>((ref) => LocalNotificationsService.instance);
