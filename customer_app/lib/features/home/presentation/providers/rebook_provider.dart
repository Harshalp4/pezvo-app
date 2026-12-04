import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../orders/data/orders_repository.dart';
import '../../../orders/domain/models/order_model.dart';

/// The customer's most recent order, for the home "Book again" shortcut.
/// Returns null when they have no orders yet (or on any error — the shortcut
/// simply hides).
final mostRecentOrderProvider = FutureProvider<OrderModel?>((ref) async {
  try {
    final repo = ref.watch(ordersRepositoryProvider);
    final page = await repo.getOrders(page: 1, pageSize: 1);
    return page.items.isNotEmpty ? page.items.first : null;
  } catch (_) {
    return null;
  }
});
