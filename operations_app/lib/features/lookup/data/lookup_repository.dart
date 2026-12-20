import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/features/lookup/domain/lookup_models.dart';

/// Scan lookup API. Riders use their own route (only orders they have a job
/// on); shop staff, operators and admins use the facility route.
class LookupRepository {
  final Dio _dio;
  LookupRepository(this._dio);

  static String pathFor({required bool rider}) =>
      rider ? '/api/riders/me/lookup' : '/api/facility/lookup';

  Future<LookupResult> lookup(String code, {required bool rider}) async {
    final r = await _dio.post(pathFor(rider: rider), data: {'code': code});
    final data = r.data is Map ? (r.data as Map)['data'] : null;
    if (data is! Map) {
      return const LookupResult(
        outcome: 'not_found',
        message: 'No order or garment has this code.',
      );
    }
    return LookupResult.fromJson(Map<String, dynamic>.from(data));
  }
}

final lookupRepositoryProvider = Provider<LookupRepository>(
  (ref) => LookupRepository(ref.watch(dioProvider)),
);
