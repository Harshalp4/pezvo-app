import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

class RiderState {
  final bool isOnline;
  final RiderJobsResponse? jobs;
  final bool isLoading;
  final String? error;
  final String? dateFilter; // null = all, "2026-03-19" = specific date
  final String? searchQuery; // null/empty = no search

  const RiderState({
    this.isOnline = false,
    this.jobs,
    this.isLoading = false,
    this.error,
    this.dateFilter,
    this.searchQuery,
  });

  RiderState copyWith({
    bool? isOnline,
    RiderJobsResponse? jobs,
    bool? isLoading,
    String? error,
    String? dateFilter,
    String? searchQuery,
    bool clearDateFilter = false,
    bool clearSearchQuery = false,
  }) {
    return RiderState(
      isOnline: isOnline ?? this.isOnline,
      jobs: jobs ?? this.jobs,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      dateFilter: clearDateFilter ? null : (dateFilter ?? this.dateFilter),
      searchQuery: clearSearchQuery ? null : (searchQuery ?? this.searchQuery),
    );
  }
}

class RiderNotifier extends StateNotifier<RiderState> {
  final RiderRepository _repository;

  RiderNotifier(this._repository) : super(const RiderState());

  // New-pickup-offer alert. We poll while online and ring/vibrate when a
  // pickup offer we haven't seen before appears (a new customer booking).
  Timer? _pollTimer;
  Set<String> _knownOfferIds = {};
  bool _firstJobsLoad = true;
  final AudioPlayer _alertPlayer = AudioPlayer();

  // Single poll owner (the dashboard no longer runs its own 15s timer). The
  // loop only fetches while the rider is online AND the app is foregrounded.
  bool _appForegrounded = true;

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (state.isOnline && _appForegrounded) loadJobs();
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Called by the dashboard on AppLifecycleState changes. Pauses the poll in
  /// the background so we don't fetch (and drain battery) while backgrounded,
  /// and resumes it on foreground if the rider is online.
  void setForegrounded(bool foregrounded) {
    _appForegrounded = foregrounded;
    if (foregrounded && state.isOnline) {
      // Back from the background: fetch now rather than after 15 seconds.
      loadJobs();
      _startPolling();
    } else if (!foregrounded) {
      _stopPolling();
    }
  }

  /// Hydrate the online toggle + jobs from the backend on launch so the switch
  /// reflects the rider's real availability instead of defaulting to Offline
  /// every cold start. Best-effort: falls back to the current state on error.
  Future<void> hydrate() async {
    try {
      final available = await _repository.getAvailability();
      if (available != null) {
        state = state.copyWith(isOnline: available);
      }
    } catch (_) {
      // Ignore — leave isOnline at its current value.
    }
    await loadJobs();
    if (state.isOnline) _startPolling();
  }

  /// Tear down polling and reset to a clean state on logout so the timer does
  /// not keep firing (and hitting the API) from the login screen.
  void stopAndReset() {
    _stopPolling();
    _knownOfferIds = {};
    _firstJobsLoad = true;
    state = const RiderState();
  }

  void _alertOnNewOffers(RiderJobsResponse jobs) {
    // Alert on BOTH new pickup and delivery offers — a dispatched delivery is
    // just as time-sensitive as a pickup (60s offer window).
    final offered = <String>{
      ...jobs.pickupJobs.where((j) => j.isOffered).map((j) => j.id),
      ...jobs.deliveryJobs.where((j) => j.isOffered).map((j) => j.id),
    };
    final newOffers = offered.difference(_knownOfferIds);
    _knownOfferIds = offered;
    // Don't ring on the very first load (those aren't "new" to the rider).
    if (!_firstJobsLoad && newOffers.isNotEmpty) {
      HapticFeedback.heavyImpact();
      try {
        _alertPlayer.play(AssetSource('sounds/new_order.wav'));
      } catch (_) {
        // Audio is best-effort; the vibration still fires.
        SystemSound.play(SystemSoundType.alert);
      }
    }
    _firstJobsLoad = false;
  }

  Future<void> toggleAvailability() async {
    final newStatus = !state.isOnline;
    try {
      await _repository.updateAvailability(newStatus);
      state = state.copyWith(isOnline: newStatus, error: null);
      if (newStatus) {
        await loadJobs();
        _startPolling();
      } else {
        _stopPolling();
      }
    } catch (e) {
      state = state.copyWith(error: 'Failed to update availability');
    }
  }

