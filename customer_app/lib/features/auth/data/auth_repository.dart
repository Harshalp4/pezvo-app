import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/network/token_storage.dart';
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/features/auth/data/auth_remote_datasource.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';

const _accessTokenKey = 'access_token';
const _refreshTokenKey = 'refresh_token';
const _cachedUserKey = 'cached_user_json';

class AuthRepository {
  final AuthRemoteDatasource _datasource;
  final TokenStorage _storage;

  AuthRepository(this._datasource, this._storage);

  // ─── Token Management ───────────────────────────────────────────────────────

  Future<String?> getAccessToken() => _storage.read(_accessTokenKey);
  Future<String?> getRefreshToken() => _storage.read(_refreshTokenKey);

  Future<void> _saveTokens(String accessToken, String refreshToken) async {
    await Future.wait([
      _storage.write(_accessTokenKey, accessToken),
      _storage.write(_refreshTokenKey, refreshToken),
    ]);
  }

  Future<void> _clearTokens() async {
    await Future.wait([
      _storage.delete(_accessTokenKey),
      _storage.delete(_refreshTokenKey),
    ]);
    await _clearCachedUser();
  }

  // ─── Cached user (keeps the session across cold-start / offline launches) ────

  Future<void> _cacheUser(UserModel user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedUserKey, jsonEncode(user.toJson()));
    } catch (_) {
      /* non-critical */
    }
  }

  Future<UserModel?> _readCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedUserKey);
      if (raw == null || raw.isEmpty) return null;
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedUserKey);
    } catch (_) {
      /* non-critical */
    }
  }

  // ─── Auth State ──────────────────────────────────────────────────────────────

  /// Returns true if a local access token exists (optimistic check).
  Future<bool> isAuthenticated() async {
    try {
      final token = await getAccessToken().timeout(const Duration(seconds: 2));
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  // ─── Login ───────────────────────────────────────────────────────────────────

  /// Trigger OTP delivery via SMS.
  /// Throws [AuthException] on failure.
  Future<void> sendOtp(String phone) async {
    try {
      await _datasource.sendOtp(phone);
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Failed to send OTP. Please try again.');
    }
  }

  /// Verify phone + OTP, save tokens, return user.
  /// Throws [AuthException] on failure.
  Future<AuthResponse> login(
    String phone,
    String otp, {
    String? fcmToken,
    String? name,
    String? email,
  }) async {
    try {
      final authResponse = await _datasource.loginWithOtp(
        phone,
        otp,
        fcmToken: fcmToken,
        name: name,
        email: email,
      );
      await _saveTokens(authResponse.accessToken, authResponse.refreshToken);
      await _cacheUser(authResponse.user);
      return authResponse;
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Login failed. Please try again.');
    }
  }

  /// Trigger OTP delivery via email.
  /// Throws [AuthException] on failure.
  Future<void> sendEmailOtp(String email) async {
    try {
      await _datasource.sendEmailOtp(email);
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Failed to send OTP. Please try again.');
    }
  }

  /// Verify email + OTP, save tokens, return user.
  /// Throws [AuthException] on failure.
  Future<AuthResponse> verifyEmailOtp(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    try {
      final authResponse = await _datasource.verifyEmailOtp(
        email,
        otp,
        fcmToken: fcmToken,
      );
      await _saveTokens(authResponse.accessToken, authResponse.refreshToken);
      await _cacheUser(authResponse.user);
      return authResponse;
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Login failed. Please try again.');
    }
  }

  /// Verify a Google ID token, save tokens, return user.
  /// Throws [AuthException] on failure.
  Future<AuthResponse> loginWithGoogle(
    String idToken, {
    String? fcmToken,
  }) async {
    try {
      final authResponse = await _datasource.googleLogin(
        idToken,
        fcmToken: fcmToken,
      );
      await _saveTokens(authResponse.accessToken, authResponse.refreshToken);
      await _cacheUser(authResponse.user);
      return authResponse;
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Google sign-in failed. Please try again.');
    }
  }

  /// Verify an Apple identity token, save tokens, return user.
  /// Throws [AuthException] on failure.
  Future<AuthResponse> loginWithApple(
    String identityToken, {
    String? fcmToken,
    String? givenName,
    String? familyName,
  }) async {
    try {
      final authResponse = await _datasource.appleLogin(
        identityToken,
        fcmToken: fcmToken,
        givenName: givenName,
        familyName: familyName,
      );
      await _saveTokens(authResponse.accessToken, authResponse.refreshToken);
      await _cacheUser(authResponse.user);
      return authResponse;
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Apple sign-in failed. Please try again.');
    }
  }

  // ─── Logout ──────────────────────────────────────────────────────────────────

  Future<void> logout() async {
    await _clearTokens();
  }

  // ─── Profile ─────────────────────────────────────────────────────────────────

  /// Fetch the current user profile from the API.
  /// Throws [AuthException] on failure.
  Future<UserModel> getProfile() async {
    try {
      return await _datasource.getProfile();
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Failed to load profile. Please try again.');
    }
  }

  /// Update the user's name, email, phone, gender and/or date of birth.
  Future<UserModel> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? gender,
    String? dateOfBirth,
  }) async {
    try {
      return await _datasource.updateProfile(
        name: name,
        email: email,
        phone: phone,
        gender: gender,
        dateOfBirth: dateOfBirth,
      );
    } on DioException catch (e) {
      throw AuthException(_extractDioError(e));
    } catch (e) {
      throw AuthException('Failed to update profile. Please try again.');
    }
  }

  /// Validate the stored JWT by calling /api/users/me.
  /// Returns the user if valid, null if the token has expired or is invalid.
  Future<UserModel?> validateAndGetCurrentUser() async {
    final hasToken = await isAuthenticated();
    if (!hasToken) return null;

    try {
      final user = await _datasource.getProfile();
      await _cacheUser(user);
      return user;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode ?? 0;
      if (statusCode == 401 || statusCode == 403) {
        // Token is genuinely invalid — log out.
        await _clearTokens();
        return null;
      }
      // Transient failure (timeout, server cold-start, 5xx, offline): keep the
      // user signed in using the cached profile instead of forcing re-login.
      return await _readCachedUser();
    } catch (_) {
      return await _readCachedUser();
    }
  }

  /// Update the FCM push token on the server.
  Future<void> updateFcmToken(String token) async {
    await _datasource.updateFcmToken(token);
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────────

  String _extractDioError(DioException e) {
    // Prefer a human message the server sent.
    if (e.response?.data is Map) {
      final data = e.response!.data as Map;
      if (data['message'] is String) return data['message'] as String;
      if (data['error'] is String) return data['error'] as String;
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'Pezvo is taking longer to respond. Please try again.';
      case DioExceptionType.connectionError:
        return 'Unable to reach Pezvo. Check your connection and try again.';
      case DioExceptionType.badResponse:
        // Map status codes to friendly copy. NEVER return e.message here — for a
        // bad-status response Dio's message is a verbose internal dump.
        final code = e.response?.statusCode ?? 0;
        if (code == 401) {
          return 'Your session has expired. Please sign in again.';
        }
        if (code == 403) return 'You don\'t have permission to do that.';
        if (code == 404) return 'We couldn\'t find that. Please try again.';
        if (code == 429) {
          return 'Too many attempts. Please wait a moment and try again.';
        }
        if (code >= 500) {
          return 'Our servers are having a moment. Please try again shortly.';
        }
        return 'Something went wrong. Please try again.';
      default:
        return 'Something went wrong. Please try again.';
    }
  }
}

// ─── Exception ───────────────────────────────────────────────────────────────

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => 'AuthException: $message';
}

// ─── Providers ────────────────────────────────────────────────────────────────

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final datasource = ref.watch(authRemoteDatasourceProvider);
  return AuthRepository(datasource, tokenStorage);
});
