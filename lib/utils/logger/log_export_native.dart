import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:bluebubbles/utils/logger/log_entry_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

/// How long the merge gets before it's killed and left out of the export.
const Duration _mergeTimeout = Duration(minutes: 2);

/// Compresses all non-empty `.log` and `.dmp` files in [logDirPath], plus a
/// merged cross-isolate timeline, into a dated zip file under [outputDirPath].
Future<String> compressLogFiles({
  required String logDirPath,
  required String outputDirPath,
  required void Function(String message, {Object? error, StackTrace? trace}) onWarn,
}) async {
  final Directory logDir = Directory(logDirPath);
  if (!logDir.existsSync()) {
    throw Exception("Log directory does not exist");
  }

  final date = DateTime.now().toIso8601String().split('T').first;
  final File zippedLogFile = File(join(outputDirPath, "bluebubbles-logs-$date.zip"));
  if (zippedLogFile.existsSync()) zippedLogFile.deleteSync();

  // Skips the latest files Clear Logs emptied. .dmp files are Windows crash dumps that WER writes here.
  final List<File> logFiles = logDir
      .listSync()
      .whereType<File>()
      .where((file) => (file.path.endsWith(".log") || file.path.endsWith(".dmp")) && file.lengthSync() > 0)
      .toList();

  if (logFiles.isEmpty) {
    throw Exception("No log files found to compress");
  }

  final List<String> logPaths = logFiles.map((file) => file.path).toList();

  final encoder = ZipFileEncoder();
  encoder.create(zippedLogFile.path);
  try {
    for (final logPath in logPaths) {
      await encoder.addFile(File(logPath));
    }
    await _addMergedLog(encoder, logDir.path, outputDirPath, onWarn: onWarn);
  } finally {
    await encoder.close();
  }

  return zippedLogFile.path;
}

/// Adds every log file merged into one timeline, since the per-isolate files are hard to follow on their own.
/// Best-effort: the raw files are already in the zip, so a failed merge leaves it out rather than failing the export.
Future<void> _addMergedLog(
  ZipFileEncoder encoder,
  String logDir,
  String outputDirPath, {
  required void Function(String message, {Object? error, StackTrace? trace}) onWarn,
}) async {
  final File mergedFile = File(join(outputDirPath, "bluebubbles-merged.log"));
  try {
    await _writeMergedLogInIsolate(logDir, mergedFile.path);
    await encoder.addFile(mergedFile);
  } catch (e, stackTrace) {
    onWarn("Leaving the merged log out of the export", error: e, trace: stackTrace);
  } finally {
    try {
      if (mergedFile.existsSync()) mergedFile.deleteSync();
    } catch (_) {}
  }
}

/// Runs [_writeMergedLog] in a short-lived isolate of its own, which exits once it's done. The merge reads every
/// log file and needs nothing but their paths, so it doesn't tie up the UI or depend on the GlobalIsolate.
/// Throws a [TimeoutException] after [_mergeTimeout], once the isolate is killed.
Future<void> _writeMergedLogInIsolate(String logDir, String outPath) async {
  final port = ReceivePort();
  final Isolate isolate;
  try {
    isolate = await Isolate.spawn(
      _mergeLogEntry,
      (port.sendPort, logDir, outPath),
      onExit: port.sendPort,
      debugName: 'LogExport',
    );
  } catch (_) {
    port.close();
    rethrow;
  }
  // The entry point's result, or the onExit null if the isolate died first.
  final result = port.first;
  final Object? message;
  try {
    message = await result.timeout(_mergeTimeout);
  } on TimeoutException {
    isolate.kill(priority: Isolate.immediate);
    // Wait for it to exit, so the caller can delete the half-written file.
    await result.timeout(const Duration(seconds: 5), onTimeout: () => null);
    rethrow;
  }
  if (message is (String, String)) throw RemoteError(message.$1, message.$2);
  if (message != true) throw StateError("The log merge isolate exited without finishing");
}

/// The merge isolate's entry point: reports `true` on success, or the error and stack trace as strings.
Future<void> _mergeLogEntry((SendPort, String, String) args) async {
  final (resultPort, logDir, outPath) = args;
  Object result = true;
  try {
    await _writeMergedLog(logDir, outPath);
  } catch (e, stackTrace) {
    result = ('$e', '$stackTrace');
  }
  Isolate.exit(resultPort, result);
}

