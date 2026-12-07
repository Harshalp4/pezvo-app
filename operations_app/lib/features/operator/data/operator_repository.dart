import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

/// Thin repository for the solo Operator. It does NOT reinvent any transport:
/// it delegates to the existing rider + facility repositories for every shared
/// endpoint, and only adds the THREE operator-specific endpoints that let a
/// single person skip the rider↔facility handshakes.
///
/// Because an Operator's JWT also carries Rider + FacilityStaff claims, all of
/// `/api/riders/me/*` and `/api/facility/*` work unchanged — so the existing
/// screens (pickup, delivery, OTP, payment, facility stages) can be reused
/// as-is with a real assignment/order id.
class OperatorRepository {
  final Dio _dio;
  final RiderRepository _rider;
  final FacilityRepository _facility;

  OperatorRepository(this._dio, this._rider, this._facility);

  // ── Shared reads (delegate to existing repos) ─────────────────────────────

  /// The operator's rider jobs — same partitioned shape the rider dashboard
  /// uses (pickupJobs / toDropJobs / atFacilityJobs / deliveryJobs). For the
  /// operator, pickup + delivery buckets are the actionable ones.
  Future<RiderJobsResponse> getRiderJobs() => _rider.getJobs();

  /// Orders on / after the facility floor (PickedUp / InProcess /
  /// ReadyForDelivery). Same list the facility dashboard renders.
  Future<List<FacilityOrderModel>> getFacilityOrders() =>
      _facility.getOrders(status: 'active');

  Future<AssignmentModel> getJobDetail(String assignmentId) =>
      _rider.getJobDetail(assignmentId);

  Future<FacilityOrderDetailModel> getFacilityOrderDetail(String orderId) =>
      _facility.getOrderDetail(orderId);

  /// GET /api/riders/me/available-pickups — unassigned Pending/Confirmed/
  /// RiderAssigned orders that have no active pickup yet, so the operator can
  /// grab one. Each item is the same assignment-shaped payload the job-detail
  /// endpoint returns (with an empty assignment id, since none exists until the
  /// operator self-assigns), so it parses straight into [AssignmentModel] and
  /// then [OperatorOrder.fromAvailablePickup].
  Future<List<AssignmentModel>> getAvailablePickups() async {
    final response = await _dio.get('/api/riders/me/available-pickups');
    final data = response.data['data'] as List<dynamic>? ?? const [];
    return data
        .map((e) => AssignmentModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ── The three operator-only endpoints ─────────────────────────────────────

  /// POST /api/riders/me/job/self-assign — grabs an unassigned pickup order
  /// directly (no offer / no timer) and returns the resulting assignment,
  /// same shape as GET /api/riders/me/job/{assignmentId}. May 409 if another
  /// operator already took it.
  Future<AssignmentModel> selfAssign(String orderId) async {
    final response = await _dio.post(
      '/api/riders/me/job/self-assign',
      data: {'orderId': orderId},
    );
    final data = response.data['data'] as Map<String, dynamic>;
    // The self-assign response mirrors the job-detail shape: { assignment }.
    final assignment = (data['assignment'] ?? data) as Map<String, dynamic>;
    return AssignmentModel.fromJson(assignment);
  }

  /// POST /api/facility/orders/{orderId}/receive-direct — receives the bag at
  /// the facility without the rider↔facility drop-OTP handshake. Returns the
  /// facility order detail. May 400 if a different person carried it (never
  /// happens for a solo operator).
  Future<FacilityOrderDetailModel> receiveDirect(String orderId) async {
    final response = await _dio.post(
      '/api/facility/orders/$orderId/receive-direct',
    );
    return FacilityOrderDetailModel.fromJson(
      response.data['data'] as Map<String, dynamic>,
    );
  }

  /// POST /api/facility/orders/{orderId}/self-deliver — the operator takes a
  /// Ready order out for delivery themselves. Sets OutForDelivery, mints the
  /// delivery OTP, and the order then appears in the operator's rider delivery
  /// jobs. Returns the facility order detail.
  Future<FacilityOrderDetailModel> selfDeliver(String orderId) async {
    final response = await _dio.post(
      '/api/facility/orders/$orderId/self-deliver',
    );
    return FacilityOrderDetailModel.fromJson(
      response.data['data'] as Map<String, dynamic>,
    );
  }
}

final operatorRepositoryProvider = Provider<OperatorRepository>((ref) {
  return OperatorRepository(
    ref.watch(dioProvider),
    ref.watch(riderRepositoryProvider),
    ref.watch(facilityRepositoryProvider),
  );
});
