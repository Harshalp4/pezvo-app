import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// Facility garment-tracking API. Every call is authenticated (dio carries
/// the staff token); knowing a tag code alone grants nothing.
class GarmentRepository {
  final Dio _dio;
  GarmentRepository(this._dio);

  static final _rng = Random.secure();

  /// A fresh key per user action. Retries of the SAME action reuse it, so the
  /// server records the event once even if the first response was lost.
  static String newIdempotencyKey() =>
      List.generate(20, (_) => _rng.nextInt(36).toRadixString(36)).join();

  Map<String, dynamic> _data(Response r) =>
      r.data['data'] as Map<String, dynamic>;

  Future<GarmentOrder> getOrder(String orderId) async => GarmentOrder.fromJson(
    _data(await _dio.get('/api/facility/orders/$orderId/garments')),
  );

  Future<GarmentOrder> recordCount(
    String orderId,
    Map<String, int> received, {
    String? note,
  }) async => GarmentOrder.fromJson(
    _data(
      await _dio.post(
        '/api/facility/orders/$orderId/garments/count',
        data: {
          'lines': received.entries
              .map((e) => {'orderItemId': e.key, 'received': e.value})
              .toList(),
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    ),
  );

  Future<GarmentOrder> resolveDiscrepancy(
    String id,
    String resolution,
    String note,
  ) async => GarmentOrder.fromJson(
    _data(
      await _dio.post(
        '/api/facility/garments/discrepancies/$id/resolve',
        data: {'resolution': resolution, 'note': note},
      ),
    ),
  );

  Future<GarmentOrder> generate(String orderId) async => GarmentOrder.fromJson(
    _data(await _dio.post('/api/facility/orders/$orderId/garments/generate')),
  );

  Future<PieceDetail> getPiece(String pieceId) async => PieceDetail.fromJson(
    _data(await _dio.get('/api/facility/garments/$pieceId')),
  );

  Future<PieceModel> updatePiece(
    String pieceId, {
    String? description,
    String? colour,
    String? careNotes,
    String? conditionNotes,
  }) async => PieceModel.fromJson(
    _data(
      await _dio.patch(
        '/api/facility/garments/$pieceId',
        data: {
          'description': description,
          'colour': colour,
          'careNotes': careNotes,
          'conditionNotes': conditionNotes,
        },
      ),
    ),
  );

  Future<PieceModel> addComponent(String pieceId, String label) async =>
      PieceModel.fromJson(
        _data(
          await _dio.post(
            '/api/facility/garments/$pieceId/components',
            data: {'label': label},
          ),
        ),
      );

  Future<PieceModel> voidPiece(String pieceId, String reason) async =>
      PieceModel.fromJson(
        _data(
          await _dio.post(
            '/api/facility/garments/$pieceId/void',
            data: {'reason': reason},
          ),
        ),
      );

  Future<PieceModel> addPhoto(String pieceId, XFile photo) async {
    final form = FormData.fromMap({
      'photo': await MultipartFile.fromFile(
        photo.path,
        filename: photo.name,
        contentType: DioMediaType('image', 'jpeg'),
      ),
    });
    return PieceModel.fromJson(
      _data(
        await _dio.post('/api/facility/garments/$pieceId/photos', data: form),
      ),
    );
  }

  /// Report what happened after handing labels to a printer / preview.
  /// "submitted" is not proof a label exists — only a scan verifies it.
  Future<List<PieceModel>> recordPrint({
    required List<String> pieceIds,
    required bool submitted,
    required String adapter,
    required String idempotencyKey,
    String? reason,
    String? error,
  }) async {
    final r = await _dio.post(
      '/api/facility/garments/print',
      data: {
        'pieceIds': pieceIds,
        'outcome': submitted ? 'submitted' : 'failed',
        'adapter': adapter,
        'reason': ?reason,
        'error': ?error,
      },
      options: Options(headers: {'Idempotency-Key': idempotencyKey}),
    );
    return (r.data['data'] as List<dynamic>)
        .map((e) => PieceModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<VerifyResult> verifyTag(
    String orderId,
    String code, {
    required String idempotencyKey,
  }) async => VerifyResult.fromJson(
    _data(
      await _dio.post(
        '/api/facility/orders/$orderId/garments/verify-tag',
        data: {
          'code': code,
          'clientAt': DateTime.now().toUtc().toIso8601String(),
        },
        options: Options(headers: {'Idempotency-Key': idempotencyKey}),
      ),
    ),
  );

  Future<GarmentOrder> release(String orderId) async => GarmentOrder.fromJson(
    _data(await _dio.post('/api/facility/orders/$orderId/garments/release')),
  );

  /// Pack check before "Ready": which tags are already scanned into the bag.
  Future<CheckList> getPackList(String orderId) async => CheckList.fromJson(
    _data(await _dio.get('/api/facility/orders/$orderId/garments/pack')),
  );

  /// Scan one tag into the bag. Always 200 with an outcome.
  Future<CheckScanResult> packScan(String orderId, String code) async =>
      CheckScanResult.fromJson(
        _data(
          await _dio.post(
            '/api/facility/orders/$orderId/garments/pack-scan',
            data: {'code': code},
          ),
        ),
      );

  /// Tagging mode: off | optional | required.
  Future<String> getMode() async {
    final r = await _dio.get('/api/facility/garments/mode');
    final m = (_data(r)['mode'] as String? ?? 'off').toLowerCase();
    return m == 'optional' || m == 'required' ? m : 'off';
  }

  Future<ScanResult> scan(String code) async => ScanResult.fromJson(
    _data(await _dio.post('/api/facility/scan', data: {'code': code})),
  );
}

final garmentRepositoryProvider = Provider<GarmentRepository>(
  (ref) => GarmentRepository(ref.watch(dioProvider)),
);

final garmentOrderProvider = FutureProvider.autoDispose
    .family<GarmentOrder, String>(
      (ref, orderId) => ref.watch(garmentRepositoryProvider).getOrder(orderId),
    );

final pieceDetailProvider = FutureProvider.autoDispose
    .family<PieceDetail, String>(
      (ref, pieceId) => ref.watch(garmentRepositoryProvider).getPiece(pieceId),
    );

/// Tagging mode for the shop board. 'off' if it can't be read, so the board
/// never offers an action the server would refuse.
final garmentModeProvider = FutureProvider.autoDispose<String>((ref) async {
  try {
    return await ref.watch(garmentRepositoryProvider).getMode();
  } catch (_) {
    return 'off';
  }
});
