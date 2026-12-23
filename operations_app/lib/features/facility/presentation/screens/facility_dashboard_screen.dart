import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';
import 'package:pezvo_operations/core/alarms/order_alarm.dart';
// Facility (shop) board.
//
// Light-only layout: four board tabs that follow the real order lifecycle
// (Incoming → Cleaning → Ready → Out for delivery) with live counts, quick
// filters (All / Due today / Late), search, and one card per order. Tapping a
// card (or its button) opens the next-step sheet: the single next action for
// that order, done with one confirm tap.
//
// Late = past the promised time: pickup time + delivery_hours_standard (48h)
// or delivery_hours_express (24h) from the public config.

import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/widgets/daily_alarm_check_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/ops_filter_bar.dart';
import 'package:pezvo_operations/core/services/signalr_service.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/facility/presentation/widgets/shop_action_sheet.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/data/tag_backfill.dart';
import 'package:pezvo_operations/features/garments/domain/missing_items.dart';

class FacilityDashboardScreen extends ConsumerStatefulWidget {
  const FacilityDashboardScreen({super.key});

  @override
  ConsumerState<FacilityDashboardScreen> createState() =>
      _FacilityDashboardScreenState();
}

/// An order on the board plus where it came from: [handedOver] is false only
/// for orders still on their way to the shop.
class _BoardItem {
  final FacilityOrderModel o;
  final bool handedOver;
  const _BoardItem(this.o, {this.handedOver = true});
}

const _cleaningStatuses = {'InProcess', 'AtFacility', 'Washing', 'Ironing'};
const _readyStatuses = {'Ready', 'ReadyForDelivery'};

