import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/collect_payment_sheet.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/rider_map.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';
import 'package:pezvo_operations/features/rider/domain/rider_job_tags.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/next_step_widgets.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/handover_check_screen.dart';

class DeliveryScreen extends ConsumerStatefulWidget {
  final String assignmentId;

  const DeliveryScreen({super.key, required this.assignmentId});

  @override
  ConsumerState<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends ConsumerState<DeliveryScreen> {
  bool _isMarkingArrived = false;

  Future<void> _confirmDelivery() async {
    setState(() => _isMarkingArrived = true);
    final repo = ref.read(riderRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.markArrived(widget.assignmentId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isMarkingArrived = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Failed: $e'), backgroundColor: AppColors.red),
      );
      return;
    }

    // Tagged order with the handover check on: scan the garments at the
    // door first (optional or required, by setting).
    final handover = await handoverCheckNeeded(ref, widget.assignmentId);
    if (!mounted) return;
    if (handover != null) {
      final go = await openHandoverCheck(
        context,
        widget.assignmentId,
        initial: handover,
      );
      if (!mounted) return;
      if (!go) {
        setState(() => _isMarkingArrived = false);
        return;
      }
    }

    await context.push('/rider/delivery/${widget.assignmentId}/otp');
    if (mounted) setState(() => _isMarkingArrived = false);
  }

  @override
  Widget build(BuildContext context) {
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
          'Delivery',
          style: TextStyle(
            color: Color(0xFF16363C),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: jobAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (err, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: AppColors.red, size: 48),
              const SizedBox(height: 12),
              Text(
                'Failed to load job',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () =>
                    ref.invalidate(jobDetailProvider(widget.assignmentId)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
        data: (job) => _buildContent(job),
      ),
    );
  }

  Widget _buildContent(AssignmentModel job) {
    final notes = OrderNotes.parse(job.order?.specialInstructions);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ★ PREMIUM / EXPRESS banner with the delivery handling cue.
          CareKindBanner(
            kind: job.order?.careKind ?? CareKind.regular,
            cueFor: CareCueFor.riderDelivery,
            premiumCount: job.order?.premiumCount ?? 0,
            totalCount: job.order?.totalCount ?? 0,
            margin: const EdgeInsets.only(bottom: 16),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: RiderStepProgress(step: riderNextStep(job)),
          ),
          const SizedBox(height: 16),
          _buildMapPlaceholder(job),
          const SizedBox(height: 16),
          _buildCustomerCard(job),
          if (job.order?.isGoldenHour == true) ...[
            const SizedBox(height: 12),
            GoldenHourBadge(coins: job.order!.goldenHourCoins),
          ],
          if (notes.hasSending) ...[
            const SizedBox(height: 16),
            SendingServicesCard(services: notes.sending),
          ],
          const SizedBox(height: 16),
          _buildOrderSummaryCard(job),
          if ((job.order?.totalAmount ?? 0) > 0 ||
              (job.order?.walletDiscount ?? 0) > 0) ...[
            const SizedBox(height: 16),
            _buildPaymentCard(job),
          ],
          if (notes.hasNote) ...[
            const SizedBox(height: 16),
            _buildSpecialInstructions(notes.note!),
          ],
          if (job.order?.hasShoeItems == true &&
              (job.order?.shoeItems.isNotEmpty ?? false)) ...[
            const SizedBox(height: 16),
            _buildShoeItemsCard(job.order!.shoeItems),
          ],
          const SizedBox(height: 24),
          _buildArrivedButton(job),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildMapPlaceholder(AssignmentModel job) {
    final hasCoords = job.address?.hasValidCoordinates ?? false;
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Stack(
        children: [
          if (hasCoords)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: buildRiderMap(
                  job.address!.latitude!, job.address!.longitude!),
            )
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.location_on,
                      color: AppColors.green, size: 40),
                  const SizedBox(height: 8),
                  Text(
                    job.address?.fullAddress ?? 'Location',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          Positioned(
            bottom: 12,
            right: 12,
            child: ElevatedButton.icon(
              onPressed: () {
                final address = job.address;
                final Uri uri;
                if (address != null && address.hasValidCoordinates) {
                  uri = Uri.parse(
                    'https://www.google.com/maps/dir/?api=1&destination=${address.latitude},${address.longitude}',
                  );
                } else {
                  final query = Uri.encodeComponent(
                      address?.fullAddress ?? 'Delivery location');
                  uri = Uri.parse(
                      'https://www.google.com/maps/search/?api=1&query=$query');
                }
                launchUrl(uri, mode: LaunchMode.externalApplication);
              },
              icon: const Icon(Icons.navigation, size: 16),
              label: const Text('Navigate'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(AssignmentModel job) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Customer',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.green.withOpacity(0.15),
                child: const Icon(
                  Icons.person,
                  color: AppColors.green,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.customer?.name ?? 'Customer',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      job.customer?.maskedPhone ?? '',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.location_on_outlined,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (job.address?.label != null)
                        Text(
                          job.address!.label!,
                          style: const TextStyle(
                            color: AppColors.green,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      Text(
                        job.address?.fullAddress ?? 'No address',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    // Dial the REAL phone; the masked number is display-only.
                    final phone = job.customer?.phone;
                    if (phone != null && phone.isNotEmpty) {
                      launchUrl(Uri.parse('tel:$phone'));
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'No phone number on file for this customer. Use the in-app codes at the door.'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.phone, size: 18),
                  label: const Text('Call'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.green,
                    side: const BorderSide(color: AppColors.green),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    final address = job.address;
                    final Uri uri;
                    if (address != null && address.hasValidCoordinates) {
                      uri = Uri.parse(
                        'https://www.google.com/maps/dir/?api=1&destination=${address.latitude},${address.longitude}',
                      );
                    } else {
                      final query = Uri.encodeComponent(
                          address?.fullAddress ?? 'Delivery location');
                      uri = Uri.parse(
                          'https://www.google.com/maps/search/?api=1&query=$query');
                    }
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  icon: const Icon(Icons.navigation, size: 18),
                  label: const Text('Navigate'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOrderSummaryCard(AssignmentModel job) {
    final order = job.order;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Delivery Items',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                '#${order?.orderNumber ?? ''}',
                style: const TextStyle(
                  color: AppColors.green,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (order?.deliverySlot != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.event_rounded,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    deliverSlotLine(order!.deliverySlot!, DateTime.now()),
                    key: const ValueKey('rider-deliver-slot'),
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          if (order?.serviceSummary != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                order!.serviceSummary!,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.green.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Garment Count',
                  style: TextStyle(
                    color: AppColors.green,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${order?.garmentCount ?? 0}',
                  style: const TextStyle(
                    color: AppColors.green,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentCard(AssignmentModel job) {
    final order = job.order!;
    // totalAmount already excludes the wallet; nothing to collect when the
    // wallet covered the whole bill.
    final nothingDue = order.totalAmount <= 0;
    final paid = !order.isUnpaid || nothingDue;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                paid
                    ? Icons.check_circle_rounded
                    : Icons.account_balance_wallet_outlined,
                color: paid ? AppColors.green : AppColors.primary,
                size: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nothingDue
                          ? 'Paid from Pezvo Wallet'
                          : (paid ? 'Payment received' : 'Payment due'),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nothingDue
                          ? 'Nothing to collect'
                          : paid
                          ? '₹${order.totalAmount.toStringAsFixed(0)} · ${order.paymentMethod ?? ''}'
                          : '₹${order.totalAmount.toStringAsFixed(0)} to collect',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (order.walletDiscount > 0) ...[
            const SizedBox(height: 10),
            WalletPaidRow(amount: order.walletDiscount),
          ],
          if (!paid) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () =>
                    showCollectPaymentSheet(context, ref, assignment: job),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  'Collect ₹${order.totalAmount.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSpecialInstructions(String instructions) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.amber.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber.withOpacity(0.3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.amber, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Special Instructions',
                  style: TextStyle(
                    color: AppColors.amber,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  instructions,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShoeItemsCard(List<ShoeItemModel> shoeItems) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.amber.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber.withOpacity(0.3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cleaning_services_outlined,
                color: AppColors.amber,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                'Shoe Items',
                style: TextStyle(
                  color: AppColors.amber,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.amber.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${shoeItems.length} ${shoeItems.length == 1 ? 'pair' : 'pairs'}',
                  style: const TextStyle(
                    color: AppColors.amber,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...shoeItems.map(
            (shoe) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shoe.shoeType ?? 'Shoe',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${shoe.treatmentType ?? ''} \u2022 ${shoe.pairCount} pair(s)',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  if (shoe.bagLabel != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        shoe.bagLabel!,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArrivedButton(AssignmentModel job) {
    final order = job.order;
    // Cash/UPI-on-delivery orders must be collected before confirm-delivery
    // (backend rejects otherwise). Online-paid orders arrive Captured and
    // go straight to the OTP step.
    final paymentDue = order != null && order.totalAmount > 0 && order.isUnpaid;
    if (paymentDue) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: () =>
                  showCollectPaymentSheet(context, ref, assignment: job),
              icon: const Icon(Icons.payments_outlined, size: 22),
              label: Text(
                'Collect ₹${order.totalAmount.toStringAsFixed(0)} Payment',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600),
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
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.lock_outline, size: 20),
              label: const Text(
                "I'm at the door · Get OTP",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                disabledBackgroundColor:
                    AppColors.green.withValues(alpha: 0.35),
                disabledForegroundColor: Colors.white70,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Collect the payment first. Then you can enter the customer\'s delivery code.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isMarkingArrived ? null : _confirmDelivery,
        icon: _isMarkingArrived
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.local_shipping, size: 22),
        label: Text(
          _isMarkingArrived ? 'Please wait…' : "I'm at the door · Get OTP",
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.green,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.green.withOpacity(0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}
