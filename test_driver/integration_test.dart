import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(hours: 2),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    final output = File('build/performance-benchmark.json');
    await output.parent.create(recursive: true);
    await output.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
    );
    stdout.writeln('Benchmark results: ${output.path}');
  },
);
