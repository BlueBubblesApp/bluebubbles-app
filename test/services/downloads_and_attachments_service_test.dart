import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env.dart' as env;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/api/attachment_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(
  RequestOptions options,
  Future<void>? cancelFuture,
);

/// Deterministic in-memory [HttpClientAdapter] that honors [cancelFuture] and
/// records every outgoing [RequestOptions] without touching the network.
class _MockHttpAdapter implements HttpClientAdapter {
  _MockHttpAdapter(this._handler);

  _AdapterHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _streamBytes(
  List<List<int>> chunks, {
  int statusCode = 200,
  String contentType = 'application/octet-stream',
  int? contentLength,
}) {
  final headers = <String, List<String>>{
    Headers.contentTypeHeader: [contentType],
    if (contentLength != null) Headers.contentLengthHeader: ['$contentLength'],
  };
  return ResponseBody(
    Stream<Uint8List>.fromIterable(chunks.map(Uint8List.fromList)),
    statusCode,
    headers: headers,
  );
}

ResponseBody _jsonResponse(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

/// Builds a tiny valid 1x1 GIF89a with a 0-centisecond Graphic Control Extension
/// delay so [fixSpeedyGifs] has a real zero-delay frame to rewrite to 0x0A.
Uint8List _makeZeroDelayGif() {
  return Uint8List.fromList([
    // Header: GIF89a
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
    // Logical Screen Descriptor: 1x1, GCT flag=1 (2 entries = 6 bytes)
    0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00,
    // Global Color Table: black, white
    0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
    // Graphic Control Extension: delay = 0x00 0x00 (offset 23..24)
    0x21, 0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00,
    // Image Descriptor: 1x1
    0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    // LZW min code size = 2, 1 sub-block of 2 bytes, terminator
    0x02, 0x02, 0x4C, 0x01, 0x00,
    // Trailer
    0x3B,
  ]);
}

Uint8List _makeValidPng(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgba8(32, 128, 220, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _makeValidTiff(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgba8(200, 64, 48, 255));
  return Uint8List.fromList(img.encodeTiff(image));
}

Future<void> _waitUntil(bool Function() predicate, {Duration timeout = const Duration(seconds: 2)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late FilesystemService filesystemSvc;
  late NativeMediaStore mediaStore;
  late ChatsService chatsSvc;
  late HttpService httpSvc;
  late _MockHttpAdapter adapter;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_dl_att_svc_test_');
    await GetIt.I.reset();
    Get.reset();
    env.isIsolateOverride = true;

    // Default to macOS desktop capabilities with local filesystem enabled.
    setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://mock.bb.local';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.settings.maxConcurrentDownloads.value = 2;
    settingsSvc.settings.autoDownload.value = false;
    settingsSvc.settings.autoSave.value = false;
    settingsSvc.settings.previewImageQuality.value = 0.5;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    mediaStore = NativeMediaStore(baseDirOverride: tempDir.path);
    GetIt.I.registerSingleton<MediaStore>(mediaStore);

    await Database.init(testOverride: AppDatabase.inMemory());

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);
    GetIt.I.registerSingleton<OutgoingMessageHandler>(OutgoingMessageHandler());

    adapter = _MockHttpAdapter((_, _) async => _streamBytes([const <int>[]]));
    httpSvc = HttpService()..originOverride = 'https://mock.bb.local';
    httpSvc.dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        sendTimeout: const Duration(seconds: 5),
      ),
    )..httpClientAdapter = adapter;
    httpSvc.attachment = AttachmentApi(httpSvc);
    httpSvc.message = MessageApi(httpSvc);
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    // Ensure fresh GetX singletons for each test so top-level getters resolve cleanly.
    AttachmentDownloader = Get.put(AttachmentDownloadService());
    AttachmentsSvc = Get.put(AttachmentsService());
  });

  tearDown(() async {
    env.isIsolateOverride = false;
    setCapabilitiesForTesting(null);
    Get.reset();
    await Database.close();
    await GetIt.I.reset();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('AttachmentDownloadService & AttachmentDownloadController — Lifecycle & Deduplication', () {
    test('downloads native attachment via .part atomic rename, persists DB state, and resolves via NativeMediaStore', () async {
      final pngBytes = _makeValidPng(16, 12);
      final statesObserved = <AttachmentDownloadState>[];

      adapter.handler = (options, _) async {
        expect(options.path, endsWith('/api/v1/attachment/att-native-1/download'));
        expect(options.responseType, ResponseType.stream);
        return _streamBytes(
          [pngBytes.sublist(0, pngBytes.length ~/ 2), pngBytes.sublist(pngBytes.length ~/ 2)],
          contentType: 'image/png',
          contentLength: pngBytes.length,
        );
      };

      final attachment = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-native-1',
          transferName: 'photo.png',
          mimeType: 'image/png',
          totalBytes: pngBytes.length,
          isDownloaded: false,
        ),
      );

      final completed = Completer<PlatformFile>();
      final controller = AttachmentDownloader.startDownload(
        attachment,
        onComplete: (file) {
          if (!completed.isCompleted) completed.complete(file);
        },
      );
      final sub = controller.state.listen(statesObserved.add);

      final file = await completed.future.timeout(const Duration(seconds: 2));
      await _waitUntil(() => !AttachmentDownloader.downloaders.contains('att-native-1'));
      await sub.cancel();

      expect(controller.state.value, AttachmentDownloadState.complete);
      expect(statesObserved, containsAllInOrder([AttachmentDownloadState.processing, AttachmentDownloadState.complete]));
      expect(controller.progress.value, 1.0);
      expect(file.path, attachment.path);
      expect(file.size, pngBytes.length);
      expect(File(attachment.path).existsSync(), isTrue);
      expect(File('${attachment.path}.part').existsSync(), isFalse);
      expect(File(attachment.path).readAsBytesSync(), equals(pngBytes));

      // Persisted in Drift DB with extracted PNG dimensions.
      final persisted = await AttachmentRepo.findByGuid('att-native-1');
      expect(persisted, isNotNull);
      expect(persisted!.isDownloaded, isTrue);
      expect(persisted.width, 16);
      expect(persisted.height, 12);
      expect(persisted.metadata?['_orientation_processed'], isTrue);

      // MediaStore resolves the written file cleanly.
      final source = mediaStore.resolveAttachmentSource(persisted);
      expect(source, isA<LocalFileAttachmentSource>());
      expect((source as LocalFileAttachmentSource).filePath, attachment.path);

      // Cleaned up from queue and GetX registry.
      expect(AttachmentDownloader.getController('att-native-1'), isNull);
      expect(Get.isRegistered<AttachmentDownloadController>(tag: 'att-native-1'), isFalse);
    });

    test('deduplicates concurrent startDownload calls for the same GUID and notifies all callbacks even if one throws', () async {
      final gate = Completer<void>();
      final payload = Uint8List.fromList(utf8.encode('hello attachment bytes'));

      adapter.handler = (options, _) async {
        await gate.future;
        return _streamBytes([payload], contentType: 'text/plain', contentLength: payload.length);
      };

      final attachment = Attachment(
        guid: 'att-dedup-1',
        transferName: 'note.txt',
        mimeType: 'text/plain',
        totalBytes: payload.length,
      );

      final events = <String>[];
      final done = Completer<void>();

      final c1 = AttachmentDownloader.startDownload(
        attachment,
        onComplete: (_) {
          events.add('cb1-throws');
          throw StateError('consumer bug');
        },
      );
      final c2 = AttachmentDownloader.startDownload(
        attachment,
        onComplete: (pf) {
          events.add('cb2:${pf.size}');
          if (!done.isCompleted) done.complete();
        },
      );

      expect(identical(c1, c2), isTrue);
      expect(AttachmentDownloader.getController('att-dedup-1'), same(c1));
      expect(AttachmentDownloader.getController(null), isNull);
      await _waitUntil(() => adapter.requests.length == 1);
      expect(adapter.requests, hasLength(1));

      gate.complete();
      await done.future.timeout(const Duration(seconds: 2));
      await _waitUntil(() => !AttachmentDownloader.downloaders.contains('att-dedup-1'));

      expect(events, equals(['cb1-throws', 'cb2:${payload.length}']));
      expect(adapter.requests, hasLength(1));
    });

    test('setProgress clamps NaN, negative, infinity, and >1 values safely', () {
      final controller = AttachmentDownloadController(
        attachment: Attachment(guid: 'att-progress-1', transferName: 'x.bin'),
      );

      controller.setProgress(double.nan);
      expect(controller.progress.value, 0);

      controller.setProgress(-0.4);
      expect(controller.progress.value, 0);

      controller.setProgress(double.infinity);
      expect(controller.progress.value, 1.0);

      controller.setProgress(double.negativeInfinity);
      expect(controller.progress.value, 1.0);

      controller.setProgress(2.5);
      expect(controller.progress.value, 1.0);

      controller.setProgress(0.37);
      expect(controller.progress.value, closeTo(0.37, 1e-9));
    });

    test('web download stores bytes in memory, sets webUrl, and rewrites zero-delay GIF frames', () async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final rawGif = _makeZeroDelayGif();
      expect(rawGif[23], 0x00); // delay lo starts at 0

      adapter.handler = (options, _) async {
        expect(options.responseType, ResponseType.bytes);
        return ResponseBody.fromBytes(
          rawGif,
          200,
          headers: {
            Headers.contentTypeHeader: ['image/gif'],
            Headers.contentLengthHeader: ['${rawGif.length}'],
          },
        );
      };

      final attachment = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-web-gif',
          transferName: 'fast.gif',
          mimeType: 'image/gif',
          totalBytes: rawGif.length,
        ),
      );

      final done = Completer<PlatformFile>();
      AttachmentDownloader.startDownload(attachment, onComplete: done.complete);
      final pf = await done.future.timeout(const Duration(seconds: 2));

      expect(pf.path, isNull);
      expect(pf.bytes, isNotNull);
      expect(pf.bytes![23], 0x0A); // rewritten by fixSpeedyGifs
      expect(attachment.bytes, equals(pf.bytes));
      expect(attachment.webUrl, contains('/api/v1/attachment/att-web-gif/download'));
      expect(attachment.isDownloaded, isTrue);
    });

    test('native GIF download applies fixSpeedyGifs on .part before atomic rename', () async {
      final rawGif = _makeZeroDelayGif();
      adapter.handler = (_, _) async => _streamBytes(
            [rawGif],
            contentType: 'image/gif',
            contentLength: rawGif.length,
          );

      final attachment = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-native-gif',
          transferName: 'anim.gif',
          mimeType: 'image/gif',
          totalBytes: rawGif.length,
        ),
      );

      final done = Completer<PlatformFile>();
      AttachmentDownloader.startDownload(attachment, onComplete: done.complete);
      await done.future.timeout(const Duration(seconds: 2));

      final onDisk = File(attachment.path).readAsBytesSync();
      expect(onDisk[23], 0x0A);
      expect(File('${attachment.path}.part').existsSync(), isFalse);
    });
  });

  group('AttachmentDownloadService — Concurrency, Priority, Cancellation & Teardown', () {
    test('enforces maxConcurrentDownloads and promotes queued items as slots free up', () async {
      settingsSvc.settings.maxConcurrentDownloads.value = 2;
      final gates = <String, Completer<void>>{
        'q-1': Completer<void>(),
        'q-2': Completer<void>(),
        'q-3': Completer<void>(),
        'q-4': Completer<void>(),
      };

      adapter.handler = (options, _) async {
        final guid = options.path.split('/attachment/').last.split('/').first;
        await gates[guid]!.future;
        return _streamBytes([utf8.encode(guid)], contentType: 'text/plain', contentLength: guid.length);
      };

      final controllers = <String, AttachmentDownloadController>{};
      for (final guid in gates.keys) {
        controllers[guid] = AttachmentDownloader.startDownload(
          Attachment(guid: guid, transferName: '$guid.txt', mimeType: 'text/plain', totalBytes: guid.length),
        );
      }

      // Only 2 should be downloading; the remaining 2 stay queued.
      expect(controllers['q-1']!.state.value, AttachmentDownloadState.downloading);
      expect(controllers['q-2']!.state.value, AttachmentDownloadState.downloading);
      expect(controllers['q-3']!.state.value, AttachmentDownloadState.queued);
      expect(controllers['q-4']!.state.value, AttachmentDownloadState.queued);
      await _waitUntil(() => adapter.requests.length == 2);
      expect(adapter.requests, hasLength(2));

      // Release q-1 -> q-3 immediately starts downloading.
      gates['q-1']!.complete();
      await _waitUntil(() => controllers['q-3']!.state.value == AttachmentDownloadState.downloading);
      expect(controllers['q-4']!.state.value, AttachmentDownloadState.queued);

      // Release remaining.
      gates['q-2']!.complete();
      gates['q-3']!.complete();
      gates['q-4']!.complete();
      await _waitUntil(() => AttachmentDownloader.downloaders.isEmpty);
      for (final c in controllers.values) {
        expect(c.state.value, AttachmentDownloadState.complete);
      }
    });

    test('prioritizes queued downloads belonging to ChatsSvc.activeChat over other chats', () async {
      settingsSvc.settings.maxConcurrentDownloads.value = 1;
      final chatA = Chat(guid: 'iMessage;-;chatA', chatIdentifier: 'chatA');
      final chatB = Chat(guid: 'iMessage;-;chatB', chatIdentifier: 'chatB');
      final msgA = Message(guid: 'mA', chat: chatA);
      final msgB = Message(guid: 'mB', chat: chatB);

      final startOrder = <String>[];
      final gate1 = Completer<void>();
      adapter.handler = (options, _) async {
        final guid = options.path.split('/attachment/').last.split('/').first;
        startOrder.add(guid);
        if (guid == 'att-block') {
          await gate1.future;
        }
        return _streamBytes([utf8.encode(guid)], contentType: 'text/plain', contentLength: guid.length);
      };

      // Occupy the single slot with chatA's first attachment.
      AttachmentDownloader.startDownload(
        Attachment(guid: 'att-block', transferName: 'b.txt', mimeType: 'text/plain', message: msgA),
      );
      // Queue another chatA attachment first, then a chatB attachment second.
      AttachmentDownloader.startDownload(
        Attachment(guid: 'att-other', transferName: 'o.txt', mimeType: 'text/plain', message: msgA),
      );
      AttachmentDownloader.startDownload(
        Attachment(guid: 'att-active', transferName: 'a.txt', mimeType: 'text/plain', message: msgB),
      );

      // Mark chatB as active before releasing the blocking slot.
      chatsSvc.activeChat = ChatState(chatB);
      gate1.complete();

      await _waitUntil(() => AttachmentDownloader.downloaders.isEmpty);
      expect(startOrder, equals(['att-block', 'att-active', 'att-other']));
    });

    test('clearControllerForGuid cancels in-flight request, removes queue entry, and deletes partial .part file', () async {
      final attachment = Attachment(
        guid: 'att-cancel-1',
        transferName: 'large.bin',
        mimeType: 'application/octet-stream',
        totalBytes: 1024,
      );
      final partFile = File('${attachment.path}.part');
      final requestStarted = Completer<void>();

      adapter.handler = (options, cancelFuture) async {
        partFile.parent.createSync(recursive: true);
        partFile.writeAsBytesSync([1, 2, 3, 4]);
        requestStarted.complete();
        await cancelFuture;
        throw DioException.requestCancelled(requestOptions: options, reason: 'cancelled');
      };

      var errorCalled = false;
      final c = AttachmentDownloader.startDownload(
        attachment,
        onError: () => errorCalled = true,
      );
      await requestStarted.future;
      expect(partFile.existsSync(), isTrue);

      AttachmentDownloader.clearControllerForGuid('att-cancel-1');

      expect(AttachmentDownloader.getController('att-cancel-1'), isNull);
      expect(Get.isRegistered<AttachmentDownloadController>(tag: 'att-cancel-1'), isFalse);

      await _waitUntil(() => c.state.value == AttachmentDownloadState.error);
      expect(errorCalled, isTrue);
      expect(partFile.existsSync(), isFalse);
    });

    test('forceFresh: true supersedes an active controller cleanly when old request is cancelled', () async {
      final attachment = Attachment(
        guid: 'att-supersede',
        transferName: 'doc.txt',
        mimeType: 'text/plain',
        totalBytes: 5,
      );
      final firstStarted = Completer<void>();
      final secondGate = Completer<void>();
      var callCount = 0;

      adapter.handler = (options, cancelFuture) async {
        callCount++;
        if (callCount == 1) {
          firstStarted.complete();
          await cancelFuture;
          throw DioException.requestCancelled(requestOptions: options, reason: 'superseded');
        }
        await secondGate.future;
        return _streamBytes([utf8.encode('fresh')], contentType: 'text/plain', contentLength: 5);
      };

      final c1 = AttachmentDownloader.startDownload(attachment);
      await firstStarted.future;

      final c2Done = Completer<PlatformFile>();
      final c2 = AttachmentDownloader.startDownload(
        attachment,
        forceFresh: true,
        onComplete: c2Done.complete,
      );
      expect(identical(c1, c2), isFalse);

      // Let c1's cancellation error handler settle before c2 finishes.
      await _waitUntil(() => c1.state.value == AttachmentDownloadState.error);

      // Superseded c1's delayed _failDownload must NOT evict the fresh controller c2.
      final liveAfterOldFailed = AttachmentDownloader.getController('att-supersede');
      expect(identical(liveAfterOldFailed, c2), isTrue);

      secondGate.complete();
      final pf = await c2Done.future.timeout(const Duration(seconds: 2));
      expect(pf.size, 5);
      expect(File(attachment.path).readAsStringSync(), 'fresh');
    });
  });

  group('AttachmentDownloadController — Error Transitions, Retryability & 404 Stale-GUID Repair', () {
    test('HTTP 500 transitions to error, deletes .part, frees queue slot, and is retryable', () async {
      settingsSvc.settings.maxConcurrentDownloads.value = 1;
      var attempt = 0;

      final attachment = Attachment(
        guid: 'att-500',
        transferName: 'retry.txt',
        mimeType: 'text/plain',
        totalBytes: 2,
      );
      final partFile = File('${attachment.path}.part');

      adapter.handler = (options, _) async {
        attempt++;
        if (attempt == 1) {
          partFile.parent.createSync(recursive: true);
          partFile.writeAsBytesSync([9, 9]);
          return ResponseBody.fromString('Internal Server Error', 500);
        }
        return _streamBytes([utf8.encode('ok')], contentType: 'text/plain', contentLength: 2);
      };

      final firstError = Completer<void>();
      final c1 = AttachmentDownloader.startDownload(attachment, onError: firstError.complete);
      await firstError.future.timeout(const Duration(seconds: 2));

      expect(c1.state.value, AttachmentDownloadState.error);
      expect(partFile.existsSync(), isFalse);
      expect(AttachmentDownloader.downloaders, isEmpty);
      expect(AttachmentDownloader.getController('att-500'), isNull);

      // Retry should succeed cleanly.
      final retryDone = Completer<PlatformFile>();
      final c2 = AttachmentDownloader.startDownload(attachment, onComplete: retryDone.complete);
      final pf = await retryDone.future.timeout(const Duration(seconds: 2));
      expect(identical(c1, c2), isFalse);
      expect(c2.state.value, AttachmentDownloadState.complete);
      expect(pf.size, 2);
      expect(File(attachment.path).readAsStringSync(), 'ok');
    });

    test('Dio receiveTimeout transitions cleanly to error and frees concurrency slot', () async {
      settingsSvc.settings.maxConcurrentDownloads.value = 1;
      adapter.handler = (options, _) async {
        if (options.path.contains('att-timeout')) {
          throw DioException.receiveTimeout(
            timeout: const Duration(milliseconds: 50),
            requestOptions: options,
          );
        }
        return _streamBytes([utf8.encode('next')], contentType: 'text/plain', contentLength: 4);
      };

      final errDone = Completer<void>();
      final nextDone = Completer<PlatformFile>();

      final c1 = AttachmentDownloader.startDownload(
        Attachment(guid: 'att-timeout', transferName: 'slow.bin', mimeType: 'application/octet-stream'),
        onError: errDone.complete,
      );
      final c2 = AttachmentDownloader.startDownload(
        Attachment(guid: 'att-after-timeout', transferName: 'next.txt', mimeType: 'text/plain'),
        onComplete: nextDone.complete,
      );

      await errDone.future.timeout(const Duration(seconds: 2));
      final pf = await nextDone.future.timeout(const Duration(seconds: 2));
      expect(c1.state.value, AttachmentDownloadState.error);
      expect(c2.state.value, AttachmentDownloadState.complete);
      expect(pf.size, 4);
    });

    test('HTTP 404 without parent message fails cleanly to error without infinite retry', () async {
      adapter.handler = (options, _) async => ResponseBody.fromString('Not Found', 404);

      final errDone = Completer<void>();
      final c = AttachmentDownloader.startDownload(
        Attachment(guid: 'att-404-orphan', transferName: 'gone.png', mimeType: 'image/png'),
        onError: errDone.complete,
      );

      await errDone.future.timeout(const Duration(seconds: 2));
      expect(c.state.value, AttachmentDownloadState.error);
      expect(adapter.requests, hasLength(1));
      expect(AttachmentDownloader.downloaders, isEmpty);
    });

    test('HTTP 404 repairs stale GUID via originalGuid match on server message and retries under new GUID', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15551110000', chatIdentifier: '+15551110000'));
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'msg-rekey-1', chatId: chat.id, text: '', dateCreated: DateTime.utc(2025, 1, 1)),
      );
      final att = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-old-guid',
          messageId: msg.id,
          message: msg,
          transferName: 'sticker.txt',
          mimeType: 'text/plain',
          totalBytes: 7,
        ),
      );

      adapter.handler = (options, _) async {
        if (options.path.contains('/attachment/att-old-guid/download')) {
          return ResponseBody.fromString('Not Found', 404);
        }
        if (options.path.contains('/message/msg-rekey-1')) {
          return _jsonResponse({
            'status': 200,
            'data': {
              'guid': 'msg-rekey-1',
              'attachments': [
                {
                  'guid': 'att-new-guid',
                  'originalGuid': 'att-old-guid',
                  'transferName': 'sticker.txt',
                  'mimeType': 'text/plain',
                  'totalBytes': 7,
                },
              ],
            },
          });
        }
        if (options.path.contains('/attachment/att-new-guid/download')) {
          return _streamBytes([utf8.encode('rekeyed')], contentType: 'text/plain', contentLength: 7);
        }
        return ResponseBody.fromString('Unexpected', 500);
      };

      final done = Completer<PlatformFile>();
      final controller = AttachmentDownloader.startDownload(att, onComplete: done.complete);
      final pf = await done.future.timeout(const Duration(seconds: 2));

      expect(controller.state.value, AttachmentDownloadState.complete);
      expect(att.guid, 'att-new-guid');
      expect(pf.size, 7);
      expect(File(att.path).readAsStringSync(), 'rekeyed');
      expect(await AttachmentRepo.findByGuid('att-new-guid'), isNotNull);

      // Original registered GUID is also cleaned up after 404 GUID repair completes.
      expect(AttachmentDownloader.downloaders.contains('att-old-guid'), isFalse);
      expect(AttachmentDownloader.downloaders.contains('att-new-guid'), isFalse);
    });

    test('HTTP 404 repairs stale GUID via sole-attachment fallback when originalGuid is absent', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15552220000', chatIdentifier: '+15552220000'));
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'msg-sole-1', chatId: chat.id, text: '', dateCreated: DateTime.utc(2025, 1, 2)),
      );
      final att = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-sole-old',
          messageId: msg.id,
          message: msg,
          transferName: 'note.txt',
          mimeType: 'text/plain',
          totalBytes: 4,
        ),
      );

      adapter.handler = (options, _) async {
        if (options.path.contains('/attachment/att-sole-old/download')) {
          return ResponseBody.fromString('Not Found', 404);
        }
        if (options.path.contains('/message/msg-sole-1')) {
          return _jsonResponse({
            'status': 200,
            'data': {
              'guid': 'msg-sole-1',
              'attachments': [
                {
                  'guid': 'att-sole-new',
                  'transferName': 'note.txt',
                  'mimeType': 'text/plain',
                  'totalBytes': 4,
                },
              ],
            },
          });
        }
        if (options.path.contains('/attachment/att-sole-new/download')) {
          return _streamBytes([utf8.encode('sole')], contentType: 'text/plain', contentLength: 4);
        }
        return ResponseBody.fromString('Unexpected', 500);
      };

      final done = Completer<PlatformFile>();
      AttachmentDownloader.startDownload(att, onComplete: done.complete);
      final pf = await done.future.timeout(const Duration(seconds: 2));

      expect(att.guid, 'att-sole-new');
      expect(pf.size, 4);
      expect(await AttachmentRepo.findByGuid('att-sole-old'), isNull);
      expect(await AttachmentRepo.findByGuid('att-sole-new'), isNotNull);
    });

    test('non-200 non-throwing response (e.g. 204) fails cleanly via _failDownload instead of stranding', () async {
      adapter.handler = (_, _) async => _streamBytes(const [], statusCode: 204);

      final errDone = Completer<void>();
      final c = AttachmentDownloader.startDownload(
        Attachment(guid: 'att-204', transferName: 'empty.txt', mimeType: 'text/plain'),
        onError: errDone.complete,
      );

      await errDone.future.timeout(const Duration(seconds: 2));
      expect(c.state.value, AttachmentDownloadState.error);
      expect(AttachmentDownloader.downloaders, isEmpty);
    });

    test('temp GUID started via startDownload fails cleanly without starving subsequent queue entries', () async {
      settingsSvc.settings.maxConcurrentDownloads.value = 1;
      adapter.handler = (_, _) async => _streamBytes([utf8.encode('real')], contentType: 'text/plain', contentLength: 4);

      final realDone = Completer<PlatformFile>();
      final tempCtrl = AttachmentDownloader.startDownload(
        Attachment(guid: 'temp-stuck-1', transferName: 'pending.jpg', mimeType: 'image/jpeg'),
      );
      final realCtrl = AttachmentDownloader.startDownload(
        Attachment(guid: 'att-starved-1', transferName: 'real.txt', mimeType: 'text/plain'),
        onComplete: realDone.complete,
      );

      final pf = await realDone.future.timeout(const Duration(seconds: 2));
      expect(tempCtrl.state.value, AttachmentDownloadState.error);
      expect(realCtrl.state.value, AttachmentDownloadState.complete);
      expect(pf.size, 4);
      expect(adapter.requests, hasLength(1));
    });
  });

  group('AttachmentState — Sync with AttachmentDownloadController', () {
    test('mirrors progress updates and fires onFileComplete when controller resolves file', () async {
      final attachment = Attachment(
        guid: 'att-state-1',
        transferName: 'img.png',
        mimeType: 'image/png',
        isDownloaded: false,
      );
      final state = AttachmentState(attachment);
      expect(state.transferState.value, AttachmentTransferState.idle);
      expect(state.isSending.value, isFalse);

      final controller = AttachmentDownloadController(attachment: attachment);
      state.updateActiveDownloadInternal(controller);
      state.updateTransferStateInternal(AttachmentTransferState.downloading, progress: 0.0);

      PlatformFile? received;
      state.syncDownloadInternal(controller, (pf) => received = pf);

      controller.setProgress(0.45);
      await Future<void>.delayed(Duration.zero);
      expect(state.downloadProgress.value, closeTo(0.45, 1e-9));

      // Early DB sync reporting isDownloaded=true while activeDownload is still set
      // must NOT dispose _fileWorker (regression guard for redownloadAttachment).
      state.updateFromAttachment(attachment.copyWith(isDownloaded: true));
      expect(state.isDownloaded.value, isTrue);

      final completedFile = PlatformFile(name: 'img.png', path: '/tmp/img.png', size: 123);
      controller.file.value = completedFile;
      await Future<void>.delayed(Duration.zero);

      expect(received, same(completedFile));
      state.dispose();
    });

    test('syncDownloadInternal invokes onFileComplete immediately if controller already has a file', () {
      final attachment = Attachment(guid: 'att-state-2', transferName: 'ready.png');
      final state = AttachmentState(attachment);
      final controller = AttachmentDownloadController(attachment: attachment);
      final readyFile = PlatformFile(name: 'ready.png', path: '/tmp/ready.png', size: 50);
      controller.file.value = readyFile;

      PlatformFile? received;
      state.syncDownloadInternal(controller, (pf) => received = pf);
      expect(received, same(readyFile));
      state.dispose();
    });

    test('updateFromAttachment does not clobber error state; resetForRetryInternal & updateGuidInternal update isSending', () {
      final attachment = Attachment(guid: 'temp-123', transferName: 'photo.jpg', isDownloaded: false);
      final state = AttachmentState(attachment);
      expect(state.isSending.value, isTrue);

      state.updateTransferStateInternal(AttachmentTransferState.error);
      expect(state.hasError.value, isTrue);
      state.updateFromAttachment(attachment.copyWith(isDownloaded: true));
      expect(state.transferState.value, AttachmentTransferState.error);
      expect(state.hasError.value, isTrue);

      state.resetForRetryInternal('temp-456');
      expect(state.guid.value, 'temp-456');
      expect(state.transferState.value, AttachmentTransferState.uploading);
      expect(state.isSending.value, isTrue);
      expect(state.hasError.value, isFalse);

      state.updateGuidInternal('real-guid-789');
      expect(state.guid.value, 'real-guid-789');
      expect(state.isSending.value, isFalse);
      state.dispose();
    });
  });

  group('AttachmentsService & Attachment — MIME, Conversion, Sanitization, Dimensions & Previews', () {
    test('MIME classification, friendlyName, CAF normalization, and conversion extension rules', () {
      final cafFromUti = Attachment.fromMap({
        'guid': 'caf-1',
        'uti': 'com.apple.coreaudio_format',
        'transferName': 'Audio Message',
        'mimeType': 'application/octet-stream',
      });
      expect(cafFromUti.mimeType, 'audio/caf');
      expect(cafFromUti.isAudio, isTrue);
      expect(cafFromUti.friendlyName, 'Audio');

      final cafFromExt = Attachment.fromMap({
        'guid': 'caf-2',
        'transferName': 'voice.caf',
      });
      expect(cafFromExt.mimeType, 'audio/caf');

      final heicPhoto = Attachment(guid: 'h1', mimeType: 'image/heic', transferName: 'IMG_1.HEIC');
      expect(heicPhoto.isImage, isTrue);
      expect(heicPhoto.canCompress, isTrue);
      expect(heicPhoto.isSeeThrough, isFalse);
      expect(heicPhoto.convertedExtension, 'jpg');
      expect(heicPhoto.convertedPath, endsWith('IMG_1.HEIC.jpg'));
      expect(heicPhoto.legacyConvertedPath, endsWith('IMG_1.HEIC.png'));

      final heicSticker = Attachment(
        guid: 'h2',
        mimeType: 'image/heic',
        transferName: 'sticker.heic',
        message: Message(guid: 'm-stk', associatedMessageType: 'sticker', associatedMessageGuid: 'm-target'),
      );
      expect(heicSticker.isSeeThrough, isTrue);
      expect(heicSticker.convertedExtension, 'png');

      final heicSeq = Attachment(guid: 'h3', mimeType: 'image/heic-sequence', transferName: 'anim.heics');
      expect(heicSeq.isSeeThrough, isTrue);
      expect(heicSeq.convertedExtension, 'png');

      final tiff = Attachment(guid: 't1', mimeType: 'image/tiff', transferName: 'scan.tiff');
      expect(tiff.convertedExtension, 'png');

      final gif = Attachment(guid: 'g1', mimeType: 'image/gif', transferName: 'loop.gif');
      expect(gif.isImage, isTrue);
      expect(gif.isGif, isTrue);
      expect(gif.canCompress, isFalse);
      expect(gif.friendlyName, 'GIF');

      final mov = Attachment(guid: 'v1', mimeType: 'video/quicktime', transferName: 'clip.mov');
      expect(mov.isVideo, isTrue);
      expect(mov.friendlyName, 'MOV');

      final pdf = Attachment(guid: 'p1', mimeType: 'application/pdf', transferName: 'doc.pdf');
      expect(pdf.friendlyName, 'PDF');

      final unknown = Attachment(guid: 'u1', mimeType: '', transferName: 'blob');
      expect(unknown.friendlyName, 'File');
    });

    test('path and download filename sanitization across Windows, macOS/Linux, Web, and NativeMediaStore', () async {
      final att = Attachment(guid: 'guid-1', transferName: 'a/b:c*d?e"f<g>h|i.png');

      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isWindows: true));
      expect(p.basename(att.path), 'a_b_c_d_e_f_g_h_i.png');

      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));
      expect(p.basename(att.path), 'a_b:c*d?e"f<g>h|i.png');

      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(att.path, 'attachments/guid-1/a/b:c*d?e"f<g>h|i.png');

      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));
      expect(FilesystemService.sanitizeGuid('iMessage;-;+1 (555) 123-4567'), 'iMessage15551234567');

      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      expect(
        filesystemSvc.toDisplayPath('/storage/emulated/0/Download/photo.jpg'),
        'Download/photo.jpg',
      );
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));
      expect(
        filesystemSvc.toDisplayPath('/storage/emulated/0/Download/photo.jpg'),
        '/storage/emulated/0/Download/photo.jpg',
      );

      // NativeMediaStore download filename sanitization blocks traversal & illegal chars.
      final savedTraversal = await mediaStore.saveOrDownloadFile(
        fileName: '../../evil:name*?.txt',
        bytes: Uint8List.fromList(utf8.encode('safe')),
      );
      expect(savedTraversal, isNotNull);
      expect(p.basename(savedTraversal!), 'evil_name__.txt');
      expect(p.dirname(savedTraversal), p.join(tempDir.path, 'downloads'));

      final savedDotDot = await mediaStore.saveOrDownloadFile(
        fileName: '..',
        bytes: Uint8List.fromList(utf8.encode('safe')),
      );
      expect(p.basename(savedDotDot!), 'download');
    });

    test('dimensions, EXIF orientation swap, aspectRatio, and displayBox constraints', () {
      final upright = Attachment(
        guid: 'dim-1',
        width: 400,
        height: 200,
        metadata: {'_orientation': 1},
      );
      expect(upright.orientationSwapsDimensions, isFalse);
      expect(upright.displayWidth, 400);
      expect(upright.displayHeight, 200);
      expect(upright.hasValidSize, isTrue);
      expect(upright.aspectRatio, closeTo(2.0, 1e-9));

      // Orientation 6 (90° CW) swaps display dimensions.
      final rotated = Attachment(
        guid: 'dim-2',
        metadata: {'_raw_width': 400, '_raw_height': 200, '_orientation': 6},
      );
      expect(rotated.orientationSwapsDimensions, isTrue);
      expect(rotated.displayWidth, 200);
      expect(rotated.displayHeight, 400);
      expect(rotated.aspectRatio, closeTo(0.5, 1e-9));

      // displayBox scales proportionally to fit maxWidth and maxHeight.
      final box = rotated.displayBox(150, 200);
      expect(box.height, closeTo(200, 1e-9));
      expect(box.width, closeTo(100, 1e-9));

      // Fallback to server-provided metadata width/height and default 0.78 ratio when invalid.
      final serverOnly = Attachment(guid: 'dim-3', metadata: {'width': 300, 'height': 600});
      expect(serverOnly.displayWidth, 300);
      expect(serverOnly.displayHeight, 600);

      final unknownSize = Attachment(guid: 'dim-4');
      expect(unknownSize.hasValidSize, isFalse);
      expect(unknownSize.aspectRatio, closeTo(0.78, 1e-9));
    });

    test('getImageSizing reads real PNG pixels and safely returns Size.zero on corrupt or missing files', () async {
      final validPath = p.join(tempDir.path, 'valid.png');
      File(validPath).writeAsBytesSync(_makeValidPng(48, 32));
      expect(await AttachmentsSvc.getImageSizing(validPath), const Size(48, 32));

      final corruptPath = p.join(tempDir.path, 'corrupt.png');
      File(corruptPath).writeAsBytesSync([0x00, 0x01, 0x02, 0x03]);
      expect(await AttachmentsSvc.getImageSizing(corruptPath), Size.zero);

      expect(await AttachmentsSvc.getImageSizing(p.join(tempDir.path, 'does_not_exist.png')), Size.zero);
    });

    test('ensureImageCompatibility handles non-images, web, native HEIC, reused converted siblings, and TIFF conversion', () async {
      // Non-image returns path untouched.
      final pdf = Attachment(guid: 'compat-pdf', mimeType: 'application/pdf', transferName: 'a.pdf');
      expect(await AttachmentsSvc.ensureImageCompatibility(pdf), pdf.path);

      // Web returns actualPath directly.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(await AttachmentsSvc.ensureImageCompatibility(pdf, actualPath: '/web/x'), '/web/x');
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));

      // HEIC on macOS uses native decoding -> returns original path.
      final heic = Attachment(guid: 'compat-heic', mimeType: 'image/heic', transferName: 'photo.heic');
      File(heic.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      expect(await AttachmentsSvc.ensureImageCompatibility(heic), heic.path);

      // If a legacy .png converted sibling already exists, reuse it on any platform.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isWindows: true));
      File(heic.legacyConvertedPath).writeAsBytesSync(_makeValidPng(4, 4));
      expect(await AttachmentsSvc.ensureImageCompatibility(heic), heic.legacyConvertedPath);
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));

      // Real TIFF is converted to PNG via ImageInterface and cached on disk.
      final tiff = Attachment(guid: 'compat-tiff', mimeType: 'image/tiff', transferName: 'scan.tiff');
      File(tiff.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(_makeValidTiff(20, 14));
      final convertedTiffPath = await AttachmentsSvc.ensureImageCompatibility(tiff);
      expect(convertedTiffPath, '${tiff.path}.png');
      expect(File(convertedTiffPath!).existsSync(), isTrue);
      expect(await AttachmentsSvc.getImageSizing(convertedTiffPath), const Size(20, 14));

      // Corrupt TIFF returns null safely rather than throwing.
      final badTiff = Attachment(guid: 'compat-bad-tiff', mimeType: 'image/tiff', transferName: 'bad.tiff');
      File(badTiff.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([0xDE, 0xAD, 0xBE, 0xEF]);
      expect(await AttachmentsSvc.ensureImageCompatibility(badTiff), isNull);
    });

    test('loadImageProperties extracts dimensions, deduplicates in-flight calls, and keeps corrupt files retryable', () async {
      final pngAtt = await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'props-1', mimeType: 'image/png', transferName: 'pic.png'),
      );
      File(pngAtt.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(_makeValidPng(64, 40));

      // Concurrent calls share the same job without throwing.
      final results = await Future.wait([
        AttachmentsSvc.loadImageProperties(pngAtt),
        AttachmentsSvc.loadImageProperties(pngAtt),
      ]);
      expect(results, equals([pngAtt.path, pngAtt.path]));
      expect(pngAtt.width, 64);
      expect(pngAtt.height, 40);
      expect(pngAtt.metadata?['_raw_width'], 64);
      expect(pngAtt.metadata?['_raw_height'], 40);
      expect(pngAtt.metadata?['_orientation'], 1);
      expect(pngAtt.metadata?['_orientation_processed'], isTrue);

      // Corrupt file must NOT mark _orientation_processed=true so future attempts can retry.
      final corruptAtt = await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'props-corrupt', mimeType: 'image/png', transferName: 'bad.png'),
      );
      File(corruptAtt.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      await AttachmentsSvc.loadImageProperties(corruptAtt);
      expect(corruptAtt.metadata?['_orientation_processed'], isNot(true));

      // Non-image returns null immediately.
      final vidAtt = Attachment(guid: 'props-vid', mimeType: 'video/mp4', transferName: 'clip.mp4');
      expect(await AttachmentsSvc.loadImageProperties(vidAtt), isNull);
    });

    test('image preview generation, quality bucket clamping, cache tracking, and deletion', () async {
      final pngAtt = Attachment(guid: 'prev-1', mimeType: 'image/png', transferName: 'big.png');
      File(pngAtt.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(_makeValidPng(80, 60));

      // GIF and missing files return null.
      final gifAtt = Attachment(guid: 'prev-gif', mimeType: 'image/gif', transferName: 'a.gif');
      expect(await AttachmentsSvc.getOrCreateImagePreview(gifAtt), isNull);
      final missingAtt = Attachment(guid: 'prev-missing', mimeType: 'image/png', transferName: 'nope.png');
      expect(await AttachmentsSvc.getOrCreateImagePreview(missingAtt), isNull);

      // Quality 0.5 -> q50 preview file.
      settingsSvc.settings.previewImageQuality.value = 0.5;
      expect(AttachmentsSvc.knownPreviewPath(pngAtt), isNull);

      final preview50 = await AttachmentsSvc.getOrCreateImagePreview(pngAtt);
      expect(preview50, pngAtt.previewPathForQuality(50));
      expect(File(preview50!).existsSync(), isTrue);
      expect(AttachmentsSvc.knownPreviewPath(pngAtt), preview50);

      // Quality clamps below 0.25 -> q25 and above 1.0 -> q100.
      settingsSvc.settings.previewImageQuality.value = 0.05;
      final preview25 = await AttachmentsSvc.getOrCreateImagePreview(pngAtt);
      expect(preview25, pngAtt.previewPathForQuality(25));
      expect(File(preview25!).existsSync(), isTrue);

      // clearImagePreviewCache clears memory tracking without deleting disk files.
      AttachmentsSvc.clearImagePreviewCache();
      expect(AttachmentsSvc.knownPreviewPath(pngAtt), isNull);
      expect(File(preview50).existsSync(), isTrue);

      // deleteImagePreviews wipes ALL quality buckets from disk & memory.
      await AttachmentsSvc.deleteImagePreviews(pngAtt);
      expect(File(preview50).existsSync(), isFalse);
      expect(File(preview25).existsSync(), isFalse);
      expect(AttachmentsSvc.knownPreviewPath(pngAtt), isNull);
    });

    test('getCachedVideoThumbnailSync checks disk presence on native and returns null on web', () {
      final videoPath = p.join(tempDir.path, 'video.mov');
      expect(AttachmentsSvc.getCachedVideoThumbnailSync(videoPath), isNull);

      final thumbPath = '$videoPath.thumbnail';
      File(thumbPath).writeAsBytesSync(_makeValidPng(300, 200));
      expect(AttachmentsSvc.getCachedVideoThumbnailSync(videoPath), thumbPath);

      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(AttachmentsSvc.getCachedVideoThumbnailSync(videoPath), isNull);
    });

    test('hasLocalFile & getContent cover local file, converted fallback, demo, null GUID, autoDownload, and temp fallback', () async {
      // Demo GUID returns empty PlatformFile without disk or network.
      final demo = Attachment(guid: 'demo-att-1', transferName: 'demo.jpg', totalBytes: 42);
      final demoRes = AttachmentsSvc.getContent(demo);
      expect(demoRes, isA<PlatformFile>());
      expect((demoRes as PlatformFile).bytes, isEmpty);

      // Null GUID never starts a download.
      final ephemeral = Attachment(guid: null, transferName: 'picked.jpg', totalBytes: 10);
      final ephRes = AttachmentsSvc.getContent(ephemeral, autoDownload: true);
      expect(ephRes, isA<PlatformFile>());
      expect(adapter.requests, isEmpty);

      // HEIC with converted sibling prefers converted path; deleted original still resolves converted sibling.
      final heic = Attachment(guid: 'gc-heic', mimeType: 'image/heic', transferName: 'pic.heic', totalBytes: 100);
      File(heic.convertedPath)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      expect(AttachmentsSvc.hasLocalFile(heic), isTrue);
      final heicContent = AttachmentsSvc.getContent(heic);
      expect(heicContent, isA<PlatformFile>());
      expect((heicContent as PlatformFile).path, heic.convertedPath);

      // Missing local file with autoDownload=false returns bare Attachment.
      final remote = Attachment(guid: 'gc-remote', mimeType: 'image/png', transferName: 'r.png');
      expect(AttachmentsSvc.hasLocalFile(remote), isFalse);
      expect(AttachmentsSvc.getContent(remote, autoDownload: false), same(remote));

      // Temp GUID whose temp file is gone falls back to sibling real attachment on parent message.
      final realAtt = Attachment(guid: 'real-99', transferName: 'same.png', totalBytes: 7);
      File(realAtt.path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3, 4, 5, 6, 7]);
      final parentMsg = Message(guid: 'm-temp-fb', attachments: [realAtt]);
      final tempAtt = Attachment(guid: 'temp-99', transferName: 'same.png', totalBytes: 7, message: parentMsg);
      final fallbackRes = AttachmentsSvc.getContent(tempAtt);
      expect(fallbackRes, isA<PlatformFile>());
      expect((fallbackRes as PlatformFile).path, realAtt.path);

      // Web hasLocalFile inspects bytes.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(AttachmentsSvc.hasLocalFile(Attachment(guid: 'w1', bytes: null)), isFalse);
      expect(AttachmentsSvc.hasLocalFile(Attachment(guid: 'w1', bytes: Uint8List(4))), isTrue);
    });

    test('live photo pairing & Attachment.takeFlagsFrom / Attachment.merge preserve sticky flags', () {
      final local = Attachment(
        guid: 'live-1',
        transferName: 'IMG_1000.HEIC',
        hasLivePhoto: true,
        isOutgoing: true,
        isDownloaded: true,
        metadata: {'_orientation': 6},
      );
      final pushCopy = Attachment(
        guid: 'live-1',
        transferName: 'IMG_1000.HEIC',
        hasLivePhoto: false,
        isOutgoing: false,
        isDownloaded: false,
        metadata: {'serverKey': 'v1'},
      );

      local.takeFlagsFrom(pushCopy);
      expect(local.hasLivePhoto, isTrue);
      expect(local.isOutgoing, isTrue);

      final merged = Attachment.merge(local, pushCopy);
      expect(merged.hasLivePhoto, isTrue);
      expect(merged.isDownloaded, isTrue);
      expect(merged.metadata?['_orientation'], 6);
      expect(merged.metadata?['serverKey'], 'v1');
    });

    test('batchSaveAsksForFolder reflects desktop, mobile askWhereToSave, and web capabilities', () {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isMacOS: true));
      settingsSvc.settings.askWhereToSave.value = false;
      expect(AttachmentsSvc.batchSaveAsksForFolder, isTrue);

      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      expect(AttachmentsSvc.batchSaveAsksForFolder, isFalse);
      settingsSvc.settings.askWhereToSave.value = true;
      expect(AttachmentsSvc.batchSaveAsksForFolder, isTrue);

      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(AttachmentsSvc.batchSaveAsksForFolder, isFalse);
    });

    test('redownloadAttachment wipes all derived files, resets DB metadata/dimensions, and starts fresh download', () async {
      // Null / temp GUIDs are safe no-ops.
      await AttachmentsSvc.redownloadAttachment(Attachment(guid: null));
      await AttachmentsSvc.redownloadAttachment(Attachment(guid: 'temp-ignore'));
      expect(adapter.requests, isEmpty);

      final freshPng = _makeValidPng(10, 8);
      adapter.handler = (_, _) async => _streamBytes([freshPng], contentType: 'image/png', contentLength: freshPng.length);

      final att = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-redl-1',
          transferName: 'pic.heic',
          mimeType: 'image/png',
          totalBytes: freshPng.length,
          width: 999,
          height: 888,
          isDownloaded: true,
          metadata: {
            '_orientation_processed': true,
            '_dimensions_processed': true,
            '_orientation': 6,
            '_raw_width': 999,
            '_raw_height': 888,
            'keepMe': 'yes',
          },
          exif: {'Orientation': '6'},
        ),
      );

      // Seed original, thumbnail, .part, converted, legacy converted, and two preview buckets.
      final derivedPaths = [
        att.path,
        '${att.path}.thumbnail',
        '${att.path}.part',
        att.convertedPath,
        '${att.convertedPath}.thumbnail',
        att.legacyConvertedPath,
        att.previewPathForQuality(50),
        att.previewPathForQuality(75),
      ];
      for (final path in derivedPaths) {
        File(path)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1, 2, 3]);
      }

      final redlDone = Completer<PlatformFile>();
      await AttachmentsSvc.redownloadAttachment(att, onComplete: redlDone.complete);
      await redlDone.future.timeout(const Duration(seconds: 2));

      // All stale derived files are gone; fresh original is on disk with freshly extracted dimensions.
      expect(File('${att.path}.thumbnail').existsSync(), isFalse);
      expect(File('${att.path}.part').existsSync(), isFalse);
      expect(File(att.convertedPath).existsSync(), isFalse);
      expect(File(att.previewPathForQuality(50)).existsSync(), isFalse);
      expect(File(att.previewPathForQuality(75)).existsSync(), isFalse);
      expect(File(att.path).readAsBytesSync(), equals(freshPng));

      final persisted = await AttachmentRepo.findByGuid('att-redl-1');
      expect(persisted, isNotNull);
      expect(persisted!.width, 10);
      expect(persisted.height, 8);
      expect(persisted.metadata?['keepMe'], 'yes');
      expect(persisted.isDownloaded, isTrue);
    });
  });
}
