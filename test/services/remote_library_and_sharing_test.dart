import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/models/genmoji.dart';
import 'package:bluebubbles/models/library_sticker.dart';
import 'package:bluebubbles/models/models.dart' show DispatchedEvent, ServerDetails;
import 'package:bluebubbles/models/sticker_placement.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:bluebubbles/services/backend/settings/actions/shared_preferences_messaging_actions.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/backend/settings/shared_preferences_service.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/genmoji_api.dart';
import 'package:bluebubbles/services/network/api/icloud_api.dart';
import 'package:bluebubbles/services/network/api/sticker_api.dart';
import 'package:bluebubbles/services/network/http_service.dart';
import 'package:bluebubbles/services/network/subscription_service.dart';
import 'package:bluebubbles/services/backend_ui_interop/event_dispatcher.dart';
import 'package:bluebubbles/services/ui/contact_service_v2.dart';
import 'package:bluebubbles/services/ui/genmoji_library_service.dart';
import 'package:bluebubbles/services/ui/name_and_photo_sharing_service.dart';
import 'package:bluebubbles/services/ui/remote_library_cache.dart';
import 'package:bluebubbles/services/ui/sticker_library_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

final Uint8List _validPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02]);
final Uint8List _validHeic = Uint8List.fromList([
  0x00, 0x00, 0x00, 0x18,
  ...ascii.encode('ftyp'),
  ...ascii.encode('heic'),
  0x00, 0x00, 0x00, 0x00,
]);

class _TestItem {
  final String id;
  final String title;
  const _TestItem(this.id, this.title);

  Map<String, dynamic> toMap() => {'id': id, 'title': title};
  static _TestItem? fromMap(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    return _TestItem(raw['id'] as String, raw['title'] as String? ?? '');
  }
}

class _TestLibraryCache extends RemoteLibraryCache<_TestItem> {
  _TestLibraryCache(this.dirPath, {this.batchSize = 2});

  final String dirPath;
  final int batchSize;
  String? extraToken;
  final List<List<String>> thumbnailBatches = [];
  Future<void> Function(List<String> ids)? onFetchThumbnails;

  @override
  String get rootPath => dirPath;

  @override
  String get fileExtension => '.bin';

  @override
  String get logTag => 'TestLibrary';

  @override
  int get thumbnailBatchSize => batchSize;

  @override
  String identifierOf(_TestItem entry) => entry.id;

  @override
  _TestItem? entryFromMap(Object? json) => _TestItem.fromMap(json);

  @override
  Map<String, dynamic> entryToMap(_TestItem entry) => entry.toMap();

  @override
  Map<String, dynamic> indexExtras() => {'token': extraToken};

  @override
  void readIndexExtras(Map<String, dynamic>? json) {
    extraToken = json?['token'] as String?;
  }

  @override
  Future<void> fetchThumbnails(List<String> identifiers) async {
    thumbnailBatches.add(List.of(identifiers));
    if (onFetchThumbnails != null) {
      await onFetchThumbnails!(identifiers);
      return;
    }
    for (final id in identifiers) {
      await thumbnailFile(id).writeAsBytes([1, 2, 3], flush: true);
      cachedThumbnails.add(id);
    }
  }

  @override
  String describeSyncError(Object error, StackTrace stack) => 'sync failed: $error';

  Future<void> syncItems(
    Future<({List<_TestItem> items, String? token, String? reason})> Function() fetch,
  ) => runSync(fetch, (listing) async {
    entries.assignAll(listing.items);
    extraToken = listing.token;
    unavailableReason.value = listing.items.isEmpty ? listing.reason : null;
    await writeIndex();
  });

  Future<Uint8List> getFull(String id, Future<Uint8List> Function() download) => cachedFullImage(id, download);

  Future<void> removeOne(String id) => removeFromCache(id);

  File fullFileForTest(String id) => fullFile(id);
}

class _FakeGenmojiApi implements GenmojiApi {
  Future<GenmojiLibraryPage?> Function({int limit, int offset, String? ifNoneMatch})? onLibrary;
  Future<GenmojiLibraryImages> Function(List<String> identifiers, {int size})? onLibraryImages;
  Future<Uint8List> Function(String identifier, {int size, CancelToken? cancelToken})? onLibraryImage;
  Future<void> Function(String identifier)? onDelete;

  @override
  Future<GenmojiLibraryPage?> library({
    int limit = GenmojiApi.libraryPageLimit,
    int offset = 0,
    String? ifNoneMatch,
    CancelToken? cancelToken,
  }) => onLibrary!(limit: limit, offset: offset, ifNoneMatch: ifNoneMatch);

  @override
  Future<GenmojiLibraryImages> libraryImages(
    List<String> identifiers, {
    int size = GenmojiApi.libraryBatchMaxSize,
    CancelToken? cancelToken,
  }) => onLibraryImages!(identifiers, size: size);

