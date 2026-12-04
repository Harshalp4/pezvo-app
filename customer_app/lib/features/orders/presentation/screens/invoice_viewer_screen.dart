import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// Shows the invoice PDF inside the app, like a document viewer, instead of
/// the system print sheet. Share sits in the app bar; printing is not offered
/// here (it's still reachable from the share sheet).
class InvoiceViewerScreen extends StatelessWidget {
  final Uint8List bytes;
  final String filename;
  final String orderNumber;

  const InvoiceViewerScreen({
    super.key,
    required this.bytes,
    required this.filename,
    required this.orderNumber,
  });

  static Future<void> open(
    BuildContext context, {
    required Uint8List bytes,
    required String filename,
    required String orderNumber,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => InvoiceViewerScreen(
              bytes: bytes,
              filename: filename,
              orderNumber: orderNumber,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close_rounded, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Invoice',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            Text(
              orderNumber,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Share invoice',
            icon: Icon(Icons.ios_share_rounded, color: c.primary),
            onPressed:
                () => Printing.sharePdf(bytes: bytes, filename: filename),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: PdfPreview(
        build: (_) async => bytes,
        // A viewer, not a print dialog: no page-format/orientation controls,
        // no print button, no bottom action bar.
        useActions: false,
        allowPrinting: false,
        allowSharing: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: filename,
        scrollViewDecoration: BoxDecoration(color: c.background),
        pdfPreviewPageDecoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        loadingWidget: const Center(child: CircularProgressIndicator()),
        onError:
            (context, _) => const Center(
              child: Text('Couldn’t open the invoice. Please try again.'),
            ),
      ),
    );
  }
}
