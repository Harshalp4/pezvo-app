import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';

/// What happened when labels were handed to a printer adapter. `submitted`
/// only means the job left the app — it is NOT proof a label was printed.
class PrintAttempt {
  final bool submitted;
  final String? error;
  const PrintAttempt.submitted() : submitted = true, error = null;
  const PrintAttempt.failed(this.error) : submitted = false;
}

/// Printer boundary. Production label printers (Zebra / TSC / Brother over
/// Bluetooth, Wi-Fi or USB) get their own adapter here once the hardware and
/// label stock are chosen and tested. Nothing outside this file knows which
/// printer is used.
abstract class TagPrinter {
  /// Recorded on the server with every print event.
  String get adapterId;
  String get name;

  /// False for development / preview paths. The UI says so plainly.
  bool get validatedForProduction;

  Future<PrintAttempt> printLabels(
    Uint8List pdf,
    LabelSpec spec, {
    required String jobName,
  });
}

/// Development path: the phone's own print dialog (AirPrint on iOS, the
/// Android print service). Works with office printers and PDF output; it has
/// not been validated with any label printer or laundry-rated stock.
class SystemDialogPrinter implements TagPrinter {
  const SystemDialogPrinter();
  @override
  String get adapterId => 'system-print-dialog';
  @override
  String get name => 'Phone print dialog (preview)';
  @override
  bool get validatedForProduction => false;

  @override
  Future<PrintAttempt> printLabels(
    Uint8List pdf,
    LabelSpec spec, {
    required String jobName,
  }) async {
    try {
      final ok = await Printing.layoutPdf(
        name: jobName,
        format: spec.format,
        usePrinterSettings: true,
        onLayout: (_) async => pdf,
      );
      return ok
          ? const PrintAttempt.submitted()
          : const PrintAttempt.failed('Cancelled in the print dialog');
    } catch (e) {
      return PrintAttempt.failed('Print dialog error: $e');
    }
  }
}

/// Development path: share/save the label PDF (e.g. to a desktop label tool).
class PdfSharePrinter implements TagPrinter {
  const PdfSharePrinter();
  @override
  String get adapterId => 'pdf-share';
  @override
  String get name => 'Share label PDF (preview)';
  @override
  bool get validatedForProduction => false;

  @override
  Future<PrintAttempt> printLabels(
    Uint8List pdf,
    LabelSpec spec, {
    required String jobName,
  }) async {
    try {
      final ok = await Printing.sharePdf(bytes: pdf, filename: '$jobName.pdf');
      return ok
          ? const PrintAttempt.submitted()
          : const PrintAttempt.failed('Share cancelled');
    } catch (e) {
      return PrintAttempt.failed('Share failed: $e');
    }
  }
}

const tagPrinters = <TagPrinter>[SystemDialogPrinter(), PdfSharePrinter()];
