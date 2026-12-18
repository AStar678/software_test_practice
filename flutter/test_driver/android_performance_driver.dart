import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() async {
  await integrationDriver(
    timeout: const Duration(minutes: 12),
    writeResponseOnFailure: true,
    responseDataCallback: (data) async {
      final output = Platform.environment['PANDORA_ANDROID_PERF_OUTPUT'];
      if (output == null)
        throw StateError('PANDORA_ANDROID_PERF_OUTPUT is required');
      await Directory(output).create(recursive: true);
      await File('$output/device-performance.json')
          .writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    },
  );
}
