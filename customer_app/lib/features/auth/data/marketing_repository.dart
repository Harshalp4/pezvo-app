import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/dio_client.dart';
import '../domain/models/heard_from.dart';

/// "How did you hear about Pezvo?" — options + saving the answer once.
class MarketingRepository {
  MarketingRepository(this._dio);
  final Dio _dio;

  static const _doneKey = 'heard_from_done_v1';

  /// Null when the question should not be shown (already asked, offline…).
  Future<HeardFromOptions?> loadIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_doneKey) == true) return null;
      final res = await _dio
          .get('/api/marketing/heard-from')
          .timeout(const Duration(seconds: 10));
      final data = (res.data is Map ? res.data['data'] : null);
      if (data is! Map) return null;
      final options = HeardFromOptions.fromJson(data.cast<String, dynamic>());
      if (options.alreadyAsked) {
        await prefs.setBool(_doneKey, true);
        return null;
      }
      return options;
    } catch (_) {
      return null;
    }
  }

  /// Saves the answer (or a skip when [selection] is null). Never throws.
  Future<bool> save(HeardFromSelection? selection) async {
    try {
      await _dio
          .post(
            '/api/users/me/heard-from',
            data:
                selection == null || !selection.hasAnswer
                    ? HeardFromSelection.skipRequest()
                    : selection.toRequest(),
          )
          .timeout(const Duration(seconds: 10));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_doneKey, true);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final marketingRepositoryProvider = Provider<MarketingRepository>(
  (ref) => MarketingRepository(ref.watch(dioProvider)),
);
