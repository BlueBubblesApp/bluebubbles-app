import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('AttachmentSource', () {
    test('reports helper getters accurately for each sealed variant', () {
      const local = LocalFileAttachmentSource('/tmp/photo.jpg', mimeType: 'image/jpeg', fileName: 'photo.jpg');
      expect(local.isLocal, isTrue);
      expect(local.isMemory, isFalse);
      expect(local.isRemote, isFalse);
      expect(local.filePath, '/tmp/photo.jpg');
      expect(local.mimeType, 'image/jpeg');
      expect(local.fileName, 'photo.jpg');

      final memory = MemoryBytesAttachmentSource(
        Uint8List.fromList([1, 2, 3]),
        mimeType: 'image/png',
        fileName: 'sticker.png',
      );
      expect(memory.isLocal, isFalse);
      expect(memory.isMemory, isTrue);
      expect(memory.isRemote, isFalse);
      expect(memory.bytes, [1, 2, 3]);

      final remote = RemoteStreamAttachmentSource(
        Uri.parse('https://bb.example.com/api/v1/attachment/att-1/download?guid=secret'),
        headers: const {'X-Test': '1'},
        mimeType: 'video/mp4',
        fileName: 'clip.mp4',
      );
      expect(remote.isLocal, isFalse);
      expect(remote.isMemory, isFalse);
      expect(remote.isRemote, isTrue);
      expect(remote.headers, {'X-Test': '1'});
    });
  });

  group('MediaStore.buildAttachmentDownloadUri', () {
    test('builds authenticated download URI and strips trailing slashes', () {
      final uri = MediaStore.buildAttachmentDownloadUri(
        serverApiRoot: 'https://server.example.com/api/v1/',
        attachmentGuid: 'p:0/att-123',
        authGuid: 'secret-token',
      );

      expect(uri, isNotNull);
      expect(uri.toString(), 'https://server.example.com/api/v1/attachment/p:0/att-123/download?guid=secret-token');
    });

    test('omits guid query param when authGuid is null or empty', () {
      final uri = MediaStore.buildAttachmentDownloadUri(
        serverApiRoot: 'https://server.example.com/api/v1',
        attachmentGuid: 'att-456',
      );

      expect(uri, isNotNull);
      expect(uri.toString(), 'https://server.example.com/api/v1/attachment/att-456/download');
    });

    test('falls back to attachment webUrl when serverApiRoot is missing', () {
      final uri = MediaStore.buildAttachmentDownloadUri(
        serverApiRoot: null,
        attachmentGuid: 'att-456',
        authGuid: 'abc',
        fallbackWebUrl: 'https://server.example.com/api/v1/attachment/att-456/download',
      );

      expect(uri, isNotNull);
      expect(uri.toString(), 'https://server.example.com/api/v1/attachment/att-456/download?guid=abc');
    });

    test('returns null when neither serverApiRoot+guid nor fallbackWebUrl is usable', () {
      expect(MediaStore.buildAttachmentDownloadUri(serverApiRoot: null, attachmentGuid: 'att-1'), isNull);
      expect(
        MediaStore.buildAttachmentDownloadUri(serverApiRoot: 'https://server.example.com/api/v1', attachmentGuid: null),
        isNull,
      );
    });
  });

  group('NativeMediaStore', () {
    late Directory tempDir;
    late NativeMediaStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_media_store_test_');
      store = NativeMediaStore(baseDirOverride: tempDir.path);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('createPlatformMediaStore returns NativeMediaStore on VM', () {
      expect(createPlatformMediaStore(), isA<NativeMediaStore>());
    });

    group('small-asset cache', () {
      test('supports read, write, has, delete, and clearNamespace', () async {
        final payload = Uint8List.fromList([10, 20, 30, 40]);

        expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), isFalse);
        expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), isNull);

        await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1', payload);
        expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), isTrue);
        expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), equals(payload));

        // Overwrite existing entry.
        final updated = Uint8List.fromList([99, 98, 97]);
        await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1', updated);
        expect(await store.readCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), equals(updated));

        // Add second key in same namespace and one key in a different namespace.
        await store.writeCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-2', Uint8List.fromList([1, 2]));
        await store.writeCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1', Uint8List.fromList([5, 6, 7]));

        // Delete a single key.
        await store.deleteCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1');
        expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-1'), isFalse);
        expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-2'), isTrue);

        // Deleting a non-existent key is a safe no-op.
        await store.deleteCachedAsset(MediaCacheNamespace.urlPreviews, 'does-not-exist');

        // Clear one namespace without touching another namespace.
        await store.clearNamespace(MediaCacheNamespace.urlPreviews);
        expect(await store.hasCachedAsset(MediaCacheNamespace.urlPreviews, 'hash-2'), isFalse);
        expect(await store.hasCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1'), isTrue);
        expect(
          await store.readCachedAsset(MediaCacheNamespace.chatAvatars, 'chat-1'),
          equals(Uint8List.fromList([5, 6, 7])),
        );
      });

      test('sanitizes special characters and path traversal keys safely', () async {
        final bytes = Uint8List.fromList([7, 8, 9]);
        const trickyKey = '../iMessage;-;+15551234567/avatar.jpg';

        await store.writeCachedAsset(MediaCacheNamespace.chatAvatars, trickyKey, bytes);
        expect(await store.hasCachedAsset(MediaCacheNamespace.chatAvatars, trickyKey), isTrue);
        expect(await store.readCachedAsset(MediaCacheNamespace.chatAvatars, trickyKey), equals(bytes));

        // Ensure nothing was written outside tempDir/media_cache.
        final cacheRoot = Directory(p.join(tempDir.path, 'media_cache'));
        final writtenFiles = cacheRoot.listSync(recursive: true).whereType<File>().toList();
        expect(writtenFiles, hasLength(1));
        expect(p.isWithin(cacheRoot.path, writtenFiles.single.path), isTrue);
      });

      test('MediaCacheNamespace.fromKey and CachedAssetImageProvider URI round-trip', () {
        for (final ns in MediaCacheNamespace.values) {
          expect(MediaCacheNamespace.fromKey(ns.key), ns);
          final uri = CachedAssetImageProvider.formatUri(ns, 'item.bin');
          expect(uri, 'media://${ns.key}/item.bin');
          expect(CachedAssetImageProvider.parseUri(uri), (namespace: ns, key: 'item.bin'));
        }
        expect(MediaCacheNamespace.fromKey('unknown_ns'), isNull);
        expect(CachedAssetImageProvider.parseUri('media://unknown_ns/item.bin'), isNull);
        expect(CachedAssetImageProvider.parseUri('/local/path.jpg'), isNull);
      });
    });

    group('resolveAttachmentSource', () {
      test('resolves in-memory bytes first', () {
        final data = Uint8List.fromList([1, 2, 3, 4]);
        final attachment = Attachment(
          guid: 'att-mem-1',
          transferName: 'photo.jpg',
          mimeType: 'image/jpeg',
          bytes: data,
        );

        final source = store.resolveAttachmentSource(
          attachment,
          serverApiRoot: 'https://server.example.com/api/v1',
          authGuid: 'secret',
        );

        expect(source, isA<MemoryBytesAttachmentSource>());
        final mem = source! as MemoryBytesAttachmentSource;
        expect(mem.isMemory, isTrue);
        expect(mem.bytes, equals(data));
        expect(mem.mimeType, 'image/jpeg');
        expect(mem.fileName, 'photo.jpg');
      });

      test('resolves local file when present on disk', () async {
        final attachment = Attachment(guid: 'att-local-1', transferName: 'sunset.jpg', mimeType: 'image/jpeg');
        final file = File(p.join(tempDir.path, 'attachments', 'att-local-1', 'sunset.jpg'));
        await file.parent.create(recursive: true);
        await file.writeAsBytes([1, 2, 3]);

        final source = store.resolveAttachmentSource(
          attachment,
          serverApiRoot: 'https://server.example.com/api/v1',
          authGuid: 'secret',
        );

        expect(source, isA<LocalFileAttachmentSource>());
        final local = source! as LocalFileAttachmentSource;
        expect(local.isLocal, isTrue);
        expect(local.filePath, file.path);
        expect(local.mimeType, 'image/jpeg');
        expect(local.fileName, 'sunset.jpg');
      });

      test('prefers converted and preview files when requested and present', () async {
        final attachment = Attachment(guid: 'att-heic-1', transferName: 'IMG_0001.HEIC', mimeType: 'image/heic');
        final basePath = p.join(tempDir.path, 'attachments', 'att-heic-1', 'IMG_0001.HEIC');
        final originalFile = File(basePath);
        final convertedFile = File('$basePath.jpg');
        final previewFile = File('$basePath.preview.q75.jpg');

        await originalFile.parent.create(recursive: true);
        await originalFile.writeAsBytes([1]);
        await convertedFile.writeAsBytes([2]);
        await previewFile.writeAsBytes([3]);

        final originalSource = store.resolveAttachmentSource(attachment);
        expect((originalSource! as LocalFileAttachmentSource).filePath, originalFile.path);

        final convertedSource = store.resolveAttachmentSource(attachment, preferConverted: true);
        expect((convertedSource! as LocalFileAttachmentSource).filePath, convertedFile.path);
        expect(convertedSource.mimeType, 'image/jpeg');

        final previewSource = store.resolveAttachmentSource(attachment, previewQuality: 75);
        expect((previewSource! as LocalFileAttachmentSource).filePath, previewFile.path);
        expect(previewSource.mimeType, 'image/jpeg');
      });

      test('falls back to RemoteStreamAttachmentSource when file is absent locally', () {
        final attachment = Attachment(guid: 'att-remote-1', transferName: 'clip.mp4', mimeType: 'video/mp4');

        final source = store.resolveAttachmentSource(
          attachment,
          serverApiRoot: 'https://server.example.com/api/v1',
          authGuid: 'auth-999',
        );

        expect(source, isA<RemoteStreamAttachmentSource>());
        final remote = source! as RemoteStreamAttachmentSource;
        expect(remote.isRemote, isTrue);
        expect(
          remote.url.toString(),
          'https://server.example.com/api/v1/attachment/att-remote-1/download?guid=auth-999',
        );
        expect(remote.mimeType, 'video/mp4');
        expect(remote.fileName, 'clip.mp4');
      });

      test('returns null when no memory bytes, local file, or remote config exist', () {
        final attachment = Attachment(guid: 'att-missing', transferName: 'missing.png', mimeType: 'image/png');
        expect(store.resolveAttachmentSource(attachment), isNull);
      });
    });

    group('resolveImageProvider', () {
      test('returns MemoryImage for in-memory attachment', () {
        final data = Uint8List.fromList([137, 80, 78, 71]);
        final attachment = Attachment(guid: 'img-mem', transferName: 'a.png', mimeType: 'image/png', bytes: data);

        final provider = store.resolveImageProvider(attachment);
        expect(provider, isA<MemoryImage>());
        expect((provider! as MemoryImage).bytes, equals(data));
      });

      test('returns FileImage for local disk attachment', () async {
        final attachment = Attachment(guid: 'img-disk', transferName: 'b.jpg', mimeType: 'image/jpeg');
        final file = File(p.join(tempDir.path, 'attachments', 'img-disk', 'b.jpg'));
        await file.parent.create(recursive: true);
        await file.writeAsBytes([0xFF, 0xD8, 0xFF]);

        final provider = store.resolveImageProvider(attachment);
        expect(provider, isA<FileImage>());
        expect((provider! as FileImage).file.path, file.path);
      });

      test('returns NetworkImage for remote fallback attachment', () {
        final attachment = Attachment(guid: 'img-net', transferName: 'c.png', mimeType: 'image/png');

        final provider = store.resolveImageProvider(
          attachment,
          serverApiRoot: 'https://server.example.com/api/v1',
          authGuid: 'pw',
        );
        expect(provider, isA<NetworkImage>());
        expect(
          (provider! as NetworkImage).url,
          'https://server.example.com/api/v1/attachment/img-net/download?guid=pw',
        );
      });

      test('returns null when attachment cannot be resolved', () {
        final attachment = Attachment(guid: 'img-none', transferName: 'none.png', mimeType: 'image/png');
        expect(store.resolveImageProvider(attachment), isNull);
      });
    });

    group('saveOrDownloadFile', () {
      test('writes bytes to downloads directory and returns saved path', () async {
        final payload = Uint8List.fromList([1, 3, 5, 7]);
        final savedPath = await store.saveOrDownloadFile(
          fileName: 'report.pdf',
          bytes: payload,
          mimeType: 'application/pdf',
        );

        expect(savedPath, isNotNull);
        expect(savedPath, p.join(tempDir.path, 'downloads', 'report.pdf'));
        expect(await File(savedPath!).readAsBytes(), equals(payload));
      });

      test('copies local file to downloads directory', () async {
        final srcFile = File(p.join(tempDir.path, 'source.txt'));
        await srcFile.writeAsString('hello bluebubbles');

        final savedPath = await store.saveOrDownloadFile(
          fileName: 'copied.txt',
          sourceLocalPath: srcFile.path,
          mimeType: 'text/plain',
        );

        expect(savedPath, isNotNull);
        expect(await File(savedPath!).readAsString(), 'hello bluebubbles');
      });

      test('returns null when no valid source is supplied', () async {
        expect(await store.saveOrDownloadFile(fileName: 'empty.bin'), isNull);
        expect(
          await store.saveOrDownloadFile(
            fileName: 'missing.bin',
            sourceLocalPath: p.join(tempDir.path, 'does_not_exist.bin'),
          ),
          isNull,
        );
      });
    });

    group('imageProviderFor and readFileBytes', () {
      test('imageProviderFor prefers localPath, then bytes, then attachment fallback', () async {
        final f = File(p.join(tempDir.path, 'pic.png'));
        await f.writeAsBytes([1, 2, 3]);
        final mem = Uint8List.fromList([4, 5, 6]);

        final fromPath = store.imageProviderFor(localPath: f.path, bytes: mem);
        expect(fromPath, isA<FileImage>());
        expect((fromPath! as FileImage).file.path, f.path);

        final fromBytes = store.imageProviderFor(bytes: mem);
        expect(fromBytes, isA<MemoryImage>());
        expect((fromBytes! as MemoryImage).bytes, equals(mem));

        final att = Attachment(guid: 'att-fallback', transferName: 'x.png', bytes: mem);
        final fromAtt = store.imageProviderFor(attachment: att);
        expect(fromAtt, isA<MemoryImage>());
      });

      test('readFileBytes returns provided bytes or reads from localPath', () async {
        final f = File(p.join(tempDir.path, 'card.vcf'));
        await f.writeAsBytes([7, 8, 9]);

        expect(await store.readFileBytes(bytes: Uint8List.fromList([1, 2])), equals([1, 2]));
        expect(await store.readFileBytes(localPath: f.path), equals([7, 8, 9]));
        expect(await store.readFileBytes(localPath: p.join(tempDir.path, 'missing.vcf')), isNull);
      });
    });
  });
}
