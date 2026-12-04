import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';

class FacilityAddItemsScreen extends ConsumerStatefulWidget {
  final String orderId;

  const FacilityAddItemsScreen({super.key, required this.orderId});

  @override
  ConsumerState<FacilityAddItemsScreen> createState() =>
      _FacilityAddItemsScreenState();
}

class _FacilityAddItemsScreenState
    extends ConsumerState<FacilityAddItemsScreen> {
  Future<List<Map<String, dynamic>>>? _services;
  final Map<String, int> _qty = {};
  final Map<String, _Item> _items = {};
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _services = ref.read(facilityRepositoryProvider).getServices();
  }

  int get _pieces => _qty.values.fold(0, (s, v) => s + v);
  double get _amount {
    double total = 0;
    _items.forEach((k, v) => total += v.price * (_qty[k] ?? 0));
    return total;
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

  Future<void> _submit() async {
    setState(() => _isSubmitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final payload = _items.entries
          .map((e) => {
                'serviceId': e.value.serviceId,
                'garmentTypeId': e.value.garmentId,
                'quantity': _qty[e.key],
              })
          .toList();
      await ref
          .read(facilityRepositoryProvider)
          .submitItems(widget.orderId, payload);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(apiErrorMessage(e, fallback: 'Failed to submit items')),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }
    if (!mounted) return;
    context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF50686C)),
          onPressed: () => context.popOrGo('/facility/dashboard'),
        ),
        title: const Text(
          'Add Items',
          style: TextStyle(
              color: Color(0xFF16363C), fontWeight: FontWeight.bold),
        ),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _services,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
          }
          if (snap.hasError || snap.data == null) {
            return Center(
              child: Text('Failed to load services: ${snap.error}',
                  style: TextStyle(color: AppColors.textSecondary)),
            );
          }
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _header(),
                    const SizedBox(height: 16),
                    ...snap.data!.map(_buildService),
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
        color: AppColors.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.factory_outlined,
              color: AppColors.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Rider didn\u{2019}t submit items',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Count the bag now. The bill will appear in the customer app immediately.',
                  style: TextStyle(
                      color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildService(Map<String, dynamic> service) {
    final sid = service['id'] as String? ?? '';
    final sname = service['name'] as String? ?? 'Service';
    final sprice = (service['pricePerPiece'] as num?)?.toDouble() ?? 0;
    final garments = (service['garmentTypes'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    if (garments.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    sname,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  '\u{20B9}${sprice.toStringAsFixed(0)} base',
                  style: TextStyle(
                      fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Divider(color: AppColors.border, height: 0.5),
          ...garments.map((g) {
            final gid = g['id'] as String? ?? '';
            final gname = g['name'] as String? ?? '';
            final priceOverride =
                (g['priceOverride'] as num?)?.toDouble();
            final price = priceOverride ?? sprice;
            final key = '$sid|$gid';
            final q = _qty[key] ?? 0;
            return Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(gname,
                            style: const TextStyle(
                                fontSize: 13, color: Colors.white)),
                        Text('\u{20B9}${price.toStringAsFixed(0)} each',
                            style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  _qtyBtn(
                    icon: Icons.remove,
                    enabled: q > 0,
                    onTap: () => _setQty(
                      key,
                      q - 1,
                      _Item(serviceId: sid, garmentId: gid, price: price),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text('$q',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                  ),
                  _qtyBtn(
                    icon: Icons.add,
                    enabled: true,
                    onTap: () => _setQty(
                      key,
                      q + 1,
                      _Item(serviceId: sid, garmentId: gid, price: price),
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

  Widget _qtyBtn(
      {required IconData icon,
      required bool enabled,
      required VoidCallback onTap}) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: enabled
              ? AppColors.primary.withOpacity(0.15)
              : AppColors.border.withOpacity(0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon,
            size: 18,
            color: enabled ? AppColors.primary : AppColors.textSecondary),
      ),
    );
  }

  Widget _bottomBar() {
    final canSubmit = _pieces > 0 && !_isSubmitting;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_pieces ${_pieces == 1 ? 'piece' : 'pieces'}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600),
                  ),
                  Text('\u{20B9}${_amount.toStringAsFixed(0)}',
                      style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: canSubmit ? _submit : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5),
                      )
                    : const Text(
                        'Submit Items',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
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
  final String garmentId;
  final double price;
  const _Item({
    required this.serviceId,
    required this.garmentId,
    required this.price,
  });
}
