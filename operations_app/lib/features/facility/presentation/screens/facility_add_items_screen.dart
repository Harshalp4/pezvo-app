import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';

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

  // Care level: catalogue view + the level the order was booked at.
  CareCatalog _catalog = const CareCatalog({});
  List<Map<String, dynamic>>? _catalogSource;
  String? _bookedLevel;
  // Level picked here; starts at the booked level. _levelTouched = staff
  // changed it (then it's sent as the order-level careLevel).
  String? _level;
  bool _levelTouched = false;

  void _syncCatalog(List<Map<String, dynamic>> services) {
    if (identical(services, _catalogSource)) return;
    _catalogSource = services;
    _catalog = CareCatalog.fromServices(services);
  }

  String? _lineLevel(String serviceId) =>
      _catalog.serviceHasLevels(serviceId) ? _level : null;

  Iterable<CareLine> get _lines => _items.entries.map(
        (e) => CareLine(
          serviceId: e.value.serviceId,
          garmentTypeId: e.value.garmentId,
          quantity: _qty[e.key] ?? 0,
          levelCode: _lineLevel(e.value.serviceId),
          fallbackPrice: e.value.price,
        ),
      );

  bool get _hasLevelledLines =>
      _items.values.any((i) => _catalog.serviceHasLevels(i.serviceId));

  @override
  void initState() {
    super.initState();
    _services = ref.read(facilityRepositoryProvider).getServices();
  }

  int get _pieces => _qty.values.fold(0, (s, v) => s + v);
  double get _amount => careTotal(_catalog, _lines);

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
          .map((e) => careItemPayload(
                catalog: _catalog,
                serviceId: e.value.serviceId,
                garmentTypeId: e.value.garmentId,
                quantity: _qty[e.key] ?? 0,
                levelCode: _lineLevel(e.value.serviceId),
              ))
          .toList();
      await ref.read(facilityRepositoryProvider).submitItems(
            widget.orderId,
            payload,
            careLevel: _levelTouched && _level != _bookedLevel ? _level : null,
          );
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
    final detail =
        ref.watch(facilityOrderDetailProvider(widget.orderId)).valueOrNull;
    if (detail != null && _bookedLevel != detail.careLevelCode) {
      _bookedLevel = detail.careLevelCode;
      if (!_levelTouched) _level = _bookedLevel;
    }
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
          _syncCatalog(snap.data!);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _header(),
                    if (_catalog.anyLevels) ...[
                      const SizedBox(height: 12),
                      _levelPicker(),
                    ],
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
            final lineLevel = _lineLevel(sid);
            final shownPrice = lineLevel == null
                ? price
                : _catalog.price(
                    serviceId: sid,
                    garmentTypeId: gid,
                    levelCode: lineLevel,
                    fallback: price,
                  );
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
                        Text('\u{20B9}${shownPrice.toStringAsFixed(0)} each',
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

  Widget _levelPicker() {
    final lines = _lines.toList();
    return Container(
      padding: const EdgeInsets.all(12),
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
              Text(
                'Care level',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_bookedLevel != null) ...[
                const SizedBox(width: 8),
                Text('Customer chose',
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
                const SizedBox(width: 6),
                CareLevelTag(code: _bookedLevel),
              ],
            ],
          ),
          const SizedBox(height: 8),
          CareLevelSelector(
            levels: _catalog.levels,
            selected: _level,
            allowNone: _bookedLevel == null,
            detail: _hasLevelledLines
                ? (l) =>
                    '\u{20B9}${careTotal(_catalog, lines, atLevel: l.code).toStringAsFixed(0)}'
                : null,
            onChanged: (code) => setState(() {
              _level = code;
              _levelTouched = true;
            }),
          ),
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
