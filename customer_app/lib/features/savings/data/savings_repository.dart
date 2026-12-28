import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_response.dart';
import '../../../core/network/dio_client.dart';
import '../domain/models/savings_model.dart';

class SavingsRepository {
  final Dio _dio;

  SavingsRepository(this._dio);

  Future<ApiResponse<SavingsModel>> getSavings() async {
    try {
      final response = await _dio.get(ApiConstants.savings);

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final savingsData = data['data'] as Map<String, dynamic>? ?? data;
        return ApiResponse(
          success: true,
          data: SavingsModel.fromJson(savingsData),
        );
      }

      return ApiResponse(success: false, message: 'Failed to load savings');
    } on DioException catch (e) {
      return ApiResponse(success: false, message: e.message ?? 'Network error');
    } catch (e) {
      return ApiResponse(success: false, message: 'Unexpected error: $e');
    }
  }
}

final savingsRepositoryProvider = Provider<SavingsRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return SavingsRepository(dio);
});