  Future<void> loadJobs() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final jobs = await _repository.getJobs(
        date: state.dateFilter,
        search: state.searchQuery,
      );
      _alertOnNewOffers(jobs);
      state = state.copyWith(jobs: jobs, isLoading: false, error: null);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load jobs',
      );
    }
  }

  @override
  void dispose() {
    _stopPolling();
    _alertPlayer.dispose();
    super.dispose();
  }

  Future<void> setDateFilter(String? date) async {
    if (date == state.dateFilter) return;
    state = state.copyWith(dateFilter: date, clearDateFilter: date == null);
    await loadJobs();
  }

  // Updates the active search query and refetches. Trimming and empty-string
  // normalisation is handled here so callers can pass raw TextField input.
  Future<void> setSearchQuery(String? query) async {
    final normalized = (query == null || query.trim().isEmpty)
        ? null
        : query.trim();
    if (normalized == state.searchQuery) return;
    state = state.copyWith(
      searchQuery: normalized,
      clearSearchQuery: normalized == null,
    );
    await loadJobs();
  }

}

final riderProvider = StateNotifierProvider<RiderNotifier, RiderState>((ref) {
  final repository = ref.watch(riderRepositoryProvider);
  return RiderNotifier(repository);
});

// ── History (completed jobs) ────────────────────────────────────────────────
class RiderHistoryState {
  final RiderJobsResponse? jobs;
  final bool isLoading;
  final String? error;

  const RiderHistoryState({this.jobs, this.isLoading = false, this.error});

  RiderHistoryState copyWith({
    RiderJobsResponse? jobs,
    bool? isLoading,
    String? error,
  }) =>
      RiderHistoryState(
        jobs: jobs ?? this.jobs,
        isLoading: isLoading ?? this.isLoading,
        error: error,
      );
}

class RiderHistoryNotifier extends StateNotifier<RiderHistoryState> {
  final RiderRepository _repository;
  RiderHistoryNotifier(this._repository) : super(const RiderHistoryState());

  Future<void> load({int limit = 50, int offset = 0, String? type}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final jobs = await _repository.getJobHistory(
        limit: limit,
        offset: offset,
        type: type,
      );
      state = state.copyWith(jobs: jobs, isLoading: false, error: null);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load history',
      );
    }
  }
}

final riderHistoryProvider =
    StateNotifierProvider<RiderHistoryNotifier, RiderHistoryState>((ref) {
  return RiderHistoryNotifier(ref.watch(riderRepositoryProvider));
});

// ── Current offer (wireframe screen 5: 60s countdown) ───────────────────────
//
// Polls /api/riders/me/current-offer so the rider sees a Job Offer screen as
// soon as the dispatcher hands them an Offered assignment. Returns null when
// there's no live offer.
class CurrentOfferState {
  final AssignmentModel? offer;
  final bool isLoading;
  final String? error;

  const CurrentOfferState({this.offer, this.isLoading = false, this.error});

  CurrentOfferState copyWith({
    AssignmentModel? offer,
    bool? isLoading,
    String? error,
    bool clearOffer = false,
    bool clearError = false,
  }) =>
      CurrentOfferState(
        offer: clearOffer ? null : (offer ?? this.offer),
        isLoading: isLoading ?? this.isLoading,
        error: clearError ? null : (error ?? this.error),
      );
}

class CurrentOfferNotifier extends StateNotifier<CurrentOfferState> {
  final RiderRepository _repository;
  CurrentOfferNotifier(this._repository) : super(const CurrentOfferState());

  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final offer = await _repository.getCurrentOffer();
      state = CurrentOfferState(offer: offer);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load offer');
    }
  }

  void clear() => state = const CurrentOfferState();
}

final currentOfferProvider =
    StateNotifierProvider<CurrentOfferNotifier, CurrentOfferState>((ref) {
  return CurrentOfferNotifier(ref.watch(riderRepositoryProvider));
});

/// Rider job list slot / area / "Premium only" filter. Kept while the app runs.
final riderJobFilterProvider =
    StateProvider<OpsListFilter>((ref) => const OpsListFilter());
