import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/offer_ribbon.dart';
import '../providers/offer_ribbons_provider.dart';
import 'offer_palette.dart';

enum SashSize { small, big }

enum SashColor { gold, teal }

/// A diagonal ribbon across the top-right corner of a card.
///
/// Place it at the top-right of a [Stack]; it clips itself to its square
/// (with the card's corner [radius]) so it never spills out of the card.
class CornerSash extends StatelessWidget {
  const CornerSash({
    super.key,
    required this.label,
    this.color = SashColor.gold,
    this.size = SashSize.big,
    this.radius = 0,
  });

  final String label;
  final SashColor color;
  final SashSize size;

  /// Corner radius of the card underneath.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final big = size == SashSize.big;
    final side = big ? 96.0 : 62.0;
    final band = big ? 22.0 : 15.0;
    final length = side * 1.5;
    final teal = color == SashColor.teal;
    return Semantics(
      label: 'Offer: $label',
      container: true,
      excludeSemantics: true,
      child: IgnorePointer(
        child: ClipRRect(
          borderRadius: BorderRadius.only(topRight: Radius.circular(radius)),
          child: SizedBox(
            width: side,
            height: side,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                // Band centreline cuts the top edge at side/2 and the right
                // edge at side/2; its midpoint is (0.75·side, 0.25·side).
                Positioned(
                  left: side * .75 - length / 2,
                  top: side * .25 - band / 2,
                  width: length,
                  height: band,
                  child: Transform.rotate(
                    angle: math.pi / 4,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: teal ? AppColors.primary : null,
                        gradient: teal ? null : OfferPalette.goldGradient,
                        // Gold edges keep a teal sash visible on teal cards.
                        border:
                            teal
                                ? const Border(
                                  top: BorderSide(
                                    color: AppColors.gold,
                                    width: 1.4,
                                  ),
                                  bottom: BorderSide(
                                    color: AppColors.gold,
                                    width: 1.4,
                                  ),
                                )
                                : null,
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: SizedBox(
                        width: side * .62,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label.toUpperCase(),
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: big ? 10.5 : 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .6,
                              color:
                                  teal
                                      ? OfferPalette.tealLight
                                      : OfferPalette.goldText,
                            ),
                          ),
                        ),
                      ),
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

SashColor _sashColor(OfferRibbon r) =>
    r.style == OfferStyle.teal ? SashColor.teal : SashColor.gold;

Widget _withSash(
  Widget child,
  OfferRibbon? ribbon,
  SashSize size,
  double radius,
) {
  if (ribbon == null) return child;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned(
        top: 0,
        right: 0,
        child: CornerSash(
          label: ribbon.cornerLabel!,
          color: _sashColor(ribbon),
          size: size,
          radius: radius,
        ),
      ),
    ],
  );
}

/// Adds a small sash to a service card when a live ribbon targets it.
class OfferServiceSash extends ConsumerWidget {
  const OfferServiceSash({
    super.key,
    required this.serviceId,
    required this.child,
    this.radius = 16,
    this.size = SashSize.small,
  });

  final String serviceId;
  final Widget child;
  final double radius;
  final SashSize size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _withSash(
    child,
    ref.watch(offerSashForServiceProvider(serviceId)),
    size,
    radius,
  );
}

/// Adds the big sash to the Home "book a pickup" card.
class OfferBookCardSash extends ConsumerWidget {
  const OfferBookCardSash({super.key, required this.child, this.radius = 22});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _withSash(
    child,
    ref.watch(offerBookCardSashProvider),
    SashSize.big,
    radius,
  );
}

/// Adds a sash to the coins / wallet card (Profile and Rewards).
class OfferRewardsSash extends ConsumerWidget {
  const OfferRewardsSash({super.key, required this.child, this.radius = 14});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _withSash(
    child,
    ref.watch(offerRewardsCardSashProvider),
    SashSize.big,
    radius,
  );
}
