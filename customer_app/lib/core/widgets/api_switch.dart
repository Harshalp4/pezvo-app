import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/env_config.dart';

/// Debug builds only: a small "API: Local / Live" pill in the bottom-left
/// corner of every screen. Tap to switch. Release builds never show it and
/// always use the live API.
class ApiSwitchOverlay extends ConsumerWidget {
  const ApiSwitchOverlay({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final env = ref.watch(envConfigProvider);
    final live = env == ApiEnvironment.live;
    final color = live ? const Color(0xFF0B5A33) : const Color(0xFF9A6B26);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          // Just above the bottom tab bar, clear of its labels.
          left: 8,
          bottom: bottom + 84,
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              button: true,
              label: 'API ${env.label}. Tap to switch',
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => ref.read(envConfigProvider.notifier).toggle(),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .92),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color, width: 1.2),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        live ? Icons.cloud : Icons.computer,
                        size: 14,
                        color: color,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'API: ${env.label}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
