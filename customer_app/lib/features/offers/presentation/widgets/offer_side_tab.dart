import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/offer_ribbon.dart';
import '../offer_actions.dart';
import '../providers/offer_ribbons_provider.dart';
import 'offer_palette.dart';
import 'offer_ribbon_bar.dart' show OfferCountdownChip;

/// Vertical gold "OFFERS" tab on the right edge of Home with a count badge.
/// Opens a sheet listing every side-tab ribbon. Place inside a [Stack].
class OfferSideTab extends ConsumerWidget {
  const OfferSideTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ribbons = ref.watch(offerSideTabRibbonsProvider);
    if (ribbons.isEmpty) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: '${ribbons.length} offers. Open offers',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => showOfferSheet(context, ref),
        child: SizedBox(
          width: 44, // tap target
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              Container(
                width: 30,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFC99446),
                      Color(0xFFE6BF7E),
                      Color(0xFFC99446),
                    ],
                  ),
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(10),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 6,
                      offset: Offset(-1, 2),
                    ),
                  ],
                ),
                child: const RotatedBox(
                  quarterTurns: 3,
                  child: Text(
                    'OFFERS',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: OfferPalette.goldText,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -8,
                right: 18,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  height: 18,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(
                    '${ribbons.length}',
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [context] and [ref] belong to the screen under the sheet; the APPLY action
/// runs with them after the sheet closes.
Future<void> showOfferSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _OfferSheet(hostContext: context, hostRef: ref),
  );
}

class _OfferSheet extends ConsumerWidget {
  const _OfferSheet({required this.hostContext, required this.hostRef});
  final BuildContext hostContext;
  final WidgetRef hostRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final ribbons = ref.watch(offerSideTabRibbonsProvider);
    final code = ref.watch(createOrderFlowProvider.select((f) => f.couponCode));
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * .7,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            'Offers for you',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          for (final r in ribbons) ...[
            _OfferRow(
              ribbon: r,
              applied: r.isApplied(code),
              onAction: () {
                Navigator.of(context).pop();
                if (hostContext.mounted) {
                  runOfferAction(hostContext, hostRef, r, screen: 'home');
                }
              },
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _OfferRow extends StatelessWidget {
  const _OfferRow({
    required this.ribbon,
    required this.applied,
    required this.onAction,
  });
  final OfferRibbon ribbon;
  final bool applied;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = OfferPalette.of(context, OfferStyle.cream);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: .6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.local_offer_rounded, color: AppColors.gold),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ribbon.text,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                if (ribbon.hasCode || ribbon.showCountdown)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        if (ribbon.hasCode)
                          Text(
                            ribbon.code!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .8,
                              color: c.textSecondary,
                            ),
                          ),
                        OfferCountdownChip(ribbon: ribbon, palette: p),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (applied)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'APPLIED',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: c.green,
                ),
              ),
            )
          else if (ribbon.actionType != OfferAction.none)
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(72, 44),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              child: Text(
                ribbon.actionType == OfferAction.applyCode ? 'APPLY' : 'VIEW',
              ),
            ),
        ],
      ),
    );
  }
}
