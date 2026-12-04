import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:pezvo_app/core/onboarding/home_tour.dart';
import 'package:pezvo_app/core/onboarding/coach_tooltip.dart';
import 'package:pezvo_app/core/onboarding/tour_keys.dart';
import 'banner_card.dart';
import 'promo_carousel.dart';

class BusinessFirstHome extends ConsumerWidget {
  const BusinessFirstHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While a top banner is live, admin decides what happens to the
    // active-order card: hide it, show it below the banner, or keep it above.
    final hasTopBanner = (ref.watch(bannersProvider).valueOrNull ?? const [])
        .any((b) => b.slot == 'top');
    final mode = ref.watch(appConfigProvider).activeOrderWithBanner;
    final top = <Widget>[
      if (!hasTopBanner || mode == 'above') const _ActiveOrderCard(),
      // Admin-managed banners, slot "top". Takes no space when none is live.
      const PromoCarousel(),
      if (hasTopBanner && mode == 'below') const _ActiveOrderCard(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        ...top,
        const _BookingHero(),
        // "Book with AI" moved to the always-visible floating droplet on every
        // screen; the home strip was removed to reclaim space.
        const _TrustRow(),
        const _PopularServices(),
        // Admin-managed banner, slot "mid" (wide card).
        const HomeBannerSlot(slot: 'mid'),
        const _WeeklyOffer(),
        // Admin-managed banner, slot "strip" (slim bar).
        const HomeBannerSlot(slot: 'strip'),
        const _CompactRewards(),
        const SizedBox(height: 28),
      ],
    );
  }
}

class _ActiveOrderCard extends ConsumerWidget {
  const _ActiveOrderCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(activeOrderProvider).valueOrNull;
    if (order == null) return const SizedBox.shrink();

    final step = order.currentStep.clamp(0, 3);
    final status =
        order.statusLabel.isEmpty
            ? 'Your order is being processed'
            : order.statusLabel;

