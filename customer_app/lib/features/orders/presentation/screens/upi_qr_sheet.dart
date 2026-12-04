import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';

/// Builds the standard UPI deep link any UPI app (GPay/PhonePe/Paytm/BHIM)
/// can open or that renders as a scannable QR.
String buildUpiUri({
  required String vpa,
  required String payeeName,
  required double amount,
  required String note,
}) {
  final params = <String, String>{
    'pa': vpa,
    'pn': payeeName,
    'am': amount.toStringAsFixed(2),
    'cu': 'INR',
    'tn': note,
  };
  final query = params.entries
      .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
      .join('&');
  return 'upi://pay?$query';
}

/// Shows a bottom sheet with a UPI QR for [amount]. The customer scans it
/// with any UPI app, or taps "Open UPI app" on the same device. The merchant
/// [vpa] and [payeeName] come from the admin-configured app config.
Future<void> showUpiQrSheet(
  BuildContext context, {
  required String vpa,
  required String payeeName,
  required double amount,
  required String orderNumber,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder:
        (_) => _UpiQrSheet(
          vpa: vpa,
          payeeName: payeeName,
          amount: amount,
          orderNumber: orderNumber,
        ),
  );
}

class _UpiQrSheet extends StatelessWidget {
  final String vpa;
  final String payeeName;
  final double amount;
  final String orderNumber;

  const _UpiQrSheet({
    required this.vpa,
    required this.payeeName,
    required this.amount,
    required this.orderNumber,
  });

  @override
  Widget build(BuildContext context) {
    final note = 'Pezvo $orderNumber';
    final uri = buildUpiUri(
      vpa: vpa,
      payeeName: payeeName,
      amount: amount,
      note: note,
    );

    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text('Scan to Pay', style: AppTextStyles.heading3),
              const SizedBox(height: 4),
              Text(
                'Order $orderNumber',
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),

              // QR — white container so it stays scannable in dark mode.
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: context.colors.border, width: 0.5),
                ),
                child: Image.network(
                  'https://api.qrserver.com/v1/create-qr-code/?size=440x440&qzone=1&data=${Uri.encodeComponent(uri)}',
                  width: 220,
                  height: 220,
                  fit: BoxFit.contain,
                  loadingBuilder:
                      (c, child, progress) =>
                          progress == null
                              ? child
                              : const SizedBox(
                                width: 220,
                                height: 220,
                                child: Center(child: AppLoader()),
                              ),
                  errorBuilder:
                      (c, e, s) => const SizedBox(
                        width: 220,
                        height: 220,
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Couldn\'t load QR. Use the UPI ID below to pay.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),
                ),
              ),
              const SizedBox(height: 16),

              Text(
                '₹${amount.toStringAsFixed(0)}',
                style: AppTextStyles.heading2.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'to $payeeName · $vpa',
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),

              Row(
                children: [
                  Expanded(
                    child: PezvoButton(
                      label: 'Copy UPI ID',
                      type: PezvoButtonType.outline,
                      icon: Icons.copy_rounded,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: vpa));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('UPI ID copied'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PezvoButton(
                      label: 'Open UPI app',
                      icon: Icons.account_balance_wallet_rounded,
                      onPressed: () async {
                        final upiUri = Uri.parse(uri);
                        final messenger = ScaffoldMessenger.of(context);
                        if (await canLaunchUrl(upiUri)) {
                          await launchUrl(
                            upiUri,
                            mode: LaunchMode.externalApplication,
                          );
                        } else {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('No UPI app found on device'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'After paying, your payment is confirmed by the rider.',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(
                  color: context.colors.textHint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
