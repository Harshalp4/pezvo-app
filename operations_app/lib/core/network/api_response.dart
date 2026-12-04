import 'package:dio/dio.dart';

class ApiResponse<T> {
  final bool success;
  final String message;
  final T? data;

  /// HTTP status when the failure came from the server (e.g. 401/403). Null for
  /// network/timeout errors so callers can tell "session invalid" apart from
  /// "couldn't reach the server" — the latter must NOT clear the session.
  final int? statusCode;

  /// True when the failure was a connectivity/timeout error rather than an
  /// HTTP response from the backend.
  final bool isNetworkError;

  ApiResponse({
    required this.success,
    required this.message,
    this.data,
    this.statusCode,
    this.isNetworkError = false,
  });

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic json)? fromJsonT,
  ) {
    return ApiResponse<T>(
      success: json['success'] as bool? ?? false,
      message: json['message'] as String? ?? '',
      data: json['data'] != null && fromJsonT != null
          ? fromJsonT(json['data'])
          : json['data'] as T?,
    );
  }

  bool get isSuccess => success;
  bool get isError => !success;
}

/// Extracts the backend's user-facing failure message from an error thrown by
/// Dio. Backend business failures are HTTP 400 with body
/// `{success:false, message:"..."}`; a 401 means the session expired. Falls
/// back to [fallback] for network/timeout errors that carry no response body.
String apiErrorMessage(Object error, {String fallback = 'Something went wrong'}) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final msg = data['message'];
      if (msg is String && msg.isNotEmpty) return msg;
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Connection timed out. Please try again.';
      case DioExceptionType.connectionError:
        return 'No internet connection.';
      default:
        break;
    }
    if (error.response?.statusCode == 401) {
      return 'Your session has expired. Please log in again.';
    }
  }
  return fallback;
}
