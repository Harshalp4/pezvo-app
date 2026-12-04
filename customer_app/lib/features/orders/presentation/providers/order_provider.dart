import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/errors/app_exception.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';

// ─── Orders List Provider ────────────────────────────────────────────────────

class OrdersListState {
  final List<OrderModel> orders;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final int currentPage;
  final bool hasMore;
  final String? statusFilter;

  const OrdersListState({
    this.orders = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.currentPage = 1,
    this.hasMore = true,
    this.statusFilter,
  });

  OrdersListState copyWith({
    List<OrderModel>? orders,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    int? currentPage,
    bool? hasMore,
    String? statusFilter,
    bool clearError = false,
  }) {
    return OrdersListState(
      orders: orders ?? this.orders,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: clearError ? null : (error ?? this.error),
      currentPage: currentPage ?? this.currentPage,
      hasMore: hasMore ?? this.hasMore,
      statusFilter: statusFilter ?? this.statusFilter,
    );
  }
}

class OrdersListNotifier extends StateNotifier<OrdersListState> {
  final OrdersRepository _repository;
  int _generation = 0;
  OrdersListNotifier(this._repository) : super(const OrdersListState());

  static String normalize(String status) =>
      status.toLowerCase().replaceAll(RegExp(r'[ _]'), '');
  static bool matchesFilter(String status, String? filter) {
    final s = normalize(status);
    switch (normalize(filter ?? 'all')) {
      case '':
      case 'all':
        return true;
      case 'active':
        return const {
          'pending',
          'confirmed',
          'riderassigned',
          'pickupinprogress',
          'pickedup',
          'inprocess',
          'atfacility',
          'processing',
          'qualitycheck',
          'readyfordelivery',
          'outfordelivery',
        }.contains(s);
      case 'completed':
        return s == 'delivered';
      default:
        return s == normalize(filter!);
    }
  }

  static String? apiFilter(String? filter) {
    if (const {
      '',
      'all',
      'active',
      'completed',
      'cancelled',
    }.contains(normalize(filter ?? '')))
      return null;
    return filter;
  }

  Future<void> loadOrders({String? statusFilter}) async {
    final generation = ++_generation;
    state = OrdersListState(isLoading: true, statusFilter: statusFilter);
    await _loadPage(1, generation, append: false);
  }

  Future<void> _loadPage(
    int page,
    int generation, {
    required bool append,
  }) async {
    final filter = state.statusFilter;
    try {
      var next = page;
      var hasMore = true;
      var matching = <OrderModel>[];
      // A compound filter can produce an empty page. Continue until there is
      // a matching order or the server is exhausted, so empty lists cannot
      // hide later matches behind an unreachable scroll-trigger.
      while (matching.isEmpty && hasMore) {
        final result = await _repository.getOrders(
          page: next,
          pageSize: 20,
          statusFilter: apiFilter(filter),
        );
        if (!mounted || generation != _generation) return;
        matching =
            result.items.where((o) => matchesFilter(o.status, filter)).toList();
        hasMore = result.hasMore;
        if (matching.isEmpty && hasMore) next++;
      }
      final byId = <String, OrderModel>{
        if (append)
          for (final order in state.orders) order.id: order,
        for (final order in matching) order.id: order,
      };
      final orders =
          byId.values.toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      state = state.copyWith(
        orders: orders,
        currentPage: next,
        hasMore: hasMore,
        isLoading: false,
        isLoadingMore: false,
        clearError: true,
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error:
            e.toString().toLowerCase().contains('connection')
                ? 'connection'
                : 'server',
      );
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    await _loadPage(state.currentPage + 1, _generation, append: true);
  }

  Future<void> refresh() => loadOrders(statusFilter: state.statusFilter);

  /// Re-fetch after an order changed (live update, tracker) without blanking
  /// the list: keeps the current filter and shows the old rows until the new
  /// ones arrive. Use this instead of invalidating the provider — an
  /// invalidated notifier starts empty and nothing reloads it, which showed
  /// "No orders yet" when the customer went back to the Orders tab.
  Future<void> reloadQuietly() async {
    if (state.orders.isEmpty) return refresh();
    final generation = ++_generation;
    await _loadPage(1, generation, append: false);
  }
}

final ordersListProvider =
    StateNotifierProvider<OrdersListNotifier, OrdersListState>((ref) {
      final repo = ref.watch(ordersRepositoryProvider);
      return OrdersListNotifier(repo);
    });

// ─── Order Detail Provider ───────────────────────────────────────────────────

final orderDetailProvider = FutureProvider.family<OrderDetailModel, String>((
  ref,
  id,
) async {
  final repo = ref.watch(ordersRepositoryProvider);
  return repo.getOrderDetail(id);
});

/// The order the user is currently viewing (detail or tracker screen), or null.
///
/// The app-wide realtime listener uses this to know which
/// [orderDetailProvider] to invalidate when it receives a SignalR event that
/// carries no orderId (e.g. a reconnect or app-foreground catch-up refresh).
/// Screens set it in initState and clear it (only if still theirs) in dispose.
final activeOrderIdProvider = StateProvider<String?>((ref) => null);

// ─── Create Order Provider ───────────────────────────────────────────────────

class CreateOrderState {
  final bool isLoading;
  final OrderDetailModel? createdOrder;
  final String? error;

