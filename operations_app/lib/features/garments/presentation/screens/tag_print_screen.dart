import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';

class TagPrintArgs {
  final List<PieceModel> pieces;
  const TagPrintArgs(this.pieces);
}

/// Label preview + print. Records every attempt (submitted or failed) on the
/// server. A printed label still has to be scanned on the garment.
class TagPrintScreen extends ConsumerStatefulWidget {
  final TagPrintArgs args;
  const TagPrintScreen({super.key, required this.args});

  @override
  ConsumerState<TagPrintScreen> createState() => _TagPrintScreenState();
}

class _TagPrintScreenState extends ConsumerState<TagPrintScreen> {
  LabelSpec _spec = LabelSpec.fallback;
  TagPrinter _printer = tagPrinters.first;
  bool _busy = false;
  // Kept until the server confirms, so a retry after a network error can't
  // record the same print twice.
  String? _pendingKey;
  bool? _pendingSubmitted;
  String? _pendingError;
  String? _reason;
  String? _message;

  List<PieceModel> get _pieces => widget.args.pieces;
  bool get _isReprint => _pieces.any((p) => p.printCount > 0);

  @override
  void initState() {
    super.initState();
    LabelSpec.load().then((s) {
      if (mounted) setState(() => _spec = s);
    });
  }

  Future<Uint8List> _pdf() => buildTagPdf(_pieces, _spec);

  Future<void> _print() async {
    if (_busy) return;
    if (_isReprint && _reason == null) {
      final r = await askReason(
        context,
        title: 'Why reprint?',
        presets: const ['Lost', 'Damaged', 'Unreadable', 'Fell off'],
      );
      if (r == null) return;
      setState(() => _reason = r);
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    if (_pendingKey == null) {
      final attempt = await _printer.printLabels(
        await _pdf(),
        _spec,
        jobName: 'pezvo-tags-${_pieces.first.orderNumber}',
      );
      _pendingKey = GarmentRepository.newIdempotencyKey();
      _pendingSubmitted = attempt.submitted;
      _pendingError = attempt.error;
    }
    await _record();
  }

  Future<void> _record() async {
    try {
      await ref
          .read(garmentRepositoryProvider)
          .recordPrint(
            pieceIds: _pieces.map((p) => p.id).toList(),
            submitted: _pendingSubmitted!,
            adapter: _printer.adapterId,
            idempotencyKey: _pendingKey!,
            reason: _reason,
            error: _pendingError,
          );
      final submitted = _pendingSubmitted!;
      final err = _pendingError;
      _pendingKey = null;
      if (!mounted) return;
      if (submitted) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _busy = false;
          _message = '${err ?? 'Not printed'}. Nothing changed; try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message =
            '${apiErrorMessage(e, fallback: 'Could not save the print')}. Tap Retry saving.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pendingKey != null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          _isReprint
              ? 'Reprint ${_pieces.length} tag${_pieces.length == 1 ? '' : 's'}'
              : 'Print ${_pieces.length} tag${_pieces.length == 1 ? '' : 's'}',
        ),
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Container(
            width: double.infinity,
            color: AppColors.amber.withValues(alpha: .12),
            padding: const EdgeInsets.all(12),
            child: Text(
              'Preview output, not a tested label printer. A tag only counts once you attach it and scan it.',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<LabelSpec>(
                    initialValue: LabelSpec.presets.contains(_spec)
                        ? _spec
                        : LabelSpec.fallback,
                    decoration: const InputDecoration(
                      labelText: 'Label size',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: LabelSpec.presets
                        .map(
                          (s) =>
                              DropdownMenuItem(value: s, child: Text(s.label)),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (s) {
                            if (s == null) return;
                            setState(() => _spec = s);
                            s.save();
                          },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<TagPrinter>(
                    initialValue: _printer,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Send to',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: tagPrinters
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _busy || pending
                        ? null
                        : (p) => setState(() => _printer = p ?? _printer),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PdfPreview(
              key: ValueKey(_spec),
              build: (_) => _pdf(),
              allowPrinting: false,
              allowSharing: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              maxPageWidth: 360,
              pdfFileName: 'pezvo-tags.pdf',
              loadingWidget: const CircularProgressIndicator(),
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ScanFeedback(ok: false, message: _message!),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : (pending
                            ? () {
                                setState(() => _busy = true);
                                _record();
                              }
                            : _print),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(pending ? Icons.refresh : Icons.print),
                  label: Text(
                    pending ? 'Retry saving' : 'Print',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
