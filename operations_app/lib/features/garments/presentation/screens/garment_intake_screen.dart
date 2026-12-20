import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/tag_print_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_issues_card.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/piece_sheet.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';

/// Intake with garment tags in three steps:
///   1 Count & tag  — confirm counts; tags are created automatically.
///   2 Print tags   — one tap prints every tag on this phone's printer.
///   3 Scan to check — continuous scanning; when the last tag is checked the
///                     order is sent to cleaning automatically.
/// Every step is checked again on the server; the buttons here only reflect
/// what it allows.
class GarmentIntakeScreen extends ConsumerStatefulWidget {
  final String orderId;
  const GarmentIntakeScreen({super.key, required this.orderId});

  @override
  ConsumerState<GarmentIntakeScreen> createState() =>
      _GarmentIntakeScreenState();
}

class _GarmentIntakeScreenState extends ConsumerState<GarmentIntakeScreen> {
  final Map<String, int> _received = {};
  final _noteCtrl = TextEditingController();
  bool _busy = false;
  bool _recount = false;

  GarmentRepository get _repo => ref.read(garmentRepositoryProvider);

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  void _refresh() => ref.invalidate(garmentOrderProvider(widget.orderId));

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      _snack('Offline. Reconnect and try again.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
      if (success != null) _snack(success);
    } catch (e) {
      _snack(apiErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(m),
        backgroundColor: error ? AppColors.red : AppColors.green,
      ),
    );
  }

  Future<void> _confirmCounts(GarmentOrder o) => _run(() async {
    final counts = {
      for (final l in o.lines)
        l.orderItemId: _received[l.orderItemId] ?? l.quantity,
    };
    final r = await _repo.recordCount(
      widget.orderId,
      counts,
      note: _noteCtrl.text,
    );
    _recount = false;
    _received.clear();
    if (r.openDiscrepancies.isNotEmpty) {
      _snack('Difference logged. The bill is unchanged.', error: true);
      return;
    }
    await _makeTags(r);
  });

  /// Tags follow the count automatically (the server call is idempotent:
  /// it only adds tags that are missing).
  Future<void> _makeTags(GarmentOrder o) async {
    final missing = o.lines.fold<int>(
      0,
      (s, l) => s + (l.quantity - l.activePieces).clamp(0, 999),
    );
    if (o.enrolled && missing == 0) {
      _snack('Counts saved.');
      return;
    }
    final g = await _repo.generate(widget.orderId);
    final n = g.activePieces.where((p) => !p.isPrinted).length;
    _snack(
      n == 0
          ? 'Counts saved.'
          : 'Counts saved. $n tag${n == 1 ? '' : 's'} ready to print.',
    );
  }

  Future<void> _resolve(Discrepancy d) async {
    String resolution = 'other';
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${d.itemLabel}: billed ${d.booked}, received ${d.received}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Resolving never changes the bill. To change it, use Edit bill first, then count again.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (v, label) in [
                    ('bill_updated', 'Bill was corrected'),
                    ('set_aside', 'Item set aside / returned'),
                    ('other', 'Other'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: resolution == v,
                      onSelected: (_) => set(() => resolution = v),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLength: 300,
                style: TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'What happened (required)',
                  border: OutlineInputBorder(),
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () {
                    if (note.text.trim().isNotEmpty) Navigator.pop(ctx, true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Mark resolved'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      await _run(() async {
        final o = await _repo.resolveDiscrepancy(
          d.id,
          resolution,
          note.text.trim(),
        );
        if (o.countCheckedAt != null && o.openDiscrepancies.isEmpty) {
          await _makeTags(o);
        }
      });
    }
  }

  Future<void> _editBill() async {
    final changed = await context.push<bool>(
      '/facility/order/${widget.orderId}/add-items',
    );
    if (changed == true) {
      ref.invalidate(facilityOrderDetailProvider(widget.orderId));
      _refresh();
    }
  }

  /// One tap: every tag goes to this phone's printer (no preview screen).
  Future<void> _print(List<PieceModel> pieces) async {
    if (pieces.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await printTagsNow(context, ref, pieces);
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  /// Preview the labels, pick another printer or label size.
  Future<void> _preview(List<PieceModel> pieces) async {
    if (pieces.isEmpty) return;
    await context.push<bool>(
      '/facility/garments/print',
      extra: TagPrintArgs(pieces),
    );
    _refresh();
  }

  Future<void> _scan() async {
    final released = await context.push<bool>(
      '/facility/order/${widget.orderId}/garments/scan',
    );
    if (released == true) {
      _afterRelease();
    } else {
      _refresh();
    }
  }

  /// Manual fallback; normally the scan screen releases automatically.
  Future<void> _release() => _run(() async {
    await _repo.release(widget.orderId);
    ref.read(facilityOrdersProvider.notifier).loadOrders();
    ref.invalidate(facilityStatsProvider);
    ref.invalidate(facilityOrderDetailProvider(widget.orderId));
    _snack('Done. The order is in cleaning.');
    _afterRelease();
  });

  void _afterRelease() {
    if (!mounted) return;
    context.go(
      ref.read(authProvider).isOperator
          ? '/operator/dashboard'
          : '/facility/order/${widget.orderId}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(garmentOrderProvider(widget.orderId));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          async.valueOrNull == null
              ? 'Garment tags'
              : 'Garment tags · #${async.value!.orderNumber}',
        ),
        actions: [
          IconButton(
            onPressed: () => context.push('/facility/printer'),
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Printer settings',
          ),
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: async.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
              error: (e, _) =>
                  _Problem(message: apiErrorMessage(e), onRetry: _refresh),
              data: _body,
            ),
          ),
        ],
      ),
      bottomNavigationBar: async.valueOrNull == null
          ? null
          : _bottom(async.value!),
    );
  }

  Widget _body(GarmentOrder o) {
    if (!o.trackingAvailable) {
      return _Problem(
        message:
            o.cannotEnrolReason ??
            'Garment tags are not available for this order.',
      );
    }
    final counted = o.countCheckedAt != null && !_recount;
    final released = o.isReleased;
    return RefreshIndicator(
      onRefresh: () async => _refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _Steps(o),
          if (o.activePieces.isNotEmpty) ...[
            const SizedBox(height: 10),
            Center(
              child: Text(
                TagCheckProgress.of(o).summaryLine,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _section('COUNT'),
          if (o.isAwaitingCount || o.lines.isEmpty)
            _card(
              child: Column(
                children: [
                  Text(
                    'Items were not recorded at pickup.',
                    style: TextStyle(
                      color: AppColors.amber,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _editBill,
                    child: const Text('Count and add items'),
                  ),
                ],
              ),
            )
          else if (counted)
            _card(
              child: Row(
                children: [
                  Icon(
                    o.openDiscrepancies.isEmpty
                        ? Icons.check_circle
                        : Icons.warning_amber_rounded,
                    color: o.openDiscrepancies.isEmpty
                        ? AppColors.green
                        : AppColors.amber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      o.openDiscrepancies.isEmpty
                          ? 'Counts confirmed: ${o.lines.map((l) => '${l.quantity} ${l.label}').join(', ')}'
                          : 'Counted, with ${o.openDiscrepancies.length} difference(s) to resolve',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!released)
                    TextButton(
                      onPressed: () => setState(() => _recount = true),
                      child: const Text('Recount'),
                    ),
                ],
              ),
            )
          else
            _countCard(o),
          ...o.openDiscrepancies.map(
            (d) => _card(
              color: AppColors.amber.withValues(alpha: .08),
              border: AppColors.amber.withValues(alpha: .4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${d.itemLabel}: billed ${d.booked}, received ${d.received}',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (d.note != null)
                    Text(
                      d.note!,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy || o.enrolled ? null : _editBill,
                          child: const Text('Edit bill'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _busy ? null : () => _resolve(d),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.amber,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Resolve…'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _section('GARMENTS (${o.summary.active})'),
          if (o.activePieces.isEmpty)
            _card(
              child: Text(
                'One tag is made for each piece on the bill (${o.summary.expected} in total) as soon as the count is confirmed.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          else
            ..._pieceTiles(o),
          // Bag label once the tags are out: QR of the order on the bag,
          // so any scan of the bag finds every garment.
          if (o.activePieces.isNotEmpty &&
              o.activePieces.every((p) => p.isPrinted)) ...[
            const SizedBox(height: 10),
            BagLabelButton(orderId: widget.orderId),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Stick it on the laundry bag. Scanning it shows the whole order.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
            ),
          ],
          if (o.summary.voided > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${o.summary.voided} voided tag(s) kept in history.',
                style: TextStyle(color: AppColors.textHint, fontSize: 12),
              ),
            ),
          if (o.releaseBlockers.isNotEmpty && o.enrolled && !released) ...[
            const SizedBox(height: 12),
            _section('STILL NEEDED'),
            ...o.releaseBlockers.map(
              (b) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 7, color: AppColors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        b,
                        style: TextStyle(color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _countCard(GarmentOrder o) => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Count what is in the bag and compare with the bill.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 6),
        ...o.lines.map((l) {
          final v = _received[l.orderItemId] ?? l.quantity;
          final diff = v != l.quantity;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.label,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Billed ${l.quantity} · ${l.route}',
                        style: TextStyle(
                          color: diff
                              ? AppColors.amber
                              : AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.outlined(
                  onPressed: v > 0
                      ? () => setState(() => _received[l.orderItemId] = v - 1)
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    '$v',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton.outlined(
                  onPressed: () =>
                      setState(() => _received[l.orderItemId] = v + 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          );
        }),
        TextField(
          controller: _noteCtrl,
          style: TextStyle(color: AppColors.textPrimary),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Note (optional)',
            hintText: 'Broken seal, extra item, visible damage…',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _busy ? null : () => _confirmCounts(o),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text(
              'Confirm counts & make tags',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _pieceTiles(GarmentOrder o) {
    final tops = o.activePieces.where((p) => !p.isComponent).toList();
    final out = <Widget>[];
    for (final line in o.lines) {
      final mine = tops
          .where((p) => p.orderItemId == line.orderItemId)
          .toList();
      if (mine.isEmpty) continue;
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Text(
            '${line.label}${line.route == line.serviceName ? '' : ' · ${line.route}'} · ${mine.length}/${line.quantity}',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      );
      for (final p in mine) {
        out.add(_pieceTile(p, o));
        for (final c in o.activePieces.where((c) => c.parentPieceId == p.id)) {
          out.add(
            Padding(
              padding: const EdgeInsets.only(left: 22),
              child: _pieceTile(c, o),
            ),
          );
        }
      }
    }
    return out;
  }

  Widget _pieceTile(PieceModel p, GarmentOrder o) => Card(
    margin: const EdgeInsets.only(bottom: 6),
    color: AppColors.surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: AppColors.border),
    ),
    child: ListTile(
      onTap: () async {
        await showPieceSheet(context, ref, p);
        _refresh();
      },
      title: Text(
        '${p.pieceCode} · ${p.isComponent ? p.componentLabel : p.title}',
        style: TextStyle(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
      subtitle: Text(
        [
          if (p.colour != null) p.colour!,
          if (p.conditionNotes != null) 'Note: ${p.conditionNotes}',
          if (p.photoUrls.isNotEmpty) '${p.photoUrls.length} photo(s)',
        ].join(' · ').ifEmpty('Tap to add colour, care or condition'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
      ),
      trailing: TagChip(p),
    ),
  );

  Widget? _bottom(GarmentOrder o) {
    if (!o.trackingAvailable) return null;
    final active = o.activePieces;
    final unprinted = active.where((p) => !p.isPrinted).toList();
    final unverified = active.where((p) => !p.isVerified).length;
    final missing = o.lines.fold<int>(
      0,
      (s, l) => s + (l.quantity - l.activePieces).clamp(0, 999),
    );
    final countOk =
        o.countCheckedAt != null && o.openDiscrepancies.isEmpty && !_recount;

    String label;
    VoidCallback? onTap;
    String? secondary;
    VoidCallback? onSecondary;
    if (o.isReleased) {
      label = 'Done · order is in cleaning';
      onTap = () => context.pop();
    } else if (!countOk || o.isAwaitingCount) {
      label = 'Confirm counts first';
    } else if (!o.enrolled || missing > 0) {
      // Normally automatic after the count; this is the retry path.
      final n = missing > 0 ? missing : o.summary.expected;
      label = 'Make $n tag${n == 1 ? '' : 's'}';
      onTap = () => _run(
        () => _repo.generate(widget.orderId),
        success: 'Tags ready to print.',
      );
    } else if (unprinted.isNotEmpty) {
      label =
          'Print ${unprinted.length} tag${unprinted.length == 1 ? '' : 's'}';
      onTap = () => _print(unprinted);
      secondary = 'Preview';
      onSecondary = () => _preview(unprinted);
    } else if (unverified > 0) {
      label = 'Scan to check · ${active.length - unverified}/${active.length}';
      onTap = _scan;
      secondary = 'Reprint…';
      onSecondary = () => _preview(active.where((p) => !p.isVerified).toList());
    } else if (o.canRelease) {
      label = 'Send to cleaning';
      onTap = _release;
    } else {
      label = o.releaseBlockers.isEmpty ? 'Not ready' : o.releaseBlockers.first;
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            if (secondary != null) ...[
              SizedBox(
                height: 52,
                width: 120,
                child: OutlinedButton(
                  onPressed: _busy ? null : onSecondary,
                  child: Text(secondary),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _busy ? null : onTap,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: o.isReleased
                        ? AppColors.green
                        : AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );

  Widget _card({required Widget child, Color? color, Color? border}) =>
      Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color ?? AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border ?? AppColors.border),
        ),
        child: child,
      );
}

class _Steps extends StatelessWidget {
  final GarmentOrder o;
  const _Steps(this.o);

  @override
  Widget build(BuildContext context) {
    final a = o.activePieces;
    final steps = [
      (
        'Count & tag',
        o.countCheckedAt != null &&
            o.openDiscrepancies.isEmpty &&
            o.enrolled &&
            a.isNotEmpty,
      ),
      ('Print tags', a.isNotEmpty && a.every((p) => p.isPrinted)),
      (
        'Scan to check',
        o.isReleased || (a.isNotEmpty && a.every((p) => p.isVerified)),
      ),
    ];
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: steps[i].$2
                      ? AppColors.green
                      : AppColors.border,
                  child: steps[i].$2
                      ? const Icon(Icons.check, size: 15, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  steps[i].$1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _Problem({required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
