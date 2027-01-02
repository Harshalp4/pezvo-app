import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// The order QR used everywhere (bag labels, counter receipts, apps). Staff
/// scan it with the camera or a barcode gun and Lookup opens the full order.
/// It holds only the order id: it shows nothing without a staff login.
String orderQrPayload(String orderId) =>
    'pezvo:v1:order:${orderId.replaceAll('-', '').toLowerCase()}';

/// A crisp, square QR code (black on white, with the quiet zone scanners need).
class OrderQr extends StatelessWidget {
  const OrderQr({super.key, required this.orderId, this.size = 200});
  final String orderId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final image = QrImage(
      QrCode.fromData(
        data: orderQrPayload(orderId),
        errorCorrectLevel: QrErrorCorrectLevel.M,
      ),
    );
    return Semantics(
      label: 'Order QR code',
      image: true,
      child: Container(
        width: size,
        height: size,
        color: Colors.white,
        padding: EdgeInsets.all(size * .06),
        child: CustomPaint(painter: _QrPainter(image)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final cell = size.width / n;
    final paint = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (image.isDark(r, c)) {
          // Slight overlap so no hairline gaps appear between modules.
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + .5, cell + .5),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}

/// Large QR in a bottom sheet, with the order number under it.
Future<void> showOrderQrSheet(
  BuildContext context, {
  required String orderId,
  required String orderNumber,
  String hint =
      'Show this to the rider or at the shop. One scan opens your order.',
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder:
        (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OrderQr(orderId: orderId, size: 240),
                const SizedBox(height: 12),
                SelectableText(
                  orderNumber,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .5,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
  );
}

/// Small "QR" chip; opens [showOrderQrSheet].
class OrderQrButton extends StatelessWidget {
  const OrderQrButton({
    super.key,
    required this.orderId,
    required this.orderNumber,
    this.onDark = false,
    this.hint,
  });
  final String orderId;
  final String orderNumber;
  final bool onDark;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final fg = onDark ? Colors.white : Colors.black87;
    return Semantics(
      button: true,
      label: 'Show order QR code',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap:
            () =>
                hint == null
                    ? showOrderQrSheet(
                      context,
                      orderId: orderId,
                      orderNumber: orderNumber,
                    )
                    : showOrderQrSheet(
                      context,
                      orderId: orderId,
                      orderNumber: orderNumber,
                      hint: hint!,
                    ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: fg.withValues(alpha: .45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.qr_code_2_rounded, size: 18, color: fg),
              const SizedBox(width: 4),
              Text(
                'QR',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
