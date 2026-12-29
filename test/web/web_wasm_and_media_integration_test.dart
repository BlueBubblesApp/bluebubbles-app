@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/services/media/media_player_adapter.dart';
import 'package:bluebubbles/services/media/media_player_adapter_web.dart' show WebMediaPlayerAdapter;
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:bluebubbles/services/media/media_store_web.dart' show WebMediaStore;
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/wasm.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sqlite3/wasm.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:video_player_web/video_player_web.dart';
import 'package:web/web.dart' as web;

/// Minimal valid 1x1 solid red PNG (67 bytes) for real browser image decoding.
final Uint8List _kValid1x1Png = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR chunk
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // 1x1
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, // 8-bit RGB + CRC
  0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, // IDAT chunk
  0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00, 0x03, 0x01, 0x01, 0x00, // compressed 1x1 red pixel
  0x18, 0xDD, 0x8D, 0xB0, // CRC
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, // IEND
]);

/// Builds a valid uncompressed PCM WAV buffer of [durationSeconds] seconds at 8 kHz 8-bit mono.
Uint8List _buildSilentWav({double durationSeconds = 1.0, int sampleRate = 8000}) {
  final numSamples = (sampleRate * durationSeconds).round();
  final totalBytes = 44 + numSamples;
  final data = ByteData(totalBytes);

  void writeAscii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      data.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  data.setUint32(4, 36 + numSamples, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little); // PCM fmt chunk size
  data.setUint16(20, 1, Endian.little); // AudioFormat = PCM
  data.setUint16(22, 1, Endian.little); // Mono
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate, Endian.little); // ByteRate = sampleRate * 1 * 8/8
  data.setUint16(32, 1, Endian.little); // BlockAlign
  data.setUint16(34, 8, Endian.little); // BitsPerSample
  writeAscii(36, 'data');
  data.setUint32(40, numSamples, Endian.little);

  final bytes = data.buffer.asUint8List();
  bytes.fillRange(44, totalBytes, 0x80); // 0x80 = silence in unsigned 8-bit PCM
  return bytes;
}

/// Runs [action] while `window.caches.open` is temporarily replaced so [WebMediaStore]
/// exercises its bounded in-memory LRU fallback path.
Future<T> _withCachesOpenUnavailable<T>(Future<T> Function() action) async {
  final cachesObj = web.window.caches as JSObject;
  JSAny? failingOpen(JSString _) {
    throw StateError('Simulated Cache API unavailable');
  }

  cachesObj['open'] = failingOpen.toJS;
  try {
    return await action();
  } finally {
    cachesObj.delete('open'.toJS);
  }
}

/// Runs [action] while `Cache.prototype.put` temporarily throws so [WebMediaStore]
/// exercises its stale-Cache-API eviction + memory-fallback write path.
Future<T> _withCachePutFailing<T>(web.Cache sampleCache, Future<T> Function() action) async {
  final cacheObj = sampleCache as JSObject;
  final jsObjectCtor = globalContext['Object']! as JSObject;
  final proto = jsObjectCtor.callMethod<JSObject>('getPrototypeOf'.toJS, cacheObj);
  final originalPut = proto['put'];
  JSAny? failingPut(JSAny? _, JSAny? _) {
    throw StateError('Simulated Cache.put quota error');
  }

  proto['put'] = failingPut.toJS;
  try {
    return await action();
  } finally {
    proto['put'] = originalPut;
  }
}

/// Captures clicked `<a>` elements appended to `document.body` while suppressing real
/// browser file downloads via `event.preventDefault()`.
class _AnchorDownloadSpy {
  final List<web.HTMLAnchorElement> clicked = <web.HTMLAnchorElement>[];
  final List<({String href, String download, String rel, String target, String display})> snapshots =
      <({String href, String download, String rel, String target, String display})>[];
  late final web.EventListener _listener;

  void attach() {
    _listener = ((web.Event event) {
      final target = event.target;
      if (target != null && target.isA<web.HTMLAnchorElement>()) {
        event.preventDefault();
        final anchor = target as web.HTMLAnchorElement;
        clicked.add(anchor);
        snapshots.add((
          href: anchor.href,
          download: anchor.download,
          rel: anchor.rel,
          target: anchor.target,
          display: anchor.style.display,
        ));
      }
    }).toJS;
    web.document.body!.addEventListener('click', _listener, true.toJS);
  }

  void detach() {
    web.document.body!.removeEventListener('click', _listener, true.toJS);
  }
}

