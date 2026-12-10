import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/bag_photos_section.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/next_step_widgets.dart';

class GarmentCountConfirmScreen extends ConsumerStatefulWidget {
  final String assignmentId;
  final int photosTaken;

  const GarmentCountConfirmScreen({
    super.key,
    required this.assignmentId,
    this.photosTaken = 0,
  });

  @override
  ConsumerState<GarmentCountConfirmScreen> createState() =>
      _GarmentCountConfirmScreenState();
}

class _GarmentCountConfirmScreenState
    extends ConsumerState<GarmentCountConfirmScreen> {
  final Map<String, int> _counts = {};
  final Map<String, int> _expectedCounts = {};
  final Map<String, AssignmentItemModel> _existingItems = {};
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  bool _initialized = false;
  int _expectedTotal = 0;
  bool _isSubmitting = false;

  // ── "Add items" mode (used when order.isAwaitingCount == true) ──────────────
  // Key is "$serviceId|$garmentTypeId"; value is the quantity the rider
  // counted. Catalog is fetched once via _servicesFuture.
  Future<List<Map<String, dynamic>>>? _servicesFuture;
  final Map<String, int> _builderQty = {};
  // Tracks display info per builder key so we can show it in the bill row.
  final Map<String, _BuilderItem> _builderItems = {};
  final Map<String, int> _originalBuilderQty = {};
  String _searchQuery = '';
  String? _selectedServiceId;

  // ── Care level (Regular / Premium / Express) ────────────────────────────────
  // Catalogue view for level prices, parsed once from _servicesFuture.
  CareCatalog _catalog = const CareCatalog({});
  List<Map<String, dynamic>>? _catalogSource;
  // Level the customer booked (null on older orders).
  String? _bookedLevel;
  String? _bookedLevelName;
  // Level switched to at the door; null = keep the booked level.
  String? _switchedLevel;

  String? get _orderLevel => _switchedLevel ?? _bookedLevel;

  void _syncCatalog(List<Map<String, dynamic>> services) {
    if (identical(services, _catalogSource)) return;
    _catalogSource = services;
    _catalog = CareCatalog.fromServices(services);
  }

  String? _lineLevel(_BuilderItem item) => effectiveLineLevel(
    catalog: _catalog,
    serviceId: item.serviceId,
    lineLevel: item.careLevelCode,
    orderLevel: _bookedLevel,
    orderLevelOverride: _switchedLevel,
  );

  CareLine _careLine(String key, _BuilderItem item) => CareLine(
    serviceId: item.serviceId,
    garmentTypeId: item.garmentTypeId,
    quantity: _builderQty[key] ?? 0,
    levelCode: _lineLevel(item),
    fallbackPrice: item.pricePerPiece,
  );

  Iterable<CareLine> get _careLines =>
      _builderItems.entries.map((e) => _careLine(e.key, e.value));

  /// Counted lines whose service has care levels.
  bool get _hasLevelledLines => _builderItems.entries.any(
    (e) =>
        (_builderQty[e.key] ?? 0) > 0 &&
        _catalog.serviceHasLevels(e.value.serviceId),
  );

  double _unitPrice(_BuilderItem item) => careUnitPrice(
    _catalog,
    CareLine(
      serviceId: item.serviceId,
      garmentTypeId: item.garmentTypeId,
      quantity: 1,
      levelCode: _lineLevel(item),
      fallbackPrice: item.pricePerPiece,
    ),
  );

  CareLevel? _catalogLevel(String? code) {
    final c = normalizeCareLevelCode(code);
    if (c == null) return null;
    for (final l in _catalog.levels) {
      if (l.code == c) return l;
    }
    return null;
  }

  String _levelName(String? code) =>
      _catalogLevel(code)?.name ??
      (normalizeCareLevelCode(code) == _bookedLevel ? _bookedLevelName : null) ??
      careLevelTagText(code) ??
      '';

  void _initItemBuilder(AssignmentModel job) {
    if (_initialized) return;
    _initialized = true;
    _bookedLevel = job.order?.careLevelCode;
    _bookedLevelName = job.order?.careLevelName;
    for (final item in job.order?.items ?? const <AssignmentItemModel>[]) {
      final garmentId = item.garmentTypeId;
      if (garmentId == null || garmentId.isEmpty || item.serviceId.isEmpty) {
        continue;
      }
      final key =
          '${item.serviceId}|$garmentId|${item.serviceTreatmentId ?? ''}';
      _builderQty[key] = item.quantity;
      _originalBuilderQty[key] = item.quantity;
      _builderItems[key] = _BuilderItem(
        serviceId: item.serviceId,
        garmentTypeId: garmentId,
        serviceTreatmentId: item.serviceTreatmentId,
        serviceName: item.serviceName,
        garmentName: item.garmentTypeName,
        treatmentName: item.treatmentName,
        pricePerPiece: item.pricePerPiece,
        careLevelCode: item.careLevelCode,
      );
    }
  }

  void _initCounts(AssignmentModel job) {
    if (_initialized) return;
    _initialized = true;

    final order = job.order;
    _expectedTotal = order?.garmentCount ?? 0;
    final items = order?.items ?? const <AssignmentItemModel>[];
    if (items.isNotEmpty) {
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        final treatment = item.treatmentName == null
            ? ''
            : ' · ${item.treatmentName}';
        final key =
            '${item.garmentTypeName} · ${item.serviceName}$treatment · $index';
        _counts[key] = item.quantity;
        _expectedCounts[key] = item.quantity;
        _existingItems[key] = item;
      }
    } else {
      final serviceSummary = order?.serviceSummary ?? 'Garments';
      _counts[serviceSummary] = _expectedTotal;
      _expectedCounts[serviceSummary] = _expectedTotal;
    }
  }

  int get _actualTotal => _counts.values.fold(0, (sum, v) => sum + v);
  bool get _hasMismatch => _counts.entries.any(
    (entry) => entry.value != (_expectedCounts[entry.key] ?? 0),
  );

  @override
  void dispose() {
    _notesController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final jobAsync = ref.watch(jobDetailProvider(widget.assignmentId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.popOrGo('/rider/dashboard'),
        ),
        title: const Text(
          'Photos & count',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: jobAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (err, _) => Center(
          child: Text(
            'Failed to load job',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        data: (job) {
          _initItemBuilder(job);
          return _buildAwaitingContent(job);
        },
      ),
    );
  }

  // ── Awaiting-count mode UI ──────────────────────────────────────────────────

  Widget _buildAwaitingContent(AssignmentModel job) {
    _servicesFuture ??= ref.read(riderRepositoryProvider).getServices();
    return Column(
      children: [
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _servicesFuture,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                );
              }
              if (snap.hasError || snap.data == null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined,
                            color: AppColors.red, size: 40),
                        const SizedBox(height: 10),
                        Text(
                          'Could not load the item list. Check your internet and try again.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 14),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _servicesFuture =
                                ref.read(riderRepositoryProvider).getServices()),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try again'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final services = snap.data!;
              _syncCatalog(services);
              final visibleServices = _visibleServices(services);
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RiderStepProgress(
                      // This screen is the Photos & count step, even while
                      // the assignment still reads pre-arrival.
                      step: pickupPhotosCountStep(),
                      dense: true,
                    ),
                    const SizedBox(height: 14),
                    // Photos and count on one page: snap the bag, then count.
                    BagPhotosSection(assignmentId: widget.assignmentId),
                    const SizedBox(height: 16),
                    _buildAwaitingHeader(job.order?.isAwaitingCount == true),
                    if (_bookedLevel != null) ...[
                      const SizedBox(height: 10),
                      _buildCareInfo(),
                    ],
                    const SizedBox(height: 16),
                    _buildSearchField(),
                    const SizedBox(height: 12),
                    _buildServiceFilter(services),
                    if (_builderItems.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _buildSelectedItems(),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'ADD ANOTHER ITEM',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (visibleServices.isEmpty)
                      _buildNoCatalogResults()
                    else
                      ...visibleServices.map(_buildServiceCard),
                    const SizedBox(height: 16),
                    _buildBuilderTotal(),
                    if (_catalog.anyLevels &&
                        (_hasLevelledLines || _bookedLevel != null)) ...[
                      const SizedBox(height: 12),
                      _buildLevelSwitch(),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        _buildSubmitItemsButton(),
      ],
    );
  }

  Widget _buildAwaitingHeader(bool customerSkippedItems) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.local_shipping_outlined,
            color: AppColors.primary,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  customerSkippedItems
                      ? 'Customer left the count to you'
                      : 'Verify the received items',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Confirm what you received, correct quantities, and add any item missing from the customer list.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) =>
          setState(() => _searchQuery = value.trim().toLowerCase()),
      style: TextStyle(color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: 'Search item or service',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                icon: const Icon(Icons.close),
              ),
      ),
    );
  }

  Widget _buildServiceFilter(List<Map<String, dynamic>> services) {
    if (services.isEmpty) return const SizedBox.shrink();
    final activeId =
        _selectedServiceId ?? services.first['id']?.toString() ?? '';
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: services.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final service = services[index];
          final id = service['id']?.toString() ?? '';
          final name = service['name']?.toString() ?? 'Service';
          final emoji = service['emoji']?.toString();
          final selected = id == activeId;
          return ChoiceChip(
            selected: selected,
            onSelected: (_) {
              _searchController.clear();
              setState(() {
                _searchQuery = '';
                _selectedServiceId = id;
              });
            },
            avatar: emoji == null || emoji.isEmpty
                ? null
                : Text(emoji, style: const TextStyle(fontSize: 15)),
            label: Text(name),
            labelStyle: TextStyle(
              color: selected ? const Color(0xFF021E25) : AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
            selectedColor: AppColors.primary,
            backgroundColor: AppColors.surface,
            side: BorderSide(
              color: selected ? AppColors.primary : AppColors.border,
            ),
            showCheckmark: false,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          );
        },
      ),
    );
  }

  List<Map<String, dynamic>> _visibleServices(
    List<Map<String, dynamic>> services,
  ) {
    if (_searchQuery.isNotEmpty) {
      return services.where(_matchesSearch).toList();
    }
    if (services.isEmpty) return const [];
    final activeId =
        _selectedServiceId ?? services.first['id']?.toString() ?? '';
    return services
        .where((service) => service['id']?.toString() == activeId)
        .toList();
  }

  Widget _buildNoCatalogResults() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(Icons.search_off, color: AppColors.textSecondary, size: 30),
          const SizedBox(height: 8),
          Text(
            'No matching items',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            'Try another item or service name.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  bool _matchesSearch(Map<String, dynamic> service) {
    if (_searchQuery.isEmpty) return true;
    final serviceName = service['name']?.toString().toLowerCase() ?? '';
    final garments = service['garmentTypes'] as List<dynamic>? ?? const [];
    return serviceName.contains(_searchQuery) ||
        garments.any(
          (garment) => (garment as Map<String, dynamic>)['name']
              .toString()
              .toLowerCase()
              .contains(_searchQuery),
        );
  }

  Widget _buildSelectedItems() {
    final entries = _builderItems.entries
        .where((entry) => (_builderQty[entry.key] ?? 0) > 0)
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'RECEIVED ITEMS',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        ...entries.map((entry) {
          final item = entry.value;
          final qty = _builderQty[entry.key] ?? 0;
          final original = _originalBuilderQty[entry.key] ?? 0;
          final lineLevel = _lineLevel(item);
          final detail = [
            item.serviceName,
            // The level name replaces the booked treatment text (which held
            // the old level name) for levelled lines.
            if (lineLevel != null)
              _levelName(lineLevel)
            else if (item.treatmentName != null)
              item.treatmentName!,
            '\u{20B9}${_unitPrice(item).toStringAsFixed(0)}/pc',
          ].join(' · ');
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: qty == original
                    ? AppColors.border
                    : AppColors.amber.withValues(alpha: 0.65),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.checkroom,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.garmentName,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        original == 0
                            ? '$detail · Added by rider'
                            : '$detail · Customer $original',
                        style: TextStyle(
                          color: original == 0
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                _qtyButton(
                  icon: Icons.remove,
                  enabled: qty > 0,
                  onTap: () => _setBuilderItemQty(entry.key, qty - 1, item),
                ),
                SizedBox(
                  width: 32,
                  child: Text(
                    '$qty',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _qtyButton(
                  icon: Icons.add,
                  enabled: true,
                  onTap: () => _setBuilderItemQty(entry.key, qty + 1, item),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  void _setBuilderItemQty(String key, int qty, _BuilderItem item) {
    setState(() {
      if (qty <= 0) {
        _builderQty.remove(key);
        _builderItems.remove(key);
      } else {
        _builderQty[key] = qty;
        _builderItems[key] = item;
      }
    });
  }

  Widget _buildServiceCard(Map<String, dynamic> service) {
    final serviceId = service['id'] as String? ?? '';
    final name = service['name'] as String? ?? 'Service';
    final pricePerPiece = (service['pricePerPiece'] as num?)?.toDouble() ?? 0;
    var garments = (service['garmentTypes'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    if (_searchQuery.isNotEmpty && !name.toLowerCase().contains(_searchQuery)) {
      garments = garments
          .where(
            (garment) => (garment['name']?.toString().toLowerCase() ?? '')
                .contains(_searchQuery),
          )
          .toList();
    }
    if (garments.isEmpty) return const SizedBox.shrink();
    final category = service['category']?.toString();
    final emoji = service['emoji']?.toString();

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
                  child: Row(
                    children: [
                      if (emoji != null && emoji.isNotEmpty) ...[
                        Text(emoji, style: const TextStyle(fontSize: 18)),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (category != null && category.isNotEmpty)
                              Text(
                                category,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 10,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '\u{20B9}${pricePerPiece.toStringAsFixed(0)} base',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: AppColors.border, height: 0.5),
          ...garments.map(
            (g) => _buildGarmentRow(
              serviceId: serviceId,
              serviceName: name,
              servicePrice: pricePerPiece,
              garment: g,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGarmentRow({
    required String serviceId,
    required String serviceName,
    required double servicePrice,
    required Map<String, dynamic> garment,
  }) {
    final gid = garment['id'] as String? ?? '';
    final gname = garment['name'] as String? ?? '';
    final priceOverride = (garment['priceOverride'] as num?)?.toDouble();
    final plainPrice = priceOverride ?? servicePrice;
    final key = '$serviceId|$gid|';
    final qty = _builderQty[key] ?? 0;
    // Shown at the order's level for levelled services; plain otherwise.
    final level = _catalog.serviceHasLevels(serviceId) ? _orderLevel : null;
    final price = level == null
        ? plainPrice
        : _catalog.price(
            serviceId: serviceId,
            garmentTypeId: gid,
            levelCode: level,
            fallback: plainPrice,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gname,
                  style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                ),
                Text(
                  level == null
                      ? '\u{20B9}${price.toStringAsFixed(0)} each'
                      : '\u{20B9}${price.toStringAsFixed(0)} each · ${_levelName(level)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          _qtyButton(
            icon: Icons.remove,
            enabled: qty > 0,
            onTap: () => _setQty(
              key,
              qty - 1,
              serviceId,
              gid,
              serviceName,
              gname,
              plainPrice,
            ),
          ),
          SizedBox(
            width: 32,
            child: Text(
              '$qty',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _qtyButton(
            icon: Icons.add,
            enabled: true,
            onTap: () => _setQty(
              key,
              qty + 1,
              serviceId,
              gid,
              serviceName,
              gname,
              plainPrice,
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: enabled
              ? AppColors.primary.withOpacity(0.15)
              : AppColors.border.withOpacity(0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 18,
          color: enabled ? AppColors.primary : AppColors.textSecondary,
        ),
      ),
    );
  }

  void _setQty(
    String key,
    int qty,
    String serviceId,
    String garmentId,
    String serviceName,
    String garmentName,
    double price,
  ) {
    setState(() {
      if (qty <= 0) {
        _builderQty.remove(key);
        _builderItems.remove(key);
      } else {
        _builderQty[key] = qty;
        _builderItems[key] = _builderItems[key] ?? _BuilderItem(
          serviceId: serviceId,
          garmentTypeId: garmentId,
          serviceName: serviceName,
          garmentName: garmentName,
          treatmentName: null,
          serviceTreatmentId: null,
          pricePerPiece: price,
        );
      }
    });
  }

  int get _builderTotalPieces => _builderQty.values.fold(0, (s, v) => s + v);
  double get _builderTotalAmount => careTotal(_catalog, _careLines);

  Widget _buildBuilderTotal() {
    final pieces = _builderTotalPieces;
    final amount = _builderTotalAmount;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.receipt_long, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _orderLevel != null && _hasLevelledLines
                  ? '$pieces ${pieces == 1 ? 'item' : 'items'} · ${_levelName(_orderLevel)}'
                  : '$pieces ${pieces == 1 ? 'piece' : 'pieces'}',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            '\u{20B9}${amount.toStringAsFixed(0)}',
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  static const _gold = Color(0xFFB7791F);

  /// "Customer chose Premium (₹22/pc). Count the bag with them."
  Widget _buildCareInfo() {
    final level = _catalogLevel(_bookedLevel);
    final rate = level?.pricePerPiece ?? level?.fromPrice;
    final name = _levelName(_bookedLevel);
    final rateText = rate == null ? '' : ' (\u{20B9}${rate.toStringAsFixed(0)}/pc)';
    final switched = _switchedLevel != null && _switchedLevel != _bookedLevel;
    return Container(
      key: const ValueKey('care-info'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          CareLevelTag(code: _bookedLevel, large: true),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              switched
                  ? 'Customer chose $name$rateText. Now billing ${_levelName(_switchedLevel)}.'
                  : 'Customer chose $name$rateText. Count the bag with them.',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Gold box: "Customer prefers Regular? Switch to Regular · ₹229" for each
  /// other level. Switching re-prices the levelled lines and is sent with the
  /// items; the customer still approves the bill as before.
  Widget _buildLevelSwitch() {
    final current = _orderLevel;
    final options = _catalog.levels.where((l) => l.code != current).toList();
    if (options.isEmpty) return const SizedBox.shrink();
    final lines = _careLines.toList();
    return Container(
      key: const ValueKey('care-switch'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF6C344).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (current == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'No care level on this order. Bill at a level only if the customer asks.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          for (final l in options)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.code == _bookedLevel
                          ? 'Back to what the customer chose?'
                          : 'Customer prefers ${l.name}?',
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: OutlinedButton(
                      key: ValueKey('care-switch-${l.code}'),
                      onPressed: () => setState(() {
                        _switchedLevel = l.code == _bookedLevel ? null : l.code;
                      }),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _gold,
                        side: BorderSide(color: _gold.withValues(alpha: 0.6)),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text(
                        _hasLevelledLines
                            ? 'Switch to ${l.name} \u00B7 \u{20B9}${careTotal(_catalog, lines, atLevel: l.code).toStringAsFixed(0)}'
                            : 'Switch to ${l.name}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // Older order without a level: let the rider undo a pick.
          if (_bookedLevel == null && _switchedLevel != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('care-switch-none'),
                onPressed: () => setState(() => _switchedLevel = null),
                child: const Text('Keep usual prices (no level)'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubmitItemsButton() {
    final canSubmit = _builderTotalPieces > 0 && !_isSubmitting;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: canSubmit ? _submitItemsAndConfirm : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Text(
                    _builderTotalPieces == 0
                        ? 'Add the items to continue'
                        : 'Confirm $_builderTotalPieces ${_builderTotalPieces == 1 ? 'item' : 'items'} & continue',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
          ),
        ),
      ),
    );
  }

  /// After the count is saved: shoe bags still need their own front/back
  /// photos; otherwise go straight to the pickup confirmation. Bag photos were
  /// taken on this page, so the old standalone photo step is skipped.
  void _goToNextAfterCount(int count, {String? notes}) {
    final job = ref.read(jobDetailProvider(widget.assignmentId)).valueOrNull;
    final shoeItems = job?.order?.shoeItems ?? const <ShoeItemModel>[];
    final photosTaken = bagPhotoCount(ref, widget.assignmentId);
    if ((job?.order?.hasShoeItems ?? false) && shoeItems.isNotEmpty) {
      context.push(
        '/rider/job/${widget.assignmentId}/shoe-photos',
        extra: {
          'shoeItems': shoeItems,
          'count': count,
          'notes': notes,
          'photosTaken': photosTaken,
        },
      );
    } else {
      context.push(
        '/rider/job/${widget.assignmentId}/otp',
        extra: {'count': count, 'notes': notes, 'photosTaken': photosTaken},
      );
    }
  }

  Future<void> _submitItemsAndConfirm() async {
    setState(() => _isSubmitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final items = _builderItems.entries.map((e) {
        return careItemPayload(
          catalog: _catalog,
          serviceId: e.value.serviceId,
          garmentTypeId: e.value.garmentTypeId,
          serviceTreatmentId: e.value.serviceTreatmentId,
          quantity: _builderQty[e.key] ?? 0,
          levelCode: _lineLevel(e.value),
        );
      }).toList();

      await ref.read(riderRepositoryProvider).submitItems(
        widget.assignmentId,
        items,
        // Only when switched at the door; omitted keeps the booked level.
        careLevel: _switchedLevel,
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
    setState(() => _isSubmitting = false);
    _goToNextAfterCount(_builderTotalPieces);
  }

  // ── Original confirm-count mode UI ──────────────────────────────────────────

  Widget _buildContent(AssignmentModel job) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInstructionCard(),
                const SizedBox(height: 20),
                ..._counts.entries.map((entry) => _buildCounterRow(entry.key)),
                const SizedBox(height: 16),
                _buildTotalRow(),
                if (_hasMismatch) ...[
                  const SizedBox(height: 16),
                  _buildMismatchWarning(),
                  const SizedBox(height: 16),
                  _buildNotesField(),
                ],
              ],
            ),
          ),
        ),
        _buildConfirmButton(),
      ],
    );
  }

  Widget _buildInstructionCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            color: AppColors.primary,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Count all items with the customer present',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Verify each garment count before confirming.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCounterRow(String serviceType) {
    final count = _counts[serviceType] ?? 0;
    final expected = _expectedCounts[serviceType] ?? 0;
    final isMatch = count == expected;
    final displayName = serviceType.replaceFirst(RegExp(r' · \d+$'), '');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _hasMismatch
              ? AppColors.amber.withOpacity(0.4)
              : AppColors.green.withOpacity(0.4),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Expected: $expected',
                  style: TextStyle(
                    color: isMatch ? AppColors.green : AppColors.amber,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: count > 0
                      ? () => setState(() => _counts[serviceType] = count - 1)
                      : null,
                  icon: const Icon(Icons.remove),
                  color: AppColors.primary,
                  disabledColor: AppColors.textSecondary.withOpacity(0.3),
                  iconSize: 22,
                ),
                Container(
                  width: 50,
                  alignment: Alignment.center,
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: _hasMismatch ? AppColors.amber : AppColors.green,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      setState(() => _counts[serviceType] = count + 1),
                  icon: const Icon(Icons.add),
                  color: AppColors.primary,
                  iconSize: 22,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTotalRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _hasMismatch
            ? AppColors.amber.withOpacity(0.1)
            : AppColors.green.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _hasMismatch
              ? AppColors.amber.withOpacity(0.4)
              : AppColors.green.withOpacity(0.4),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Total Count',
            style: TextStyle(
              color: _hasMismatch ? AppColors.amber : AppColors.green,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          Row(
            children: [
              if (_hasMismatch) ...[
                Text(
                  '$_expectedTotal',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 16,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.arrow_forward,
                  color: AppColors.amber,
                  size: 16,
                ),
                const SizedBox(width: 8),
              ],
              Text(
                '$_actualTotal',
                style: TextStyle(
                  color: _hasMismatch ? AppColors.amber : AppColors.green,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMismatchWarning() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.amber.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.amber,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Count Mismatch',
                  style: TextStyle(
                    color: AppColors.amber,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'One or more received quantities differ from the customer list. Please add a note explaining the difference.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotesField() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: TextField(
        controller: _notesController,
        maxLines: 3,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Explain why the count is different...',
          hintStyle: TextStyle(
            color: AppColors.textSecondary.withOpacity(0.6),
            fontSize: 14,
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.all(16),
        ),
      ),
    );
  }

  Widget _buildConfirmButton() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _isSubmitting || _actualTotal == 0
                ? null
                : _confirmPickup,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : const Text(
                    'Confirm Items & Continue',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmPickup() async {
    if (_counts.values.fold<int>(0, (total, count) => total + count) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add the items collected before continuing.')),
      );
      return;
    }
    if (_hasMismatch && _notesController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add a note explaining the item difference.'),
          backgroundColor: AppColors.amber,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      if (_existingItems.isNotEmpty) {
        final items = _existingItems.entries
            .where((entry) => (_counts[entry.key] ?? 0) > 0)
            .map(
              (entry) => {
                'serviceId': entry.value.serviceId,
                'garmentTypeId': entry.value.garmentTypeId,
                if (entry.value.serviceTreatmentId != null)
                  'serviceTreatmentId': entry.value.serviceTreatmentId,
                'quantity': _counts[entry.key],
                if (entry.value.careLevelCode != null)
                  'careLevel': entry.value.careLevelCode,
              },
            )
            .toList();
        await ref
            .read(riderRepositoryProvider)
            .submitItems(widget.assignmentId, items);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              apiErrorMessage(e, fallback: 'Failed to save verified items')),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);
    _goToNextAfterCount(
      _actualTotal,
      notes: _hasMismatch ? _notesController.text.trim() : null,
    );
  }
}

class _BuilderItem {
  final String serviceId;
  final String garmentTypeId;
  final String serviceName;
  final String garmentName;
  final String? serviceTreatmentId;
  final String? treatmentName;
  final double pricePerPiece;
  // Level the line was booked at (null for new lines / no levels).
  final String? careLevelCode;

  const _BuilderItem({
    required this.serviceId,
    required this.garmentTypeId,
    required this.serviceName,
    required this.garmentName,
    this.serviceTreatmentId,
    this.treatmentName,
    required this.pricePerPiece,
    this.careLevelCode,
  });
}