  const CreateOrderState({
    this.isLoading = false,
    this.createdOrder,
    this.error,
  });

  CreateOrderState copyWith({
    bool? isLoading,
    OrderDetailModel? createdOrder,
    String? error,
    bool clearError = false,
  }) {
    return CreateOrderState(
      isLoading: isLoading ?? this.isLoading,
      createdOrder: createdOrder ?? this.createdOrder,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CreateOrderNotifier extends StateNotifier<CreateOrderState> {
  final OrdersRepository _repository;

  CreateOrderNotifier(this._repository) : super(const CreateOrderState());

  Future<OrderDetailModel?> createOrder(
    CreateOrderRequest request, {
    String paymentMethod = 'cash',
    double totalAmount = 0,
    double subtotal = 0,
    double expressCharge = 0,
    int coinsRedeemed = 0,
    List<ServiceModel> selectedServices = const [],
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final order = await _repository.createOrder(request);
      state = state.copyWith(isLoading: false, createdOrder: order);
      return order;
    } on NetworkException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return null;
    } on TimeoutException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return null;
    } on ValidationException catch (e) {
      // Surfaces API validation errors (including geo-fencing rejections)
      state = state.copyWith(isLoading: false, error: e.firstError);
      return null;
    } on AppException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return null;
    } catch (e) {
      final errorMsg =
          e.toString().contains('connect') ||
                  e.toString().contains('internet') ||
                  e.toString().contains('SocketException')
              ? 'No internet connection. Please check your network and try again.'
              : 'Failed to place order. Please try again.';
      state = state.copyWith(isLoading: false, error: errorMsg);
      return null;
    }
  }

  void reset() {
    state = const CreateOrderState();
  }
}

final createOrderProvider =
    StateNotifierProvider<CreateOrderNotifier, CreateOrderState>((ref) {
      final repo = ref.watch(ordersRepositoryProvider);
      return CreateOrderNotifier(repo);
    });

// ─── Slots Provider ──────────────────────────────────────────────────────────

/// Parse "hh:mm AM/PM" into minutes since midnight.
int _parseTimeMinutes(String time) {
  final parts = time.trim().split(' ');
  final hm = parts[0].split(':');
  var hour = int.parse(hm[0]);
  final minute = int.parse(hm[1]);
  final period = parts.length > 1 ? parts[1].toUpperCase() : '';
  if (period == 'PM' && hour != 12) hour += 12;
  if (period == 'AM' && hour == 12) hour = 0;
  return hour * 60 + minute;
}

/// Returns true if the slot's **start time** has already passed for today.
/// e.g. if it's 9:15 AM, the 8:00 AM–10:00 AM slot is expired because
/// the pickup window already started and user can't schedule into it.
bool _isSlotExpired(SlotModel slot, String todayStr) {
  if (slot.date != todayStr) return false;
  final now = DateTime.now();
  final nowMinutes = now.hour * 60 + now.minute;
  return _parseTimeMinutes(slot.startTime) <= nowMinutes;
}

/// Mark expired slots with isExpired=true instead of removing them,
/// so the UI can show them greyed out.
List<SlotModel> _markExpiredSlots(List<SlotModel> slots) {
  final todayStr = DateTime.now().toIso8601String().substring(0, 10);
  return slots.map((slot) {
    if (_isSlotExpired(slot, todayStr)) {
      return slot.copyWith(isExpired: true);
    }
    return slot;
  }).toList();
}

final slotsProvider = FutureProvider.family<List<SlotModel>, String>((
  ref,
  date,
) async {
  // Real slots only. An empty list means the day is genuinely full; a
  // network/API error is surfaced so screens can offer "Retry" instead of
  // the old made-up "fallback-…" slots that couldn't be booked.
  final repo = ref.watch(ordersRepositoryProvider);
  final slots = await repo.getSlots(date);
  return _markExpiredSlots(slots);
});

// ─── Addresses Provider ──────────────────────────────────────────────────────
// Fetches saved addresses for the current user

final addressesProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  // Uses raw API call through dioProvider – a dedicated address repository
  // can be injected here when created. For now returns from orders repository's dio.
  return [];
});
