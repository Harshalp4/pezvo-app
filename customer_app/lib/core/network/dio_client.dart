import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pretty_dio_logger/pretty_dio_logger.dart';
import '../constants/api_constants.dart';
import '../config/env_config.dart';
import 'api_interceptor.dart';
import 'token_storage.dart';

/// Creates and configures the singleton [Dio] instance used throughout the app.
Dio _createDio() {
  final dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 10),
      contentType: 'application/json',
      responseType: ResponseType.json,
      headers: {'Accept': 'application/json'},
    ),
  );

  // Auth interceptor — reads JWT from secure storage and handles 401
  dio.interceptors.add(AuthInterceptor(dio));

  // Pretty logging — only in debug builds
  if (kDebugMode) {
    dio.interceptors.add(
      PrettyDioLogger(
        requestHeader: false,
        requestBody: false,
        responseHeader: false,
        responseBody: false,
        error: true,
        compact: true,
        maxWidth: 90,
      ),
    );
  }

  return dio;
}

final _dioInstance = _createDio();

/// Riverpod provider that exposes the configured [Dio] instance.
/// Watches envConfigProvider so baseUrl updates when you toggle.
final dioProvider = Provider<Dio>((ref) {
  final env = ref.watch(envConfigProvider);
  _dioInstance.options.baseUrl = kReleaseMode ? ApiConstants.baseUrl : env.url;
  return _dioInstance;
});

/// Storage key constants — shared with [AuthInterceptor].
const String kAccessTokenKey = 'access_token';
const String kRefreshTokenKey = 'refresh_token';

/// Global token storage instance.
final TokenStorage tokenStorage = TokenStorage();

/// Bridges the network layer (which has no Riverpod/router access) to the
/// app layer. [AuthInterceptor] calls [notifySessionExpired] when a session
/// can no longer be recovered (refresh failed or account deactivated); the
/// root widget registers a handler that clears auth state, routes to the
/// login screen and shows a "session ended" message.
class SessionExpiryHandler {
  SessionExpiryHandler._();
  static final SessionExpiryHandler instance = SessionExpiryHandler._();

  Future<void> Function()? _onSessionExpired;
  bool _notifying = false;

  /// Registers (or replaces) the app-level handler.
  void register(Future<void> Function() handler) {
    _onSessionExpired = handler;
  }

  /// Invokes the registered handler. Re-entrant calls (e.g. several requests
  /// failing at once) collapse into a single invocation.
  void notifySessionExpired() {
    final handler = _onSessionExpired;
    if (handler == null || _notifying) return;
    _notifying = true;
    handler().whenComplete(() => _notifying = false);
  }
}
