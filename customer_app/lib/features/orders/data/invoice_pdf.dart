import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/widgets/brand_logo.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_item_model.dart';

// ── Brand palette (matches the Bubbles droplet blue) ─────────────────────────
final _blue = PdfColor.fromHex('#1E74E6');
final _blueDeep = PdfColor.fromHex('#0B57C9');
final _blueSoft = PdfColor.fromHex('#EAF2FE');
final _ink = PdfColor.fromHex('#0F172A');
final _grey = PdfColor.fromHex('#64748B');
final _line = PdfColor.fromHex('#E5EAF1');
final _green = PdfColor.fromHex('#177245');

/// Builds a downloadable, Pezvo-branded invoice PDF for an order.
///
/// Honours the admin tax settings: when `tax_enabled` is off (the default) it
/// renders a bill of supply with no tax lines; when on, it adds a CGST + SGST
/// breakup at the configured rate and prints the business GSTIN. Uses the app's
/// Poppins font (so ₹ renders and it looks on-brand) and the Pezvo logo.
Future<Uint8List> buildInvoicePdf({
  required OrderDetailModel order,
  required AppConfigState config,
  required String customerName,
  required String customerPhone,
}) async {
  // Fonts (branded) + logo. All best-effort: fall back gracefully if missing.
  pw.Font? regular, semibold, bold;
  pw.MemoryImage? logo;
  try {
    regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Poppins-Regular.ttf'),
    );
    semibold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'),
    );
    bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
  } catch (_) {}
  // The logo uploaded in admin when there is one, else the built-in logo.
  final logoUrl = config.brandLogoUrl;
  if (logoUrl != null) {
    try {
      final res = await Dio().get<List<int>>(
        logoUrl,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final bytes = res.data;
      if (bytes != null && bytes.isNotEmpty) {
        logo = pw.MemoryImage(Uint8List.fromList(bytes));
      }
    } catch (_) {}
  }
  if (logo == null) {
    try {
      logo = pw.MemoryImage(
        (await rootBundle.load(BrandLogo.asset)).buffer.asUint8List(),
      );
    } catch (_) {}
  }

  final theme =
      (regular != null && bold != null)
          ? pw.ThemeData.withFont(base: regular, bold: bold, italic: regular)
          : null;
  final doc = pw.Document(theme: theme);

  final taxOn = config.taxEnabled && config.taxPercent > 0;

  // Money math. Tax (when on) is added on top of the order total.
  final taxable = order.totalAmount;
  final taxAmt = taxOn ? taxable * config.taxPercent / 100 : 0.0;
  final grand = taxable + taxAmt;
  final paid =
      order.paymentStatus.toLowerCase() == 'captured' ||
      order.paymentStatus.toLowerCase() == 'paid';
  // A rider-counts order that hasn't been priced yet.
  final unpriced = order.items.isEmpty && grand <= 0;

  // Poppins carries the ₹ glyph; if the font ever fails to load we fall back to
  // Helvetica (no ₹), so use "Rs." in that case to keep amounts readable.
  final rupee = regular != null ? '₹' : 'Rs. ';
  String money(double v) => '$rupee${v.toStringAsFixed(2)}';
  final date = (order.deliveredAt ?? order.createdAt);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final dateStr =
      '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';

  pw.Widget microLabel(String t) => pw.Text(
    t,
    style: pw.TextStyle(
      fontSize: 7.5,
      font: semibold,
      letterSpacing: 0.6,
      color: _grey,
      fontWeight: pw.FontWeight.bold,
    ),
  );

  pw.Widget totalRow(
    String k,
    String v, {
    PdfColor? color,
    bool bold = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(k, style: pw.TextStyle(fontSize: 9, color: _grey)),
        pw.Text(
          v,
          style: pw.TextStyle(
            fontSize: 9,
            color: color ?? _ink,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      ],
    ),
  );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build:
          (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // ── Header band ──
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.fromLTRB(32, 30, 32, 22),
                decoration: pw.BoxDecoration(
                  color: _blueSoft,
                  border: pw.Border(
                    bottom: pw.BorderSide(color: _blue, width: 2.5),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (logo != null)
                          pw.Image(logo, height: 30)
                        else
                          pw.Text(
                            'Pezvo',
                            style: pw.TextStyle(
                              fontSize: 24,
                              font: bold,
                              fontWeight: pw.FontWeight.bold,
                              color: _blueDeep,
                            ),
                          ),
                        pw.SizedBox(height: 7),
                        pw.Text(
                          'Fresh laundry, without the laundry day.',
                          style: pw.TextStyle(fontSize: 8.5, color: _grey),
                        ),
                        pw.Text(
                          'Dry Clean  ·  Laundry  ·  Ironing',
                          style: pw.TextStyle(fontSize: 8.5, color: _grey),
                        ),
                        if (config.gstin.isNotEmpty)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 2),
                            child: pw.Text(
                              'GSTIN: ${config.gstin}',
                              style: pw.TextStyle(fontSize: 8.5, color: _grey),
                            ),
                          ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          taxOn ? 'TAX INVOICE' : 'INVOICE',
                          style: pw.TextStyle(
                            fontSize: 20,
                            font: bold,
                            fontWeight: pw.FontWeight.bold,
                            letterSpacing: 1,
                            color: _blueDeep,
                          ),
                        ),
                        pw.SizedBox(height: 8),
                        microLabel('INVOICE NO.'),
                        pw.Text(
                          '${config.invoicePrefix}/${order.orderNumber}',
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        microLabel('DATE'),
                        pw.Text(dateStr, style: pw.TextStyle(fontSize: 9.5)),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Body ──
              pw.Padding(
                padding: const pw.EdgeInsets.fromLTRB(32, 22, 32, 0),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    // Parties
                    pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              microLabel('BILLED TO'),
                              pw.SizedBox(height: 4),
                              pw.Text(
                                customerName.isEmpty ? '—' : customerName,
                                style: pw.TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              if (customerPhone.isNotEmpty)
                                pw.Text(
                                  customerPhone,
                                  style: pw.TextStyle(
                                    fontSize: 9,
                                    color: _grey,
                                  ),
                                ),
                              if (order.address != null)
                                pw.Padding(
                                  padding: const pw.EdgeInsets.only(
                                    top: 1,
                                    right: 20,
                                  ),
                                  child: pw.Text(
                                    order.address!.fullAddress,
                                    style: pw.TextStyle(
                                      fontSize: 9,
                                      color: _grey,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.end,
                          children: [
                            microLabel('ORDER'),
                            pw.SizedBox(height: 4),
                            pw.Text(
                              order.orderNumber,
                              style: pw.TextStyle(
                                fontSize: 10.5,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                            pw.SizedBox(height: 2),
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: pw.BoxDecoration(
                                color: _blueSoft,
                                borderRadius: pw.BorderRadius.circular(8),
                              ),
                              child: pw.Text(
                                order.statusLabel,
                                style: pw.TextStyle(
                                  fontSize: 8,
                                  color: _blueDeep,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 20),

                    // Items table
                    pw.Table(
                      columnWidths: {
                        0: const pw.FlexColumnWidth(5),
                        1: const pw.FlexColumnWidth(1.3),
                        2: const pw.FlexColumnWidth(2),
                        3: const pw.FlexColumnWidth(2),
                      },
                      children: [
                        pw.TableRow(
                          decoration: pw.BoxDecoration(color: _blue),
                          children: [
                            _th('ITEM'),
                            _th('QTY', align: pw.TextAlign.right),
                            _th('RATE', align: pw.TextAlign.right),
                            _th('AMOUNT', align: pw.TextAlign.right),
                          ],
                        ),
                        if (order.items.isEmpty)
                          _row(
                            'Laundry service',
                            unpriced ? '' : '1',
                            '',
                            unpriced ? 'At pickup' : money(order.totalAmount),
                            zebra: false,
                          ),
                        for (var i = 0; i < order.items.length; i++)
                          _row(
                            _itemLabel(order.items[i]),
                            '${order.items[i].quantity}',
                            money(order.items[i].pricePerPiece),
                            money(order.items[i].subtotal),
                            zebra: i.isOdd,
                          ),
                      ],
                    ),

                    if (unpriced)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 8),
                        child: pw.Text(
                          'Items are counted by our rider at pickup; the final bill is confirmed then.',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            color: _grey,
                            fontStyle: pw.FontStyle.italic,
                          ),
                        ),
                      ),
                    pw.SizedBox(height: 16),

                    // Totals card
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.end,
                      children: [
                        pw.Container(
                          width: 250,
                          padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
                          decoration: pw.BoxDecoration(
                            color: _blueSoft,
                            borderRadius: pw.BorderRadius.circular(12),
                          ),
                          child: pw.Column(
                            children: [
                              totalRow(
                                'Subtotal',
                                unpriced ? '—' : money(order.subTotal),
                              ),
                              if (order.studentDiscount > 0)
                                totalRow(
                                  'Student discount',
                                  '- ${money(order.studentDiscount)}',
                                  color: _green,
                                ),
                              if (order.coinDiscount > 0)
                                totalRow(
                                  'Coins redeemed',
                                  '- ${money(order.coinDiscount)}',
                                  color: _green,
                                ),
                              if (order.adminDiscount > 0)
                                totalRow(
                                  'Discount',
                                  '- ${money(order.adminDiscount)}',
                                  color: _green,
                                ),
                              if (order.couponDiscount > 0)
                                totalRow(
                                  order.appliedCouponCode != null &&
                                          order.appliedCouponCode!.isNotEmpty
                                      ? 'Coupon (${order.appliedCouponCode})'
                                      : 'Coupon',
                                  '- ${money(order.couponDiscount)}',
                                  color: _green,
                                ),
                              if (order.walletDiscount > 0)
                                totalRow(
                                  'Paid from Pezvo Wallet',
                                  '- ${money(order.walletDiscount)}',
                                  color: _green,
                                ),
                              if (taxOn) ...[
                                totalRow('Taxable value', money(taxable)),
                                totalRow(
                                  'CGST ${(config.taxPercent / 2).toStringAsFixed(1)}%',
                                  money(taxAmt / 2),
                                ),
                                totalRow(
                                  'SGST ${(config.taxPercent / 2).toStringAsFixed(1)}%',
                                  money(taxAmt / 2),
                                ),
                              ],
                              pw.SizedBox(height: 6),
                              pw.Divider(
                                color: _blue.shade(0.3),
                                thickness: 0.7,
                              ),
                              pw.SizedBox(height: 2),
                              pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                crossAxisAlignment:
                                    pw.CrossAxisAlignment.center,
                                children: [
                                  pw.Text(
                                    'TOTAL',
                                    style: pw.TextStyle(
                                      fontSize: 12,
                                      font: bold,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                  pw.Text(
                                    unpriced ? 'At pickup' : money(grand),
                                    style: pw.TextStyle(
                                      fontSize: unpriced ? 12 : 15,
                                      font: bold,
                                      fontWeight: pw.FontWeight.bold,
                                      color: _blueDeep,
                                    ),
                                  ),
                                ],
                              ),
                              pw.SizedBox(height: 8),
                              pw.Align(
                                alignment: pw.Alignment.centerRight,
                                child: pw.Container(
                                  padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: pw.BoxDecoration(
                                    color: paid ? _green : _blueDeep,
                                    borderRadius: pw.BorderRadius.circular(4),
                                  ),
                                  child: pw.Text(
                                    paid ? 'PAID' : 'PAYMENT DUE',
                                    style: pw.TextStyle(
                                      fontSize: 8,
                                      letterSpacing: 0.5,
                                      color: PdfColors.white,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.Spacer(),

              // ── Footer band ──
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.fromLTRB(32, 12, 32, 18),
                decoration: pw.BoxDecoration(
                  border: pw.Border(top: pw.BorderSide(color: _line)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      taxOn
                          ? 'Thank you for choosing Pezvo. This is a computer-generated invoice.'
                          : 'Thank you for choosing Pezvo. This is a bill of supply (no tax charged).',
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        color: _ink,
                        fontWeight: pw.FontWeight.bold,
                      ),
                      textAlign: pw.TextAlign.center,
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      '${config.invoiceBusinessName}  ·  Confidence in Every Fold.',
                      style: pw.TextStyle(fontSize: 8, color: _grey),
                      textAlign: pw.TextAlign.center,
                    ),
                  ],
                ),
              ),
            ],
          ),
    ),
  );

  return doc.save();
}

String _itemLabel(OrderItemModel it) {
  final parts = <String>[
    if (it.garmentTypeName.isNotEmpty) it.garmentTypeName,
    it.serviceName,
    if (it.treatmentName != null && it.treatmentName!.isNotEmpty)
      it.treatmentName!,
  ];
  return parts.join(' · ');
}

pw.Widget _th(String t, {pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 7, horizontal: 8),
  child: pw.Text(
    t,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: 8,
      letterSpacing: 0.5,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    ),
  ),
);

pw.TableRow _row(
  String item,
  String qty,
  String rate,
  String amount, {
  bool zebra = false,
}) => pw.TableRow(
  decoration: pw.BoxDecoration(
    color: zebra ? PdfColor.fromHex('#F7FAFF') : PdfColors.white,
    border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.7)),
  ),
  children: [
    _td(item),
    _td(qty, align: pw.TextAlign.right),
    _td(rate, align: pw.TextAlign.right),
    _td(amount, align: pw.TextAlign.right, bold: true),
  ],
);

pw.Widget _td(
  String t, {
  pw.TextAlign align = pw.TextAlign.left,
  bool bold = false,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 8),
  child: pw.Text(
    t,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: 9.5,
      color: _ink,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    ),
  ),
);
