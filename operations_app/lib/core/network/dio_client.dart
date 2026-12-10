import 'dart:developer' as dev;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/api_constants.dart';
import '../config/env_config.dart';
import '../storage/auth_token_storage.dart';

final dioClientProvider = Provider<DioClient>((ref) {
  return DioClient();
});

final dioProvider = Provider<Dio>((ref) {
  final env = ref.watch(envConfigProvider);
  final dio = ref.watch(dioClientProvider).dio;
  dio.options.baseUrl = env.url;
  return dio;
});

class DioClient {
  late final Dio _dio;

  /// Invoked when the refresh flow fails (refresh token missing/expired/revoked)
  /// so the app can clear session state and route to /login. Wired up in main.
  static void Function()? onSessionExpired;

  DioClient() {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        // Dio throws on any non-2xx status (the framework default). Every
        // repository / screen surfaces backend failures via an
        // `on DioException` path that reads `e.response?.data['message']`.
        // (Previously this was loosened to `< 500`, which made Dio treat 4xx
        // as success and caused business failures — wrong OTP, "payment not
        // collected", expired offers — to be silently ignored.)
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );

    // LogInterceptor prints full request/response bodies (which include the
    // bearer token and OTPs). Keep it debug-only so nothing sensitive is
    // logged in release builds.
    if (kDebugMode) {
      _dio.interceptors.add(
        LogInterceptor(
          requestBody: true,
          responseBody: true,
          logPrint: (obj) => dev.log(obj.toString(), name: 'DIO'),
        ),
      );
    }

    // Attaches the bearer token to every outgoing request.
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // A request that brings its own token (logout with the old
          // session's token) keeps it.
          final explicit = options.headers['Authorization'];
          if (explicit is String && explicit.startsWith('Bearer ')) {
            options.extra[sentTokenKey] = explicit.substring(7);
            return handler.next(options);
          }
          final token = await AuthTokenStorage.read();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
            options.extra[sentTokenKey] = token;
          }
          return handler.next(options);
        },
      ),
    );

    // 401 refresh interceptor. On an expired/invalid access token we attempt
    // a single silent refresh via POST /api/auth/refresh, persist the new
    // tokens, and replay the original request. QueuedInterceptorsWrapper
    // serialises concurrent 401s so N in-flight requests trigger one refresh,
    // not N. Only if refresh itself fails do we clear the session and route to
    // /login. Refresh/logout endpoints are excluded to avoid infinite loops.
    _dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onError: (error, handler) async {
          final status = error.response?.statusCode;
          final path = error.requestOptions.path;
          final isAuthPath = path.contains(ApiConstants.authRefresh) ||
              path.contains(ApiConstants.authLogout) ||
              path.contains(ApiConstants.staffVerify) ||
              path.contains(ApiConstants.staffSendOtp);

          if (status != 401 ||
              isAuthPath ||
              error.requestOptions.extra['__retried'] == true) {
            return handler.next(error);
          }

          // Only the session that sent this request may end. A 401 for an
          // older token (logged out, or another staff member has signed in
          // since) must never clear the current tokens.
          final sentToken = error.requestOptions.extra[sentTokenKey] as String?;
          final current = await AuthTokenStorage.read();
          if (sentToken == null || current == null || current.isEmpty) {
            return handler.next(error);
          }
          if (current != sentToken) {
            // Already refreshed (an earlier queued 401) or a new login:
            // replay once with the current token.
            final opts = error.requestOptions;
            opts.headers['Authorization'] = 'Bearer $current';
            opts.extra['__retried'] = true;
            try {
              return handler.resolve(await _dio.fetch(opts));
            } on DioException catch (e) {
              return handler.next(e);
            }
          }

          final refreshToken = await AuthTokenStorage.readRefreshToken();
          if (refreshToken == null || refreshToken.isEmpty) {
            await _expireIfCurrent(sentToken);
            return handler.next(error);
          }

          try {
            // Bare Dio (no interceptors) so the refresh call can't recurse.
            final refreshDio = Dio(
              BaseOptions(
                baseUrl: _dio.options.baseUrl,
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            );
            refreshDio.httpClientAdapter = _dio.httpClientAdapter;
            final resp = await refreshDio.post(
              ApiConstants.authRefresh,
              data: {'refreshToken': refreshToken},
            );
            final data = resp.data is Map<String, dynamic>
                ? (resp.data as Map<String, dynamic>)['data']
                : null;
            final newAccess = data is Map<String, dynamic>
                ? (data['accessToken'] as String? ?? data['token'] as String?)
                : null;
            final newRefresh = data is Map<String, dynamic>
                ? data['refreshToken'] as String?
                : null;

            if (newAccess == null || newAccess.isEmpty) {
              await _expireIfCurrent(sentToken);
              return handler.next(error);
            }

            // The session changed while refreshing (logout / new login):
            // don't overwrite the new tokens with this old session's.
            if (await AuthTokenStorage.read() != sentToken) {
              return handler.next(error);
            }
            await AuthTokenStorage.write(newAccess);
            if (newRefresh != null && newRefresh.isNotEmpty) {
              await AuthTokenStorage.writeRefreshToken(newRefresh);
            }

            // Replay the original request once with the new token.
            final opts = error.requestOptions;
            opts.headers['Authorization'] = 'Bearer $newAccess';
            opts.extra['__retried'] = true;
            final clone = await _dio.fetch(opts);
            return handler.resolve(clone);
          } catch (_) {
            await _expireIfCurrent(sentToken);
            return handler.next(error);
          }
        },
      ),
    );
  }

  /// `RequestOptions.extra` key holding the access token a request was sent
  /// with.
  static const sentTokenKey = '__authToken';

  /// Clears the stored session and reports it expired, but only if
  /// [sentToken] is still the current access token.
  static Future<void> _expireIfCurrent(String sentToken) async {
    if (await AuthTokenStorage.read() != sentToken) return;
    await AuthTokenStorage.clear();
    onSessionExpired?.call();
  }

  Dio get dio => _dio;

  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.get(path, queryParameters: queryParameters, options: options);
  }

  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.post(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> put(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.put(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> patch(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.patch(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    return _dio.delete(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }
}
