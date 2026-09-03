// Driver half of the ClassChat integration pass. Run with:
//
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_flow_test.dart -d emulator-5554
//
// Every screenshot the test takes is written to app/screenshots/<name>.png.
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final Directory output = Directory('screenshots');

  await integrationDriver(
    onScreenshot:
        (
          String name,
          List<int> bytes, [
          Map<String, Object?>? args,
        ]) async {
          if (!output.existsSync()) {
            await output.create(recursive: true);
          }
          final File file = File('${output.path}/$name.png');
          await file.writeAsBytes(bytes);
          // ignore: avoid_print — this is a CLI tool, the path is the point.
          print('[screenshot] ${file.absolute.path} (${bytes.length} bytes)');
          return true;
        },
  );
}
