import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';

class AuthRemoteDatasource {
  final Dio _dio;

  AuthRemoteDatasource(this._dio);

  /// POST /api/auth/send-otp
  /// Triggers an SMS OTP to the given phone number.
  Future<void> sendOtp(String phone) async {
    await _dio.post(ApiConstants.sendOtp, data: {'phone': phone});
  }

  /// POST /api/auth/login
  /// Verifies phone + OTP, returns JWT + user.
  Future<AuthResponse> loginWithOtp(
    String phone,
    String otp, {
    String? fcmToken,
    String? name,
    String? email,
  }) async {
    final body = <String, dynamic>{
      'phone': phone,
      'otp': otp,
      if (fcmToken != null) 'fcmToken': fcmToken,
      if (name != null) 'name': name,
      if (email != null) 'email': email,
    };

    final response = await _dio.post(ApiConstants.login, data: body);

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return AuthResponse.fromJson(payload);
  }

  /// POST /api/auth/email/send-otp
  /// Triggers an email OTP to the given email address.
  Future<void> sendEmailOtp(String email) async {
    await _dio.post(ApiConstants.emailSendOtp, data: {'email': email});
  }

  /// POST /api/auth/email/verify
  /// Verifies email + OTP, returns JWT + user.
  Future<AuthResponse> verifyEmailOtp(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'otp': otp,
      if (fcmToken != null) 'fcmToken': fcmToken,
    };

    final response = await _dio.post(ApiConstants.emailVerifyOtp, data: body);

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return AuthResponse.fromJson(payload);
  }

  /// POST /api/auth/google
  /// Verifies a Google ID token, returns JWT + user.
  Future<AuthResponse> googleLogin(String idToken, {String? fcmToken}) async {
    final body = <String, dynamic>{
      'idToken': idToken,
      if (fcmToken != null) 'fcmToken': fcmToken,
    };

    final response = await _dio.post(ApiConstants.googleLogin, data: body);

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return AuthResponse.fromJson(payload);
  }

  /// POST /api/auth/apple
  /// Verifies an Apple identity token, returns JWT + user.
  Future<AuthResponse> appleLogin(
    String identityToken, {
    String? fcmToken,
    String? givenName,
    String? familyName,
  }) async {
    final body = <String, dynamic>{
      'identityToken': identityToken,
      if (fcmToken != null) 'fcmToken': fcmToken,
      if (givenName != null && givenName.isNotEmpty) 'givenName': givenName,
      if (familyName != null && familyName.isNotEmpty) 'familyName': familyName,
    };

    final response = await _dio.post(ApiConstants.appleLogin, data: body);

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return AuthResponse.fromJson(payload);
  }

  /// POST /api/auth/refresh
  Future<AuthResponse> refreshToken(String refreshToken) async {
    final response = await _dio.post(
      ApiConstants.refresh,
      data: {'refreshToken': refreshToken},
    );

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return AuthResponse.fromJson(payload);
  }

  /// GET /api/users/me
  Future<UserModel> getProfile() async {
    final response = await _dio.get(ApiConstants.me);
    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return UserModel.fromJson(payload);
  }

  /// PUT /api/users/me
  Future<UserModel> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? gender,
    String? dateOfBirth,
  }) async {
    final body = <String, dynamic>{
      if (name != null) 'name': name,
      if (email != null) 'email': email,
      if (phone != null) 'phone': phone,
      if (gender != null) 'gender': gender,
      if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
    };

    final response = await _dio.put(ApiConstants.me, data: body);

    final raw = response.data as Map<String, dynamic>;
    final payload =
        raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
    return UserModel.fromJson(payload);
  }

  /// PATCH /api/users/me/fcm-token
  Future<void> updateFcmToken(String token) async {
    await _dio.patch(ApiConstants.fcmToken, data: {'token': token});
  }
}

final authRemoteDatasourceProvider = Provider<AuthRemoteDatasource>((ref) {
  final dio = ref.watch(dioProvider);
  return AuthRemoteDatasource(dio);
});
