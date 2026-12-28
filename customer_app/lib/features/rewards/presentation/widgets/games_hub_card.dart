import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/rewards_provider.dart';
import '../screens/bubble_pop_screen.dart';
import '../screens/sock_match_screen.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import '../../domain/reward_texts.dart';

class GamesHubCard extends ConsumerWidget {
  const GamesHubCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    // Admin can switch games off (Settings → Rewards (₹)).
    if (!config.gamesEnabled) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 2),
          child: Row(
            children: [
              Icon(
                Icons.sports_esports_rounded,
                size: 22,
                color: GoldTones.text(context),
              ),
              SizedBox(width: 8),
              Text(
                'Play & Earn',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(46, 0, 16, 10),
          child: Text(
            gameWinText(config),
            style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
          ),
        ),
        // Two equal cards spanning the full width, aligned with the cards
        // above and below.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _GameCard(
                    gameType: 'bubble_pop',
                    title: 'Bubble Pop',
                    subtitle: 'Pop bubbles, win Pezvo Cash',
                    icon: Icons.bubble_chart_rounded,
                    gradient: const [Color(0xFF07627A), Color(0xFF044F60)],
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const BubblePopScreen(),
                          ),
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _GameCard(
                    gameType: 'sock_match',
                    title: 'Sock Match',
                    subtitle: 'Match the pairs',
                    icon: Icons.join_inner_rounded,
                    gradient: const [Color(0xFF0B5A6B), Color(0xFF033F4D)],
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SockMatchScreen(),
                          ),
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GameCard extends ConsumerWidget {
  final String gameType;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;
  final VoidCallback onTap;

  const _GameCard({
    required this.gameType,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(gameStatusProvider(gameType));
    final status = statusAsync.valueOrNull;
    final playsLeft =
        status == null ? null : (status.maxPlaysPerDay - status.playsToday);
    // Daily ₹ limit reached across all games: still playable for fun.
    final dayCapHit =
        status != null &&
        status.rupeesLeftToday != null &&
        status.rupeesLeftToday! <= 0 &&
        status.rupeesEarnedToday > 0;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 168),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: AppColors.gold, width: 1.6),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: gradient.last.withOpacity(0.25),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: .12),
                border: Border.all(color: GoldTones.light, width: 1.2),
              ),
              child: Icon(icon, color: GoldTones.light, size: 24),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                color: Colors.white.withOpacity(0.85),
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                playsLeft == null
                    ? 'Play \u{2192}'
                    : status!.gamesEnabled == false
                    ? 'Taking a break'
                    : (playsLeft > 0
                        ? (dayCapHit
                            ? 'Won ₹${status.rupeesEarnedToday} today'
                            : '$playsLeft plays left')
                        : 'Back tomorrow'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
