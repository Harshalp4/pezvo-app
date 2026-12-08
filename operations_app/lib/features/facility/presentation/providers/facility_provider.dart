import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_stats_model.dart';

class FacilityOrdersState {
  final List<FacilityOrderModel> orders;
  final bool isLoading;
  final String? error;
  final String? dateFilter; // null = all, "2026-03-19" = specific date
  // "incoming" = booked / rider assigned / picked up, heading to the shop.
  // "active" = on the facility floor (AtFacility/Washing/Ironing/Ready).
  // "completed" = already handed to rider or delivered, for audit.
  final String statusFilter;

  /// Last known list size per status tab (for the current date filter).
  final Map<String, int> counts;

  FacilityOrdersState({
    this.orders = const [],
    this.isLoading = false,
    this.error,
    this.dateFilter,
    this.statusFilter = 'active',
    this.counts = const {},
  });

  FacilityOrdersState copyWith({
    List<FacilityOrderModel>? orders,
    bool? isLoading,
    String? error,
    String? dateFilter,
    bool clearDateFilter = false,
    String? statusFilter,
    Map<String, int>? counts,
  }) {
    return FacilityOrdersState(
      orders: orders ?? this.orders,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      dateFilter: clearDateFilter ? null : (dateFilter ?? this.dateFilter),
      statusFilter: statusFilter ?? this.statusFilter,
      counts: counts ?? this.counts,
    );
  }
}

class FacilityOrdersNotifier extends StateNotifier<FacilityOrdersState> {
  final FacilityRepository _repository;
  Timer? _refreshTimer;

  FacilityOrdersNotifier(this._repository)
      : super(FacilityOrdersState()) {
    loadOrders();
    _startAutoRefresh();
  }

  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => loadOrders(),
    );
  }

  Future<void> loadOrders({String? storeId}) async {
    if (!mounted) return;
    final status = state.statusFilter;
    final date = state.dateFilter;
    state = state.copyWith(isLoading: true, error: null);
    // Keep the Incoming tab count fresh while staff are on another tab.
    if (status != 'incoming') unawaited(_refreshIncomingCount(storeId));
    try {
      final orders = await _repository.getOrders(
        storeId: storeId,
        date: date,
        status: status,
      );
      // Ignore stale responses after a tab / date switch.
      if (!mounted ||
          state.statusFilter != status ||
          state.dateFilter != date) {
        return;
      }
      state = state.copyWith(
        orders: orders,
        isLoading: false,
        counts: {...state.counts, status: orders.length},
      );
    } catch (e) {
      if (!mounted ||
          state.statusFilter != status ||
          state.dateFilter != date) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        error: apiErrorMessage(e, fallback: 'Failed to load orders'),
      );
    }
  }

  Future<void> _refreshIncomingCount(String? storeId) async {
    final date = state.dateFilter;
    try {
      final incoming = await _repository.getOrders(
        storeId: storeId,
        date: date,
        status: 'incoming',
      );
      if (!mounted || state.dateFilter != date) return;
      state = state.copyWith(
        error: state.error,
        counts: {...state.counts, 'incoming': incoming.length},
      );
    } catch (_) {
      // Count is a nice-to-have; the tab still works without it.
    }
  }

  Future<void> setDateFilter(String? date) async {
    if (date == state.dateFilter) return;
    state = state.copyWith(
      dateFilter: date,
      clearDateFilter: date == null,
      orders: const [],
      counts: const {},
    );
    await loadOrders();
  }

  Future<void> setStatusFilter(String filter) async {
    if (filter == state.statusFilter) return;
    state = state.copyWith(statusFilter: filter, orders: const []);
    await loadOrders();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}

final facilityOrdersProvider =
    StateNotifierProvider<FacilityOrdersNotifier, FacilityOrdersState>((ref) {
  final repository = ref.watch(facilityRepositoryProvider);
  return FacilityOrdersNotifier(repository);
});

final facilityOrderDetailProvider =
    FutureProvider.family<FacilityOrderDetailModel, String>(
        (ref, orderId) async {
  final repository = ref.watch(facilityRepositoryProvider);
  return repository.getOrderDetail(orderId);
});

final facilityStatsProvider =
    FutureProvider<FacilityStatsModel>((ref) async {
  final repository = ref.watch(facilityRepositoryProvider);
  return repository.getStats();
});
