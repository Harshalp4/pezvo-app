import 'package:printing/printing.dart';
import 'package:pezvo_operations/features/garments/printing/bag_label.dart';
import 'package:pezvo_operations/features/garments/printing/bag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/bluetooth_transport.dart';
import 'package:pezvo_operations/features/garments/printing/printer_settings.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tspl.dart';

/// What happened when labels were handed to a printer adapter. `submitted`
/// only means the job left the app — it is NOT proof a label was printed.
class PrintAttempt {
  final bool submitted;
  final String? error;
  const PrintAttempt.submitted() : submitted = true, error = null;
  const PrintAttempt.failed(this.error) : submitted = false;
}

/// Printer boundary. Screens hand over [TagLabelData]; each adapter turns it
/// into its own format (PDF pages, TSPL commands…). Nothing outside this
/// folder knows which printer is used.
abstract class TagPrinter {
  /// Recorded on the server with every print event.
  String get adapterId;
  String get name;

  /// False for development / preview paths. The UI says so plainly.
  bool get validatedForProduction;

  Future<PrintAttempt> printTags(
    List<TagLabelData> tags,
    LabelSpec spec, {
    required String jobName,
  });
}

/// Fallback / default: the phone's own print dialog (AirPrint on iOS, the
/// Android print service) with a PDF, one page per label. Works with office
/// printers and PDF output; not validated with a label printer.
class PdfTagPrinter implements TagPrinter {
  const PdfTagPrinter();
  @override
  String get adapterId => 'system-print-dialog';
  @override
  String get name => 'Phone print dialog (PDF)';
  @override
  bool get validatedForProduction => false;

  @override
  Future<PrintAttempt> printTags(
    List<TagLabelData> tags,
    LabelSpec spec, {
    required String jobName,
  }) async {
    try {
      final pdf = await buildTagPdf(tags, spec);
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
  String get name => 'Share label PDF';
  @override
  bool get validatedForProduction => false;

  @override
  Future<PrintAttempt> printTags(
    List<TagLabelData> tags,
    LabelSpec spec, {
    required String jobName,
  }) async {
    try {
      final pdf = await buildTagPdf(tags, spec);
      final ok = await Printing.sharePdf(bytes: pdf, filename: '$jobName.pdf');
      return ok
          ? const PrintAttempt.submitted()
          : const PrintAttempt.failed('Share cancelled');
    } catch (e) {
      return PrintAttempt.failed('Share failed: $e');
    }
  }
}

/// Direct Bluetooth thermal label printer speaking TSPL (TSC, Xprinter,
/// iDPRT, Munbyn and most 203 dpi budget label printers). No dialog: one tap
/// sends every tag of the order.
class BluetoothTsplPrinter implements TagPrinter {
  final String address;
  final String printerName;
  final RawPrinterTransport transport;

  const BluetoothTsplPrinter({
    required this.address,
    required this.printerName,
    this.transport = const PrintBluetoothThermalTransport(),
  });

  @override
  String get adapterId => 'bluetooth-tspl';
  @override
  String get name => printerName;
  @override
  bool get validatedForProduction => false;

  @override
  Future<PrintAttempt> printTags(
    List<TagLabelData> tags,
    LabelSpec spec, {
    required String jobName,
  }) {
    final b = TsplLabelBuilder(widthMm: spec.widthMm, heightMm: spec.heightMm);
    return _send([b.header(), ...tags.map(b.label)], labels: tags.length);
  }

  /// The order bag label (QR of the order) on the same stock.
  Future<PrintAttempt> printBagLabel(BagLabelData bag, LabelSpec spec) {
    final b = TsplBagLabelBuilder(
      widthMm: spec.widthMm,
      heightMm: spec.heightMm,
    );
    return _send([b.base.header(), b.label(bag)], labels: 1);
  }

  /// One label for lining up the stock and checking darkness.
  Future<PrintAttempt> printTest(LabelSpec spec) {
    final b = TsplLabelBuilder(widthMm: spec.widthMm, heightMm: spec.heightMm);
    return _send([b.testLabel()], labels: 1);
  }

  Future<PrintAttempt> _send(List<String> chunks, {required int labels}) async {
    try {
      if (!await transport.isConnected()) {
        if (!await transport.connect(address)) {
          return PrintAttempt.failed(
            'Could not connect to $printerName. Check it is switched on and close to the phone',
          );
        }
      }
      // Header first, then one write per label, so a dropped connection
      // part-way can say how many went out.
      final headerChunks = chunks.length - labels;
      for (var i = 0; i < chunks.length; i++) {
        final ok = await transport.write(TsplLabelBuilder.toBytes(chunks[i]));
        if (!ok) {
          final sent = (i - headerChunks).clamp(0, labels);
          return PrintAttempt.failed(
            sent == 0
                ? 'The printer did not accept the job'
                : 'Connection dropped after $sent of $labels tags',
          );
        }
      }
      return const PrintAttempt.submitted();
    } on BluetoothProblem catch (e) {
      return PrintAttempt.failed(e.message);
    } catch (e) {
      return PrintAttempt.failed('Bluetooth error: $e');
    }
  }
}

/// The printer to use on this phone right now. PDF unless a Bluetooth
/// printer was picked in Printer settings.
TagPrinter activePrinter(PrinterSettings s) => s.usesBluetooth
    ? BluetoothTsplPrinter(
        address: s.bluetoothAddress!,
        printerName: s.bluetoothName ?? 'Bluetooth printer',
      )
    : const PdfTagPrinter();

/// Prints the order bag label on this phone's printer: the paired Bluetooth
/// label printer, else the phone print dialog (PDF).
Future<PrintAttempt> printBagLabelOn(
  PrinterSettings s,
  BagLabelData bag,
) async {
  final printer = activePrinter(s);
  if (printer is BluetoothTsplPrinter) {
    return printer.printBagLabel(bag, s.spec);
  }
  try {
    final pdf = await buildBagLabelPdf(bag, s.spec);
    final ok = await Printing.layoutPdf(
      name: 'pezvo-bag-${bag.orderNumber}',
      format: s.spec.format,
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
