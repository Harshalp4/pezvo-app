import 'dart:developer' as dev;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_response.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/storage/auth_token_storage.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  // Apply the selected environment's base URL to the shared Dio instance before
  // auth runs. dioProvider sets `dio.options.baseUrl = env.url` on the same Dio
  // that DioClient wraps, so this makes login/OTP hit the same backend the
  // toggle selects. Previously auth used the raw ApiConstants.baseUrl (the
  // Render default) and ignored the Local/Render toggle — which made local
  // dev logins 401 against the cloud backend.
  ref.watch(dioProvider);
  final dioClient = ref.read(dioClientProvider);
  return AuthRepository(dioClient);
});

class AuthRepository {
  final DioClient _dioClient;

  AuthRepository(this._dioClient);

  /// Trigger an OTP email for the given staff email address.
  /// Unknown/inactive emails get a non-200 with the backend's message
  /// ("Not registered. Contact your admin."), surfaced verbatim to the UI.
  Future<ApiResponse<Map<String, dynamic>>> sendOtp(String email) async {
    try {
      final response = await _dioClient.post(
        ApiConstants.staffSendOtp,
        data: {'email': email},
      );
      return ApiResponse<Map<String, dynamic>>.fromJson(
        response.data as Map<String, dynamic>,
        (data) => data as Map<String, dynamic>? ?? {},
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        return ApiResponse<Map<String, dynamic>>(
          success: false,
          message: data['message'] as String? ?? 'Failed to send OTP',
        );
      }
      return ApiResponse<Map<String, dynamic>>(
        success: false,
        message: _getErrorMessage(e),
      );
    }
  }

