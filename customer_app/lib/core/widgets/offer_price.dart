import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import 'gold.dart' show rupees;

/// "~~₹22~~ ₹16" — the crossed list price and the offer price. With no
/// offer (price == list) it shows the plain price. The crossed price is only
/// ever the real list price from the catalogue.
class OfferPriceText extends StatelessWidget {
  const OfferPriceText({
    super.key,
    required this.price,
    required this.list,
    this.unit = '',
    this.size = 15,
    this.color,
    this.wasColor,
    this.offerColor,
  });

  final double price;
  final double list;
  final String unit;
  final double size;
  final Color? color;
  final Color? wasColor;
  final Color? offerColor;

  bool get hasOffer => price < list;

  @override
  Widget build(BuildContext context) {
    final base = color ?? DefaultTextStyle.of(context).style.color;
    return Text.rich(
      TextSpan(
        children: [
          if (hasOffer)
            TextSpan(
              text: '${rupees(list)} ',
              style: TextStyle(
                fontSize: size * .8,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.lineThrough,
                // A thick strike in the same ink, so the crossed price can
                // never be read as a second price (even on dark cards).
                decorationThickness: 2.2,
                decorationColor: wasColor ?? base?.withValues(alpha: .6),
                color: wasColor ?? base?.withValues(alpha: .6),
              ),
            ),
          TextSpan(
            text: rupees(price),
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              color: hasOffer ? (offerColor ?? AppColors.red) : base,
            ),
          ),
          if (unit.isNotEmpty)
            TextSpan(
              text: unit,
              style: TextStyle(
                fontSize: size * .72,
                fontWeight: FontWeight.w500,
                color: base?.withValues(alpha: .7),
              ),
            ),
        ],
      ),
      maxLines: 1,
      semanticsLabel:
          hasOffer ? '${rupees(price)}, was ${rupees(list)}' : rupees(price),
    );
  }
}

/// Small red "25% OFF" pill for a live offer.
class OfferBadge extends StatelessWidget {
  const OfferBadge(this.text, {super.key, this.small = false});

  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.red,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: TextStyle(
        color: Colors.white,
        fontSize: small ? 9.5 : 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: .2,
      ),
    ),
  );
}
