// Facility (shop) orders screen.
//
// Light-only, minimal layout: header with today's date, four stat tiles,
// a three-way segmented control (Incoming / In shop / Done), a compact date
// filter, search, and the order list. Incoming shows orders heading to the
// shop so staff can see what's coming before a rider drops it off.
//
// Data flow (facilityOrdersProvider, facilityStatsProvider, SignalR refresh)
// is unchanged; only the visual layer and the extra "incoming" tab are new.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_operations/core/services/signalr_service.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';

// Tab keys used by the API (`status=` query param).
const _kIncoming = 'incoming';
const _kActive = 'active';
const _kCompleted = 'completed';

class FacilityDashboardScreen extends ConsumerStatefulWidget {
  const FacilityDashboardScreen({super.key});

  @override
  ConsumerState<FacilityDashboardScreen> createState() =>
      _FacilityDashboardScreenState();
}

class _FacilityDashboardScreenState
    extends ConsumerState<FacilityDashboardScreen> {
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _connectSignalR();
  }

  Future<void> _connectSignalR() async {
    final token = await AuthTokenStorage.read();
    if (token == null || token.isEmpty) return;
    final signalR = ref.read(signalRServiceProvider);
    await signalR.connect(token);
    signalR.onNotification(_onSignalRNotification);
  }

  void _onSignalRNotification(Map<String, dynamic> notification) {
    // Refresh orders + stats on any push, including OrderUpdated (cancel /
    // reschedule / delivery transitions).
    ref.read(facilityOrdersProvider.notifier).loadOrders();
    ref.invalidate(facilityStatsProvider);
    if (!mounted) return;
    // OrderUpdated is a silent refresh signal — don't toast for it.
    if (notification['_event'] == 'OrderUpdated') return;
    final title = notification['title'] as String? ??
        notification['Title'] as String? ??
        'New notification';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(title),
        backgroundColor: PezvoTokens.primary,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    ref.read(signalRServiceProvider).removeListener(_onSignalRNotification);
    super.dispose();
  }

  FacilityOrdersNotifier get _notifier =>
      ref.read(facilityOrdersProvider.notifier);

  Future<void> _refresh() async {
    ref.invalidate(facilityStatsProvider);
    await _notifier.loadOrders();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(facilityOrdersProvider);

    return Scaffold(
      backgroundColor: PezvoTokens.bg,
      appBar: AppBar(
        backgroundColor: PezvoTokens.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Shop orders',
              style: TextStyle(
                color: PezvoTokens.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              DateFormat('EEEE, d MMM').format(DateTime.now()),
              style: const TextStyle(
                color: PezvoTokens.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        shape: const Border(
          bottom: BorderSide(color: PezvoTokens.border, width: 1),
        ),
      ),
      body: PhoneColumn(
        background: PezvoTokens.bg,
        child: RefreshIndicator(
          color: PezvoTokens.primary,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              _statsRow(),
              const SizedBox(height: 16),
              _segmentedTabs(state),
              const SizedBox(height: 16),
              _dateFilter(state),
              const SizedBox(height: 8),
              _searchField(),
              const SizedBox(height: 16),
              ..._body(state),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(FacilityOrdersState state) {
    if (state.isLoading && state.orders.isEmpty) {
      return const [_CardSkeleton(), _CardSkeleton(), _CardSkeleton()];
    }
    if (state.error != null && state.orders.isEmpty) {
      return [_errorState(state.error!)];
    }
    return [
      if (state.error != null) _staleBanner(),
      ..._orderList(state),
    ];
  }

  // ── Stats ─────────────────────────────────────────────────────────────────

  Widget _statsRow() {
    final stats = ref.watch(facilityStatsProvider).valueOrNull;
    String v(int? n) => n == null ? '–' : '$n';
    return Row(
      children: [
        Expanded(
          child: _StatTile(
            label: 'At shop',
            value: v(stats?.atFacility),
            color: PezvoTokens.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            label: 'Washing',
            value: v(stats?.washing),
            color: PezvoTokens.blue,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            label: 'Ironing',
            value: v(stats?.ironing),
            color: PezvoTokens.amber,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            label: 'Ready',
            value: v(stats?.ready),
            color: PezvoTokens.green,
          ),
        ),
      ],
    );
  }

  // ── Segmented control ─────────────────────────────────────────────────────

  Widget _segmentedTabs(FacilityOrdersState state) {
    Widget segment(String key, String label) {
      final selected = state.statusFilter == key;
      final count = state.counts[key];
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? PezvoTokens.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _notifier.setStatusFilter(key),
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : PezvoTokens.textSecondary,
                        ),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: selected
                              ? Colors.white.withValues(alpha: .22)
                              : PezvoTokens.bg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : PezvoTokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PezvoTokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PezvoTokens.border),
      ),
      child: Row(
        children: [
          segment(_kIncoming, 'Incoming'),
          const SizedBox(width: 4),
          segment(_kActive, 'In shop'),
          const SizedBox(width: 4),
          segment(_kCompleted, 'Done'),
        ],
      ),
    );
  }

  // ── Date filter ───────────────────────────────────────────────────────────

  String get _todayKey => DateFormat('yyyy-MM-dd').format(DateTime.now());

  String _dateFilterLabel(String date) {
    if (date == _todayKey) return 'Today';
    final parsed = DateTime.tryParse(date);
    return parsed == null ? date : DateFormat('d MMM').format(parsed);
  }

  Widget _dateFilter(FacilityOrdersState state) {
    final date = state.dateFilter;
    final isAll = date == null;
    final isToday = date == _todayKey;
    final isPicked = date != null && !isToday;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FilterPill(
              label: 'All dates',
              selected: isAll,
              onTap: () => _notifier.setDateFilter(null),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              label: 'Today',
              selected: isToday,
              onTap: () => _notifier.setDateFilter(_todayKey),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              label: isPicked ? _dateFilterLabel(date) : 'Pick date',
              icon: Icons.calendar_today_outlined,
              selected: isPicked,
              onTap: () => _pickDate(date),
            ),
          ],
        ),
        if (!isAll) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              color: PezvoTokens.primary.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: PezvoTokens.primary.withValues(alpha: .25),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.filter_alt_outlined,
                    size: 18, color: PezvoTokens.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Showing ${_dateFilterLabel(date)} only',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: PezvoTokens.primary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _notifier.setDateFilter(null),
                  style: TextButton.styleFrom(
                    foregroundColor: PezvoTokens.primary,
                    minimumSize: const Size(44, 44),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Clear'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickDate(String? current) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = today.subtract(const Duration(days: 60));
    // Incoming orders can be booked for future pickup dates.
    final last = today.add(const Duration(days: 30));
    var initial =
        (current != null ? DateTime.tryParse(current) : null) ?? today;
    if (initial.isBefore(first) || initial.isAfter(last)) initial = today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) {
      _notifier.setDateFilter(DateFormat('yyyy-MM-dd').format(picked));
    }
  }

  // ── Search ────────────────────────────────────────────────────────────────

  Widget _searchField() {
    OutlineInputBorder outline(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );
    return TextField(
      controller: _searchController,
      style: const TextStyle(fontSize: 15, color: PezvoTokens.textPrimary),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        filled: true,
        fillColor: PezvoTokens.surface,
        hintText: 'Search order number or customer',
        hintStyle: const TextStyle(fontSize: 15, color: PezvoTokens.textHint),
        prefixIcon: const Icon(Icons.search,
            color: PezvoTokens.textSecondary, size: 20),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close,
                    size: 20, color: PezvoTokens.textSecondary),
                onPressed: _clearSearch,
              )
            : null,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: outline(PezvoTokens.border),
        enabledBorder: outline(PezvoTokens.border),
        focusedBorder: outline(PezvoTokens.primary, 1.5),
      ),
      onChanged: (v) => setState(() => _searchQuery = v.trim()),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  // ── List ──────────────────────────────────────────────────────────────────

  List<Widget> _orderList(FacilityOrdersState state) {
    final isIncoming = state.statusFilter == _kIncoming;
    var filtered = List<FacilityOrderModel>.of(state.orders);
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = filtered
          .where((o) =>
              o.orderNumber.toLowerCase().contains(q) ||
              o.customerName.toLowerCase().contains(q))
          .toList();
    }

    if (isIncoming) {
      // Soonest pickup first; unscheduled orders last.
      filtered.sort((a, b) {
        final ak = '${a.pickupDate ?? '9999-99-99'} ${a.pickupSlot ?? ''}';
        final bk = '${b.pickupDate ?? '9999-99-99'} ${b.pickupSlot ?? ''}';
        return ak.compareTo(bk);
      });
    } else {
      // Oldest status change first — the order that's waited longest.
      final now = DateTime.now();
      filtered.sort((a, b) =>
          (a.statusUpdatedAt ?? now).compareTo(b.statusUpdatedAt ?? now));
    }

    if (filtered.isEmpty) {
      return [
        _searchQuery.isNotEmpty
            ? _EmptyState(
                icon: Icons.search_off,
                title: 'No matches for "$_searchQuery"',
                message: 'Check the order number or customer name.',
                actionLabel: 'Clear search',
                actionIcon: Icons.close,
                onAction: _clearSearch,
              )
            : _emptyForTab(state),
      ];
    }

    return [
      for (final o in filtered)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: isIncoming ? _incomingCard(o) : _shopCard(o),
        ),
    ];
  }

  Widget _emptyForTab(FacilityOrdersState state) {
    final date = state.dateFilter;
    if (date != null) {
      final label = _dateFilterLabel(date);
      final title = switch (state.statusFilter) {
        _kIncoming => 'No orders on the way for $label',
        _kCompleted => 'Nothing sent out for $label',
        _ => 'Nothing in the shop for $label',
      };
      return _EmptyState(
        icon: Icons.event_busy_outlined,
        title: title,
        message: 'A date filter is on. Other days may have orders.',
        actionLabel: 'Show all dates',
        onAction: () => _notifier.setDateFilter(null),
      );
    }
    switch (state.statusFilter) {
      case _kIncoming:
        return const _EmptyState(
          icon: Icons.local_shipping_outlined,
          title: 'No orders on the way',
          message: 'New bookings show here until a rider brings them in.',
        );
      case _kCompleted:
        return const _EmptyState(
          icon: Icons.task_alt,
          title: 'Nothing sent out yet',
          message: 'Orders handed to a rider for delivery show here.',
        );
      default:
        return _EmptyState(
          icon: Icons.storefront_outlined,
          title: 'Nothing in the shop right now',
          message: 'Orders appear here after a rider drops them off. '
              'Check Incoming to see what\'s coming.',
          actionLabel: 'See incoming',
          onAction: () => _notifier.setStatusFilter(_kIncoming),
        );
    }
  }

  Widget _errorState(String msg) => _EmptyState(
        icon: Icons.cloud_off_outlined,
        iconColor: PezvoTokens.red,
        title: 'Couldn\'t load orders',
        message: msg,
        actionLabel: 'Retry',
        actionIcon: Icons.refresh,
        onAction: () => _notifier.loadOrders(),
      );

  Widget _staleBanner() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            color: PezvoTokens.red.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(8),
            border:
                Border.all(color: PezvoTokens.red.withValues(alpha: .25)),
          ),
          child: Row(
            children: [
              const Icon(Icons.error_outline,
                  size: 18, color: PezvoTokens.red),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Couldn\'t refresh. Showing the last list.',
                  style: TextStyle(fontSize: 14, color: PezvoTokens.red),
                ),
              ),
              TextButton(
                onPressed: () => _notifier.loadOrders(),
                style: TextButton.styleFrom(
                  foregroundColor: PezvoTokens.red,
                  minimumSize: const Size(44, 44),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );

  // ── Incoming card ─────────────────────────────────────────────────────────

  (String, Color) _incomingStatus(String status) {
    switch (status) {
      case 'RiderAssigned':
        return ('Rider assigned', PezvoTokens.blue);
      case 'PickedUp':
        return ('On the way', PezvoTokens.purple);
      case 'Pending':
      case 'Confirmed':
        return ('Waiting for rider', PezvoTokens.amber);
      default:
        return (_humanize(status), PezvoTokens.textSecondary);
    }
  }

  String _pickupLabel(FacilityOrderModel o) {
    final date = o.pickupDateTime;
    final slot = o.pickupSlot?.replaceAll('-', '–');
    String? day;
    if (date != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final d = DateTime(date.year, date.month, date.day);
      day = switch (d.difference(today).inDays) {
        0 => 'Today',
        1 => 'Tomorrow',
        -1 => 'Yesterday',
        _ => DateFormat('d MMM').format(d),
      };
    }
    if (day != null && slot != null) return '$day, $slot';
    return day ?? slot ?? 'No slot';
  }

  /// Pickup date already passed and the rider hasn't collected it yet.
  bool _isLate(FacilityOrderModel o) {
    final date = o.pickupDateTime;
    if (date == null || o.status == 'PickedUp') return false;
    final now = DateTime.now();
    return DateTime(date.year, date.month, date.day)
        .isBefore(DateTime(now.year, now.month, now.day));
  }

  Widget _incomingCard(FacilityOrderModel o) {
    final (label, color) = _incomingStatus(o.status);
    final hasSlot = o.pickupDate != null || o.pickupSlot != null;
    final pieces = o.garmentCount == 1 ? 'garment' : 'garments';
    return _OrderCard(
      onTap: () => context.push('/facility/order/${o.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(o, _StatusPill(label: label, color: color)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _InfoLine(
                  icon: Icons.event_outlined,
                  text: _pickupLabel(o),
                  muted: !hasSlot,
                ),
              ),
              if (_isLate(o)) const _StatusPill(label: 'Late', color: PezvoTokens.red),
            ],
          ),
          if (o.pincode != null) ...[
            const SizedBox(height: 8),
            _InfoLine(icon: Icons.place_outlined, text: o.pincode!),
          ],
          const SizedBox(height: 8),
          _InfoLine(
            icon: Icons.checkroom_outlined,
            text: o.garmentCount > 0
                ? '${o.garmentCount} $pieces'
                : 'Rider will count',
            muted: o.garmentCount == 0,
          ),
          ..._badges(o),
        ],
      ),
    );
  }

  // ── In shop / Done card ───────────────────────────────────────────────────

  (String, Color) _shopStatus(String status) {
    switch (status) {
      case 'AtFacility':
        return ('At shop', PezvoTokens.primary);
      case 'PickedUp':
        // In the shop list, PickedUp means the rider has handed it over
        // and staff still need to check it in.
        return ('Just arrived', PezvoTokens.purple);
      case 'Washing':
        return ('Washing', PezvoTokens.blue);
      case 'Ironing':
        return ('Ironing', PezvoTokens.amber);
      case 'Ready':
        return ('Ready', PezvoTokens.green);
      case 'OutForDelivery':
        return ('Out for delivery', PezvoTokens.purple);
      case 'Delivered':
        return ('Delivered', PezvoTokens.green);
      default:
        return (_humanize(status), PezvoTokens.textSecondary);
    }
  }

  String? _quickActionLabel(String status) {
    switch (status) {
      case 'AtFacility':
        return 'Start washing';
      case 'Washing':
        return 'Move to ironing';
      case 'Ironing':
        return 'Mark ready';
      default:
        return null;
    }
  }

  String _timeAgo(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Widget _shopCard(FacilityOrderModel o) {
    final (label, color) = _shopStatus(o.status);
    final action = _quickActionLabel(o.status);
    final notes = OrderNotes.parse(o.specialInstructions);
    final services = o.serviceNames.take(3).join(' · ');
    final ago = _timeAgo(o.statusUpdatedAt);
    final items = o.garmentCount == 1 ? 'item' : 'items';

    return _OrderCard(
      onTap: () => context.push('/facility/order/${o.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(o, _StatusPill(label: label, color: color)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _InfoLine(
                  icon: Icons.checkroom_outlined,
                  text: '${o.garmentCount} $items'
                      '${services.isNotEmpty ? ' · $services' : ''}',
                ),
              ),
              if (ago.isNotEmpty) ...[
                const SizedBox(width: 8),
                const Icon(Icons.schedule,
                    size: 16, color: PezvoTokens.textHint),
                const SizedBox(width: 4),
                Text(
                  ago,
                  style: const TextStyle(
                    fontSize: 13,
                    color: PezvoTokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
          if (notes.hasSending) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.local_laundry_service_outlined,
              text: 'Sending: ${notes.sending.join(', ')}',
              color: PezvoTokens.primary,
            ),
          ],
          if (notes.hasNote) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: PezvoTokens.amber.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.info_outline,
                        size: 18, color: PezvoTokens.amber),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notes.note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          ..._badges(o),
          if (action != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: () =>
                    context.push('/facility/order/${o.id}/status'),
                style: FilledButton.styleFrom(
                  backgroundColor: PezvoTokens.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: Text(action),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Shared card bits ──────────────────────────────────────────────────────

  Widget _cardHeader(FacilityOrderModel o, Widget pill) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '#${o.orderNumber}',
                  style: const TextStyle(
                    color: PezvoTokens.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  o.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PezvoTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          pill,
        ],
      );

  List<Widget> _badges(FacilityOrderModel o) {
    final badges = <Widget>[
      if (o.isUrgent)
        const _Badge(
          label: 'Urgent',
          icon: Icons.priority_high,
          color: PezvoTokens.red,
        ),
      if (o.isExpressDelivery)
        const _Badge(
          label: 'Express',
          icon: Icons.bolt,
          color: PezvoTokens.red,
        ),
      if (o.isGoldenHour)
        _Badge(
          label: o.goldenHourCoins > 0
              ? 'Golden hour · +${o.goldenHourCoins} coins'
              : 'Golden hour',
          icon: Icons.wb_sunny_outlined,
          color: PezvoTokens.amber,
        ),
    ];
    if (badges.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: badges),
    ];
  }

  String _humanize(String status) => status
      .replaceAllMapped(RegExp(r'(?<=[a-z])([A-Z])'), (m) => ' ${m[1]}')
      .trim();
}

// ── Small private widgets ───────────────────────────────────────────────────

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        decoration: BoxDecoration(
          color: PezvoTokens.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PezvoTokens.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: PezvoTokens.textSecondary,
              ),
            ),
          ],
        ),
      );
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? PezvoTokens.primary : PezvoTokens.textSecondary;
    return Expanded(
      child: Material(
        color: selected
            ? PezvoTokens.primary.withValues(alpha: .08)
            : PezvoTokens.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? PezvoTokens.primary : PezvoTokens.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const _OrderCard({required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: PezvoTokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PezvoTokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      );
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  const _StatusPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
}

class _Badge extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  const _Badge({required this.label, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: .4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
}

class _InfoLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;
  final Color? color;
  const _InfoLine({
    required this.icon,
    required this.text,
    this.muted = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textColor =
        color ?? (muted ? PezvoTokens.textHint : PezvoTokens.textPrimary);
    final iconColor =
        color ?? (muted ? PezvoTokens.textHint : PezvoTokens.textSecondary);
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              color: textColor,
              fontWeight: color != null ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.iconColor,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: PezvoTokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: PezvoTokens.border),
              ),
              child: Icon(icon,
                  size: 28, color: iconColor ?? PezvoTokens.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: PezvoTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                color: PezvoTokens.textSecondary,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: PezvoTokens.primary,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  side: const BorderSide(color: PezvoTokens.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: Icon(actionIcon ?? Icons.arrow_forward, size: 18),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      );
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: const Color(0xFFEDF3F2),
            borderRadius: BorderRadius.circular(4),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PezvoTokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PezvoTokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              bar(72, 14),
              const Spacer(),
              bar(88, 22),
            ],
          ),
          const SizedBox(height: 8),
          bar(160, 18),
          const SizedBox(height: 16),
          bar(200, 14),
          const SizedBox(height: 8),
          bar(120, 14),
        ],
      ),
    );
  }
}
