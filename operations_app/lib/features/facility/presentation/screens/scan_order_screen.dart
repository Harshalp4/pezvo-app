import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/order_extras.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/facility/presentation/widgets/shop_action_sheet.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_detail_model.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';

class ScanOrderScreen extends ConsumerStatefulWidget {
  const ScanOrderScreen({super.key});

  @override
  ConsumerState<ScanOrderScreen> createState() => _ScanOrderScreenState();
}

class _ScanOrderScreenState extends ConsumerState<ScanOrderScreen> {
  final _codeController = TextEditingController();
  final _codeFocus = FocusNode();
  bool _isSearching = false;
  FacilityOrderDetailModel? _scannedOrder;
  PieceModel? _scannedPiece;
  String? _errorMessage;

  @override
  void dispose() {
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  // Order numbers: "PZV-…" (any case) or a plain digits pattern such as
  // "20261208-0001". Anything else is treated as a garment tag / QR payload.
  static final _orderLike = RegExp(
    r'^(PZV-.+|\d[\d-]{3,})$',
    caseSensitive: false,
  );

  static bool _looksLikeOrderNumber(String code) => _orderLike.hasMatch(code);

  /// Typed / submitted entry (button, keyboard search action, or a hardware
  /// scanner typing into the focused field and pressing Enter).
  Future<void> _find() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _errorMessage = 'Enter an order number or tag code.');
      return;
    }
    FocusScope.of(context).unfocus();
    await _resolve(code);
  }

  /// Camera or keyboard-mode scanner (when the field is not focused).
  Future<void> _onScanned(String code) => _resolve(code.trim());

  /// Auto-detect: order numbers go to the facility order lookup, everything
  /// else to the garment tag lookup. A scan never changes anything by itself.
  Future<void> _resolve(String code) async {
    if (code.isEmpty || _isSearching) return;
    if (_looksLikeOrderNumber(code)) {
      final orderNumber = code.toUpperCase();
      _codeController.text = orderNumber;
      await _searchOrder(orderNumber);
    } else {
      await _lookupTag(code);
    }
  }

  /// Garment tag lookup: a garment opens its detail, an order QR loads the
  /// order card.
  Future<void> _lookupTag(String code) async {
    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _scannedOrder = null;
      _scannedPiece = null;
    });
    try {
      final r = await ref.read(garmentRepositoryProvider).scan(code);
      if (!mounted) return;
      switch (r.kind) {
        case 'piece':
          await _openPiece(r.piece!);
        case 'order':
          final orderNumber = (r.orderNumber ?? code).toUpperCase();
          _codeController.text = orderNumber;
          setState(() => _isSearching = false);
          await _searchOrder(orderNumber);
        default:
          setState(() {
            _isSearching = false;
            _errorMessage = r.message;
          });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _errorMessage = apiErrorMessage(
          e,
          fallback: 'Lookup failed. Try again.',
        );
      });
    }
  }

  /// A garment tag: still at intake → its order's tag screen (print / scan
  /// to check). Otherwise → its order with the next step ready, plus a card
  /// for the garment itself.
  Future<void> _openPiece(PieceModel piece) async {
    if (piece.stage == 'Registered' && !piece.isVoided) {
      setState(() => _isSearching = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${piece.pieceCode} · #${piece.orderNumber}: finish tagging this order.',
          ),
        ),
      );
      await context.push('/facility/order/${piece.orderId}/garments');
      return;
    }
    _codeController.text = piece.orderNumber;
    await _searchOrder(piece.orderNumber, piece: piece);
  }

  Future<void> _searchOrder(String orderNumber, {PieceModel? piece}) async {
    if (orderNumber.isEmpty) return;
    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _scannedOrder = null;
      _scannedPiece = piece;
    });

    try {
      final repository = ref.read(facilityRepositoryProvider);
      final order = await repository.scanOrder(orderNumber);
      if (!mounted) return;
      setState(() {
        _scannedOrder = order;
        _isSearching = false;
      });
      // Scan → next step: open the order with its next action ready.
      await _openNextStep(order);
    } catch (e) {
      if (!mounted) return;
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

  void _clearField() {
    _codeController.clear();
    setState(() {
      _errorMessage = null;
      _scannedOrder = null;
      _scannedPiece = null;
    });
  }

  DateTime? _promisedBy(FacilityOrderDetailModel order) {
    final picked = order.pickedUpAt;
    if (picked == null) return null;
    final h = ref.read(turnaroundHoursProvider).valueOrNull ??
        const TurnaroundHours();
    return picked.add(
        Duration(hours: order.isExpressDelivery ? h.express : h.standard));
  }

  Future<void> _openNextStep(FacilityOrderDetailModel order) {
    return showShopActionSheet(
      context,
      ShopSheetOrder(
        id: order.id,
        orderNumber: order.orderNumber,
        customerName: order.customerName,
        wireStatus: order.status,
        // Staff are holding the scanned bag, so treat it as at the shop.
        handedOver: true,
        garmentTrackingEnabled: order.garmentTrackingEnabled,
        garmentCount: order.garmentCount,
        promisedBy: _promisedBy(order),
      ),
    );
  }

  String _statusLabel(String status) => shopStatusLabel(status);

  OutlineInputBorder _border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    // Warm the turnaround hours so the next-step sheet can show "due by".
    ref.watch(turnaroundHoursProvider);
    return Scaffold(
      backgroundColor: PezvoTokens.bg,
      appBar: AppBar(
        backgroundColor: PezvoTokens.surface,
        foregroundColor: PezvoTokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        // Scan is a bottom-nav tab, not a pushed page: no back arrow.
        automaticallyImplyLeading: false,
        title: const Text(
          'Scan',
          style: TextStyle(
            color: PezvoTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: PezvoTokens.border),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            CodeScannerView(
              hint: 'Point at a garment tag or order QR',
              height: 240,
              showTypedEntry: false,
              onCode: _onScanned,
            ),
            const SizedBox(height: 20),
            _buildCodeField(),
            const SizedBox(height: 12),
            _buildFindButton(),
            const SizedBox(height: 14),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.verified_user_outlined,
                    size: 18,
                    color: PezvoTokens.textSecondary,
                  ),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Scan an order or a garment tag to see its next step. A handheld scanner works too. Nothing changes until you tap the button and confirm.',
                    style: TextStyle(
                      color: PezvoTokens.textSecondary,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            if (_scannedPiece != null) ...[
              const SizedBox(height: 20),
              _buildPieceCard(_scannedPiece!),
            ],
            if (_scannedOrder != null) ...[
              const SizedBox(height: 20),
              _buildScannedOrderCard(_scannedOrder!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCodeField() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _codeController,
      builder: (context, value, _) {
        final hasText = value.text.isNotEmpty;
        return TextField(
          controller: _codeController,
          focusNode: _codeFocus,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          enableSuggestions: false,
          maxLines: 1,
          style: const TextStyle(
            color: PezvoTokens.textPrimary,
            fontSize: 16,
            letterSpacing: 0.5,
          ),
          cursorColor: PezvoTokens.primary,
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          onSubmitted: (_) => _find(),
          decoration: InputDecoration(
            labelText: 'Order number or tag code',
            labelStyle: const TextStyle(
              color: PezvoTokens.textSecondary,
              fontSize: 15,
            ),
            floatingLabelStyle: const TextStyle(
              color: PezvoTokens.primary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            helperText: 'e.g. PZV-20261208-0001',
            helperStyle: const TextStyle(
              color: PezvoTokens.textSecondary,
              fontSize: 14,
            ),
            errorText: _errorMessage,
            errorMaxLines: 3,
            errorStyle: const TextStyle(color: PezvoTokens.red, fontSize: 14),
            prefixIcon: const Icon(
              Icons.search,
              color: PezvoTokens.textSecondary,
            ),
            suffixIcon: hasText
                ? IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    color: PezvoTokens.textSecondary,
                    onPressed: _clearField,
                  )
                : IconButton(
                    tooltip: 'Use camera',
                    icon: const Icon(Icons.qr_code_scanner),
                    color: PezvoTokens.primary,
                    // Hide the keyboard so the camera preview is in view.
                    onPressed: () => FocusScope.of(context).unfocus(),
                  ),
            filled: true,
            fillColor: PezvoTokens.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 16,
            ),
            border: _border(PezvoTokens.border),
            enabledBorder: _border(PezvoTokens.border),
            focusedBorder: _border(PezvoTokens.primary, 2),
            errorBorder: _border(PezvoTokens.red),
            focusedErrorBorder: _border(PezvoTokens.red, 2),
          ),
        );
      },
    );
  }

  Widget _buildFindButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: _isSearching ? null : _find,
        style: FilledButton.styleFrom(
          backgroundColor: PezvoTokens.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: PezvoTokens.primary.withValues(alpha: 0.7),
          disabledForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isSearching)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(Icons.search, size: 20),
              const SizedBox(width: 8),
              Text(
                _isSearching ? 'Finding…' : 'Find',
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScannedOrderCard(FacilityOrderDetailModel order) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PezvoTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PezvoTokens.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: PezvoTokens.green,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Text(
                'Order Found',
                style: TextStyle(
                  color: PezvoTokens.green,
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
            _detailRow(
              'Sending',
              OrderNotes.parse(order.specialInstructions).sending.join(', '),
            ),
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
                color: PezvoTokens.amber.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 14,
                    color: PezvoTokens.amber,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      OrderNotes.parse(order.specialInstructions).note!,
                      style: const TextStyle(
                        color: PezvoTokens.amber,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final action = shopNextAction(order.status);
            return SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: () => _openNextStep(order),
                icon: Icon(
                    action.hasAction ? action.icon : Icons.open_in_new,
                    size: 20),
                label: Text(
                  action.hasAction
                      ? 'Next step: ${action.label}'
                      : 'Open order',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      action.hasAction ? action.color : PezvoTokens.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPieceCard(PieceModel p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PezvoTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PezvoTokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.checkroom_outlined, color: PezvoTokens.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${p.pieceCode} · ${[p.title, if (p.colour != null) p.colour!].join(', ')}',
                  style: const TextStyle(
                    color: PezvoTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            p.isVoided
                ? 'This tag was voided.'
                : 'Now: ${stageLabel(p.stage)}${p.location == null ? '' : ' · ${p.location}'}',
            style: const TextStyle(
              color: PezvoTokens.textSecondary,
              fontSize: 14,
            ),
          ),
          if (p.isOnHold) ...[
            const SizedBox(height: 4),
            Text(
              'On hold: ${p.holdReason ?? 'see details'}',
              style: const TextStyle(color: PezvoTokens.red, fontSize: 14),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () => context.push('/facility/garment/${p.id}'),
              icon: const Icon(Icons.history, size: 20),
              label: const Text('Garment details & history'),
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
              style: TextStyle(color: PezvoTokens.textSecondary, fontSize: 14),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: PezvoTokens.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
