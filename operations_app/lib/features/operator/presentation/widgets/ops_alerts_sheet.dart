import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/operator/domain/ops_alerts.dart';

/// The bell: "Needs action now" (worked out from the live orders) on top,
/// then recent pushes. Tapping an alert returns its order number so the
/// dashboard can jump to that order.
Future<String?> showOpsAlertsSheet(
  BuildContext context, {
  required List<OpsAlert> live,
  required AlertInbox inbox,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) {
      final action = live.where((a) => a.level != AlertLevel.info).toList();
      final fyi = live.where((a) => a.level == AlertLevel.info).toList();
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        minChildSize: .4,
        maxChildSize: .95,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(
              'Alerts',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              action.isEmpty
                  ? 'Nothing overdue. You\'re on top of it.'
                  : '${action.length} need${action.length == 1 ? 's' : ''} action now',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (action.isNotEmpty) ...[
              _heading('NEEDS ACTION NOW'),
              ...action.map((a) => _tile(ctx, a, unread: true)),
            ],
            if (fyi.isNotEmpty) ...[
              _heading('TO DO'),
              ...fyi.map((a) => _tile(ctx, a, unread: false)),
            ],
            if (inbox.items.isNotEmpty) ...[
              _heading('RECENT'),
              ...inbox.items
                  .take(20)
                  .map(
                    (a) => _tile(ctx, a, unread: !inbox.readIds.contains(a.id)),
                  ),
            ],
            if (live.isEmpty && inbox.items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Center(
                  child: Text(
                    'No alerts yet',
                    style: TextStyle(
                      color: AppColors.textHint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

Widget _heading(String t) => Padding(
  padding: const EdgeInsets.only(top: 18, bottom: 8),
  child: Text(
    t,
    style: TextStyle(
      fontSize: 11.5,
      letterSpacing: .9,
      fontWeight: FontWeight.w800,
      color: AppColors.textSecondary,
    ),
  ),
);

Widget _tile(BuildContext ctx, OpsAlert a, {required bool unread}) {
  final (color, icon) = switch (a.level) {
    AlertLevel.critical => (AppColors.red, Icons.warning_amber_rounded),
    AlertLevel.warning => (AppColors.amber, Icons.schedule_rounded),
    AlertLevel.info => (AppColors.primary, Icons.notifications_none_rounded),
  };
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: unread ? color.withValues(alpha: .07) : AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: a.orderNumber == null
            ? null
            : () => Navigator.pop(ctx, a.orderNumber),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: unread ? color.withValues(alpha: .35) : AppColors.border,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      a.body,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      DateFormat('d MMM, h:mm a').format(a.time),
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textHint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (a.orderNumber != null)
                Icon(Icons.chevron_right_rounded, color: AppColors.textHint),
            ],
          ),
        ),
      ),
    ),
  );
}
