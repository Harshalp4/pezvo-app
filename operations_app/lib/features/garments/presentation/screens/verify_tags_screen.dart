import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/scan_cues.dart';

/// Step 3 "Scan to check". The camera stays open: scan tag after tag, each
/// one ticks off with a beep. Only a tag of THIS order counts; anything else
/// gets a short inline message (no dialogs). When the last garment is
/// checked the order is sent to cleaning automatically (server release).
///
/// Pops `true` once the order was released.
class VerifyTagsScreen extends ConsumerStatefulWidget {
  final String orderId;
  const VerifyTagsScreen({super.key, required this.orderId});

  @override
  ConsumerState<VerifyTagsScreen> createState() => _VerifyTagsScreenState();
}

class _VerifyTagsScreenState extends ConsumerState<VerifyTagsScreen> {
  GarmentOrder? _order;
  String? _loadError;
  ScanNote? _note;
  bool _releasing = false;
  bool _released = false;
  String? _releaseError;
  // Same code retried after a network error reuses its key.
  final _keys = <String, String>{};

  GarmentRepository get _repo => ref.read(garmentRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final o = await _repo.getOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = o;
        _released = o.isReleased;
      });
      // Opened with everything already checked (e.g. an earlier release
      // was refused): try again so the reason is shown.
      if (!o.isReleased && TagCheckProgress.of(o).allChecked) _release();
    } catch (e) {
      if (mounted) setState(() => _loadError = apiErrorMessage(e));
    }
  }

  void _show(ScanNote n) {
    ScanCues.play(n.tone);
    if (mounted) setState(() => _note = n);
  }

  Future<void> _onCode(String code) async {
    if (_released) return;
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      _show(
        const ScanNote(
          ScanTone.problem,
          'Offline. Reconnect, then scan this tag again.',
        ),
      );
      return;
    }
    final dup = localDuplicateNote(_order, code);
    if (dup != null) {
      _show(dup);
      return;
    }
    final k = ScanDebouncer.normalize(code);
    final key = _keys.putIfAbsent(k, GarmentRepository.newIdempotencyKey);
    try {
      final r = await _repo.verifyTag(
        widget.orderId,
        code,
        idempotencyKey: key,
      );
      _keys.remove(k);
      if (!mounted) return;
      if (r.order != null) setState(() => _order = r.order);
      _show(noteForVerify(r));
      if (r.ok && TagCheckProgress.of(_order).allChecked) _release();
    } catch (e) {
      _show(ScanNote(ScanTone.problem, '${apiErrorMessage(e)} Scan it again.'));
    }
  }

  Future<void> _release() async {
    if (_releasing || _released) return;
    setState(() {
      _releasing = true;
      _releaseError = null;
    });
    try {
      final o = await _repo.release(widget.orderId);
      ref.read(facilityOrdersProvider.notifier).loadOrders();
      ref.invalidate(facilityStatsProvider);
      ref.invalidate(facilityOrderDetailProvider(widget.orderId));
      if (!mounted) return;
      setState(() {
        _order = o;
        _released = true;
        _releasing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _releasing = false;
        _releaseError = apiErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    final progress = TagCheckProgress.of(o);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_released);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          title: Text(
            o == null ? 'Scan to check' : 'Scan to check · #${o.orderNumber}',
          ),
        ),
        body: Column(
          children: [
            const OfflineBanner(),
            Expanded(
              child: _released ? _done(progress) : _scanning(o, progress),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scanning(GarmentOrder? o, TagCheckProgress progress) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        CodeScannerView(
          onCode: _onCode,
          height: 220,
          hint: 'Scan each tag. It beeps for every one.',
        ),
        const SizedBox(height: 12),
        if (_note != null) ScanNoteBanner(note: _note!),
        const SizedBox(height: 14),
        if (o == null && _loadError != null)
          _Problem(message: _loadError!, onRetry: _load)
        else if (o == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          )
        else if (progress.total == 0)
          const _Problem(
            message:
                'No tags to check yet. Go back, print the tags, then scan them here.',
          )
        else ...[
          _ProgressHeader(progress),
          if (progress.allChecked) ...[
            const SizedBox(height: 12),
            _releaseCard(),
          ],
          if (progress.remaining.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('STILL TO CHECK (${progress.remaining.length})'),
            ...progress.remaining.map((p) => _PieceRow(p, onReprint: _reprint)),
          ],
          if (progress.checked.isNotEmpty) ...[
            const SizedBox(height: 8),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                minTileHeight: 48,
                title: _section('CHECKED (${progress.checked.length})'),
                children: progress.checked.map((p) => _PieceRow(p)).toList(),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _reprint(PieceModel p) async {
    await printTagsNow(context, ref, [p]);
    // Print count changed (a reprint needs a reason next time).
    try {
      final o = await _repo.getOrder(widget.orderId);
      if (mounted) setState(() => _order = o);
    } catch (_) {}
  }

  Widget _releaseCard() {
    if (_releaseError != null) {
      return _card(
        color: AppColors.red.withValues(alpha: .06),
        border: AppColors.red.withValues(alpha: .4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'All tags are checked, but the order was not sent to cleaning:',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(_releaseError!, style: TextStyle(color: AppColors.red)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _release,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Try again'),
              ),
            ),
          ],
        ),
      );
    }
    return _card(
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'All checked. Sending to cleaning…',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _done(TagCheckProgress progress) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle, color: AppColors.green, size: 72),
          const SizedBox(height: 12),
          Text(
            progress.total == 0
                ? 'Done'
                : 'All ${progress.total} garment${progress.total == 1 ? '' : 's'} checked',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'The order is now in cleaning.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.green,
                foregroundColor: Colors.white,
              ),
              child: const Text(
                'Done',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );

  Widget _card({required Widget child, Color? color, Color? border}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color ?? AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border ?? AppColors.border),
        ),
        child: child,
      );
}

class _ProgressHeader extends StatelessWidget {
  final TagCheckProgress p;
  const _ProgressHeader(this.p);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            p.label,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
          if (!p.allChecked)
            Text(
              '${p.remaining.length} to go',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        p.summaryLine,
        style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
      ),
      const SizedBox(height: 8),
      LinearProgressIndicator(
        value: p.fraction,
        minHeight: 8,
        color: AppColors.green,
        backgroundColor: AppColors.border,
        borderRadius: BorderRadius.circular(8),
      ),
    ],
  );
}

/// Inline result of the last scan: green / amber / red, never a dialog.
class ScanNoteBanner extends StatelessWidget {
  final ScanNote note;
  const ScanNoteBanner({super.key, required this.note});

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (note.tone) {
      ScanTone.ok => (AppColors.green, Icons.check_circle),
      ScanTone.info => (AppColors.amber, Icons.info_outline),
      ScanTone.problem => (AppColors.red, Icons.error_outline),
    };
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        border: Border.all(color: color.withValues(alpha: .5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              note.message,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PieceRow extends StatelessWidget {
  final PieceModel p;
  final void Function(PieceModel)? onReprint;
  const _PieceRow(this.p, {this.onReprint});

  @override
  Widget build(BuildContext context) {
    final photo = p.photoUrls.isEmpty ? null : p.photoUrls.first;
    final placeholder = ColoredBox(
      color: AppColors.background,
      child: Icon(
        p.isVerified ? Icons.check : Icons.checkroom_outlined,
        color: p.isVerified ? AppColors.green : AppColors.textSecondary,
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 44,
              height: 44,
              child: photo == null
                  ? placeholder
                  : Image.network(
                      photo,
                      fit: BoxFit.cover,
                      cacheWidth: 132,
                      errorBuilder: (_, _, _) => placeholder,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [pieceName(p), if (p.colour != null) p.colour!].join(', '),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                Text(
                  '${p.pieceCode} · ${p.routeLabel}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (onReprint != null)
            IconButton(
              tooltip: 'Reprint this tag',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.print_outlined, color: AppColors.primary),
              onPressed: () => onReprint!(p),
            )
          else if (p.isVerified)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.check_circle, color: AppColors.green),
            ),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _Problem({required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ),
        ],
      ],
    ),
  );
}
