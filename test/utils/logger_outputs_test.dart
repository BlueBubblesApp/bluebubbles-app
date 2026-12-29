import 'dart:convert';

import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/utils/logger/outputs/file_output_wrapper.dart';
import 'package:bluebubbles/utils/logger/outputs/log_stream_output.dart';
import 'package:bluebubbles/utils/logger/outputs/rotating_file_output.dart';
import 'package:bluebubbles/utils/logger/task_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart' as pkg_logger;
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

pkg_logger.OutputEvent _makeEvent(List<String> lines, {pkg_logger.Level level = pkg_logger.Level.info}) {
  return pkg_logger.OutputEvent(
    pkg_logger.LogEvent(level, lines.join('\n')),
    List<String>.from(lines),
  );
}

class _RecordingLogOutput extends pkg_logger.LogOutput {
  final List<List<String>> capturedLines = [];
  final List<pkg_logger.Level> capturedLevels = [];
  int initCalls = 0;
  int destroyCalls = 0;
  bool throwOnOutput = false;

  @override
  Future<void> init() async {
    initCalls++;
  }

  @override
  void output(pkg_logger.OutputEvent event) {
    capturedLevels.add(event.level);
    capturedLines.add(List<String>.from(event.lines));
    if (throwOnOutput) {
      throw StateError('disk full');
    }
  }

  @override
  Future<void> destroy() async {
    destroyCalls++;
  }
}

