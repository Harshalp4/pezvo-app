import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

OrderModel order(String id, String status) => OrderModel(
  id: id,
  orderNumber: id,
  status: status,
  paymentStatus: 'pending',
  totalAmount: 0,
  isExpressDelivery: false,
  createdAt: DateTime(2026, 11, 21),
  pickupSlotDisplay: '',
);

class FakeOrders extends OrdersRepository {
  FakeOrders(this.pages) : super(Dio());
  final List<List<OrderModel>> pages;
  final queries = <String?>[];
  @override
  Future<PaginatedResponse<OrderModel>> getOrders({
    int page = 1,
    int pageSize = 20,
    String? statusFilter,
  }) async {
    queries.add(statusFilter);
    return PaginatedResponse(
      items: pages[page - 1],
      totalCount: pages.length * 20,
      page: page,
      pageSize: 20,
    );
  }
}

void main() {
  test('all backend active statuses stay visible', () {
    for (final status in [
      'Pending',
      'Confirmed',
      'RiderAssigned',
      'PickupInProgress',
      'PickedUp',
      'InProcess',
      'ReadyForDelivery',
      'OutForDelivery',
    ]) {
      expect(
        OrdersListNotifier.matchesFilter(status, 'Active'),
        isTrue,
        reason: status,
      );
    }
    expect(OrdersListNotifier.matchesFilter('Delivered', 'Active'), isFalse);
    expect(OrdersListNotifier.matchesFilter('Cancelled', 'Active'), isFalse);
  });
  test(
    'active filter skips empty pages and filters subsequent pages',
    () async {
      final repo = FakeOrders([
        [order('1', 'Delivered')],
        [order('2', 'InProcess')],
        [order('3', 'Cancelled'), order('4', 'ReadyForDelivery')],
      ]);
      final notifier = OrdersListNotifier(repo);
      addTearDown(notifier.dispose);
      await notifier.loadOrders(statusFilter: 'Active');
      expect(notifier.state.orders.map((e) => e.id), ['2']);
      expect(notifier.state.currentPage, 2);
      await notifier.loadMore();
      expect(notifier.state.orders.map((e) => e.id), containsAll(['2', '4']));
      expect(notifier.state.orders.length, 2);
      expect(repo.queries, [null, null, null]);
      expect(notifier.state.hasMore, isFalse);
    },
  );
}
