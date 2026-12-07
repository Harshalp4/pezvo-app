import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/operator/data/operator_repository.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

class OperatorState {
  /// One flat list of every active order the operator can act on, already
  /// resolved to its next-step action and ordered by lifecycle position.
  final List<OperatorOrder> orders;
  final bool isLoading;
  final String? error;

  const OperatorState({
    this.orders = const [],
    this.isLoading = false,
    this.error,
  });

  OperatorState copyWith({
    List<OperatorOrder>? orders,
    bool? isLoading,
    String? error,
  }) {
    return OperatorState(
      orders: orders ?? this.orders,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Owns the operator dashboard's unified order list. It fans out to the rider
/// jobs endpoint (pickup + delivery legs) and the facility orders endpoint
/// (on-floor legs), merges them into one list keyed by orderId (facility floor
/// state wins over a stale rider view), and drives an auto-refresh poll.
class OperatorNotifier extends StateNotifier<OperatorState> {
  final OperatorRepository _repository;
  Timer? _pollTimer;

  OperatorNotifier(this._repository) : super(const OperatorState()) {
    load();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => load(silent: true),
    );
  }

  Future<void> load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) state = state.copyWith(isLoading: true, error: null);
    try {
      final results = await Future.wait([
        _repository.getRiderJobs(),
        _repository.getFacilityOrders(),
        _repository.getAvailablePickups(),
      ]);
      if (!mounted) return;

      final jobs = results[0] as RiderJobsResponse;
      final facility = results[1] as List;
      final availablePickups = results[2] as List;

      // Merge, de-duping on orderId. Order source-priority so that a single
      // physical order surfaces exactly once with its most-advanced action:
      //   1. delivery leg (OutForDelivery)   — rider deliveryJobs
      //   2. facility floor (received→ready) — facility orders
      //   3. pickup leg (offer→in-transit)   — rider pickupJobs / toDropJobs
      final byOrderId = <String, OperatorOrder>{};

      void put(OperatorOrder o) {
        if (o.orderId.isEmpty) return;
        byOrderId.putIfAbsent(o.orderId, () => o);
      }

      for (final a in jobs.deliveryJobs) {
        put(OperatorOrder.fromDeliveryAssignment(a));
      }
      for (final o in facility) {
        put(OperatorOrder.fromFacilityOrder(o));
      }
      for (final a in jobs.pickupJobs) {
        put(OperatorOrder.fromPickupAssignment(a));
      }
      for (final a in jobs.toDropJobs) {
        put(OperatorOrder.fromPickupAssignment(a));
      }
      // Lowest priority: brand-new unassigned pickups. If the same order is
      // already surfaced above (someone — i.e. this operator — has an active
      // pickup leg for it), putIfAbsent keeps that more-advanced view and the
      // order drops out of the available bucket. Once self-assign succeeds the
      // backend excludes it here, so the next refresh moves it into the normal
      // pickup flow.
      for (final a in availablePickups) {
        put(OperatorOrder.fromAvailablePickup(a as AssignmentModel));
      }

      final merged = byOrderId.values.toList()
        ..sort((a, b) => _rank(a.step).compareTo(_rank(b.step)));

      state = state.copyWith(orders: merged, isLoading: false, error: null);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: apiErrorMessage(e, fallback: 'Failed to load orders'),
      );
    }
  }

  /// Grab an unassigned pickup order directly. Throws on failure (e.g. 409 if
  /// already taken) so the UI can surface it. Refreshes the list on success.
  Future<AssignmentModel> startPickup(String orderId) async {
    final assignment = await _repository.selfAssign(orderId);
    await load(silent: true);
    return assignment;
  }

  /// Receive a picked-up order at the facility (skips the drop-OTP handshake).
  Future<void> receiveAtFacility(String orderId) async {
    await _repository.receiveDirect(orderId);
    await load(silent: true);
  }

  /// Take a Ready order out for delivery. On success the backend mints the
  /// delivery OTP and the order re-appears as a delivery job.
  Future<void> takeForDelivery(String orderId) async {
    await _repository.selfDeliver(orderId);
    await load(silent: true);
  }

  /// Lifecycle ordering so the freshest / most-urgent actions float to the top.
  int _rank(OperatorStep step) {
    switch (step) {
      case OperatorStep.startPickup:
        return 0;
      case OperatorStep.goToPickup:
        return 1;
      case OperatorStep.receiveAtFacility:
        return 2;
      case OperatorStep.startProcessing:
        return 3;
      case OperatorStep.advanceStage:
        return 4;
      case OperatorStep.takeForDelivery:
        return 5;
      case OperatorStep.deliver:
        return 6;
      case OperatorStep.none:
        return 7;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }
}

final operatorProvider = StateNotifierProvider<OperatorNotifier, OperatorState>(
  (ref) {
    return OperatorNotifier(ref.watch(operatorRepositoryProvider));
  },
);
