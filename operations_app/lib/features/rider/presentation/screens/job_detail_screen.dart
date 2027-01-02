import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/widgets/order_qr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/collect_payment_sheet.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/rider_map.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/next_step_widgets.dart';

class JobDetailScreen extends ConsumerStatefulWidget {
  final String assignmentId;

  const JobDetailScreen({super.key, required this.assignmentId});

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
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
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                jobAsync.asData?.value.order?.orderNumber != null
                    ? '#${jobAsync.asData!.value.order!.orderNumber}'
                    : 'Pickup Job',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Color(0xFF16363C), fontWeight: FontWeight.bold),
              ),
            ),
            if (jobAsync.asData?.value.order?.careLevelCode != null) ...[
              const SizedBox(width: 8),
              CareLevelTag(
                code: jobAsync.asData!.value.order!.careLevelCode,
                large: true,
              ),
            ],
          ],
        ),
        centerTitle: true,
        actions: [
          // Order QR: scan it (camera or gun) to open this order in Lookup.
          if (jobAsync.asData?.value.order != null)
            IconButton(
              tooltip: 'Order QR code',
              icon: const Icon(Icons.qr_code_2_rounded),
              onPressed: () => showOrderQrSheet(
                context,
                orderId: (jobAsync.asData?.value.order)!.id,
                orderNumber: (jobAsync.asData?.value.order)!.orderNumber,
              ),
            ),
          IconButton(
            icon: const Icon(Icons.phone_outlined, color: Color(0xFF0E7C8A)),
            onPressed: () {
              // Dial the REAL phone; the masked number is display-only.
              final phone = jobAsync.asData?.value.customer?.phone;
              if (phone != null && phone.isNotEmpty) {
                launchUrl(Uri.parse('tel:$phone'));
              } else {
                // Email-signup / deleted-account customers have no phone on file.
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'No phone number on file for this customer. Use the in-app codes at the door.'),
                  ),
                );
              }
            },
          ),
        ],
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
              Text('Failed to load job',
                  style: TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => ref.invalidate(
                    jobDetailProvider(widget.assignmentId)),
                style:
                    ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                child:
                    const Text('Retry', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
        data: (job) => _buildContent(job),
      ),
      // The one next action stays pinned at the bottom — no scrolling to find it.
      bottomNavigationBar: jobAsync.maybeWhen(
        data: (job) {
          final next = riderNextStep(job);
          if (!next.hasAction) return null;
          return SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: RiderNextStepButton(step: next),
            ),
          );
        },
        orElse: () => null,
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
          // TEST chip, "Alarm off · by X · reason", and "Stop alarm for this
          // order" (only with the alarms.stop_order permission).
          if (job.order != null) ...[
            OrderAlarmTagsRow(tags: job.order!.alarm),
            StopOrderAlarmButton(
              orderId: job.order!.id,
              orderNumber: job.order!.orderNumber,
              current: job.order!.alarm,
              onChanged: (_) => ref.invalidate(jobDetailProvider(widget.assignmentId)),
            ),
            const SizedBox(height: 8),
          ],
          // ★ PREMIUM / EXPRESS banner with the pickup handling cue.
          CareKindBanner(
            kind: job.order?.careKind ?? CareKind.regular,
            cueFor: CareCueFor.riderPickup,
            premiumCount: job.order?.premiumCount ?? 0,
            totalCount: job.order?.totalCount ?? 0,
            margin: const EdgeInsets.only(bottom: 16),
          ),
          _buildProgressCard(job),
          const SizedBox(height: 16),
          _buildMapPlaceholder(job),
          const SizedBox(height: 16),
          _buildScheduleCard(job),
          if (job.order?.isGoldenHour == true) ...[
            const SizedBox(height: 12),
            GoldenHourBadge(coins: job.order!.goldenHourCoins),
          ],
          const SizedBox(height: 16),
          _buildCustomerCard(job),
          if (notes.hasSending) ...[
            const SizedBox(height: 16),
            SendingServicesCard(services: notes.sending),
          ],
          const SizedBox(height: 16),
          _buildOrderItemsCard(job),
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
        ],
      ),
    );
  }

  Widget _buildProgressCard(AssignmentModel job) {
    final next = riderNextStep(job);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RiderStepProgress(step: next),
          if (next.isDone) ...[
            const SizedBox(height: 8),
            Text(
              'The bag is with the shop. Nothing more to do on this job.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ],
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
                      color: AppColors.primary, size: 40),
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
            child: IntrinsicWidth(
              child: ElevatedButton.icon(
                onPressed: () {
                  final address = job.address;
                  final Uri uri;
                  if (address != null && address.hasValidCoordinates) {
                    uri = Uri.parse(
                        'https://www.google.com/maps/dir/?api=1&destination=${address.latitude},${address.longitude}');
                  } else {
                    final query = Uri.encodeComponent(
                        address?.fullAddress ?? 'Pickup location');
                    uri = Uri.parse(
                        'https://www.google.com/maps/search/?api=1&query=$query');
                  }
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.navigation, size: 16),
                label: const Text('Navigate'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(AssignmentModel job) {
    final name = job.customer?.name ?? 'Customer';
    final initials = name.isNotEmpty
        ? name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w.isNotEmpty ? w[0].toUpperCase() : '')
            .join()
        : '?';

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
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      job.customer?.maskedPhone ?? '',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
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
                icon: const Icon(Icons.phone, color: AppColors.green),
                tooltip: 'Call',
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (job.address?.label != null && job.address!.label!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                job.address!.label!,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Text(
            job.address?.fullAddress ?? 'No address',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderItemsCard(AssignmentModel job) {
    final order = job.order;
    final garmentCount = order?.garmentCount ?? 0;
    final service = order?.serviceSummary;
    final subtitle = service != null && service.isNotEmpty
        ? '$garmentCount garments · $service'
        : '$garmentCount garments';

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
            'Order summary',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (order?.careLevelCode != null) ...[
                CareLevelTag(code: order!.careLevelCode),
                if ((order.careLevelName ?? '').isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      order.careLevelName!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ] else if (order?.isExpressDelivery == true)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(Icons.bolt, size: 13, color: AppColors.amber),
                      SizedBox(width: 4),
                      Text(
                        'Express',
                        style: TextStyle(
                          color: AppColors.amber,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              Text(
                '#${order?.orderNumber ?? ''}',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
                          ? 'Paid with Pezvo Cash'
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

  /// When the customer booked the pickup — the date + slot they chose (e.g.
  /// "13 Aug, 14:00–16:00"), or an ASAP badge for urgent orders that have no
  /// slot. Shown up top so the rider knows exactly when to collect.
  Widget _buildScheduleCard(AssignmentModel job) {
    // Delivery jobs show the delivery time the customer agreed to.
    final deliverySlot = job.type.toLowerCase() == 'delivery'
        ? job.order?.deliverySlot
        : null;
    final slot = deliverySlot != null
        ? deliverySlot.fullLabel(DateTime.now())
        : (job.order?.pickupSlotDisplay ?? '');
    final isUrgent = deliverySlot == null && (job.order?.isUrgent ?? false);
    final hasSlot = slot.isNotEmpty;
    final value = hasSlot
        ? slot
        : (isUrgent ? 'ASAP — urgent pickup' : 'No slot scheduled');
    final accent = (isUrgent && !hasSlot) ? AppColors.red : AppColors.primary;
    return Container(
      decoration: BoxDecoration(
        color: accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(0.3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(isUrgent ? Icons.bolt_rounded : Icons.event_rounded,
              color: accent, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  deliverySlot != null ? 'Delivery time' : 'Scheduled pickup',
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (isUrgent && hasSlot)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.red.withOpacity(0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'URGENT',
                style: TextStyle(
                  color: AppColors.red,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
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
                  'Customer note',
                  style: TextStyle(
                    color: AppColors.amber,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  instructions,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                  ),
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
              const Icon(Icons.cleaning_services_outlined,
                  color: AppColors.amber, size: 20),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
          ...shoeItems.map((shoe) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          shoe.shoeType ?? 'Shoe',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '\u20b9${shoe.subtotal.toStringAsFixed(0)}',
                          style: const TextStyle(
                            color: AppColors.green,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${shoe.treatmentType ?? ''} \u2022 ${shoe.pairCount} pair(s)',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    if (shoe.bagLabel != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Bag: ${shoe.bagLabel}',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (shoe.specialInstructions != null &&
                        shoe.specialInstructions!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        shoe.specialInstructions!,
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              )),
        ],
      ),
    );
  }
}
