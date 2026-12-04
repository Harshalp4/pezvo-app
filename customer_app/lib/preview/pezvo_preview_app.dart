import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import '../core/router/main_shell.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/app_color_scheme.dart';
import '../features/home/domain/models/home_data_model.dart';
import '../features/home/presentation/widgets/pezvo_home_view.dart';
import '../features/home/presentation/widgets/care_preferences_sheet.dart';
import '../features/home/presentation/providers/care_preferences_provider.dart';

/// Offline preview: intentionally imports no auth, API, payment, or FCM code.
/// Every sample is labelled and no booking can be sent from this app.
class PezvoPreviewApp extends StatefulWidget {
  const PezvoPreviewApp({super.key});
  @override
  State<PezvoPreviewApp> createState() => _PezvoPreviewAppState();
}

class _PezvoPreviewAppState extends State<PezvoPreviewApp> {
  ThemeMode _theme = ThemeMode.system;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pezvo · Design preview',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: _theme,
    home: _PreviewShell(
      onTheme:
          () => setState(() {
            _theme =
                _theme == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
          }),
    ),
  );
}

const _sampleOrder = ActiveOrderSummary(
  orderId: 'preview',
  orderNumber: 'Sample order · PZ-1024',
  status: 'processing',
  statusLabel: 'Your clothes are in good hands',
  currentStep: 2,
);

class _PreviewShell extends StatefulWidget {
  const _PreviewShell({required this.onTheme});
  final VoidCallback onTheme;
  @override
  State<_PreviewShell> createState() => _PreviewShellState();
}

class _PreviewShellState extends State<_PreviewShell> {
  int _tab = 0;
  List<String> _care = [];
  bool _showOrder = false;
  @override
  void initState() {
    super.initState();
    _loadCare();
  }

  Future<void> _loadCare() async {
    // Preferences are the only local state the preview saves.
    // No account or personal information is read.
    final container = _careLoader();
    final care = await container;
    if (mounted) setState(() => _care = care);
  }

  Future<List<String>> _careLoader() async {
    // Keep storage access through the same preferences provider as production.
    final container = ProviderContainer();
    try {
      return await container.read(carePreferencesProvider.future);
    } finally {
      container.dispose();
    }
  }

  void _info(String title, String body) => showDialog<void>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it'),
            ),
          ],
        ),
  );
  Future<void> _preferences() async {
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CarePreferencesSheet(initial: _care),
    );
    if (result != null && mounted) setState(() => _care = result);
  }

  void _book() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => _PreviewBooking(care: _care)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        SafeArea(
          bottom: false,
          child: Container(
            width: double.infinity,
            color: context.colors.surfaceLight,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'DESIGN PREVIEW · No live bookings or payments',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            0 => PezvoHomeView(
              name: '',
              careCount: _care.length,
              activeOrder: _showOrder ? _sampleOrder : null,
              onBook: _book,
              onServices: () => setState(() => _tab = 1),
              onOrders: () => setState(() => _tab = 2),
              onTrack: () => setState(() => _tab = 2),
              onAddress:
                  () => _info(
                    'Pickup addresses',
                    'The connected app lets you add, edit, and choose your pickup address. No real address is needed in this preview.',
                  ),
              onSupport:
                  () => _info(
                    'Here to help',
                    'The connected app uses your configured Pezvo support channels. No call or message is sent from this preview.',
                  ),
              onCare: _preferences,
              onCart: _book,
              onRefresh: () async {},
            ),
            1 => _Page(
              title: 'A fresh start for every item.',
              subtitle:
                  'Explore the care menu. Live availability and prices come from your service area.',
              children: [
                for (final (icon, name, detail) in const [
                  (
                    Icons.local_laundry_service_outlined,
                    'Laundry',
                    'Wash, fold, and everyday freshness',
                  ),
                  (
                    Icons.checkroom_outlined,
                    'Dry cleaning',
                    'Care for special fabrics and occasion wear',
                  ),
                  (
                    Icons.iron_outlined,
                    'Steam ironing',
                    'A neat finish, ready to wear',
                  ),
                  (
                    Icons.cleaning_services_outlined,
                    'Special care',
                    'Explore additional care with the team',
                  ),
                ])
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: Icon(icon),
                      title: Text(name),
                      subtitle: Text(detail),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _book,
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _book,
                  child: const Text('Try scheduling a pickup'),
                ),
              ],
            ),
            2 => _Page(
              title: 'Every step, in view.',
              subtitle: 'Sample order · This is a demonstration of tracking.',
              children: [
                for (final (title, detail, done) in const [
                  (
                    'Pickup confirmed',
                    'Your pickup time has been reserved.',
                    true,
                  ),
                  (
                    'Collected with care',
                    'Item count and inspection completed.',
                    true,
                  ),
                  (
                    'Cleaning in progress',
                    'Your garments are being cared for.',
                    true,
                  ),
                  (
                    'Ready to return',
                    'Delivery details appear when confirmed.',
                    false,
                  ),
                ])
                  ListTile(
                    leading: Icon(
                      done
                          ? Icons.check_circle_outline
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(title),
                    subtitle: Text(detail),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                SwitchListTile(
                  title: const Text('Show sample order on Home'),
                  value: _showOrder,
                  onChanged: (v) => setState(() => _showOrder = v),
                ),
              ],
            ),
            _ => _Page(
              title: 'Make yourself at home.',
              subtitle: 'Your preferences. Your kind of care.',
              children: [
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Care preferences'),
                  subtitle: Text(
                    '${_care.length} requests saved on this device',
                  ),
                  onTap: _preferences,
                ),
                ListTile(
                  leading: const Icon(Icons.contrast),
                  title: const Text('Switch light / dark appearance'),
                  onTap: widget.onTheme,
                ),
                ListTile(
                  leading: const Icon(Icons.redeem_outlined),
                  title: const Text('Rewards & savings'),
                  subtitle: const Text('Available in the connected app'),
                  onTap:
                      () => _info(
                        'Rewards & savings',
                        'Your existing coins, rewards, and referral flows are included in the Pezvo app copy. Connect its backend to use them.',
                      ),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About this preview'),
                  onTap:
                      () => _info(
                        'Pezvo design preview',
                        'This preview uses the same home view, navigation, theme, and preferences sheet as the mobile app. Booking and order details here are simulated.',
                      ),
                ),
              ],
            ),
          },
        ),
      ],
    ),
    bottomNavigationBar: PezvoNavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (value) => setState(() => _tab = value),
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final String title, subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 28,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

