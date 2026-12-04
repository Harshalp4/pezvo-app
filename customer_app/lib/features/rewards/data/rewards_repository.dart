import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_response.dart';
import '../domain/models/rewards_models.dart';

class RewardsRepository {
  final Dio _dio;

  RewardsRepository({required Dio dio}) : _dio = dio;

  Future<ApiResponse<RewardsHubModel>> getRewardsHub() async {
    try {
      final response = await _dio.get(ApiConstants.rewardsHub);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final hubData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(RewardsHubModel.fromJson(hubData));
      }
      return ApiResponse.error(
        'Failed to fetch rewards hub',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<SpinStatusModel>> getSpinStatus() async {
    try {
      final response = await _dio.get(ApiConstants.spinStatus);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final statusData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(SpinStatusModel.fromJson(statusData));
      }
      return ApiResponse.error(
        'Failed to fetch spin status',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<SpinResultModel>> spin() async {
    try {
      final response = await _dio.post(ApiConstants.spin);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final resultData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(SpinResultModel.fromJson(resultData));
      }
      final msg =
          (response.data as Map<String, dynamic>?)?['message'] as String? ??
          'Spin failed';
      return ApiResponse.error(msg, statusCode: response.statusCode);
    } on DioException catch (e) {
      final msg =
          (e.response?.data as Map<String, dynamic>?)?['message'] as String? ??
          e.message ??
          'Network error';
      return ApiResponse.error(msg, statusCode: e.response?.statusCode);
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<List<ScratchCardModel>>> getScratchCards() async {
    try {
      final response = await _dio.get(ApiConstants.scratchCards);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final list = data['data'] as List<dynamic>? ?? [];
        final cards =
            list
                .map(
                  (e) => ScratchCardModel.fromJson(e as Map<String, dynamic>),
                )
                .toList();
        return ApiResponse.success(cards);
      }
      return ApiResponse.error(
        'Failed to fetch scratch cards',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<ScratchRevealModel>> revealScratchCard(
    String cardId,
  ) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.scratchCards}/$cardId/reveal',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final resultData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(ScratchRevealModel.fromJson(resultData));
      }
      return ApiResponse.error(
        'Failed to reveal scratch card',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      final msg =
          (e.response?.data as Map<String, dynamic>?)?['message'] as String? ??
          e.message ??
          'Network error';
      return ApiResponse.error(msg, statusCode: e.response?.statusCode);
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<StreakModel>> getStreak() async {
    try {
      final response = await _dio.get(ApiConstants.streak);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final streakData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(StreakModel.fromJson(streakData));
      }
      return ApiResponse.error(
        'Failed to fetch streak',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<CheckInResultModel>> checkIn() async {
    try {
      final response = await _dio.post(ApiConstants.streakCheckIn);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final resultData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(CheckInResultModel.fromJson(resultData));
      }
      final msg =
          (response.data as Map<String, dynamic>?)?['message'] as String? ??
          'Check-in failed';
      return ApiResponse.error(msg, statusCode: response.statusCode);
    } on DioException catch (e) {
      final msg =
          (e.response?.data as Map<String, dynamic>?)?['message'] as String? ??
          e.message ??
          'Network error';
      return ApiResponse.error(msg, statusCode: e.response?.statusCode);
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<GameStatusModel>> getGameStatus(String gameType) async {
    try {
      final response = await _dio.get(
        '${ApiConstants.gamesBase}/$gameType/status',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final d = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(GameStatusModel.fromJson(d));
      }
      return ApiResponse.error(
        'Failed to fetch game status',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<GamePlayResultModel>> playGame(
    String gameType,
    int score,
  ) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.gamesBase}/$gameType/play',
        data: {'score': score},
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final d = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse.success(GamePlayResultModel.fromJson(d));
      }
      final msg =
          (response.data as Map<String, dynamic>?)?['message'] as String? ??
          'Could not submit score';
      return ApiResponse.error(msg, statusCode: response.statusCode);
    } on DioException catch (e) {
      final msg =
          (e.response?.data as Map<String, dynamic>?)?['message'] as String? ??
          e.message ??
          'Network error';
      return ApiResponse.error(msg, statusCode: e.response?.statusCode);
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }

  Future<ApiResponse<List<CouponModel>>> getActiveCoupons() async {
    try {
      final response = await _dio.get(ApiConstants.coupons);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final list = data['data'] as List<dynamic>? ?? [];
        final coupons =
            list
                .map((e) => CouponModel.fromJson(e as Map<String, dynamic>))
                .toList();
        return ApiResponse.success(coupons);
      }
      return ApiResponse.error(
        'Failed to fetch coupons',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      return ApiResponse.error(
        e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse.error('Unexpected error: $e');
    }
  }
}
