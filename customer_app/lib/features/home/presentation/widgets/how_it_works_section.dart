import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class HowItWorksSection extends ConsumerWidget {
  const HowItWorksSection({super.key});

  static const _defaultColors = [
    AppColors.primary,
    AppColors.purple,
    AppColors.green,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final dbSteps = config.howItWorks;

    final steps =
        dbSteps.isNotEmpty
            ? dbSteps.asMap().entries.map((e) {
              final map = e.value as Map<String, dynamic>;
              return _StepData(
                step: map['step'] as String? ?? 'STEP ${e.key + 1}',
                emoji: map['emoji'] as String? ?? '\u{2728}',
                label: map['label'] as String? ?? '',
              );
            }).toList()
            : const [
              _StepData(step: 'STEP 1', emoji: '\u{1F4F1}', label: 'Schedule'),
              _StepData(step: 'STEP 2', emoji: '\u{1F9FA}', label: 'We Clean'),
              _StepData(
                step: 'STEP 3',
                emoji: '\u{1F69A}',
                label: 'Delivered!',
              ),
            ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '3 Simple Steps',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.colors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: List.generate(steps.length, (i) {
              final s = steps[i];
              final color = _defaultColors[i % _defaultColors.length];
              return Expanded(
                child: Row(
                  children: [
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: _StepCard(
                        step: s.step,
                        emoji: s.emoji,
                        label: s.label,
                        color: color,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _StepData {
  final String step;
  final String emoji;
  final String label;
  const _StepData({
    required this.step,
    required this.emoji,
    required this.label,
  });
}

class _StepCard extends StatelessWidget {
  final String step;
  final String emoji;
  final String label;
  final Color color;

  const _StepCard({
    required this.step,
    required this.emoji,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.cardBorder, width: 0.8),
      ),
      child: Column(
        children: [
          Text(
            step,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(emoji, style: const TextStyle(fontSize: 30)),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
