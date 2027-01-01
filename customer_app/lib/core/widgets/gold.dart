import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// Pezvo's gold accent rules (see the gold wireframe):
/// gold marks something the customer earned. Teal stays the action colour.
///
/// * [GoldEdge]: a thin gradient-gold border for the ONE card that leads a
///   screen (Book again, wallet balance, scratch card). Never more than one
///   per screen.
/// * [goldButtonStyle]: white button with a gold outline in light mode, solid
///   gold in dark mode (gold contrasts better on dark).
/// * Gold-coloured text on light backgrounds uses [GoldTones.ink] (#896026,
///   5.1:1) — never [AppColors.gold] (2.1:1).
class GoldTones {
  static const gold = AppColors.gold; // #D4A35B fills, borders, icons
  static const ink = AppColors.accent; // #896026 gold text on light
  static const deep = AppColors.goldInk; // #30200B text on gold
  static const light = Color(0xFFF2D9B0); // gold text on teal / dark
  static const tint = AppColors.accentLight; // #F5EBDC reward backgrounds

  /// Gold text colour that reads on the current background.
  static Color text(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFE0B978)
          : ink;
}

class GoldEdge extends StatelessWidget {
  const GoldEdge({
    super.key,
    required this.child,
    this.radius = 20,
    this.width = 2,
  });

  final Widget child;
  final double radius;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(width),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF2D9B0),
            AppColors.gold,
            Color(0xFFA87A35),
            Color(0xFFE9C98F),
          ],
          stops: [0, .4, .7, 1],
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - width),
        child: child,
      ),
    );
  }
}

/// Primary action sitting on a teal/gold-edged card.
ButtonStyle goldButtonStyle(BuildContext context, {double height = 50}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return FilledButton.styleFrom(
    backgroundColor: dark ? AppColors.gold : Colors.white,
    foregroundColor: dark ? GoldTones.deep : AppColors.primary,
    minimumSize: Size(double.infinity, height),
    side: BorderSide(color: AppColors.gold, width: dark ? 0 : 1.5),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: const TextStyle(
      fontFamily: 'Rubik',
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// Small round gold coin used next to Pezvo Cash amounts.
class GoldCoin extends StatelessWidget {
  const GoldCoin({super.key, this.size = 20, this.symbol = '₹'});
  final double size;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(-.3, -.4),
          colors: [Color(0xFFF2D9B0), AppColors.gold, Color(0xFFA87A35)],
          stops: [0, .6, 1],
        ),
      ),
      child: Text(
        symbol,
        style: TextStyle(
          fontSize: size * .52,
          fontWeight: FontWeight.w700,
          color: GoldTones.deep,
          height: 1,
        ),
      ),
    );
  }
}

/// "₹1,240" — whole rupees with Indian grouping.
String rupees(double v) {
  final whole = v.round();
  final s = whole.abs().toString();
  if (s.length <= 3) return '${whole < 0 ? '−' : ''}₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${whole < 0 ? '−' : ''}₹${parts.join(',')},$last3';
}

/// Pezvo's premium card: a deep-teal fill (soft top-left light) inside a
/// gradient gold edge, with a gentle teal shadow. Content goes inside in
/// white / light gold. Used for service tiles, service rows, order cards and
/// the leading cards on home, wallet and rewards.
class PremiumCard extends StatelessWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
    this.onTap,
    this.dimmed = false,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  /// Quieter version (e.g. cancelled orders).
  final bool dimmed;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill =
        dark
            ? const [Color(0xFF143A43), Color(0xFF0F2F36)]
            : const [Color(0xFF07627A), AppColors.primary];
    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: (dark ? Colors.black : AppColors.primary).withValues(
              alpha: dimmed ? .05 : (dark ? .35 : .16),
            ),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: GoldEdge(
        radius: radius,
        width: 1.6,
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: fill,
              ),
            ),
            child: InkWell(
              onTap: onTap,
              splashColor: AppColors.gold.withValues(alpha: .15),
              highlightColor: Colors.white.withValues(alpha: .04),
              child: Padding(
                padding: padding,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: IconTheme.merge(
                    data: const IconThemeData(color: Colors.white),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (dimmed) card = Opacity(opacity: .62, child: card);
    if (semanticLabel != null) {
      card = Semantics(
        button: onTap != null,
        label: semanticLabel,
        excludeSemantics: true,
        child: card,
      );
    }
    return card;
  }
}

/// Soft white text on a premium card.
const premiumSoft = Color(0xD9FFFFFF);

/// Price pill: "₹79/pc". [onTeal] for use inside a [PremiumCard].
class GoldPriceTag extends StatelessWidget {
  const GoldPriceTag({
    super.key,
    required this.price,
    this.unit = '',
    this.onTeal = false,
    this.large = false,
    this.was,
  });

  final String price;

  /// List price before a live offer ("₹22"), shown crossed out before
  /// [price]. Only ever the real list price.
  final String? was;
  final String unit;
  final bool onTeal;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final ink = onTeal ? GoldTones.light : GoldTones.text(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: onTeal ? .22 : .16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: onTeal ? 1 : .6),
        ),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            if (was != null)
              TextSpan(
                text: '$was ',
                style: TextStyle(
                  fontSize: large ? 12 : 11,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.lineThrough,
                  color: ink.withValues(alpha: .65),
                ),
              ),
            TextSpan(
              text: price,
              style: TextStyle(
                fontSize: large ? 14.5 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (unit.isNotEmpty)
              TextSpan(
                text: unit,
                style: TextStyle(
                  fontSize: large ? 11.5 : 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        maxLines: 1,
        style: TextStyle(color: ink),
      ),
    );
  }
}
