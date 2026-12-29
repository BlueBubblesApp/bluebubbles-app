import 'dart:async';
import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:bluebubbles/services/ui/cache/app_caches.dart';
import 'package:bluebubbles/services/ui/cache/cache_service.dart';
import 'package:bluebubbles/services/ui/cache/clearable_cache.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

class _FakeCache extends ClearableCache {
  _FakeCache({
    required this.id,
    this.kind = CacheKind.memory,
    this.supportsTrim = false,
    int? initialBytes,
    int? initialEntries,
    this.throwOnClear = false,
    this.clearGate,
  }) : _bytes = initialBytes,
       _entries = initialEntries;

  @override
  final String id;
  @override
  String get description => 'Fake $id';
  @override
  final CacheKind kind;
  @override
  final bool supportsTrim;

  int? _bytes;
  int? _entries;
  final bool throwOnClear;
  final Completer<void>? clearGate;
  final List<String> ops = [];

  @override
  int? get currentSizeBytes => _bytes;
  @override
  int? get entryCount => _entries;

  @override
  Future<void> clear() async {
    ops.add('clear');
    if (clearGate != null) await clearGate!.future;
    if (throwOnClear) throw StateError('clear failed');
    if (_bytes != null) _bytes = 0;
    if (_entries != null) _entries = 0;
  }

  @override
  Future<void> trimTo(int maxBytes) async {
    ops.add('trim:$maxBytes');
    if (_bytes != null && _bytes! > maxBytes) _bytes = maxBytes;
  }
}

class _FakeMediaStore extends MediaStore {
  int bytes = 4096;
  int entries = 4;

  @override
  int? get memoryCacheBytes => bytes;
  @override
  int? get memoryCacheEntryCount => entries;
  @override
  Future<void> clearMemoryCache() async {
    bytes = 0;
    entries = 0;
  }

  @override
  Future<void> clearNamespace(MediaCacheNamespace namespace) async {}
  @override
  Future<void> deleteCachedAsset(MediaCacheNamespace namespace, String key) async {}
  @override
  Future<bool> hasCachedAsset(MediaCacheNamespace namespace, String key) async => false;
  @override
  ImageProvider? imageProviderFor({Uint8List? bytes, String? localPath, Attachment? attachment, bool preferConverted = false}) => null;
  @override
  Future<Uint8List?> readCachedAsset(MediaCacheNamespace namespace, String key) async => null;
  @override
  Future<Uint8List?> readFileBytes({Uint8List? bytes, String? localPath}) async => bytes;
  @override
  AttachmentSource? resolveAttachmentSource(Attachment attachment, {bool preferConverted = false, int? previewQuality, String? serverApiRoot, String? authGuid}) => null;
  @override
  ImageProvider? resolveImageProvider(Attachment attachment, {bool preferConverted = false, int? previewQuality, String? serverApiRoot, String? authGuid}) => null;
  @override
  Future<String?> saveOrDownloadFile({required String fileName, Uint8List? bytes, String? sourceLocalPath, Uri? remoteUrl, String? mimeType}) async => null;
  @override
  Future<void> writeCachedAsset(MediaCacheNamespace namespace, String key, Uint8List bytes) async {}
}