class _PreviewBooking extends StatefulWidget {
  const _PreviewBooking({required this.care});
  final List<String> care;
  @override
  State<_PreviewBooking> createState() => _PreviewBookingState();
}

class _PreviewBookingState extends State<_PreviewBooking> {
  int _step = 0;
  int? _day;
  String? _slot;
  bool _address = false;
  bool _complete = false;
  bool get _ready =>
      _step == 0
          ? _day != null && _slot != null
          : _step == 1
          ? _address
          : true;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Preview a pickup')),
    body: SafeArea(
      child: _Page(
        title:
            _complete
                ? 'That’s how easy it can be.'
                : [
                  'Choose your time.',
                  'Choose your address.',
                  'Review your pickup.',
                ][_step],
        subtitle:
            _complete
                ? 'Preview complete. No pickup was booked and no payment was taken.'
                : 'Step ${_step + 1} of 3 · Sample availability only',
        children: [
          if (_complete) ...[
            const Icon(Icons.check_circle_outline, size: 64),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back to Pezvo'),
            ),
          ] else ...[
            LinearProgressIndicator(value: (_step + 1) / 3),
            const SizedBox(height: 24),
            if (_step == 0) ...[
              const Text(
                'Pickup day',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 3; i++)
                    ChoiceChip(
                      label: Text(['Tomorrow', 'In 2 days', 'In 3 days'][i]),
                      selected: _day == i,
                      onSelected: (_) => setState(() => _day = i),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Pickup window',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final slot in [
                    '9 am – 12 pm',
                    '2 pm – 5 pm',
                    '5 pm – 8 pm',
                  ])
                    ChoiceChip(
                      label: Text(slot),
                      selected: _slot == slot,
                      onSelected: (_) => setState(() => _slot = slot),
                    ),
                ],
              ),
            ],
            if (_step == 1)
              CheckboxListTile(
                value: _address,
                title: const Text('Home · Sample address'),
                subtitle: const Text(
                  'Use this sample address for the preview.',
                ),
                onChanged: (v) => setState(() => _address = v ?? false),
              ),
            if (_step == 2) ...[
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(['Tomorrow', 'In 2 days', 'In 3 days'][_day!]),
                subtitle: Text(_slot!),
              ),
              const ListTile(
                leading: Icon(Icons.home_outlined),
                title: Text('Home · Sample address'),
              ),
              const ListTile(
                leading: Icon(Icons.receipt_long_outlined),
                title: Text('Price confirmed after inspection'),
                subtitle: Text('The rider counts your items with you.'),
              ),
              if (widget.care.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Care requests'),
                  subtitle: Text(widget.care.join(' · ')),
                ),
            ],
            const SizedBox(height: 32),
            FilledButton(
              onPressed:
                  !_ready
                      ? null
                      : () => setState(() {
                        if (_step < 2) {
                          _step++;
                        } else {
                          _complete = true;
                        }
                      }),
              child: Text(
                _step == 2 ? 'Finish preview — no booking' : 'Continue',
              ),
            ),
            if (_step > 0)
              TextButton(
                onPressed: () => setState(() => _step--),
                child: const Text('Previous step'),
              ),
          ],
        ],
      ),
    ),
  );
}
