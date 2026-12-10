import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../screens/win_celebration_screen.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class ScratchCardsStrip extends ConsumerStatefulWidget {
  const ScratchCardsStrip({super.key});

  @override
  ConsumerState<ScratchCardsStrip> createState() => _ScratchCardsStripState();
}

class _ScratchCardsStripState extends ConsumerState<ScratchCardsStrip> {
  bool _isRevealing = false;

  Future<void> _revealFirst() async {
    final cards = ref.read(scratchCardsProvider).valueOrNull ?? [];
    final unrevealed = cards.where((c) => !c.isRevealed).toList();
    if (unrevealed.isEmpty || _isRevealing) return;

    setState(() => _isRevealing = true);

    final repo = ref.read(rewardsRepositoryProvider);
    final response = await repo.revealScratchCard(unrevealed.first.id);

    if (!mounted) return;

    if (response.isSuccess && response.data != null) {
      HapticFeedback.heavyImpact();
      ref.invalidate(scratchCardsProvider);
      ref.invalidate(rewardsHubProvider);
      ref.invalidate(couponsProvider);

      final data = response.data!;
      final rt = data.rewardType;
      final rv = data.rewardValue;

      // Better luck — just show snackbar
      if (rt == '4' || rt == 'BetterLuck') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Better luck next time!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        String rewardText = data.message;
        String subtitle = 'on your next order';
        if (rt == '0' || rt == 'PercentDiscount') {
          rewardText = '${rv.toInt()}% OFF';
        } else if (rt == '1' || rt == 'FlatDiscount') {
          rewardText = '\u{20B9}${rv.toInt()} OFF';
        } else if (rt == '3' || rt == 'BonusCoins') {
          rewardText = '${rv.toInt()} Coins';
          subtitle = 'added to your balance';
        } else if (rt == '5' || rt == 'WalletCredit') {
          rewardText = '\u{20B9}${rv.toStringAsFixed(0)}';
          subtitle = 'added to your Pezvo wallet';
        }

        Navigator.of(context).push(
          MaterialPageRoute(
            builder:
                (_) => WinCelebrationScreen(
                  rewardText: rewardText,
                  subtitle: subtitle,
                  couponCode: data.couponCode,
                  // Expiry and min order from the coupon the server issued.
                  validityText: data.validityText,
                  source: 'scratch',
                ),
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(response.errorMessage),
          backgroundColor: AppColors.red,
        ),
      );
    }

    if (mounted) setState(() => _isRevealing = false);
  }

  @override
  Widget build(BuildContext context) {
    final cardsAsync = ref.watch(scratchCardsProvider);
    final cards = cardsAsync.valueOrNull ?? [];
    final unrevealed = cards.where((c) => !c.isRevealed).toList();

    final count = unrevealed.length;

    final bool hasCards = count > 0;
    final title =
        hasCards
            ? 'You have $count scratch card${count == 1 ? '' : 's'}!'
            : 'Scratch & Win';
    final subtitle =
        hasCards
            ? (count == 1
                ? 'From your last order \u{2014} reveal your reward'
                : 'From your orders \u{2014} reveal your rewards')
            : 'Complete an order to earn scratch cards!';

    return GestureDetector(
      onTap: hasCards ? _revealFirst : null,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Row(
          children: [
            // Ticket icon with amber diagonal stripes
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: CustomPaint(
                painter: _StripedBgPainter(),
                child: const SizedBox(
                  width: 64,
                  height: 64,
                  child: Center(
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 30,
                      color: Color(0xFF30200B),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            if (hasCards) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child:
                    _isRevealing
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                        : const Text(
                          'Scratch \u{2192}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Paints diagonal amber stripes matching the screenshot's scratch card icon bg.
class _StripedBgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Base amber fill
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFD4A35B),
    );

    // Diagonal lighter stripes
    final stripePaint =
        Paint()
          ..color = const Color(0xFFE3BD7D)
          ..strokeWidth = 6
          ..style = PaintingStyle.stroke;

    const spacing = 12.0;
    final total = size.width + size.height;
    for (double d = -total; d < total; d += spacing) {
      canvas.drawLine(
        Offset(d, 0),
        Offset(d + size.height, size.height),
        stripePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