  Future<ApiResponse<Map<String, dynamic>>> login(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    try {
      dev.log(
        'LOGIN: Attempting staff login to ${ApiConstants.baseUrl}${ApiConstants.staffVerify} with email=$email',
        name: 'AUTH',
      );
      // Staff email OTP auth: verify email + 6-digit OTP.
      final response = await _dioClient.post(
        ApiConstants.staffVerify,
        data: {
          'email': email,
          'otp': otp,
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
        },
      );
      dev.log(
        'LOGIN: Response received: ${response.statusCode} ${response.data}',
        name: 'AUTH',
      );

      final apiResponse = ApiResponse<Map<String, dynamic>>.fromJson(
        response.data as Map<String, dynamic>,
        (data) => data as Map<String, dynamic>,
      );

      if (apiResponse.success && apiResponse.data != null) {
        final token =
            apiResponse.data!['accessToken'] as String? ??
            apiResponse.data!['token'] as String?;
        if (token != null) {
          await saveToken(token);
        }
        // Persist the refresh token so the Dio 401 interceptor can silently
        // renew the session instead of forcing a re-login. Previously this was
        // dropped, so every access-token expiry logged the user out.
        final refreshToken = apiResponse.data!['refreshToken'] as String?;
        if (refreshToken != null && refreshToken.isNotEmpty) {
          await AuthTokenStorage.writeRefreshToken(refreshToken);
        }
      }

      return apiResponse;
    } on DioException catch (e) {
      dev.log(
        'LOGIN ERROR: type=${e.type} message=${e.message} statusCode=${e.response?.statusCode} error=${e.error}',
        name: 'AUTH',
      );
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        return ApiResponse<Map<String, dynamic>>(
          success: false,
          message: data['message'] as String? ?? 'Login failed',
        );
      }
      return ApiResponse<Map<String, dynamic>>(
        success: false,
        message: _getErrorMessage(e),
      );
    } catch (e, st) {
      dev.log('LOGIN UNEXPECTED ERROR: $e\n$st', name: 'AUTH');
      return ApiResponse<Map<String, dynamic>>(
        success: false,
        message: 'Unexpected error: $e',
      );
    }
  }

  /// Registered staff: phone + password. Saves the tokens on success, like
  /// the email-code login.
  Future<ApiResponse<Map<String, dynamic>>> passwordLogin(
    String phone,
    String password, {
    String? fcmToken,
  }) async {
    try {
      final response = await _dioClient.post(
        ApiConstants.staffPasswordLogin,
        data: {
          'phone': phone,
          'password': password,
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
        },
      );
      final apiResponse = ApiResponse<Map<String, dynamic>>.fromJson(
        response.data as Map<String, dynamic>,
        (data) => data as Map<String, dynamic>,
      );
      if (apiResponse.success && apiResponse.data != null) {
        final token = apiResponse.data!['accessToken'] as String?;
        if (token != null) await saveToken(token);
        final refreshToken = apiResponse.data!['refreshToken'] as String?;
        if (refreshToken != null && refreshToken.isNotEmpty) {
          await AuthTokenStorage.writeRefreshToken(refreshToken);
        }
      }
      return apiResponse;
    } on DioException catch (e) {
      final data = e.response?.data;
      return ApiResponse<Map<String, dynamic>>(
        success: false,
        message: data is Map<String, dynamic>
            ? (data['message'] as String? ?? 'Login failed')
            : _getErrorMessage(e),
        statusCode: e.response?.statusCode,
      );
    }
  }

  /// Returns null on success, otherwise a message to show.
  Future<String?> changePassword(String current, String next) async {
    try {
      await _dioClient.post(
        ApiConstants.staffChangePassword,
        data: {'currentPassword': current, 'newPassword': next},
      );
      return null;
    } on DioException catch (e) {
      final data = e.response?.data;
      return data is Map<String, dynamic>
          ? (data['message'] as String? ?? 'Could not change the password')
          : _getErrorMessage(e);
    }
  }

  Future<ApiResponse<Map<String, dynamic>>> getMe() async {
    try {
      final response = await _dioClient.get(ApiConstants.usersMe);

      return ApiResponse<Map<String, dynamic>>.fromJson(
        response.data as Map<String, dynamic>,
        (data) => data as Map<String, dynamic>,
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // A response with a status code = the server answered (401/403 = the
      // session is genuinely invalid). No response = network/timeout, which
      // must NOT be treated as an auth failure by checkAuth().
      final isNetwork = status == null;
      final data = e.response?.data;
      final message = data is Map<String, dynamic>
          ? (data['message'] as String? ?? 'Failed to get user')
          : _getErrorMessage(e);
      return ApiResponse<Map<String, dynamic>>(
        success: false,
        message: message,
        statusCode: status,
        isNetworkError: isNetwork,
      );
    }
  }

  /// Permission keys of this login. Empty on any error (the server still
  /// checks every action, so a miss only hides buttons).
  Future<List<String>> getPermissions() async {
    try {
      final response = await _dioClient.get(ApiConstants.myPermissions);
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      final list = data is Map ? data['permissions'] : null;
      if (list is List) return list.map((e) => e.toString()).toList();
    } catch (e) {
      dev.log('[Auth] permissions fetch failed: $e', name: 'Auth');
    }
    return const [];
  }

  /// Server-side logout: revokes refresh tokens + nulls FCM token. Best-effort
  /// — a network failure here shouldn't block the local logout.
  ///
  /// Sent with the session's own [token] (read before the local tokens were
  /// cleared), never the stored one, and it never touches token storage, so
  /// a slow logout can't affect a staff member who has signed in since.
  Future<void> logoutOnServer(String? token) async {
    if (token == null || token.isEmpty) return;
    try {
      await _dioClient.post(
        ApiConstants.authLogout,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } catch (_) {
      // Ignore — local token clearing still proceeds.
    }
  }

  Future<void> saveToken(String token) async {
    await AuthTokenStorage.write(token);
  }

  Future<String?> getToken() async {
    return AuthTokenStorage.read();
  }

  Future<void> clearToken() async {
    await AuthTokenStorage.clear();
  }

  String _getErrorMessage(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return 'Connection timed out';
      case DioExceptionType.receiveTimeout:
        return 'Server took too long to respond';
      case DioExceptionType.connectionError:
        return 'No internet connection';
      default:
        return e.message ?? 'Something went wrong';
    }
  }
}
