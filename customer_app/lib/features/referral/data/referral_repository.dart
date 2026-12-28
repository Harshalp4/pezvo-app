import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_response.dart';
import '../../../core/network/dio_client.dart';
import '../domain/models/referral_model.dart';

/// Codes are 8 upper-case letters/digits; people paste them with spaces or
/// type them in lower case.
String normalizeReferralCode(String code) =>
    code.replaceAll(RegExp(r'\s'), '').toUpperCase();

/// The reason to show for a refused code: the validator's own words
/// ("Referral code must be 8 characters") rather than "Validation failed".
String? referralErrorMessage(Object? body) {
  if (body is! Map) return null;
  final errors = body['errors'];
  if (errors is List && errors.isNotEmpty && errors.first is String) {
    return errors.first as String;
  }
  return body['message'] as String?;
}

/// The referrer's name when the apply response carries one (newer servers
/// may send `data.referrerName`). Null otherwise.
String? referrerNameFrom(Object? body) {
  if (body is! Map) return null;
  final data = body['data'];
  if (data is Map) {
    final n = (data['referrerName'] as String?)?.trim();
    if (n != null && n.isNotEmpty) return n.split(RegExp(r'\s+')).first;
  }
  return null;
}

class ReferralRepository {
  final Dio _dio;

  ReferralRepository(this._dio);

  /// Referrer's first name from the last successful [applyCode], if the
  /// server sent it.
  String? lastReferrerName;

  /// GET /api/referrals/friends. Null when the server doesn't have it (older
  /// API) or on error: callers fall back to /history.
  Future<ReferralFriendsModel?> getFriends() async {
    try {
      final response = await _dio.get(ApiConstants.referralFriends);
      final body = response.data;
      if (response.statusCode == 200 && body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          return ReferralFriendsModel.fromJson(data);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<ApiResponse<ReferralStats>> getMyCode() async {
    try {
      final response = await _dio.get(ApiConstants.referralCode);

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final statsData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse(
          success: true,
          data: ReferralStats.fromJson(statsData),
        );
      }

      return ApiResponse(
        success: false,
        message: 'Failed to load referral code',
      );
    } on DioException catch (e) {
      return ApiResponse(success: false, message: e.message ?? 'Network error');
    } catch (e) {
      return ApiResponse(success: false, message: 'Unexpected error: $e');
    }
  }

  Future<ApiResponse<String>> applyCode(String code) async {
    try {
      final response = await _dio.post(
        ApiConstants.referralApply,
        // The API binds ApplyReferralRequest.ReferralCode; codes are stored
        // upper-case, so send what the friend typed cleaned up.
        data: {'referralCode': normalizeReferralCode(code)},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        lastReferrerName = referrerNameFrom(data);
        final message =
            data['message'] as String? ?? 'Referral code applied successfully';
        return ApiResponse(success: true, data: message);
      }

      return ApiResponse(
        success: false,
        message: 'Failed to apply referral code',
      );
    } on DioException catch (e) {
      return ApiResponse(
        success: false,
        message:
            referralErrorMessage(e.response?.data) ??
            e.message ??
            'Network error',
      );
    } catch (e) {
      return ApiResponse(success: false, message: 'Unexpected error: $e');
    }
  }

  Future<ApiResponse<List<ReferralHistory>>> getHistory() async {
    try {
      final response = await _dio.get(ApiConstants.referralHistory);

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final List<dynamic> rawList =
            data['data'] as List<dynamic>? ??
            data['history'] as List<dynamic>? ??
            [];

        final history =
            rawList
                .whereType<Map<String, dynamic>>()
                .map(ReferralHistory.fromJson)
                .toList();

        return ApiResponse(success: true, data: history);
      }

      return ApiResponse(
        success: false,
        message: 'Failed to load referral history',
        data: [],
      );
    } on DioException catch (e) {
      return ApiResponse(
        success: false,
        message: e.message ?? 'Network error',
        data: [],
      );
    } catch (e) {
      return ApiResponse(
        success: false,
        message: 'Unexpected error: $e',
        data: [],
      );
    }
  }
}

final referralRepositoryProvider = Provider<ReferralRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return ReferralRepository(dio);
});
