import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:bluebubbles/services/backend/actions/video_upload_compat.dart';

const mixed = {'codec_name': 'h264', 'color_primaries': 'bt709', 'color_transfer': 'bt709', 'color_space': 'smpte170m'};
final compatible = {...mixed, 'color_space': 'bt709'};

class MediaTools {
  Map<String, String> source = mixed;
  Map<String, String> output = compatible;
  int probeCode = 0;
  int conversionCode = 0;
  final calls = <(String, List<String>)>[];
  String? preparedPath;

  Future<MediaToolResult> run(String tool, List<String> arguments, Duration timeout) async {
    calls.add((tool, List.of(arguments)));
    if (tool == 'probe') {
      final stream = arguments.last == preparedPath ? output : source;
      return (
        code: probeCode,
        out: jsonEncode({
          'streams': [stream],
        }),
        err: '',
      );
    }
    preparedPath = arguments.last;
    await File(preparedPath!).writeAsBytes([1, 2, 3]);
    return (code: conversionCode, out: '', err: '');
  }

  Future<PreparedVideoUpload> prepare(String sourcePath, {bool windows = true}) => prepareVideoUpload(
    sourcePath,
    ffprobePath: 'probe',
    ffmpegPath: 'convert',
    supportedPlatform: windows,
    runTool: run,
  );
}

void main() {
  late Directory root;
  late File source;
  late MediaTools tools;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('bb-video-test-');
    source = File('${root.path}/source with spaces & quotes " .mp4');
    // A quote cannot be part of a Windows filename.
    if (Platform.isWindows) source = File('${root.path}/source with spaces & symbols.mp4');
    await source.writeAsBytes([9, 8, 7, 6]);
    tools = MediaTools();
  });

  tearDown(() async {
    if (tools.preparedPath != null) {
      final temporary = File(tools.preparedPath!).parent;
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
    await root.delete(recursive: true);
  });

  test('normalizes an upload copy, preserves source, and disposes only the copy', () async {
    final prepared = await tools.prepare(source.path);
    expect(prepared.path, isNot(source.path));
    expect(await source.readAsBytes(), [9, 8, 7, 6]);
    expect(await File(prepared.path).readAsBytes(), [1, 2, 3]);
    final command = tools.calls.singleWhere((call) => call.$1 == 'convert').$2;
    expect(command[command.indexOf('-i') + 1], source.path);
    expect(command[command.indexOf('-c') + 1], 'copy');
    expect(command[command.indexOf('-map') + 1], '0');
    expect(command, contains('h264_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1'));
    final outputDirectory = File(prepared.path).parent;
    await prepared.dispose();
    expect(await outputDirectory.exists(), isFalse);
    expect(await source.readAsBytes(), [9, 8, 7, 6]);
  });

  for (final metadata in [
    compatible,
    {...mixed, 'codec_name': 'hevc'},
    {...mixed, 'color_primaries': 'bt2020'},
    {...mixed, 'color_transfer': 'smpte2084'},
    {...mixed, 'color_space': 'bt2020nc'},
    <String, String>{'codec_name': 'h264'},
  ]) {
    test('preserves video with other or unspecified color descriptions: $metadata', () async {
      tools.source = metadata;
      final prepared = await tools.prepare(source.path);
      expect(prepared.path, source.path);
      expect(tools.calls.map((call) => call.$1), ['probe']);
      await prepared.dispose();
      expect(await source.exists(), isTrue);
    });
  }

  test('does not inspect non-Windows uploads or non-video attachments', () async {
    final result = await tools.prepare(source.path, windows: false);
    expect(result.path, source.path);
    for (final name in ['photo.jpg', 'photo.png', 'animation.gif', 'voice.caf', 'document.pdf']) {
      final prepared = await tools.prepare(name);
      expect(prepared.path, name);
    }
    expect(tools.calls, isEmpty);
  });

  test('rejects unreadable metadata without mutating or deleting the source', () async {
    tools.probeCode = 1;
    await expectLater(tools.prepare(source.path), throwsStateError);
    expect(tools.preparedPath, isNull);
    expect(await source.readAsBytes(), [9, 8, 7, 6]);
  });

  test('failed remux cleans its partial output and preserves source', () async {
    tools.conversionCode = 1;
    await expectLater(tools.prepare(source.path), throwsStateError);
    expect(await File(tools.preparedPath!).parent.exists(), isFalse);
    expect(await source.readAsBytes(), [9, 8, 7, 6]);
  });

  test('failed output verification cannot proceed to upload', () async {
    tools.output = mixed;
    await expectLater(tools.prepare(source.path), throwsStateError);
    expect(await File(tools.preparedPath!).parent.exists(), isFalse);
  });

  test('concurrent uploads have independent temporary copies', () async {
    final other = MediaTools();
    final results = await Future.wait([tools.prepare(source.path), other.prepare(source.path)]);
    expect(results[0].path, isNot(results[1].path));
    await results[0].dispose();
    expect(await File(results[1].path).exists(), isTrue);
    await results[1].dispose();
  });

  test('opted-in upload fails clearly when tools are absent', () async {
    await expectLater(
      prepareVideoUpload(source.path, supportedPlatform: true, findTool: (_) async => null),
      throwsA(isA<StateError>().having((error) => error.message, 'message', contains('requires FFmpeg and FFprobe'))),
    );
    expect(await source.readAsBytes(), [9, 8, 7, 6]);
  });

  test('finds packaged tools before PATH and supports quoted paths with spaces', () async {
    final app = await Directory('${root.path}/app').create();
    final packaged = await Directory('${app.path}/video-tools').create();
    final pathDirectory = await Directory('${root.path}/tools with spaces').create();
    final executable = await File('${pathDirectory.path}/ffprobe.exe').create();
    final onPath = await findVideoUploadTool(
      'ffprobe.exe',
      executableDirectory: app.path,
      searchPath: ';"${pathDirectory.path}";',
    );
    expect(await File(onPath!).resolveSymbolicLinks(), await executable.resolveSymbolicLinks());
    final preferred = await File('${packaged.path}/ffprobe.exe').create();
    final bundled = await findVideoUploadTool(
      'ffprobe.exe',
      executableDirectory: app.path,
      searchPath: pathDirectory.path,
    );
    expect(await File(bundled!).resolveSymbolicLinks(), await preferred.resolveSymbolicLinks());
    expect(await findVideoUploadTool('missing.exe', executableDirectory: app.path, searchPath: ''), isNull);
  });
}
