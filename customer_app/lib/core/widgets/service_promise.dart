import 'package:flutter/material.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// One slim line with the service promise: turnaround, express, free pickup.
/// Used on home (under the service tiles) and at the top of a service page,
/// instead of a large hero card.
class ServicePromiseStrip extends StatelessWidget {
  const ServicePromiseStrip({
    super.key,
    required this.readyIn,
    this.expressHours,
  });

  /// e.g. "48 hrs" or "3 days".
  final String readyIn;

  /// Hours for express; null hides it (e.g. specialty items).
  final int? expressHours;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = GoldTones.text(context);
    Widget item(IconData icon, String text, {bool strong = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: ink),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
            color: strong ? c.textPrimary : c.textSecondary,
          ),
        ),
      ],
    );
    Widget dot() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Container(
        width: 3,
        height: 3,
        decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
      ),
    );

    return Semantics(
      label: [
        'Ready in $readyIn',
        if (expressHours != null) 'Express in $expressHours hours',
        'Free pickup and delivery',
      ].join(', '),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.gold.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.gold.withValues(alpha: .45)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              item(Icons.schedule_rounded, 'Ready in $readyIn', strong: true),
              if (expressHours != null) ...[
                dot(),
                item(Icons.bolt_rounded, 'Express $expressHours hrs'),
              ],
              dot(),
              item(Icons.local_shipping_outlined, 'Free pickup'),
            ],
          ),
        ),
      ),
    );
  }
}
