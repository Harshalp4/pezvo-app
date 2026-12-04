import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';

/// Merchant UPI config (vpa + payee name), fetched once from /api/config.
/// Returns empty strings when not configured by the admin.
final upiConfigProvider = FutureProvider<({String vpa, String payeeName})>(
  (ref) async {
    final repo = ref.watch(riderRepositoryProvider);
    try {
      final cfg = await repo.getConfig();
      return (
        vpa: cfg['upi_vpa'] ?? '',
        payeeName: (cfg['upi_payee_name'] ?? '').isNotEmpty
            ? cfg['upi_payee_name']!
            : 'Pezvo',
      );
    } catch (_) {
      return (vpa: '', payeeName: 'Pezvo');
    }
  },
);

String _buildUpiUri({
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

/// Opens the collect-payment flow for [assignment]. Lets the rider record a
/// Cash or UPI payment (showing a scannable QR for UPI). On success the job
/// detail is refreshed so the "Payment received" state reflects immediately.
Future<void> showCollectPaymentSheet(
  BuildContext context,
  WidgetRef ref, {
  required AssignmentModel assignment,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CollectPaymentSheet(assignment: assignment),
  );
}

class _CollectPaymentSheet extends ConsumerStatefulWidget {
  final AssignmentModel assignment;
  const _CollectPaymentSheet({required this.assignment});

  @override
  ConsumerState<_CollectPaymentSheet> createState() =>
      _CollectPaymentSheetState();
}

class _CollectPaymentSheetState extends ConsumerState<_CollectPaymentSheet> {
  bool _showUpiQr = false;
  bool _submitting = false;

  // totalAmount already excludes any wallet money, so it is exactly what the
  // rider collects.
  double get _amount => widget.assignment.order?.totalAmount ?? 0;
  double get _walletPaid => widget.assignment.order?.walletDiscount ?? 0;
  String get _orderNumber => widget.assignment.order?.orderNumber ?? '';

  Future<void> _collect(String method) async {
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(riderRepositoryProvider).collectPayment(
            assignmentId: widget.assignment.id,
            method: method,
          );
      ref.invalidate(jobDetailProvider(widget.assignment.id));
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(method == 'Cash'
              ? 'Cash payment recorded.'
              : 'UPI payment recorded.'),
          backgroundColor: AppColors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger.showSnackBar(
        SnackBar(
          content:
              Text(apiErrorMessage(e, fallback: 'Could not record payment')),
          backgroundColor: AppColors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final upiAsync = ref.watch(upiConfigProvider);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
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
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _showUpiQr ? 'UPI Payment' : 'Collect Payment',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Order #$_orderNumber',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                '₹${_amount.toStringAsFixed(0)}',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_walletPaid > 0) ...[
                const SizedBox(height: 8),
                WalletPaidRow(amount: _walletPaid),
              ],
              const SizedBox(height: 20),

              if (!_showUpiQr) ...[
                Row(
                  children: [
                    Expanded(
                      child: _MethodButton(
                        icon: Icons.payments_outlined,
                        label: 'Cash',
                        onTap: _submitting ? null : () => _collect('Cash'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MethodButton(
                        icon: Icons.qr_code_2_rounded,
                        label: 'UPI',
                        onTap: _submitting
                            ? null
                            : () => setState(() => _showUpiQr = true),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                upiAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                  error: (_, __) => _noQrConfigured(),
                  data: (cfg) {
                    if (cfg.vpa.trim().isEmpty) return _noQrConfigured();
                    final uri = _buildUpiUri(
                      vpa: cfg.vpa,
                      payeeName: cfg.payeeName,
                      amount: _amount,
                      note: 'Pezvo $_orderNumber',
                    );
                    return Column(
                      children: [
                        Text(
                          'Ask the customer to scan and pay',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Image.network(
                            'https://api.qrserver.com/v1/create-qr-code/?size=400x400&qzone=1&data=${Uri.encodeComponent(uri)}',
                            width: 200,
                            height: 200,
                            fit: BoxFit.contain,
                            loadingBuilder: (c, child, progress) =>
                                progress == null
                                    ? child
                                    : const SizedBox(
                                        width: 200,
                                        height: 200,
                                        child: Center(
                                            child:
                                                CircularProgressIndicator()),
                                      ),
                            errorBuilder: (c, e, s) => const SizedBox(
                              width: 200,
                              height: 200,
                              child: Center(
                                child: Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'Couldn\'t load QR. Share the UPI ID below.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${cfg.payeeName} · ${cfg.vpa}',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : () => _collect('Upi'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      _submitting ? 'Saving…' : 'Mark UPI payment received',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed:
                      _submitting ? null : () => setState(() => _showUpiQr = false),
                  child: Text('Back',
                      style: TextStyle(color: AppColors.textSecondary)),
                ),
                Text(
                  'Confirm the money landed in your UPI app before marking received.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _noQrConfigured() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        'No UPI ID configured yet. Ask admin to set it in Settings, or record the payment manually below.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
      ),
    );
  }
}

class _MethodButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _MethodButton({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.primary.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.primary, size: 30),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
