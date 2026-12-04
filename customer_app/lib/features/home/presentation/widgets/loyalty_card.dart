import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/home_provider.dart';

class LoyaltyCard extends ConsumerWidget {
  const LoyaltyCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coinAsync = ref.watch(coinBalanceProvider);

    return coinAsync.when(
      loading: () => _LoyaltyShimmer(),
      error:
          (_, __) => _LoyaltyContent(
            balance: 0,
            tier: 'Silver',
            coinsToNextTier: 500,
            nextTierName: 'Gold',
            progressValue: 0.0,
            rupeesEquivalent: '\u{20B9}0',
          ),
      data:
          (state) => _LoyaltyContent(
            balance: state.balance,
            tier: state.tier,
            coinsToNextTier: state.coinsToNextTier,
            nextTierName: state.nextTierName,
            progressValue: state.progressToNextTier(),
            rupeesEquivalent: state.rupeesEquivalent,
          ),
    );
  }
}

class _LoyaltyContent extends StatelessWidget {
  final int balance;
  final String tier;
  final int coinsToNextTier;
  final String nextTierName;
  final double progressValue;
  final String rupeesEquivalent;

  const _LoyaltyContent({
    required this.balance,
    required this.tier,
    required this.coinsToNextTier,
    required this.nextTierName,
    required this.progressValue,
    required this.rupeesEquivalent,
  });

  Color get _tierColor {
    switch (tier.toLowerCase()) {
      case 'gold':
        return AppColors.amber;
      case 'platinum':
        return const Color(0xFFE5E4E2);
      case 'diamond':
        return const Color(0xFF60A5FA);
      default:
        return AppColors.textSecondary;
    }
  }

  String get _formattedBalance {
    if (balance >= 1000) {
      final t = balance ~/ 1000;
      final r = balance % 1000;
      return '$t,${r.toString().padLeft(3, '0')}';
    }
    return balance.toString();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push('/home/savings'),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1A1A2E), Color(0xFF16213E)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1A1A2E).withOpacity(0.4),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                const Text('\u{1F48E}', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 6),
                Text(
                  'Pezvo Rewards',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                // Tier badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _tierColor.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _tierColor.withOpacity(0.5),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_rounded, size: 12, color: _tierColor),
                      const SizedBox(width: 3),
                      Text(
                        tier.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: _tierColor,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Big coin number + value
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _formattedBalance,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -1,
                    height: 1,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'coins \u{2022} $rupeesEquivalent',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white.withOpacity(0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Progress bar
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progressValue,
                minHeight: 7,
                backgroundColor: Colors.white.withOpacity(0.1),
                valueColor: AlwaysStoppedAnimation<Color>(_tierColor),
              ),
            ),

            const SizedBox(height: 8),

            // Progress label
            Text(
              coinsToNextTier > 0
                  ? '$coinsToNextTier more coins to $nextTierName'
                  : 'Max tier reached!',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withOpacity(0.4),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoyaltyShimmer extends StatefulWidget {
  @override
  State<_LoyaltyShimmer> createState() => _LoyaltyShimmerState();
}

class _LoyaltyShimmerState extends State<_LoyaltyShimmer>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _anim = Tween<double>(
      begin: -1.0,
      end: 2.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          height: 150,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment(_anim.value - 1, 0),
              end: Alignment(_anim.value, 0),
              colors: const [
                Color(0xFF1A1A2E),
                Color(0xFF2A2A4E),
                Color(0xFF1A1A2E),
              ],
            ),
          ),
        );
      },
    );
  }
}
