import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:developer' as dev;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/firebase_options.dart';

typedef FcmNotificationCallback = void Function(RemoteMessage message);
typedef FcmTokenCallback = Future<void> Function(String token);

class FcmService {
  final List<FcmNotificationCallback> _foregroundListeners = [];
  final List<FcmNotificationCallback> _openedListeners = [];
  final List<FcmTokenCallback> _tokenListeners = [];
  String? _currentToken;
  Future<void>? _initialization;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  RemoteMessage? _pendingOpenedMessage;

  String? get currentToken => _currentToken;

  Future<void> initialize() async {
    if (!const bool.fromEnvironment('ENABLE_FIREBASE')) return;
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      dev.log('[FCM] Permission: ${settings.authorizationStatus}', name: 'FCM');

      if (_isApple) {
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: true,
            );
      }

      _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh
          .listen((newToken) {
            _currentToken = newToken;
            dev.log('[FCM] Token refreshed', name: 'FCM');
            _notifyTokenListeners(newToken);
          });

      _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
        dev.log(
          '[FCM] Foreground message: ${message.notification?.title}',
          name: 'FCM',
        );
        for (final cb in _foregroundListeners) {
          cb(message);
        }
      });

      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((
        message,
      ) {
        dev.log('[FCM] Opened from notification: ${message.data}', name: 'FCM');
        _dispatchOpenedMessage(message);
      });

      _pendingOpenedMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      await refreshToken();
    } catch (e) {
      dev.log('[FCM] Init failed: $e', name: 'FCM');
      _initialization = null;
    }
  }

  Future<bool> requestPermission() async {
    if (!const bool.fromEnvironment('ENABLE_FIREBASE')) return false;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (allowed) {
        final token = await refreshToken();
        if (token != null) _notifyTokenListeners(token);
      }
      return allowed;
    } catch (_) {
      return false;
    }
  }

  Future<String?> refreshToken() async {
    if (!const bool.fromEnvironment('ENABLE_FIREBASE')) return null;
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional)
      return null;
    if (_isApple) {
      final apnsToken = await _waitForApnsToken();
      if (apnsToken == null) {
        dev.log(
          '[FCM] APNs token unavailable; token fetch deferred',
          name: 'FCM',
        );
        return null;
      }
    }

    try {
      _currentToken = await FirebaseMessaging.instance.getToken(
        vapidKey: kIsWeb ? DefaultFirebaseOptions.webVapidKey : null,
      );
      final token = _currentToken;
      if (token != null && token.isNotEmpty) {
        dev.log('[FCM] Token ready: ${token.substring(0, 10)}...', name: 'FCM');
        await _notifyTokenListeners(token);
      }
      return token;
    } catch (e) {
      dev.log('[FCM] Token fetch failed: $e', name: 'FCM');
      return null;
    }
  }

  Future<String?> _waitForApnsToken() async {
    for (var attempt = 0; attempt < 20; attempt++) {
      final token = await FirebaseMessaging.instance.getAPNSToken();
      if (token != null && token.isNotEmpty) return token;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return null;
  }

  Future<void> _notifyTokenListeners(String token) async {
    for (final callback in List<FcmTokenCallback>.from(_tokenListeners)) {
      try {
        await callback(token);
      } catch (e) {
        dev.log('[FCM] Token listener failed: $e', name: 'FCM');
      }
    }
  }

  void onToken(FcmTokenCallback callback) {
    if (!_tokenListeners.contains(callback)) {
      _tokenListeners.add(callback);
    }
    final token = _currentToken;
    if (token != null && token.isNotEmpty) {
      callback(token).catchError((Object e) {
        dev.log('[FCM] Token listener failed: $e', name: 'FCM');
      });
    }
  }

  void removeTokenListener(FcmTokenCallback callback) {
    _tokenListeners.remove(callback);
  }

  void onMessage(FcmNotificationCallback callback) {
    if (!_foregroundListeners.contains(callback)) {
      _foregroundListeners.add(callback);
    }
  }

  void removeMessageListener(FcmNotificationCallback callback) {
    _foregroundListeners.remove(callback);
  }

  void onMessageOpened(FcmNotificationCallback callback) {
    if (!_openedListeners.contains(callback)) {
      _openedListeners.add(callback);
    }
    final pending = _pendingOpenedMessage;
    if (pending != null) {
      _pendingOpenedMessage = null;
      callback(pending);
    }
  }

  void removeMessageOpenedListener(FcmNotificationCallback callback) {
    _openedListeners.remove(callback);
  }

  void _dispatchOpenedMessage(RemoteMessage message) {
    if (_openedListeners.isEmpty) {
      _pendingOpenedMessage = message;
      return;
    }
    for (final callback in List<FcmNotificationCallback>.from(
      _openedListeners,
    )) {
      callback(message);
    }
  }

  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _foregroundListeners.clear();
    _openedListeners.clear();
    _tokenListeners.clear();
  }
}

final fcmServiceProvider = Provider<FcmService>((ref) {
  final service = FcmService();
  ref.onDispose(service.dispose);
  return service;
});

/// iOS/macOS need APNs and foreground presentation options; web and Android don't.
bool get _isApple =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);