  @override
  Future<Uint8List> libraryImage(String identifier, {int size = 512, CancelToken? cancelToken}) =>
      onLibraryImage!(identifier, size: size, cancelToken: cancelToken);

  @override
  Future<void> deleteFromLibrary(String identifier, {CancelToken? cancelToken}) => onDelete!(identifier);

  @override
  Future<List<GenmojiImage>> create(String description, {int count = 1, CancelToken? cancelToken}) =>
      throw UnimplementedError();

  @override
  Future<GenmojiSupport> status({CancelToken? cancelToken}) => throw UnimplementedError();
}

class _FakeStickerApi implements StickerApi {
  Future<({List<LibrarySticker> stickers, String? reason})> Function()? onLibrary;
  Future<Uint8List> Function(String identifier, {int? size, bool original})? onImage;
  Future<LibrarySticker?> Function({required Uint8List bytes, required String fileName, String? name})? onSave;
  Future<Response> Function(String identifier)? onDelete;

  @override
  Future<({List<LibrarySticker> stickers, String? reason})> library({CancelToken? cancelToken}) => onLibrary!();

  @override
  Future<Uint8List> image(String identifier, {int? size, bool original = false, CancelToken? cancelToken}) =>
      onImage!(identifier, size: size, original: original);

  @override
  Future<LibrarySticker?> save({
    required Uint8List bytes,
    required String fileName,
    String? name,
    CancelToken? cancelToken,
  }) => onSave!(bytes: bytes, fileName: fileName, name: name);

  @override
  Future<Response> delete(String identifier, {CancelToken? cancelToken}) => onDelete!(identifier);

  @override
  Future<Response> send({
    required String chatGuid,
    required String tempGuid,
    required String messageGuid,
    required Uint8List bytes,
    required String fileName,
    int partIndex = 0,
    bool tapback = false,
    bool remove = false,
    StickerPlacement? placement,
    CancelToken? cancelToken,
  }) => throw UnimplementedError();
}

class _FakeChatApi extends ChatApi {
  _FakeChatApi(super.svc);

  Future<Response> Function(String guid)? onShouldShareContact;
  Future<Response> Function(String guid)? onShareContact;

  @override
  Future<Response> shouldShareContact(String guid, {CancelToken? cancelToken}) => onShouldShareContact!(guid);

  @override
  Future<Response> shareContact(String guid, {CancelToken? cancelToken}) => onShareContact!(guid);
}

class _FakeICloudApi extends iCloudApi {
  _FakeICloudApi(super.svc);

  Future<Response> Function({String? address})? onGetAccountContact;

  @override
  Future<Response> getAccountContact({String? address, CancelToken? cancelToken}) =>
      onGetAccountContact!(address: address);
}

class _FakeContactServiceV2 extends ContactServiceV2 {
  ContactPhotoUpdate nextResult = ContactPhotoUpdate.updated;
  final List<({String nativeContactId, Uint8List photo})> calls = [];

  @override
  Future<ContactPhotoUpdate> setNativeContactPhoto(String nativeContactId, Uint8List photo) async {
    calls.add((nativeContactId: nativeContactId, photo: photo));
    return nextResult;
  }
}

Response<Map<String, dynamic>> _okResponse(Object? data) => Response<Map<String, dynamic>>(
  requestOptions: RequestOptions(path: '/test'),
  statusCode: 200,
  data: {'status': 200, 'data': data},
);

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

