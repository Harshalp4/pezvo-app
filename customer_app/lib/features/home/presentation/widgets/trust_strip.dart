import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class TrustStrip extends ConsumerWidget {
  const TrustStrip({super.key});

  static const _fallbackItems = [
    _TrustItem(
      icon: Icons.flash_on_rounded,
      label: 'Express available',
      color: Color(0xFFFF6B35),
    ),
    _TrustItem(
      icon: Icons.eco_rounded,
      label: 'Eco-Friendly',
      color: Color(0xFF10B981),
    ),
    _TrustItem(
      icon: Icons.verified_user_rounded,
      label: 'Free Re-wash',
      color: Color(0xFF3B82F6),
    ),
    _TrustItem(
      icon: Icons.star_rounded,
      label: '4.8 Rated',
      color: Color(0xFFF59E0B),
    ),
  ];

  static const _iconMap = <String, IconData>{
    'flash_on': Icons.flash_on_rounded,
    'eco': Icons.eco_rounded,
    'verified_user': Icons.verified_user_rounded,
    'star': Icons.star_rounded,
    'local_laundry_service': Icons.local_laundry_service_rounded,
    'delivery_dining': Icons.delivery_dining_rounded,
    'schedule': Icons.schedule_rounded,
    'shield': Icons.shield_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final dbItems = config.trustStrip;

    final items =
        dbItems.isNotEmpty
            ? dbItems.map((item) {
              final map = item as Map<String, dynamic>;
              final iconName = map['icon'] as String? ?? 'star';
              final label = map['label'] as String? ?? '';
              final colorHex = (map['color'] as String? ?? '#F59E0B')
                  .replaceFirst('#', '');
              return _TrustItem(
                icon: _iconMap[iconName] ?? Icons.star_rounded,
                label: label,
                color: Color(int.parse('FF$colorHex', radix: 16)),
              );
            }).toList()
            : _fallbackItems;

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(50),
              border: Border.all(color: context.colors.border, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.03),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.icon, size: 14, color: item.color),
                const SizedBox(width: 5),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TrustItem {
  final IconData icon;
  final String label;
  final Color color;
  const _TrustItem({
    required this.icon,
    required this.label,
    required this.color,
  });
}
