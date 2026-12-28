import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/handover_check_screen.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/collect_payment_sheet.dart';

class DeliveryOtpScreen extends ConsumerStatefulWidget {
  final String assignmentId;

  const DeliveryOtpScreen({super.key, required this.assignmentId});

  @override
  ConsumerState<DeliveryOtpScreen> createState() => _DeliveryOtpScreenState();
}

class _DeliveryOtpScreenState extends ConsumerState<DeliveryOtpScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _isSubmitting = false;
  String? _errorMessage;
  bool _isComplete = false;
  late AnimationController _shakeController;

  // "Send code again" — re-pushes the customer the open-the-app reminder.
  bool _reminding = false;
  int _reminderWait = 0; // seconds until the next reminder is allowed
  Timer? _reminderTimer;

  static const int _otpLength = 4;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _focusNode.addListener(() => setState(() {}));
    Future.microtask(() => _focusNode.requestFocus());
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  /// Pulls the ApiResponse `message` out of a [DioException], if any.
  String? _apiMessage(DioException e) {
    final data = e.response?.data;
    if (data is Map<String, dynamic> && data['message'] is String) {
      return data['message'] as String;
    }
    return null;
  }

  Future<void> _submitOtp() async {
    final otp = _controller.text;
    if (otp.length != _otpLength) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(riderRepositoryProvider).confirmDelivery(
            assignmentId: widget.assignmentId,
            otp: otp,
          );
      if (mounted) {
        setState(() => _isComplete = true);
      }
    } on DioException catch (e) {
      // Backend rejects confirm-delivery with 400 "Payment not collected..."
      // when the order isn't Captured yet (race/edge past the UI gate).
      // Surface the backend message verbatim and open the collect sheet.
      final message = _apiMessage(e);
      if (e.response?.statusCode == 400 &&
          message != null &&
          message.toLowerCase().contains('payment not collected')) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        _controller.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: AppColors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        final job =
            ref.read(jobDetailProvider(widget.assignmentId)).valueOrNull;
        ref.invalidate(jobDetailProvider(widget.assignmentId));
        if (job != null) {
          await showCollectPaymentSheet(context, ref, assignment: job);
        }
        return;
      }
      // Handover check is required and not every tag was scanned: send the
      // rider to scan them, then they enter the code again.
      if (isHandoverRefusal(message)) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        _controller.clear();
        final done = await openHandoverCheck(context, widget.assignmentId);
        if (!mounted) return;
        setState(() => _errorMessage = done
            ? null
            : 'Scan every garment tag before entering the code.');
        if (done) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('All handed over. Enter the delivery code again.'),
              backgroundColor: AppColors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        _focusNode.requestFocus();
        return;
      }
      // Any other backend rejection (wrong OTP, order in a bad state, etc.):
      // surface the backend message so the rider sees why, and — crucially —
      // never flip to the "Delivery Complete!" success view.
      _handleOtpFailure(message);
    } catch (e) {
      _handleOtpFailure(null);
    }
  }

  void _startReminderCooldown(int seconds) {
    _reminderTimer?.cancel();
    setState(() => _reminderWait = seconds);
    _reminderTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _reminderWait = _reminderWait - 1);
      if (_reminderWait <= 0) t.cancel();
    });
  }

  Future<void> _sendReminder() async {
    if (_reminding || _reminderWait > 0) return;
    setState(() => _reminding = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(riderRepositoryProvider)
          .remindDeliveryCode(widget.assignmentId);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
              'Sent. Ask the customer to open the Pezvo app and read the 4-digit code.'),
          backgroundColor: AppColors.green,
        ),
      );
      _startReminderCooldown(30);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(apiErrorMessage(e,
              fallback: 'Could not send the reminder. Try calling the customer.')),
          backgroundColor: AppColors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _reminding = false);
    }
  }

  Future<void> _callCustomer() async {
    final phone =
        ref.read(jobDetailProvider(widget.assignmentId)).valueOrNull?.customer?.phone;
    if (phone == null || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No phone number on file for this customer. Send the code reminder instead.'),
        ),
      );
      return;
    }
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    try {
      await launchUrl(uri);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start the call. Dial $phone yourself.')),
      );
    }
  }

  /// Help when the customer can't find their code: re-send the reminder push
  /// or call them. Both buttons are 48px tall.
  Widget _buildCodeHelp() {
    final waitLabel = _reminderWait > 0 ? 'Send again in ${_reminderWait}s' : 'Send code again';
    return Column(
      children: [
        Text(
          "Customer can't find the code?",
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed:
                      (_reminding || _reminderWait > 0) ? null : _sendReminder,
                  icon: _reminding
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.notifications_active_outlined, size: 20),
                  label: FittedBox(child: Text(waitLabel)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _callCustomer,
                  icon: const Icon(Icons.call_outlined, size: 20),
                  label: const FittedBox(child: Text('Call customer')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.green,
                    side: const BorderSide(color: AppColors.green),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'The code is in the Pezvo app, on this order. Sending again does not change it.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
      ],
    );
  }

  void _handleOtpFailure([String? message]) {
    if (!mounted) return;
    setState(() {
      // A 4-digit OTP mismatch reads best as "Incorrect OTP"; other failures
      // show the backend's verbatim message.
      _errorMessage = (message == null ||
              message.toLowerCase().contains('invalid delivery otp'))
          ? 'Wrong code. Ask the customer to check the code in their Pezvo app and try again.'
          : message;
      _isSubmitting = false;
    });
    _shakeController.forward(from: 0);
    _controller.clear();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    if (_isComplete) {
      return _buildDeliveryCompleteView();
    }

    final jobAsync = ref.watch(jobDetailProvider(widget.assignmentId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF50686C)),
          onPressed: () => context.popOrGo('/rider/dashboard'),
        ),
        title: const Text(
          'Customer OTP',
          style: TextStyle(color: Color(0xFF16363C), fontWeight: FontWeight.bold),
        ),
      ),
      body: jobAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.green),
        ),
        // Fail open on a fetch error: the backend enforces payment-first on
        // confirm-delivery anyway, and _submitOtp handles that rejection.
        error: (_, __) => _buildOtpBody(),
        data: (job) {
          final order = job.order;
          // Cash/UPI-on-delivery orders must be collected before the OTP
          // step. Online-paid orders arrive already Captured and skip this.
          final paymentDue =
              order != null && order.totalAmount > 0 && order.isUnpaid;
          return paymentDue ? _buildCollectPaymentBody(job) : _buildOtpBody();
        },
      ),
    );
  }

  /// Shown while the order is still unpaid: a prominent collect-payment step
  /// replaces the OTP input until paymentStatus flips to Captured.
  Widget _buildCollectPaymentBody(AssignmentModel job) {
    // totalAmount already excludes any wallet money paid.
    final amount = job.order?.totalAmount ?? 0;
    final walletPaid = job.order?.walletDiscount ?? 0;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Spacer(flex: 1),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border:
                  Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: AppColors.primary,
                  size: 36,
                ),
                const SizedBox(height: 12),
                Text(
                  'Collect payment first',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Collect ₹${amount.toStringAsFixed(0)} from the customer '
                  'before completing this delivery.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                if (walletPaid > 0) ...[
                  const SizedBox(height: 10),
                  WalletPaidRow(amount: walletPaid),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton.icon(
              onPressed: () =>
                  showCollectPaymentSheet(context, ref, assignment: job),
              icon: const Icon(Icons.payments_outlined, size: 22),
              label: Text(
                'Collect ₹${amount.toStringAsFixed(0)} Payment',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline,
                  color: AppColors.textSecondary, size: 16),
              const SizedBox(width: 6),
              Text(
                'OTP entry unlocks once payment is recorded',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const Spacer(flex: 2),
        ],
      ),
    );
  }

  Widget _buildOtpBody() {
    // Scrollable so the help buttons never overflow when the keyboard is up.
    return SingleChildScrollView(child: _buildOtpColumn());
  }

  Widget _buildOtpColumn() {
    return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const SizedBox(height: 16),
            _buildInstructionCard(),
            const SizedBox(height: 40),
            AnimatedBuilder(
              animation: _shakeController,
              builder: (context, child) {
                final dx = _shakeController.value *
                    10 *
                    ((_shakeController.value * 8).round().isEven ? 1 : -1);
                return Transform.translate(
                  offset: Offset(dx, 0),
                  child: child,
                );
              },
              child: _buildOtpInput(),
            ),
            const SizedBox(height: 20),
            if (_errorMessage != null)
              Text(
                _errorMessage!,
                style: const TextStyle(
                  color: AppColors.red,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            if (_isSubmitting) ...[
              const SizedBox(height: 20),
              const CircularProgressIndicator(color: AppColors.green),
              const SizedBox(height: 12),
              Text(
                'Checking the code…',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                ),
              ),
            ],
            const SizedBox(height: 36),
            _buildCodeHelp(),
            const SizedBox(height: 24),
          ],
        ));
  }

  Widget _buildInstructionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.green.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.green.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock_outline, color: AppColors.green, size: 36),
          const SizedBox(height: 12),
          Text(
            'Ask customer to show OTP\nfrom their Pezvo app',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Enter the 4-digit code shown on their screen',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpInput() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusNode.requestFocus(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_otpLength, (index) {
              final text = _controller.text;
              final hasDigit = index < text.length;
              final isCurrent =
                  _focusNode.hasFocus && index == text.length;
              return Container(
                width: 60,
                height: 68,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _errorMessage != null
                        ? AppColors.red.withOpacity(0.5)
                        : isCurrent
                            ? AppColors.green
                            : AppColors.border,
                    width: isCurrent ? 2 : 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  hasDigit ? text[index] : '',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              );
            }),
          ),
          SizedBox(
            width: (60 + 16) * _otpLength.toDouble(),
            height: 68,
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              maxLength: _otpLength,
              showCursor: false,
              enableInteractiveSelection: false,
              style: const TextStyle(
                color: Colors.transparent,
                fontSize: 1,
                height: 0,
              ),
              decoration: const InputDecoration(
                counterText: '',
                filled: false,
                fillColor: Colors.transparent,
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (value) {
                setState(() => _errorMessage = null);
                if (value.length == _otpLength) {
                  _submitOtp();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryCompleteView() {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: AppColors.green.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle,
                  color: AppColors.green,
                  size: 72,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Delivery Complete!',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The order has been delivered successfully.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 32),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.amber.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.monetization_on,
                              color: AppColors.amber, size: 28),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Delivery complete!',
                                style: TextStyle(
                                  color: AppColors.amber,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Delivery earnings will be credited',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 3),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: () => context.go(
                    ref.read(authProvider).isOperator
                        ? '/operator/dashboard'
                        : '/rider/dashboard',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Back to Dashboard',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
