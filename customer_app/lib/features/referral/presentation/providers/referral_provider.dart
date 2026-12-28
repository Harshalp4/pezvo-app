import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/referral_repository.dart';
import '../../domain/models/referral_model.dart';
import '../../../../core/network/api_response.dart';

// ── State ──────────────────────────────────────────────────────────────────────

class ReferralState {
  final bool isLoading;
  final String? error;
  final ReferralStats? stats;
  final List<ReferralHistory> history;

  /// Friends and their reward status (from /friends, else built from
  /// /history).
  final ReferralFriendsModel? friends;
  final bool applyLoading;
  final String? applyError;
  final String? applySuccess;

  const ReferralState({
    this.isLoading = false,
    this.error,
    this.stats,
    this.history = const [],
    this.friends,
    this.applyLoading = false,
    this.applyError,
    this.applySuccess,
  });

  ReferralState copyWith({
    bool? isLoading,
    String? error,
    ReferralStats? stats,
    List<ReferralHistory>? history,
    ReferralFriendsModel? friends,
    bool? applyLoading,
    String? applyError,
    String? applySuccess,
  }) {
    return ReferralState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      stats: stats ?? this.stats,
      history: history ?? this.history,
      friends: friends ?? this.friends,
      applyLoading: applyLoading ?? this.applyLoading,
      applyError: applyError,
      applySuccess: applySuccess,
    );
  }
}

// ── Notifier ───────────────────────────────────────────────────────────────────

class ReferralNotifier extends StateNotifier<ReferralState> {
  final ReferralRepository _repo;

  ReferralNotifier(this._repo) : super(const ReferralState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    final results = await Future.wait<Object?>([
      _repo.getMyCode(),
      _repo.getHistory(),
      _repo.getFriends(),
    ]);
    final statsRes = results[0] as ApiResponse<ReferralStats>;
    final historyRes = results[1] as ApiResponse<List<ReferralHistory>>;
    final history = historyRes.data ?? const <ReferralHistory>[];
    final friends =
        results[2] as ReferralFriendsModel? ??
        ReferralFriendsModel.fromHistory(history, stats: statsRes.data);

    state = state.copyWith(
      isLoading: false,
      stats: statsRes.data,
      history: history,
      friends: friends,
      error: statsRes.success ? null : statsRes.message,
    );
  }

  Future<bool> applyCode(String code) async {
    state = state.copyWith(
      applyLoading: true,
      applyError: null,
      applySuccess: null,
    );

    final res = await _repo.applyCode(code);

    state = state.copyWith(
      applyLoading: false,
      applyError: res.success ? null : res.message,
      applySuccess: res.success ? (res.data ?? 'Applied!') : null,
    );

    return res.success;
  }

  Future<void> refresh() => load();
}

// ── Provider ───────────────────────────────────────────────────────────────────

final referralProvider = StateNotifierProvider<ReferralNotifier, ReferralState>(
  (ref) {
    final repo = ref.watch(referralRepositoryProvider);
    return ReferralNotifier(repo);
  },
);

/// Friends + totals (earned / on hold) for Pezvo Cash and Profile. Null on
/// error or while signed out.
final referralFriendsProvider = FutureProvider<ReferralFriendsModel?>((
  ref,
) async {
  final repo = ref.watch(referralRepositoryProvider);
  final friends = await repo.getFriends();
  if (friends != null) return friends;
  final stats = await repo.getMyCode();
  if (!stats.success) return null;
  final history = await repo.getHistory();
  return ReferralFriendsModel.fromHistory(
    history.data ?? const [],
    stats: stats.data,
  );
});
