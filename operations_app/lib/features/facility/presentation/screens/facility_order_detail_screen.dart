import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/widgets/order_qr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_entry_card.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_issues_card.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/facility/presentation/widgets/delivery_time_sheet.dart';

class FacilityOrderDetailScreen extends ConsumerWidget {
  final String orderId;

  const FacilityOrderDetailScreen({super.key, required this.orderId});

  Color _statusColor(String status) {
    switch (status) {
      case 'AtFacility':
        return AppColors.primary;
      case 'Washing':
        return const Color(0xFF29B6C4);
      case 'Ironing':
        return AppColors.amber;
      case 'Ready':
        return AppColors.green;
      case 'PickedUp':
        return AppColors.purple;
      default:
        return AppColors.textSecondary;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'AtFacility':
        return 'At Facility';
      case 'Washing':
        return 'Washing';
      case 'Ironing':
        return 'Ironing';
      case 'Ready':
      case 'ReadyForDelivery':
        return 'Ready';
      case 'PickedUp':
        return 'Picked Up';
      case 'InProcess':
        return 'In Process';
      default:
        return status;
    }
  }

  String? _nextStatus(String status) {
    switch (status) {
      // See status_update_screen — handle bare PickedUp/InProcess too.
      case 'PickedUp':
      case 'InProcess':
        return 'AtFacility';
      case 'AtFacility':
        return 'Washing';
      case 'Washing':
        return 'Ironing';
      case 'Ironing':
        return 'Ready';
      default:
        return null;
    }
  }

  bool _isReady(String status) =>
      status == 'Ready' || status == 'ReadyForDelivery';

