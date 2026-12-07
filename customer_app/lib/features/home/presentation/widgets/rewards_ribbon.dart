import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_config_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../rewards/presentation/providers/rewards_provider.dart';

/// Gold ribbon fixed to the bottom of Home, just above the tab bar, so
/// there's always something to play or claim:
///  1. a delivered order's scratch card waiting to be scratched
///  2. today's free spin
///  3. otherwise a standing nudge to the Rewards tab
/// Tapping it opens the Rewards tab.
class HomeRewardsRibbon extends ConsumerWidget {
  const HomeRewardsRibbon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    if (!ref.watch(authProvider).isAuthenticated ||
        !config.homeRewardsRibbonEnabled) {
      return const SizedBox.shrink();
    }

    final scratch =
        (ref.watch(scratchCardsProvider).valueOrNull ?? const [])
            .where((c) => !c.isRevealed)
            .length;
    final canSpin = ref.watch(spinStatusProvider).valueOrNull?.canSpin ?? false;

    // Wording comes from admin Settings (Home rewards ribbon).
    final IconData icon;
    final String text;
    final String cta;
    if (scratch > 0) {
      icon = Icons.card_giftcard_rounded;
      text = config.homeRibbonScratchText
          .replaceAll('{n}', '$scratch')
          .replaceAll('card(s)', scratch == 1 ? 'card' : 'cards');
      cta = 'SCRATCH';
    } else if (canSpin) {
      icon = Icons.casino_rounded;
      text = config.homeRibbonSpinText;
      cta = 'SPIN';
    } else {
      icon = Icons.emoji_events_rounded;
      text = config.homeRibbonText.trim();
      cta = 'REWARDS';
    }
    if (text.trim().isEmpty) return const SizedBox.shrink();

    return Semantics(
      button: true,
      label: '$text. Open Rewards',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.go('/home/rewards'),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFFC99446),
                  Color(0xFFE6BF7E),
                  Color(0xFFC99446),
                ],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0xFF044F60),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 16, color: const Color(0xFFF2D9B0)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF30200B),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF30200B),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    cta,
                    style: const TextStyle(
                      color: Color(0xFFF7E3BF),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .7,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
