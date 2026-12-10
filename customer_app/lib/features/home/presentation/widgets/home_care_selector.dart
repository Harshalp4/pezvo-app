import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/services/analytics.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_compare.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart';

/// "How should we care for your clothes?" on home: a 3-way segmented control
/// for the first service with care levels (name + "from ₹X"). The choice is
/// stored in the booking flow, so the service page and a booking without
/// items start at it. Nothing shows when no service has care levels.
class HomeCareSelector extends ConsumerWidget {
  const HomeCareSelector({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = firstCareService(
      ref.watch(bookableServicesProvider).valueOrNull ?? const <ServiceModel>[],
    );
    if (service == null) return const SizedBox.shrink();
    final c = context.colors;
    final selected = ref.watch(
      createOrderFlowProvider.select((f) => f.careLevelFor(service)),
    );
    final standard = ref.watch(appConfigProvider).deliveryHoursStandard;
    void choose(CareLevelModel l, String surface) {
      Analytics().track('care_level_selected', {
        'service_name': service.name,
        'level': l.code,
        'surface': surface,
      });
      ref
          .read(createOrderFlowProvider.notifier)
          .setCareLevel(service.id, l.code);
    }

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'How should we care for your clothes?',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              CareCompareLink(
                service: service,
                selected: selected,
                standardHours: standard,
                onChoose: (l) => choose(l, 'home_compare'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            service.label,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          CareLevelSegmented(
            service: service,
            selected: selected,
            onSelected: (l) => choose(l, 'home'),
          ),
          if (selected != null && selected.features.isNotEmpty) ...[
            const SizedBox(height: 8),
            CareFeatureList(features: selected.features, dense: true),
            const SizedBox(height: 4),
            Text(
              'Ironing · ${selected.name} · ${readyInLabel(selected, standard)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ] else if (selected != null) ...[
            const SizedBox(height: 6),
            Text(
              [
                'Ironing · ${selected.name}',
                if (selected.benefits.isNotEmpty) selected.benefits,
                readyInLabel(selected, standard),
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
