import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/rider/domain/models/earnings_model.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

class RiderRepository {
  final Dio _dio;

  RiderRepository(this._dio);

  Future<RiderJobsResponse> getJobs({String? date, String? search}) async {
    final qp = <String, dynamic>{};
    if (date != null && date.isNotEmpty) qp['date'] = date;
    if (search != null && search.isNotEmpty) qp['search'] = search;
    final response = await _dio.get(
      '/api/riders/me/jobs',
      queryParameters: qp.isEmpty ? null : qp,
    );
    final data = response.data['data'] as Map<String, dynamic>;
    return RiderJobsResponse.fromJson(data);
  }

  /// Completed assignments for the rider history tab.
  /// Backed by GET /api/riders/me/jobs/history.
  Future<RiderJobsResponse> getJobHistory({
    int limit = 50,
    int offset = 0,
    String? type, // "Pickup" | "Delivery"
  }) async {
    final response = await _dio.get(
      '/api/riders/me/jobs/history',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if (type != null) 'type': type,
      },
    );
    final data = response.data['data'] as Map<String, dynamic>;
    return RiderJobsResponse.fromJson(data);
  }

  Future<AssignmentModel> getJobDetail(String assignmentId) async {
    final response = await _dio.get('/api/riders/me/job/$assignmentId');
    final data = response.data['data'] as Map<String, dynamic>;
    final assignment = data['assignment'] as Map<String, dynamic>;
    return AssignmentModel.fromJson(assignment);
  }

  Future<void> updateAvailability(bool isAvailable) async {
    await _dio.patch(
      '/api/riders/me/availability',
      data: {'isAvailable': isAvailable},
    );
  }

  /// Reads the rider's current availability so the dashboard toggle can be
  /// hydrated on launch instead of defaulting to Offline. Returns null if the
  /// backend doesn't surface the flag (older API), letting the caller keep the
  /// existing state. Tolerant of both `/users/me` and a rider payload shape.
  Future<bool?> getAvailability() async {
    final response = await _dio.get('/api/users/me');
    final body = response.data;
    if (body is Map<String, dynamic> && body['data'] is Map<String, dynamic>) {
      final data = body['data'] as Map<String, dynamic>;
      final value = data['isAvailable'] ?? data['isOnline'];
      if (value is bool) return value;
    }
    return null;
  }

  Future<void> updateLocation(double lat, double lng) async {
    await _dio.patch(
      '/api/riders/me/location',
      data: {'latitude': lat, 'longitude': lng},
    );
  }

  Future<void> markArrived(String assignmentId) async {
    await _dio.patch('/api/riders/me/job/$assignmentId/arrived');
  }

  /// Submit items collected at pickup. Replaces the order's item list and
  /// recalculates the bill server-side. Used for "skip count" orders where
  /// the customer left the count to the rider.
  ///
  /// [careLevel] is the care level switched to at the door; omit it to keep
  /// the level the customer booked (lines may carry their own `careLevel`).
  Future<void> submitItems(
    String assignmentId,
    List<Map<String, dynamic>> items, {
    String? careLevel,
  }) async {
    await _dio.patch(
      '/api/riders/me/job/$assignmentId/items',
      data: {'items': items, 'careLevel': ?careLevel},
    );
  }

  /// Fetches the public service catalog so the rider can pick service +
  /// garment type when adding items at pickup. Cached server-side for 1h.
  Future<List<Map<String, dynamic>>> getServices() async {
    final response = await _dio.get('/api/services');
    final data = response.data['data'] as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  /// Operator creates a walk-in / counter order for a customer who dropped
  /// items at the shop. Returns the created order detail.
  Future<Map<String, dynamic>> createCounterOrder(Map<String, dynamic> payload) async {
    final response = await _dio.post('/api/riders/me/counter-order', data: payload);
    return response.data['data'] as Map<String, dynamic>;
  }

  Future<List<String>> uploadPhotos(
      String assignmentId, List<File> files) async {
    final formData = FormData();
    for (final file in files) {
      formData.files.add(
        MapEntry(
          'photos',
          await MultipartFile.fromFile(
            file.path,
            filename: file.path.split('/').last,
          ),
        ),
      );
    }
    final response = await _dio.post(
      '/api/riders/me/job/$assignmentId/photos',
      data: formData,
    );
    final data = response.data['data'];
    if (data is List) {
      return data.map((e) => e.toString()).toList();
    }
    return [];
  }

  Future<void> confirmPickup({
    required String assignmentId,
    String otp = '',
    required int count,
    String? notes,
  }) async {
    await _dio.patch(
      '/api/riders/me/job/$assignmentId/confirm-pickup',
      data: {
        // Pickup no longer requires a customer OTP (kept for backwards compat).
        if (otp.isNotEmpty) 'otp': otp,
        'count': count,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
  }

  Future<void> confirmDelivery({
    required String assignmentId,
    required String otp,
    String? notes,
  }) async {
    await _dio.patch(
      '/api/riders/me/job/$assignmentId/confirm-delivery',
      data: {
        'otp': otp,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
  }

  /// GET /api/riders/me/job/{id}/garments — handover check list. `mode` is
  /// the handover setting (off / optional / required).
  Future<CheckList> getHandoverList(String assignmentId) async {
    final response = await _dio.get('/api/riders/me/job/$assignmentId/garments');
    return CheckList.fromJson(response.data['data'] as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{id}/garments/scan — scan one tag at the door.
  Future<CheckScanResult> handoverScan(String assignmentId, String code) async {
    final response = await _dio.post(
      '/api/riders/me/job/$assignmentId/garments/scan',
      data: {'code': code},
    );
    return CheckScanResult.fromJson(
        response.data['data'] as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{id}/garments/{pieceId}/manual — hand over
  /// one garment without a scan (tag unreadable…). Reason required.
  Future<CheckScanResult> handoverManual(
    String assignmentId,
    String pieceId,
    String reason,
  ) async {
    final response = await _dio.post(
      '/api/riders/me/job/$assignmentId/garments/$pieceId/manual',
      data: {'reason': reason},
    );
    return CheckScanResult.fromJson(
        response.data['data'] as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{id}/garments/{pieceId}/missing — the garment
  /// is not in the bag. Held back; the delivery can go on without it.
  Future<CheckScanResult> handoverMissing(
    String assignmentId,
    String pieceId, {
    required String reason,
    String? note,
  }) async {
    final response = await _dio.post(
      '/api/riders/me/job/$assignmentId/garments/$pieceId/missing',
      data: {
        'reason': reason,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return CheckScanResult.fromJson(
        response.data['data'] as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{id}/collect-payment — records a manual
  /// cash/UPI payment at pickup or delivery (interim until Razorpay).
  /// [method] is "Cash" or "Upi".
  Future<void> collectPayment({
    required String assignmentId,
    required String method,
  }) async {
    await _dio.post(
      '/api/riders/me/job/$assignmentId/collect-payment',
      data: {'method': method},
    );
  }

  /// GET /api/config — returns the public app config. Used to read the
  /// merchant UPI VPA + payee name so the rider can show a pay-by-QR.
  Future<Map<String, String>> getConfig() async {
    final response = await _dio.get('/api/config');
    final body = response.data;
    if (body is Map<String, dynamic> && body['data'] is Map<String, dynamic>) {
      return (body['data'] as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, v?.toString() ?? ''));
    }
    return {};
  }

  Future<void> uploadShoePhotos(
      String assignmentId, String shoeItemId, List<File> files) async {
    final formData = FormData();
    for (final file in files) {
      formData.files.add(
        MapEntry(
          'photos',
          await MultipartFile.fromFile(
            file.path,
            filename: file.path.split('/').last,
          ),
        ),
      );
    }
    await _dio.post(
      '/api/riders/me/job/$assignmentId/shoe-photos',
      data: formData,
      queryParameters: {'shoeItemId': shoeItemId},
    );
  }

  // ===== Offer flow (wireframe screens 5/6/15) =====

  /// GET /api/riders/me/current-offer — returns the rider's active offered
  /// assignment, or null if there is none.
  Future<AssignmentModel?> getCurrentOffer() async {
    final response = await _dio.get('/api/riders/me/current-offer');
    final data = response.data['data'];
    if (data == null) return null;
    final assignment = data['assignment'];
    if (assignment == null) return null;
    return AssignmentModel.fromJson(assignment as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{assignmentId}/accept
  /// On success returns the accepted assignment id. On 409 the server returns
  /// a code (`offer_not_available` / `offer_expired` / `offer_lost`) that the
  /// caller surfaces as the "Job Locked" screen.
  Future<String> acceptAssignment(String assignmentId) async {
    final response =
        await _dio.post('/api/riders/me/job/$assignmentId/accept');
    final data = response.data['data'] as Map<String, dynamic>;
    return data['assignmentId'] as String;
  }

  /// POST /api/riders/me/job/{assignmentId}/decline
  Future<void> declineAssignment(String assignmentId) async {
    await _dio.post('/api/riders/me/job/$assignmentId/decline');
  }

  /// POST /api/riders/me/job/{assignmentId}/start-drop
  /// Rider-side half of the two-sided drop-off handshake. Backend generates
  /// (or reuses) a 4-digit OTP with a 5-minute TTL that the rider shows to
  /// facility staff; staff enters it in the facility app to confirm receipt.
  Future<DropOtpModel> startDrop(String assignmentId) async {
    final response =
        await _dio.post('/api/riders/me/job/$assignmentId/start-drop');
    final data = response.data['data'] as Map<String, dynamic>;
    return DropOtpModel.fromJson(data);
  }

  /// GET /api/facility/nearest?lat&lng — returns the nearest active facility
  /// store, used to render the "Drop at facility" screen card.
  Future<NearestFacilityModel> getNearestFacility({double? lat, double? lng}) async {
    final response = await _dio.get(
      '/api/facility/nearest',
      queryParameters: {
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      },
    );
    final data = response.data['data'] as Map<String, dynamic>;
    return NearestFacilityModel.fromJson(data);
  }

  Future<EarningsResponse> getEarnings(String period) async {
    final response =
        await _dio.get('/api/riders/me/earnings', queryParameters: {
      'period': period,
    });
    final data = response.data['data'] as Map<String, dynamic>;
    return EarningsResponse.fromJson(data);
  }

  /// GET /api/riders/me/today-summary — today's pickups / deliveries done and
  /// cash / UPI the rider recorded (IST day).
  Future<RiderTodaySummary> getTodaySummary() async {
    final response = await _dio.get('/api/riders/me/today-summary');
    return RiderTodaySummary.fromJson(
        response.data['data'] as Map<String, dynamic>);
  }

  /// POST /api/riders/me/job/{id}/remind-delivery-code — re-sends the
  /// customer the "open the app for your delivery code" push. The code is
  /// not changed. Throttled server-side (one per 30s per job).
  Future<void> remindDeliveryCode(String assignmentId) async {
    await _dio.post('/api/riders/me/job/$assignmentId/remind-delivery-code');
  }
}

class RiderTodaySummary {
  final int pickupsDone;
  final int deliveriesDone;
  final double cashCollected;
  final double upiCollected;

  const RiderTodaySummary({
    required this.pickupsDone,
    required this.deliveriesDone,
    required this.cashCollected,
    required this.upiCollected,
  });

  factory RiderTodaySummary.fromJson(Map<String, dynamic> json) =>
      RiderTodaySummary(
        pickupsDone: (json['pickupsDone'] as num?)?.toInt() ?? 0,
        deliveriesDone: (json['deliveriesDone'] as num?)?.toInt() ?? 0,
        cashCollected: (json['cashCollected'] as num?)?.toDouble() ?? 0,
        upiCollected: (json['upiCollected'] as num?)?.toDouble() ?? 0,
      );
}

final riderRepositoryProvider = Provider<RiderRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return RiderRepository(dio);
});
