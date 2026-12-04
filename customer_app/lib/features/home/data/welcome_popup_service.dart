import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../domain/models/welcome_popup_data.dart';

/// Talks to the authenticated welcome-popup endpoints.
///
/// Both methods are defensive: [fetch] returns `null` (never throws) when the
/// popup should not be shown or when anything goes wrong, and [ack] is
/// fire-and-forget. The UI can call these without any try/catch of its own.
class WelcomePopupService {
  final Dio _dio;

  WelcomePopupService({required Dio dio}) : _dio = dio;

  /// Fetches the current welcome-popup payload.
  ///
  /// Returns the parsed [WelcomePopupData] only when `show == true`; returns
  /// `null` when the popup is disabled, the response is malformed, or any
  /// network/parse error occurs. This method must never throw to the UI.
  Future<WelcomePopupData?> fetch() async {
    try {
      final response = await _dio.get(ApiConstants.welcomePopup);
      if (response.statusCode != 200 || response.data == null) return null;

      final body = response.data;
      if (body is! Map<String, dynamic>) return null;

      final raw = body['data'];
      if (raw is! Map<String, dynamic>) return null;

      final data = WelcomePopupData.fromJson(raw);
      return data.show ? data : null;
    } catch (_) {
      // Swallow everything — a failed popup fetch must never disrupt home.
      return null;
    }
  }

  /// Acknowledges that the popup was shown so it is not shown again beyond the
  /// configured frequency. Best-effort: failures are ignored.
  Future<void> ack() async {
    try {
      await _dio.post(ApiConstants.welcomePopupAck);
    } catch (_) {
      // Fire-and-forget.
    }
  }
}
