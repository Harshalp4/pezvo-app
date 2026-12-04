import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/models/rewards_models.dart';
import '../providers/rewards_provider.dart';

/// Offers & coupons: the customer's own coupons, offers open to everyone, and
/// a "have a code?" box. Choosing one applies it to the next booking (the
/// summary still checks it against the bill).
class OffersScreen extends ConsumerStatefulWidget {
  const OffersScreen({super.key});

  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _apply(String code) {
    final c = code.trim().toUpperCase();
    if (c.isEmpty) return;
    ref.read(createOrderFlowProvider.notifier).setCouponCode(c);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$c will be applied to your next booking'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final applied = ref.watch(
      createOrderFlowProvider.select((f) => f.couponCode),
    );
    final now = DateTime.now();
    final mine =
        (ref.watch(couponsProvider).valueOrNull ?? const <CouponModel>[])
            .where((x) => !x.isUsed && x.expiresAt.isAfter(now))
            .toList()
          ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
    final promos = ref.watch(activePromosProvider).valueOrNull ?? const [];

    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Text(
        t,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'Offers & coupons',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(couponsProvider);
          ref.invalidate(activePromosProvider);
          await ref.read(couponsProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontSize: 16),
                    onSubmitted: _apply,
                    decoration: InputDecoration(
                      hintText: 'Have a code? Enter it here',
                      prefixIcon: const Icon(Icons.local_offer_outlined),
                      filled: true,
                      fillColor: c.surface,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: c.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: c.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => _apply(_code.text),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(84, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Apply'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'The best coupon is applied automatically at checkout. Pick one '
              'here to use it instead.',
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
            section('Your coupons'),
            if (mine.isEmpty)
              _Empty(
                text:
                    'No coupons yet. Scratch cards after each delivery and the '
                    'wardrobe passport add them here.',
              )
            else
              for (final x in mine)
                _Ticket(
                  big: x.displayValue.replaceAll(' OFF', ''),
                  small: x.displayValue.contains('OFF') ? 'OFF' : '',
                  code: x.code,
                  line:
                      x.minOrderAmount > 0
                          ? 'Min order ${rupees(x.minOrderAmount)}'
                          : 'No minimum order',
                  expires: x.expiresAt,
                  applied: applied == x.code,
                  onUse: () => _apply(x.code),
                ),
            section('Offers for everyone'),
            if (promos.isEmpty)
              _Empty(text: 'No public offers right now. Check back soon.')
            else
              for (final p in promos)
                _Ticket(
                  big: p.headline.replaceAll(' OFF', ''),
                  small: 'OFF',
                  code: p.code,
                  line: [
                    if (p.title.isNotEmpty) p.title,
                    if (p.minOrderAmount > 0) 'Min ${rupees(p.minOrderAmount)}',
                    if (p.maxDiscountAmount != null)
                      'Up to ${rupees(p.maxDiscountAmount!)}',
                  ].join(' · '),
                  applied: applied == p.code,
                  onUse: () => _apply(p.code),
                ),
          ],
        ),
      ),
    );
  }
}

/// Coupon as a ticket: gold-tint stub, dashed tear line, details and a
/// Use / Applied button.
class _Ticket extends StatelessWidget {
  const _Ticket({
    required this.big,
    required this.small,
    required this.code,
    required this.line,
    required this.applied,
    required this.onUse,
    this.expires,
  });
  final String big, small, code, line;
  final DateTime? expires;
  final bool applied;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final daysLeft = expires?.difference(DateTime.now()).inDays;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: applied ? AppColors.gold : c.cardBorder,
            width: applied ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 82,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: dark ? .16 : .18),
                  border: const Border(
                    right: BorderSide(color: AppColors.gold, width: 1.5),
                  ),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FittedBox(
                      child: Text(
                        big,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: GoldTones.text(context),
                        ),
                      ),
                    ),
                    if (small.isNotEmpty)
                      Text(
                        small,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: GoldTones.text(context),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        code,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .5,
                          color: c.textPrimary,
                        ),
                      ),
                      if (line.isNotEmpty)
                        Text(
                          line,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textSecondary,
                          ),
                        ),
                      if (daysLeft != null)
                        Text(
                          daysLeft <= 0
                              ? 'Expires today'
                              : 'Expires in $daysLeft day${daysLeft == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color:
                                daysLeft <= 3
                                    ? GoldTones.text(context)
                                    : c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child:
                      applied
                          ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 18,
                                color: GoldTones.text(context),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Applied',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: GoldTones.text(context),
                                ),
                              ),
                            ],
                          )
                          : OutlinedButton(
                            onPressed: onUse,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(64, 40),
                              foregroundColor: c.primary,
                              side: BorderSide(color: c.primary, width: 1.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Use'),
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

class _Empty extends StatelessWidget {
  const _Empty({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.cardBorder),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 13.5, color: context.colors.textSecondary),
    ),
  );
}
