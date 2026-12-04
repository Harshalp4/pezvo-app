import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

class _FakeRepo extends OrdersRepository {
  _FakeRepo() : super(Dio());
  int calls = 0;
  String status = 'InProcess';

  @override
  Future<PaginatedResponse<OrderModel>> getOrders({
    int page = 1,
    int pageSize = 20,
    String? statusFilter,
  }) async {
    calls++;
    return PaginatedResponse(
      items: [
        OrderModel(
          id: 'o1',
          orderNumber: 'PZV-20261201-0007',
          status: status,
          paymentStatus: 'Pending',
          totalAmount: 257,
          isExpressDelivery: false,
          createdAt: DateTime(2026, 12, 1),
          pickupSlotDisplay: '2026-12-01 16:00-18:00',
        ),
      ],
      totalCount: 1,
      page: 1,
      pageSize: 20,
    );
  }
}

void main() {
  test(
    'a live order update refreshes the list instead of emptying it',
    () async {
      final repo = _FakeRepo();
      final notifier = OrdersListNotifier(repo);
      await notifier.loadOrders(statusFilter: 'Active');
      expect(notifier.state.orders.single.status, 'InProcess');

      repo.status = 'ReadyForDelivery';
      final reload = notifier.reloadQuietly();
      // Old rows stay visible while the new page loads.
      expect(notifier.state.orders, hasLength(1));
      expect(notifier.state.isLoading, isFalse);
      await reload;

      expect(notifier.state.orders.single.status, 'ReadyForDelivery');
      expect(notifier.state.statusFilter, 'Active');
      expect(repo.calls, 2);
    },
  );
}