  void _showPhotoViewer(BuildContext context, List<String> urls, int initial) {
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: [
              InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.network(
                  urls[initial],
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(40),
                    child: Text(
                      'Photo could not be loaded.\nCheck network and ask the rider to re-upload if this persists.',
                      style: TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatDate(DateTime dtUtc) {
    // Server timestamps are UTC; show device-local (e.g. IST) wall-clock time.
    final dt = dtUtc.toLocal();
    final months = [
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
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} at $hour:$min $ampm';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(facilityOrderDetailProvider(orderId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.popOrGo('/facility/dashboard'),
        ),
        title: detailAsync.whenOrNull(
          data: (detail) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  detail.orderNumber,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              if (detail.careLevelCode != null) ...[
                const SizedBox(width: 8),
                CareLevelTag(code: detail.careLevelCode, large: true),
              ],
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _statusColor(detail.status).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _statusLabel(detail.status),
                  style: TextStyle(
                    color: _statusColor(detail.status),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          // Order QR: scan it (camera or gun) to open this order in Lookup.
          if (detailAsync.asData?.value != null)
            IconButton(
              tooltip: 'Order QR code',
              icon: const Icon(Icons.qr_code_2_rounded),
              onPressed: () => showOrderQrSheet(
                context,
                orderId: (detailAsync.asData?.value)!.id,
                orderNumber: (detailAsync.asData?.value)!.orderNumber,
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.invalidate(facilityOrderDetailProvider(orderId));
          await ref.read(facilityOrderDetailProvider(orderId).future);
        },
        child: detailAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
          error: (err, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48, color: AppColors.red),
                const SizedBox(height: 12),
                Text(
                  'Failed to load order',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(facilityOrderDetailProvider(orderId)),
                  child: const Text(
                    'Retry',
                    style: TextStyle(color: AppColors.primary),
                  ),
                ),
              ],
            ),
          ),
          data: (detail) => _buildContent(context, detail),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, FacilityOrderDetailModel detail) {
    final next = _nextStatus(detail.status);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // TEST chip, alarm note and "Stop alarm for this order"
              // (only with the alarms.stop_order permission).
              if (detail.alarm.isTest || detail.alarm.note != null) OrderAlarmTagsRow(tags: detail.alarm),
              Align(
                alignment: Alignment.centerLeft,
                child: Consumer(
                  builder: (context, ref, _) => StopOrderAlarmButton(
                    orderId: detail.id,
                    orderNumber: detail.orderNumber,
                    current: detail.alarm,
                    onChanged: (_) => ref.invalidate(facilityOrderDetailProvider(detail.id)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // ★ PREMIUM / EXPRESS banner with the shop handling cue.
              CareKindBanner(
                kind: detail.careKind,
                cueFor: CareCueFor.shop,
                premiumCount: detail.premiumItemCount,
                totalCount: detail.garmentCount,
                margin: const EdgeInsets.only(bottom: 16),
              ),
              // Customer info
              _buildSection(
                'Customer Information',
                Icons.person_outline,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _infoRow('Customer', detail.customerName),
                    _infoRow('Order Date', _formatDate(detail.createdAt)),
                    if (detail.pickupSlotDisplay != null)
                      _infoRow('Pickup Time', detail.pickupSlotDisplay!),
                    _deliveryTimeRow(context, detail),
                    if (detail.careLevelCode != null)
                      _careRow(detail),
                    // An EXPRESS care level already says so in its own row.
                    if (detail.isExpressDelivery &&
                        detail.careLevelCode != 'express')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.red.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.bolt, size: 14, color: AppColors.red),
                              SizedBox(width: 4),
                              Text(
                                'Express Delivery',
                                style: TextStyle(
                                  color: AppColors.red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Garments section
              _buildSection(
                detail.isAwaitingCount && detail.items.isEmpty
                    ? 'Garments (rider skipped)'
                    : 'Garments (${detail.garmentCount})',
                Icons.checkroom,
                child: detail.isAwaitingCount && detail.items.isEmpty
                    ? _buildAwaitingItemsCta(context, detail.id)
                    : Column(
                        children: detail.items
                            .map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  item.garmentTypeName,
                                                  style: TextStyle(
                                                    color:
                                                        AppColors.textPrimary,
                                                    fontSize: 14,
                                                    fontWeight:
                                                        FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                              // Only when the line differs
                                              // from the order's level.
                                              if (item.careLevelCode != null &&
                                                  item.careLevelCode !=
                                                      detail.careLevelCode) ...[
                                                const SizedBox(width: 6),
                                                CareLevelTag(
                                                  code: item.careLevelCode,
                                                ),
                                              ],
                                            ],
                                          ),
                                          Text(
                                            '${item.serviceName}${item.treatmentName != null ? ' - ${item.treatmentName}' : ''}',
                                            style: TextStyle(
                                              color: AppColors.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      'x${item.quantity}',
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),
              const SizedBox(height: 12),

              if (detail.isGoldenHour) ...[
                GoldenHourBadge(coins: detail.goldenHourCoins),
                const SizedBox(height: 12),
              ],

              // Services the customer is sending (first line of the notes)
              if (OrderNotes.parse(detail.specialInstructions).hasSending) ...[
                SendingServicesCard(
                    services:
                        OrderNotes.parse(detail.specialInstructions).sending),
                const SizedBox(height: 12),
              ],

              // Special instructions (without the "Sending:" line)
              if (OrderNotes.parse(detail.specialInstructions).hasNote) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.amber.withOpacity(0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: AppColors.amber,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Special Instructions',
                            style: TextStyle(
                              color: AppColors.amber,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        OrderNotes.parse(detail.specialInstructions).note!,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Pickup photos
              if (detail.pickupPhotoUrls.isNotEmpty) ...[
                _buildSection(
                  '${detail.pickupPhotoUrls.length} photos taken by rider',
                  Icons.photo_library_outlined,
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                    itemCount: detail.pickupPhotoUrls.length,
                    itemBuilder: (context, index) {
                      final url = detail.pickupPhotoUrls[index];
                      return GestureDetector(
                        onTap: () => _showPhotoViewer(
                          context,
                          detail.pickupPhotoUrls,
                          index,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            url,
                            fit: BoxFit.cover,
                            loadingBuilder: (_, child, progress) {
                              if (progress == null) return child;
                              return Container(
                                color: AppColors.surfaceLight,
                                alignment: Alignment.center,
                                child: const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.primary,
                                  ),
                                ),
                              );
                            },
                            errorBuilder: (_, error, __) => Container(
                              color: AppColors.surfaceLight,
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.image_not_supported_outlined,
                                    color: AppColors.textSecondary,
                                    size: 22,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Tap to retry',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Shoe section
              if (detail.hasShoeItems && detail.shoeItems.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.amber.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.shopping_bag_outlined,
                            size: 18,
                            color: AppColors.amber,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Shoe Items',
                            style: TextStyle(
                              color: AppColors.amber,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ...detail.shoeItems.map((shoe) => _buildShoeItem(shoe)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              GarmentEntryCard(orderId: orderId),
              GarmentIssuesCard(orderId: orderId),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: BagLabelButton(orderId: orderId),
              ),
              // Timeline
              _buildSection(
                'Status Timeline',
                Icons.timeline,
                child: Column(
                  children: detail.timeline
                      .asMap()
                      .entries
                      .map(
                        (entry) => _buildTimelineItem(
                          entry.value,
                          isLast: entry.key == detail.timeline.length - 1,
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 100),
            ],
          ),
        ),

        // Wireframe screen 14 — when the order is Ready, the next action is
        // dispatching a delivery rider, not a status change.
        if (detail.status == 'PickedUp')
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () =>
                      context.push('/facility/order/$orderId/intake'),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text(
                    'Verify Facility Intake',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (_isReady(detail.status))
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () => GoRouter.of(context).push(
                    '/facility/order/$orderId/dispatch',
                    extra: detail.orderNumber,
                  ),
                  icon: const Icon(Icons.send),
                  label: const Text(
                    'Dispatch for Delivery',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          )
        // Bottom status update section
        else if (next != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Current: ',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        _statusLabel(detail.status),
                        style: TextStyle(
                          color: _statusColor(detail.status),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () => GoRouter.of(
                        context,
                      ).push('/facility/order/$orderId/status'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _statusColor(next),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Move to ${_statusLabel(next)}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// "Care  [PREMIUM] Premium · 48 hrs" row for orders with a care level.
  Widget _careRow(FacilityOrderDetailModel detail) {
    final name = detail.careLevelName;
    final hours = detail.careTurnaroundHours;
    final text = [
      if (name != null && name.isNotEmpty) name,
      if (hours != null && hours > 0) '$hours hrs',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              'Care',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          CareLevelTag(code: detail.careLevelCode),
          if (text.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAwaitingItemsCta(BuildContext context, String orderId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Rider didn\u{2019}t submit items at pickup. Count the bag here and the bill will broadcast to the customer.',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: () => context.push('/facility/order/$orderId/add-items'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text(
              'Add Items',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSection(String title, IconData icon, {required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  /// "Delivery time" with a Set / Change button (opens the slot sheet).
  Widget _deliveryTimeRow(
    BuildContext context,
    FacilityOrderDetailModel detail,
  ) {
    final slot = detail.deliveryOpsSlot;
    final canEdit = detail.canSetDeliveryTime;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              'Delivery Time',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              slot?.fullLabel(DateTime.now()) ?? 'Not set',
              key: const ValueKey('delivery-time-value'),
              style: TextStyle(
                color: slot == null
                    ? AppColors.textSecondary
                    : AppColors.textPrimary,
                fontSize: 13,
                fontWeight: slot == null ? FontWeight.w400 : FontWeight.w600,
              ),
            ),
          ),
          if (canEdit)
            SizedBox(
              height: 36,
              child: OutlinedButton(
                key: const ValueKey('delivery-time-edit'),
                onPressed: () => showDeliveryTimeSheet(
                  context,
                  orderId: detail.id,
                  orderNumber: detail.orderNumber,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: Text(slot == null ? 'Set' : 'Change'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShoeItem(ShoeItemModel shoe) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background.withOpacity(0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shoe.shoeType,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${shoe.treatmentType} - ${shoe.pairCount} pair(s)',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _statusColor(shoe.status).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _statusLabel(shoe.status),
                  style: TextStyle(
                    color: _statusColor(shoe.status),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (shoe.bagLabel != null) ...[
            const SizedBox(height: 6),
            Text(
              'Bag: ${shoe.bagLabel}',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
          if (shoe.specialInstructions != null &&
              shoe.specialInstructions!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              shoe.specialInstructions!,
              style: const TextStyle(color: AppColors.amber, fontSize: 12),
            ),
          ],
          if (shoe.photoUrls.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 60,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shoe.photoUrls.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, i) => ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    shoe.photoUrls[i],
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 60,
                      height: 60,
                      color: AppColors.surfaceLight,
                      child: Icon(
                        Icons.broken_image,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimelineItem(TimelineEntry entry, {bool isLast = false}) {
    final color = _statusColor(entry.status);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            if (!isLast)
              Container(width: 2, height: 40, color: AppColors.border),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statusLabel(entry.status),
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDate(entry.timestamp),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                if (entry.note != null && entry.note!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    entry.note!,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
