import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A disposable upload copy. The caller's source file is never overwritten.
class PreparedVideoUpload {
  final String path;
  final Directory? _temporaryDirectory;

  PreparedVideoUpload(this.path, [this._temporaryDirectory]);

  Future<void> dispose() async {
    final directory = _temporaryDirectory;
    if (directory != null && await directory.exists()) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        // A Windows scanner can briefly retain a handle. Never turn a
        // completed send into an error because temporary cleanup was delayed.
      }
    }
  }
}

typedef MediaToolResult = ({int code, String out, String err});
typedef MediaToolRunner = Future<MediaToolResult> Function(String, List<String>, Duration);

Future<MediaToolResult> _runMediaTool(String executable, List<String> arguments, Duration timeout) async {
  final process = await Process.start(executable, arguments, runInShell: false);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  int code;
  try {
    code = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    process.kill();
    await process.exitCode;
    await Future.wait([output, errors]);
    throw StateError('Video compatibility check timed out. No message was sent.');
  }
  return (code: code, out: await output, err: await errors);
}

Map<String, dynamic>? _firstVideoStream(String output) {
  final report = jsonDecode(output) as Map<String, dynamic>;
  final streams = report['streams'] as List?;
  if (streams == null || streams.isEmpty) return null;
  return Map<String, dynamic>.from(streams.first as Map);
}

/// Fix the demonstrated Catalina H.264 color-tag conflict without re-encoding.
/// All other metadata combinations, codecs and attachment types are unchanged.
Future<PreparedVideoUpload> prepareVideoUpload(
  String path, {
  void Function(String)? onLog,
  String? ffmpegPath,
  String? ffprobePath,
  bool? supportedPlatform,
  MediaToolRunner? runTool,
  Future<String?> Function(String)? findTool,
}) async {
  final original = PreparedVideoUpload(path);
  if (!(supportedPlatform ?? Platform.isWindows) || !RegExp(r'\.(mp4|m4v|mov)$', caseSensitive: false).hasMatch(path)) {
    return original;
  }

  final locate = findTool ?? findVideoUploadTool;
  final probe = ffprobePath ?? await locate('ffprobe.exe');
  final converter = ffmpegPath ?? await locate('ffmpeg.exe');
  if (probe == null || converter == null) {
    throw StateError(
      'Catalina video compatibility requires FFmpeg and FFprobe. '
      'Install both on Windows PATH or turn off Video Color Compatibility. '
      'The original file was not changed and no message was sent.',
    );
  }
  final execute = runTool ?? _runMediaTool;
  final probeArgs = [
    '-v',
    'error',
    '-select_streams',
    'v:0',
    '-show_entries',
    'stream=codec_name,color_space,color_transfer,color_primaries',
    '-of',
    'json',
    path,
  ];
  final inspected = await execute(probe, probeArgs, const Duration(seconds: 20));
  if (inspected.code != 0) {
    throw StateError(
      'Could not inspect video compatibility. '
      'The original file was not changed and no message was sent.',
    );
  }
  final stream = _firstVideoStream(inspected.out);
  if (stream == null ||
      stream['codec_name'] != 'h264' ||
      stream['color_primaries'] != 'bt709' ||
      stream['color_transfer'] != 'bt709' ||
      stream['color_space'] != 'smpte170m') {
    return original;
  }

  final temporaryDirectory = await Directory.systemTemp.createTemp('bluebubbles-video-compat-');
  final extension = RegExp(r'\.(mp4|m4v|mov)$', caseSensitive: false).firstMatch(path)!.group(0)!.toLowerCase();
  final prepared = PreparedVideoUpload(
    '${temporaryDirectory.path}${Platform.pathSeparator}upload$extension',
    temporaryDirectory,
  );
  try {
    final converted = await execute(converter, [
      '-hide_banner',
      '-loglevel',
      'error',
      '-nostdin',
      '-n',
      '-i',
      path,
      '-map',
      '0',
      '-c',
      'copy',
      '-bsf:v:0',
      'h264_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1',
      '-colorspace:v:0',
      'bt709',
      '-color_primaries:v:0',
      'bt709',
      '-color_trc:v:0',
      'bt709',
      '-movflags',
      '+faststart',
      prepared.path,
    ], const Duration(minutes: 2));
    if (converted.code != 0 || !await File(prepared.path).exists() || await File(prepared.path).length() == 0) {
      throw StateError(
        'Could not normalize video color metadata. '
        'The original file was not changed and no message was sent.',
      );
    }
    final checked = await execute(probe, [
      ...probeArgs.take(probeArgs.length - 1),
      prepared.path,
    ], const Duration(seconds: 20));
    final corrected = checked.code == 0 ? _firstVideoStream(checked.out) : null;
    if (corrected == null ||
        corrected['codec_name'] != 'h264' ||
        corrected['color_primaries'] != 'bt709' ||
        corrected['color_transfer'] != 'bt709' ||
        corrected['color_space'] != 'bt709') {
      throw StateError('Video color-metadata verification failed. No message was sent.');
    }
    onLog?.call(
      '[VideoUploadCompat] Normalized conflicting H.264 color tags '
      'in a temporary upload copy; video and audio were not re-encoded.',
    );
    return prepared;
  } catch (_) {
    await prepared.dispose();
    rethrow;
  }
}

/// Prefer a packaged tool if present, otherwise use the configured Windows PATH.
Future<String?> findVideoUploadTool(String name, {String? executableDirectory, String? searchPath}) async {
  final bundled = File(
    '${executableDirectory ?? File(Platform.resolvedExecutable).parent.path}'
    '${Platform.pathSeparator}video-tools${Platform.pathSeparator}$name',
  );
  if (await bundled.exists()) return bundled.path;
  final directories = searchPath ?? Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
  for (final entry in directories.split(';')) {
    final directory = entry.trim().replaceAll(RegExp(r'^"|"$'), '');
    if (directory.isEmpty) continue;
    final candidate = File('$directory${Platform.pathSeparator}$name');
    if (await candidate.exists()) return candidate.path;
  }
  return null;
}