class _FacilityDashboardScreenState
    extends ConsumerState<FacilityDashboardScreen> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  // Orders whose "Create tags" is running.
  final Set<String> _creatingTags = {};
  bool _bulkCreating = false;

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
    // Refresh the board on any push, including OrderUpdated (cancel /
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

  TurnaroundHours get _hours =>
      ref.watch(turnaroundHoursProvider).valueOrNull ?? const TurnaroundHours();

  Future<void> _refresh() async {
    ref.invalidate(facilityStatsProvider);
    ref.invalidate(turnaroundHoursProvider);
    ref.invalidate(garmentModeProvider);
    await _notifier.loadOrders();
  }

  // ── Tags for orders already at the shop ───────────────────────────────────

  /// Checked in (at the shop, not past intake) but no garment tags yet.
  bool _needsTags(_BoardItem i, String mode) =>
      i.o.status != 'PickedUp' &&
      canBackfillTags(
        enrolled: i.o.garmentTrackingEnabled,
        wireStatus: i.o.status,
        handedOver: i.handedOver,
        mode: mode,
      );

  Future<void> _createTags(FacilityOrderModel o) async {
    if (_creatingTags.contains(o.id)) return;
    setState(() => _creatingTags.add(o.id));
    final r = await createMissingTags(ref.read(garmentRepositoryProvider), o.id);
    if (!mounted) return;
    setState(() => _creatingTags.remove(o.id));
    _notifier.loadOrders();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('#${o.orderNumber}: ${r.message}'),
        backgroundColor: r.ok ? PezvoTokens.green : PezvoTokens.red,
      ),
    );
    if (r.ok) context.push('/facility/order/${o.id}/garments');
  }

  Future<void> _createAllMissing(List<_BoardItem> items) async {
    if (_bulkCreating || items.isEmpty) return;
    final go = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: PezvoTokens.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Create tags for ${items.length} order${items.length == 1 ? '' : 's'}?',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: PezvoTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Makes one tag for each item on the bill that has none yet. '
                'Existing tags are not changed. You print them afterwards.',
                style: TextStyle(color: PezvoTokens.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: PezvoTokens.primary,
                  ),
                  child: const Text('Create tags'),
                ),
              ),
              SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Not now'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _bulkCreating = true);
    final repo = ref.read(garmentRepositoryProvider);
    final results = <(FacilityOrderModel, BackfillResult)>[];
    for (final i in items) {
      results.add((i.o, await createMissingTags(repo, i.o.id)));
    }
    if (!mounted) return;
    setState(() => _bulkCreating = false);
    _notifier.loadOrders();
    final ok = results.where((r) => r.$2.ok).length;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: PezvoTokens.surface,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Text(
                ok == results.length
                    ? 'Tags created for all ${results.length}'
                    : 'Tags created for $ok of ${results.length}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: PezvoTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Open each order to print its tags, then scan to check.',
                style: TextStyle(color: PezvoTokens.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 8),
              for (final (o, r) in results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 52,
                  leading: Icon(
                    r.ok ? Icons.check_circle : Icons.error_outline,
                    color: r.ok ? PezvoTokens.green : PezvoTokens.red,
                  ),
                  title: Text('#${o.orderNumber} · ${o.customerName}'),
                  subtitle: Text(r.message),
                  trailing: r.ok ? const Icon(Icons.chevron_right) : null,
                  onTap: r.ok
                      ? () {
                          Navigator.pop(ctx);
                          context.push('/facility/order/${o.id}/garments');
                        }
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _missingTagsBanner(List<_BoardItem> items) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PezvoTokens.amber.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PezvoTokens.amber.withValues(alpha: .4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${items.length} order${items.length == 1 ? '' : 's'} at the shop '
              '${items.length == 1 ? 'has' : 'have'} no garment tags yet',
              style: const TextStyle(
                color: PezvoTokens.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: _bulkCreating ? null : () => _createAllMissing(items),
                icon: _bulkCreating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.qr_code_2, size: 20),
                label: Text(
                  _bulkCreating ? 'Creating tags…' : 'Create missing tags',
                ),
              ),
            ),
          ],
        ),
      );

  // ── Board data ────────────────────────────────────────────────────────────

  Map<ShopColumn, List<_BoardItem>> _columns(FacilityOrdersState s) {
    return {
      ShopColumn.incoming: [
        // Handed over and waiting to be checked in — the actionable ones.
        for (final o in s.active)
          if (o.status == 'PickedUp') _BoardItem(o),
        for (final o in s.incoming) _BoardItem(o, handedOver: false),
      ],
      ShopColumn.cleaning: [
        for (final o in s.active)
          if (_cleaningStatuses.contains(o.status)) _BoardItem(o),
      ],
      ShopColumn.ready: [
        for (final o in s.active)
          if (_readyStatuses.contains(o.status)) _BoardItem(o),
      ],
      ShopColumn.outForDelivery: [
        for (final o in s.completed)
          if (o.status == 'OutForDelivery') _BoardItem(o),
      ],
    };
  }

  /// Delivered today — shown under the Out for delivery tab for reference.
  List<_BoardItem> _deliveredToday(FacilityOrdersState s) {
    final now = DateTime.now();
    return [
      for (final o in s.completed)
        if (o.status == 'Delivered' &&
            o.deliveredAt != null &&
            o.deliveredAt!.year == now.year &&
            o.deliveredAt!.month == now.month &&
            o.deliveredAt!.day == now.day)
          _BoardItem(o),
    ];
  }

  /// Pickup date already passed and the rider hasn't collected it yet.
  bool _pickupLate(_BoardItem i) {
    if (i.handedOver) return false;
    final date = i.o.pickupDateTime;
    if (date == null || i.o.status == 'PickedUp') return false;
    final now = DateTime.now();
    return DateTime(date.year, date.month, date.day)
        .isBefore(DateTime(now.year, now.month, now.day));
  }

  bool _isLate(_BoardItem i) =>
      isPastPromise(i.o, _hours) || _pickupLate(i);

  bool _passesQuick(_BoardItem i, ShopQuickFilter f) => switch (f) {
        ShopQuickFilter.all => true,
        ShopQuickFilter.dueToday => isDueToday(i.o, _hours),
        ShopQuickFilter.late => _isLate(i),
      };

  bool _passesSearch(_BoardItem i) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return i.o.orderNumber.toLowerCase().contains(q) ||
        i.o.customerName.toLowerCase().contains(q);
  }

  /// Express first, then Premium, then by pickup slot, then the column's
  /// own order (incoming: bags at the counter first; others: most urgent
  /// promise first, then whatever has waited longest).
  List<_BoardItem> _sorted(ShopColumn c, List<_BoardItem> list) {
    final far = DateTime(9999);
    int existing(_BoardItem a, _BoardItem b) {
      if (c == ShopColumn.incoming) {
        if (a.handedOver != b.handedOver) return a.handedOver ? -1 : 1;
        return 0;
      }
      final pa = promisedBy(a.o, _hours) ?? far;
      final pb = promisedBy(b.o, _hours) ?? far;
      final byPromise = pa.compareTo(pb);
      if (byPromise != 0) return byPromise;
      return (a.o.statusUpdatedAt ?? far)
          .compareTo(b.o.statusUpdatedAt ?? far);
    }

    return sortOps(list, (i) => i.o.opsTags, DateTime.now(), then: existing);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(facilityOrdersProvider);
    final opsFilter = ref.watch(shopBoardFilterProvider);
    final now = DateTime.now();
    final columns = _columns(state);
    final quick = state.quickFilter;
    final quickPassed = {
      for (final e in columns.entries)
        e.key: e.value.where((i) => _passesQuick(i, quick)).toList(),
    };
    // SLOT / AREA / CARE chips narrow every column; chip counts are for the
    // open column, so they match what's on screen.
    final visible = {
      for (final e in quickPassed.entries)
        e.key: withoutTestOrders(applyOpsFilter(e.value, (i) => i.o.opsTags, opsFilter, now),
            (i) => i.o.alarm, hide: opsFilter.hideTest),
    };
    final filterOptions = buildOpsFilterOptions(
      quickPassed[state.column]!,
      (i) => i.o.opsTags,
      opsFilter,
      now,
    );
    final all = columns.values.expand((l) => l).toList();
    final dueCount =
        all.where((i) => _passesQuick(i, ShopQuickFilter.dueToday)).length;
    final lateCount =
        all.where((i) => _passesQuick(i, ShopQuickFilter.late)).length;
    final mode = ref.watch(garmentModeProvider).valueOrNull ?? 'off';
    final missingTags = all.where((i) => _needsTags(i, mode)).toList();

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
              'Shop board',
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
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              key: const ValueKey('open-lookup'),
              onPressed: () => context.push('/lookup'),
              style: TextButton.styleFrom(
                foregroundColor: PezvoTokens.primary,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: const Icon(Icons.manage_search, size: 26),
              label: const Text(
                'Lookup',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
          ),
        ],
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
              const DailyAlarmCheckCard(
                accountRoute: '/facility/account',
                margin: EdgeInsets.only(bottom: 12),
              ),
              _boardTabs(state, visible),
              const SizedBox(height: 12),
              _quickFilters(quick, dueCount, lateCount),
              const SizedBox(height: 12),
              if (state.hasLoaded) ...[
                ShopFilterPanel(
                  options: filterOptions,
                  filter: opsFilter,
                  onChanged: (f) =>
                      ref.read(shopBoardFilterProvider.notifier).state = f,
                ),
                const SizedBox(height: 12),
              ],
              _searchField(),
              const SizedBox(height: 16),
              if (missingTags.isNotEmpty) ...[
                _missingTagsBanner(missingTags),
                const SizedBox(height: 16),
              ],
              ..._body(state, visible),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(
    FacilityOrdersState state,
    Map<ShopColumn, List<_BoardItem>> visible,
  ) {
    if (state.isLoading && !state.hasLoaded) {
      return const [_CardSkeleton(), _CardSkeleton(), _CardSkeleton()];
    }
    if (state.error != null && !state.hasLoaded) {
      return [_errorState(state.error!)];
    }
    final column = state.column;
    final items = _sorted(
      column,
      visible[column]!.where(_passesSearch).toList(),
    );
    final delivered = column == ShopColumn.outForDelivery &&
            state.quickFilter == ShopQuickFilter.all
        ? applyOpsFilter(
            _deliveredToday(state).where(_passesSearch).toList(),
            (i) => i.o.opsTags,
            ref.read(shopBoardFilterProvider),
            DateTime.now(),
          )
        : const <_BoardItem>[];

    return [
      if (state.error != null) _staleBanner(),
      if (items.isEmpty && delivered.isEmpty)
        _emptyFor(state)
      else ...[
        for (final i in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _boardCard(i),
          ),
        if (delivered.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Delivered today · ${delivered.length}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: PezvoTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final i in delivered)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _boardCard(i),
            ),
        ],
      ],
    ];
  }

  // ── Board tabs ────────────────────────────────────────────────────────────

  Widget _boardTabs(
    FacilityOrdersState state,
    Map<ShopColumn, List<_BoardItem>> visible,
  ) {
    Widget tab(ShopColumn c) {
      final selected = state.column == c;
      final count = state.hasLoaded ? visible[c]!.length : null;
      // Incoming: highlight bags waiting to be checked in.
      final waiting = c == ShopColumn.incoming
          ? visible[c]!.where((i) => i.handedOver).length
          : 0;
      final lateHere = visible[c]!.where(_isLate).length;
      return Semantics(
        button: true,
        selected: selected,
        label: '${c.label}, ${count ?? 0} orders',
        excludeSemantics: true,
        child: Material(
          color: selected ? PezvoTokens.primary : PezvoTokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? PezvoTokens.primary : PezvoTokens.border,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _notifier.setColumn(c),
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Text(
                        count == null ? '–' : '$count',
                        style: TextStyle(
                          fontSize: 22,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? Colors.white
                              : PezvoTokens.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      if (lateHere > 0)
                        _TinyBadge(
                          label: '$lateHere late',
                          color: PezvoTokens.red,
                          inverted: selected,
                        )
                      else if (waiting > 0)
                        _TinyBadge(
                          label: '$waiting to check in',
                          color: PezvoTokens.amber,
                          inverted: selected,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    c.label,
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
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 2×2 grid on phones keeps every tab ≥48px and the labels readable.
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: tab(ShopColumn.incoming)),
            const SizedBox(width: 8),
            Expanded(child: tab(ShopColumn.cleaning)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: tab(ShopColumn.ready)),
            const SizedBox(width: 8),
            Expanded(child: tab(ShopColumn.outForDelivery)),
          ],
        ),
      ],
    );
  }

  Widget _quickFilters(ShopQuickFilter quick, int due, int late) {
    return Row(
      children: [
        _FilterPill(
          label: 'All',
          selected: quick == ShopQuickFilter.all,
          onTap: () => _notifier.setQuickFilter(ShopQuickFilter.all),
        ),
        const SizedBox(width: 8),
        _FilterPill(
          label: 'Due today · $due',
          icon: Icons.today_outlined,
          selected: quick == ShopQuickFilter.dueToday,
          onTap: () => _notifier.setQuickFilter(ShopQuickFilter.dueToday),
        ),
        const SizedBox(width: 8),
        _FilterPill(
          label: 'Late · $late',
          icon: Icons.warning_amber_rounded,
          selected: quick == ShopQuickFilter.late,
          danger: late > 0,
          onTap: () => _notifier.setQuickFilter(ShopQuickFilter.late),
        ),
      ],
    );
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

  // ── Empty / error ─────────────────────────────────────────────────────────

  Widget _emptyFor(FacilityOrdersState state) {
    if (_searchQuery.isNotEmpty) {
      return _EmptyState(
        icon: Icons.search_off,
        title: 'No matches for "$_searchQuery"',
        message: 'Check the order number or customer name, or try another tab.',
        actionLabel: 'Clear search',
        actionIcon: Icons.close,
        onAction: _clearSearch,
      );
    }
    final opsFilter = ref.read(shopBoardFilterProvider);
    if (opsFilter.isActive) {
      return _EmptyState(
        icon: Icons.filter_alt_off_outlined,
        title: 'No orders match these filters',
        message: 'Try another slot, area or care type.',
        actionLabel: 'Clear filters',
        actionIcon: Icons.close,
        onAction: () => ref.read(shopBoardFilterProvider.notifier).state =
            const OpsListFilter(),
      );
    }
    if (state.quickFilter != ShopQuickFilter.all) {
      final late = state.quickFilter == ShopQuickFilter.late;
      return _EmptyState(
        icon: late ? Icons.verified_outlined : Icons.event_available_outlined,
        title: late
            ? 'Nothing late in ${state.column.label}'
            : 'Nothing due today in ${state.column.label}',
        message: 'Other tabs may still have orders.',
        actionLabel: 'Show all',
        onAction: () => _notifier.setQuickFilter(ShopQuickFilter.all),
      );
    }
    switch (state.column) {
      case ShopColumn.incoming:
        return const _EmptyState(
          icon: Icons.local_shipping_outlined,
          title: 'No orders on the way',
          message: 'New bookings show here until a rider brings them in.',
        );
      case ShopColumn.cleaning:
        return _EmptyState(
          icon: Icons.local_laundry_service_outlined,
          title: 'Nothing being cleaned',
          message: 'Checked-in bags show here while they are washed and ironed.',
          actionLabel: 'See incoming',
          onAction: () => _notifier.setColumn(ShopColumn.incoming),
        );
      case ShopColumn.ready:
        return const _EmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'Nothing ready yet',
          message: 'Orders marked ready wait here for a delivery rider.',
        );
      case ShopColumn.outForDelivery:
        return const _EmptyState(
          icon: Icons.task_alt,
          title: 'Nothing out for delivery',
          message: 'Orders with a delivery rider show here.',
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
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );

  // ── Card ──────────────────────────────────────────────────────────────────

  String _pickupLabel(FacilityOrderModel o) {
    final date = o.pickupDateTime;
    final slot = o.pickupSlot?.replaceAll('-', '–');
    String? day;
    if (date != null) {
      day = _dayLabel(date);
    }
    if (day != null && slot != null) return 'Pickup $day, $slot';
    return day != null || slot != null
        ? 'Pickup ${day ?? slot}'
        : 'No pickup slot';
  }

  String _dayLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    return switch (d.difference(today).inDays) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => DateFormat('d MMM').format(d),
    };
  }

  String _timeAgo(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  void _openSheet(_BoardItem i) {
    showShopActionSheet(
      context,
      ShopSheetOrder(
        id: i.o.id,
        orderNumber: i.o.orderNumber,
        customerName: i.o.customerName,
        wireStatus: i.o.status,
        handedOver: i.handedOver,
        garmentTrackingEnabled: i.o.garmentTrackingEnabled,
        garmentCount: i.o.garmentCount,
        promisedBy: promisedBy(i.o, _hours),
      ),
    );
  }

  Widget _boardCard(_BoardItem i) {
    final o = i.o;
    final action = shopNextAction(o.status, handedOver: i.handedOver);
    final pastPromise = isPastPromise(o, _hours);
    final pickupLate = _pickupLate(i);
    final late = pastPromise || pickupLate;
    final promised = promisedBy(o, _hours);
    final dueToday = !late && isDueToday(o, _hours);
    final notes = OrderNotes.parse(o.specialInstructions);
    final services = o.serviceNames.take(3).join(' · ');
    final items = o.garmentCount == 1 ? 'item' : 'items';
    final ago = _timeAgo(o.statusUpdatedAt);
    final pillColor = i.handedOver && o.status == 'PickedUp'
        ? PezvoTokens.amber
        : action.color;
    final pillLabel = i.handedOver && o.status == 'PickedUp'
        ? 'Arrived · check in'
        : (i.handedOver ? shopStatusLabel(o.status) : action.label);

    final care = o.careKind;
    final careBorder = CareKindColors.border(care);
    return _OrderCard(
      // Late keeps its red border; otherwise Premium gold / Express orange.
      borderColor: late ? PezvoTokens.red : careBorder?.color,
      background: CareKindColors.tint(care),
      onTap: () => _openSheet(i),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(o, _StatusPill(label: pillLabel, color: pillColor)),
          const SizedBox(height: 12),
          if (!i.handedOver) ...[
            _InfoLine(
              icon: Icons.event_outlined,
              text: _pickupLabel(o),
              muted: o.pickupDate == null && o.pickupSlot == null,
            ),
            if (o.area != null || o.pincode != null) ...[
              const SizedBox(height: 8),
              _InfoLine(
                icon: Icons.place_outlined,
                text: [o.area, o.pincode].whereType<String>().join(' · '),
              ),
            ],
            const SizedBox(height: 8),
          ],
          if (i.handedOver && o.isDeliveryStage && o.status != 'Delivered') ...[
            if (o.deliveryOpsSlot != null)
              _InfoLine(
                icon: Icons.local_shipping_outlined,
                text: 'Deliver: ${o.deliveryOpsSlot!.fullLabel(DateTime.now())}',
              )
            else if (_readyStatuses.contains(o.status))
              const _InfoLine(
                icon: Icons.schedule,
                text: 'No delivery time',
                muted: true,
              ),
            if (o.deliveryOpsSlot != null ||
                _readyStatuses.contains(o.status))
              const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: _InfoLine(
                  icon: Icons.checkroom_outlined,
                  text: o.garmentCount > 0
                      ? '${o.garmentCount} $items'
                          '${services.isNotEmpty ? ' · $services' : ''}'
                      : 'Rider will count',
                  muted: o.garmentCount == 0,
                ),
              ),
              if (ago.isNotEmpty && i.handedOver) ...[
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
          CareKindLines(
            kind: care,
            cueFor: CareCueFor.shop,
            premiumCount: o.premiumItemCount,
            totalCount: o.opsTags.totalCount,
          ),
          if (itemsMissingText(o.missingItems) case final missing?) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.search_off,
              text: missing,
              color: PezvoTokens.red,
            ),
          ],
          if (itemsToReturnText(o.returnItems) case final toReturn?) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.assignment_return_outlined,
              text: toReturn,
              color: PezvoTokens.amber,
            ),
          ],
          if (pickupLate) ...[
            const SizedBox(height: 8),
            const _InfoLine(
              icon: Icons.warning_amber_rounded,
              text: 'Pickup is late. The slot date has passed.',
              color: PezvoTokens.red,
            ),
          ] else if (promised != null && o.status != 'Delivered') ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: pastPromise ? Icons.warning_amber_rounded : Icons.flag_outlined,
              text: pastPromise
                  ? 'Late by ${shortDuration(DateTime.now().difference(promised))} · was due ${_dayLabel(promised)} ${DateFormat('h:mm a').format(promised)}'
                  : 'Due ${_dayLabel(promised)} ${DateFormat('h:mm a').format(promised)}',
              color: pastPromise
                  ? PezvoTokens.red
                  : (dueToday ? PezvoTokens.amber : null),
            ),
          ],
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
          if (_needsTags(i, ref.watch(garmentModeProvider).valueOrNull ?? 'off')) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: _InfoLine(
                    icon: Icons.qr_code_2,
                    text: 'No tags yet',
                    color: PezvoTokens.amber,
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _creatingTags.contains(o.id)
                        ? null
                        : () => _createTags(o),
                    child: Text(
                      _creatingTags.contains(o.id) ? 'Creating…' : 'Create tags',
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (action.hasAction) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: () => _openSheet(i),
                style: FilledButton.styleFrom(
                  backgroundColor: action.color,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: Icon(action.icon, size: 20),
                label: Text(action.label),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cardHeader(FacilityOrderModel o, Widget pill) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '#${o.orderNumber}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PezvoTokens.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (o.careKind != CareKind.regular ||
                        o.careLevelCode != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: CareKindChip(
                          kind: o.careKind,
                          dueLabel: _dueLabel(o),
                        ),
                      ),
                    ],
                  ],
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
                // TEST chip + "Alarm off · by X · reason".
                OrderAlarmTagsRow(tags: o.alarm),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(child: pill),
        ],
      );

  /// Due time for the EXPRESS chip ("6 PM"), when the promise is known.
  String? _dueLabel(FacilityOrderModel o) {
    if (o.careKind != CareKind.express) return null;
    final p = promisedBy(o, _hours);
    return p == null ? null : dueTimeLabel(p, DateTime.now());
  }

  List<Widget> _badges(FacilityOrderModel o) {
    final badges = <Widget>[
      if (o.isUrgent)
        const _Badge(
          label: 'Urgent',
          icon: Icons.priority_high,
          color: PezvoTokens.red,
        ),
      // Express orders show the EXPRESS chip in the header instead.
      if (o.garmentTrackingEnabled)
        const _Badge(
          label: 'Tagged',
          icon: Icons.qr_code_2,
          color: PezvoTokens.primary,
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
}

// ── Small private widgets ───────────────────────────────────────────────────

class _TinyBadge extends StatelessWidget {
  final String label;
  final Color color;
  final bool inverted;
  const _TinyBadge({
    required this.label,
    required this.color,
    this.inverted = false,
  });

  @override
  Widget build(BuildContext context) => Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: inverted ? Colors.white : color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      );
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool danger;
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = danger ? PezvoTokens.red : PezvoTokens.primary;
    final fg = selected || danger ? accent : PezvoTokens.textSecondary;
    return Expanded(
      child: Material(
        color: selected ? accent.withValues(alpha: .08) : PezvoTokens.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? accent : PezvoTokens.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 48,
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
  final Color? borderColor;
  final Color? background;
  const _OrderCard({
    required this.child,
    required this.onTap,
    this.borderColor,
    this.background,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: background ?? PezvoTokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: borderColor ?? PezvoTokens.border,
            width: borderColor == null ? 1 : 2,
          ),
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
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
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
            maxLines: 2,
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
                  minimumSize: const Size(0, 48),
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
