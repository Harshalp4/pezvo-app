import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';

/// Compact step progress: segmented bar + "Step 2 of 4 · Go to customer".
class RiderStepProgress extends StatelessWidget {
  final RiderNextStep step;
  final bool dense;

  const RiderStepProgress({super.key, required this.step, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final done = step.isDone;
    final color = done ? PezvoTokens.green : PezvoTokens.primary;
    return Semantics(
      label: '${step.progressLabel}. ${step.stepName}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (var i = 1; i <= step.total; i++) ...[
                if (i > 1) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: dense ? 4 : 6,
                    decoration: BoxDecoration(
                      color: i < step.step
                          ? color
                          : i == step.step
                              ? color.withValues(alpha: .45)
                              : PezvoTokens.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: dense ? 6 : 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: step.progressLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                TextSpan(
                  text: '  ·  ${step.stepName}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: PezvoTokens.textSecondary,
                  ),
                ),
              ],
            ),
            style: TextStyle(fontSize: dense ? 13 : 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// The ONE primary button for a job. Hidden when there is nothing to do.
class RiderNextStepButton extends StatelessWidget {
  final RiderNextStep step;

  /// Use replace (not push) when already deep in the flow — keeps the back
  /// stack short.
  final bool replace;

  const RiderNextStepButton({
    super.key,
    required this.step,
    this.replace = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!step.hasAction) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: () {
          // The rider is acting on a job — silence any urgent siren.
          UrgentAlarmService.instance.stop();
          if (replace) {
            context.pushReplacement(step.route!, extra: step.extra);
          } else {
            context.push(step.route!, extra: step.extra);
          }
        },
        style: FilledButton.styleFrom(
          backgroundColor: PezvoTokens.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        icon: Icon(step.icon, size: 22),
        label: Text(
          step.actionLabel!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
