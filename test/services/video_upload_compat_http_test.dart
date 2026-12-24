import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/backend/actions/send_message_actions.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/attachment_api.dart';
import 'package:bluebubbles/services/network/http_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

class CatalinaSettings extends SettingsService {
  @override
  ServerDetails get serverDetails =>
      const ServerDetails(macOSVersion: 10, macOSMinorVersion: 15, serverVersion: '1.9.12', serverVersionCode: 1);
}

/// Consume Dio's real multipart body without opening a network connection.
/// Only the deterministic fields produced by MessageApi are parsed here.
class CapturingUploadAdapter implements HttpClientAdapter {
  final payload = BytesBuilder(copy: false);
  final routes = <String>[];
  final names = <String>[];
  final indexes = <int>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = BytesBuilder(copy: false);
    await for (final bytes in requestStream!) {
      body.add(bytes);
    }
    final raw = body.takeBytes();
    routes.add(options.uri.path);
    if (options.uri.path.endsWith('/message/multipart')) {
      final request = jsonDecode(utf8.decode(raw)) as Map;
      expect((request['parts'] as List).single['attachment'], '/local-staged-video.mp4');
      return ResponseBody.fromString(
        '{"status":200,"data":{"guid":"local-test-message"}}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    final text = latin1.decode(raw);
    final contentType = options.contentType!;
    final boundary = RegExp(r'boundary=([^;]+)').firstMatch(contentType)!.group(1)!;
    for (final part in text.split('--$boundary')) {
      final headersEnd = part.indexOf('\r\n\r\n');
      if (headersEnd < 0) continue;
      final headers = part.substring(0, headersEnd);
      final name = RegExp(r'name="([^"]+)"').firstMatch(headers)?.group(1);
      final value = part.substring(headersEnd + 4, part.length - 2);
      if (name == 'attachment' || name == 'chunk') {
        payload.add(latin1.encode(value));
        names.add(RegExp(r'filename="([^"]+)"').firstMatch(headers)!.group(1)!);
      } else if (name == 'chunkIndex') {
        indexes.add(int.parse(value));
      }
    }
    return ResponseBody.fromString(
      '{"status":200,"data":{"guid":"local-test-message","path":"/local-staged-video.mp4"}}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final inputPath = Platform.environment['BB_VIDEO_TEST_INPUT'];
  final enabled = Platform.isWindows && inputPath != null;
  final skip = enabled ? false : 'Opt-in Windows check: set BB_VIDEO_TEST_INPUT to a local mixed-tag H.264 MP4.';

  for (final mode in ['single', 'chunked', 'multiple']) {
    final chunked = mode == 'chunked';
    test(
      'real Windows media tools and $mode upload path',
      () async {
        final source = File(inputPath!);
        final originalBytes = await source.readAsBytes();
        final settings = CatalinaSettings()..settings = Settings();
        settings.settings.catalinaVideoCompatibility.value = true;
        // .invalid cannot route to a real server. The adapter below consumes every request.
        settings.settings.serverAddress.value = 'http://video-test.invalid';
        final adapter = CapturingUploadAdapter();
        final http = HttpService()
          ..dio = Dio(
            BaseOptions(sendTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 20)),
          );
        http.dio.httpClientAdapter = adapter;
        http.message = MessageApi(http);
        http.attachment = AttachmentApi(http);
        GetIt.I.registerSingleton<SettingsService>(settings);
        GetIt.I.registerSingleton<HttpService>(http);
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
        final events = ReceivePort()..listen((_) {});
        IsolateEventEmitter.setSendPort(events.sendPort);
        final directory = await Directory.systemTemp.createTemp('bb-upload-platform-check-');
        try {
          final response = mode == 'multiple'
              ? await SendMessageActions.sendMultiAttachmentMessage({
                  'chatGuid': 'iMessage;-;local-test-only',
                  'tempGuid': 'local-upload-only',
                  'files': [
                    {'guid': 'local-attachment', 'path': source.path, 'name': 'test-video.mp4'},
                  ],
                })
              : await SendMessageActions.sendAttachmentMessage({
                  'chatGuid': 'iMessage;-;local-test-only',
                  'tempGuid': 'local-upload-only',
                  'filePath': source.path,
                  'fileName': 'test-video.mp4',
                  'fileSize': await source.length(),
                  'chunked': chunked,
                });
          expect((response['data'] as Map)['guid'], 'local-test-message');
          expect(adapter.names, everyElement('test-video.mp4'));
          if (mode == 'multiple') {
            expect(adapter.routes, ['/api/v1/attachment/upload', '/api/v1/message/multipart']);
          } else if (chunked) {
            expect(adapter.routes, everyElement('/api/v1/message/attachment/chunk'));
            expect(adapter.indexes, List.generate(adapter.indexes.length, (index) => index));
          } else {
            expect(adapter.routes, ['/api/v1/message/attachment']);
          }
          final received = File('${directory.path}/received.mp4');
          await received.writeAsBytes(adapter.payload.takeBytes());
          final probe = await Process.run('ffprobe', [
            '-v',
            'error',
            '-select_streams',
            'v:0',
            '-show_entries',
            'stream=codec_name,color_space,color_primaries,color_transfer',
            '-of',
            'json',
            received.path,
          ]);
          expect(probe.exitCode, 0);
          final stream = (jsonDecode(probe.stdout as String)['streams'] as List).first;
          expect(stream['codec_name'], 'h264');
          expect(stream['color_space'], 'bt709');
          expect(stream['color_primaries'], 'bt709');
          expect(stream['color_transfer'], 'bt709');
          expect(await source.readAsBytes(), orderedEquals(originalBytes));
        } finally {
          events.close();
          http.dio.close(force: true);
          await GetIt.I.reset();
          await directory.delete(recursive: true);
        }
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
