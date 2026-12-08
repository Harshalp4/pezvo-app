import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/tag_print_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';

/// What a scan opens: where the garment is, who last handled it, what can
/// happen next and its full history. Read-only except reprint; station
/// actions (wash, iron, QC, pack) come with the next increment.
class PieceDetailScreen extends ConsumerWidget {
  final String pieceId;
  const PieceDetailScreen({super.key, required this.pieceId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(pieceDetailProvider(pieceId));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(async.valueOrNull?.piece.pieceCode ?? 'Garment'),
      ),
      body: async.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                apiErrorMessage(e),
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => ref.invalidate(pieceDetailProvider(pieceId)),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        data: (d) => _body(context, ref, d),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, PieceDetail d) {
    final p = d.piece;
    final fmt = DateFormat('d MMM, h:mm a');
    Widget row(String k, String? v) => v == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  child: Text(
                    k,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Text(
                    v,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          );

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(pieceDetailProvider(pieceId)),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: p.isOnHold ? AppColors.red : AppColors.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    TagChip(p),
                  ],
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: () => context.push('/facility/order/${p.orderId}'),
                  child: Text(
                    '#${p.orderNumber} ›',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                row('Service', p.routeLabel),
                row('Stage', stageLabel(p.stage)),
                row('Location', p.location),
                row(
                  'Last handled',
                  p.lastEventAt == null
                      ? null
                      : '${p.lastActorName ?? 'Staff'} · ${fmt.format(p.lastEventAt!)}',
                ),
                row('Colour', p.colour),
                row('Care', p.careNotes),
                row('Condition', p.conditionNotes),
                if (p.isOnHold) row('On hold', p.holdReason ?? 'Yes'),
                if (p.reworkCount > 0)
                  row('Rework', '${p.reworkCount} time(s)'),
                row(
                  'Next step',
                  p.isVoided
                      ? null
                      : (p.nextSteps.isEmpty
                            ? '—'
                            : p.nextSteps.map(stageLabel).join(' or ')),
                ),
              ],
            ),
          ),
          if (p.photoUrls.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 90,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: p.photoUrls
                    .map(
                      (u) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            u,
                            width: 90,
                            height: 90,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                Container(width: 90, color: AppColors.border),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
          if (d.components.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'PARTS',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            ...d.components.map(
              (c) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${c.pieceCode} · ${c.componentLabel ?? c.title}',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                trailing: TagChip(c),
                onTap: () => context.push('/facility/garment/${c.id}'),
              ),
            ),
          ],
          if (p.isPrinted && !p.isVoided) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                await context.push(
                  '/facility/garments/print',
                  extra: TagPrintArgs([p]),
                );
                ref.invalidate(pieceDetailProvider(pieceId));
              },
              icon: const Icon(Icons.print_outlined),
              label: const Text('Reprint this tag'),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'HISTORY',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          ...d.events.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Icon(
                      Icons.circle,
                      size: 8,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          eventLabel(e.type),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            fmt.format(e.createdAt),
                            if (e.actorName != null) e.actorName!,
                            if (e.location != null) e.location!,
                          ].join(' · '),
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if (e.reason != null)
                          Text(
                            'Reason: ${e.reason}',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12.5,
                            ),
                          ),
                        if (e.details != null)
                          Text(
                            e.details!,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