void main() {
  group('RotatingFileOutput', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('bb_rotating_log_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('creates nested directory + latest file, appends multi-line events, and recovers from external truncation without zero-padding', () async {
      final logDir = p.join(tempDir.path, 'nested', 'logs');
      final out = RotatingFileOutput(
        dirPath: logDir,
        filePrefix: 'bluebubbles',
        maxFileSizeKB: 64,
        maxRotatedFilesCount: 3,
      );

      // Output before init() is a safe no-op
      out.output(_makeEvent(['ignored before init']));

      await out.init();
      // Second init() is idempotent
      await out.init();

      final latest = File(p.join(logDir, 'bluebubbles-latest.log'));
      expect(latest.existsSync(), isTrue);

      // Empty event is ignored
      out.output(_makeEvent([]));
      expect(latest.readAsStringSync(), isEmpty);

      // Multi-line event written cleanly
      out.output(_makeEvent(['line 1', 'line 2']));
      out.output(_makeEvent(['line 3']));
      expect(latest.readAsStringSync(), 'line 1\nline 2\nline 3\n');

      // Simulate BaseLogger.clearLogs() truncating the file externally while handle stays open
      latest.writeAsBytesSync([]);
      expect(latest.lengthSync(), 0);

      // Next write must seek to lengthSync() (0) so no leading NUL bytes are written
      out.output(_makeEvent(['after truncate']));
      final bytesAfterTruncate = latest.readAsBytesSync();
      expect(bytesAfterTruncate.contains(0), isFalse);
      expect(utf8.decode(bytesAfterTruncate), 'after truncate\n');

      await out.destroy();
    });

    test('rotates when size threshold is exceeded, prunes oldest rotated files for its prefix only, and writes cleanly afterward', () async {
      final out = RotatingFileOutput(
        dirPath: tempDir.path,
        filePrefix: 'bluebubbles',
        maxFileSizeKB: 1, // 1024 bytes
        maxRotatedFilesCount: 2,
      );

      // Pre-seed 3 existing rotated files with distinct modified timestamps + 1 other isolate's rotated file
      final old1 = File(p.join(tempDir.path, 'bluebubbles-2026-01-01-1000001.log'))..writeAsStringSync('old1\n');
      final old2 = File(p.join(tempDir.path, 'bluebubbles-2026-01-02-1000002.log'))..writeAsStringSync('old2\n');
      final old3 = File(p.join(tempDir.path, 'bluebubbles-2026-01-03-1000003.log'))..writeAsStringSync('old3\n');
      final otherIsolate = File(p.join(tempDir.path, 'bluebubbles-globalisolate-2026-01-01-1000000.log'))
        ..writeAsStringSync('other isolate\n');

      old1.setLastModifiedSync(DateTime.utc(2026, 1, 1));
      old2.setLastModifiedSync(DateTime.utc(2026, 1, 2));
      old3.setLastModifiedSync(DateTime.utc(2026, 1, 3));
      otherIsolate.setLastModifiedSync(DateTime.utc(2025, 1, 1));

      await out.init();

      // Write payload exceeding 1024 bytes to trigger rotation
      final bigLine = 'A' * 1100;
      out.output(_makeEvent([bigLine]));

      final latest = File(p.join(tempDir.path, 'bluebubbles-latest.log'));
      expect(latest.lengthSync(), 0);

      // Matching rotated files pruned to maxRotatedFilesCount (2): old1 & old2 removed, old3 + newly rotated kept
      final ownRotated = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'^bluebubbles-\d{4}-\d{2}-\d{2}-\d+\.log$').hasMatch(p.basename(f.path)))
          .toList();
      expect(ownRotated.length, 2);
      expect(old1.existsSync(), isFalse);
      expect(old2.existsSync(), isFalse);
      expect(old3.existsSync(), isTrue);

      final newlyRotated = ownRotated.firstWhere((f) => f.path != old3.path);
      expect(newlyRotated.readAsStringSync(), '$bigLine\n');

      // Other isolate's rotated file must never be pruned
      expect(otherIsolate.existsSync(), isTrue);

      // Subsequent write after rotation starts at byte 0 with zero NUL padding
      out.output(_makeEvent(['post-rotation']));
      final postBytes = latest.readAsBytesSync();
      expect(postBytes.contains(0), isFalse);
      expect(utf8.decode(postBytes), 'post-rotation\n');

      await out.destroy();
    });

    test('removes stale .tmp rotation copies older than 1 minute on init while preserving recent and unrelated copies', () async {
      final staleCopy = File(p.join(tempDir.path, 'bluebubbles-2026-01-01-1000001.log.12345.tmp'))
        ..writeAsStringSync('crashed copy');
      staleCopy.setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));

      final freshCopy = File(p.join(tempDir.path, 'bluebubbles-2026-01-01-1000002.log.67890.tmp'))
        ..writeAsStringSync('in progress copy');

      final otherPrefixStale = File(p.join(tempDir.path, 'other-2026-01-01-1000001.log.11111.tmp'))
        ..writeAsStringSync('other prefix');
      otherPrefixStale.setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));

      final out = RotatingFileOutput(dirPath: tempDir.path, filePrefix: 'bluebubbles');
      await out.init();

      expect(staleCopy.existsSync(), isFalse);
      expect(freshCopy.existsSync(), isTrue);
      expect(otherPrefixStale.existsSync(), isTrue);

      await out.destroy();
    });

    test('destroy() is idempotent, allows clean re-init, and swallows filesystem errors safely', () async {
      final out = RotatingFileOutput(dirPath: tempDir.path, filePrefix: 'safe');

      // Destroy before init does not throw
      await out.destroy();

      await out.init();
      out.output(_makeEvent(['before destroy']));
      await out.destroy();
      await out.destroy(); // double destroy is safe

      // Output after destroy is ignored
      out.output(_makeEvent(['after destroy']));
      final latest = File(p.join(tempDir.path, 'safe-latest.log'));
      expect(latest.readAsStringSync(), 'before destroy\n');

      // Re-init appends cleanly
      await out.init();
      out.output(_makeEvent(['reinitialized']));
      expect(latest.readAsStringSync(), 'before destroy\nreinitialized\n');
      await out.destroy();

      // Invalid dirPath (points at an existing regular file) must not throw during init/output/destroy
      final blockingFile = File(p.join(tempDir.path, 'not_a_dir'))..writeAsStringSync('file');
      final broken = RotatingFileOutput(dirPath: blockingFile.path, filePrefix: 'broken');
      await broken.init();
      broken.output(_makeEvent(['never crashes']));
      await broken.destroy();
    });
  });

  group('FileOutputWrapper', () {
    test('strips ANSI sequences, restores original event lines even on error, and delegates lifecycle calls', () async {
      final inner = _RecordingLogOutput();
      final wrapper = FileOutputWrapper(inner);

      await wrapper.init();
      expect(inner.initCalls, 1);

      final coloredLines = [
        '\x1B[38;5;196m2026-01-01 [ERROR] Boom\x1B[0m',
        '\x1B[1;33mDetails:\x1B[0m plain text',
      ];
      final event = _makeEvent(coloredLines, level: pkg_logger.Level.error);

      wrapper.output(event);

      // Wrapped output received cleaned lines
      expect(inner.capturedLines.single, [
        '2026-01-01 [ERROR] Boom',
        'Details: plain text',
      ]);
      // Original event.lines were restored for downstream outputs (e.g. console)
      expect(event.lines, coloredLines);

      // Even when wrapped output throws, original lines are still restored in finally
      inner.throwOnOutput = true;
      expect(() => wrapper.output(event), throwsStateError);
      expect(event.lines, coloredLines);

      await wrapper.destroy();
      expect(inner.destroyCalls, 1);
    });

    test('integrates with RotatingFileOutput to persist ANSI-free UTF-8 logs', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_wrapper_int_');
      try {
        final rotating = RotatingFileOutput(dirPath: tempDir.path, filePrefix: 'wrapped');
        final wrapper = FileOutputWrapper(rotating);
        await wrapper.init();

        wrapper.output(_makeEvent(['\x1B[32mHello\x1B[0m \x1B[1mWorld\x1B[0m']));
        await wrapper.destroy();

        final contents = File(p.join(tempDir.path, 'wrapped-latest.log')).readAsStringSync();
        expect(contents, 'Hello World\n');
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });
  });

  group('LogStreamOutput & asyncTaskLogger', () {
    late BaseLogger baseLogger;

    setUp(() {
      baseLogger = BaseLogger();
      GetIt.I.registerSingleton<BaseLogger>(baseLogger);
    });

    tearDown(() async {
      await baseLogger.logStream.close();
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('LogStreamOutput broadcasts joined multi-line events and respects listener cancellation', () async {
      final output = LogStreamOutput();
      final receivedA = <String>[];
      final receivedB = <String>[];

      final subA = baseLogger.logStream.stream.listen(receivedA.add);
      final subB = baseLogger.logStream.stream.listen(receivedB.add);

      output.output(_makeEvent(['line 1', 'line 2']));
      await Future<void>.delayed(Duration.zero);

      expect(receivedA, ['line 1\nline 2']);
      expect(receivedB, ['line 1\nline 2']);

      // Cancelling A stops delivery to A while B continues receiving
      await subA.cancel();
      output.output(_makeEvent(['line 3']));
      await Future<void>.delayed(Duration.zero);

      expect(receivedA, ['line 1\nline 2']);
      expect(receivedB, ['line 1\nline 2', 'line 3']);

      await subB.cancel();
    });

    test('asyncTaskLogger routes ERROR/WARN/EXEC/INFO/unknown to the right BaseLogger levels with error & trace', () {
      final recorder = _RecordingLogOutput();
      // Set currentOutput BEFORE showColors/currentLevel so createLogger() doesn't evaluate defaultOutput -> FilesystemSvc
      baseLogger.currentOutput = recorder;
      baseLogger.showColors = false;
      baseLogger.currentLevel = pkg_logger.Level.trace;

      // Clear the "Setting log level" info line emitted by the currentLevel setter
      recorder.capturedLevels.clear();
      recorder.capturedLines.clear();

      final err = StateError('task failed');
      final trace = StackTrace.fromString('#0 myTask (package:test/task.dart:10:3)');

      asyncTaskLogger('ERROR', 'sync crashed', err, trace);
      asyncTaskLogger('WARN', 'slow query', 'timeout');
      asyncTaskLogger('EXEC', 'running worker');
      asyncTaskLogger('INFO', 'worker ready');
      asyncTaskLogger('OTHER', 'fallback debug');

      expect(recorder.capturedLevels, [
        pkg_logger.Level.error,
        pkg_logger.Level.warning,
        pkg_logger.Level.debug,
        pkg_logger.Level.debug,
        pkg_logger.Level.debug,
      ]);

      // Verify _MessageFirstPrinter puts the timestamped message line FIRST, before error/trace
      final errorLines = recorder.capturedLines[0];
      expect(errorLines.first, contains('[ERROR]'));
      expect(errorLines.first, contains('sync crashed'));
      expect(errorLines.join('\n'), contains('task failed'));
      expect(errorLines.join('\n'), contains('myTask'));

      expect(recorder.capturedLines[1].first, contains('[WARN]'));
      expect(recorder.capturedLines[1].first, contains('slow query'));
      expect(recorder.capturedLines[1].join('\n'), contains('timeout'));

      expect(recorder.capturedLines[2].first, contains('[DEBUG]'));
      expect(recorder.capturedLines[2].first, contains('running worker'));

      expect(recorder.capturedLines[3].first, contains('[DEBUG]'));
      expect(recorder.capturedLines[3].first, contains('worker ready'));

      expect(recorder.capturedLines[4].first, contains('[DEBUG]'));
      expect(recorder.capturedLines[4].first, contains('fallback debug'));
    });
  });
}
