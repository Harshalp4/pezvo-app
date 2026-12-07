import 'package:flutter/material.dart';

import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/operator/domain/models/operator_order.dart';
import 'package:pezvo_operations/features/operator/domain/ops_alerts.dart';

enum WhenFilter { all, overdue, today, tomorrow, later, noTime }

extension on WhenFilter {
  String get label => switch (this) {
    WhenFilter.all => 'Any time',
    WhenFilter.overdue => 'Overdue',
    WhenFilter.today => 'Today',
    WhenFilter.tomorrow => 'Tomorrow',
    WhenFilter.later => 'Later',
    WhenFilter.noTime => 'No time set',
  };
}

/// Everything the operator can narrow the list by, besides the stage tabs.
class OpsFilters {
  final String search;
  final WhenFilter when;
  final bool urgentOnly;
  final bool expressOnly;
  final bool unassignedOnly;
  final Set<String> pincodes;

  const OpsFilters({
    this.search = '',
    this.when = WhenFilter.all,
    this.urgentOnly = false,
    this.expressOnly = false,
    this.unassignedOnly = false,
    this.pincodes = const {},
  });

  /// Filters set in the sheet (search is shown separately).
  int get activeCount =>
      (when != WhenFilter.all ? 1 : 0) +
      (urgentOnly ? 1 : 0) +
      (expressOnly ? 1 : 0) +
      (unassignedOnly ? 1 : 0) +
      (pincodes.isNotEmpty ? 1 : 0);

  OpsFilters copyWith({
    String? search,
    WhenFilter? when,
    bool? urgentOnly,
    bool? expressOnly,
    bool? unassignedOnly,
    Set<String>? pincodes,
  }) => OpsFilters(
    search: search ?? this.search,
    when: when ?? this.when,
    urgentOnly: urgentOnly ?? this.urgentOnly,
    expressOnly: expressOnly ?? this.expressOnly,
    unassignedOnly: unassignedOnly ?? this.unassignedOnly,
    pincodes: pincodes ?? this.pincodes,
  );

  OpsFilters clearSheet() => OpsFilters(search: search);

  bool matches(OperatorOrder o, {DateTime? now}) {
    final t = now ?? DateTime.now();
    if (urgentOnly && !o.isUrgent) return false;
    if (expressOnly && !o.isExpressDelivery) return false;
    if (unassignedOnly && o.step != OperatorStep.startPickup) return false;
    if (pincodes.isNotEmpty && !pincodes.contains(pincodeOf(o))) return false;
    if (when != WhenFilter.all) {
      final from = o.pickupFrom;
      final today = DateTime(t.year, t.month, t.day);
      int? day() => from == null
          ? null
          : DateTime(from.year, from.month, from.day).difference(today).inDays;
      final ok = switch (when) {
        WhenFilter.overdue => o.isPickupOverdue,
        WhenFilter.today => o.isPickupStage && day() == 0,
        WhenFilter.tomorrow => o.isPickupStage && day() == 1,
        WhenFilter.later => o.isPickupStage && (day() ?? -1) >= 2,
        WhenFilter.noTime => o.isPickupStage && from == null,
        WhenFilter.all => true,
      };
      if (!ok) return false;
    }
    final q = search.trim().toLowerCase();
    if (q.isNotEmpty) {
      final digits = q.replaceAll(RegExp(r'\D'), '');
      final hay = [
        o.orderNumber,
        o.customerName,
        o.addressLine ?? '',
        o.services ?? '',
      ].join(' ').toLowerCase();
      final phone = (o.phone ?? '').replaceAll(RegExp(r'\D'), '');
      final hit =
          hay.contains(q) ||
          (digits.length >= 3 &&
              (phone.contains(digits) || o.orderNumber.contains(digits)));
      if (!hit) return false;
    }
    return true;
  }
}

/// Bottom sheet to set the filters. Returns the new filters, or null.
Future<OpsFilters?> showOpsFilterSheet(
  BuildContext context, {
  required OpsFilters current,
  required List<OperatorOrder> orders,
}) {
  final pins = <String, int>{};
  for (final o in orders) {
    final p = pincodeOf(o);
    if (p != null) pins[p] = (pins[p] ?? 0) + 1;
  }
  final pinList = pins.keys.toList()..sort();

  return showModalBottomSheet<OpsFilters>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) {
      var f = current;
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          Widget chip(String label, bool selected, VoidCallback onTap) =>
              FilterChip(
                label: Text(label),
                selected: selected,
                onSelected: (_) => setSheet(onTap),
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.textPrimary,
                ),
                selectedColor: AppColors.primary,
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: selected ? AppColors.primary : AppColors.border,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
              );
          Widget heading(String t) => Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(
              t,
              style: TextStyle(
                fontSize: 12,
                letterSpacing: .8,
                fontWeight: FontWeight.w800,
                color: AppColors.textSecondary,
              ),
            ),
          );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Filters',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    heading('PICKUP TIME'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: WhenFilter.values
                          .map(
                            (w) => chip(
                              w.label,
                              f.when == w,
                              () => f = f.copyWith(when: w),
                            ),
                          )
                          .toList(),
                    ),
                    heading('ORDER TYPE'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        chip(
                          'Urgent',
                          f.urgentOnly,
                          () => f = f.copyWith(urgentOnly: !f.urgentOnly),
                        ),
                        chip(
                          'Express',
                          f.expressOnly,
                          () => f = f.copyWith(expressOnly: !f.expressOnly),
                        ),
                        chip(
                          'Not taken yet',
                          f.unassignedOnly,
                          () =>
                              f = f.copyWith(unassignedOnly: !f.unassignedOnly),
                        ),
                      ],
                    ),
                    if (pinList.isNotEmpty) ...[
                      heading('AREA (PINCODE)'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: pinList.map((p) {
                          final on = f.pincodes.contains(p);
                          return chip('$p · ${pins[p]}', on, () {
                            final next = {...f.pincodes};
                            on ? next.remove(p) : next.add(p);
                            f = f.copyWith(pincodes: next);
                          });
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton(
                              onPressed: () =>
                                  Navigator.pop(ctx, f.clearSheet()),
                              child: const Text('Clear all'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: () => Navigator.pop(ctx, f),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text(
                                'Show orders',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
