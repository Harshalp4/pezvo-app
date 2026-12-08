import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';

class ScanOrderScreen extends ConsumerStatefulWidget {
  const ScanOrderScreen({super.key});

  @override
  ConsumerState<ScanOrderScreen> createState() => _ScanOrderScreenState();
}

class _ScanOrderScreenState extends ConsumerState<ScanOrderScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _orderNumberController = TextEditingController();
  bool _isSearching = false;
  FacilityOrderDetailModel? _scannedOrder;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _orderNumberController.dispose();
    super.dispose();
  }

  // Garment tag payload or printed piece code (G-XXXXX).
  static final _tagLike = RegExp(
    r'^(pezvo:|G-?[23456789A-HJ-NP-Z]{5}$)',
    caseSensitive: false,
  );

  String? _cameraMessage;
  bool _cameraOk = false;

  /// Typed lookup: a garment opens its detail, an order number loads the
  /// order card. A scan never changes anything by itself.
  Future<void> _lookup(String code, {required bool fromCamera}) async {
    try {
      final r = await ref.read(garmentRepositoryProvider).scan(code);
      if (!mounted) return;
      switch (r.kind) {
        case 'piece':
          setState(() => _cameraMessage = null);
          context.push('/facility/garment/${r.piece!.id}');
        case 'order':
          _orderNumberController.text = r.orderNumber ?? code;
          _tabController.animateTo(0);
          await _searchOrder();
        default:
          setState(() {
            _cameraOk = false;
            _cameraMessage = r.message;
            if (!fromCamera) _errorMessage = r.message;
          });
      }
    } catch (e) {
      if (!mounted) return;
      final m = apiErrorMessage(e, fallback: 'Lookup failed. Try again.');
      setState(() {
        _cameraOk = false;
        _cameraMessage = m;
        if (!fromCamera) _errorMessage = m;
      });
    }
  }

  Future<void> _searchOrder() async {
    final orderNumber = _orderNumberController.text.trim();
    if (orderNumber.isEmpty) return;
    if (_tagLike.hasMatch(orderNumber)) {
      setState(() => _errorMessage = null);
      await _lookup(orderNumber, fromCamera: false);
      return;
    }

    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _scannedOrder = null;
    });

    try {
      final repository = ref.read(facilityRepositoryProvider);
      final order = await repository.scanOrder(orderNumber);
      setState(() {
        _scannedOrder = order;
        _isSearching = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = apiErrorMessage(
          e,
          fallback:
              'Order not found. Please check the order number and try again.',
        );
        _isSearching = false;
      });
    }
  }

  Future<void> _confirmReceipt() async {
    if (_scannedOrder == null) return;
    context.push('/facility/order/${_scannedOrder!.id}/intake');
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
        return 'Ready';
      case 'PickedUp':
        return 'Picked Up';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.popOrGo('/facility/dashboard'),
        ),
        title: Text(
          'Receive Order',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          tabs: const [
            Tab(text: 'Manual Entry'),
            Tab(text: 'Camera scan'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildManualEntryTab(), _buildQRScanTab()],
      ),
    );
  }

  Widget _buildManualEntryTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        Text(
          'Enter Order Number',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Format: PZV-YYYYMMDD-XXXX',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _orderNumberController,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  letterSpacing: 1.2,
                ),
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'PZV-20260317-0001',
                  hintStyle: TextStyle(color: AppColors.textHint),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.primary),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
                onSubmitted: (_) => _searchOrder(),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _isSearching ? null : _searchOrder,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                ),
                child: _isSearching
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Search',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
              ),
            ),
          ],
        ),

        // Error message
        if (_errorMessage != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.red.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.red.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: AppColors.red, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(color: AppColors.red, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Scanned order card
        if (_scannedOrder != null) ...[
          const SizedBox(height: 20),
          _buildScannedOrderCard(_scannedOrder!),
        ],
      ],
    );
  }

  Widget _buildScannedOrderCard(FacilityOrderDetailModel order) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: AppColors.green,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Text(
                'Order Found',
                style: TextStyle(
                  color: AppColors.green,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _detailRow('Order', order.orderNumber),
          _detailRow('Customer', order.customerName),
          _detailRow('Garments', '${order.garmentCount} items'),
          _detailRow('Status', _statusLabel(order.status)),
          if (order.hasShoeItems)
            _detailRow('Shoes', '${order.shoeItems.length} shoe item(s)'),
          if (OrderNotes.parse(order.specialInstructions).hasSending)
            _detailRow('Sending',
                OrderNotes.parse(order.specialInstructions).sending.join(', ')),
          if (order.isGoldenHour) ...[
            const SizedBox(height: 8),
            GoldenHourBadge(coins: order.goldenHourCoins),
          ],
          if (OrderNotes.parse(order.specialInstructions).hasNote) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.amber.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 14,
                    color: AppColors.amber,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      OrderNotes.parse(order.specialInstructions).note!,
                      style: const TextStyle(
                        color: AppColors.amber,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _confirmReceipt,
              icon: const Icon(Icons.fact_check_outlined, size: 20),
              label: const Text(
                'Verify Intake',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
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
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQRScanTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CodeScannerView(
          hint: 'Scan a garment tag or order QR',
          onCode: (code) => _lookup(code, fromCamera: true),
        ),
        const SizedBox(height: 12),
        if (_cameraMessage != null)
          ScanFeedback(ok: _cameraOk, message: _cameraMessage!),
        const SizedBox(height: 8),
        Text(
          'A scan only shows the garment or order. Nothing moves until you choose an action.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }
}
