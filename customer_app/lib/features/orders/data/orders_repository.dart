import 'package:pezvo_app/core/services/install_attribution.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';
import 'package:pezvo_app/core/errors/app_exception.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_preview_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';

class OrdersRepository {
  final Dio _dio;

  OrdersRepository(this._dio);

  /// GET /api/orders?page=1&pageSize=20
  Future<PaginatedResponse<OrderModel>> getOrders({
    int page = 1,
    int pageSize = 20,
    String? statusFilter,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'page': page,
        'pageSize': pageSize,
        if (statusFilter != null && statusFilter.isNotEmpty)
          'status': statusFilter,
      };

      final response = await _dio.get(
        ApiConstants.orders,
        queryParameters: queryParams,
      );

      final data = response.data as Map<String, dynamic>;

      // API returns { success, data: { items, totalCount, page, pageSize } }
      final payload = data['data'] as Map<String, dynamic>? ?? data;
      return PaginatedResponse.fromJson(payload, OrderModel.fromJson);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /api/orders/:id
  Future<OrderDetailModel> getOrderDetail(String id) async {
    try {
      final response = await _dio.get('${ApiConstants.orders}/$id');
      final data = response.data as Map<String, dynamic>;
      final payload = data['data'] as Map<String, dynamic>? ?? data;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /api/orders
  Future<OrderDetailModel> createOrder(CreateOrderRequest request) async {
    try {
      final response = await _dio.post(
        ApiConstants.orders,
        data: {
          ...request.toJson(),
          'installationId': await InstallAttribution.reportedInstallationId(),
        },
      );
      final data = response.data as Map<String, dynamic>;
      final payload = data['data'] as Map<String, dynamic>? ?? data;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /api/orders/preview — prices [request] exactly like placing it,
  /// saving nothing. Throws on a 400 (e.g. an invalid coupon) or network error.
  Future<OrderPreview> previewOrder(CreateOrderRequest request) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.orders}/preview',
        data: request.toJson(),
      );
      final data = response.data as Map<String, dynamic>;
      final payload = data['data'] as Map<String, dynamic>? ?? data;
      return OrderPreview.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /api/orders/:id/repeat
  Future<OrderDetailModel> repeatOrder({
    required String originalId,
    required String addressId,
    required String slotId,
  }) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.orders}/$originalId/repeat',
        data: {
          'addressId': addressId,
          'pickupSlotId': slotId,
          'installationId': await InstallAttribution.reportedInstallationId(),
        },
      );
      final data = response.data as Map<String, dynamic>;
      final payload = data['data'] as Map<String, dynamic>? ?? data;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /api/slots?date=YYYY-MM-DD
  Future<List<SlotModel>> getSlots(String date) async {
    try {
      final response = await _dio.get(
        ApiConstants.slots,
        queryParameters: {'date': date},
      );
      final data = response.data as Map<String, dynamic>;
      final rawList =
          data['data'] as List<dynamic>? ??
          data['slots'] as List<dynamic>? ??
          (data is List ? data as List<dynamic> : []);
      return rawList
          .map((e) => SlotModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /api/slots/delivery — delivery windows offered at booking (before
  /// the order exists). Anonymous.
  Future<DeliveryOptions> getBookingDeliveryOptions(
    DeliveryOptionsQuery query,
  ) async {
    try {
      final response = await _dio.get(
        '${ApiConstants.slots}/delivery',
        queryParameters: query.toQueryParameters(),
      );
      return DeliveryOptions.fromJson(_payloadMap(response.data));
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /api/orders/:id/delivery-slots — windows the order can move to.
  Future<DeliveryOptions> getOrderDeliveryOptions(String orderId) async {
    try {
      final response = await _dio.get(
        '${ApiConstants.orders}/$orderId/delivery-slots',
      );
      return DeliveryOptions.fromJson(_payloadMap(response.data));
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// PUT /api/orders/:id/delivery-slot — choose / change the delivery
  /// window. A 400 carries the reason (too early, full, out for delivery).
  Future<OrderDetailModel> setDeliverySlot({
    required String orderId,
    required String deliveryDate, // YYYY-MM-DD
    required String deliverySlotId,
  }) async {
    try {
      final response = await _dio.put(
        '${ApiConstants.orders}/$orderId/delivery-slot',
        data: {'deliveryDate': deliveryDate, 'deliverySlotId': deliverySlotId},
      );
      return OrderDetailModel.fromJson(_payloadMap(response.data));
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// `{success, data: {...}}` → the data map (or the body itself).
  static Map<String, dynamic> _payloadMap(Object? body) {
    if (body is! Map) return const {};
    final data = body['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return Map<String, dynamic>.from(body);
  }

  /// POST /api/orders/:id/cancel — cancel a pre-pickup order.
  /// Server rejects if status is past RiderAssigned.
  Future<OrderDetailModel> cancelOrder({
    required String orderId,
    String? reason,
  }) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.orders}/$orderId/cancel',
        data: reason == null ? null : {'reason': reason},
      );
      final raw = response.data as Map<String, dynamic>;
      final payload =
          raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /api/orders/:id/reschedule — customer moves the pickup to a
  /// different slot/date. Server rejects once the bag is picked up.
  Future<OrderDetailModel> rescheduleOrder({
    required String orderId,
    required String pickupSlotId,
    required String pickupDate, // YYYY-MM-DD
  }) async {
    try {
      final response = await _dio.post(
        '${ApiConstants.orders}/$orderId/reschedule',
        data: {'pickupSlotId': pickupSlotId, 'pickupDate': pickupDate},
      );
      final raw = response.data as Map<String, dynamic>;
      final payload =
          raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// PATCH /api/orders/:id/address — move a pre-pickup order to another
  /// saved address. Server rejects once the bag is picked up.
  Future<OrderDetailModel> changeOrderAddress({
    required String orderId,
    required String addressId,
  }) async {
    try {
      final response = await _dio.patch(
        '${ApiConstants.orders}/$orderId/address',
        data: {'addressId': addressId},
      );
      final raw = response.data as Map<String, dynamic>;
      final payload =
          raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// PATCH /api/orders/:id/items — customer adds/edits items on a
  /// pre-pickup order. Server rejects once the rider is dispatched.
  Future<OrderDetailModel> updateItems({
    required String orderId,
    required List<Map<String, dynamic>> items,
  }) async {
    try {
      final response = await _dio.patch(
        '${ApiConstants.orders}/$orderId/items',
        data: {'items': items},
      );
      final raw = response.data as Map<String, dynamic>;
      final payload =
          raw.containsKey('data') ? raw['data'] as Map<String, dynamic> : raw;
      return OrderDetailModel.fromJson(payload);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /api/orders/:id/rating — customer submits 1–5 star rating
  /// with an optional comment after delivery.
  Future<void> submitRating({
    required String orderId,
    required int rating,
    String? comment,
  }) async {
    try {
      await _dio.post(
        '${ApiConstants.orders}/$orderId/rating',
        data: {
          'rating': rating,
          if (comment != null && comment.isNotEmpty) 'comment': comment,
        },
      );
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  AppException _handleDioError(DioException e) {
    final statusCode = e.response?.statusCode;
    final data = e.response?.data;
    String message = 'An error occurred';

    if (data is Map<String, dynamic>) {
      message =
          data['message'] as String? ??
          (data['errors'] as List?)?.firstOrNull?.toString() ??
          message;
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return TimeoutException(message: 'Request timed out. Please retry.');
      case DioExceptionType.connectionError:
        return NetworkException(
          message: 'No internet connection. Please check your network.',
        );
      case DioExceptionType.badResponse:
        if (statusCode == 401) {
          return UnauthorizedException(message: message);
        } else if (statusCode == 404) {
          return NotFoundException(message: message);
        } else if (statusCode == 422 || statusCode == 400) {
          final errors =
              (data is Map ? data['errors'] as List? : null)
                  ?.map((e) => e.toString())
                  .toList() ??
              [];
          return ValidationException(message: message, errors: errors);
        } else if (statusCode != null && statusCode >= 500) {
          return ServerException(message: message, statusCode: statusCode);
        }
        return AppException(message: message, statusCode: statusCode);
      default:
        return UnknownException(message: message);
    }
  }
}

final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return OrdersRepository(dio);
});
