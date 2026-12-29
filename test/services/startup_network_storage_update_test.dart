import 'dart:async';
import 'dart:convert';
import 'dart:io' as dart_io;

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart';
import 'package:bluebubbles/services/backend/actions/storage_actions.dart';
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/api/backup_api.dart';
import 'package:bluebubbles/services/network/api/facetime_api.dart';
import 'package:bluebubbles/services/network/api/firebase_api.dart';
import 'package:bluebubbles/services/network/api/icloud_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:github/github.dart' show Release;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

// =============================================================================
// Shared test fakes (zero real network / zero sockets)
// =============================================================================

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _RecordingHttpAdapter implements HttpClientAdapter {
  _RecordingHttpAdapter(this._handler);

  _AdapterHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

class _FakeGlobalIsolate extends GlobalIsolate {
  _FakeGlobalIsolate({this.running = true});

  bool running;
  Future<dynamic> Function(IsolateRequestType type, dynamic input)? onSend;
  final List<(IsolateRequestType, dynamic)> broadcasts = [];
  final List<Future<void> Function()> startedCallbacks = [];

  @override
  bool get isRunning => running;

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    if (onSend != null) {
      return await onSend!(type, input) as T;
    }
    throw UnimplementedError('No onSend handler for $type');
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {
    broadcasts.add((type, input));
  }

  @override
  void addStartedCallback(Future<void> Function() callback) {
    startedCallbacks.add(callback);
  }

  Future<void> simulateStarted() async {
    for (final cb in startedCallbacks) {
      await cb();
    }
  }
}

class _RecordingSyncService extends SyncService {
  final List<({bool useGlobalIsolate, bool catchUp})> calls = [];
  Future<void> Function()? onStartIncrementalSync;

  @override
  Future<void> startIncrementalSync({bool useGlobalIsolate = false, bool catchUp = false}) async {
    calls.add((useGlobalIsolate: useGlobalIsolate, catchUp: catchUp));
    if (onStartIncrementalSync != null) {
      await onStartIncrementalSync!();
    }
  }
}

class _RecordingSocketService extends SocketService {
  int followOriginCalls = 0;
  int checkConnectionCalls = 0;

  @override
  void followOrigin() {
    followOriginCalls++;
  }

  @override
  void checkConnection() {
    checkConnectionCalls++;
  }
}

/// Minimal in-memory `dart:io` [HttpOverrides] so `package:github`'s internal
/// `GitHub()` client can be tested deterministically with ZERO sockets.
class _FakeDartIoHttpOverrides extends dart_io.HttpOverrides {
  _FakeDartIoHttpOverrides(this._responder);

  final ({int statusCode, String body}) Function(Uri uri) _responder;
  final List<Uri> requestedUris = [];

  @override
  dart_io.HttpClient createHttpClient(dart_io.SecurityContext? context) => _FakeDartIoHttpClient(_responder, requestedUris);
}

class _FakeDartIoHttpClient implements dart_io.HttpClient {
  _FakeDartIoHttpClient(this._responder, this._requestedUris);

  final ({int statusCode, String body}) Function(Uri uri) _responder;
  final List<Uri> _requestedUris;

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  Future<dart_io.HttpClientRequest> openUrl(String method, Uri url) async {
    _requestedUris.add(url);
    return _FakeDartIoHttpRequest(method, url, _responder(url));
  }

  @override
  Future<dart_io.HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDartIoHttpRequest implements dart_io.HttpClientRequest {
  _FakeDartIoHttpRequest(this.method, this.uri, this._response);

  @override
  final String method;

  @override
  final Uri uri;

  final ({int statusCode, String body}) _response;
  final _FakeDartIoHttpHeaders _headers = _FakeDartIoHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  int contentLength = -1;

  @override
  bool bufferOutput = true;

  @override
  Encoding encoding = utf8;

  @override
  dart_io.HttpHeaders get headers => _headers;

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async => stream.drain<void>();

  @override
  Future<dart_io.HttpClientResponse> close() async => _FakeDartIoHttpResponse(_response.statusCode, _response.body);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDartIoHttpHeaders implements dart_io.HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  void forEach(void Function(String name, List<String> values) action) => _map.forEach(action);

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  List<String>? operator [](String name) => _map[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDartIoHttpResponse extends Stream<List<int>> implements dart_io.HttpClientResponse {
  _FakeDartIoHttpResponse(this.statusCode, String body)
      : _bytes = utf8.encode(body),
        headers = _FakeDartIoHttpHeaders()..set('content-type', 'application/json; charset=utf-8');

  @override
  final int statusCode;

  final List<int> _bytes;

  @override
  final dart_io.HttpHeaders headers;

  @override
  int get contentLength => _bytes.length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => statusCode == 200 ? 'OK' : 'Error';

  @override
  List<dart_io.RedirectInfo> get redirects => const [];

  @override
  dart_io.HttpClientResponseCompressionState get compressionState =>
      dart_io.HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _ghRelease({
  required String tag,
  bool draft = false,
  bool prerelease = false,
  List<Map<String, dynamic>> assets = const [],
}) {
  return {
    'id': tag.hashCode.abs(),
    'tag_name': tag,
    'name': 'Release $tag',
    'draft': draft,
    'prerelease': prerelease,
    'html_url': 'https://github.com/BlueBubblesApp/bluebubbles-app/releases/tag/$tag',
    'assets': assets,
  };
}

Map<String, dynamic> _apkAsset(String name, {int size = 42000000}) => {
  'id': name.hashCode.abs(),
  'name': name,
  'size': size,
  'browser_download_url': 'https://github.com/BlueBubblesApp/bluebubbles-app/releases/download/$name',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // 1. AppUpdateService, AppUpdateChannel, & GitHub release parsing
  // ===========================================================================
  group('AppUpdateService & release version parsing', () {
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late FilesystemService fsSvc;
    late _FakeGlobalIsolate fakeIsolate;
    late AppUpdateService updateSvc;

    const storeCheckerChannel = MethodChannel('store_checker');

    setUp(() async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      fsSvc = FilesystemService()
        ..packageInfo = PackageInfo(
          appName: 'BlueBubbles',
          packageName: 'com.bluebubbles.messaging',
          version: '2.1.5',
          buildNumber: '20002095',
        );
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      fakeIsolate = _FakeGlobalIsolate();
      GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

      updateSvc = AppUpdateService();
      GetIt.I.registerSingleton<AppUpdateService>(updateSvc);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        storeCheckerChannel,
        (call) async => null,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        storeCheckerChannel,
        null,
      );
      setCapabilitiesForTesting(null);
      for (final unregister in [
        () => GetIt.I.isRegistered<AppUpdateService>() ? GetIt.I.unregister<AppUpdateService>() : null,
        () => GetIt.I.isRegistered<GlobalIsolate>() ? GetIt.I.unregister<GlobalIsolate>() : null,
        () => GetIt.I.isRegistered<FilesystemService>() ? GetIt.I.unregister<FilesystemService>() : null,
        () => GetIt.I.isRegistered<SettingsService>() ? GetIt.I.unregister<SettingsService>() : null,
        () => GetIt.I.isRegistered<SharedPreferencesService>() ? GetIt.I.unregister<SharedPreferencesService>() : null,
        () => GetIt.I.isRegistered<BaseLogger>() ? GetIt.I.unregister<BaseLogger>() : null,
      ]) {
        unregister();
      }
    });

    test('AppUpdateChannelInfo distinguishes beta vs stable tags and prereleases accurately', () {
      expect(AppUpdateChannelInfo.isBeta('v2.0.0+86-b.9'), isTrue);
      expect(AppUpdateChannelInfo.isBeta('v1.13.2+66-desktop-beta.1'), isTrue);
      expect(AppUpdateChannelInfo.isBeta('v2.2.0+100-BETA.2'), isTrue);
      expect(AppUpdateChannelInfo.isBeta('v2.1.5+95'), isFalse);
      expect(AppUpdateChannelInfo.isBeta('v2.1.5+android.95'), isFalse);
      expect(AppUpdateChannelInfo.isBeta('v2.1.5-rc.1'), isFalse);
      expect(AppUpdateChannelInfo.isBeta('v2.1.5-build.1'), isFalse);

      // Stable track: accepts non-prerelease non-beta; rejects prerelease or beta tag
      expect(AppUpdateChannel.stable.matches('v2.2.0+100', isPrerelease: false), isTrue);
      expect(AppUpdateChannel.stable.matches('v2.2.0+100-beta.1', isPrerelease: false), isFalse);
      expect(AppUpdateChannel.stable.matches('v2.2.0+100', isPrerelease: true), isFalse);

      // Beta track: accepts stable releases AND beta prereleases; rejects non-beta prereleases
      expect(AppUpdateChannel.beta.matches('v2.2.0+100', isPrerelease: false), isTrue);
      expect(AppUpdateChannel.beta.matches('v2.2.0+100-beta.1', isPrerelease: true), isTrue);
      expect(AppUpdateChannel.beta.matches('v2.2.0+100-b.3', isPrerelease: true), isTrue);
      expect(AppUpdateChannel.beta.matches('v2.2.0+100-rc.1', isPrerelease: true), isFalse);

      // Update check intervals
      expect(AppUpdateCheckInterval.every6Hours.duration, const Duration(hours: 6));
      expect(AppUpdateCheckInterval.every12Hours.duration, const Duration(hours: 12));
      expect(AppUpdateCheckInterval.daily.duration, const Duration(days: 1));
      expect(AppUpdateCheckInterval.every3Days.duration, const Duration(days: 3));
      expect(AppUpdateCheckInterval.weekly.duration, const Duration(days: 7));

      // AppUpdateInfo.fromMap & channelSuffix
      final betaInfo = AppUpdateInfo.fromMap({
        'available': true,
        'latestRelease': Release(tagName: 'v2.2.0+101-beta.1'),
        'isDesktopRelease': false,
        'parsedVersion': {'version': '2.2.0', 'code': '101', 'build': '95'},
        'apkDownloadUrl': 'https://example.com/app.apk',
        'apkAssetName': 'app.apk',
        'apkSizeBytes': 12345,
      });
      expect(betaInfo.available, isTrue);
      expect(betaInfo.version, '2.2.0');
      expect(betaInfo.code, '101');
      expect(betaInfo.buildNumber, '95');
      expect(betaInfo.apkDownloadUrl, 'https://example.com/app.apk');
      expect(betaInfo.channelSuffix, ' (Beta)');

      final stableInfo = AppUpdateInfo.fromMap({
        'available': true,
        'latestRelease': Release(tagName: 'v2.2.0+102'),
        'isDesktopRelease': true,
        'parsedVersion': {'version': '2.2.0', 'code': '102', 'build': ''},
      });
      expect(stableInfo.channelSuffix, '');
    });

    test('SettingsService.getAppUpdateDict (desktop) compares semver, skips drafts/prereleases/android-only tags, and honors dismissed code', () async {
      final releases = [
        _ghRelease(tag: 'v2.4.0+120', draft: true),
        _ghRelease(tag: 'v2.3.0+110-beta.1', prerelease: true),
        _ghRelease(tag: 'v2.2.5+android.105'),
        _ghRelease(tag: 'v2.2.0+desktop.100'),
        _ghRelease(tag: 'v2.1.5+95'),
      ];
      final overrides = _FakeDartIoHttpOverrides((_) => (statusCode: 200, body: jsonEncode(releases)));

      await dart_io.HttpOverrides.runZoned(() async {
        final dict = await settingsSvc.getAppUpdateDict();
        final info = AppUpdateInfo.fromMap(dict);
        expect(info.available, isTrue);
        expect(info.version, '2.2.0');
        expect(info.code, '100');
        expect(info.isDesktopRelease, isTrue);

        // Once user dismisses code '100', available becomes false
        await prefsSvc.server.setClientUpdateCheckCode('100');
        final dismissed = AppUpdateInfo.fromMap(await settingsSvc.getAppUpdateDict());
        expect(dismissed.available, isFalse);
      }, createHttpClient: overrides.createHttpClient);
    });

    test('SettingsService.getAppUpdateDict (Android channel) enforces track filtering, APK presence, semver floor, and build-number tie-breaking', () async {
      setCapabilitiesForTesting(PlatformCapabilities.android());

      final releases = [
        // Desktop-only -> skipped on Android
        _ghRelease(tag: 'v2.3.0+desktop.110', assets: [_apkAsset('ignored.apk')]),
        // Beta prerelease with APK
        _ghRelease(tag: 'v2.2.0+102-beta.1', prerelease: true, assets: [_apkAsset('bb-beta.apk', size: 55000000)]),
        // Stable release without APK -> skipped
        _ghRelease(tag: 'v2.1.9+99', assets: const []),
        // Same semver (2.1.5) with higher build code (96 > installed 95) -> tie-broken by build number!
        _ghRelease(tag: 'v2.1.5+android.96', assets: [_apkAsset('bb-stable.apk', size: 50000000)]),
        // Older semver with huge build number -> must NOT be offered over 2.1.5
        _ghRelease(tag: 'v2.0.9+999', assets: [_apkAsset('bb-old.apk')]),
      ];
      final overrides = _FakeDartIoHttpOverrides((_) => (statusCode: 200, body: jsonEncode(releases)));

      await dart_io.HttpOverrides.runZoned(() async {
        // Stable track skips beta prerelease and no-APK release, picks v2.1.5+android.96 (96 > 95)
        final stable = AppUpdateInfo.fromMap(await settingsSvc.getAppUpdateDict(channel: AppUpdateChannel.stable));
        expect(stable.available, isTrue);
        expect(stable.version, '2.1.5');
        expect(stable.code, '96');
        expect(stable.buildNumber, '95');
        expect(stable.apkAssetName, 'bb-stable.apk');
        expect(stable.apkSizeBytes, 50000000);

        // Beta track picks v2.2.0+102-beta.1
        final beta = AppUpdateInfo.fromMap(await settingsSvc.getAppUpdateDict(channel: AppUpdateChannel.beta));
        expect(beta.available, isTrue);
        expect(beta.version, '2.2.0');
        expect(beta.code, '102');
        expect(beta.apkAssetName, 'bb-beta.apk');
        expect(beta.channelSuffix, ' (Beta)');
      }, createHttpClient: overrides.createHttpClient);

      // Equal build number (95 == 95) -> available: false
      final sameBuildOverrides = _FakeDartIoHttpOverrides(
        (_) => (
          statusCode: 200,
          body: jsonEncode([
            _ghRelease(tag: 'v2.1.5+95', assets: [_apkAsset('bb.apk')]),
          ]),
        ),
      );
      await dart_io.HttpOverrides.runZoned(() async {
        final same = AppUpdateInfo.fromMap(await settingsSvc.getAppUpdateDict(channel: AppUpdateChannel.stable));
        expect(same.available, isFalse);
      }, createHttpClient: sameBuildOverrides.createHttpClient);

      // Malformed tags (e.g. 'nightly') are safely skipped in favor of the next valid release.
      final malformedOverrides = _FakeDartIoHttpOverrides(
        (_) => (
          statusCode: 200,
          body: jsonEncode([
            _ghRelease(tag: 'nightly', assets: [_apkAsset('nightly.apk')]),
            _ghRelease(tag: 'v2.2.0+100', assets: [_apkAsset('bb.apk')]),
          ]),
        ),
      );
      await dart_io.HttpOverrides.runZoned(() async {
        final info = AppUpdateInfo.fromMap(await settingsSvc.getAppUpdateDict(channel: AppUpdateChannel.stable));
        expect(info.available, isTrue);
        expect(info.version, '2.2.0');
      }, createHttpClient: malformedOverrides.createHttpClient);
    });

    test('AppUpdateService gates on Android, autoUpdateCheckEnabled, interval, manual override, and concurrency', () async {
      var checkUpdateCalls = 0;
      fakeIsolate.onSend = (type, input) async {
        if (type == IsolateRequestType.syncSettings) return null;
        checkUpdateCalls++;
        expect(type, IsolateRequestType.checkForUpdate);
        return {
          'available': true,
          'latestRelease': Release(tagName: 'v2.2.0+105'),
          'isDesktopRelease': false,
          'parsedVersion': {'version': '2.2.0', 'code': '105', 'build': '95'},
          'apkDownloadUrl': 'https://example.com/bb.apk',
          'apkAssetName': 'bb.apk',
          'apkSizeBytes': 1024,
        };
      };

      // 1. Non-Android -> no-op
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      await updateSvc.checkForUpdate(manual: true);
      expect(checkUpdateCalls, 0);

      // 2. Android + autoUpdateCheckEnabled=false -> auto skips, manual runs without updating lastUpdateCheckMillis
      setCapabilitiesForTesting(PlatformCapabilities.android());
      settingsSvc.settings.autoUpdateCheckEnabled.value = false;
      settingsSvc.settings.lastUpdateCheckMillis.value = 0;

      await updateSvc.checkForUpdate(manual: false);
      expect(checkUpdateCalls, 0);

      await updateSvc.checkForUpdate(manual: true);
      expect(checkUpdateCalls, 1);
      expect(updateSvc.updateAvailable.value, isTrue);
      expect(updateSvc.availableUpdate.value?.version, '2.2.0');
      expect(settingsSvc.settings.lastUpdateCheckMillis.value, 0); // manual leaves schedule untouched

      // 3. Recent lastUpdateCheckMillis suppresses auto check; elapsed allows it and stamps lastUpdateCheckMillis
      settingsSvc.settings.autoUpdateCheckEnabled.value = true;
      settingsSvc.settings.updateCheckInterval.value = AppUpdateCheckInterval.daily;
      settingsSvc.settings.lastUpdateCheckMillis.value = DateTime.now().millisecondsSinceEpoch - 60000;

      await updateSvc.checkForUpdate(manual: false);
      expect(checkUpdateCalls, 1); // suppressed by interval

      settingsSvc.settings.lastUpdateCheckMillis.value =
          DateTime.now().millisecondsSinceEpoch - const Duration(days: 2).inMilliseconds;
      // Register ChatsService with no activeChat/Get.context so _maybeShowUpdateDialog safely exits
      GetIt.I.registerSingleton<ChatsService>(ChatsService());
      addTearDown(() {
        if (GetIt.I.isRegistered<ChatsService>()) GetIt.I.unregister<ChatsService>();
      });

      await updateSvc.checkForUpdate(manual: false);
      expect(checkUpdateCalls, 2);
      expect(settingsSvc.settings.lastUpdateCheckMillis.value, greaterThan(DateTime.now().millisecondsSinceEpoch - 5000));

      // 4. Concurrency guard prevents overlapping checkForUpdate calls & recovers cleanly on errors
      final gate = Completer<Map<String, dynamic>>();
      fakeIsolate.onSend = (type, _) {
        if (type == IsolateRequestType.syncSettings) return Future.value();
        checkUpdateCalls++;
        return gate.future;
      };
      final first = updateSvc.checkForUpdate(manual: true);
      expect(updateSvc.checking.value, isTrue);
      await updateSvc.checkForUpdate(manual: true); // should return immediately
      expect(checkUpdateCalls, 3);
      gate.completeError(Exception('GitHub 500'));
      await first;
      expect(updateSvc.checking.value, isFalse);

      // 5. No-update response clears updateAvailable/availableUpdate
      fakeIsolate.onSend = (type, _) async {
        if (type == IsolateRequestType.syncSettings) return null;
        return {
          'available': false,
          'latestRelease': null,
          'isDesktopRelease': false,
          'parsedVersion': {'version': '', 'code': '', 'build': ''},
        };
      };
      await updateSvc.checkForUpdate(manual: true);
      expect(updateSvc.updateAvailable.value, isFalse);
      expect(updateSvc.availableUpdate.value, isNull);

      // 6. downloadAndInstall guards: missing apkDownloadUrl is a safe no-op
      await updateSvc.downloadAndInstall(
        AppUpdateInfo(available: true, isDesktopRelease: false, version: '2.2.0', code: '105', buildNumber: '95'),
      );
      expect(updateSvc.downloadProgress.value, isNull);
    });
  });

  // ===========================================================================
  // 2. StorageActions analysis, filtering, pruning & missing-dir safety
  // ===========================================================================
  group('StorageActions & StorageAnalysisResult', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_storage_test_');
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        final s = SettingsService()..settings = Settings();
        s.initCompleted.complete();
        GetIt.I.registerSingleton<SettingsService>(s);
      }
      await Database.init(testOverride: AppDatabase.inMemory());
    });

    tearDown(() async {
      await Database.close();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    File writeDummyFile(String path, int sizeBytes) {
      final f = File(path);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(Uint8List(sizeBytes));
      return f;
    }

    test('StorageAnalysisResult, StorageAgeFilter, and StorageAnalysisProgress models work & serialize cleanly', () {
      final now = DateTime.utc(2025, 6, 15, 12, 0);
      expect(StorageAgeFilter.all.cutoffMillis(now: now), isNull);
      expect(
        StorageAgeFilter.month1.cutoffMillis(now: now),
        now.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
      );
      expect(
        StorageAgeFilter.months6.cutoffMillis(now: now),
        now.subtract(const Duration(days: 182)).millisecondsSinceEpoch,
      );
      expect(
        StorageAgeFilter.year1.cutoffMillis(now: now),
        now.subtract(const Duration(days: 365)).millisecondsSinceEpoch,
      );
      expect(
        StorageAgeFilter.years2.cutoffMillis(now: now),
        now.subtract(const Duration(days: 730)).millisecondsSinceEpoch,
      );
      expect(
        StorageAgeFilter.years3.cutoffMillis(now: now),
        now.subtract(const Duration(days: 1095)).millisecondsSinceEpoch,
      );

      // Stage weights sum to 1.0 and progress fraction advances monotonically
      final weightSum = StorageAnalysisStage.values.fold(0.0, (a, s) => a + s.weight);
      expect(weightSum, closeTo(1.0, 1e-9));
      expect(const StorageAnalysisProgress.idle().fraction, 0.0);
      expect(
        const StorageAnalysisProgress(stage: StorageAnalysisStage.scanning, processed: 5, total: 10, bytesSoFar: 500)
            .fraction,
        closeTo(0.10 + 0.85 * 0.5, 1e-9),
      );
      expect(
        const StorageAnalysisProgress(stage: StorageAnalysisStage.finalizing, processed: 1, total: 1, bytesSoFar: 500)
            .fraction,
        closeTo(1.0, 1e-9),
      );

      // Round-trip StorageAnalysisResult & StorageDeleteResult
      final result = StorageAnalysisResult(
        segments: const [
          StorageSegment(type: StorageSegmentType.photos, bytes: 1024, fileCount: 2),
          StorageSegment(type: StorageSegmentType.urlPreviews, bytes: 512, fileCount: 1),
        ],
        chatGuid: null,
        ageFilter: StorageAgeFilter.all,
        computedAt: now,
        globalScanValid: true,
      );
      final rt = StorageAnalysisResult.fromMap(result.toMap());
      expect(rt.totalBytes, 1536);
      expect(rt.totalFiles, 3);
      expect(rt.segment(StorageSegmentType.photos)?.bytes, 1024);
      expect(rt.globalScanValid, isTrue);

      final delRt = StorageDeleteResult.fromMap(
        const StorageDeleteResult(bytesFreed: 900, filesDeleted: 3, attachmentsReset: 1).toMap(),
      );
      expect(delRt.bytesFreed, 900);
      expect(delRt.filesDeleted, 3);
      expect(delRt.attachmentsReset, 1);

      expect(StorageSegmentType.orphaned.resetsAttachmentRow, isFalse);
      expect(StorageSegmentType.urlPreviews.resetsAttachmentRow, isFalse);
      expect(StorageSegmentType.thumbnailsAndConversions.resetsAttachmentRow, isFalse);
    });

    test('analyzes all segments accurately (Live Photos, derived files, orphans, urlPreviews) and supports chat/age filters', () async {
      final attachmentsDir = p.join(tempDir.path, 'attachments');
      final previewsDir = p.join(tempDir.path, 'url_previews');

      final chat1 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1111', chatIdentifier: '+1111'));
      final chat2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+2222', chatIdentifier: '+2222'));

      final oldDate = DateTime.now().subtract(const Duration(days: 60));
      final recentDate = DateTime.now().subtract(const Duration(days: 2));

      Future<void> seedAttachment(Chat chat, String msgGuid, DateTime date, String attGuid, String name) async {
        final msg = await MessageRepo.upsertMessage(
          Message(guid: msgGuid, chatId: chat.id, dateCreated: date, hasAttachments: true),
        );
        await AttachmentRepo.upsertAttachment(
          Attachment(
            guid: attGuid,
            transferName: name,
            messageId: msg.id,
            isDownloaded: true,
            width: 800,
            height: 600,
            exif: {'Orientation': 6},
            metadata: {'_orientation_processed': true, '_orientation': 6, '_raw_width': 800, '_raw_height': 600, 'keep': 1},
          ),
        );
      }

      // Chat 1 (old): Live Photo (HEIC + .mov companion + converted .jpg + .preview.q90.jpg + .thumbnail)
      await seedAttachment(chat1, 'm-live', oldDate, 'att-live', 'IMG_001.heic');
      writeDummyFile(p.join(attachmentsDir, 'att-live', 'IMG_001.heic'), 1000);
      writeDummyFile(p.join(attachmentsDir, 'att-live', 'IMG_001.mov'), 2000); // folds into photos, fileCount stays 1
      writeDummyFile(p.join(attachmentsDir, 'att-live', 'IMG_001.heic.jpg'), 400); // derived conversion
      writeDummyFile(p.join(attachmentsDir, 'att-live', 'IMG_001.preview.q90.jpg'), 300); // derived preview
      writeDummyFile(p.join(attachmentsDir, 'att-live', 'IMG_001.thumbnail'), 100); // derived thumbnail

      // Chat 1 (recent): standalone .mov video + .part
      await seedAttachment(chat1, 'm-vid', recentDate, 'att-vid', 'clip.mov');
      writeDummyFile(p.join(attachmentsDir, 'att-vid', 'clip.mov'), 5000);
      writeDummyFile(p.join(attachmentsDir, 'att-vid', 'clip.mov.part'), 250);

      // Chat 2 (old): audio, pdf document, zip other
      await seedAttachment(chat2, 'm-aud', oldDate, 'att-aud', 'voice.mp3');
      writeDummyFile(p.join(attachmentsDir, 'att-aud', 'voice.mp3'), 700);
      await seedAttachment(chat2, 'm-doc', oldDate, 'att-doc', 'report.pdf');
      writeDummyFile(p.join(attachmentsDir, 'att-doc', 'report.pdf'), 900);
      await seedAttachment(chat2, 'm-oth', oldDate, 'att-oth', 'archive.zip');
      writeDummyFile(p.join(attachmentsDir, 'att-oth', 'archive.zip'), 600);

      // Orphan folder (no DB attachment row)
      writeDummyFile(p.join(attachmentsDir, 'att-orphan', 'stale.png'), 1200);

      // Flat url_previews directory
      writeDummyFile(p.join(previewsDir, 'sha256_a'), 350);
      writeDummyFile(p.join(previewsDir, 'sha256_b'), 450);

      // 1. Unfiltered scan
      final unfiltered = StorageAnalysisResult.fromMap(
        await StorageActions.analyze({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'runId': 'run-1',
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(unfiltered.globalScanValid, isTrue);
      expect(unfiltered.segment(StorageSegmentType.photos)?.bytes, 3000); // 1000 + 2000 Live Photo .mov
      expect(unfiltered.segment(StorageSegmentType.photos)?.fileCount, 1); // NOT double-counted!
      expect(unfiltered.segment(StorageSegmentType.videos)?.bytes, 5000);
      expect(unfiltered.segment(StorageSegmentType.videos)?.fileCount, 1);
      expect(unfiltered.segment(StorageSegmentType.audio)?.bytes, 700);
      expect(unfiltered.segment(StorageSegmentType.documents)?.bytes, 900);
      expect(unfiltered.segment(StorageSegmentType.other)?.bytes, 600);
      expect(unfiltered.segment(StorageSegmentType.thumbnailsAndConversions)?.bytes, 1050); // 400+300+100+250
      expect(unfiltered.segment(StorageSegmentType.thumbnailsAndConversions)?.fileCount, 4);
      expect(unfiltered.segment(StorageSegmentType.orphaned)?.bytes, 1200);
      expect(unfiltered.segment(StorageSegmentType.urlPreviews)?.bytes, 800);
      expect(unfiltered.segment(StorageSegmentType.urlPreviews)?.fileCount, 2);

      // 2. Chat-filtered scan (chat1 only) -> hides global segments, excludes chat2
      final chat1Only = StorageAnalysisResult.fromMap(
        await StorageActions.analyze({
          'chatGuid': chat1.guid,
          'ageFilter': StorageAgeFilter.all.name,
          'runId': 'run-2',
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(chat1Only.globalScanValid, isFalse);
      expect(chat1Only.segment(StorageSegmentType.photos)?.bytes, 3000);
      expect(chat1Only.segment(StorageSegmentType.videos)?.bytes, 5000);
      expect(chat1Only.segment(StorageSegmentType.audio), isNull);
      expect(chat1Only.segment(StorageSegmentType.orphaned), isNull);
      expect(chat1Only.segment(StorageSegmentType.urlPreviews), isNull);

      // 3. Age-filtered scan (older than 1 month) -> excludes recent video in chat1
      final olderThanMonth = StorageAnalysisResult.fromMap(
        await StorageActions.analyze({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.month1.name,
          'runId': 'run-3',
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(olderThanMonth.globalScanValid, isFalse);
      expect(olderThanMonth.segment(StorageSegmentType.photos)?.bytes, 3000);
      expect(olderThanMonth.segment(StorageSegmentType.videos), isNull); // recent video excluded
      expect(olderThanMonth.segment(StorageSegmentType.audio)?.bytes, 700);

      // 4. Unknown chatGuid -> empty segments
      final unknownChat = StorageAnalysisResult.fromMap(
        await StorageActions.analyze({
          'chatGuid': 'non-existent-chat',
          'ageFilter': StorageAgeFilter.all.name,
          'runId': 'run-4',
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(unknownChat.totalBytes, 0);
      expect(unknownChat.segments, isEmpty);

      // 5. Prune urlPreviews -> deletes files, keeps directory, resets 0 attachments
      final delPreviews = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.urlPreviews.name],
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(delPreviews.bytesFreed, 800);
      expect(delPreviews.filesDeleted, 2);
      expect(delPreviews.attachmentsReset, 0);
      expect(Directory(previewsDir).existsSync(), isTrue);
      expect(Directory(previewsDir).listSync(), isEmpty);

      // 6. Prune thumbnailsAndConversions -> removes derived files only; originals & isDownloaded stay intact
      final delDerived = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.thumbnailsAndConversions.name],
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(delDerived.bytesFreed, 1050);
      expect(delDerived.filesDeleted, 4);
      expect(delDerived.attachmentsReset, 0);
      expect(File(p.join(attachmentsDir, 'att-live', 'IMG_001.heic')).existsSync(), isTrue);
      expect(File(p.join(attachmentsDir, 'att-live', 'IMG_001.heic.jpg')).existsSync(), isFalse);
      expect((await AttachmentRepo.findByGuid('att-live'))!.isDownloaded, isTrue);

      // 7. Prune photos -> removes whole Live Photo folder (including .mov) and resets DB attachment row
      final delPhotos = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.photos.name],
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(delPhotos.bytesFreed, 3000);
      expect(delPhotos.filesDeleted, 2);
      expect(delPhotos.attachmentsReset, 1);
      expect(Directory(p.join(attachmentsDir, 'att-live')).existsSync(), isFalse);
      final resetAtt = (await AttachmentRepo.findByGuid('att-live'))!;
      expect(resetAtt.isDownloaded, isFalse);
      expect(resetAtt.width, isNull);
      expect(resetAtt.height, isNull);
      expect(resetAtt.exif, isNull);
      expect(resetAtt.metadata?['_orientation_processed'], isNull);
      expect(resetAtt.metadata?['_orientation'], isNull);
      expect(resetAtt.metadata?['_raw_width'], isNull);
      expect(resetAtt.metadata?['_raw_height'], isNull);
      expect(resetAtt.metadata?['keep'], 1);

      // 8. Prune orphaned on unfiltered scan -> removes only orphan folder
      final delOrphans = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.orphaned.name],
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': previewsDir,
        }),
      );
      expect(delOrphans.bytesFreed, 1200);
      expect(delOrphans.filesDeleted, 1);
      expect(Directory(p.join(attachmentsDir, 'att-orphan')).existsSync(), isFalse);
      expect(Directory(p.join(attachmentsDir, 'att-vid')).existsSync(), isTrue);
    });

    test('handles missing attachments and urlPreviews directories safely without throwing', () async {
      final missingAtt = p.join(tempDir.path, 'does_not_exist_att');
      final missingPrev = p.join(tempDir.path, 'does_not_exist_prev');

      final analyzed = StorageAnalysisResult.fromMap(
        await StorageActions.analyze({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'runId': 'run-missing',
          'attachmentsPath': missingAtt,
          'urlPreviewsPath': missingPrev,
        }),
      );
      expect(analyzed.totalBytes, 0);
      expect(analyzed.totalFiles, 0);

      final deleted = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': null,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.photos.name, StorageSegmentType.urlPreviews.name],
          'attachmentsPath': missingAtt,
          'urlPreviewsPath': missingPrev,
        }),
      );
      expect(deleted.bytesFreed, 0);
      expect(deleted.filesDeleted, 0);
      expect(deleted.attachmentsReset, 0);
    });

    test('filtered deleteAttachments ignores orphaned segment so other chats attachments are never deleted', () async {
      final attachmentsDir = p.join(tempDir.path, 'filtered_orphan_bug');
      final chat1 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;c1', chatIdentifier: 'c1'));
      final chat2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;c2', chatIdentifier: 'c2'));

      final m2 = await MessageRepo.upsertMessage(
        Message(guid: 'm-c2', chatId: chat2.id, dateCreated: DateTime.now(), hasAttachments: true),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'att-in-chat2', transferName: 'keep.jpg', messageId: m2.id, isDownloaded: true),
      );
      writeDummyFile(p.join(attachmentsDir, 'att-in-chat2', 'keep.jpg'), 500);

      final res = StorageDeleteResult.fromMap(
        await StorageActions.deleteAttachments({
          'chatGuid': chat1.guid,
          'ageFilter': StorageAgeFilter.all.name,
          'segments': [StorageSegmentType.orphaned.name],
          'attachmentsPath': attachmentsDir,
          'urlPreviewsPath': null,
        }),
      );
      expect(res.bytesFreed, 0);
      expect(Directory(p.join(attachmentsDir, 'att-in-chat2')).existsSync(), isTrue);
      expect((await AttachmentRepo.findByGuid('att-in-chat2'))!.isDownloaded, isTrue);
    });
  });

  // ===========================================================================
  // 3. NetworkTasks, ServerV2Migrations & StartupTasks orchestration
  // ===========================================================================
  group('NetworkTasks, ServerV2Migrations & StartupTasks', () {
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late HttpService httpSvc;
    late _RecordingSyncService syncSvc;
    late _RecordingSocketService socketSvc;

    setUp(() async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      httpSvc = HttpService();
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      syncSvc = _RecordingSyncService();
      GetIt.I.registerSingleton<SyncService>(syncSvc);

      socketSvc = _RecordingSocketService();
      GetIt.I.registerSingleton<SocketService>(socketSvc);

      await Database.init(testOverride: AppDatabase.inMemory());
    });

    tearDown(() async {
      await Database.close();
      setCapabilitiesForTesting(null);
      StartupTasks.status.value = 'Starting...';
      StartupTasks.progress.value = -1;
      for (final unregister in [
        () => GetIt.I.isRegistered<SocketService>() ? GetIt.I.unregister<SocketService>() : null,
        () => GetIt.I.isRegistered<SyncService>() ? GetIt.I.unregister<SyncService>() : null,
        () => GetIt.I.isRegistered<HttpService>() ? GetIt.I.unregister<HttpService>() : null,
        () => GetIt.I.isRegistered<SettingsService>() ? GetIt.I.unregister<SettingsService>() : null,
        () => GetIt.I.isRegistered<SharedPreferencesService>() ? GetIt.I.unregister<SharedPreferencesService>() : null,
        () => GetIt.I.isRegistered<BaseLogger>() ? GetIt.I.unregister<BaseLogger>() : null,
      ]) {
        unregister();
      }
    });

    test('NetworkTasks.onConnect gates on finishedSetup, orders sync before ServerV2Migrations.retryAfterReconnect, and isolates sync failures', () async {
      // 1. Setup unfinished -> no-op
      settingsSvc.settings.finishedSetup.value = false;
      await NetworkTasks.onConnect();
      expect(syncSvc.calls, isEmpty);

      // 2. Setup finished on desktop (no push -> catchUp: true), v2 server -> runs sync THEN migration
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '2.0.0',
        serverVersionCode: 200,
        apiVersions: [1, 2],
      );
      expect(prefsSvc.database.getServerV2MigrationsVersion(), 0);

      final syncGate = Completer<void>();
      syncSvc.onStartIncrementalSync = () => syncGate.future;

      await NetworkTasks.onConnect();
      expect(syncSvc.calls.length, 1);
      expect(syncSvc.calls.first.catchUp, isTrue);

      // Migration must NOT have run yet while sync is still in flight
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(prefsSvc.database.getServerV2MigrationsVersion(), 0);

      // Complete sync -> ServerV2Migrations.retryAfterReconnect() now runs and marks migration done
      syncGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(prefsSvc.database.getServerV2MigrationsVersion(), ServerV2Migrations.version);

      // 3. Failure isolation: if startIncrementalSync throws, retryAfterReconnect STILL runs & error is swallowed
      await prefsSvc.database.setServerV2MigrationsVersion(0);
      syncSvc.onStartIncrementalSync = () async => throw Exception('Sync failed!');
      await NetworkTasks.onConnect();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(prefsSvc.database.getServerV2MigrationsVersion(), ServerV2Migrations.version);

      // 4. Android with UnifiedPush endpoint -> _receivesPushes == true -> catchUp: false
      setCapabilitiesForTesting(PlatformCapabilities.android());
      settingsSvc.settings.endpointUnifiedPush.value = 'https://push.example.com/up';
      syncSvc.calls.clear();
      syncSvc.onStartIncrementalSync = null;
      await NetworkTasks.onConnect();
      expect(syncSvc.calls.single.catchUp, isFalse);
    });

    test('NetworkTasks.setOriginOverride syncs only running isolates and detectLocalhost clears override & notifies SocketSvc', () async {
      final runningIsolate = _FakeGlobalIsolate(running: true);
      final dormantIsolate = _FakeGlobalIsolate(running: false);

      NetworkTasks.registerIsolate(runningIsolate);
      NetworkTasks.registerIsolate(dormantIsolate);

      NetworkTasks.setOriginOverride('http://192.168.1.50:1234');
      expect(httpSvc.originOverride, 'http://192.168.1.50:1234');
      expect(runningIsolate.broadcasts.last, (IsolateRequestType.setOriginOverride, 'http://192.168.1.50:1234'));
      expect(dormantIsolate.broadcasts, isEmpty);

      // When dormant isolate later starts, started callback re-syncs current override
      await dormantIsolate.simulateStarted();
      expect(dormantIsolate.broadcasts.last, (IsolateRequestType.setOriginOverride, 'http://192.168.1.50:1234'));

      // detectLocalhost with null localhostPort clears override and calls SocketSvc.followOrigin()
      settingsSvc.settings.localhostPort.value = null;
      await NetworkTasks.detectLocalhost();
      expect(httpSvc.originOverride, isNull);
      expect(socketSvc.followOriginCalls, 1);

      // Web capability (!hasLocalNetworkScan) also clears override even if localhostPort is set
      NetworkTasks.setOriginOverride('http://192.168.1.50:1234');
      settingsSvc.settings.localhostPort.value = '1234';
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await NetworkTasks.detectLocalhost();
      expect(httpSvc.originOverride, isNull);
      expect(socketSvc.followOriginCalls, 2);
    });

    test('ServerV2Migrations skips v1 servers, runs idempotently on v2, and deduplicates concurrent runs', () async {
      // v1 server -> returns null and does not bump migration version
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 14,
        macOSMinorVersion: 0,
        serverVersion: '1.9.9',
        serverVersionCode: 199,
        apiVersions: [1],
      );
      expect(await ServerV2Migrations.run(), isNull);
      await ServerV2Migrations.runOnce();
      expect(prefsSvc.database.getServerV2MigrationsVersion(), 0);

      // v2 server -> runs all 4 steps on empty DB, returns 0, marks version done
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '2.0.0',
        serverVersionCode: 200,
        apiVersions: [1, 2],
      );
      final futures = await Future.wait([ServerV2Migrations.run(), ServerV2Migrations.run()]);
      expect(futures, [0, 0]);

      await ServerV2Migrations.runOnce();
      expect(prefsSvc.database.getServerV2MigrationsVersion(), ServerV2Migrations.version);
    });

    test('StartupTasks updates splash notifiers, guards onStartup before setup, and safely runs onAppResume on desktop', () async {
      await StartupTasks.setSplashStatus('Opening database...');
      expect(StartupTasks.status.value, 'Opening database...');
      await StartupTasks.setSplashProgress(0.5);
      expect(StartupTasks.progress.value, 0.5);

      // onStartup returns early when setup is not finished
      settingsSvc.settings.finishedSetup.value = false;
      await StartupTasks.onStartup();
      expect(syncSvc.calls, isEmpty);

      // onAppResume on desktop checks socket connection & triggers incremental sync via global isolate
      settingsSvc.settings.localhostPort.value = null;
      await StartupTasks.onAppResume();
      expect(socketSvc.checkConnectionCalls, 1);
      expect(syncSvc.calls.length, 1);
      expect(syncSvc.calls.single.useGlobalIsolate, isTrue);
    });
  });

  // ===========================================================================
  // 4. API Contract Tests: BackupApi, FaceTimeApi, iCloudApi, FirebaseApi
  // ===========================================================================
  group('API contracts: BackupApi, FaceTimeApi, iCloudApi, FirebaseApi', () {
    late SettingsService settingsSvc;
    late HttpService httpSvc;
    late _RecordingHttpAdapter adapter;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://bb.example.com:1234';
      settingsSvc.settings.guidAuthKey.value = 'secret-pass';
      settingsSvc.settings.customHeaders.value = {'X-Custom': 'val1'};
      settingsSvc.settings.apiTimeout.value = 5000;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      adapter = _RecordingHttpAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
      httpSvc = HttpService();
      httpSvc.dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(milliseconds: 5000),
          receiveTimeout: const Duration(milliseconds: 5000),
          sendTimeout: const Duration(milliseconds: 5000),
          headers: httpSvc.headers,
        ),
      );
      httpSvc.dio.httpClientAdapter = adapter;
      httpSvc.dio.interceptors.add(ApiInterceptor());
      httpSvc.backup = BackupApi(httpSvc);
      httpSvc.faceTime = FaceTimeApi(httpSvc);
      httpSvc.icloud = iCloudApi(httpSvc);
      httpSvc.firebase = FirebaseApi(httpSvc);
      GetIt.I.registerSingleton<HttpService>(httpSvc);
    });

    tearDown(() {
      httpSvc.dio.close(force: true);
      if (GetIt.I.isRegistered<HttpService>()) GetIt.I.unregister<HttpService>();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
    });

    test('BackupApi routes, HTTP methods, query params, payloads, and error handling', () async {
      await httpSvc.backup.getTheme();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/theme');
      expect(adapter.requests.last.queryParameters['guid'], 'secret-pass');

      await httpSvc.backup.setTheme('Dark Ocean', {'primary': '#001122'});
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/theme');
      expect(adapter.requests.last.data, {'name': 'Dark Ocean', 'data': {'primary': '#001122'}});

      await httpSvc.backup.deleteTheme('Dark Ocean');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/theme');
      expect(adapter.requests.last.data, {'name': 'Dark Ocean'});

      await httpSvc.backup.getSettings();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/settings');

      await httpSvc.backup.setSettings('Default', {'theme': 'amoled'});
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/settings');
      expect(adapter.requests.last.data, {'name': 'Default', 'data': {'theme': 'amoled'}});

      await httpSvc.backup.deleteSettings('Default');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.uri.path, '/api/v1/backup/settings');
      expect(adapter.requests.last.data, {'name': 'Default'});

      // Non-200 response rejects with Response
      adapter.handler = (_) async => _jsonBody({'status': 500, 'message': 'DB error'}, statusCode: 500);
      await expectLater(httpSvc.backup.getTheme(), throwsA(isA<Response>().having((r) => r.statusCode, 'status', 500)));

      // Missing server URL rejected by runApiGuarded
      settingsSvc.settings.serverAddress.value = '';
      await expectLater(httpSvc.backup.getSettings(), throwsA('No server URL!'));
    });

    test('FaceTimeApi answer, leave, v2 call, timeout scaling, and FaceTimeException refusals', () async {
      // answer & leave (v1)
      await httpSvc.faceTime.answer('call-uuid-1');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/facetime/answer/call-uuid-1');
      expect(adapter.requests.last.data, {});
      expect(adapter.requests.last.queryParameters['guid'], 'secret-pass');

      await httpSvc.faceTime.leave('call-uuid-1');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/facetime/leave/call-uuid-1');
      expect(adapter.requests.last.data, {});

      // call (v2) success with video=false (FaceTime Audio)
      adapter.handler = (_) async => _jsonBody({
        'status': 200,
        'data': {
          'link': {'url': 'https://facetime.apple.com/join#abc'},
          'call': {
            'call_uuid': 'ft-99',
            'status': 'ringing',
            'is_video': false,
            'address': '+15551234567',
            'group_uuid': 'grp-1',
          },
        },
      });
      final placed = await httpSvc.faceTime.call('+15551234567', video: false);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v2/facetime/call');
      expect(adapter.requests.last.data, {'addresses': ['+15551234567'], 'video': false});
      expect(adapter.requests.last.receiveTimeout, const Duration(milliseconds: 15000)); // 5000 * 3
      expect(placed.link, 'https://facetime.apple.com/join#abc');
      expect(placed.call.callUuid, 'ft-99');
      expect(placed.call.isVideo, isFalse);
      expect(placed.call.address, '+15551234567');
      expect(placed.call.groupUuid, 'grp-1');

      // Refusal 403 -> FaceTimeException with error.message
      adapter.handler = (_) async => _jsonBody(
        {'status': 403, 'error': {'message': 'Outgoing FaceTime calls are disabled'}},
        statusCode: 403,
      );
      await expectLater(
        httpSvc.faceTime.call('+15551234567'),
        throwsA(
          isA<FaceTimeException>()
              .having((e) => e.message, 'message', 'Outgoing FaceTime calls are disabled')
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.call, 'call', isNull),
        ),
      );

      // Refusal 500 where call is already ringing -> FaceTimeException carries FaceTimeCall so UI can hang up
      adapter.handler = (_) async => _jsonBody(
        {
          'status': 500,
          'message': 'Timed out minting link',
          'data': {'call': {'call_uuid': 'ft-ringing', 'status': 'ringing', 'is_video': true}},
        },
        statusCode: 500,
      );
      await expectLater(
        httpSvc.faceTime.call('+15551234567'),
        throwsA(
          isA<FaceTimeException>()
              .having((e) => e.message, 'message', 'Timed out minting link')
              .having((e) => e.call?.callUuid, 'callUuid', 'ft-ringing'),
        ),
      );

      // Refusal with empty message -> fallback message includes statusCode
      adapter.handler = (_) async => _jsonBody({'status': 400, 'message': ''}, statusCode: 400);
      await expectLater(
        httpSvc.faceTime.call('bad'),
        throwsA(isA<FaceTimeException>().having((e) => e.message, 'message', 'The server returned 400')),
      );

      // Cancelled request rethrows DioException (not FaceTimeException)
      final cancel = CancelToken()..cancel('user aborted');
      await expectLater(httpSvc.faceTime.call('+15551234567', cancelToken: cancel), throwsA(isA<DioException>()));
    });

    test('iCloudApi routes, HTTP methods, 12x refreshDevices timeout, optional address param, and alias payload', () async {
      await httpSvc.icloud.getDevices();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/findmy/devices');

      await httpSvc.icloud.refreshDevices();
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/findmy/devices/refresh');
      expect(adapter.requests.last.receiveTimeout, const Duration(milliseconds: 60000)); // 5000 * 12
      expect(adapter.requests.last.headers['X-Custom'], 'val1');

      await httpSvc.icloud.getFriends();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/findmy/friends');

      await httpSvc.icloud.refreshFriends();
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/findmy/friends/refresh');

      await httpSvc.icloud.getAccountInfo();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/account');

      // getAccountContact without address omits `address` query key
      await httpSvc.icloud.getAccountContact();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/contact');
      expect(adapter.requests.last.queryParameters.containsKey('address'), isFalse);
      expect(adapter.requests.last.queryParameters['guid'], 'secret-pass');

      // getAccountContact with address includes `address` query key
      await httpSvc.icloud.getAccountContact(address: 'alice@icloud.com');
      expect(adapter.requests.last.queryParameters['address'], 'alice@icloud.com');
      expect(adapter.requests.last.queryParameters['guid'], 'secret-pass');

      await httpSvc.icloud.setAccountAlias('new@icloud.com');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.uri.path, '/api/v1/icloud/account/alias');
      expect(adapter.requests.last.data, {'alias': 'new@icloud.com'});
    });

    test('FirebaseApi bypasses server origin check and sends exact Google/Firebase/Firestore requests', () async {
      // Clear server address -> FirebaseApi sets checkOrigin: false so every route still executes
      settingsSvc.settings.serverAddress.value = '';

      await httpSvc.firebase.getFirebaseProjects('tok-1');
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.toString(), 'https://firebase.googleapis.com/v1beta1/projects?access_token=tok-1');

      await httpSvc.firebase.getGoogleInfo('tok-2');
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.toString(), 'https://www.googleapis.com/oauth2/v1/userinfo?access_token=tok-2');

      await httpSvc.firebase.getServerUrlRTDB('my-bb-db', 'tok-3');
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.uri.toString(), 'https://my-bb-db.firebaseio.com/config.json?token=tok-3');

      await httpSvc.firebase.getServerUrlCF('my-proj', 'tok-4');
      expect(adapter.requests.last.method, 'GET');
      expect(
        adapter.requests.last.uri.toString(),
        'https://firestore.googleapis.com/v1/projects/my-proj/databases/(default)/documents/server/config?access_token=tok-4',
      );

      final before = DateTime.now().toUtc().millisecondsSinceEpoch;
      await httpSvc.firebase.setRestartDateCF('my-proj');
      final after = DateTime.now().toUtc().millisecondsSinceEpoch;
      expect(adapter.requests.last.method, 'PATCH');
      expect(
        adapter.requests.last.uri.toString(),
        'https://firestore.googleapis.com/v1/projects/my-proj/databases/(default)/documents/server/commands?updateMask.fieldPaths=nextRestart',
      );
      final body = adapter.requests.last.data as Map<String, dynamic>;
      final ts = ((body['fields'] as Map)['nextRestart'] as Map)['integerValue'] as int;
      expect(ts, inInclusiveRange(before, after));
    });
  });
}
