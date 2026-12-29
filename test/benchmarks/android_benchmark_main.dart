// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app_workload_runner.dart';
import 'native_harnesses.dart';

/// Standalone Android AOT benchmark entrypoint.
///
/// Run on a connected Android device or emulator with:
///   `flutter run --profile --flavor beta -d <device-id> -t test/benchmarks/android_benchmark_main.dart`
///
/// Executes the exact same Drift (SQLite WAL) vs ObjectBox (LMDB JNI) app workloads
/// on real Android storage + ART/AOT runtime and prints chunked JSON to logcat/stdout.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  runApp(const _AndroidBenchmarkApp());
}

class _AndroidBenchmarkApp extends StatefulWidget {
  const _AndroidBenchmarkApp();

  @override
  State<_AndroidBenchmarkApp> createState() => _AndroidBenchmarkAppState();
}

class _AndroidBenchmarkAppState extends State<_AndroidBenchmarkApp> {
  String _status = 'Initializing Android DB benchmark...';

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  void _log(String line) {
    print('[BB_ANDROID_BENCH] $line');
    if (mounted) {
      setState(() => _status = line);
    }
  }

  Future<void> _run() async {
    try {
      final baseTmp = await getTemporaryDirectory();
      final tempDir = await Directory('${baseTmp.path}/bb_android_bench_${DateTime.now().millisecondsSinceEpoch}')
          .create(recursive: true);

      // Run standard 25k archive on Android so both engines complete comfortably in ~30-60s.
      const profile = BenchmarkProfile.standard25k;
      final dataset = GeneratedDataset.build(profile);
      final runs = <Map<String, dynamic>>[];

      try {
        final driftHarness = await createNativeDriftHarness(tempDir, profile.id);
        try {
          runs.add(await runAppBenchmarkSuite(harness: driftHarness, dataset: dataset, onProgress: _log));
        } finally {
          await driftHarness.dispose();
        }

        final obxHarness = await createNativeObjectBoxHarness(tempDir, profile.id);
        try {
          runs.add(await runAppBenchmarkSuite(harness: obxHarness, dataset: dataset, onProgress: _log));
        } finally {
          await obxHarness.dispose();
        }
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }

      final payload = {
        'schemaVersion': 1,
        'platform': 'android_arm64',
        'platformLabel': 'Android (${Platform.operatingSystemVersion})',
        'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'environment': {
          'os': Platform.operatingSystem,
          'osVersion': Platform.operatingSystemVersion,
          'dartVersion': Platform.version.split(' ').first,
          'cpuCores': Platform.numberOfProcessors,
          'buildMode': 'profile (AOT arm64)',
        },
        'runs': runs,
      };

      // Chunk JSON lines safely below Android logcat's 4KB line truncation limit.
      final encoded = jsonEncode(payload);
      print('<<<BB_BENCH_JSON_START>>>');
      const chunkSize = 800;
      for (var i = 0; i < encoded.length; i += chunkSize) {
        final end = (i + chunkSize < encoded.length) ? i + chunkSize : encoded.length;
        print('<<<BB_BENCH_CHUNK>>>${encoded.substring(i, end)}');
      }
      print('<<<BB_BENCH_JSON_END>>>');
      _log('Benchmark complete!');
    } catch (e, s) {
      print('<<<BB_BENCH_ERROR>>> $e\n$s');
      _log('Benchmark failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _status,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
