import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/printing/printer_settings.dart';
import 'package:pezvo_operations/features/garments/printing/tag_print_service.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';

const reprintReasons = ['Lost', 'Damaged', 'Unreadable', 'Fell off'];

/// One tap: print [pieces] on this phone's chosen printer (PDF dialog by
/// default, or the paired Bluetooth label printer). Asks "why" only for a
/// reprint, because the server requires it. Returns true when the job left
/// the app; the result is shown as a snackbar.
Future<bool> printTagsNow(
  BuildContext context,
  WidgetRef ref,
  List<PieceModel> pieces,
) async {
  if (pieces.isEmpty) return false;
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.maybeOf(context);
  void snack(String m, {bool error = false, bool settings = false}) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(m),
        backgroundColor: error ? AppColors.red : AppColors.green,
        duration: Duration(seconds: error ? 6 : 4),
        action: settings && router != null
            ? SnackBarAction(
                label: 'Printer',
                textColor: Colors.white,
                onPressed: () => router.push('/facility/printer'),
              )
            : null,
      ),
    );
  }

  if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
    snack('Offline. Reconnect, then print.', error: true);
    return false;
  }
  String? reason;
  if (TagPrintService.needsReprintReason(pieces)) {
    reason = await askReason(
      context,
      title: pieces.length == 1
          ? 'Why reprint ${pieces.first.pieceCode}?'
          : 'Why reprint these tags?',
      presets: reprintReasons,
    );
    if (reason == null) return false;
  }
  final settings = await ref.read(printerSettingsProvider.notifier).current();
  final labelContext = await loadTagLabelContext(ref, pieces.first.orderId);
  final r = await ref
      .read(tagPrintServiceProvider)
      .printPieces(
        pieces,
        printer: activePrinter(settings),
        spec: settings.spec,
        context: labelContext,
        reason: reason,
      );
  snack(r.message, error: !r.printed, settings: !r.printed);
  return r.printed;
}
