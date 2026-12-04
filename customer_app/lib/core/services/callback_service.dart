import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/api_constants.dart';
import 'install_attribution.dart';
import '../network/dio_client.dart';

/// Creates a genuine callback request; passive launches are not enquiries.
/// Name/phone come from the JWT server-side; we only send the source (+ notes).
/// Fire-and-forget: never throws to the caller.
class CallbackService {
  final Dio _dio;
  CallbackService(this._dio);

  Future<bool> request({required String source, String? notes}) async {
    try {
      final campaign = await InstallAttribution.campaign();
      await _dio.post(
        ApiConstants.appCallback,
        data: {
          'source': source,
          if (campaign.isNotEmpty) 'utm': campaign,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

final callbackServiceProvider = Provider<CallbackService>((ref) {
  return CallbackService(ref.watch(dioProvider));
});
