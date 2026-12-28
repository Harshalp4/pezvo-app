import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/gold.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../data/engagement.dart';
import '../../../home/presentation/widgets/home_engagement.dart'
    show DeliveredScratchCard;
import '../providers/rewards_provider.dart';
import '../widgets/spin_wheel_card.dart';
import '../widgets/daily_streak_card.dart';
import '../widgets/scratch_cards_strip.dart';
import '../widgets/coupons_list.dart';
import '../widgets/free_order_card.dart';
import '../widgets/games_hub_card.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import '../../../offers/presentation/widgets/corner_sash.dart';
import '../../../offers/presentation/widgets/offer_ribbon_bar.dart';

class RewardsHubScreen extends ConsumerWidget {
  const RewardsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        // Opened from Home, Account, banners and the tour; always offer a
        // way back (to where we came from, else Home).
        // A tab now: a back arrow only when something pushed this screen.
        automaticallyImplyLeading: false,
        leading:
            !context.canPop()
                ? null
                : IconButton(
                  tooltip: 'Back',
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: c.textPrimary,
                  ),
                  onPressed: () => context.pop(),
                ),
        titleSpacing: 0,
        title: Text(
          'Rewards',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: c.textPrimary,
          ),
        ),
      ),
      body: RefreshIndicator(
        color: c.primary,
        onRefresh: () async {
          ref.invalidate(rewardsHubProvider);
          ref.invalidate(spinStatusProvider);
          ref.invalidate(streakProvider);
          ref.invalidate(scratchCardsProvider);
          ref.invalidate(couponsProvider);
          ref.invalidate(gameStatusProvider('bubble_pop'));
          ref.invalidate(gameStatusProvider('sock_match'));
          refreshEngagement(ref);
          await Future.delayed(const Duration(milliseconds: 500));
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              const OfferRibbonBar(
                screen: 'rewards',
                margin: EdgeInsets.fromLTRB(16, 0, 16, 12),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                // Sash on the wallet card when an offer asks for it.
                child: OfferRewardsSash(
                  radius: 18,
                  child: _WalletAndProgress(),
                ),
              ),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: DeliveredScratchCard(),
              ),
              const SizedBox(height: 4),
              // Daily streak
              const DailyStreakCard(),
              const SizedBox(height: 16),
              // Spin wheel
              const SpinWheelCard(compact: true),
              const SizedBox(height: 20),
              // Play & Earn games
              const GamesHubCard(),
              const SizedBox(height: 20),
              // Scratch cards (all, including revealed)
              const ScratchCardsStrip(),
              const SizedBox(height: 16),
              // Stamp card: every 6th order free
              const FreeOrderCard(),
              const SizedBox(height: 16),
              // Active coupons
              const CouponsList(),
              Center(
                child: TextButton(
                  onPressed: () => context.push('/offers'),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  child: const Text(
                    'See all offers & coupons →',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pezvo Cash leads as the premium card; Refer & Earn and passport sit under
/// it as two premium tiles.
class _WalletAndProgress extends ConsumerWidget {
  const _WalletAndProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(rewardsSummaryProvider).valueOrNull;
    final balance = summary?.walletBalance ?? 0;
    final config = ref.watch(appConfigProvider);
    final refer = config.referralRewardRupees;
    final perOrder = config.walletMaxRupeesPerOrder;
    final need = summary?.passportRequired ?? 5;
    final have = (summary?.passportEarned ?? 0).clamp(0, need);
    return Column(
      children: [
        PremiumCard(
          onTap: () => context.push('/wallet'),
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 16),
          semanticLabel: 'Pezvo Cash, ${rupees(balance)}. Open Pezvo Cash',
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pezvo Cash',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: GoldTones.light,
                      ),
                    ),
                    Text(
                      rupees(balance),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                      ),
                    ),
                    Text(
                      perOrder > 0
                          ? 'Use up to ${rupees(perOrder)} on each order'
                          : 'Used at your next checkout',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: premiumSoft,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: () => context.push('/wallet'),
                style: goldButtonStyle(context, height: 40).copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(84, 40)),
                ),
                child: const Text('Open'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: PremiumCard(
                  onTap: () => context.push('/referral'),
                  padding: const EdgeInsets.all(12),
                  semanticLabel: 'Refer and earn ₹$refer per friend',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const GoldCoin(size: 20),
                          const SizedBox(width: 7),
                          const Flexible(
                            child: Text(
                              'Refer & Earn',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      const SizedBox(height: 6),
                      Text(
                        refer > 0
                            ? 'Get ₹$refer per friend ›'
                            : 'Invite friends ›',
                        style: const TextStyle(
                          fontSize: 12,
                          color: premiumSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PremiumCard(
                  onTap: () => context.push('/rewards/passport'),
                  padding: const EdgeInsets.all(12),
                  semanticLabel: 'Wardrobe passport, $have of $need stamps',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Passport',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (var i = 0; i < need; i++) ...[
                            if (i > 0) const SizedBox(width: 3),
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color:
                                      i < have
                                          ? AppColors.gold
                                          : Colors.white.withValues(alpha: .35),
                                  width: 1.5,
                                ),
                              ),
                              child:
                                  i < have
                                      ? const Icon(
                                        Icons.check_rounded,
                                        size: 11,
                                        color: GoldTones.light,
                                      )
                                      : null,
                            ),
                          ],
                        ],
                      ),
                      const Spacer(),
                      const SizedBox(height: 6),
                      Text(
                        have >= need
                            ? 'Free order unlocked'
                            : '${need - have} to a free order',
                        style: const TextStyle(
                          fontSize: 12,
                          color: premiumSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
