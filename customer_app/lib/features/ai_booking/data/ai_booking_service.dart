import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../domain/models/ai_models.dart';

/// Talks to the server-side AI endpoints. The Anthropic key lives only on the
/// server — this client just sends text/photos and receives structured results.
/// Every method is defensive: it never throws to the UI.
class AiBookingService {
  final Dio _dio;

  AiBookingService({required Dio dio}) : _dio = dio;

  /// Is the AI assistant switched on (feature flag + key configured)?
  Future<bool> isEnabled() async {
    try {
      final res = await _dio.get(ApiConstants.aiEnabled);
      final data = res.data;
      if (data is Map && data['data'] is Map) {
        return (data['data']['enabled'] as bool?) ?? false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Parse a natural-language / voice booking sentence.
  Future<ParseBookingResult> parseBooking(String text) async {
    try {
      final res = await _dio.post(
        ApiConstants.aiParseBooking,
        data: {'text': text},
      );
      final data = res.data;
      if (data is Map && data['data'] is Map) {
        return ParseBookingResult.fromJson(
          Map<String, dynamic>.from(data['data'] as Map),
        );
      }
      return const ParseBookingResult(
        understood: false,
        reply: 'Something went wrong — please try again.',
      );
    } catch (_) {
      return const ParseBookingResult(
        understood: false,
        reply:
            'I couldn\'t reach the assistant. Check your connection and retry.',
      );
    }
  }

  /// Vision: identify garments ("count") or read a care label / stain ("care").
  Future<ParseImageResult> parseImage({
    required String imageBase64,
    required String mode, // "count" | "care"
    String mediaType = 'image/jpeg',
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.aiParseImage,
        data: {
          'imageBase64': imageBase64,
          'mediaType': mediaType,
          'mode': mode,
        },
      );
      final data = res.data;
      if (data is Map && data['data'] is Map) {
        return ParseImageResult.fromJson(
          Map<String, dynamic>.from(data['data'] as Map),
        );
      }
      return const ParseImageResult(
        kind: 'count',
        reply: 'Something went wrong reading that photo.',
      );
    } catch (_) {
      return const ParseImageResult(
        kind: 'count',
        reply: 'I couldn\'t read that photo — check your connection and retry.',
      );
    }
  }
}