/// Writes every log file in [logDir], rotated ones included, to [outPath] as one timeline. Each isolate rotates on
/// its own schedule, so merging only the latest files would leave uneven coverage.
///
/// Each writer's files are already in time order, so they're streamed oldest first and the streams merged,
/// holding about one chunk per writer in memory rather than every file.
Future<void> _writeMergedLog(String logDir, String outPath) async {
  final sources = [for (final files in _logFilesByWriter(Directory(logDir))) _MergeSource(_readEntryBatches(files))];
  final sink = File(outPath).openWrite();
  try {
    for (final source in sources) {
      await source.load();
    }
    while (true) {
      // The earliest entry; ties go to the first source, so the output is deterministic.
      _MergeSource? next;
      for (final source in sources) {
        if (source.entry != null && (next == null || source.time.isBefore(next.time))) next = source;
      }
      if (next == null) break;
      sink.writeln(next.entry);
      if (!next.advanceInBatch()) {
        // Let the file catch up before reading more, so unwritten output doesn't pile up in memory.
        await sink.flush();
        await next.load();
      }
    }
  } finally {
    await sink.close();
    for (final source in sources) {
      await source.cancel();
    }
  }
}

/// [dir]'s log files grouped by writer (file prefix), each group oldest first: rotated files by the epoch in their
/// name, then the latest file. A file matching neither naming pattern is a group of its own.
List<List<File>> _logFilesByWriter(Directory dir) {
  final latestName = RegExp(r'^(.+)-latest\.log$');
  final rotatedName = RegExp(r'^(.+)-\d{4}-\d{2}-\d{2}-(\d+)\.log$');
  final groups = <String, List<(int, File)>>{};
  for (final file in dir.listSync().whereType<File>()) {
    final name = basename(file.path);
    if (!name.endsWith('.log')) continue;
    final latest = latestName.firstMatch(name);
    final rotated = latest == null ? rotatedName.firstMatch(name) : null;
    // The latest file sorts after every rotated one.
    final order = rotated == null ? 1 << 62 : int.parse(rotated.group(2)!);
    (groups[latest?.group(1) ?? rotated?.group(1) ?? name] ??= []).add((order, file));
  }
  return [
    for (final group in groups.values) [for (final (_, file) in group..sort((a, b) => a.$1.compareTo(b.$1))) file],
  ];
}

/// The entries of [files], in order, as one batch per chunk read.
Stream<List<String>> _readEntryBatches(List<File> files) async* {
  for (final file in files) {
    // Entries never span files, so each file is joined on its own, like the tail reader does.
    final joiner = LogEntryJoiner();
    // Decoded and split synchronously per chunk; a stream of lines would cost an async step per line.
    final input = const Utf8Decoder(
      allowMalformed: true,
    ).startChunkedConversion(const LineSplitter().startChunkedConversion(joiner));
    try {
      await for (final chunk in file.openRead()) {
        input.add(chunk);
        yield joiner.take();
      }
      input.close();
    } catch (e, stackTrace) {
      debugPrint('Error reading ${file.path}: $e\n$stackTrace');
    }
    joiner.close();
    yield joiner.take();
  }
}

/// One writer's entries during a merge. Entries arrive in batches, so only moving past the end of a batch is
/// asynchronous.
class _MergeSource {
  _MergeSource(Stream<List<String>> batches) : _batches = StreamIterator(batches);

  final StreamIterator<List<String>> _batches;
  List<String> _batch = const [];
  int _index = 0;

  /// The current entry, null once every batch is used up.
  String? entry;

  /// The current entry's timestamp.
  DateTime time = DateTime(0);

  /// Moves to the next entry in the current batch, returning false at the end of it; then call [load].
  bool advanceInBatch() {
    if (++_index >= _batch.length) return false;
    _setEntry(_batch[_index]);
    return true;
  }

  /// Moves to the first entry of the next non-empty batch.
  Future<void> load() async {
    while (await _batches.moveNext()) {
      _batch = _batches.current;
      _index = 0;
      if (_batch.isNotEmpty) {
        _setEntry(_batch.first);
        return;
      }
    }
    entry = null;
  }

  Future<void> cancel() => _batches.cancel();

  void _setEntry(String value) {
    entry = value;
    time = parseLogEntryTime(value);
  }
}
