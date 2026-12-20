import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_stats_model.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';

enum ShopQuickFilter { all, dueToday, late }

/// Shop board state. All three API buckets are loaded together so every
/// board column shows a live count:
///   incoming  = booked / rider assigned / picked up, not yet handed over
///   active    = handed over (PickedUp), AtFacility/Washing/Ironing/Ready
///   completed = OutForDelivery / Delivered
class FacilityOrdersState {
  final List<FacilityOrderModel> incoming;
  final List<FacilityOrderModel> active;
  final List<FacilityOrderModel> completed;
  final bool isLoading;
  final bool hasLoaded;
  final String? error;
  final ShopColumn column;
  final ShopQuickFilter quickFilter;

  FacilityOrdersState({
    this.incoming = const [],
    this.active = const [],
    this.completed = const [],
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
    this.column = ShopColumn.cleaning,
    this.quickFilter = ShopQuickFilter.all,
  });

  bool get isEmpty => incoming.isEmpty && active.isEmpty && completed.isEmpty;

  FacilityOrdersState copyWith({
    List<FacilityOrderModel>? incoming,
    List<FacilityOrderModel>? active,
    List<FacilityOrderModel>? completed,
    bool? isLoading,
    bool? hasLoaded,
    String? error,
    ShopColumn? column,
    ShopQuickFilter? quickFilter,
  }) {
    return FacilityOrdersState(
      incoming: incoming ?? this.incoming,
      active: active ?? this.active,
      completed: completed ?? this.completed,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      error: error,
      column: column ?? this.column,
      quickFilter: quickFilter ?? this.quickFilter,
    );
  }
}

class FacilityOrdersNotifier extends StateNotifier<FacilityOrdersState> {
  final FacilityRepository _repository;
  Timer? _refreshTimer;
  int _loadSeq = 0;

  FacilityOrdersNotifier(this._repository) : super(FacilityOrdersState()) {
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
    final seq = ++_loadSeq;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final results = await Future.wait([
        _repository.getOrders(storeId: storeId, status: 'incoming'),
        _repository.getOrders(storeId: storeId, status: 'active'),
        _repository.getOrders(storeId: storeId, status: 'completed'),
      ]);
      // Ignore a slower, older response.
      if (!mounted || seq != _loadSeq) return;
      state = state.copyWith(
        incoming: results[0],
        active: results[1],
        completed: results[2],
        isLoading: false,
        hasLoaded: true,
      );
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        error: apiErrorMessage(e, fallback: 'Failed to load orders'),
      );
    }
  }

  void setColumn(ShopColumn column) {
    if (column == state.column) return;
    state = state.copyWith(column: column, error: state.error);
  }

  void setQuickFilter(ShopQuickFilter filter) {
    if (filter == state.quickFilter) return;
    state = state.copyWith(quickFilter: filter, error: state.error);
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

/// Shop board SLOT / AREA / CARE chips. Kept for as long as the app runs.
final shopBoardFilterProvider =
    StateProvider<OpsListFilter>((ref) => const OpsListFilter());
