import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../providers/home_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class ServicesStrip extends ConsumerWidget {
  const ServicesStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(servicesListProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                'Our Services',
                style: AppTextStyles.heading3.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => context.push('/order/services'),
                child: Row(
                  children: [
                    Text(
                      'See All',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.brandBlue,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 13,
                      color: context.colors.brandBlue,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Horizontal scroll list — image-style cards
        servicesAsync.when(
          loading: () => _ServicesShimmer(),
          error: (_, __) => const SizedBox(height: 150),
          data:
              (services) => SizedBox(
                height: 155,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: services.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final s = services[index];
                    return _ServiceImageCard(service: s, index: index);
                  },
                ),
              ),
        ),
      ],
    );
  }
}

// Background colors for service cards (varied, warm)
const _cardGradients = [
  [Color(0xFFE8F5F0), Color(0xFFD0EDDF)], // Mint
  [Color(0xFFFFF0EB), Color(0xFFFFE0D0)], // Peach
  [Color(0xFFF0E6FF), Color(0xFFE0D0FF)], // Lavender
  [Color(0xFFFFF8E6), Color(0xFFFFF0CC)], // Cream
  [Color(0xFFE3F2FD), Color(0xFFC5E3FF)], // Sky
  [Color(0xFFFBE9E7), Color(0xFFF5D0CC)], // Blush
];

const _popularIndices = {0, 2}; // Wash+Iron and Dry Clean get "POPULAR" tag

class _ServiceImageCard extends StatelessWidget {
  final ServiceItem service;
  final int index;
  const _ServiceImageCard({required this.service, required this.index});

  @override
  Widget build(BuildContext context) {
    final colors = _cardGradients[index % _cardGradients.length];
    final isPopular = _popularIndices.contains(index);

    return GestureDetector(
      onTap: () => context.push('/order/services'),
      child: Container(
        width: 120,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.colors.border, width: 0.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            // Image area with emoji
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(service.emoji, style: const TextStyle(fontSize: 36)),
                    if (isPopular)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'POPULAR',
                            style: TextStyle(
                              fontSize: 7,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Info area
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              color: context.colors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    service.name,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: context.colors.textPrimary,
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'from \u{20B9}${service.startingPrice.toInt()}/${service.unit == 'per pair' ? 'pr' : 'pc'}',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicesShimmer extends StatefulWidget {
  @override
  State<_ServicesShimmer> createState() => _ServicesShimmerState();
}

class _ServicesShimmerState extends State<_ServicesShimmer>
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
        return SizedBox(
          height: 155,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 5,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder:
                (_, __) => Container(
                  width: 120,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment(_anim.value - 1, 0),
                      end: Alignment(_anim.value, 0),
                      colors: [
                        context.colors.surfaceLight,
                        Color(0xFFEDE8E3),
                        context.colors.surfaceLight,
                      ],
                    ),
                  ),
                ),
          ),
        );
      },
    );
  }
}
