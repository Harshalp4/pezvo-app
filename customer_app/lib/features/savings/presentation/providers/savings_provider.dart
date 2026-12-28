import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/savings_repository.dart';
import '../../domain/models/savings_model.dart';

// ── Savings state ──────────────────────────────────────────────────────────────

class SavingsState {
  final bool isLoading;
  final String? error;
  final SavingsModel? savings;

  const SavingsState({this.isLoading = false, this.error, this.savings});

  SavingsState copyWith({
    bool? isLoading,
    String? error,
    SavingsModel? savings,
  }) {
    return SavingsState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      savings: savings ?? this.savings,
    );
  }
}

// ── Notifier ───────────────────────────────────────────────────────────────────

class SavingsNotifier extends StateNotifier<SavingsState> {
  final SavingsRepository _repo;

  SavingsNotifier(this._repo) : super(const SavingsState());

  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, error: null);
    final res = await _repo.getSavings();
    state = state.copyWith(
      isLoading: false,
      savings: res.data,
      error: res.success ? null : res.message,
    );
  }

  Future<void> refresh() => loadAll();
}

// ── Providers ──────────────────────────────────────────────────────────────────

final savingsProvider = StateNotifierProvider<SavingsNotifier, SavingsState>((
  ref,
) {
  final repo = ref.watch(savingsRepositoryProvider);
  return SavingsNotifier(repo);
});
