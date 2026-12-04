import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class BeforeAfterCard extends ConsumerWidget {
  const BeforeAfterCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final items = config.beforeAfterShowcase;

    // Use first item from DB, or defaults
    String title = 'Formal Shirt \u{2014} Deep Stain Removal';
    String subtitle = 'Premium wash + steam press';
    String? beforeImage;
    String? afterImage;

    if (items.isNotEmpty) {
      final map = items.first as Map<String, dynamic>;
      title = map['title'] as String? ?? title;
      subtitle = map['subtitle'] as String? ?? subtitle;
      final bi = map['before_image'] as String? ?? '';
      final ai = map['after_image'] as String? ?? '';
      if (bi.isNotEmpty) beforeImage = bi;
      if (ai.isNotEmpty) afterImage = ai;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                'Our Quality',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.green.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      size: 12,
                      color: AppColors.green,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Verified Results',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.green,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.colors.border, width: 0.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              SizedBox(
                height: 140,
                child: Row(
                  children: [
                    // Before
                    Expanded(
                      child: _ImagePanel(
                        label: 'BEFORE',
                        imageUrl: beforeImage,
                        fallbackGradient: const [
                          Color(0xFFF5E6D0),
                          Color(0xFFEDD5B5),
                        ],
                        fallbackIcon: Icons.checkroom_rounded,
                        fallbackIconColor: const Color(0xFF8B6914),
                        labelBgColor: Colors.black.withOpacity(0.25),
                        labelTextColor: Colors.white,
                      ),
                    ),
                    Container(width: 3, color: Colors.white),
                    // After
                    Expanded(
                      child: _ImagePanel(
                        label: 'AFTER',
                        imageUrl: afterImage,
                        fallbackGradient: const [
                          Color(0xFFD0F0E0),
                          Color(0xFFB5EDC5),
                        ],
                        fallbackIcon: Icons.dry_cleaning_rounded,
                        fallbackIconColor: const Color(0xFF1B6B3A),
                        labelBgColor: AppColors.green.withOpacity(0.2),
                        labelTextColor: AppColors.green,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 10,
                              color: context.colors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 14,
                      color: context.colors.textHint,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImagePanel extends StatelessWidget {
  final String label;
  final String? imageUrl;
  final List<Color> fallbackGradient;
  final IconData fallbackIcon;
  final Color fallbackIconColor;
  final Color labelBgColor;
  final Color labelTextColor;

  const _ImagePanel({
    required this.label,
    this.imageUrl,
    required this.fallbackGradient,
    required this.fallbackIcon,
    required this.fallbackIconColor,
    required this.labelBgColor,
    required this.labelTextColor,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (imageUrl != null)
          Image.network(
            imageUrl!,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fallbackContent(),
          )
        else
          _fallbackContent(),
        Positioned(
          bottom: 8,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: labelBgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: labelTextColor,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fallbackContent() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: fallbackGradient),
      ),
      child: Center(
        child: Icon(
          fallbackIcon,
          size: 36,
          color: fallbackIconColor.withOpacity(0.4),
        ),
      ),
    );
  }
}
