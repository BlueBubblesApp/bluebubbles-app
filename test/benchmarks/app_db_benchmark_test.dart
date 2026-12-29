// ignore_for_file: avoid_print

@Tags(['benchmark'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';

import 'app_workload_runner.dart';
import 'native_harnesses.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('Standardized Dual-Engine App-Workload Benchmark (Native Host: 25k, 100k & 1M)', () async {
    final tempDir = await Directory.systemTemp.createTemp('bb_app_bench_');
    final outPath = Platform.environment['BB_BENCH_OUT'] ?? 'build/benchmarks/native_results.json';
    final profiles = [BenchmarkProfile.standard25k, BenchmarkProfile.heavy100k, BenchmarkProfile.archive1m];
    final runs = <Map<String, dynamic>>[];

    try {
      for (final profile in profiles) {
        final dataset = GeneratedDataset.build(profile);

        final driftHarness = await createNativeDriftHarness(tempDir, profile.id);
        try {
          runs.add(await runAppBenchmarkSuite(harness: driftHarness, dataset: dataset, onProgress: print));
        } finally {
          await driftHarness.dispose();
        }

        final obxHarness = await createNativeObjectBoxHarness(tempDir, profile.id);
        try {
          runs.add(await runAppBenchmarkSuite(harness: obxHarness, dataset: dataset, onProgress: print));
        } finally {
          await obxHarness.dispose();
        }
      }
    } finally {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    }

    final payload = {
      'schemaVersion': 1,
      'platform': 'native_host',
      'platformLabel': 'Native Host (${Platform.operatingSystem} / ${Platform.numberOfProcessors} cores)',
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'environment': {
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'dartVersion': Platform.version.split(' ').first,
        'cpuCores': Platform.numberOfProcessors,
        'note': 'Apple Silicon macOS host VM baseline (not a shipped desktop target; Windows/Linux desktop nuances documented separately).',
      },
      'runs': runs,
    };

    final outFile = File(outPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    print('Wrote standardized native benchmark results to ${outFile.path}');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
