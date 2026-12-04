import 'package:dio/dio.dart';
import '../constants/api_constants.dart';
import '../services/error_reporter.dart';
import 'dio_client.dart';
import 'token_storage.dart';

/// Interceptor responsible for:
/// 1. Attaching the Bearer JWT to every outgoing request.
/// 2. Attempting a token refresh when a 401 is received on an authenticated
///    (non-auth) endpoint, then transparently retrying the original request.
/// 3. Forcing a logout (clear credentials + route to login) when the refresh
///    fails or the backend reports the account as deactivated/deleted.
///
/// Refresh stampedes are prevented by sharing a single in-flight refresh
/// future: concurrent 401s all await the same refresh and then retry with
/// the new access token.
class AuthInterceptor extends Interceptor {
  final Dio _dio;
  final TokenStorage _storage;

  /// Single in-flight refresh. Non-null while a refresh is running; resolves
  /// to the new access token or null when the refresh failed.
  Future<String?>? _refreshFuture;

  /// Marker set on retried requests so a second 401 can never loop back into
  /// another refresh attempt.
  static const _kRetriedFlag = 'auth_retried';

  AuthInterceptor(this._dio) : _storage = tokenStorage;

  // -------------------------------------------------------------------------
  // Request: attach token
  // -------------------------------------------------------------------------
  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Always pass the request on: an exception here would leave it hanging.
    try {
      final token = await _storage.read(kAccessTokenKey);
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    } catch (_) {}
    return handler.next(options);
  }

  // -------------------------------------------------------------------------
  // Response: pass through
  // -------------------------------------------------------------------------
  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    handler.next(response);
  }

  // -------------------------------------------------------------------------
  // Error: handle 401 with token refresh + deactivated-account force logout
  // -------------------------------------------------------------------------
  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    // 1) Notify us: report server-side / unexpected failures (with the raw
    //    technical detail) so the team sees them in the error log. Fire-and-
    //    forget; ErrorReporter no-ops in debug mode.
    _maybeReport(err);

    // 2) Protect the user: replace Dio's verbose internal message with friendly
    //    copy BEFORE it reaches any repo. Repos fall back to `err.message`, so
    //    this guarantees no screen can ever show a raw technical dump.
    err = err.copyWith(message: _friendlyMessage(err));

    final statusCode = err.response?.statusCode;
    final isAuthEndpoint = err.requestOptions.path.startsWith('/api/auth/');

    // A deactivated (deleted) account must never keep "working" off cached
    // credentials — force a logout regardless of which endpoint reported it.
    if ((statusCode == 401 || statusCode == 403) &&
        _isAccountDeactivated(err.response?.data)) {
      await _forceLogout();
      return handler.next(err);
    }

    // Only attempt refresh for 401s on authenticated requests. The auth
    // endpoints themselves (login/otp/refresh) legitimately return 401 for
    // bad credentials and must never trigger a refresh.
    if (statusCode != 401 || isAuthEndpoint) {
      return handler.next(err);
    }

    // Never refresh more than once per request.
    if (err.requestOptions.extra[_kRetriedFlag] == true) {
      return handler.next(err);
    }

    // A 401 without any stored token is just an unauthenticated call — no
    // session to restore, nothing to do.
    final hadAccessToken = await _storage.read(kAccessTokenKey);
    if (hadAccessToken == null || hadAccessToken.isEmpty) {
      return handler.next(err);
    }

    // Single-flight refresh: concurrent 401s share the same future.
    final newAccessToken = await _refreshAccessToken();

    if (newAccessToken == null || newAccessToken.isEmpty) {
      // Refresh failed — tokens were cleared and the session-expired handler
      // notified inside _refreshAccessToken/_doRefresh.
      return handler.next(err);
    }

    // Retry the original request with the new access token.
    try {
      final options = err.requestOptions;
      options.headers['Authorization'] = 'Bearer $newAccessToken';
      options.extra[_kRetriedFlag] = true;
      final retryResponse = await _dio.fetch(options);
      return handler.resolve(retryResponse);
    } on DioException catch (retryErr) {
      return handler.next(retryErr);
    } catch (_) {
      return handler.next(err);
    }
  }

  // -------------------------------------------------------------------------
  // Friendly messages + reporting
  // -------------------------------------------------------------------------

  /// A user-safe message for any DioException. Prefers a message the server
  /// sent; otherwise maps the type/status to plain copy. NEVER returns Dio's
  /// internal `message` (which is a verbose technical dump on bad responses).
  static String _friendlyMessage(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      final m = data['message'] ?? data['error'];
      if (m is String && m.trim().isNotEmpty) return m;
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'This is taking longer than usual. Check your connection and try again.';
      case DioExceptionType.connectionError:
        return 'Unable to reach Pezvo. Check your connection and try again.';
      case DioExceptionType.badCertificate:
        return 'Secure connection failed. Please try again.';
      case DioExceptionType.cancel:
        return 'Request cancelled.';
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode ?? 0;
        if (code == 401) {
          return 'Your session has expired. Please sign in again.';
        }
        if (code == 403) return 'You don\'t have permission to do that.';
        if (code == 404) return 'We couldn\'t find that. Please try again.';
        if (code == 422 || code == 400) {
          return 'Please check your details and try again.';
        }
        if (code == 429) {
          return 'Too many attempts. Please wait a moment and try again.';
        }
        if (code >= 500) {
          return 'Our servers are having a moment. Please try again shortly.';
        }
        return 'Something went wrong. Please try again.';
      case DioExceptionType.unknown:
        return 'Something went wrong. Please try again.';
    }
  }

  /// Reports server errors (5xx) and unexpected failures to the backend error
  /// log so the team is alerted when a user hits a real problem. Normal 4xx
  /// (auth/validation) are not reported — they're expected user flows.
  void _maybeReport(DioException err) {
    final code = err.response?.statusCode ?? 0;
    final isServer = code >= 500;
    final isUnexpected =
        err.type == DioExceptionType.unknown ||
        err.type == DioExceptionType.badCertificate;
    if (!isServer && !isUnexpected) return;
    final where =
        '${err.requestOptions.method} ${err.requestOptions.path} → ${code == 0 ? err.type.name : code}';
    // Fire-and-forget; keep the raw detail for us to debug.
    ErrorReporter().report(
      error: 'API $where: ${err.message ?? err.error ?? ''}',
      screen: 'api',
      severity: isServer ? 'error' : 'warning',
    );
  }

  // -------------------------------------------------------------------------
  // Refresh
  // -------------------------------------------------------------------------

  /// Returns the new access token, or null when the refresh failed.
  /// Guarantees at most one refresh call is in flight at any time.
  Future<String?> _refreshAccessToken() {
    return _refreshFuture ??= _doRefresh().whenComplete(() {
      _refreshFuture = null;
    });
  }

  Future<String?> _doRefresh() async {
    try {
      final refreshToken = await _storage.read(kRefreshTokenKey);

      if (refreshToken == null || refreshToken.isEmpty) {
        // Access token existed but no refresh token — session is over.
        await _forceLogout();
        return null;
      }

      // Fresh Dio instance to avoid interceptor recursion. Uses the live
      // baseUrl (env toggle aware) rather than the compile-time default.
      final refreshDio = Dio(
        BaseOptions(
          baseUrl: _dio.options.baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          contentType: 'application/json',
        ),
      );

      // POST /api/auth/refresh { refreshToken } →
      //   { success, data: { accessToken, refreshToken, user } }
      final response = await refreshDio.post(
        ApiConstants.refresh,
        data: {'refreshToken': refreshToken},
      );

      final raw = response.data as Map<String, dynamic>;
      final payload =
          raw['data'] is Map<String, dynamic>
              ? raw['data'] as Map<String, dynamic>
              : raw;
      final newAccessToken = payload['accessToken'] as String?;
      final newRefreshToken = payload['refreshToken'] as String?;

      if (newAccessToken == null || newAccessToken.isEmpty) {
        await _forceLogout();
        return null;
      }

      // Persist new tokens (backend rotates the refresh token on each use).
      await _storage.write(kAccessTokenKey, newAccessToken);
      if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
        await _storage.write(kRefreshTokenKey, newRefreshToken);
      }
      return newAccessToken;
    } catch (_) {
      // Invalid/expired/revoked refresh token, network failure mid-refresh,
      // or a deactivated account — end the session.
      await _forceLogout();
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------------

  /// True when the backend error body says the account is deactivated
  /// (returned with 401/403 by the auth service for deleted accounts).
  bool _isAccountDeactivated(dynamic data) {
    if (data is! Map) return false;
    final message = data['message'];
    return message is String && message.toLowerCase().contains('deactivated');
  }

  /// Removes all stored credentials and notifies the app layer so it can
  /// clear the cached user, reset auth state and route to the login screen.
  Future<void> _forceLogout() async {
    await _clearTokens();
    SessionExpiryHandler.instance.notifySessionExpired();
  }

  /// Removes all stored credentials (called on logout or failed refresh).
  Future<void> _clearTokens() async {
    await Future.wait([
      _storage.delete(kAccessTokenKey),
      _storage.delete(kRefreshTokenKey),
    ]);
  }

  /// Public logout helper — clears tokens and can be called from auth logic.
  Future<void> clearTokens() => _clearTokens();
}
