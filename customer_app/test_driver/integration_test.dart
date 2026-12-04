import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Saves every screenshot the walkthrough takes into SHOTS_DIR
/// (default: ../screenshots/walkthrough).
Future<void> main() async {
  final dir = Directory(
    Platform.environment['SHOTS_DIR'] ?? '../screenshots/walkthrough',
  )..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      File('${dir.path}/$name.png').writeAsBytesSync(bytes);
      stdout.writeln('saved $name.png');
      return true;
    },
  );
}