void main() {
  group('ClearableCache helpers & parseExcludedCacheIds', () {
    test('parses purge level names, formats bytes, and splits excluded cache ids', () {
      expect(cachePurgeLevelFromName('light'), CachePurgeLevel.light);
      expect(cachePurgeLevelFromName('moderate'), CachePurgeLevel.moderate);
      expect(cachePurgeLevelFromName('aggressive'), CachePurgeLevel.aggressive);
      expect(cachePurgeLevelFromName('off'), isNull);
      expect(cachePurgeLevelFromName('unknown'), isNull);
      expect(cachePurgeLevelName(null), 'off');
      expect(cachePurgeLevelName(CachePurgeLevel.light), 'light');

      expect(formatCacheBytes(512), '512 B');
      expect(formatCacheBytes(2048), '2.0 KB');
      expect(formatCacheBytes(3 * 1024 * 1024), '3.0 MB');

      expect(parseExcludedCacheIds(' images, videoPlayers , , engine '), {'images', 'videoPlayers', 'engine'});
      expect(parseExcludedCacheIds(''), isEmpty);
    });
  });

  group('CacheService', () {
    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
    });

    tearDown(() {
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('applies light/moderate/aggressive policies, skips excluded & disk caches, and tracks freed bytes', () async {
      final svc = CacheService();
      final images = _FakeCache(id: 'images', supportsTrim: true, initialBytes: 1000, initialEntries: 10);
      final videos = _FakeCache(id: 'videoPlayers', initialBytes: 2000, initialEntries: 2);
      final other = _FakeCache(id: 'other', initialBytes: 500, initialEntries: 5);
      final disk = _FakeCache(id: 'diskCache', kind: CacheKind.disk, initialBytes: 5000);

      svc.registerAll([images, videos, other, disk]);
      expect(svc.measurableBytes, 8500);
      expect(svc.snapshot()['images']?.bytes, 1000);

      // Light: images trimmed to 25% (250), videos & other skipped, disk untouched
      final lightReport = await svc.purge(CachePurgeLevel.light, reason: 'bg');
      expect(images.ops, ['trim:250']);
      expect(videos.ops, isEmpty);
      expect(other.ops, isEmpty);
      expect(disk.ops, isEmpty);
      expect(lightReport.bytesFreed, 750);

      // Moderate with 'other' excluded: images cleared, videos skipped by policy, other skipped by exclusion
      svc.excludedIds.add('other');
      final modReport = await svc.purge(CachePurgeLevel.moderate, reason: 'pressure');
      expect(images.currentSizeBytes, 0);
      expect(videos.ops, isEmpty);
      expect(other.ops, isEmpty);
      expect(modReport.hadErrors, isFalse);

      // Explicit clear bypasses excludedIds
      await svc.clear('other');
      expect(other.currentSizeBytes, 0);

      // Aggressive with includeDisk clears videos and disk too
      await svc.purge(CachePurgeLevel.aggressive, includeDisk: true);
      expect(videos.currentSizeBytes, 0);
      expect(disk.currentSizeBytes, 0);
    });

    test('suppresses echoed onMemoryPressure right after markEnginePurgeRequested and isolates errors', () async {
      final svc = CacheService();
      final broken = _FakeCache(id: 'broken', throwOnClear: true, initialBytes: 100);
      final healthy = _FakeCache(id: 'healthy', initialBytes: 300);
      svc.registerAll([broken, healthy]);

      svc.markEnginePurgeRequested();
      expect(await svc.onMemoryPressure(), isNull); // Echo suppressed
      expect(healthy.currentSizeBytes, 300);

      // Next memory pressure signal is genuine and runs even when one cache throws
      final report = await svc.onMemoryPressure();
      expect(report, isNotNull);
      expect(report!.hadErrors, isTrue);
      expect(healthy.currentSizeBytes, 0);
    });

    test('serializes concurrent purge calls behind _inFlight queue', () async {
      final svc = CacheService();
      final gate = Completer<void>();
      final slow = _FakeCache(id: 'slow', clearGate: gate);
      final fast = _FakeCache(id: 'fast');
      svc.registerAll([slow, fast]);

      final f1 = svc.clear('slow');
      final f2 = svc.clear('fast');
      await Future<void>.delayed(Duration.zero);
      // f2 must not have started while f1 is still awaiting gate
      expect(fast.ops, isEmpty);

      gate.complete();
      await Future.wait([f1, f2]);
      expect(slow.ops, ['clear']);
      expect(fast.ops, ['clear']);
    });

    test('MediaStoreMemoryCache reads metrics and clears through MediaStoreSvc', () async {
      final fakeStore = _FakeMediaStore();
      GetIt.I.registerSingleton<MediaStore>(fakeStore);
      addTearDown(() {
        if (GetIt.I.isRegistered<MediaStore>()) GetIt.I.unregister<MediaStore>();
      });

      final cache = MediaStoreMemoryCache();
      expect(cache.currentSizeBytes, 4096);
      expect(cache.entryCount, 4);

      await cache.clear();
      expect(cache.currentSizeBytes, 0);
      expect(cache.entryCount, 0);
    });
  });
}
