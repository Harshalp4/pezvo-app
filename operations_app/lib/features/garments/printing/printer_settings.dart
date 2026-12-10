import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Feature flag for direct Bluetooth label printing. On by default so the
/// option shows in Printer settings, but the ACTIVE printer stays the PDF /
/// phone print dialog until someone picks a Bluetooth printer there.
/// Build with `--dart-define=PEZVO_BT_PRINTING=false` to hide it entirely.
const kBluetoothPrintingEnabled = bool.fromEnvironment(
  'PEZVO_BT_PRINTING',
  defaultValue: true,
);

enum PrinterKind { pdfDialog, bluetoothTspl }

/// Per-device printer choice (each shop phone pairs with its own printer).
class PrinterSettings {
  final PrinterKind kind;
  final String? bluetoothAddress;
  final String? bluetoothName;
  final LabelSpec spec;

  const PrinterSettings({
    this.kind = PrinterKind.pdfDialog,
    this.bluetoothAddress,
    this.bluetoothName,
    this.spec = LabelSpec.fallback,
  });

  /// Bluetooth is only used when the flag is on AND a printer was picked.
  bool get usesBluetooth =>
      kBluetoothPrintingEnabled &&
      kind == PrinterKind.bluetoothTspl &&
      (bluetoothAddress ?? '').isNotEmpty;

  String get summary => usesBluetooth
      ? '${bluetoothName ?? 'Bluetooth printer'} · ${spec.label}'
      : 'Phone print dialog · ${spec.label}';

  PrinterSettings copyWith({
    PrinterKind? kind,
    String? bluetoothAddress,
    String? bluetoothName,
    LabelSpec? spec,
  }) => PrinterSettings(
    kind: kind ?? this.kind,
    bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
    bluetoothName: bluetoothName ?? this.bluetoothName,
    spec: spec ?? this.spec,
  );

  static const _kKind = 'garment_printer_kind_v1';
  static const _kAddr = 'garment_printer_bt_address_v1';
  static const _kName = 'garment_printer_bt_name_v1';

  static Future<PrinterSettings> load() async {
    final spec = await LabelSpec.load();
    try {
      final p = await SharedPreferences.getInstance();
      return PrinterSettings(
        kind: p.getString(_kKind) == 'bluetooth'
            ? PrinterKind.bluetoothTspl
            : PrinterKind.pdfDialog,
        bluetoothAddress: p.getString(_kAddr),
        bluetoothName: p.getString(_kName),
        spec: spec,
      );
    } catch (_) {
      return PrinterSettings(spec: spec);
    }
  }

  Future<void> save() async {
    await spec.save();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _kKind,
        kind == PrinterKind.bluetoothTspl ? 'bluetooth' : 'pdf',
      );
      if (bluetoothAddress != null) {
        await p.setString(_kAddr, bluetoothAddress!);
      }
      if (bluetoothName != null) {
        await p.setString(_kName, bluetoothName!);
      }
    } catch (_) {}
  }
}

class PrinterSettingsNotifier extends StateNotifier<PrinterSettings> {
  PrinterSettingsNotifier() : super(const PrinterSettings()) {
    _ready = PrinterSettings.load().then((s) {
      if (mounted) state = s;
    });
  }
  late final Future<void> _ready;

  /// Settings as saved on this phone (waits for the first load).
  Future<PrinterSettings> current() async {
    await _ready;
    return state;
  }

  Future<void> update(PrinterSettings s) async {
    state = s;
    await s.save();
  }
}

final printerSettingsProvider =
    StateNotifierProvider<PrinterSettingsNotifier, PrinterSettings>(
      (ref) => PrinterSettingsNotifier(),
    );
