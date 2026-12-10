import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';
import 'package:pezvo_operations/features/garments/printing/printer_settings.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_print_service.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';

class TagPrintArgs {
  final List<PieceModel> pieces;
  const TagPrintArgs(this.pieces);
}

/// Label preview + print with a choice of printer and label size. The
/// normal path is the one-tap "Print tags" button; this screen is for
/// checking the layout, sharing the PDF or reprinting a few tags.
/// Every attempt (printed or failed) is recorded on the server.
class TagPrintScreen extends ConsumerStatefulWidget {
  final TagPrintArgs args;
  const TagPrintScreen({super.key, required this.args});

  @override
  ConsumerState<TagPrintScreen> createState() => _TagPrintScreenState();
}

class _TagPrintScreenState extends ConsumerState<TagPrintScreen> {
  TagPrinter? _printer;
  TagLabelContext _labelContext = TagLabelContext.empty;
  bool _busy = false;
  String? _message;

  List<PieceModel> get _pieces => widget.args.pieces;
  bool get _isReprint => TagPrintService.needsReprintReason(_pieces);

  @override
  void initState() {
    super.initState();
    if (_pieces.isNotEmpty) {
      loadTagLabelContext(ref, _pieces.first.orderId).then((c) {
        if (mounted) setState(() => _labelContext = c);
      });
    }
  }

  List<TagPrinter> _choices(PrinterSettings s) => [
    if (s.usesBluetooth) activePrinter(s),
    const PdfTagPrinter(),
    const PdfSharePrinter(),
  ];

  List<TagLabelData> get _tags => [
    for (final p in _pieces) TagLabelData.fromPiece(p, _labelContext),
  ];

  Future<Uint8List> _pdf(LabelSpec spec) => buildTagPdf(_tags, spec);

  Future<void> _print(PrinterSettings s, TagPrinter printer) async {
    if (_busy || _pieces.isEmpty) return;
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      setState(() => _message = 'Offline. Reconnect, then print.');
      return;
    }
    String? reason;
    if (_isReprint) {
      reason = await askReason(
        context,
        title: 'Why reprint?',
        presets: reprintReasons,
      );
      if (reason == null) return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final r = await ref
        .read(tagPrintServiceProvider)
        .printPieces(
          _pieces,
          printer: printer,
          spec: s.spec,
          context: _labelContext,
          reason: reason,
        );
    if (!mounted) return;
    if (r.printed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.message), backgroundColor: AppColors.green),
      );
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _message = r.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(printerSettingsProvider);
    final choices = _choices(settings);
    final printer = choices.firstWhere(
      (p) => p.adapterId == _printer?.adapterId,
      orElse: () => choices.first,
    );
    final n = _pieces.length;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          '${_isReprint ? 'Reprint' : 'Print'} $n tag${n == 1 ? '' : 's'}',
        ),
        actions: [
          IconButton(
            tooltip: 'Printer settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/facility/printer'),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Container(
            width: double.infinity,
            color: AppColors.amber.withValues(alpha: .12),
            padding: const EdgeInsets.all(12),
            child: Text(
              'Check the layout, then print. A tag only counts once it is stuck on the garment and scanned.',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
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
                    initialValue: LabelSpec.presets.contains(settings.spec)
                        ? settings.spec
                        : LabelSpec.fallback,
                    decoration: const InputDecoration(
                      labelText: 'Label size',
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
                            ref
                                .read(printerSettingsProvider.notifier)
                                .update(settings.copyWith(spec: s));
                          },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: printer.adapterId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Send to',
                      border: OutlineInputBorder(),
                    ),
                    items: choices
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.adapterId,
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (id) => setState(
                            () => _printer = choices.firstWhere(
                              (p) => p.adapterId == id,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PdfPreview(
              key: ValueKey(Object.hash(settings.spec, _labelContext)),
              build: (_) => _pdf(settings.spec),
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
                  onPressed: _busy ? null : () => _print(settings, printer),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.print),
                  label: Text(
                    _busy ? 'Printing…' : 'Print',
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
