import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_issues_card.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/scan_cues.dart';
import 'package:pezvo_operations/features/lookup/data/lookup_repository.dart';
import 'package:pezvo_operations/features/lookup/domain/lookup_models.dart';
import 'package:url_launcher/url_launcher.dart';

/// Scan lookup: scan or type any Pezvo code (garment tag, printed G-code,
/// order number) and see the parent order with every linked garment, line
/// and photo. Read-only. Riders only see orders they have a job on.
class LookupScreen extends ConsumerStatefulWidget {
  const LookupScreen({super.key});

  @override
  ConsumerState<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends ConsumerState<LookupScreen> {
  LookupResult? _result;
  String? _error;
  bool _busy = false;
  bool get _scanning => _result == null;

  /// Code behind the shown result, to refresh it after Found it / Returned.
  String? _lastCode;

  /// Piece ids with a Found it / Returned call in flight.
  final _acting = <String>{};

  bool get _isRider => ref.read(authProvider).isRider;

  Future<void> _lookup(String code) async {
    final c = code.trim();
    if (c.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref
          .read(lookupRepositoryProvider)
          .lookup(c, rider: _isRider);
      if (!mounted) return;
      if (r.found) {
        ScanCues.play(
          r.recovered
              ? (r.recoveredNeedsReturn ? ScanTone.info : ScanTone.ok)
              : r.matchedPiece?.isVoided == true
              ? ScanTone.info
              : ScanTone.ok,
        );
        setState(() {
          _busy = false;
          _result = r;
          _lastCode = c;
        });
      } else {
        ScanCues.play(ScanTone.problem);
        setState(() {
          _busy = false;
          _error = r.message;
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScanCues.play(ScanTone.problem);
      setState(() {
        _busy = false;
        _error = apiErrorMessage(
          e,
          fallback:
              'Could not look up this code. Check the internet and try again.',
        );
      });
    }
  }

  void _scanNext() => setState(() {
    _result = null;
    _error = null;
    _lastCode = null;
  });

  /// Re-reads the shown order after a change (keeps the result on error).
  Future<void> _refresh() async {
    final c = _lastCode;
    if (c == null) return;
    try {
      final r = await ref
          .read(lookupRepositoryProvider)
          .lookup(c, rider: _isRider);
      if (mounted && r.found) setState(() => _result = r);
    } catch (_) {}
  }

  Future<void> _pieceAction(
    LookupPiece p,
    Future<bool> Function() action,
  ) async {
    if (_acting.contains(p.id)) return;
    setState(() => _acting.add(p.id));
    final ok = await action();
    if (ok) await _refresh();
    if (mounted) setState(() => _acting.remove(p.id));
  }

  void _openOrder(LookupResult r) {
    final o = r.order!;
    if (_isRider) {
      final a = r.riderAssignmentId;
      if (a != null) context.push('/rider/job/$a');
      return;
    }
    context.push('/facility/order/${o.id}');
  }

  void _showPhoto(String url) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Text(
                    'Photo could not be loaded. Check the internet.',
                    style: TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 30),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      backgroundColor: PezvoTokens.bg,
      appBar: pezvoAppBar(
        title: 'Scan lookup',
        showBack: true,
        onBack: () {
          if (!_scanning) return _scanNext();
          if (context.canPop()) context.pop();
        },
      ),
      body: PhoneColumn(
        background: PezvoTokens.bg,
        child: r == null ? _scannerBody() : _resultBody(r),
      ),
      bottomNavigationBar: r == null ? null : _resultActions(r),
    );
  }

  // ── Scanner ──────────────────────────────────────────────────────────────
  Widget _scannerBody() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
    children: [
      const Text(
        'Scan any garment tag or order number to see the whole order.',
        style: TextStyle(
          color: PezvoTokens.textSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 12),
      CodeScannerView(
        hint: 'Point at a garment tag or order QR',
        height: 280,
        onCode: _lookup,
      ),
      const SizedBox(height: 12),
      if (_busy)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Center(
            child: CircularProgressIndicator(color: PezvoTokens.primary),
          ),
        ),
      if (_error != null) _errorBanner(_error!),
      const SizedBox(height: 8),
      const Text(
        'Works with: garment tag QR, printed code like G-7KQ2MX, or order number like PZV-20261220-0010.',
        style: TextStyle(color: PezvoTokens.textHint, fontSize: 12),
      ),
    ],
  );

  Widget _errorBanner(String msg) => Container(
    key: const ValueKey('lookup-error'),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: PezvoTokens.red.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: PezvoTokens.red.withValues(alpha: .35)),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline, color: PezvoTokens.red),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            msg,
            style: const TextStyle(
              color: PezvoTokens.red,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  // ── Result ───────────────────────────────────────────────────────────────
  Widget _resultActions(LookupResult r) {
    final canOpen = !_isRider || r.riderAssignmentId != null;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: PezvoTokens.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: BtnPrimary(
                label: 'Scan next',
                icon: Icons.qr_code_scanner,
                onPressed: _scanNext,
              ),
            ),
            if (canOpen) ...[
              const SizedBox(width: 10),
              Expanded(
                child: BtnOutline(
                  label: 'Open order',
                  icon: Icons.open_in_new,
                  onPressed: () => _openOrder(r),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _resultBody(LookupResult r) {
    final o = r.order!;
    final match = r.matchedPiece;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (r.recoveredText != null) ...[
          _recoveredBanner(r),
          const SizedBox(height: 12),
        ],
        _header(o, r.orderFlags),
        if (match != null) ...[const SizedBox(height: 12), _youScanned(match)],
        const SizedBox(height: 16),
        if (r.pieces.isNotEmpty) ...[
          _title('Garments (${r.activePieces.length})'),
          if (r.progressText != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                r.progressText!,
                style: const TextStyle(
                  color: PezvoTokens.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          ...r.sortedPieces.map(_pieceCard),
        ] else
          _note(
            o.garmentTrackingEnabled
                ? 'No garment tags yet.'
                : 'This order has no garment tags.',
          ),
        const SizedBox(height: 16),
        _title('Bill lines (${r.lines.length})'),
        if (r.lines.isEmpty) _note('No items counted yet.'),
        ...r.lines.map((l) => _lineRow(l, o.garmentTrackingEnabled)),
        if (r.shoeItems.isNotEmpty) ...[
          const SizedBox(height: 16),
          _title('Shoes (${r.shoeItems.length})'),
          ...r.shoeItems.map(
            (s) => PezvoCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _thumbs(s.photoUrls, size: 88),
                ],
              ),
            ),
          ),
        ],
        if (r.pickupPhotoUrls.isNotEmpty) ...[
          const SizedBox(height: 16),
          _title('Pickup photos (${r.pickupPhotoUrls.length})'),
          _thumbs(r.pickupPhotoUrls, size: 88),
        ],
        if (r.timeline.isNotEmpty) ...[
          const SizedBox(height: 16),
          _title('Timeline'),
          PezvoCard(
            child: Column(children: r.timeline.map(_eventRow).toList()),
          ),
        ],
      ],
    );
  }

  static final _when = DateFormat('d MMM, HH:mm');
  String _fmt(DateTime? d) => d == null ? '' : _when.format(d);

  Widget _recoveredBanner(LookupResult r) {
    final amber = r.recoveredNeedsReturn;
    final color = amber ? PezvoTokens.amber : PezvoTokens.green;
    return Container(
      key: const ValueKey('lookup-recovered'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 2),
      ),
      child: Row(
        children: [
          Icon(
            amber ? Icons.assignment_return_outlined : Icons.task_alt,
            color: color,
            size: 34,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              r.recoveredText!,
              style: const TextStyle(
                color: PezvoTokens.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(LookupOrder o, List<String> flags) {
    Widget fact(String k, String? v, {Widget? trailing}) =>
        v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    k,
                    style: const TextStyle(
                      color: PezvoTokens.textHint,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    v,
                    style: const TextStyle(
                      color: PezvoTokens.textPrimary,
                      fontSize: 15,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          );
    final phone = o.customerPhone;
    return PezvoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            o.orderNumber,
            style: const TextStyle(
              color: PezvoTokens.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PezvoChip(label: o.statusLabel, color: PezvoChipColor.teal),
              if (o.careKind != 'regular')
                CareLevelTag(code: o.careKind, large: true),
              if (o.isUrgent)
                const PezvoChip(label: 'Urgent', color: PezvoChipColor.red),
              for (final f in flags)
                PezvoChip(
                  label: f,
                  color: f.endsWith('to return')
                      ? PezvoChipColor.amber
                      : PezvoChipColor.red,
                ),
            ],
          ),
          fact('Customer', o.customerName),
          fact(
            'Phone',
            phone,
            trailing: phone == null
                ? null
                : IconButton(
                    tooltip: 'Call',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 40,
                    ),
                    icon: const Icon(Icons.call, color: PezvoTokens.green),
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                  ),
          ),
          fact('Address', [o.address, o.area].whereType<String>().join(' · ')),
          fact('Pickup slot', o.slotText),
          fact('Items', o.itemCount > 0 ? '${o.itemCount}' : null),
          fact(
            'Total',
            '₹${o.totalAmount.toStringAsFixed(0)} · ${o.paymentText}',
          ),
          fact('Pickup rider', o.pickupRiderName),
          fact('Delivery rider', o.deliveryRiderName),
          fact('Delivered', o.deliveredAt == null ? null : _fmt(o.deliveredAt)),
          if (o.specialInstructions != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: PezvoTokens.amber.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: PezvoTokens.amber.withValues(alpha: .4),
                ),
              ),
              child: Text(
                'Instructions: ${o.specialInstructions}',
                style: const TextStyle(
                  fontSize: 14,
                  color: PezvoTokens.textPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _youScanned(LookupPiece p) {
    final color = p.isVoided ? PezvoTokens.red : PezvoTokens.primary;
    return Container(
      key: const ValueKey('you-scanned'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 2),
      ),
      child: Row(
        children: [
          if (p.photoUrls.isNotEmpty) ...[
            GestureDetector(
              onTap: () => _showPhoto(p.photoUrls.first),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  p.photoUrls.first,
                  width: 84,
                  height: 84,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const SizedBox(width: 84, height: 84),
                ),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YOU SCANNED',
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .8,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      p.pieceCode,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: PezvoTokens.textPrimary,
                      ),
                    ),
                    if (p.isVoided) ...[
                      const SizedBox(width: 8),
                      _voidedBadge(),
                    ],
                  ],
                ),
                Text(
                  [p.label, p.colour].whereType<String>().join(' · '),
                  style: const TextStyle(
                    fontSize: 15,
                    color: PezvoTokens.textSecondary,
                  ),
                ),
                if (p.parentPieceCode != null)
                  Text(
                    'Part of ${p.parentPieceCode}',
                    style: const TextStyle(fontSize: 13),
                  ),
                if (p.isVoided && p.voidReason != null)
                  Text(
                    'Voided: ${p.voidReason}',
                    style: const TextStyle(
                      color: PezvoTokens.red,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _voidedBadge() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: PezvoTokens.red,
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text(
      'VOIDED',
      style: TextStyle(
        color: Colors.white,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: .6,
      ),
    ),
  );

  Widget _pieceCard(LookupPiece p) {
    final card = PezvoCard(
      margin: const EdgeInsets.only(bottom: 8),
      border: p.isMatch
          ? const BorderSide(color: PezvoTokens.primary, width: 2)
          : null,
      background: p.isMatch ? PezvoTokens.primary.withValues(alpha: .05) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                p.pieceCode,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: PezvoTokens.textPrimary,
                  decoration: p.isVoided ? TextDecoration.lineThrough : null,
                ),
              ),
              CareLevelTag(code: p.careLevel),
              if (p.isVoided) _voidedBadge(),
              if (p.isMatch)
                const PezvoChip(label: 'Scanned', color: PezvoChipColor.teal),
              if (p.isOnHold && !p.isVoided)
                PezvoChip(
                  label:
                      'On hold${p.holdReason != null ? ': ${p.holdReason}' : ''}',
                  color: PezvoChipColor.amber,
                ),
              if (p.problemFlag != null)
                PezvoChip(label: p.problemFlag!, color: PezvoChipColor.red),
              if (p.returnPending)
                const PezvoChip(
                  label: 'Found · to return',
                  color: PezvoChipColor.amber,
                )
              else if (p.foundAt != null && p.problemFlag == null)
                const PezvoChip(label: 'Found', color: PezvoChipColor.green),
              if (p.packedManually)
                const PezvoChip(
                  label: 'Packed by hand',
                  color: PezvoChipColor.grey,
                ),
              if (p.handedOverManually)
                const PezvoChip(
                  label: 'Handed over by hand',
                  color: PezvoChipColor.grey,
                ),
            ],
          ),
          if (p.isMissing || p.isLost) _missingDetail(p),
          const SizedBox(height: 4),
          Text(
            [p.label, p.colour].whereType<String>().join(' · '),
            style: const TextStyle(
              fontSize: 15,
              color: PezvoTokens.textPrimary,
            ),
          ),
          if (p.lineLabel != null || p.parentPieceCode != null)
            Text(
              [
                if (p.lineLabel != null) p.lineLabel!,
                if (p.parentPieceCode != null) 'part of ${p.parentPieceCode}',
              ].join(' · '),
              style: const TextStyle(
                fontSize: 13,
                color: PezvoTokens.textSecondary,
              ),
            ),
          if (p.isVoided && p.voidReason != null)
            Text(
              'Voided: ${p.voidReason}',
              style: const TextStyle(color: PezvoTokens.red, fontSize: 13),
            ),
          if (p.careNotes != null)
            Text('Care: ${p.careNotes}', style: const TextStyle(fontSize: 13)),
          if (p.conditionNotes != null)
            Text(
              'Condition: ${p.conditionNotes}',
              style: const TextStyle(fontSize: 13),
            ),
          if (!p.isVoided) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _tick('Scanned in', p.scannedInAt, p.scannedInByName),
                _tick('Packed', p.packedAt, p.packedByName),
                _tick('Handed over', p.handedOverAt, p.handedOverByName),
              ],
            ),
          ],
          if (p.photoUrls.isNotEmpty) ...[
            const SizedBox(height: 8),
            _thumbs(p.photoUrls, size: 60),
          ],
          if (!_isRider && (p.canMarkFound || p.returnPending)) ...[
            const SizedBox(height: 10),
            _pieceButton(p),
          ],
        ],
      ),
    );
    return p.isVoided ? Opacity(opacity: .55, child: card) : card;
  }

  Widget _missingDetail(LookupPiece p) {
    final who = [
      if (p.missingReasonLabel != null) p.missingReasonLabel!,
      if (p.missingByName != null) 'by ${p.missingByName}',
      if (p.missingAt != null) _fmt(p.missingAt),
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      width: double.infinity,
      decoration: BoxDecoration(
        color: PezvoTokens.red.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.isLost ? 'Closed as lost' : 'Reported missing',
            style: const TextStyle(
              color: PezvoTokens.red,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (who.isNotEmpty)
            Text(who, style: const TextStyle(fontSize: 13)),
          if (p.missingNote != null)
            Text(
              '“${p.missingNote}”',
              style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic),
            ),
          if (p.isLost && p.lostResolution != null)
            Text(
              p.lostResolution!,
              style: const TextStyle(fontSize: 13),
            ),
          if (p.missingPhotoUrl != null) ...[
            const SizedBox(height: 6),
            _thumbs([p.missingPhotoUrl!], size: 60),
          ],
        ],
      ),
    );
  }

  Widget _pieceButton(LookupPiece p) {
    final busy = _acting.contains(p.id);
    final found = p.canMarkFound;
    final color = found ? PezvoTokens.green : PezvoTokens.primary;
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        key: ValueKey('lookup-${found ? 'found' : 'returned'}-${p.pieceCode}'),
        onPressed: busy
            ? null
            : () => _pieceAction(
                p,
                () => found
                    ? markPieceFound(context, ref, p.id)
                    : markPieceReturned(context, ref, p.id),
              ),
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
        ),
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(found ? Icons.task_alt : Icons.assignment_return_outlined),
        label: Text(
          found ? 'Found it' : 'Returned to customer',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
      ),
    );
  }

  Widget _tick(String label, DateTime? at, String? by) {
    final on = at != null;
    final color = on ? PezvoTokens.green : PezvoTokens.textHint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: on
            ? PezvoTokens.green.withValues(alpha: .08)
            : const Color(0xFFF1F5F4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (on)
            Text(
              [?by, _fmt(at)].join(' · '),
              style: const TextStyle(
                fontSize: 11,
                color: PezvoTokens.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _lineRow(LookupLine l, bool tagged) {
    final mismatch = tagged && l.taggedCount != l.quantity;
    return PezvoCard(
      margin: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    CareLevelTag(code: l.careLevel),
                    Text(
                      '₹${l.pricePerPiece.toStringAsFixed(0)} each',
                      style: const TextStyle(
                        fontSize: 12,
                        color: PezvoTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '× ${l.quantity}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (tagged)
                Text(
                  '${l.taggedCount} tagged',
                  style: TextStyle(
                    fontSize: 12,
                    color: mismatch
                        ? PezvoTokens.amber
                        : PezvoTokens.textSecondary,
                    fontWeight: mismatch ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _eventRow(LookupEvent e) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            _fmt(e.at),
            style: const TextStyle(fontSize: 12, color: PezvoTokens.textHint),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [e.title, if (e.pieceCode != null) e.pieceCode!].join(' · '),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (e.detail != null || e.actorName != null)
                Text(
                  [
                    if (e.detail != null) e.detail!,
                    if (e.actorName != null) e.actorName!,
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: PezvoTokens.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _thumbs(List<String> urls, {required double size}) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: urls
        .map(
          (u) => GestureDetector(
            onTap: () => _showPhoto(u),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                u,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: size,
                  height: size,
                  color: const Color(0xFFE5ECEB),
                  child: const Icon(
                    Icons.broken_image_outlined,
                    color: PezvoTokens.textHint,
                  ),
                ),
              ),
            ),
          ),
        )
        .toList(),
  );

  Widget _title(String text) =>
      SectionTitle(text, padding: const EdgeInsets.fromLTRB(0, 4, 0, 8));

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(color: PezvoTokens.textSecondary, fontSize: 14),
    ),
  );
}
