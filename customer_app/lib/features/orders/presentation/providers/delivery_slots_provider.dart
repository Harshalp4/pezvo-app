import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';

/// Delivery windows offered at booking (GET /api/slots/delivery).
final bookingDeliveryOptionsProvider = FutureProvider.autoDispose
    .family<DeliveryOptions, DeliveryOptionsQuery>((ref, query) {
      return ref
          .watch(ordersRepositoryProvider)
          .getBookingDeliveryOptions(query);
    });

/// Delivery windows an existing order can move to
/// (GET /api/orders/{id}/delivery-slots).
final orderDeliveryOptionsProvider = FutureProvider.autoDispose
    .family<DeliveryOptions, String>((ref, orderId) {
      return ref
          .watch(ordersRepositoryProvider)
          .getOrderDeliveryOptions(orderId);
    });
