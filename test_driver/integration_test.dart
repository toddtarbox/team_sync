import 'dart:io';
import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  await integrationDriver(
    onScreenshot: (
      String screenshotName,
      List<int> screenshotBytes, [
      Map<String, Object?>? args,
    ]) async {
      final deviceFolder = Platform.environment['SCREENSHOT_DEVICE_DIR'] ?? 'live';
      final outDir = Directory('screenshots/basketball/raw/$deviceFolder');
      if (!outDir.existsSync()) {
        outDir.createSync(recursive: true);
      }
      final file = File('${outDir.path}/$screenshotName.png');
      await file.writeAsBytes(screenshotBytes);
      stdout.writeln('Saved screenshot: ${file.path}');
      return true;
    },
  );
}
