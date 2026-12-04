import 'package:flutter/material.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class SocialProofStrip extends StatelessWidget {
  const SocialProofStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: const [
          _StatCard(
            value: '2.5K+',
            label: 'Happy Families',
            icon: Icons.family_restroom_rounded,
            color: Color(0xFF1B4D3E),
          ),
          SizedBox(width: 8),
          _StatCard(
            value: '4.8',
            label: 'App Rating',
            icon: Icons.star_rounded,
            color: Color(0xFFF59E0B),
          ),
          SizedBox(width: 8),
          _StatCard(
            value: '15K+',
            label: 'Orders Done',
            icon: Icons.check_circle_rounded,
            color: Color(0xFF10B981),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.border, width: 0.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: context.colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                color: context.colors.textHint,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
