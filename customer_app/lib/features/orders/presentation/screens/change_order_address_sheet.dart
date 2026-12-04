import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart'
    show homeAddressesProvider;
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

/// Bottom sheet to move a booked (not yet picked up) order to another saved
/// address, or add a new one. The same address is used for the return
/// delivery.
Future<void> showChangeOrderAddressSheet(
  BuildContext context, {
  required String orderId,
  required String? currentAddressId,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder:
        (_) => _ChangeAddressSheet(
          orderId: orderId,
          currentAddressId: currentAddressId,
        ),
  );
}

class _ChangeAddressSheet extends ConsumerStatefulWidget {
  final String orderId;
  final String? currentAddressId;
  const _ChangeAddressSheet({
    required this.orderId,
    required this.currentAddressId,
  });

  @override
  ConsumerState<_ChangeAddressSheet> createState() =>
      _ChangeAddressSheetState();
}

class _ChangeAddressSheetState extends ConsumerState<_ChangeAddressSheet> {
  late String? _selected = widget.currentAddressId;
  bool _submitting = false;

  Future<void> _addNew() async {
    final added = await context.push('/profile/add-address');
    if (added == true) ref.invalidate(homeAddressesProvider);
  }

  Future<void> _save() async {
    final id = _selected;
    if (id == null || id == widget.currentAddressId) {
      Navigator.pop(context);
      return;
    }
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(ordersRepositoryProvider)
          .changeOrderAddress(orderId: widget.orderId, addressId: id);
      ref.invalidate(orderDetailProvider(widget.orderId));
      ref.read(ordersListProvider.notifier).reloadQuietly();
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pickup address updated.'),
          backgroundColor: AppColors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^\w*Exception:\s*'), ''),
          ),
          backgroundColor: context.colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final addresses = ref.watch(homeAddressesProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder:
          (context, scroll) => Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Change pickup address',
                          style: AppTextStyles.heading3,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'We’ll also deliver your clothes back here.',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: addresses.when(
                      loading:
                          () =>
                              const Center(child: CircularProgressIndicator()),
                      error:
                          (_, __) => Center(
                            child: TextButton(
                              onPressed:
                                  () => ref.invalidate(homeAddressesProvider),
                              child: const Text(
                                'Couldn’t load addresses · Retry',
                              ),
                            ),
                          ),
                      data:
                          (list) => ListView(
                            controller: scroll,
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                            children: [
                              for (final a in list)
                                _AddressOption(
                                  address: a,
                                  selected: a.id == _selected,
                                  current: a.id == widget.currentAddressId,
                                  onTap: () => setState(() => _selected = a.id),
                                ),
                              const SizedBox(height: 4),
                              OutlinedButton.icon(
                                onPressed: _addNew,
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Add new address'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  foregroundColor: c.primary,
                                  side: BorderSide(color: c.border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: PezvoButton(
                        label:
                            _selected == widget.currentAddressId
                                ? 'Keep this address'
                                : 'Use this address',
                        isLoading: _submitting,
                        onPressed: _submitting ? null : _save,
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

class _AddressOption extends StatelessWidget {
  final AddressModel address;
  final bool selected;
  final bool current;
  final VoidCallback onTap;

  const _AddressOption({
    required this.address,
    required this.selected,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? c.primary.withValues(alpha: 0.06) : c.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? c.primary : c.border,
                width: selected ? 1.5 : 0.8,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  address.type == 'work'
                      ? Icons.work_outline_rounded
                      : Icons.home_outlined,
                  color: c.primary,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            address.label,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          if (current) ...[
                            const SizedBox(width: 8),
                            Text(
                              'Current',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        address.fullAddress,
                        style: TextStyle(fontSize: 13, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? c.primary : c.textHint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
