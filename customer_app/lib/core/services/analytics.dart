import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import '../network/token_storage.dart';

/// First-party product analytics: customer actions go to our own API
/// (POST /api/events), batched, never blocking the UI.
///
/// Call [track] from anywhere, e.g. `Analytics().track('item_added', {...})`.
/// Nothing is sent until [init] runs (main.dart), so tests stay offline.
///
/// Rules: no phone numbers, names, addresses or OTPs in properties. The
/// server drops PII-looking keys as well, but don't send them.
class Analytics {
  static final Analytics _instance = Analytics._();
  factory Analytics() => _instance;
  Analytics._();

  static const _idKey = 'analytics_anonymous_id';
  static const _flushEvery = Duration(seconds: 20);
  static const _batchSize = 20;
  static const _maxQueue = 200;
  static const _sessionTimeout = Duration(minutes: 30);

  final List<Map<String, dynamic>> _queue = [];
  bool _enabled = false;
  bool _sending = false;
  String? _anonymousId;
  String? _sessionId;
  String _platform = 'other';
  String? _appVersion;
  DateTime? _backgroundedAt;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  String? _lastScreen;

  /// Install id (stable per device / browser), for counting guests.
  String? get anonymousId => _anonymousId;

  Future<void> init() async {
    if (_enabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _anonymousId = prefs.getString(_idKey);
      if (_anonymousId == null) {
        _anonymousId = _randomId('a');
        await prefs.setString(_idKey, _anonymousId!);
      }
    } catch (_) {
      _anonymousId = _randomId('a');
    }
    try {
      final info = await PackageInfo.fromPlatform();
      _appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    _platform =
        kIsWeb
            ? 'web'
            : switch (defaultTargetPlatform) {
              TargetPlatform.android => 'android',
              TargetPlatform.iOS => 'ios',
              _ => 'other',
            };
    _enabled = true;
    _startSession();
    _timer = Timer.periodic(_flushEvery, (_) => flush());
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _backgroundedAt = DateTime.now();
        flush();
      },
      onShow: () {
        final away = _backgroundedAt;
        _backgroundedAt = null;
        if (away != null && DateTime.now().difference(away) > _sessionTimeout) {
          _startSession();
        }
      },
    );
  }

  void _startSession() {
    _sessionId = _randomId('s');
    _lastScreen = null;
    track('app_opened');
  }

  /// Records one action. [properties]: a few short scalar values
  /// (service_name, item_name, price, step…).
  void track(String name, [Map<String, Object?>? properties, String? screen]) {
    if (!_enabled) return;
    final props = <String, Object?>{
      for (final e in (properties ?? const {}).entries)
        if (e.value != null) e.key: e.value,
    };
    _queue.add({
      'name': name,
      'screen': screen ?? _lastScreen,
      'occurredAt': DateTime.now().toUtc().toIso8601String(),
      if (props.isNotEmpty) 'properties': props,
    });
    if (_queue.length > _maxQueue) {
      _queue.removeRange(0, _queue.length - _maxQueue);
    }
    if (_queue.length >= _batchSize) flush();
  }

  /// Screen changes, from the router. Ids in paths are collapsed
  /// (/order/123/detail → /order/:id/detail) so screens group together.
  void screen(String path) {
    final normalized = normalizePath(path);
    if (normalized == _lastScreen) return;
    _lastScreen = normalized;
    track('screen_viewed', null, normalized);
  }

  static String normalizePath(String path) {
    final segments =
        path
            .split('?')
            .first
            .split('/')
            .where((s) => s.isNotEmpty)
            .map(
              (s) =>
                  RegExp(r'^[0-9a-fA-F-]{8,}$|^\d+$').hasMatch(s) ? ':id' : s,
            )
            .toList();
    return '/${segments.join('/')}';
  }

  Future<void> flush() async {
    if (!_enabled || _sending || _queue.isEmpty) return;
    _sending = true;
    final batch = List<Map<String, dynamic>>.of(_queue.take(50));
    try {
      final token = await TokenStorage().read('access_token');
      final dio = Dio(
        BaseOptions(
          baseUrl: ApiConstants.baseUrl,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
        ),
      );
      await dio.post(
        ApiConstants.analyticsEvents,
        // POST /api/events takes identity per event (anonymousId, platform
        // required); the batch-level copies are kept for older servers.
        data: {
          'anonymousId': _anonymousId,
          'sessionId': _sessionId,
          'platform': _platform,
          'appVersion': _appVersion,
          'events': [
            for (final e in batch)
              {
                ...e,
                'anonymousId': _anonymousId,
                'sessionId': _sessionId,
                'platform': _platform == 'other' ? 'web' : _platform,
                'appVersion': _appVersion,
              },
          ],
        },
      );
      _queue.removeRange(0, min(batch.length, _queue.length));
    } catch (_) {
      // Offline or server busy: keep the queue and retry on the next tick.
    } finally {
      _sending = false;
    }
  }

  @visibleForTesting
  List<Map<String, dynamic>> get queued => List.unmodifiable(_queue);

  @visibleForTesting
  void enableForTest() {
    _enabled = true;
    _queue.clear();
    _lastScreen = null;
  }

  @visibleForTesting
  void resetForTest() {
    _enabled = false;
    _queue.clear();
    _timer?.cancel();
    _lifecycle?.dispose();
    _lifecycle = null;
    _lastScreen = null;
  }

  static String _randomId(String prefix) {
    final r = Random.secure();
    final hex =
        List.generate(
          16,
          (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    return '${prefix}_$hex';
  }
}