Future<void> _clearAllBlueBubblesCaches() async {
  final store = WebMediaStore();
  for (final ns in MediaCacheNamespace.values) {
    await store.clearNamespace(ns);
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // ===========================================================================
  // 1. WebMediaStore (Real Browser Cache API, Memory LRU, Attachments, Downloads)
  // ===========================================================================
  group('WebMediaStore (real browser)', () {
    late WebMediaStore store;

    setUp(() async {
      await _clearAllBlueBubblesCaches();
      store = WebMediaStore(
        defaultServerApiRoot: () => 'https://bb.example.test/api/v1/',
        defaultAuthGuid: () => 'default-auth-token',
        defaultHeaders: () => const {'Authorization': 'Bearer test-jwt'},
      );
    });

    tearDown(() async {
      await _clearAllBlueBubblesCaches();
      await store.clearMemoryCache();
    });

    test('createPlatformMediaStore returns WebMediaStore on browser and respects web-only helpers', () async {
      final platformStore = createPlatformMediaStore(
        defaultServerApiRoot: () => 'https://srv.test/api/v1',
        defaultAuthGuid: () => 'pw',
      );
      expect(platformStore, isA<WebMediaStore>());

      // readFileBytes returns in-memory bytes and ignores localPath on Web.
      final payload = Uint8List.fromList([1, 2, 3, 4]);
      expect(await platformStore.readFileBytes(bytes: payload, localPath: '/ignored/path.bin'), equals(payload));
      expect(await platformStore.readFileBytes(localPath: '/ignored/path.bin'), isNull);

      // imageProviderFor prefers bytes, ignores localPath, falls back to attachment.
      expect(platformStore.imageProviderFor(localPath: '/ignored/pic.png'), isNull);
      final fromBytes = platformStore.imageProviderFor(bytes: payload, localPath: '/ignored/pic.png');
      expect(fromBytes, isA<MemoryImage>());
      expect((fromBytes! as MemoryImage).bytes, equals(payload));

      final remoteAtt = Attachment(guid: 'att-web-1', transferName: 'photo.png', mimeType: 'image/png');
      final fromAttachment = platformStore.imageProviderFor(attachment: remoteAtt);
      expect(fromAttachment, isA<NetworkImage>());
      expect(
        (fromAttachment! as NetworkImage).url,
        'https://srv.test/api/v1/attachment/att-web-1/download?guid=pw',
      );
    });

    test('resolveAttachmentSource and resolveImageProvider handle memory, remote, headers, and null', () {
      final bytes = Uint8List.fromList([9, 8, 7]);
      final memAtt = Attachment(guid: 'att-mem', transferName: 'a.png', mimeType: 'image/png', bytes: bytes);
      final memSrc = store.resolveAttachmentSource(memAtt);
      expect(memSrc, isA<MemoryBytesAttachmentSource>());
      expect((memSrc! as MemoryBytesAttachmentSource).bytes, equals(bytes));
      expect(memSrc.mimeType, 'image/png');
      expect(memSrc.fileName, 'a.png');
      expect(store.resolveImageProvider(memAtt), isA<MemoryImage>());

      final remoteAtt = Attachment(guid: 'att-rem', transferName: 'clip.mp4', mimeType: 'video/mp4');
      final remSrc = store.resolveAttachmentSource(remoteAtt);
      expect(remSrc, isA<RemoteStreamAttachmentSource>());
      final remote = remSrc! as RemoteStreamAttachmentSource;
      expect(remote.url.toString(), 'https://bb.example.test/api/v1/attachment/att-rem/download?guid=default-auth-token');
      expect(remote.headers, equals(const {'Authorization': 'Bearer test-jwt'}));

      final netImg = store.resolveImageProvider(remoteAtt);
      expect(netImg, isA<NetworkImage>());
      expect((netImg! as NetworkImage).headers, equals(const {'Authorization': 'Bearer test-jwt'}));

      // Per-call overrides supersede defaults.
      final overridden = store.resolveAttachmentSource(
        remoteAtt,
        serverApiRoot: 'https://override.test/api/v1',
        authGuid: 'override-guid',
      );
      expect(
        (overridden! as RemoteStreamAttachmentSource).url.toString(),
        'https://override.test/api/v1/attachment/att-rem/download?guid=override-guid',
      );

      // Attachment with no defaults and no webUrl resolves to null.
      final bareStore = WebMediaStore();
      final unresolvable = Attachment(guid: 'att-none', transferName: 'none.jpg');
      expect(bareStore.resolveAttachmentSource(unresolvable), isNull);
      expect(bareStore.resolveImageProvider(unresolvable), isNull);

      // Attachment with fallback webUrl resolves cleanly with null NetworkImage headers when empty.
      final fallbackAtt = Attachment(webUrl: 'https://cdn.example.test/raw.jpg', mimeType: 'image/jpeg');
      final fallbackImg = bareStore.resolveImageProvider(fallbackAtt);
      expect(fallbackImg, isA<NetworkImage>());
      expect((fallbackImg! as NetworkImage).headers, isNull);
    });

    test('persists, reads, overwrites, deletes, and isolates namespaces in real Browser Cache API', () async {
      // localhost is a secure context in Chromium, so window.caches is active.
      expect(web.window.isSecureContext, isTrue);

      final v1 = Uint8List.fromList([10, 20, 30, 40, 50]);
      final v2 = Uint8List.fromList([99, 98, 97]);
      final otherNsBytes = Uint8List.fromList([7, 7, 7]);

      expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), isFalse);
      expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), isNull);

      await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1', v1);
      expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), isTrue);
      expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), equals(v1));

      // Confirm entry is genuinely persisted in browser window.caches and memory fallback stayed empty.
      expect(store.memoryCacheEntryCount, 0);
      expect(store.memoryCacheBytes, 0);
      final rawCache = await web.window.caches.open('bluebubbles-url_previews').toDart;
      final rawMatch = await rawCache.match('https://bluebubbles.local/cache/url_previews/preview-1'.toJS).toDart;
      expect(rawMatch, isNotNull);
      final rawBytes = (await rawMatch!.arrayBuffer().toDart).toDart.asUint8List();
      expect(rawBytes, equals(v1));

      // Overwrite existing entry.
      await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1', v2);
      expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), equals(v2));

      // Add a second key in same namespace and one key in a different namespace.
      await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-2', Uint8List.fromList([1, 2]));
      await store.writeCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1', otherNsBytes);

      // Delete single key + safe no-op for missing key.
      await store.deleteCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1');
      await store.deleteCachedAsset(MediaCacheNamespace.urlPreviews, 'nonexistent-key');
      expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-1'), isFalse);
      expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-2'), isTrue);

      // Clear urlPreviews without affecting chatAvatars.
      await store.clearNamespace(MediaCacheNamespace.urlPreviews);
      expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'preview-2'), isFalse);
      expect(await store.hasCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1'), isTrue);
      expect(await store.readCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1'), equals(otherNsBytes));
    });

    test('sanitizes path traversal and special characters deterministically without collisions', () async {
      final trickyKeys = <String>[
        '../etc/passwd',
        '../../secret/file.jpg',
        'iMessage;-;+15551234567/avatar.jpg',
        '.hidden',
        'a..b',
        'a/b',
        'a%2Fb',
        'spaces and 🚀 unicode',
        '',
      ];

      final sanitized = <String>{};
      for (var i = 0; i < trickyKeys.length; i++) {
        final key = trickyKeys[i];
        final safe = MediaStore.sanitizeCacheSegment(key);
        expect(safe, isNotEmpty);
        expect(safe.contains('/'), isFalse, reason: 'key=$key -> $safe');
        expect(safe.contains(r'\'), isFalse, reason: 'key=$key -> $safe');
        expect(safe.contains('..'), isFalse, reason: 'key=$key -> $safe');
        expect(safe.startsWith('.'), isFalse, reason: 'key=$key -> $safe');
        expect(sanitized.add(safe), isTrue, reason: 'collision for key="$key" -> "$safe"');

        final payload = Uint8List.fromList([i + 1, i + 2, i + 3]);
        await store.writeCachedAsset(MediaCacheNamespace.contactAvatars, key, payload);
      }

      // Every key round-trips cleanly with its exact distinct payload.
      for (var i = 0; i < trickyKeys.length; i++) {
        final key = trickyKeys[i];
        expect(await store.hasCachedAsset(MediaCacheNamespace.contactAvatars, key), isTrue);
        expect(
          await store.readCachedAsset(MediaCacheNamespace.contactAvatars, key),
          equals(Uint8List.fromList([i + 1, i + 2, i + 3])),
        );
      }
    });

    test('CachedAssetImageProvider round-trips URIs and decodes real cached PNG in browser', () async {
      for (final ns in MediaCacheNamespace.values) {
        expect(MediaCacheNamespace.fromKey(ns.key), ns);
        final uri = CachedAssetImageProvider.formatUri(ns, 'asset_42.png');
        expect(uri, 'media://${ns.key}/asset_42.png');
        expect(CachedAssetImageProvider.parseUri(uri), (namespace: ns, key: 'asset_42.png'));
      }
      expect(CachedAssetImageProvider.parseUri('media://unknown_ns/x.png'), isNull);
      expect(CachedAssetImageProvider.parseUri('media://contact_avatars/'), isNull);
      expect(CachedAssetImageProvider.parseUri('media:///x.png'), isNull);
      expect(CachedAssetImageProvider.parseUri('https://example.com/a.png'), isNull);

      final gi = GetIt.I;
      final hadMediaStore = gi.isRegistered<MediaStore>();
      final previousStore = hadMediaStore ? gi<MediaStore>() : null;
      if (hadMediaStore) gi.unregister<MediaStore>();
      gi.registerSingleton<MediaStore>(store);

      try {
        await store.writeCachedAsset(MediaCacheNamespace.contactAvatars, 'pixel.png', _kValid1x1Png);
        const provider = CachedAssetImageProvider(MediaCacheNamespace.contactAvatars, 'pixel.png');

        final completer = Completer<ui.Image>();
        final stream = provider.resolve(ImageConfiguration.empty);
        late ImageStreamListener listener;
        listener = ImageStreamListener(
          (info, _) {
            if (!completer.isCompleted) completer.complete(info.image);
          },
          onError: (err, st) {
            if (!completer.isCompleted) completer.completeError(err, st);
          },
        );
        stream.addListener(listener);
        final decoded = await completer.future;
        stream.removeListener(listener);

        expect(decoded.width, 1);
        expect(decoded.height, 1);
        expect(PaintingBinding.instance.imageCache.containsKey(provider), isTrue);

        // Overwriting or deleting the cached asset evicts it from Flutter's imageCache.
        await store.deleteCachedAsset(MediaCacheNamespace.contactAvatars, 'pixel.png');
        expect(PaintingBinding.instance.imageCache.containsKey(provider), isFalse);
        decoded.dispose();
      } finally {
        gi.unregister<MediaStore>();
        if (previousStore != null) gi.registerSingleton<MediaStore>(previousStore);
      }
    });

    test('falls back to bounded in-memory LRU cache with entry/byte caps when Cache API is unavailable', () async {
      final boundedStore = WebMediaStore(maxMemoryCacheEntries: 2, maxMemoryCacheBytes: 10);

      await _withCachesOpenUnavailable(() async {
        final a = Uint8List.fromList([1, 2, 3, 4]); // 4 bytes
        final b = Uint8List.fromList([5, 6, 7, 8]); // 4 bytes
        final c = Uint8List.fromList([9, 10]); // 2 bytes

        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'a', a);
        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'b', b);
        expect(boundedStore.memoryCacheEntryCount, 2);
        expect(boundedStore.memoryCacheBytes, 8);

        // Touch 'a' so 'b' becomes LRU.
        expect(await boundedStore.readCachedAsset(MediaCacheNamespace.stickers, 'a'), equals(a));

        // Writing 'c' exceeds maxMemoryCacheEntries (2) -> 'b' is evicted, 'a' and 'c' stay.
        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'c', c);
        expect(boundedStore.memoryCacheEntryCount, 2);
        expect(boundedStore.memoryCacheBytes, 6);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'b'), isFalse);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'a'), isTrue);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'c'), isTrue);

        // Overwriting 'c' updates byte total accurately without double-counting.
        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'c', Uint8List.fromList([1, 2, 3, 4, 5]));
        expect(boundedStore.memoryCacheEntryCount, 2);
        expect(boundedStore.memoryCacheBytes, 9);

        // Exceeding maxMemoryCacheBytes (10) evicts oldest ('a') while keeping newest ('d').
        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'd', Uint8List.fromList([1, 2, 3, 4, 5, 6]));
        expect(boundedStore.memoryCacheBytes, lessThanOrEqualTo(10));
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'a'), isFalse);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'd'), isTrue);

        // Oversized entry (> maxMemoryCacheBytes) is ignored without evicting existing items.
        final prevCount = boundedStore.memoryCacheEntryCount;
        final prevBytes = boundedStore.memoryCacheBytes;
        await boundedStore.writeCachedAsset(MediaCacheNamespace.stickers, 'huge', Uint8List(11));
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'huge'), isFalse);
        expect(boundedStore.memoryCacheEntryCount, prevCount);
        expect(boundedStore.memoryCacheBytes, prevBytes);

        // Namespace clear only clears the target namespace in memory fallback.
        await boundedStore.writeCachedAsset(MediaCacheNamespace.fonts, 'f1', Uint8List.fromList([42]));
        await boundedStore.clearNamespace(MediaCacheNamespace.stickers);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.stickers, 'd'), isFalse);
        expect(await boundedStore.hasCachedAsset(MediaCacheNamespace.fonts, 'f1'), isTrue);
        expect(boundedStore.memoryCacheEntryCount, 1);
        expect(boundedStore.memoryCacheBytes, 1);

        await boundedStore.clearMemoryCache();
        expect(boundedStore.memoryCacheEntryCount, 0);
        expect(boundedStore.memoryCacheBytes, 0);
      });
    });

    test('evicts stale Cache API entry before falling back to memory when Cache.put fails', () async {
      final v1 = Uint8List.fromList([1, 1, 1]);
      final v2 = Uint8List.fromList([2, 2, 2, 2]);

      await store.writeCachedAsset(MediaCacheNamespace.contactCards, 'card-1', v1);
      expect(await store.readCachedAsset(MediaCacheNamespace.contactCards, 'card-1'), equals(v1));

      final sampleCache = await web.window.caches.open('bluebubbles-contact_cards').toDart;
      await _withCachePutFailing(sampleCache, () async {
        await store.writeCachedAsset(MediaCacheNamespace.contactCards, 'card-1', v2);
      });

      // Must read v2 from memory fallback rather than stale v1 from Cache API.
      expect(store.memoryCacheEntryCount, 1);
      expect(store.memoryCacheBytes, 4);
      expect(await store.readCachedAsset(MediaCacheNamespace.contactCards, 'card-1'), equals(v2));

      // Once Cache API recovers, writing v3 clears the memory fallback entry.
      final v3 = Uint8List.fromList([3, 3]);
      await store.writeCachedAsset(MediaCacheNamespace.contactCards, 'card-1', v3);
      expect(store.memoryCacheEntryCount, 0);
      expect(store.memoryCacheBytes, 0);
      expect(await store.readCachedAsset(MediaCacheNamespace.contactCards, 'card-1'), equals(v3));
    });

    test('saveOrDownloadFile handles bytes Blob URLs, fetchable remote URLs, headers, fallback, and null', () async {
      final spy = _AnchorDownloadSpy()..attach();
      String? testRemoteBlobUrl;

      try {
        // 1. Null / local-path-only source returns null and emits no anchor.
        expect(await store.saveOrDownloadFile(fileName: 'none.bin'), isNull);
        expect(await store.saveOrDownloadFile(fileName: 'local.bin', sourceLocalPath: '/tmp/nope.bin'), isNull);
        expect(spy.clicked, isEmpty);

        // 2. Bytes download creates a Blob URL, clicks hidden <a>, and removes <a> from DOM immediately.
        final bytes = Uint8List.fromList(utf8.encode('hello bluebubbles web'));
        final savedName = await store.saveOrDownloadFile(
          fileName: 'greeting.txt',
          bytes: bytes,
          mimeType: 'text/plain',
        );
        expect(savedName, 'greeting.txt');
        expect(spy.clicked, hasLength(1));
        expect(spy.clicked.single.isConnected, isFalse);

        final snap = spy.snapshots.single;
        expect(snap.download, 'greeting.txt');
        expect(snap.rel, 'noopener');
        expect(snap.target, isEmpty);
        expect(snap.display, 'none');
        expect(snap.href, startsWith('blob:'));

        // Fetch the live Blob URL to verify exact bytes & MIME type before the 60s revocation timer.
        final blobResp = await web.window.fetch(snap.href.toJS).toDart;
        expect(blobResp.ok, isTrue);
        final fetchedBlob = await blobResp.blob().toDart;
        expect(fetchedBlob.type, 'text/plain');
        final fetchedBytes = (await fetchedBlob.arrayBuffer().toDart).toDart.asUint8List();
        expect(fetchedBytes, equals(bytes));

        // 3. Fetchable remoteUrl (same-origin Blob URL) without headers -> wraps into new Blob download.
        final bareStore = WebMediaStore();
        final remotePayload = Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF]);
        testRemoteBlobUrl = web.URL.createObjectURL(
          web.Blob(<JSAny>[remotePayload.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream')),
        );
        final remoteName = await bareStore.saveOrDownloadFile(
          fileName: 'remote.bin',
          remoteUrl: Uri.parse(testRemoteBlobUrl),
        );
        expect(remoteName, 'remote.bin');
        expect(spy.clicked, hasLength(2));
        expect(spy.clicked.last.isConnected, isFalse);
        expect(spy.snapshots.last.download, 'remote.bin');
        expect(spy.snapshots.last.target, isEmpty);
        expect(spy.snapshots.last.href, startsWith('blob:'));
        expect(spy.snapshots.last.href, isNot(equals(testRemoteBlobUrl)));

        // 4. Fetchable same-origin URL WITH defaultHeaders exercises RequestInit(headers: ...).
        final sameOriginUrl = Uri.parse(web.window.location.href);
        final headerName = await store.saveOrDownloadFile(
          fileName: 'page.html',
          remoteUrl: sameOriginUrl,
        );
        expect(headerName, 'page.html');
        expect(spy.clicked, hasLength(3));
        expect(spy.clicked.last.isConnected, isFalse);
        expect(spy.snapshots.last.href, startsWith('blob:'));
        expect(spy.snapshots.last.target, isEmpty);

        // 5. Unfetchable remote URL gracefully falls back to target="_blank" with rel="noopener".
        final unreachable = Uri.parse('http://127.0.0.1:1/unreachable.pdf');
        final fallbackName = await bareStore.saveOrDownloadFile(
          fileName: 'unreachable.pdf',
          remoteUrl: unreachable,
        );
        expect(fallbackName, 'unreachable.pdf');
        expect(spy.clicked, hasLength(4));
        expect(spy.clicked.last.isConnected, isFalse);
        expect(spy.snapshots.last.href, unreachable.toString());
        expect(spy.snapshots.last.target, '_blank');
        expect(spy.snapshots.last.rel, 'noopener');
      } finally {
        spy.detach();
        if (testRemoteBlobUrl != null) {
          web.URL.revokeObjectURL(testRemoteBlobUrl);
        }
      }
    });
  });

  // ===========================================================================
  // 2. WebMediaPlayerAdapter (Real HTML5 <video> Playback via video_player_web)
  // ===========================================================================
  group('WebMediaPlayerAdapter (real browser HTML5)', () {
    late String wavBlobUrl;

    setUpAll(() {
      // `flutter test --platform chrome` does not invoke GeneratedPluginRegistrant,
      // so register the real web VideoPlayerPlugin explicitly to exercise live
      // browser HTML5 <video> elements.
      VideoPlayerPlatform.instance = VideoPlayerPlugin();
    });

    setUp(() {
      final wavBytes = _buildSilentWav(durationSeconds: 1.0);
      final blob = web.Blob(<JSAny>[wavBytes.toJS].toJS, web.BlobPropertyBag(type: 'audio/wav'));
      wavBlobUrl = web.URL.createObjectURL(blob);
    });

    tearDown(() {
      web.URL.revokeObjectURL(wavBlobUrl);
    });

    test('createMediaPlayerAdapter returns WebMediaPlayerAdapter and handles uninitialized no-ops', () async {
      expect(() => ensureMediaPlayerInitialized(), returnsNormally);

      final adapter = createMediaPlayerAdapter();
      expect(adapter, isA<WebMediaPlayerAdapter>());
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, 1.0);
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      // Safe no-ops before initialize.
      await adapter.play();
      await adapter.pause();
      await adapter.seek(const Duration(milliseconds: 250));
      await adapter.setVolume(0.5);
      await adapter.setLooping(true);

      // Empty source rejected cleanly.
      await expectLater(() => adapter.initialize(source: '   '), throwsArgumentError);
      expect(adapter.isInitialized, isFalse);

      await adapter.dispose();
    });

    test('loads real Blob WAV media, controls play/pause/volume/loop/seek/playbackRate, streams, and disposes cleanly',
        () async {
      final adapter = WebMediaPlayerAdapter();
      final playingEvents = <bool>[];
      final positionEvents = <Duration>[];
      final durationEvents = <Duration>[];

      final playingSub = adapter.playingStream.listen(playingEvents.add);
      final positionSub = adapter.positionStream.listen(positionEvents.add);
      final durationSub = adapter.durationStream.listen(durationEvents.add);

      try {
        await adapter.initialize(
          source: wavBlobUrl,
          isNetwork: true,
          autoPlay: false,
          looping: true,
          muted: true,
        );

        expect(adapter.isInitialized, isTrue);
        expect(adapter.controller, isNotNull);
        expect(adapter.controller!.value.isInitialized, isTrue);
        expect(adapter.controller!.value.isLooping, isTrue);
        expect(adapter.controller!.value.volume, 0.0);
        // Audio-only WAV has 0x0 video dimensions -> aspectRatio safely falls back to 1.0.
        expect(adapter.aspectRatio, 1.0);

        final duration = adapter.controller!.value.duration;
        expect(duration.inMilliseconds, inInclusiveRange(900, 1100));

        // Verify widget builder returns ClipRect (without controls) and Stack (with controls).
        expect(adapter.buildVideoWidget(fit: BoxFit.contain), isA<ClipRect>());
        expect(
          adapter.buildVideoWidget(fit: BoxFit.cover, controls: const SizedBox(key: ValueKey('overlay'))),
          isA<Stack>(),
        );

        // Start muted playback (allowed by Chromium autoplay policy) and verify playingStream.
        final startedPlaying = adapter.playingStream.firstWhere((playing) => playing);
        await adapter.play();
        expect(await startedPlaying.timeout(const Duration(seconds: 5)), isTrue);
        expect(adapter.isPlaying, isTrue);

        // Pause playback and verify playingStream emits false.
        final stoppedPlaying = adapter.playingStream.firstWhere((playing) => !playing);
        await adapter.pause();
        expect(await stoppedPlaying.timeout(const Duration(seconds: 5)), isFalse);
        expect(adapter.isPlaying, isFalse);

        // Volume clamping & updates on the real HTML5 element.
        await adapter.setVolume(2.5);
        expect(adapter.controller!.value.volume, 1.0);
        await adapter.setVolume(-1.0);
        expect(adapter.controller!.value.volume, 0.0);
        await adapter.setVolume(0.35);
        expect(adapter.controller!.value.volume, closeTo(0.35, 0.001));
        await adapter.setVolume(double.nan);
        expect(adapter.controller!.value.volume, 0.0);

        // Looping toggle.
        await adapter.setLooping(false);
        expect(adapter.controller!.value.isLooping, isFalse);

        // Playback speed via exposed VideoPlayerController.
        await adapter.controller!.setPlaybackSpeed(1.5);
        expect(adapter.controller!.value.playbackSpeed, closeTo(1.5, 0.001));

        // Seeking: forward seek + negative seek clamped to Duration.zero.
        await adapter.seek(const Duration(milliseconds: 400));
        expect(adapter.controller!.value.position.inMilliseconds, inInclusiveRange(350, 450));
        await adapter.seek(const Duration(seconds: -5));
        expect(adapter.controller!.value.position, Duration.zero);

        await Future<void>.delayed(Duration.zero);
        expect(durationEvents, isNotEmpty);
        expect(durationEvents.first.inMilliseconds, inInclusiveRange(900, 1100));
        expect(playingEvents, containsAllInOrder(<bool>[true, false]));
        expect(positionEvents, isNotEmpty);
      } finally {
        await playingSub.cancel();
        await positionSub.cancel();
        await durationSub.cancel();
      }

      // Idempotent disposal closes streams, clears controller, and rejects further initialize().
      final streamsClosed = Future.wait<void>(<Future<void>>[
        adapter.playingStream.drain<void>(),
        adapter.positionStream.drain<void>(),
        adapter.durationStream.drain<void>(),
      ]);

      await Future.wait<void>(<Future<void>>[adapter.dispose(), adapter.dispose()]);
      await adapter.dispose();
      await streamsClosed.timeout(const Duration(seconds: 3));

      expect(adapter.controller, isNull);
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, 1.0);
      expect(adapter.buildVideoWidget(), isA<SizedBox>());
      await expectLater(() => adapter.initialize(source: wavBlobUrl, isNetwork: true), throwsStateError);
    });

    test('renders real HTML5 <video> DOM element in widget tree and removes src on dispose', () async {
      final adapter = WebMediaPlayerAdapter();
      await adapter.initialize(source: wavBlobUrl, isNetwork: true, muted: true);

      // Verify VideoPlayer widget builds and references the live controller.
      final widget = adapter.buildVideoWidget(fit: BoxFit.contain);
      expect(widget, isA<ClipRect>());
      final fitted = (widget as ClipRect).child! as FittedBox;
      final sized = fitted.child! as SizedBox;
      expect(sized.width, 16.0);
      expect(sized.height, 9.0);
      expect(sized.child, isA<VideoPlayer>());
      expect((sized.child! as VideoPlayer).controller, same(adapter.controller));

      await adapter.dispose();
      // Ensure no active <video> elements pointing at wavBlobUrl remain attached in document.
      final videos = web.document.querySelectorAll('video');
      for (var i = 0; i < videos.length; i++) {
        final el = videos.item(i)! as web.HTMLVideoElement;
        expect(el.src, isNot(equals(wavBlobUrl)));
      }
    });

    test('recovers cleanly from corrupt media URL and supports re-initialization', () async {
      final badBlob = web.Blob(<JSAny>[Uint8List.fromList([0, 1, 2, 3, 4]).toJS].toJS, web.BlobPropertyBag(type: 'video/mp4'));
      final badUrl = web.URL.createObjectURL(badBlob);
      final adapter = WebMediaPlayerAdapter();

      try {
        await expectLater(
          () => adapter.initialize(source: badUrl, isNetwork: true),
          throwsA(anything),
        );
        expect(adapter.isInitialized, isFalse);
        expect(adapter.controller, isNull);

        // Subsequent valid initialize succeeds on the same adapter.
        await adapter.initialize(source: wavBlobUrl, isNetwork: true, muted: true);
        expect(adapter.isInitialized, isTrue);
        final firstController = adapter.controller;

        // Re-initializing tears down the previous controller and installs a fresh one.
        await adapter.initialize(source: wavBlobUrl, isNetwork: true, muted: false, looping: true);
        expect(adapter.isInitialized, isTrue);
        expect(adapter.controller, isNotNull);
        expect(adapter.controller, isNot(same(firstController)));
        expect(adapter.controller!.value.volume, 1.0);
        expect(adapter.controller!.value.isLooping, isTrue);
      } finally {
        await adapter.dispose();
        web.URL.revokeObjectURL(badUrl);
      }
    });

    test('disposing while initialize is in-flight cancels cleanly without leaking a controller', () async {
      final adapter = WebMediaPlayerAdapter();
      final initFuture = adapter.initialize(source: wavBlobUrl, isNetwork: true, muted: true);
      final disposeFuture = adapter.dispose();
      await Future.wait<void>(<Future<void>>[initFuture, disposeFuture]);

      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.controller, isNull);
    });
  });

  // ===========================================================================
  // 3. Drift Web / SQLite WASM (connection_web.dart, AppDatabase, Repos, FTS5)
  // ===========================================================================
  group('Drift Web / SQLite WASM (real browser)', () {
    late Uint8List sqlite3WasmBytes;
    late String driftWorkerJsSource;
    late WasmSqlite3 wasmSqlite3;

    setUpAll(() async {
      // Flutter's `flutter test --platform chrome` server serves `test/` rather than `web/`,
      // so we stream the exact repo `web/sqlite3.wasm` and `web/drift_worker.js` files from the
      // host test runner via `spawnHybridCode` into the browser.
      final channel = spawnHybridCode(r'''
        import 'dart:convert';
        import 'dart:io';
        import 'package:stream_channel/stream_channel.dart';

        Future<void> hybridMain(StreamChannel<dynamic> channel) async {
          final wasmBytes = await File('web/sqlite3.wasm').readAsBytes();
          final workerText = await File('web/drift_worker.js').readAsString();
          channel.sink.add(<String, String>{
            'wasmBase64': base64Encode(wasmBytes),
            'workerText': workerText,
          });
          await channel.sink.close();
        }
      ''');

      final payload = Map<String, dynamic>.from(await channel.stream.first as Map);
      sqlite3WasmBytes = base64Decode(payload['wasmBase64'] as String);
      driftWorkerJsSource = payload['workerText'] as String;

      wasmSqlite3 = await WasmSqlite3.load(sqlite3WasmBytes);
      wasmSqlite3.registerVirtualFileSystem(InMemoryFileSystem(), makeDefault: true);
    });

    test('connection_web.dart enforces web platform contracts and safe best-effort helpers', () async {
      expect(() => attachToDriftIsolate(Object()), throwsUnsupportedError);
      expect(() => openInMemoryDriftConnection(), throwsUnsupportedError);
      expect(() => AppDatabase.inMemory(), throwsUnsupportedError);

      // In flutter test (where web/ is not served at relative root), driftDatabaseExists
      // and deleteDriftDatabaseFiles degrade cleanly instead of throwing.
      expect(await driftDatabaseExists('ignored.sqlite'), isFalse);
      await expectLater(deleteDriftDatabaseFiles('ignored.sqlite'), completes);
    });

    test('WasmSqlite3 loads repo web/sqlite3.wasm with FTS5 enabled and AppDatabase schema', () async {
      final db = AppDatabase(WasmDatabase.inMemory(wasmSqlite3));
      try {
        final versionRow = await db.customSelect('SELECT sqlite_version() AS v').getSingle();
        final version = versionRow.read<String>('v');
        expect(version, startsWith('3.'));

        final fkRow = await db.customSelect('PRAGMA foreign_keys').getSingle();
        expect(fkRow.data.values.first, 1);

        // Verify FTS5 virtual table is operational in web/sqlite3.wasm
        // (sqlite3.wasm is built with SQLITE_OMIT_COMPILEOPTION_DIAGS so we query messages_fts directly).
        final ftsCountRow = await db.customSelect('SELECT count(*) AS cnt FROM messages_fts').getSingle();
        expect(ftsCountRow.read<int>('cnt'), 0);

        final tables = await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get();
        final tableNames = tables.map((r) => r.read<String>('name')).toSet();
        expect(
          tableNames,
          containsAll(<String>[
            'chats',
            'handles',
            'messages',
            'attachments',
            'contacts_v2',
            'custom_groups',
            'themes',
            'fcm_data',
            'messages_fts',
          ]),
        );
      } finally {
        await db.close();
      }
    });

    test('runs full CRUD, hydration, FTS5 search/triggers, and transaction rollback on WASM SQLite', () async {
      final db = AppDatabase(WasmDatabase.inMemory(wasmSqlite3));
      final handleRepo = DriftHandleRepository(db);
      final chatRepo = DriftChatRepository(db);
      final messageRepo = DriftMessageRepository(db);
      final attachmentRepo = DriftAttachmentRepository(db);
      final themeRepo = DriftThemeRepository(db);
      final txRunner = DriftTransactionRunner(db);

      try {
        // Watch active chat count reactively.
        final countEvents = <int>[];
        final countSub = chatRepo.watchActiveChatCount().listen(countEvents.add);

        // 1. Handles + Chats with linked participants & pinning order.
        final alice = await handleRepo.upsertHandle(
          Handle(address: '+15550001111', service: 'iMessage', formattedAddress: '(555) 000-1111'),
        );
        final bob = await handleRepo.upsertHandle(
          Handle(address: 'bob@example.com', service: 'iMessage'),
        );
        expect(alice.id, isNotNull);
        expect(bob.id, isNotNull);

        final chat1 = await chatRepo.upsertChat(
          Chat(
            guid: 'iMessage;-;+15550001111',
            chatIdentifier: '+15550001111',
            displayName: 'Alice',
            isPinned: true,
            pinIndex: 0,
            handles: [alice],
          ),
          syncHandles: true,
        );
        final chat2 = await chatRepo.upsertChat(
          Chat(
            guid: 'iMessage;-;bob@example.com',
            chatIdentifier: 'bob@example.com',
            displayName: 'Bob',
            isPinned: false,
            handles: [bob],
          ),
          syncHandles: true,
        );

        final activeChats = await chatRepo.getActiveChats();
        expect(activeChats.map((c) => c.guid), equals(<String>[chat1.guid, chat2.guid]));
        expect(activeChats.first.handles.single.address, '+15550001111');

        // 2. Messages + Attachments + latestMessage hydration.
        final now = DateTime.utc(2026, 12, 29, 12, 0, 0);
        final m1 = await messageRepo.upsertMessage(
          Message(
            guid: 'msg-wasm-1',
            chatId: chat1.id,
            handleFk: alice.id,
            text: 'Quantum rocket launch scheduled for tomorrow',
            subject: 'Mission Briefing',
            dateCreated: now,
            isFromMe: false,
            hasAttachments: true,
          ),
        );
        final m2 = await messageRepo.upsertMessage(
          Message(
            guid: 'msg-wasm-2',
            chatId: chat2.id,
            handleFk: bob.id,
            text: 'Lunch at the quantum cafe near downtown',
            dateCreated: now.add(const Duration(minutes: 5)),
            isFromMe: true,
          ),
        );
        // Reaction message that should be excluded when excludeReactions: true.
        await messageRepo.upsertMessage(
          Message(
            guid: 'msg-wasm-react',
            chatId: chat1.id,
            handleFk: alice.id,
            text: 'Loved "Quantum rocket launch"',
            associatedMessageGuid: m1.guid,
            associatedMessageType: 'love',
            dateCreated: now.add(const Duration(minutes: 6)),
            isFromMe: false,
          ),
        );

        final att = await attachmentRepo.upsertAttachment(
          Attachment(
            guid: 'att-wasm-1',
            messageId: m1.id,
            mimeType: 'image/png',
            transferName: 'blueprint.png',
            totalBytes: 4096,
          ),
        );
        expect(att.id, isNotNull);

        await chatRepo.updateLatestMessage(chat1.id!, m1.id, m1.dateCreated);
        final hydratedChat1 = await chatRepo.findById(chat1.id!);
        expect(hydratedChat1?.latestMessage?.guid, 'msg-wasm-1');

        final chat1Messages = await messageRepo.getMessagesForChat(chat1.id!);
        final hydratedM1 = chat1Messages.firstWhere((m) => m.guid == 'msg-wasm-1');
        expect(hydratedM1.handle?.address, '+15550001111');
        expect(hydratedM1.attachments.single.guid, 'att-wasm-1');

        // 3. FTS5 search: multi-token prefix, subject, chat filter, excludeReactions, operator injection.
        final multiToken = await messageRepo.searchMessages('quant rock', excludeReactions: true);
        expect(multiToken.map((m) => m.guid), equals(<String>['msg-wasm-1']));

        final subjectHit = await messageRepo.searchMessages('Briefing');
        expect(subjectHit.map((m) => m.guid), equals(<String>['msg-wasm-1']));

        final scopedToChat2 = await messageRepo.searchMessages('quantum', chatId: chat2.id);
        expect(scopedToChat2.map((m) => m.guid), equals(<String>['msg-wasm-2']));

        final outgoingOnly = await messageRepo.searchMessages('quantum', isFromMe: true);
        expect(outgoingOnly.map((m) => m.guid), equals(<String>['msg-wasm-2']));

        // Arbitrary FTS5 operators / punctuation must never throw syntax errors.
        expect(await messageRepo.searchMessages('AND OR NOT "foo":bar ???'), isEmpty);

        // 4. FTS5 UPDATE & DELETE triggers + bulk trigger drop/rebuild cycle.
        m2.text = 'Dinner at the nebula bistro';
        await messageRepo.upsertMessage(m2);
        expect(await messageRepo.searchMessages('cafe'), isEmpty);
        expect((await messageRepo.searchMessages('nebula')).map((m) => m.guid), equals(<String>['msg-wasm-2']));

        await messageRepo.deleteByGuid('msg-wasm-2');
        expect(await messageRepo.searchMessages('nebula'), isEmpty);

        await db.dropFtsTriggers();
        await messageRepo.upsertMessage(
          Message(
            guid: 'msg-wasm-bulk',
            chatId: chat2.id,
            text: 'Hyperdrive calibration complete',
            dateCreated: now.add(const Duration(minutes: 10)),
            isFromMe: true,
          ),
        );
        await db.recreateFtsTriggersAndRebuild();
        expect(
          (await messageRepo.searchMessages('hyperdrive')).map((m) => m.guid),
          equals(<String>['msg-wasm-bulk']),
        );

        // 5. DatabaseTransactionRunner atomicity: commit and rollback on error.
        await txRunner.runInTransaction(() async {
          await chatRepo.upsertChat(Chat(guid: 'iMessage;-;tx-commit', displayName: 'Committed'));
        });
        expect(await chatRepo.findByGuid('iMessage;-;tx-commit'), isNotNull);

        await expectLater(
          () => txRunner.runInTransaction(() async {
            await chatRepo.upsertChat(Chat(guid: 'iMessage;-;tx-rollback', displayName: 'RolledBack'));
            throw StateError('intentional rollback');
          }),
          throwsStateError,
        );
        expect(await chatRepo.findByGuid('iMessage;-;tx-rollback'), isNull);

        // 6. resetMessagingData wipes messaging tables & FTS5 while preserving themes.
        await themeRepo.upsertTheme(ThemeStruct(name: 'Wasm Dark'));
        await db.resetMessagingData();
        expect(await chatRepo.countActiveChats(), 0);
        expect(await messageRepo.searchMessages('quantum'), isEmpty);
        expect(await themeRepo.findByName('Wasm Dark'), isNotNull);

        await Future<void>.delayed(Duration.zero);
        expect(countEvents, isNotEmpty);
        await countSub.cancel();
      } finally {
        await db.close();
      }
    });

    test('WasmDatabase.open persists data & FTS5 across close/reopen using repo drift_worker.js and cleans up',
        () async {
      final dbName = 'bb_web_integration_${DateTime.now().microsecondsSinceEpoch}';
      final wasmUrl = web.URL.createObjectURL(
        web.Blob(<JSAny>[sqlite3WasmBytes.toJS].toJS, web.BlobPropertyBag(type: 'application/wasm')),
      );
      final workerUrl = web.URL.createObjectURL(
        web.Blob(<JSAny>[driftWorkerJsSource.toJS].toJS, web.BlobPropertyBag(type: 'application/javascript')),
      );

      try {
        // First session: open persistent browser storage via real drift_worker.js.
        final firstOpen = await WasmDatabase.open(
          databaseName: dbName,
          sqlite3Uri: Uri.parse(wasmUrl),
          driftWorkerUri: Uri.parse(workerUrl),
        );
        expect(firstOpen.chosenImplementation, isNot(WasmStorageImplementation.inMemory));

        final db1 = AppDatabase(firstOpen.resolvedExecutor);
        try {
          final chats = DriftChatRepository(db1);
          final messages = DriftMessageRepository(db1);
          final chat = await chats.upsertChat(Chat(guid: 'iMessage;-;persist@test', displayName: 'Persistent Chat'));
          await messages.upsertMessage(
            Message(
              guid: 'msg-persist-1',
              chatId: chat.id,
              text: 'Survives browser worker restart via IndexedDB or OPFS',
              dateCreated: DateTime.utc(2026, 12, 29, 15, 0, 0),
              isFromMe: true,
            ),
          );
        } finally {
          await db1.close();
        }

        // Second session: reopen same databaseName and verify persisted row + FTS5 index!
        final secondOpen = await WasmDatabase.open(
          databaseName: dbName,
          sqlite3Uri: Uri.parse(wasmUrl),
          driftWorkerUri: Uri.parse(workerUrl),
        );
        expect(secondOpen.chosenImplementation, firstOpen.chosenImplementation);

        final db2 = AppDatabase(secondOpen.resolvedExecutor);
        try {
          final chats = DriftChatRepository(db2);
          final messages = DriftMessageRepository(db2);

          final reloadedChat = await chats.findByGuid('iMessage;-;persist@test');
          expect(reloadedChat, isNotNull);
          expect(reloadedChat!.displayName, 'Persistent Chat');

          final hits = await messages.searchMessages('Survives restart');
          expect(hits.map((m) => m.guid), equals(<String>['msg-persist-1']));
        } finally {
          await db2.close();
        }

        // Probe and delete the test database so no browser storage is leaked.
        final probed = await WasmDatabase.probe(
          sqlite3Uri: Uri.parse(wasmUrl),
          driftWorkerUri: Uri.parse(workerUrl),
          databaseName: dbName,
        );
        final matches = probed.existingDatabases.where((db) => db.$2 == dbName).toList();
        expect(matches, isNotEmpty);
        for (final existing in matches) {
          await probed.deleteDatabase(existing);
        }

        final afterDelete = await WasmDatabase.probe(
          sqlite3Uri: Uri.parse(wasmUrl),
          driftWorkerUri: Uri.parse(workerUrl),
          databaseName: dbName,
        );
        expect(afterDelete.existingDatabases.where((db) => db.$2 == dbName), isEmpty);
      } finally {
        web.URL.revokeObjectURL(wasmUrl);
        web.URL.revokeObjectURL(workerUrl);
      }
    });
  });
}
