import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// Customer-side "Add items to existing order" screen. Mirrors the
/// rider/facility builders: fetches the public catalog, lets the user
/// set +/- quantities, then PATCHes the order. Pre-fills with existing
/// items on the order so quantities are additive, not replacing.
class AddItemsScreen extends ConsumerStatefulWidget {
  final String orderId;

  const AddItemsScreen({super.key, required this.orderId});

  @override
  ConsumerState<AddItemsScreen> createState() => _AddItemsScreenState();
}

class _AddItemsScreenState extends ConsumerState<AddItemsScreen> {
  // Key = "$serviceId|$garmentTypeId" — matches the rider/facility builder.
  final Map<String, int> _qty = {};
  final Map<String, _Item> _items = {};
  bool _isSubmitting = false;
  bool _prefilled = false;

  int get _pieces => _qty.values.fold(0, (s, v) => s + v);
  double get _amount {
    double t = 0;
    _items.forEach((k, v) => t += v.price * (_qty[k] ?? 0));
    return t;
  }

  void _setQty(String key, int q, _Item item) {
    setState(() {
      if (q <= 0) {
        _qty.remove(key);
        _items.remove(key);
      } else {
        _qty[key] = q;
        _items[key] = item;
      }
    });
  }

  /// Pre-populate the builder with whatever's already on the order so the
  /// quantities the customer sees match the bill. Submitting replaces the
  /// full list (matches server semantics in UpdateOrderItemsAsync).
  void _prefillFromOrder(List<ServiceModel> catalog) {
    if (_prefilled) return;
    _prefilled = true;
    final orderAsync = ref.read(orderDetailProvider(widget.orderId));
    final order = orderAsync.maybeWhen(data: (o) => o, orElse: () => null);
    if (order == null) return;

    for (final i in order.items) {
      // Order items expose names + serviceId/garmentTypeId via the API. We
      // look up the catalog row to grab the live price so price math stays
      // in sync with current pricing.
      final service = catalog.firstWhere(
        (s) => s.name == i.serviceName,
        // Fallback returns the first service so we don't throw, but we
        // skip the row right after via the id-equals-firstName guard.
        orElse: () => catalog.first,
      );
      if (service.name != i.serviceName) continue;
      final garment = service.garmentTypes.firstWhere(
        (g) => g.name == i.garmentTypeName,
        orElse:
            () =>
                service.garmentTypes.isNotEmpty
                    ? service.garmentTypes.first
                    : throw StateError('no garments'),
      );
      final price = garment.priceOverride ?? service.pricePerPiece;
      final key = '${service.id}|${garment.id}';
      _qty[key] = (_qty[key] ?? 0) + i.quantity;
      _items[key] = _Item(
        serviceId: service.id,
        garmentTypeId: garment.id,
        serviceName: service.name,
        garmentName: garment.name,
        price: price,
      );
    }
  }

  Future<void> _submit() async {
    setState(() => _isSubmitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final payload =
          _items.entries
              .map(
                (e) => {
                  'serviceId': e.value.serviceId,
                  'garmentTypeId': e.value.garmentTypeId,
                  'quantity': _qty[e.key],
                },
              )
              .toList();
      await ref
          .read(ordersRepositoryProvider)
          .updateItems(orderId: widget.orderId, items: payload);
      if (!mounted) return;
      ref.invalidate(orderDetailProvider(widget.orderId));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Items updated'),
          backgroundColor: AppColors.green,
        ),
      );
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Failed: $e'), backgroundColor: AppColors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: context.colors.textPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: const Text('Edit Items', style: AppTextStyles.heading3),
        titleSpacing: 0,
      ),
      body: FutureBuilder(
        future: ref.read(servicesRepositoryProvider).getServices(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: AppLoader(message: 'Loading services…'));
          }
          final services = snap.data?.data ?? const <ServiceModel>[];
          if (services.isEmpty) {
            return Center(
              child: Text(
                'Catalog unavailable',
                style: AppTextStyles.body.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            );
          }
          _prefillFromOrder(services);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _header(),
                    const SizedBox(height: 12),
                    ...services.map(_serviceCard),
                  ],
                ),
              ),
              _bottomBar(),
            ],
          );
        },
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.primary.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: context.colors.primary,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "Pick everything you'll hand over. Quantities replace what's on the order — adjust if you want to remove items too.",
              style: AppTextStyles.body.copyWith(
                fontSize: 12,
                color: context.colors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _serviceCard(ServiceModel service) {
    if (service.garmentTypes.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.cardBorder, width: 0.5),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                if (service.emoji != null && service.emoji!.isNotEmpty)
                  Text(service.emoji!, style: const TextStyle(fontSize: 18)),
                if (service.emoji != null && service.emoji!.isNotEmpty)
                  const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    service.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  'from \u{20B9}${service.pricePerPiece.toStringAsFixed(0)}',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: context.colors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: context.colors.border, height: 0.5),
          ...service.garmentTypes.map((g) {
            final price = g.priceOverride ?? service.pricePerPiece;
            final key = '${service.id}|${g.id}';
            final q = _qty[key] ?? 0;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.name,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        Text(
                          '\u{20B9}${price.toStringAsFixed(0)} each',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontSize: 11,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _qtyBtn(
                    icon: Icons.remove,
                    enabled: q > 0,
                    onTap:
                        () => _setQty(
                          key,
                          q - 1,
                          _Item(
                            serviceId: service.id,
                            garmentTypeId: g.id,
                            serviceName: service.name,
                            garmentName: g.name,
                            price: price,
                          ),
                        ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '$q',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _qtyBtn(
                    icon: Icons.add,
                    enabled: true,
                    onTap:
                        () => _setQty(
                          key,
                          q + 1,
                          _Item(
                            serviceId: service.id,
                            garmentTypeId: g.id,
                            serviceName: service.name,
                            garmentName: g.name,
                            price: price,
                          ),
                        ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _qtyBtn({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color:
              enabled
                  ? context.colors.primary.withOpacity(0.12)
                  : context.colors.border.withOpacity(0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 18,
          color:
              enabled ? context.colors.primary : context.colors.textSecondary,
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final canSubmit = _pieces > 0 && !_isSubmitting;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(
            top: BorderSide(color: context.colors.border, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_pieces ${_pieces == 1 ? 'piece' : 'pieces'}',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '\u{20B9}${_amount.toStringAsFixed(0)} estimate',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: canSubmit ? _submit : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brandBlue,
                  foregroundColor: Colors.white,
                  // Override the global full-width (double.infinity) minimumSize
                  // from the app theme — inside this Row a full-width button
                  // would crush the pieces/estimate text column to ~0 width
                  // and make it wrap one character per line.
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child:
                    _isSubmitting
                        ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                        : const Text(
                          'Save Changes',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Item {
  final String serviceId;
  final String garmentTypeId;
  final String serviceName;
  final String garmentName;
  final double price;
  const _Item({
    required this.serviceId,
    required this.garmentTypeId,
    required this.serviceName,
    required this.garmentName,
    required this.price,
  });
}
