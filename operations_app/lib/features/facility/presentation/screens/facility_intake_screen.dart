import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_entry_card.dart';

class FacilityIntakeScreen extends ConsumerStatefulWidget {
  final String orderId;

  const FacilityIntakeScreen({super.key, required this.orderId});

  @override
  ConsumerState<FacilityIntakeScreen> createState() =>
      _FacilityIntakeScreenState();
}

class _FacilityIntakeScreenState extends ConsumerState<FacilityIntakeScreen> {
  final _notesController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _addItems() async {
    final changed = await context.push<bool>(
      '/facility/order/${widget.orderId}/add-items',
    );
    if (changed == true) {
      ref.invalidate(facilityOrderDetailProvider(widget.orderId));
    }
  }

  Future<void> _accept(FacilityOrderDetailModel detail) async {
    if (detail.isAwaitingCount || detail.items.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(facilityRepositoryProvider)
          .acceptIntake(widget.orderId, notes: _notesController.text.trim());
      ref.read(facilityOrdersProvider.notifier).loadOrders();
      ref.invalidate(facilityStatsProvider);
      ref.invalidate(facilityOrderDetailProvider(widget.orderId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Intake verified. Order is ready for processing.'),
          backgroundColor: AppColors.green,
        ),
      );
      // An Operator drives everything from their dashboard — don't drop them on
      // the facility order-detail screen (which exposes the Dispatch handshake).
      // They'll advance stages / take delivery from the dashboard.
      context.go(ref.read(authProvider).isOperator
          ? '/operator/dashboard'
          : '/facility/order/${widget.orderId}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(apiErrorMessage(e, fallback: 'Could not accept intake')),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(facilityOrderDetailProvider(widget.orderId));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text('Verify Facility Intake'),
      ),
      body: detailAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (error, _) => Center(
          child: Text(
            'Failed to load intake: $error',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        data: (detail) {
          // Garment-tagged (or must-tag) orders are received through the
          // Garment tags screen; the server refuses the plain accept for them.
          final garments = ref.watch(garmentOrderProvider(widget.orderId)).valueOrNull;
          final useGarments = garments != null &&
              (garments.enrolled ||
                  (garments.mode == 'required' && garments.canEnrol));
          final canAccept =
              !detail.isAwaitingCount &&
              detail.items.isNotEmpty &&
              !_submitting;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    GarmentEntryCard(orderId: widget.orderId),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: .3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${detail.orderNumber}',
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Compare the physical bag with the customer-approved pickup record before processing.',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'RECEIVED ITEMS',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (detail.items.isEmpty)
                      _MissingItemsCard(onAddItems: _addItems)
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: detail.items.map((item) {
                            return ListTile(
                              title: Text(
                                item.garmentTypeName,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                item.serviceName,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              trailing: Text(
                                'x${item.quantity}',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (detail.pickupPhotoUrls.isNotEmpty) ...[
                      Text(
                        '${detail.pickupPhotoUrls.length} pickup photo(s) available',
                        style: TextStyle(
                          color: AppColors.green,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _notesController,
                      maxLines: 3,
                      style: TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Intake notes or discrepancy',
                        hintText:
                            'Broken seal, missing item, extra item, visible damage...',
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: useGarments
                        ? ElevatedButton.icon(
                            onPressed: () async {
                              await context.push(
                                '/facility/order/${widget.orderId}/garments',
                              );
                              ref.invalidate(garmentOrderProvider(widget.orderId));
                              ref.invalidate(facilityOrderDetailProvider(widget.orderId));
                            },
                            icon: const Icon(Icons.qr_code_2),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                            ),
                            label: const Text(
                              'Tag garments to receive',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          )
                        : ElevatedButton(
                      onPressed: canAccept ? () => _accept(detail) : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      child: _submitting
                          ? const CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            )
                          : const Text(
                              'Everything Matches - Accept Intake',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MissingItemsCard extends StatelessWidget {
  final VoidCallback onAddItems;

  const _MissingItemsCard({required this.onAddItems});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber.withValues(alpha: .35)),
      ),
      child: Column(
        children: [
          const Text(
            'Items were not recorded at pickup.',
            style: TextStyle(
              color: AppColors.amber,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: onAddItems,
            child: const Text('Count and Add Items'),
          ),
        ],
      ),
    );
  }
}