void _unregisterAll() {
  for (final fn in <void Function()>[
    () {
      if (GetIt.I.isRegistered<GenmojiLibraryService>()) GetIt.I.unregister<GenmojiLibraryService>();
    },
    () {
      if (GetIt.I.isRegistered<StickerLibraryService>()) GetIt.I.unregister<StickerLibraryService>();
    },
    () {
      if (GetIt.I.isRegistered<NameAndPhotoSharingService>()) GetIt.I.unregister<NameAndPhotoSharingService>();
    },
    () {
      if (GetIt.I.isRegistered<ContactServiceV2>()) GetIt.I.unregister<ContactServiceV2>();
    },
    () {
      if (GetIt.I.isRegistered<EventDispatcher>()) GetIt.I.unregister<EventDispatcher>();
    },
    () {
      if (GetIt.I.isRegistered<HttpService>()) GetIt.I.unregister<HttpService>();
    },
    () {
      if (GetIt.I.isRegistered<SubscriptionService>()) GetIt.I.unregister<SubscriptionService>();
    },
    () {
      if (GetIt.I.isRegistered<FilesystemService>()) GetIt.I.unregister<FilesystemService>();
    },
    () {
      if (GetIt.I.isRegistered<SharedPreferencesService>()) GetIt.I.unregister<SharedPreferencesService>();
    },
    () {
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
    },
    () {
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
    },
  ]) {
    fn();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RemoteLibraryCache', () {
    late Directory tempDir;
    late SettingsService settingsSvc;
    late SubscriptionService subscriptionSvc;

    setUp(() {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      tempDir = Directory.systemTemp.createTempSync('bb_remote_lib_test_');

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 4,
        serverVersion: '2.0.0',
        serverVersionCode: 300,
        iCloudAccount: 'alice@icloud.com',
      );
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      subscriptionSvc = SubscriptionService();
      GetIt.I.registerSingleton<SubscriptionService>(subscriptionSvc);
    });

    tearDown(() async {
      _unregisterAll();
      setCapabilitiesForTesting(null);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('persists index + thumbnails + full images to disk, reloads cleanly, and sanitizes path traversal IDs', () async {
      final cachePath = p.join(tempDir.path, 'lib');
      final cache = _TestLibraryCache(cachePath, batchSize: 2);

      // Sync 3 items (including a path-traversal identifier) -> batched as [2, 1]
      await cache.syncItems(() async => (
            items: const [
              _TestItem('id-1', 'First'),
              _TestItem('id-2', 'Second'),
              _TestItem('../../evil/id', 'Traversal'),
            ],
            token: 'etag-1',
            reason: null,
          ));

      expect(cache.loaded.value, isTrue);
      expect(cache.syncing.value, isFalse);
      expect(cache.syncError.value, isNull);
      expect(cache.entries.map((e) => e.id), ['id-1', 'id-2', '../../evil/id']);
      expect(cache.cachedThumbnails, containsAll(['id-1', 'id-2', '../../evil/id']));
      expect(cache.thumbnailBatches, [
        ['id-1', 'id-2'],
        ['../../evil/id'],
      ]);

      // Path-traversal ID stays strictly inside thumbnails/ and full/
      final traversalThumb = cache.thumbnailFile('../../evil/id');
      expect(p.isWithin(p.join(cachePath, 'thumbnails'), traversalThumb.path), isTrue);
      expect(traversalThumb.existsSync(), isTrue);

      // Full image caches on disk: 1st call downloads, 2nd call hits disk without calling download
      int downloads = 0;
      final firstBytes = await cache.getFull('id-1', () async {
        downloads++;
        return Uint8List.fromList([9, 8, 7]);
      });
      final secondBytes = await cache.getFull('id-1', () async {
        downloads++;
        return Uint8List.fromList([0, 0, 0]);
      });
      expect(downloads, 1);
      expect(firstBytes, Uint8List.fromList([9, 8, 7]));
      expect(secondBytes, Uint8List.fromList([9, 8, 7]));
      expect(cache.fullFileForTest('id-1').existsSync(), isTrue);

      // Fresh instance loads persisted entries, extras, and thumbnail set from disk
      final reloaded = _TestLibraryCache(cachePath);
      await reloaded.load();
      expect(reloaded.loaded.value, isTrue);
      expect(reloaded.entries.map((e) => e.id), ['id-1', 'id-2', '../../evil/id']);
      expect(reloaded.extraToken, 'etag-1');
      expect(reloaded.cachedThumbnails, containsAll(['id-1', 'id-2', '../../evil/id']));

      // Sync removing id-1 and traversal prunes their thumbnail & full files from disk
      await reloaded.syncItems(() async => (
            items: const [_TestItem('id-2', 'Second')],
            token: 'etag-2',
            reason: null,
          ));
      expect(reloaded.thumbnailFile('id-1').existsSync(), isFalse);
      expect(reloaded.fullFileForTest('id-1').existsSync(), isFalse);
      expect(reloaded.thumbnailFile('../../evil/id').existsSync(), isFalse);
      expect(reloaded.thumbnailFile('id-2').existsSync(), isTrue);
      expect(reloaded.cachedThumbnails, {'id-2'});

      // removeFromCache deletes files and updates library.json
      await reloaded.removeOne('id-2');
      expect(reloaded.entries, isEmpty);
      expect(reloaded.thumbnailFile('id-2').existsSync(), isFalse);
    });

    test('recovers cleanly from corrupt JSON and partially-corrupt JSON without leaving stale account/reason', () async {
      // Case 1: unparseable JSON syntax
      final badSyntaxDir = p.join(tempDir.path, 'corrupt_syntax');
      Directory(badSyntaxDir).createSync(recursive: true);
      File(p.join(badSyntaxDir, 'library.json')).writeAsStringSync('{not valid json');

      final c1 = _TestLibraryCache(badSyntaxDir);
      await c1.load();
      expect(c1.loaded.value, isTrue);
      expect(c1.entries, isEmpty);
      expect(c1.cachedThumbnails, isEmpty);
      expect(c1.extraToken, isNull);
      expect(c1.unavailableReason.value, isNull);

      // Case 2: valid JSON object that sets account/token/reason before throwing on malformed entries
      final partialCorruptDir = p.join(tempDir.path, 'corrupt_partial');
      Directory(partialCorruptDir).createSync(recursive: true);
      File(p.join(partialCorruptDir, 'library.json')).writeAsStringSync(
        jsonEncode({
          'account': 'stale@icloud.com',
          'token': 'stale-etag',
          'reason': 'Stale error banner',
          'entries': 'not-a-list',
        }),
      );

      final c2 = _TestLibraryCache(partialCorruptDir);
      await c2.load();
      expect(c2.loaded.value, isTrue);
      expect(c2.entries, isEmpty);
      expect(c2.cachedThumbnails, isEmpty);
      expect(c2.extraToken, isNull);
      expect(c2.unavailableReason.value, isNull);
    });

    test('coalesces concurrent syncs, blocks sync when subscription locked, and cancels mid-sync on account switch', () async {
      final cachePath = p.join(tempDir.path, 'concurrency');
      final cache = _TestLibraryCache(cachePath);

      // Concurrent sync callers share a single in-flight fetch
      int fetchCount = 0;
      final fetchStarted = Completer<void>();
      final gate = Completer<({List<_TestItem> items, String? token, String? reason})>();
      final f1 = cache.syncItems(() {
        fetchCount++;
        if (!fetchStarted.isCompleted) fetchStarted.complete();
        return gate.future;
      });
      final f2 = cache.syncItems(() {
        fetchCount++;
        return gate.future;
      });
      await fetchStarted.future;
      expect(fetchCount, 1);
      expect(cache.syncing.value, isTrue);

      gate.complete((items: const [_TestItem('a', 'Alpha')], token: 't1', reason: null));
      await Future.wait([f1, f2]);
      expect(cache.entries.map((e) => e.id), ['a']);
      expect(cache.syncing.value, isFalse);

      // Account switch mid-sync drops cache and discards stale in-flight listing without setting syncError
      final midSyncStarted = Completer<void>();
      final midSyncGate = Completer<({List<_TestItem> items, String? token, String? reason})>();
      final midSync = cache.syncItems(() {
        if (!midSyncStarted.isCompleted) midSyncStarted.complete();
        return midSyncGate.future;
      });
      await midSyncStarted.future;

      // Server reports a different iCloud account while fetch is pending
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 4,
        serverVersion: '2.0.0',
        serverVersionCode: 300,
        iCloudAccount: 'bob@icloud.com',
      );
      // Let the async _followAccount() worker run and increment _drops before completing fetch
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Now the stale listing from alice@icloud.com arrives
      midSyncGate.complete((items: const [_TestItem('stale-alice', 'Stale')], token: 't2', reason: null));
      await midSync;

      expect(cache.entries, isEmpty);
      expect(cache.syncError.value, isNull);
      expect(Directory(cachePath).existsSync(), isFalse);

      // Subscription locked prevents sync from invoking fetch
      subscriptionSvc.debugDisabled.value = true;
      int lockedFetches = 0;
      await cache.syncItems(() async {
        lockedFetches++;
        return (items: const [_TestItem('x', 'Blocked')], token: null, reason: null);
      });
      expect(lockedFetches, 0);
      subscriptionSvc.debugDisabled.value = false;

      // Sync error sets syncError via describeSyncError and resets syncing flag
      await cache.syncItems(() async => throw StateError('network down'));
      expect(cache.syncError.value, contains('network down'));
      expect(cache.syncing.value, isFalse);
    });

    test('clearRemoteLibraryCaches clears instantiated services without triggering lazy singletons', () async {
      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      bool genmojiCreated = false;
      GetIt.I.registerLazySingleton<GenmojiLibraryService>(() {
        genmojiCreated = true;
        return GenmojiLibraryService();
      });

      final stickerSvc = StickerLibraryService();
      stickerSvc.entries.add(const LibrarySticker(identifier: 's1', shelf: 'saved', longestSide: 300));
      GetIt.I.registerLazySingleton<StickerLibraryService>(() => stickerSvc);
      // Force instantiation of StickerLibraryService only
      GetIt.I<StickerLibraryService>();

      await clearRemoteLibraryCaches();

      expect(genmojiCreated, isFalse);
      expect(stickerSvc.entries, isEmpty);
    });
  });

  group('GenmojiLibraryService', () {
    late Directory tempDir;
    late _FakeGenmojiApi fakeApi;
    late GenmojiLibraryService service;

    setUp(() {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      tempDir = Directory.systemTemp.createTempSync('bb_genmoji_test_');

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      final settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 4,
        serverVersion: '2.0.0',
        serverVersionCode: 300,
        iCloudAccount: 'user@icloud.com',
      );
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);
      GetIt.I.registerSingleton<SubscriptionService>(SubscriptionService());

      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      fakeApi = _FakeGenmojiApi();
      final httpSvc = HttpService()..genmoji = fakeApi;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      service = GenmojiLibraryService();
    });

    tearDown(() {
      _unregisterAll();
      setCapabilitiesForTesting(null);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('paginates listing, persists ETag for 304 revalidation, handles missing batch items, and force-refreshes', () async {
      final seenIfNoneMatch = <String?>[];
      const e1 = GenmojiLibraryEntry(identifier: 'g1', description: 'Happy cat', sizes: [128, 320]);
      const e2 = GenmojiLibraryEntry(identifier: 'g2', description: 'Gone dog', sizes: [256]);
      const e3 = GenmojiLibraryEntry(identifier: 'g3', description: 'Space frog', sizes: [1024]);

      fakeApi.onLibrary = ({int limit = 100, int offset = 0, String? ifNoneMatch}) async {
        seenIfNoneMatch.add(ifNoneMatch);
        if (ifNoneMatch == '"rev-1"') return null; // 304 Not Modified
        if (offset == 0) {
          return const GenmojiLibraryPage(entries: [e1, e2], total: 3, entityTag: '"rev-1"');
        }
        return const GenmojiLibraryPage(entries: [e3], total: 3, entityTag: '"rev-1"');
      };

      fakeApi.onLibraryImages = (ids, {int size = 320}) async => (
        images: [
          GenmojiImage(png: _validPng, identifier: 'g1', width: 320, height: 320),
          GenmojiImage(png: _validPng, identifier: 'g3', width: 320, height: 320),
        ],
        // g2 was deleted on the Mac between listing and thumbnail fetch
        missing: ['g2'],
      );

      await service.sync();

      // g2 was pruned because batch.missing contained it, and ETag was cleared to force fresh listing
      expect(service.entries.map((e) => e.identifier), ['g1', 'g3']);
      expect(service.cachedThumbnails, {'g1', 'g3'});
      expect(seenIfNoneMatch.first, isNull);

      // Next sync without missing items sets ETag, then subsequent sync sends it and handles 304
      fakeApi.onLibrary = ({int limit = 100, int offset = 0, String? ifNoneMatch}) async {
        seenIfNoneMatch.add(ifNoneMatch);
        if (ifNoneMatch == '"rev-2"') return null;
        return const GenmojiLibraryPage(entries: [e1, e3], total: 2, entityTag: '"rev-2"');
      };
      await service.sync();
      expect(seenIfNoneMatch.last, isNull); // cleared by batch.missing

      await service.sync();
      expect(seenIfNoneMatch.last, '"rev-2"');
      expect(service.entries.map((e) => e.identifier), ['g1', 'g3']);

      // force: true skips ETag even when one is cached
      await service.sync(force: true);
      expect(seenIfNoneMatch.last, isNull);
    });

    test('imageForSending caps size, caches full copy, falls back to thumbnail, and rethrows cancel/no-thumb errors', () async {
      final requestedSizes = <int>[];
      final fullBytes = Uint8List.fromList([..._validPng, 0xAA, 0xBB]);
      final thumbBytes = Uint8List.fromList([..._validPng, 0x11]);

      const smallEntry = GenmojiLibraryEntry(identifier: 'g-small', description: 'Small', sizes: [128, 256]);
      const largeEntry = GenmojiLibraryEntry(identifier: 'g-large', description: 'Large', sizes: [256, 1024]);
      const missingThumbEntry = GenmojiLibraryEntry(identifier: 'g-nothumb', description: 'No thumb', sizes: []);

      // Write thumbnail for g-large
      await service.thumbnailFile('g-large').parent.create(recursive: true);
      await service.thumbnailFile('g-large').writeAsBytes(thumbBytes);

      int fullCalls = 0;
      fakeApi.onLibraryImage = (id, {int size = 512, CancelToken? cancelToken}) async {
        requestedSizes.add(size);
        fullCalls++;
        if (id == 'g-small') return fullBytes;
        if (cancelToken != null && cancelToken.isCancelled) {
          throw DioException.requestCancelled(requestOptions: RequestOptions(path: '/'), reason: 'cancelled');
        }
        throw Exception('timeout');
      };

      // Caps at largestSize (256 < 512) and caches on disk
      final bytes1 = await service.imageForSending(smallEntry);
      final bytes2 = await service.imageForSending(smallEntry);
      expect(bytes1, fullBytes);
      expect(bytes2, fullBytes);
      expect(fullCalls, 1);
      expect(requestedSizes, [256]);

      // Falls back to thumbnail on non-cancel error (requesting sendSize=512 since 1024 > 512)
      final fallback = await service.imageForSending(largeEntry);
      expect(fallback, thumbBytes);
      expect(requestedSizes.last, GenmojiLibraryService.sendSize);

      // Cancelled request ALWAYS rethrows even when thumbnail exists on disk
      final cancelled = CancelToken()..cancel('user left');
      await expectLater(
        service.imageForSending(largeEntry, cancelToken: cancelled),
        throwsA(isA<DioException>()),
      );

      // Non-cancel error with NO thumbnail on disk rethrows
      await expectLater(
        service.imageForSending(missingThumbEntry),
        throwsException,
      );
    });

    test('delete removes from server + cache and describeSyncError distinguishes GenmojiException', () async {
      const entry = GenmojiLibraryEntry(identifier: 'g-del', description: 'Delete me');
      service.entries.add(entry);
      await service.thumbnailFile('g-del').parent.create(recursive: true);
      await service.thumbnailFile('g-del').writeAsBytes(_validPng);
      service.cachedThumbnails.add('g-del');

      String? deletedId;
      fakeApi.onDelete = (id) async => deletedId = id;

      await service.delete(entry);
      expect(deletedId, 'g-del');
      expect(service.entries, isEmpty);
      expect(service.cachedThumbnails, isEmpty);
      expect(service.thumbnailFile('g-del').existsSync(), isFalse);

      expect(
        service.describeSyncError(const GenmojiException('No Full Disk Access', reason: 'no_fda'), StackTrace.empty),
        'No Full Disk Access',
      );
      expect(
        service.describeSyncError(StateError('socket closed'), StackTrace.empty),
        "Couldn't reach your server to load your Genmoji.",
      );
    });
  });

  group('StickerLibraryService', () {
    late Directory tempDir;
    late _FakeStickerApi fakeApi;
    late SharedPreferencesService prefsSvc;
    late StickerLibraryService service;

    setUp(() async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      tempDir = Directory.systemTemp.createTempSync('bb_sticker_test_');

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      final settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 4,
        serverVersion: '2.0.0',
        serverVersionCode: 300,
        iCloudAccount: 'user@icloud.com',
      );
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);
      GetIt.I.registerSingleton<SubscriptionService>(SubscriptionService());

      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      fakeApi = _FakeStickerApi();
      final httpSvc = HttpService()..sticker = fakeApi;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      service = StickerLibraryService();
    });

    tearDown(() {
      _unregisterAll();
      setCapabilitiesForTesting(null);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('load() deletes legacy HEIC thumbnails/ dir, sync rejects HEIF thumbnails, isolates failures, and prunes tapbacks', () async {
      // Seed legacy thumbnails/ dir alongside thumbnails-v2/
      final legacyDir = Directory(p.join(tempDir.path, 'stickers', 'thumbnails'))..createSync(recursive: true);
      File(p.join(legacyDir.path, 'old-heic')).writeAsBytesSync(_validHeic);

      // Seed recent sticker tapbacks: one kept, one removed
      await prefsSvc.messaging.addRecentTapbackEmoji(
        SharedPreferencesMessagingActions.stickerTapbackKey('stk-ok'),
        chatGuid: 'chat-1',
      );
      await prefsSvc.messaging.addRecentTapbackEmoji(
        SharedPreferencesMessagingActions.stickerTapbackKey('stk-gone'),
        chatGuid: 'chat-1',
      );

      const sOk = LibrarySticker(identifier: 'stk-ok', shelf: 'saved', name: 'Ok', longestSide: 300);
      const sHeic = LibrarySticker(identifier: 'stk-heic', shelf: 'recent', name: 'Heic', longestSide: 300);
      const sErr = LibrarySticker(identifier: 'stk-err', shelf: 'recent', name: 'Err', longestSide: 300);

      fakeApi.onLibrary = () async => (stickers: [sOk, sHeic, sErr], reason: null);
      fakeApi.onImage = (id, {int? size, bool original = false}) async {
        if (id == 'stk-ok') return _validPng;
        if (id == 'stk-heic') return _validHeic; // must NOT be cached!
        throw Exception('404 not found'); // must NOT abort stk-ok!
      };

      await service.sync();

      expect(legacyDir.existsSync(), isFalse);
      expect(service.byIdentifier('stk-ok')?.name, 'Ok');
      expect(service.byIdentifier('missing'), isNull);

      // Only stk-ok cached; HEIF and errored sticker were skipped safely
      expect(service.cachedThumbnails, {'stk-ok'});
      expect(service.thumbnailFile('stk-ok').existsSync(), isTrue);
      expect(service.thumbnailFile('stk-heic').existsSync(), isFalse);
      expect(service.thumbnailFile('stk-err').existsSync(), isFalse);

      // Tapbacks pruned stk-gone while keeping stk-ok
      final tapbacks = prefsSvc.messaging.getRecentTapbackEmojis(chatGuid: 'chat-1');
      expect(tapbacks, contains(SharedPreferencesMessagingActions.stickerTapbackKey('stk-ok')));
      expect(tapbacks, isNot(contains(SharedPreferencesMessagingActions.stickerTapbackKey('stk-gone'))));

      // Unavailable listing (empty + reason) must NOT wipe tapbacks
      fakeApi.onLibrary = () async => (stickers: <LibrarySticker>[], reason: 'No Full Disk Access');
      await service.sync();
      expect(service.unavailableReason.value, 'No Full Disk Access');
      expect(service.byIdentifier('stk-ok'), isNull); // invalidated by entries worker
      expect(
        prefsSvc.messaging.getRecentTapbackEmojis(chatGuid: 'chat-1'),
        contains(SharedPreferencesMessagingActions.stickerTapbackKey('stk-ok')),
      );
    });

    test('imageForSending caches original bytes and identifierOfImage matches by length + exact bytes', () async {
      const s1 = LibrarySticker(identifier: 'stk-1', shelf: 'saved', longestSide: 400);
      const s2 = LibrarySticker(identifier: 'stk-2', shelf: 'saved', longestSide: 400);
      service.entries.assignAll([s1, s2]);

      final bytes1 = Uint8List.fromList([10, 20, 30, 40, 50]);
      final bytes2 = Uint8List.fromList([10, 20, 30, 40, 99]); // same length as bytes1, different last byte!

      fakeApi.onImage = (id, {int? size, bool original = false}) async {
        expect(original, isTrue);
        return id == 'stk-1' ? bytes1 : bytes2;
      };

      // Download s1 first and build the length index via identifierOfImage
      await service.imageForSending(s1);
      final probe1 = File(p.join(tempDir.path, 'probe1.heic'))..writeAsBytesSync(bytes1);
      final probe2 = File(p.join(tempDir.path, 'probe2.heic'))..writeAsBytesSync(bytes2);
      final probeMissing = File(p.join(tempDir.path, 'does_not_exist.heic'));

      expect(await service.identifierOfImage(probe1), 'stk-1');
      expect(await service.identifierOfImage(probe2), isNull);
      expect(await service.identifierOfImage(probeMissing), isNull);

      // Now download s2 AFTER the index was built -> live index update lets identifierOfImage find s2!
      await service.imageForSending(s2);
      expect(await service.identifierOfImage(probe2), 'stk-2');
      expect(await service.identifierOfImage(probe1), 'stk-1');
    });

    test('add toggles adding flag and resets on error', () async {
      bool sawAddingTrue = false;
      fakeApi.onSave = ({required Uint8List bytes, required String fileName, String? name}) async {
        sawAddingTrue = service.adding.value;
        throw Exception('refused');
      };

      await expectLater(service.add(_validPng, 'new.png'), throwsException);
      expect(sawAddingTrue, isTrue);
      expect(service.adding.value, isFalse);
    });
  });

  group('NameAndPhotoSharingService & SharedNameAndPhoto', () {
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late _FakeChatApi fakeChatApi;
    late _FakeICloudApi fakeICloudApi;
    late _FakeContactServiceV2 fakeContacts;
    late EventDispatcher dispatcher;
    late NameAndPhotoSharingService service;

    Chat makeChat({String guid = 'iMessage;-;+15550001111', List<Handle>? handles}) => Chat(
      guid: guid,
      chatIdentifier: '+15550001111',
      participants: handles ?? [Handle(address: '+15550001111')],
    );

    setUp(() async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '1.9.9',
        serverVersionCode: 300,
      );
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      // Switch to Android capabilities for mobile name/photo sharing flows
      setCapabilitiesForTesting(PlatformCapabilities.android());

      final httpSvc = HttpService();
      fakeChatApi = _FakeChatApi(httpSvc);
      fakeICloudApi = _FakeICloudApi(httpSvc);
      httpSvc.chat = fakeChatApi;
      httpSvc.icloud = fakeICloudApi;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      fakeContacts = _FakeContactServiceV2();
      GetIt.I.registerSingleton<ContactServiceV2>(fakeContacts);

      dispatcher = EventDispatcher();
      GetIt.I.registerSingleton<EventDispatcher>(dispatcher);

      service = NameAndPhotoSharingService();
    });

    tearDown(() {
      _unregisterAll();
      setCapabilitiesForTesting(null);
    });

    test('isAvailableIn gates on Private API, server support, and iMessage chat', () {
      final iMsgChat = makeChat(guid: 'iMessage;-;+15551112222');
      final smsChat = makeChat(guid: 'SMS;-;+15551112222');

      expect(service.isAvailableIn(iMsgChat), isTrue);
      expect(service.isAvailableIn(smsChat), isFalse);

      settingsSvc.settings.enablePrivateAPI.value = false;
      expect(service.isAvailableIn(iMsgChat), isFalse);
      settingsSvc.settings.enablePrivateAPI.value = true;

      // Old server version (< 289) does not support name sharing
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '1.8.0',
        serverVersionCode: 250,
      );
      expect(service.isAvailableIn(iMsgChat), isFalse);
    });

    test('shareOffer checks server, caches own card, honors dismissShare, and handles errors', () async {
      final chat = makeChat();
      final ownAvatar = Uint8List.fromList([1, 2, 3, 4]);
      int ownCardCalls = 0;

      fakeChatApi.onShouldShareContact = (_) async => _okResponse(true);
      fakeICloudApi.onGetAccountContact = ({String? address}) async {
        expect(address, isNull);
        ownCardCalls++;
        return _okResponse({'name': 'Me', 'avatar': base64Encode(ownAvatar)});
      };

      final offer1 = await service.shareOffer(chat);
      expect(offer1, isNotNull);
      expect(offer1!.avatar, ownAvatar);
      expect(ownCardCalls, 1);

      // Second call reuses cached own card without another getAccountContact round trip
      final offer2 = await service.shareOffer(chat);
      expect(offer2!.avatar, ownAvatar);
      expect(ownCardCalls, 1);

      // Dismissing share hides offer for this chat
      service.dismissShare(chat);
      expect(await service.shareOffer(chat), isNull);

      // Server saying false or throwing returns null
      final chat2 = makeChat(guid: 'iMessage;-;+15559998888');
      fakeChatApi.onShouldShareContact = (_) async => _okResponse(false);
      expect(await service.shareOffer(chat2), isNull);

      fakeChatApi.onShouldShareContact = (_) async => throw Exception('offline');
      expect(await service.shareOffer(chat2), isNull);
    });

    test('sharedWithYouIn filters desktop/non-native/dismissed/seen, deduplicates handles, and retries uncached failures', () async {
      final photoA = Uint8List.fromList([11, 22, 33]);
      final photoB = Uint8List.fromList([44, 55, 66]);

      final newHandle = Handle(address: '+15551110001');
      final dupHandle = Handle(address: '+15551110001'); // merged duplicate address
      final nativeHandle = Handle(
        address: '+15551110002',
        contacts: [ContactV2(displayName: 'Bob Native', nativeContactId: 'nat-2', isNative: true)],
      );
      final serverOnlyHandle = Handle(
        address: '+15551110003',
        contacts: [ContactV2(displayName: 'Server Only', nativeContactId: 'srv-3', isNative: false)],
      );
      final flakyHandle = Handle(address: '+15551110004');

      final chat = makeChat(handles: [newHandle, dupHandle, nativeHandle, serverOnlyHandle, flakyHandle]);

      final cardCalls = <String, int>{};
      bool failFlaky = true;
      fakeICloudApi.onGetAccountContact = ({String? address}) async {
        cardCalls[address!] = (cardCalls[address] ?? 0) + 1;
        if (address == '+15551110001') {
          return _okResponse({'name': 'Alice Shared', 'avatar': base64Encode(photoA)});
        }
        if (address == '+15551110002') {
          return _okResponse({'name': 'Bob Shared', 'avatar': base64Encode(photoB)});
        }
        if (address == '+15551110004') {
          if (failFlaky) return _okResponse({'name': 'Bad', 'avatar': '!!!not-base64!!!'});
          return _okResponse({'name': 'Flaky Fixed', 'avatar': null});
        }
        return _okResponse(null);
      };

      // Desktop never emits anything
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      expect(await service.sharedWithYouIn(chat).toList(), isEmpty);
      expect(service.hasSeenPhotos(chat), isFalse);
      expect(cardCalls, isEmpty);

      // Mobile emits deduplicated new contact + native contact with unseen photo; skips server-only & failed base64
      setCapabilitiesForTesting(PlatformCapabilities.android());
      final first = await service.sharedWithYouIn(chat).toList();
      expect(first.map((s) => s.handle.address), ['+15551110001', '+15551110002']);
      expect(cardCalls['+15551110001'], 1); // deduplicated!
      expect(cardCalls['+15551110003'], isNull); // server-only skipped before network!
      expect(first[0].isNewContact, isTrue);
      expect(first[0].label, 'Alice Shared');
      expect(first[1].isNewContact, isFalse);
      expect(first[1].label, 'Bob Native');

      // Dismissing add & saving photo (failed vs updated)
      service.dismissAdd(first[0]);
      fakeContacts.nextResult = ContactPhotoUpdate.noPermission;
      expect(await service.savePhoto(first[1]), ContactPhotoUpdate.noPermission);
      expect(service.hasSeenPhotos(chat), isFalse);

      fakeContacts.nextResult = ContactPhotoUpdate.updated;
      expect(await service.savePhoto(first[1]), ContactPhotoUpdate.updated);
      expect(service.hasSeenPhotos(chat), isTrue);

      // Second pass: Alice dismissed, Bob's photo already seen, Flaky now succeeds because failure wasn't cached!
      failFlaky = false;
      final second = await service.sharedWithYouIn(chat).toList();
      expect(second.map((s) => s.handle.address), ['+15551110004']);
      expect(cardCalls['+15551110004'], 2);

      // offerPhotosAgain clears seen photos and emits shared-contacts-unhidden event
      final events = <DispatchedEvent>[];
      final sub = dispatcher.stream.listen(events.add);
      await service.offerPhotosAgain(chat);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(service.hasSeenPhotos(chat), isFalse);
      expect(events.any((e) => e.type == 'shared-contacts-unhidden' && e.data == chat.guid), isTrue);

      // shareYours returns true on success, false on error
      fakeChatApi.onShareContact = (_) async => _okResponse(null);
      expect(await service.shareYours(chat), isTrue);
      fakeChatApi.onShareContact = (_) async => throw Exception('denied');
      expect(await service.shareYours(chat), isFalse);
    });
  });
}
