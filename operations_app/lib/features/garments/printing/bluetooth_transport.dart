import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

class PairedPrinter {
  final String name;
  final String address;
  const PairedPrinter(this.name, this.address);
}

/// Why a Bluetooth action could not start, in words staff can act on.
class BluetoothProblem implements Exception {
  final String message;
  const BluetoothProblem(this.message);
  @override
  String toString() => message;
}

/// Raw byte pipe to a label printer. Kept tiny so the TSPL printer can be
/// tested with a fake, and so another plugin can replace this one later.
abstract class RawPrinterTransport {
  /// Android: printers paired in phone Bluetooth settings.
  /// iOS: nearby Bluetooth LE printers.
  Future<List<PairedPrinter>> pairedPrinters();
  Future<bool> connect(String address);
  Future<bool> isConnected();
  Future<bool> write(List<int> bytes);
  Future<void> disconnect();
}

/// print_bluetooth_thermal: Bluetooth Classic (SPP) on Android, Bluetooth LE
/// on iOS. Sends raw bytes, so it works for TSPL as well as ESC/POS.
class PrintBluetoothThermalTransport implements RawPrinterTransport {
  const PrintBluetoothThermalTransport();

  Future<void> _ensureReady() async {
    // Android 12+: asks for "Nearby devices" the first time.
    if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
      throw const BluetoothProblem(
        'Bluetooth permission is off. Allow "Nearby devices" for Pezvo Ops in phone Settings, then try again.',
      );
    }
    if (!await PrintBluetoothThermal.bluetoothEnabled) {
      throw const BluetoothProblem(
        'Bluetooth is off. Turn it on, then try again.',
      );
    }
  }

  @override
  Future<List<PairedPrinter>> pairedPrinters() async {
    await _ensureReady();
    final list = await PrintBluetoothThermal.pairedBluetooths;
    return list.map((b) => PairedPrinter(b.name, b.macAdress)).toList();
  }

  @override
  Future<bool> connect(String address) async {
    await _ensureReady();
    return PrintBluetoothThermal.connect(macPrinterAddress: address);
  }

  @override
  Future<bool> isConnected() => PrintBluetoothThermal.connectionStatus;

  @override
  Future<bool> write(List<int> bytes) =>
      PrintBluetoothThermal.writeBytes(bytes);

  @override
  Future<void> disconnect() async {
    await PrintBluetoothThermal.disconnect;
  }
}
