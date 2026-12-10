// Walk-in / counter order — the operator creates an order at the shop for a
// customer who dropped items directly (may have no app/account). Skips pickup;
// the backend creates it already "received at facility".

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';

class CounterOrderScreen extends ConsumerStatefulWidget {
  const CounterOrderScreen({super.key});

  @override
  ConsumerState<CounterOrderScreen> createState() => _CounterOrderScreenState();
}

class _CounterOrderScreenState extends ConsumerState<CounterOrderScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _notes = TextEditingController();

  Future<List<Map<String, dynamic>>>? _servicesFuture;
  // key "serviceId|garmentTypeId" -> qty
  final Map<String, int> _qty = {};
  // key -> {name, price}
  final Map<String, ({String label, double price})> _meta = {};

  String _returnMethod = 'collection'; // 'collection' | 'delivery'
  bool _paidNow = false;
  String _payMethod = 'cash'; // 'cash' | 'upi'
  bool _submitting = false;

  // Care level for services that have levels (ironing today). Defaults to
  // the catalogue's default level; names and prices come from the API.
  CareCatalog _catalog = const CareCatalog({});
  List<Map<String, dynamic>>? _catalogSource;
  String? _level;

  void _syncCatalog(List<Map<String, dynamic>> services) {
    if (identical(services, _catalogSource)) return;
    _catalogSource = services;
    _catalog = CareCatalog.fromServices(services);
    _level ??= _catalog.levelledService?.defaultLevel?.code;
  }

  CareLine _line(String key, int qty) {
    final parts = key.split('|');
    final sid = parts[0];
    final gid = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
    return CareLine(
      serviceId: sid,
      garmentTypeId: gid,
      quantity: qty,
      levelCode: _catalog.serviceHasLevels(sid) ? _level : null,
      fallbackPrice: _meta[key]?.price ?? 0,
    );
  }

  bool get _hasLevelledLines =>
      _qty.keys.any((k) => _catalog.serviceHasLevels(k.split('|')[0]));

  @override
  void initState() {
    super.initState();
    _servicesFuture = ref.read(riderRepositoryProvider).getServices();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _line1, _line2, _city, _pincode, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _total =>
      careTotal(_catalog, _qty.entries.map((e) => _line(e.key, e.value)));

  int get _itemCount => _qty.values.fold(0, (s, q) => s + q);

  void _bump(String key, String label, double price, int delta) {
    setState(() {
      _meta[key] = (label: label, price: price);
      final next = (_qty[key] ?? 0) + delta;
      if (next <= 0) {
        _qty.remove(key);
      } else {
        _qty[key] = next;
      }
    });
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final phone = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (name.length < 2) return _err('Enter the customer name.');
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone))
      return _err('Enter a valid 10-digit mobile number.');
    if (_itemCount == 0) return _err('Add at least one item.');
    if (_returnMethod == 'delivery' &&
        (_line1.text.trim().isEmpty || _pincode.text.trim().isEmpty)) {
      return _err('Enter the delivery address (line 1 + pincode).');
    }

    final items = _qty.entries.map((e) {
      final line = _line(e.key, e.value);
      final item = careItemPayload(
        catalog: _catalog,
        serviceId: line.serviceId,
        garmentTypeId: line.garmentTypeId,
        quantity: e.value,
        levelCode: line.levelCode,
      );
      if (line.garmentTypeId == null) item.remove('garmentTypeId');
      return item;
    }).toList();

    final payload = <String, dynamic>{
      'customerName': name,
      'customerPhone': phone,
      'items': items,
      if (_hasLevelledLines && _level != null) 'careLevel': _level,
      'returnMethod': _returnMethod,
      'paidNow': _paidNow,
      if (_paidNow) 'paymentMethod': _payMethod,
      if (_returnMethod == 'delivery')
        'deliveryAddress': {
          'addressLine1': _line1.text.trim(),
          'addressLine2': _line2.text.trim().isEmpty
              ? null
              : _line2.text.trim(),
          'city': _city.text.trim(),
          'pincode': _pincode.text.trim(),
        },
      if (_notes.text.trim().isNotEmpty)
        'specialInstructions': _notes.text.trim(),
    };

    setState(() => _submitting = true);
    try {
      final order = await ref
          .read(riderRepositoryProvider)
          .createCounterOrder(payload);
      final orderNo = order['orderNumber'] as String? ?? '';
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: AppColors.surface,
          icon: Icon(
            Icons.check_circle_rounded,
            color: AppColors.green,
            size: 48,
          ),
          title: Text(
            'Order $orderNo created',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
          ),
          content: Text(
            'Send $name the confirmation on WhatsApp — the message is ready, '
            'just tap send.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                context.pop();
              },
              child: Text(
                'Done',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => _sendWhatsApp(orderNo, name, phone),
              icon: const Icon(Icons.chat_rounded, size: 18),
              label: const Text('Send on WhatsApp'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _err('Could not create order. $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Auto-generates the customer's confirmation message. The operator just taps
  /// send inside WhatsApp — nothing to type.
  String _whatsAppMessage(String orderNo, String name) {
    final items = _qty.entries.map((e) {
      final level = _line(e.key, e.value).levelCode;
      final levelName = level == null
          ? null
          : _catalog[e.key.split('|')[0]]?.level(level)?.name;
      return '- ${e.value}× ${_meta[e.key]?.label ?? 'Item'}'
          '${levelName == null ? '' : ' ($levelName)'}';
    }).join('\n');
    final total = '₹${_total.toStringAsFixed(0)}';
    final payLine = _paidNow
        ? 'Payment: Paid at counter ✅'
        : 'Payment: $total (pay on ${_returnMethod == 'delivery' ? 'delivery' : 'collection'})';
    final returnLine = _returnMethod == 'delivery'
        ? "We'll deliver your items once they're ready."
        : 'Please collect your items from our shop once they\'re ready.';
    return 'Hi $name! 👕\n\n'
        'Your Pezvo order $orderNo is confirmed.\n\n'
        'Items:\n$items\n\n'
        'Total: $total\n'
        '$payLine\n\n'
        '$returnLine\n\n'
        'Track it anytime — install the Pezvo app and log in with this number.';
  }

  Future<void> _sendWhatsApp(String orderNo, String name, String phone) async {
    final msg = _whatsAppMessage(orderNo, name);
    // wa.me opens a chat TO the customer's number from the operator's own
    // WhatsApp, with the message pre-filled — operator only taps send.
    final uri = Uri.parse(
      'https://wa.me/91$phone?text=${Uri.encodeComponent(msg)}',
    );
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _err('Could not open WhatsApp.');
      }
    } catch (_) {
      _err('Could not open WhatsApp.');
    }
  }

  void _err(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          'Counter order',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        iconTheme: IconThemeData(color: AppColors.textPrimary),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionLabel('CUSTOMER'),
                  _field(_name, 'Name', TextInputType.name),
                  _field(
                    _phone,
                    'Phone (10-digit)',
                    TextInputType.phone,
                    prefix: '+91 ',
                    formatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _sectionLabel('ITEMS'),
                  _itemsPicker(),
                  const SizedBox(height: 20),
                  _sectionLabel('RETURN'),
                  _toggle2(
                    'Shop collection',
                    'collection',
                    'Home delivery',
                    'delivery',
                    _returnMethod,
                    (v) => setState(() => _returnMethod = v),
                  ),
                  if (_returnMethod == 'delivery') ...[
                    const SizedBox(height: 10),
                    _field(
                      _line1,
                      'Address line 1',
                      TextInputType.streetAddress,
                    ),
                    _field(
                      _line2,
                      'Address line 2 (optional)',
                      TextInputType.streetAddress,
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _field(_city, 'City', TextInputType.text),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _field(
                            _pincode,
                            'Pincode',
                            TextInputType.number,
                            formatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  _sectionLabel('PAYMENT'),
                  _toggle2(
                    'Pay now',
                    'now',
                    'Pay on return',
                    'later',
                    _paidNow ? 'now' : 'later',
                    (v) => setState(() => _paidNow = v == 'now'),
                  ),
                  if (_paidNow) ...[
                    const SizedBox(height: 10),
                    _toggle2(
                      'Cash',
                      'cash',
                      'UPI',
                      'upi',
                      _payMethod,
                      (v) => setState(() => _payMethod = v),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _field(
                    _notes,
                    'Special instructions (optional)',
                    TextInputType.text,
                  ),
                  const SizedBox(height: 90),
                ],
              ),
            ),
          ),
          _bottomBar(),
        ],
      ),
    );
  }

  Widget _sectionLabel(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      t,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w700,
        color: AppColors.textHint,
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String hint,
    TextInputType type, {
    String? prefix,
    List<TextInputFormatter>? formatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: type,
        inputFormatters: formatters,
        style: TextStyle(color: AppColors.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          prefixText: prefix,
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
        ),
      ),
    );
  }

  Widget _toggle2(
    String aLabel,
    String aVal,
    String bLabel,
    String bVal,
    String current,
    ValueChanged<String> onTap,
  ) {
    Widget seg(String label, String val) {
      final on = current == val;
      return Expanded(
        child: GestureDetector(
          onTap: () => onTap(val),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.primary : AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: on ? AppColors.primary : AppColors.border,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: on ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        seg(aLabel, aVal),
        const SizedBox(width: 10),
        seg(bLabel, bVal),
      ],
    );
  }

  Widget _itemsPicker() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _servicesFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          );
        }
        if (snap.hasError || snap.data == null) {
          return Text(
            'Could not load services.',
            style: TextStyle(color: AppColors.textSecondary),
          );
        }
        final services = snap.data!;
        _syncCatalog(services);
        return Column(
          children: services.map((s) {
            final sid = s['id'] as String;
            final sname = s['name'] as String? ?? 'Service';
            final basePrice = (s['pricePerPiece'] as num?)?.toDouble() ?? 0;
            final garments = (s['garmentTypes'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>();
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sname,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_catalog.serviceHasLevels(sid)) ...[
                    CareLevelSelector(
                      levels: _catalog[sid]!.levels,
                      selected: _level,
                      onChanged: (code) => setState(() => _level = code),
                    ),
                    const SizedBox(height: 6),
                  ],
                  ...(garments.isEmpty
                      ? [_garmentRow('$sid|', sname, basePrice)]
                      : garments.map((g) {
                          final gid = g['id'] as String;
                          final gname = g['name'] as String? ?? sname;
                          final price =
                              (g['priceOverride'] as num?)?.toDouble() ??
                              basePrice;
                          return _garmentRow('$sid|$gid', gname, price);
                        })),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _garmentRow(String key, String label, double price) {
    final q = _qty[key] ?? 0;
    // Shown at the chosen level for levelled services; [price] (plain) is
    // what's stored and used when there's no level.
    final shown = careUnitPrice(
      _catalog,
      CareLine(
        serviceId: key.split('|')[0],
        garmentTypeId: key.split('|').length > 1 && key.split('|')[1].isNotEmpty
            ? key.split('|')[1]
            : null,
        quantity: 1,
        levelCode: _catalog.serviceHasLevels(key.split('|')[0]) ? _level : null,
        fallbackPrice: price,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
            ),
          ),
          Text(
            '₹${shown.toStringAsFixed(0)}',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          const SizedBox(width: 12),
          _stepBtn(
            Icons.remove,
            q > 0 ? () => _bump(key, label, price, -1) : null,
          ),
          SizedBox(
            width: 28,
            child: Text(
              '$q',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          _stepBtn(Icons.add, () => _bump(key, label, price, 1)),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: onTap == null
              ? AppColors.surface
              : AppColors.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Icon(
          icon,
          size: 16,
          color: onTap == null ? AppColors.textHint : AppColors.primary,
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$_itemCount item${_itemCount == 1 ? '' : 's'}',
                style: TextStyle(fontSize: 11, color: AppColors.textHint),
              ),
              Text(
                '₹${_total.toStringAsFixed(0)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: ElevatedButton(
              onPressed: _submitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _submitting ? 'Creating…' : 'Create order',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
