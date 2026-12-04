import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../data/rewards_repository.dart';
import '../../domain/models/rewards_models.dart';

final rewardsRepositoryProvider = Provider<RewardsRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return RewardsRepository(dio: dio);
});

final rewardsHubProvider = FutureProvider<RewardsHubModel?>((ref) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getRewardsHub();
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return null;
});

final spinStatusProvider = FutureProvider<SpinStatusModel?>((ref) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getSpinStatus();
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return null;
});

final streakProvider = FutureProvider<StreakModel?>((ref) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getStreak();
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return null;
});

final scratchCardsProvider = FutureProvider<List<ScratchCardModel>>((
  ref,
) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getScratchCards();
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return [];
});

final gameStatusProvider = FutureProvider.family<GameStatusModel?, String>((
  ref,
  gameType,
) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getGameStatus(gameType);
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return null;
});

final couponsProvider = FutureProvider<List<CouponModel>>((ref) async {
  final repo = ref.watch(rewardsRepositoryProvider);
  final response = await repo.getActiveCoupons();
  if (response.isSuccess && response.data != null) {
    return response.data!;
  }
  return [];
});
