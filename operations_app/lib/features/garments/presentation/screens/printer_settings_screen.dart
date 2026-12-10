import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/printing/bluetooth_transport.dart';
import 'package:pezvo_operations/features/garments/printing/printer_settings.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';

/// Which printer this phone uses for garment tags, the label size, and a
/// test print. Saved on the phone (each shop phone pairs its own printer).
class PrinterSettingsScreen extends ConsumerStatefulWidget {
  /// Injected in tests; the real app uses Bluetooth via the plugin.
  final RawPrinterTransport transport;
  const PrinterSettingsScreen({
    super.key,
    this.transport = const PrintBluetoothThermalTransport(),
  });

  @override
  ConsumerState<PrinterSettingsScreen> createState() =>
      _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends ConsumerState<PrinterSettingsScreen> {
  List<PairedPrinter>? _paired;
  bool _loadingPaired = false;
  bool _testing = false;
  String? _problem;
  String? _testResult;
  bool _testOk = false;

  PrinterSettingsNotifier get _notifier =>
      ref.read(printerSettingsProvider.notifier);

  Future<void> _findPrinters() async {
    setState(() {
      _loadingPaired = true;
      _problem = null;
    });
    try {
      final list = await widget.transport.pairedPrinters();
      if (mounted) setState(() => _paired = list);
    } on BluetoothProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } catch (e) {
      if (mounted) setState(() => _problem = 'Could not list printers: $e');
    } finally {
      if (mounted) setState(() => _loadingPaired = false);
    }
  }

  Future<void> _pick(PrinterSettings s, PairedPrinter p) async {
    // A different printer: drop any open connection to the old one.
    if (s.bluetoothAddress != null && s.bluetoothAddress != p.address) {
      try {
        await widget.transport.disconnect();
      } catch (_) {}
    }
    await _notifier.update(
      s.copyWith(
        kind: PrinterKind.bluetoothTspl,
        bluetoothAddress: p.address,
        bluetoothName: p.name.isEmpty ? 'Bluetooth printer' : p.name,
      ),
    );
    setState(() => _testResult = null);
  }

  Future<void> _test(PrinterSettings s) async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final PrintAttempt r;
    if (s.usesBluetooth) {
      r = await BluetoothTsplPrinter(
        address: s.bluetoothAddress!,
        printerName: s.bluetoothName ?? 'Bluetooth printer',
        transport: widget.transport,
      ).printTest(s.spec);
    } else {
      r = await const PdfTagPrinter().printTags(
        const [],
        s.spec,
        jobName: 'pezvo-test',
      );
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = r.submitted;
      _testResult = r.submitted
          ? 'Test label sent. Check the code is sharp and the barcode is not cut off.'
          : '${r.error ?? 'Not printed'}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(printerSettingsProvider);
    final bt = s.kind == PrinterKind.bluetoothTspl && kBluetoothPrintingEnabled;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text('Label printer'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _section('HOW TAGS ARE PRINTED'),
          _choice(
            selected: !bt,
            title: 'Phone print dialog (PDF)',
            subtitle:
                'Works with any printer the phone can print to. One extra tap in the print dialog.',
            onTap: () =>
                _notifier.update(s.copyWith(kind: PrinterKind.pdfDialog)),
          ),
          if (kBluetoothPrintingEnabled)
            _choice(
              selected: bt,
              title: 'Bluetooth label printer',
              badge: 'Beta',
              subtitle:
                  'Prints straight away, no dialog. For TSPL label printers (TSC, Xprinter and similar), 203 dpi.',
              onTap: () =>
                  _notifier.update(s.copyWith(kind: PrinterKind.bluetoothTspl)),
            ),
          if (bt) ...[
            const SizedBox(height: 16),
            _section('PRINTER'),
            _printerCard(s),
          ],
          const SizedBox(height: 16),
          _section('LABEL SIZE'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final spec in LabelSpec.presets)
                ChoiceChip(
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(spec.label),
                  ),
                  selected: s.spec == spec,
                  onSelected: (_) => _notifier.update(s.copyWith(spec: spec)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Use the size printed on your label roll. 50 × 25 mm is recommended.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: _testing || (bt && !s.usesBluetooth)
                  ? null
                  : () => _test(s),
              icon: _testing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
              label: Text(_testing ? 'Printing…' : 'Print a test label'),
            ),
          ),
          if (_testResult != null) ...[
            const SizedBox(height: 10),
            _notice(_testResult!, ok: _testOk),
          ],
          const SizedBox(height: 24),
          Text(
            'Handheld barcode scanner: pair it with the phone in Bluetooth settings (keyboard / HID mode). '
            'Then scan on any scan screen; no setup needed here.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _printerCard(PrinterSettings s) {
    final paired = _paired;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                s.usesBluetooth ? Icons.print : Icons.print_disabled_outlined,
                color: s.usesBluetooth ? AppColors.green : AppColors.amber,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.usesBluetooth
                      ? s.bluetoothName ?? 'Bluetooth printer'
                      : 'No printer chosen yet',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          if (!s.usesBluetooth) ...[
            const SizedBox(height: 4),
            Text(
              'Until you choose one, tags print through the phone print dialog.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _loadingPaired ? null : _findPrinters,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              icon: _loadingPaired
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.bluetooth_searching),
              label: Text(
                s.usesBluetooth ? 'Choose another printer' : 'Choose printer',
              ),
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            _notice(_problem!, ok: false),
          ],
          if (paired != null && paired.isEmpty) ...[
            const SizedBox(height: 10),
            _notice(
              'No printers found. Switch the printer on, pair it in the phone\'s Bluetooth settings (Android), '
              'or keep it close to the phone (iPhone), then tap Choose printer again.',
              ok: false,
            ),
          ],
          if (paired != null && paired.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final p in paired)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 52,
                leading: Icon(
                  p.address == s.bluetoothAddress
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: AppColors.primary,
                ),
                title: Text(
                  p.name.isEmpty ? 'Unnamed device' : p.name,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  p.address,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                onTap: () => _pick(s, p),
              ),
          ],
        ],
      ),
    );
  }

  Widget _choice({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    String? badge,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: selected ? AppColors.primary : AppColors.border,
        width: selected ? 2 : 1,
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: AppColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amber.withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: AppColors.amber,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _notice(String m, {required bool ok}) {
    final c = ok ? AppColors.green : AppColors.red;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: .4)),
      ),
      child: Text(
        m,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );
}