    return GestureDetector(
      onTap: () => context.push('/order/${order.orderId}/track'),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.primaryDark, AppColors.primary],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryDark.withOpacity(0.22),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFF71E0B7),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                const Text(
                  'ACTIVE ORDER',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Text(
                  order.orderNumber,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.68),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            Text(
              status,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _nextStepLabel(step),
              style: TextStyle(
                color: Colors.white.withOpacity(0.74),
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: List.generate(4, (index) {
                return Expanded(
                  child: Container(
                    height: 4,
                    margin: EdgeInsets.only(right: index == 3 ? 0 : 4),
                    decoration: BoxDecoration(
                      color:
                          index <= step
                              ? const Color(0xFF71E0B7)
                              : Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 13),
            Row(
              children: [
                Expanded(
                  child: Text(
                    order.estimatedDelivery?.isNotEmpty == true
                        ? 'Delivery ${order.estimatedDelivery}'
                        : 'Track your delivery progress',
                    style: const TextStyle(
                      color: Color(0xFFA8EFD4),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Text(
                  'Track order  →',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _nextStepLabel(int step) {
    return switch (step) {
      0 => 'Pickup confirmation follows next',
      1 => 'Professional cleaning follows next',
      2 => 'Quality check follows next',
      _ => 'Your order is heading back to you',
    };
  }
}

class _BookingHero extends StatelessWidget {
  const _BookingHero();

  @override
  Widget build(BuildContext context) {
    final showcase = ShowCaseWidget.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: context.colors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(
              Theme.of(context).brightness == Brightness.dark ? 0.18 : 0.05,
            ),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Fresh laundry, without\nthe laundry day.',
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontSize: 22,
                        height: 1.12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      'Choose a service or let our rider inspect and count at pickup.',
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: context.colors.surfaceLight,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.local_shipping_outlined,
                  color: context.colors.primary,
                  size: 27,
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Showcase.withWidget(
            key: TourKeys.bookPickup,
            height: 200,
            width: 290,
            targetBorderRadius: BorderRadius.circular(14),
            disableDefaultTargetGestures: true,
            container: CoachTooltip(
              step: 1,
              total: HomeTour.total,
              title: HomeTour.steps[1].title,
              body: HomeTour.steps[1].body,
              onNext: showcase.next,
              onSkip: showcase.dismiss,
            ),
            child: GestureDetector(
              onTap: () => context.push('/order/services'),
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: double.infinity,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // Logo blue CTA (green stays the app accent).
                  gradient: const LinearGradient(
                    colors: [AppColors.brandBlue, AppColors.brandBlueDark],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'Book a Pickup  →',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrustRow extends StatelessWidget {
  const _TrustRow();

  // (icon, title, subtitle, explainer shown in the info sheet)
  static const _items = [
    (
      Icons.photo_camera_outlined,
      'Photo proof',
      'When needed',
      'Our rider photographs your items at pickup so there\'s a clear record of everything we collect — your proof and peace of mind.',
    ),
    (
      Icons.verified_user_outlined,
      'Safe care',
      'Tracked items',
      'Every garment is tagged and tracked through wash, dry-clean and press, so nothing gets lost or mixed up along the way.',
    ),
    (
      Icons.schedule_rounded,
      '24-hour return',
      'Standard service',
      'Most orders are cleaned and returned to your doorstep within 24 hours. Need it sooner? Pick Express delivery at checkout.',
    ),
  ];

  void _showInfo(
    BuildContext context,
    (IconData, String, String, String) item,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder:
          (ctx) => Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              14,
              24,
              24 + MediaQuery.of(ctx).padding.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ctx.colors.textHint.withOpacity(0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: ctx.colors.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(item.$1, color: ctx.colors.primary, size: 26),
                ),
                const SizedBox(height: 16),
                Text(
                  item.$2,
                  style: TextStyle(
                    color: ctx.colors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  item.$4,
                  style: TextStyle(
                    color: ctx.colors.textSecondary,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.brandBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Got it',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: List.generate(_items.length, (index) {
          final item = _items[index];
          return Expanded(
            child: Container(
              height: 78,
              margin: EdgeInsets.only(
                right: index == _items.length - 1 ? 0 : 8,
              ),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.colors.cardBorder),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _showInfo(context, item),
                  child: Stack(
                    children: [
                      // Subtle "info" affordance so the tap is clearly intentional.
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Icon(
                          Icons.info_outline,
                          size: 12,
                          color: context.colors.textHint,
                        ),
                      ),
                      // Fill the card so the icon + text stay centred.
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 10,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Icon(
                                item.$1,
                                size: 20,
                                color: context.colors.primary,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item.$2,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.colors.textPrimary,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                item.$3,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.colors.textHint,
                                  fontSize: 7,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _PopularServices extends ConsumerWidget {
  const _PopularServices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(servicesListProvider).valueOrNull ?? const [];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'Popular services',
                style: TextStyle(
                  color: context.colors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => context.push('/order/services'),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'View all',
                    style: TextStyle(
                      color: context.colors.brandBlue,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: services.take(4).length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.08,
            ),
            itemBuilder: (context, index) {
              return _ServiceCard(service: services[index], index: index);
            },
          ),
        ],
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  final ServiceItem service;
  final int index;

  const _ServiceCard({required this.service, required this.index});

  @override
  Widget build(BuildContext context) {
    final iconColors = [
      (context.colors.primary, context.colors.surfaceLight),
      (const Color(0xFFA6532F), const Color(0xFFFBE9E1)),
      (const Color(0xFF315F94), const Color(0xFFE9F0F8)),
      (const Color(0xFF77561E), const Color(0xFFF7EEDC)),
    ];
    final colors = iconColors[index % iconColors.length];

    return GestureDetector(
      onTap: () => context.push('/order/services'),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    Theme.of(context).brightness == Brightness.dark
                        ? context.colors.surfaceLight
                        : colors.$2,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(service.emoji, style: const TextStyle(fontSize: 28)),
            ),
            const Spacer(),
            Text(
              service.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              service.description ?? 'Professional garment care',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'From ₹${service.startingPrice.toStringAsFixed(0)}'
              '${service.unit == 'per pair' ? '/pair' : '/item'}',
              style: TextStyle(
                color: context.colors.primary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyOffer extends ConsumerWidget {
  const _WeeklyOffer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promos = ref.watch(activePromosProvider).valueOrNull ?? const [];
    if (promos.isEmpty) return const SizedBox.shrink();
    final promo = promos.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This week at Pezvo',
            style: TextStyle(
              color: context.colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: context.colors.accentLight.withOpacity(
                Theme.of(context).brightness == Brightness.dark ? 0.16 : 1,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.accent.withOpacity(0.22)),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.local_offer_outlined,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        promo.title.isNotEmpty
                            ? '${promo.headline} — ${promo.title}'
                            : promo.headline,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        promo.subtitle,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    ref
                        .read(createOrderFlowProvider.notifier)
                        .setCouponCode(promo.code);
                    context.push('/order/services');
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Apply',
                      style: TextStyle(
                        color: context.colors.brandBlue,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactRewards extends ConsumerWidget {
  const _CompactRewards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coins = ref.watch(coinBalanceProvider).valueOrNull?.balance ?? 0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFCE5A1),
              borderRadius: BorderRadius.circular(21),
            ),
            child: const Text(
              'P',
              style: TextStyle(
                color: Color(0xFF8A5A08),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$coins Pezvo Coins',
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '₹${(coins * 0.1).toStringAsFixed(0)} available on your next order',
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 8,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => context.push('/home/rewards'),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Rewards  →',
                style: TextStyle(
                  color: context.colors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
