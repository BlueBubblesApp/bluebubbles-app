import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('MediaCacheNamespace & CachedAssetImageProvider URI helpers', () {
    test('formatUri and parseUri round-trip all namespaces and reject invalid URIs', () {
      for (final ns in MediaCacheNamespace.values) {
        expect(MediaCacheNamespace.fromKey(ns.key), ns);
        final uri = CachedAssetImageProvider.formatUri(ns, 'item/sub_1.png');
        final parsed = CachedAssetImageProvider.parseUri(uri);
        expect(parsed, isNotNull);
        expect(parsed!.namespace, ns);
        expect(parsed.key, 'item/sub_1.png');
      }

      expect(MediaCacheNamespace.fromKey('nonexistent'), isNull);
      expect(CachedAssetImageProvider.parseUri('/local/path.png'), isNull);
      expect(CachedAssetImageProvider.parseUri('media://unknown_ns/key'), isNull);
      expect(CachedAssetImageProvider.parseUri('media://contact_avatars/'), isNull);
      expect(CachedAssetImageProvider.parseUri('media:///key'), isNull);
    });

    test('CachedAssetImageProvider value equality and headless evictFromCache do not throw', () {
      const a = CachedAssetImageProvider(MediaCacheNamespace.chatAvatars, 'chat-1');
      const b = CachedAssetImageProvider(MediaCacheNamespace.chatAvatars, 'chat-1');
      const c = CachedAssetImageProvider(MediaCacheNamespace.chatAvatars, 'chat-2');

      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));

      // Safe when PaintingBinding is not initialized
      expect(() => CachedAssetImageProvider.evictFromCache(MediaCacheNamespace.chatAvatars, 'chat-1'), returnsNormally);
    });
  });

  group('MediaStore static helpers', () {
    test('sanitizeCacheSegment prevents path traversal and produces deterministic collision-free keys', () {
      expect(MediaStore.sanitizeCacheSegment(''), '_');
      expect(MediaStore.sanitizeCacheSegment('../etc/passwd'), isNot(contains('..')));
      expect(MediaStore.sanitizeCacheSegment('../etc/passwd'), isNot(contains('/')));
      expect(MediaStore.sanitizeCacheSegment('a/b'), isNot(MediaStore.sanitizeCacheSegment('a_b')));
      expect(MediaStore.sanitizeCacheSegment('avatar.png'), 'avatar.png');
      expect(MediaStore.sanitizeCacheSegment('.hidden'), startsWith('%2E'));
    });

    test('buildAttachmentDownloadUri constructs authenticated endpoint URLs and falls back to webUrl', () {
      final uri = MediaStore.buildAttachmentDownloadUri(
        serverApiRoot: 'https://bb.example.com/api/v1/',
        attachmentGuid: 'att-123',
        authGuid: 'secret-pw',
        original: true,
      );
      expect(uri.toString(), 'https://bb.example.com/api/v1/attachment/att-123/download?guid=secret-pw&original=true');

      final fallback = MediaStore.buildAttachmentDownloadUri(
        serverApiRoot: null,
        attachmentGuid: null,
        authGuid: 'pw',
        fallbackWebUrl: 'https://cdn.example.com/media/1.jpg',
      );
      expect(fallback.toString(), 'https://cdn.example.com/media/1.jpg?guid=pw');

      expect(
        MediaStore.buildAttachmentDownloadUri(serverApiRoot: null, attachmentGuid: null, fallbackWebUrl: 'not-a-url'),
        isNull,
      );
    });
  });

  group('NativeMediaStore headers, candidate order, and downloads', () {
    late Directory tempDir;
    late NativeMediaStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_media_ext_');
      store = NativeMediaStore(
        baseDirOverride: tempDir.path,
        defaultServerApiRoot: () => 'https://bb.example.com/api/v1',
        defaultAuthGuid: () => 'pw-123',
        defaultHeaders: () => const {'Authorization': 'Bearer tok', 'X-Custom': '1'},
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('forwards defaultHeaders into RemoteStreamAttachmentSource and NetworkImage fallback', () {
      final att = Attachment(guid: 'remote-att', transferName: 'pic.jpg', mimeType: 'image/jpeg');
      final source = store.resolveAttachmentSource(att);
      expect(source, isA<RemoteStreamAttachmentSource>());
      final remote = source! as RemoteStreamAttachmentSource;
      expect(remote.headers, {'Authorization': 'Bearer tok', 'X-Custom': '1'});
      expect(remote.url.queryParameters['guid'], 'pw-123');

      final provider = store.resolveImageProvider(att);
      expect(provider, isA<NetworkImage>());
      expect((provider! as NetworkImage).headers, {'Authorization': 'Bearer tok', 'X-Custom': '1'});
    });

    test('prefers preview > converted > original according to flags and writes sanitized downloads', () async {
      final attDir = Directory(p.join(tempDir.path, 'attachments', 'att-heic'));
      await attDir.create(recursive: true);
      final orig = File(p.join(attDir.path, 'photo.heic'))..writeAsBytesSync([1, 2, 3]);
      final conv = File(p.join(attDir.path, 'photo.heic.jpg'))..writeAsBytesSync([4, 5, 6]);
      final prev = File(p.join(attDir.path, 'photo.heic.preview.q50.jpg'))..writeAsBytesSync([7, 8, 9]);

      final att = Attachment(guid: 'att-heic', transferName: 'photo.heic', mimeType: 'image/heic');

      final origSrc = store.resolveAttachmentSource(att, preferConverted: false) as LocalFileAttachmentSource;
      expect(origSrc.filePath, orig.path);

      final convSrc = store.resolveAttachmentSource(att, preferConverted: true) as LocalFileAttachmentSource;
      expect(convSrc.filePath, conv.path);

      final prevSrc = store.resolveAttachmentSource(att, previewQuality: 50) as LocalFileAttachmentSource;
      expect(prevSrc.filePath, prev.path);

      // saveOrDownloadFile sanitizes traversal filenames
      final saved = await store.saveOrDownloadFile(
        fileName: '../../evil:name?.jpg',
        bytes: Uint8List.fromList([10, 20, 30]),
      );
      expect(saved, isNotNull);
      expect(p.dirname(saved!), p.join(tempDir.path, 'downloads'));
      expect(p.basename(saved), 'evil_name_.jpg');
      expect(await File(saved).readAsBytes(), [10, 20, 30]);
    });
  });
}
