import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/setup/setup_view.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/backend/settings_helpers.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/native_port_registry.dart';
import 'package:bluebubbles/services/backend/actions/chat_actions.dart';
import 'package:bluebubbles/services/backend/actions/sync_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// =============================================================================
// Shared Test Fakes (zero real network / sockets / background isolates)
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
  int drainCalls = 0;
  int cancelDrainCalls = 0;
  bool? lastRejectNewRequests;
  Future<dynamic> Function(IsolateRequestType type, dynamic input)? onSend;
  final List<(IsolateRequestType, dynamic)> broadcasts = [];
  final Map<IsolateEvent, List<Function(dynamic)>> _listeners = {};

  @override
  bool get isRunning => true;

  @override
  Future<void> drainAndStop({bool rejectNewRequests = false}) async {
    drainCalls++;
    lastRejectNewRequests = rejectNewRequests;
  }

  @override
  void cancelDrain() {
    cancelDrainCalls++;
  }

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    if (onSend != null) {
      return await onSend!(type, input) as T;
    }
    throw UnimplementedError('Unhandled GlobalIsolate.send($type)');
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {
    broadcasts.add((type, input));
  }

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    (_listeners[event] ??= []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners[event]?.remove(listener);
  }
}

class _FakeIncrementalSyncIsolate extends IncrementalSyncIsolate {
  Future<dynamic> Function(IsolateRequestType type, dynamic input)? onSend;
  final Map<IsolateEvent, List<Function(dynamic)>> _listeners = {};

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    if (onSend != null) {
      return await onSend!(type, input) as T;
    }
    return <int>[] as T;
  }

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    (_listeners[event] ??= []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners[event]?.remove(listener);
  }
}

class _RecordingSocketService extends SocketService {
  int initCalls = 0;
  int startSocketCalls = 0;
  int disconnectCalls = 0;
  int resumeConnectionCalls = 0;
  int restartSocketCalls = 0;
  int checkConnectionCalls = 0;
  int followOriginCalls = 0;
  int closeSocketCalls = 0;

  @override
  void init() {
    initCalls++;
  }

  @override
  void startSocket() {
    startSocketCalls++;
  }

  @override
  void disconnect() {
    disconnectCalls++;
    state.value = SocketState.disconnected;
  }

  @override
  void resumeConnection() {
    resumeConnectionCalls++;
  }

  @override
  void restartSocket() {
    restartSocketCalls++;
  }

  @override
  void checkConnection() {
    checkConnectionCalls++;
  }

  @override
  void followOrigin() {
    followOriginCalls++;
  }

  @override
  void closeSocket() {
    closeSocketCalls++;
    state.value = SocketState.disconnected;
  }
}

class _FakeCloudMessagingService extends CloudMessagingService {
  int registerCalls = 0;

  @override
  Future<void> registerDevice() async {
    registerCalls++;
  }
}

class _FakeContactServiceV2 extends ContactServiceV2 {
  int syncCalls = 0;
  int pendingSyncCalls = 0;
  int permissionRefreshCalls = 0;

  @override
  Future<List<int>> syncContactsToHandles({bool wait = true}) async {
    syncCalls++;
    return const [];
  }

  @override
  Future<ContactV2?> getContact(String address) async => null;

  @override
  Future<void> runPendingContactSync() async {
    pendingSyncCalls++;
  }

  @override
  Future<void> refreshPermissionStatusOnResume() async {
    permissionRefreshCalls++;
  }
}

class _FakeTypingIndicatorService extends TypingIndicatorService {
  int stopAllCalls = 0;
  Future<void> Function()? onStopAll;

  @override
  Future<void> stopAllTyping() async {
    stopAllCalls++;
    if (onStopAll != null) {
      await onStopAll!();
    }
  }
}

class _RecordingMethodChannelService extends MethodChannelService {
  final List<String> invokedMethods = [];

  _RecordingMethodChannelService() {
    actions = MethodChannelActions(this);
  }

  @override
  Future<dynamic> invokeMethod(String method, [dynamic arguments]) async {
    invokedMethods.add(method);
    return null;
  }
}

class _FakeIntentsService extends IntentsService {
  int leaveBubbleCalls = 0;

  @override
  void leaveBubbleChat() {
    leaveBubbleCalls++;
  }
}

class _FakeAppUpdateService extends AppUpdateService {
  int checkCalls = 0;

  @override
  Future<void> checkForUpdate({bool manual = false}) async {
    checkCalls++;
  }
}

class _RecordingClearableCache implements ClearableCache {
  _RecordingClearableCache(this.id);

  @override
  final String id;

  @override
  String get description => id;

  @override
  CacheKind get kind => CacheKind.memory;

  @override
  int? currentSizeBytes = 1000;

  @override
  int? entryCount = 10;

  @override
  bool get supportsTrim => true;

  int clearCalls = 0;
  int trimCalls = 0;

  @override
  Future<void> clear() async {
    clearCalls++;
    currentSizeBytes = 0;
    entryCount = 0;
  }

  @override
  Future<void> trimTo(int maxBytes) async {
    trimCalls++;
    currentSizeBytes = maxBytes;
  }
}

class _RecordingSyncService extends SyncService {
  final List<({bool useGlobalIsolate, bool catchUp})> incrementalCalls = [];

  @override
  Future<void> startIncrementalSync({bool useGlobalIsolate = false, bool catchUp = false}) async {
    incrementalCalls.add((useGlobalIsolate: useGlobalIsolate, catchUp: catchUp));
  }
}

Map<String, dynamic> _serverInfoPayload({String serverVersion = '2.1.0', String osVersion = '15.2.0'}) => {
  'status': 200,
  'data': {
    'os_version': osVersion,
    'server_version': serverVersion,
    'private_api': true,
    'helper_connected': true,
    'detected_icloud': 'user@icloud.com',
    'api_versions': [1, 2],
    'local_ipv4s': <String>[],
    'local_ipv6s': <String>[],
  },
};

Map<String, dynamic> _apiChat({
  required String guid,
  required String address,
  String? displayName,
  int style = 45,
  DateTime? lastMessageDate,
  bool includeHandle = true,
}) => {
  'guid': guid,
  'chatIdentifier': address,
  'displayName': displayName ?? '',
  'style': style,
  'participants': includeHandle
      ? [
          {'originalROWID': address.hashCode.abs() % 10000, 'address': address, 'service': 'iMessage'},
        ]
      : <Map<String, dynamic>>[],
  if (lastMessageDate != null)
    'lastMessage': {
      'guid': 'last-$guid',
      'text': 'Latest',
      'dateCreated': lastMessageDate.millisecondsSinceEpoch,
      'isFromMe': false,
    },
};

Map<String, dynamic> _apiMessage({
  required String guid,
  required String text,
  required DateTime dateCreated,
  String address = '+15551110001',
}) => {
  'guid': guid,
  'text': text,
  'isFromMe': false,
  'dateCreated': dateCreated.millisecondsSinceEpoch,
  'handle': {'originalROWID': 101, 'address': address, 'service': 'iMessage'},
  'attachments': <Map<String, dynamic>>[],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // PART 1: SetupService, URL validation/sanitization, & FullSyncManager
  // ===========================================================================
  group('URL sanitization, validation, persistence & ServerRefusal', () {
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late _RecordingSocketService socketSvc;
    late _FakeGlobalIsolate fakeGlobalIsolate;
    late HttpService httpSvc;

    setUp(() async {
      await GetIt.I.reset();
      Get.reset();
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      fakeGlobalIsolate = _FakeGlobalIsolate()..onSend = (_, _) async => null;
      GetIt.I.registerSingleton<GlobalIsolate>(fakeGlobalIsolate);

      httpSvc = HttpService();
      await httpSvc.init();
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      socketSvc = _RecordingSocketService();
      GetIt.I.registerSingleton<SocketService>(socketSvc);
    });

    tearDown(() async {
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
    });

    test('sanitizeServerAddress & isValidServerAddress normalize schemes, tunnel domains, LAN hosts, and reject invalid inputs', () {
      // Missing scheme defaults to http:// for IPv4/plain hosts and https:// for known tunnel providers
      expect(sanitizeServerAddress(address: '192.168.1.50:1234'), 'http://192.168.1.50:1234');
      expect(sanitizeServerAddress(address: 'mac-mini.local'), 'http://mac-mini.local');
      expect(sanitizeServerAddress(address: 'abc.ngrok.io'), 'https://abc.ngrok.io');
      expect(sanitizeServerAddress(address: 'demo.trycloudflare.com'), 'https://demo.trycloudflare.com');
      expect(sanitizeServerAddress(address: 'share.zrok.io'), 'https://share.zrok.io');

      // Preserves explicit scheme, trims whitespace, strips stray quotes
      expect(sanitizeServerAddress(address: '  "https://bb.example.org:8443"  '), 'https://bb.example.org:8443');
      expect(sanitizeServerAddress(address: 'http://mac-mini.local:1234'), 'http://mac-mini.local:1234');
      expect(sanitizeServerAddress(address: '   '), isNull);
      expect(sanitizeServerAddress(address: '""'), isNull);

      // Validation rules (note: scheme-less host:port like 'localhost:1234' is currently misparsed by
      // Uri.tryParse as scheme='localhost' — reported as a real bug in network_helpers.dart:14-15)
      expect(isValidServerAddress('192.168.1.50:1234'), isTrue);
      expect(isValidServerAddress('http://localhost:1234'), isTrue);
      expect(isValidServerAddress('http://mac-mini.local:1234'), isTrue);
      expect(isValidServerAddress('http://[::1]:1234'), isTrue);
      expect(isValidServerAddress('https://server.mycustomlongtld'), isTrue);
      expect(isValidServerAddress(''), isFalse);
      expect(isValidServerAddress('ftp://example.com'), isFalse);
      expect(isValidServerAddress('javascript:alert(1)'), isFalse);
      expect(isValidServerAddress('http://'), isFalse);

      // Web mixed-content check (non-web is always allowed; web only blocks when Uri.base is https)
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      expect(isUnsupportedWebHttpUrl('http://192.168.1.10:1234'), isFalse);
    });

    test('saveNewServerUrl & clearServerUrl manage originOverride, persistence, auth headers, and socket restart', () async {
      settingsSvc.settings.guidAuthKey.value = 'super-secret-pw';
      httpSvc.originOverride = 'http://192.168.1.5:1234';

      // Saving a new URL persists sanitized address, clears originOverride, and restarts socket
      final changed = await saveNewServerUrl(
        'demo.trycloudflare.com',
        tryRestartForegroundService: false,
        saveAdditionalSettings: ['guidAuthKey'],
      );
      expect(changed, isTrue);
      expect(settingsSvc.settings.serverAddress.value, 'https://demo.trycloudflare.com');
      expect(httpSvc.originOverride, isNull);
      expect(httpSvc.origin, 'https://demo.trycloudflare.com');
      expect(httpSvc.buildQueryParams()['guid'], 'super-secret-pw');
      expect(socketSvc.restartSocketCalls, 1);

      // Saving identical URL without force is a no-op
      httpSvc.originOverride = 'http://192.168.1.5:1234';
      final unchanged = await saveNewServerUrl('https://demo.trycloudflare.com', tryRestartForegroundService: false);
      expect(unchanged, isFalse);
      expect(httpSvc.originOverride, 'http://192.168.1.5:1234');
      expect(socketSvc.restartSocketCalls, 1);

      // Saving identical URL with force=true preserves originOverride while still restarting socket
      final forced = await saveNewServerUrl(
        'https://demo.trycloudflare.com',
        force: true,
        tryRestartForegroundService: false,
      );
      expect(forced, isTrue);
      expect(httpSvc.originOverride, 'http://192.168.1.5:1234');
      expect(socketSvc.restartSocketCalls, 2);

      // Tunnel headers for ngrok / zrok
      await saveNewServerUrl('abc.ngrok.io', tryRestartForegroundService: false, restartSocket: false);
      expect(httpSvc.headers['ngrok-skip-browser-warning'], 'true');
      await saveNewServerUrl('abc.zrok.io', tryRestartForegroundService: false, restartSocket: false);
      expect(httpSvc.headers['skip_zrok_interstitial'], 'true');

      // clearServerUrl resets address & originOverride
      httpSvc.originOverride = 'http://10.0.0.2:1234';
      await clearServerUrl(tryRestartForegroundService: false);
      expect(settingsSvc.settings.serverAddress.value, isEmpty);
      expect(httpSvc.originOverride, isNull);
    });

    test('ServerRefusal.from extracts message, reason, purchaseUrl, and statusCode from Response, DioException, bytes, and maps', () {
      final req = RequestOptions(path: '/api/v1/server/info');

      // 401 Response
      final r401 = Response(
        requestOptions: req,
        statusCode: 401,
        data: {
          'error': {'message': 'Unauthorized: invalid password'},
        },
      );
      final parsed401 = ServerRefusal.from(r401);
      expect(parsed401.statusCode, 401);
      expect(parsed401.message, 'Unauthorized: invalid password');
      expect(parsed401.reason, isNull);

      // 402 DioException with nested data
      final dio402 = DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 402,
          data: {
            'message': 'Subscription required',
            'data': {'reason': 'no_pro', 'purchase_url': 'https://bluebubbles.app/pro'},
          },
        ),
      );
      final parsed402 = ServerRefusal.from(dio402);
      expect(parsed402.statusCode, 402);
      expect(parsed402.message, 'Subscription required');
      expect(parsed402.reason, 'no_pro');
      expect(parsed402.purchaseUrl, 'https://bluebubbles.app/pro');

      // Raw UTF-8 JSON bytes & malformed bytes
      final fromBytes = ServerRefusal.from(utf8.encode('{"error":{"message":"Bytes error","data":{"reason":"quota"}}}'));
      expect(fromBytes.message, 'Bytes error');
      expect(fromBytes.reason, 'quota');

      final malformed = ServerRefusal.from(utf8.encode('not-json'));
      expect(malformed.message, isNull);
      expect(malformed.reason, isNull);
    });

    test('SetupViewController computes page counts and updates onboarding state cleanly', () {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      final androidCtrl = SetupViewController();
      expect(androidCtrl.totalPages, 7);
      expect(androidCtrl.pageOfNoReturn, 5);
      expect(androidCtrl.numberToDownload, 25);
      expect(androidCtrl.skipEmptyChats, isTrue);
      expect(androidCtrl.syncTimeFilter, 15552000000);

      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      final desktopCtrl = SetupViewController();
      expect(desktopCtrl.totalPages, 5);
      expect(desktopCtrl.pageOfNoReturn, 3);

      final resyncCtrl = SetupViewController(resyncOnly: true);
      expect(resyncCtrl.totalPages, 2);
      expect(resyncCtrl.pageOfNoReturn, 1);

      resyncCtrl.updatePage(2);
      resyncCtrl.updateNumberToDownload(50);
      resyncCtrl.updateConnectError('Authentication failed. Incorrect password!');
      expect(resyncCtrl.currentPage, 2);
      expect(resyncCtrl.numberToDownload, 50);
      expect(resyncCtrl.error, 'Authentication failed. Incorrect password!');
    });
  });

  group('SetupService & FullSyncManager end-to-end onboarding pipeline', () {
    late Directory tempDir;
    late SharedPreferencesService prefsSvc;
    late SettingsService settingsSvc;
    late HttpService httpSvc;
    late _RecordingHttpAdapter httpAdapter;
    late _FakeGlobalIsolate fakeGlobalIsolate;
    late _FakeIncrementalSyncIsolate fakeSyncIsolate;
    late _RecordingSocketService socketSvc;
    late _FakeCloudMessagingService fcmSvc;
    late _FakeContactServiceV2 contactSvc;
    late HandleService handleSvc;
    late ChatsService chatsSvc;
    late SyncService syncSvc;
    late SetupService setupSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_setup_svc_test_');
      await GetIt.I.reset();
      Get.reset();
      StartupTasks.startFreshResyncOnly = false;

      // Web capability preset avoids WindowsTaskbar / AppLinks / DesktopNotifications
      // while exercising full Drift SQLite + SetupService + FullSyncManager logic.
      setCapabilitiesForTesting(PlatformCapabilities.web());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://test.bluebubbles.local';
      settingsSvc.settings.guidAuthKey.value = 'test-pass-123';
      settingsSvc.settings.finishedSetup.value = false;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);

      await Database.init(testOverride: AppDatabase.inMemory());

      httpSvc = HttpService();
      await httpSvc.init();
      httpAdapter = _RecordingHttpAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
      httpSvc.dio.httpClientAdapter = httpAdapter;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      fakeGlobalIsolate = _FakeGlobalIsolate()
        ..onSend = (type, input) async {
          if (type == IsolateRequestType.bulkSyncChats) {
            return await ChatActions.bulkSyncChats(input as Map<String, dynamic>);
          }
          if (type == IsolateRequestType.bulkSyncData) {
            return await SyncActions.bulkSyncData(input as Map<String, dynamic>);
          }
          if (type == IsolateRequestType.performIncrementalSync) {
            return <int>[];
          }
          if (type == IsolateRequestType.getServerDetails) {
            return _serverInfoPayload()['data'];
          }
          return null;
        };
      GetIt.I.registerSingleton<GlobalIsolate>(fakeGlobalIsolate);

      fakeSyncIsolate = _FakeIncrementalSyncIsolate();
      GetIt.I.registerSingleton<IncrementalSyncIsolate>(fakeSyncIsolate);

      socketSvc = _RecordingSocketService();
      GetIt.I.registerSingleton<SocketService>(socketSvc);

      fcmSvc = _FakeCloudMessagingService();
      GetIt.I.registerSingleton<CloudMessagingService>(fcmSvc);

      contactSvc = _FakeContactServiceV2();
      GetIt.I.registerSingleton<ContactServiceV2>(contactSvc);

      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      chatsSvc = ChatsService();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);

      syncSvc = SyncService();
      GetIt.I.registerSingleton<SyncService>(syncSvc);

      setupSvc = SetupService();
    });

    tearDown(() async {
      // Drain any unawaited post-setup incremental sync / v2 migration work before resetting GetIt.
      await syncSvc.quiesceForDatabaseSwitch();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      StartupTasks.startFreshResyncOnly = false;
      chatsSvc.close();
      handleSvc.close();
      await Database.close();
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'startSetup configures SyncService, pre-fetches server details, syncs chats/messages with progress, filters empty/biz/old chats, and finishes setup',
      () async {
        StartupTasks.startFreshResyncOnly = true;
        await prefsSvc.database.setStartFreshResyncOnly(true);

        final now = DateTime.now().toUtc();
        final recent = now.subtract(const Duration(days: 2));
        final tooOld = now.subtract(const Duration(days: 200));

        final requestedPaths = <String>[];
        httpAdapter.handler = (options) async {
          requestedPaths.add(options.path);
          if (options.path.endsWith('/api/v1/server/info')) {
            return _jsonBody(_serverInfoPayload(serverVersion: '2.2.0', osVersion: '15.3.0'));
          }
          if (options.path.endsWith('/api/v1/chat/count')) {
            return _jsonBody({'status': 200, 'data': {'total': 4}});
          }
          if (options.path.endsWith('/api/v1/chat/query')) {
            return _jsonBody({
              'status': 200,
              'data': [
                _apiChat(guid: 'iMessage;-;+15551110001', address: '+15551110001', lastMessageDate: recent),
                _apiChat(guid: 'iMessage;-;+15552220002', address: '+15552220002', lastMessageDate: recent),
                _apiChat(guid: 'iMessage;-;urn:biz:apple', address: 'urn:biz:apple', lastMessageDate: recent),
                _apiChat(guid: 'iMessage;-;+15559990009', address: '+15559990009', lastMessageDate: tooOld),
              ],
            });
          }
          if (options.path.contains('/chat/iMessage;-;+15551110001/message')) {
            return _jsonBody({
              'status': 200,
              'data': [
                _apiMessage(guid: 'sync-m1', text: 'Welcome to BlueBubbles', dateCreated: recent),
                _apiMessage(
                  guid: 'sync-m2',
                  text: 'Second message',
                  dateCreated: recent.add(const Duration(minutes: 1)),
                ),
              ],
            });
          }
          if (options.path.contains('/chat/iMessage;-;+15552220002/message')) {
            // Empty chat -> should be soft-deleted because skipEmptyChats == true
            return _jsonBody({'status': 200, 'data': <Map<String, dynamic>>[]});
          }
          return _jsonBody({'status': 200, 'data': {}});
        };

        final thirtyDaysMs = const Duration(days: 30).inMilliseconds;
        await setupSvc.startSetup(15, true, false, false, thirtyDaysMs);

        // 1. Sync settings were wired properly into SyncService and FullSyncManager
        expect(syncSvc.numberOfMessagesPerPage, 15);
        expect(syncSvc.skipEmptyChats, isTrue);
        expect(syncSvc.saveToDownloads, isFalse);
        expect(syncSvc.syncGroupChatIcons, isFalse);
        expect(syncSvc.syncTimeFilter, thirtyDaysMs);

        final mgr = syncSvc.fullSyncManager!;
        expect(mgr.status.value, SyncStatus.COMPLETED_SUCCESS);
        expect(mgr.progress.value, 1.0);
        expect(mgr.chatsSynced, 1);
        expect(mgr.messagesSynced, 2);
        expect(mgr.output, isNotEmpty);

        // 2. Server details were fetched BEFORE /chat/count (synchronous availability for sync managers)
        final infoIdx = requestedPaths.indexWhere((p) => p.endsWith('/api/v1/server/info'));
        final countIdx = requestedPaths.indexWhere((p) => p.endsWith('/api/v1/chat/count'));
        expect(infoIdx, greaterThanOrEqualTo(0));
        expect(countIdx, greaterThan(infoIdx));
        expect(settingsSvc.serverDetails.serverVersion, '2.2.0');
        expect(settingsSvc.serverDetails.isV2Server, isTrue);

        // 3. Database & ChatsService reflect synced chat; empty chat soft-deleted; old chat filtered out
        // Wait for StartupTasks.onStartup()'s unawaited ChatsSvc.init() reload to settle.
        await chatsSvc.loadedAllChats.future;
        expect(chatsSvc.findChatByGuid('iMessage;-;+15551110001'), isNotNull);
        expect((await ChatRepo.findByGuid('iMessage;-;+15552220002'))?.dateDeleted, isNotNull);
        expect(await ChatRepo.findByGuid('iMessage;-;+15559990009'), isNull);
        expect((await MessageRepo.findByGuid('sync-m1'))?.text, 'Welcome to BlueBubbles');

        // 4. _finishSetup() ran completely
        expect(settingsSvc.settings.finishedSetup.value, isTrue);
        expect(settingsSvc.settings.lastIncrementalSync.value, greaterThan(0));
        expect(StartupTasks.startFreshResyncOnly, isFalse);
        expect(prefsSvc.database.getStartFreshResyncOnly(), isFalse);
        expect(socketSvc.initCalls, 1);
        expect(fcmSvc.registerCalls, 1);
      },
    );

    test('startSetup handles zero-chat server cleanly and finishes setup', () async {
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) return _jsonBody(_serverInfoPayload());
        if (options.path.endsWith('/api/v1/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 0}});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      await setupSvc.startSetup(25, true, false, false, null);

      expect(syncSvc.fullSyncManager!.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(syncSvc.fullSyncManager!.progress.value, 1.0);
      expect(settingsSvc.settings.finishedSetup.value, isTrue);
    });

    test('server refusal (401/500) errors out without marking setup finished, and retry succeeds cleanly', () async {
      // Attempt 1: /server/info refuses with 401 -> fetchServerDetails throws before FullSyncManager starts
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody({'status': 401, 'error': {'message': 'Unauthorized'}}, statusCode: 401);
        }
        return _jsonBody({'status': 500}, statusCode: 500);
      };

      await expectLater(
        () => setupSvc.startSetup(25, true, false, false, null),
        throwsA(anything),
      );
      expect(syncSvc.fullSyncManager!.status.value, SyncStatus.IDLE);
      expect(settingsSvc.settings.finishedSetup.value, isFalse);
      expect(socketSvc.initCalls, 0);

      // Attempt 2: /server/info succeeds, /chat/count refuses with 401 -> FullSyncManager enters COMPLETED_ERROR
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody(_serverInfoPayload());
        }
        if (options.path.endsWith('/api/v1/chat/count')) {
          return _jsonBody({'status': 401, 'error': {'message': 'Unauthorized'}}, statusCode: 401);
        }
        return _jsonBody({'status': 500}, statusCode: 500);
      };

      await expectLater(
        () => setupSvc.startSetup(25, true, false, false, null),
        throwsA(anything),
      );

      final failedMgr = syncSvc.fullSyncManager!;
      expect(failedMgr.status.value, SyncStatus.COMPLETED_ERROR);
      expect(failedMgr.error, isNotNull);
      expect(settingsSvc.settings.finishedSetup.value, isFalse);
      expect(socketSvc.initCalls, 0);

      // Attempt 3: Retry with healthy server creates a fresh FullSyncManager and finishes setup
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) return _jsonBody(_serverInfoPayload());
        if (options.path.endsWith('/api/v1/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 0}});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      await setupSvc.startSetup(25, true, false, false, null);
      expect(identical(syncSvc.fullSyncManager, failedMgr), isFalse);
      expect(syncSvc.fullSyncManager!.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(syncSvc.fullSyncManager!.error, isNull);
      expect(settingsSvc.settings.finishedSetup.value, isTrue);
    });

    test('per-chat message fetch failure logs error but continues syncing remaining chats', () async {
      final now = DateTime.now().toUtc();
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) return _jsonBody(_serverInfoPayload());
        if (options.path.endsWith('/api/v1/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/api/v1/chat/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _apiChat(guid: 'iMessage;-;+15550001111', address: '+15550001111', lastMessageDate: now),
              _apiChat(guid: 'iMessage;-;+15550002222', address: '+15550002222', lastMessageDate: now),
            ],
          });
        }
        if (options.path.contains('+15550001111/message')) {
          return _jsonBody({'status': 500, 'error': {'message': 'Chat DB locked'}}, statusCode: 500);
        }
        if (options.path.contains('+15550002222/message')) {
          return _jsonBody({
            'status': 200,
            'data': [_apiMessage(guid: 'surviving-msg', text: 'Still synced!', dateCreated: now, address: '+15550002222')],
          });
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      await setupSvc.startSetup(25, true, false, false, null);

      final mgr = syncSvc.fullSyncManager!;
      expect(mgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(mgr.chatsSynced, 1);
      expect(mgr.output.any((e) => e.level == LogLevel.ERROR && e.message.contains('Failed to sync chat messages')), isTrue);
      expect((await MessageRepo.findByGuid('surviving-msg'))?.text, 'Still synced!');
    });

    test('FullSyncManager.start() deduplicates re-entrant calls and stop() aborts mid-sync with COMPLETED_ERROR', () async {
      final now = DateTime.now().toUtc();
      final firstChatStarted = Completer<void>();
      final firstChatGate = Completer<void>();
      var chatCountCalls = 0;
      var secondChatFetched = false;

      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/chat/count')) {
          chatCountCalls++;
          return _jsonBody({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/api/v1/chat/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _apiChat(guid: 'iMessage;-;+15551000001', address: '+15551000001', lastMessageDate: now),
              _apiChat(guid: 'iMessage;-;+15551000002', address: '+15551000002', lastMessageDate: now),
            ],
          });
        }
        if (options.path.contains('+15551000001/message')) {
          if (!firstChatStarted.isCompleted) firstChatStarted.complete();
          await firstChatGate.future;
          return _jsonBody({
            'status': 200,
            'data': [_apiMessage(guid: 'abort-m1', text: 'First', dateCreated: now)],
          });
        }
        if (options.path.contains('+15551000002/message')) {
          secondChatFetched = true;
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      syncSvc.initFullSync();
      final mgr = syncSvc.fullSyncManager!;

      // Calling start() twice concurrently returns the same completer future and only queries /chat/count once.
      final run1 = mgr.start();
      final run2 = mgr.start();
      await firstChatStarted.future;
      expect(chatCountCalls, 1);
      expect(mgr.status.value, SyncStatus.IN_PROGRESS);

      // Request mid-sync abort via stop(); release the blocked chat so the loop observes STOPPING.
      final stopFuture = mgr.stop();
      expect(mgr.status.value, SyncStatus.STOPPING);
      firstChatGate.complete();
      await Future.wait([run1, run2, stopFuture]);

      expect(secondChatFetched, isFalse);
      expect(mgr.status.value, SyncStatus.COMPLETED_ERROR);
      expect(mgr.error, 'Full Sync was force stopped');
    });
  });

  // ===========================================================================
  // PART 2: LifecycleService & App Resume / Background / Cooldown Coordination
  // ===========================================================================
  group('LifecycleService state transitions, flags & coordination', () {
    late Directory tempDir;
    late SharedPreferencesService prefsSvc;
    late SettingsService settingsSvc;
    late HttpService httpSvc;
    late _FakeGlobalIsolate fakeGlobalIsolate;
    late _FakeIncrementalSyncIsolate fakeSyncIsolate;
    late _RecordingSocketService socketSvc;
    late _FakeTypingIndicatorService typingSvc;
    late _RecordingMethodChannelService methodChannelSvc;
    late _FakeIntentsService intentsSvc;
    late _FakeAppUpdateService updateSvc;
    late _FakeContactServiceV2 contactSvc;
    late CacheService cacheSvc;
    late _RecordingClearableCache fakeImageCache;
    late _RecordingClearableCache fakeEngineCache;
    late HandleService handleSvc;
    late ChatsService chatsSvc;
    late _RecordingSyncService recordingSyncSvc;
    late LifecycleService lifecycleSvc;

    void setAppLifecycleState(AppLifecycleState state) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_lifecycle_svc_test_');
      await GetIt.I.reset();
      Get.reset();
      NativePortRegistry.removePort('bg_isolate');

      // Reset binding lifecycle state to resumed before registering observer.
      setAppLifecycleState(AppLifecycleState.resumed);
      setCapabilitiesForTesting(PlatformCapabilities.android());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.settings.serverAddress.value = 'https://lifecycle.bluebubbles.local';
      settingsSvc.settings.localhostPort.value = null;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);

      await Database.init(testOverride: AppDatabase.inMemory());

      httpSvc = HttpService();
      await httpSvc.init();
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      fakeGlobalIsolate = _FakeGlobalIsolate();
      GetIt.I.registerSingleton<GlobalIsolate>(fakeGlobalIsolate);

      fakeSyncIsolate = _FakeIncrementalSyncIsolate();
      GetIt.I.registerSingleton<IncrementalSyncIsolate>(fakeSyncIsolate);

      socketSvc = _RecordingSocketService();
      GetIt.I.registerSingleton<SocketService>(socketSvc);

      typingSvc = _FakeTypingIndicatorService();
      GetIt.I.registerSingleton<TypingIndicatorService>(typingSvc);

      methodChannelSvc = _RecordingMethodChannelService();
      GetIt.I.registerSingletonAsync<MethodChannelService>(() async => methodChannelSvc);

      intentsSvc = _FakeIntentsService();
      GetIt.I.registerSingleton<IntentsService>(intentsSvc);

      updateSvc = _FakeAppUpdateService();
      GetIt.I.registerSingleton<AppUpdateService>(updateSvc);

      contactSvc = _FakeContactServiceV2();
      GetIt.I.registerSingletonAsync<ContactServiceV2>(() async => contactSvc);

      cacheSvc = CacheService();
      fakeImageCache = _RecordingClearableCache('images');
      fakeEngineCache = _RecordingClearableCache('engine');
      cacheSvc.registerAll([fakeImageCache, fakeEngineCache]);
      GetIt.I.registerSingleton<CacheService>(cacheSvc);

      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      chatsSvc = ChatsService();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);
      await chatsSvc.init(force: true);

      recordingSyncSvc = _RecordingSyncService();
      GetIt.I.registerSingleton<SyncService>(recordingSyncSvc);

      lifecycleSvc = LifecycleService();
      GetIt.I.registerSingletonAsync<LifecycleService>(() async => lifecycleSvc);
      await GetIt.I.allReady();
    });

    tearDown(() async {
      WidgetsBinding.instance.removeObserver(lifecycleSvc);
      NativePortRegistry.removePort('bg_isolate');
      setAppLifecycleState(AppLifecycleState.resumed);
      chatsSvc.close();
      handleSvc.close();
      await Database.close();
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('isAlive vs isForeground flags behave accurately across Android, headless, Desktop, and Web', () async {
      // Android foreground
      await lifecycleSvc.init();
      expect(lifecycleSvc.isAlive, isTrue);
      expect(lifecycleSvc.isForeground, isTrue);

      // Register stale bg_isolate port and move binding to paused WITHOUT going through close():
      // isAlive stays true (port marker), while isForeground accurately reports false!
      WidgetsBinding.instance.removeObserver(lifecycleSvc);
      lifecycleSvc.createFakePort();
      setAppLifecycleState(AppLifecycleState.paused);
      expect(NativePortRegistry.hasPort('bg_isolate'), isTrue);
      expect(lifecycleSvc.isAlive, isTrue);
      expect(lifecycleSvc.isForeground, isFalse);

      NativePortRegistry.removePort('bg_isolate');
      expect(lifecycleSvc.isAlive, isFalse);
      expect(lifecycleSvc.isForeground, isFalse);

      // Headless mode: never attaches observer, ignores lifecycle & memory pressure, isForeground always false
      final headlessSvc = LifecycleService();
      await headlessSvc.init(headless: true);
      expect(headlessSvc.headless, isTrue);
      expect(headlessSvc.isForeground, isFalse);
      expect(headlessSvc.isAlive, isFalse);
      headlessSvc.createFakePort();
      expect(headlessSvc.isAlive, isTrue);
      expect(headlessSvc.isForeground, isFalse);

      headlessSvc.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(headlessSvc.statesSinceLastResume, isEmpty);
      headlessSvc.didHaveMemoryPressure();
      expect(fakeImageCache.clearCalls, 0);

      // Desktop follows windowFocused
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      lifecycleSvc.windowFocused = true;
      expect(lifecycleSvc.isAlive, isTrue);
      expect(lifecycleSvc.isForeground, isTrue);
      lifecycleSvc.windowFocused = false;
      expect(lifecycleSvc.isAlive, isFalse);
      expect(lifecycleSvc.isForeground, isFalse);

      // Web follows !isWebDocumentHidden (false in stub)
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(lifecycleSvc.isAlive, isTrue);
      expect(lifecycleSvc.isForeground, isTrue);
    });

    test('tracks statesSinceLastResume, distinguishes paused/detached vs hidden overlays, and gates Android incremental sync', () async {
      await lifecycleSvc.init();

      // 1. inactive is recorded in wasHidden but does NOT disconnect socket, purge caches, or trigger close()
      setAppLifecycleState(AppLifecycleState.inactive);
      await Future<void>.delayed(Duration.zero);
      expect(lifecycleSvc.wasHidden, isTrue);
      expect(lifecycleSvc.wasPaused, isFalse);
      expect(lifecycleSvc.wasBackgrounded, isFalse);
      expect(socketSvc.disconnectCalls, 0);
      expect(fakeGlobalIsolate.drainCalls, 0);

      // 2. paused -> backgrounded, disconnects socket, drains GlobalIsolate, removes bg_isolate port, purges caches
      lifecycleSvc.createFakePort();
      expect(NativePortRegistry.hasPort('bg_isolate'), isTrue);
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(lifecycleSvc.wasPaused, isTrue);
      expect(lifecycleSvc.wasBackgrounded, isTrue);
      expect(NativePortRegistry.hasPort('bg_isolate'), isFalse);
      expect(typingSvc.stopAllCalls, 1);
      expect(socketSvc.disconnectCalls, 1);
      expect(fakeGlobalIsolate.drainCalls, 1);
      expect(fakeImageCache.trimCalls, 1); // light policy trims images
      expect(fakeEngineCache.clearCalls, 1); // light policy clears engine

      // 3. resumed after paused -> cancels drain, resumes & restarts socket, restores bg_isolate port, triggers incremental sync
      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(lifecycleSvc.hasResumed, isTrue);
      expect(lifecycleSvc.wasBackgrounded, isTrue);
      expect(fakeGlobalIsolate.cancelDrainCalls, 1);
      expect(socketSvc.resumeConnectionCalls, 1);
      expect(socketSvc.restartSocketCalls, 1);
      expect(NativePortRegistry.hasPort('bg_isolate'), isTrue);
      expect(recordingSyncSvc.incrementalCalls, hasLength(1));
      expect(recordingSyncSvc.incrementalCalls.single.useGlobalIsolate, isTrue);
      expect(contactSvc.pendingSyncCalls, 1);
      expect(contactSvc.permissionRefreshCalls, 1);
      expect(updateSvc.checkCalls, 1);

      // 4. hidden (in-app overlay like share sheet / file picker) -> NOT backgrounded:
      // keeps bg_isolate, socket, GlobalIsolate, and caches intact; resuming does NOT trigger incremental sync!
      setAppLifecycleState(AppLifecycleState.hidden);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(NativePortRegistry.hasPort('bg_isolate'), isTrue);
      expect(socketSvc.disconnectCalls, 1); // unchanged
      expect(fakeGlobalIsolate.drainCalls, 1); // unchanged
      expect(fakeEngineCache.clearCalls, 1); // unchanged

      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // statesSinceLastResume trimmed up to previous resumed -> [hidden, resumed] -> wasBackgrounded == false!
      expect(lifecycleSvc.statesSinceLastResume, [AppLifecycleState.hidden, AppLifecycleState.resumed]);
      expect(lifecycleSvc.wasBackgrounded, isFalse);
      expect(lifecycleSvc.wasPaused, isFalse);
      expect(recordingSyncSvc.incrementalCalls, hasLength(1)); // NO extra incremental sync!
    });

    test('close() survives stopAllTyping() failure and aborts teardown on rapid paused -> resumed bounce', () async {
      await lifecycleSvc.init();

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15558881111', latestMessageDate: DateTime.utc(2026)));
      await chatsSvc.addChat(chat, immediate: true);
      chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);
      expect(chatsSvc.isChatActive(chat.guid), isTrue);

      // 1. Failing stopAllTyping() must NOT abort socket disconnect, cache purge, or isolate drain
      lifecycleSvc.createFakePort();
      typingSvc.onStopAll = () async => throw Exception('Network offline');
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(NativePortRegistry.hasPort('bg_isolate'), isFalse);
      expect(chatsSvc.isChatActive(chat.guid), isFalse);
      expect(socketSvc.disconnectCalls, 1);
      expect(fakeGlobalIsolate.drainCalls, 1);
      expect(fakeEngineCache.clearCalls, 1);

      // Resume to restore active chat
      typingSvc.onStopAll = null;
      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chatsSvc.isChatActive(chat.guid), isTrue);

      // 2. Rapid bounce: stopAllTyping() hangs while user immediately returns to resumed
      final typingGate = Completer<void>();
      typingSvc.onStopAll = () => typingGate.future;

      setAppLifecycleState(AppLifecycleState.paused);
      // Immediately bounce back to resumed before stopAllTyping() resolves
      setAppLifecycleState(AppLifecycleState.resumed);
      typingGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Teardown bailed out because currentState was already resumed!
      expect(socketSvc.disconnectCalls, 1); // NOT incremented
      expect(fakeGlobalIsolate.drainCalls, 1); // NOT incremented
      expect(fakeEngineCache.clearCalls, 1); // NOT incremented
      expect(chatsSvc.isChatActive(chat.guid), isTrue);
    });

    test('handles Android foreground service toggle, memory pressure, and bubble lifecycle', () async {
      settingsSvc.settings.keepAppAlive.value = true;
      await lifecycleSvc.init();
      await Future<void>.delayed(Duration.zero);
      expect(methodChannelSvc.invokedMethods, contains('stop-foreground-service'));
      methodChannelSvc.invokedMethods.clear();

      // inactive / hidden are ignored by handleForegroundService
      await lifecycleSvc.handleForegroundService(AppLifecycleState.inactive);
      await lifecycleSvc.handleForegroundService(AppLifecycleState.hidden);
      expect(methodChannelSvc.invokedMethods, isEmpty);

      // paused & detached start foreground service
      await lifecycleSvc.handleForegroundService(AppLifecycleState.paused);
      await lifecycleSvc.handleForegroundService(AppLifecycleState.detached);
      expect(methodChannelSvc.invokedMethods, ['start-foreground-service', 'start-foreground-service']);

      // keepAppAlive == false -> no-op
      methodChannelSvc.invokedMethods.clear();
      settingsSvc.settings.keepAppAlive.value = false;
      await lifecycleSvc.handleForegroundService(AppLifecycleState.paused);
      expect(methodChannelSvc.invokedMethods, isEmpty);

      // didHaveMemoryPressure triggers CacheSvc.onMemoryPressure (moderate policy clears both images & engine)
      lifecycleSvc.didHaveMemoryPressure();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeImageCache.clearCalls, 1);
      expect(fakeEngineCache.clearCalls, 1);

      // Bubble mode: paused disconnects & purges caches without draining GlobalIsolate; detached leaves bubble chat
      lifecycleSvc.isBubble = true;
      lifecycleSvc.createFakePort();
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(socketSvc.disconnectCalls, 1);
      expect(fakeGlobalIsolate.drainCalls, 0);
      expect(NativePortRegistry.hasPort('bg_isolate'), isTrue); // bubble does not remove main bg_isolate marker
      expect(fakeImageCache.trimCalls, 1);

      // Bubble hidden disconnects socket without purging caches
      setAppLifecycleState(AppLifecycleState.hidden);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(socketSvc.disconnectCalls, 2);
      expect(fakeImageCache.trimCalls, 1); // unchanged

      // Bubble detached calls leaveBubbleChat
      setAppLifecycleState(AppLifecycleState.detached);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(intentsSvc.leaveBubbleCalls, 1);

      // Bubble resume does NOT create bg_isolate fake port
      NativePortRegistry.removePort('bg_isolate');
      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(NativePortRegistry.hasPort('bg_isolate'), isFalse);
    });

    test('Desktop preserves wasActiveAliveBefore, updates windowFocused, and checks socket connection on resume', () async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      await lifecycleSvc.init();

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;desktop-chat', latestMessageDate: DateTime.utc(2026)));
      await chatsSvc.addChat(chat, immediate: true);
      chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);

      // Case 1: active chat was alive before pause -> restored on resume
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lifecycleSvc.windowFocused, isFalse);
      expect(lifecycleSvc.wasActiveAliveBefore, isTrue);
      expect(chatsSvc.isChatActive(chat.guid), isFalse);
      // Desktop does NOT disconnect socket or drain isolate on pause
      expect(socketSvc.disconnectCalls, 0);
      expect(fakeGlobalIsolate.drainCalls, 0);

      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lifecycleSvc.windowFocused, isTrue);
      expect(chatsSvc.isChatActive(chat.guid), isTrue);
      expect(socketSvc.checkConnectionCalls, 1);
      expect(socketSvc.restartSocketCalls, 0);
      expect(recordingSyncSvc.incrementalCalls, hasLength(1));

      // Case 2: active chat was ALREADY dead before pause -> NOT resurrected on resume
      chatsSvc.setActiveToDead();
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lifecycleSvc.wasActiveAliveBefore, isFalse);

      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chatsSvc.isChatActive(chat.guid), isFalse);

      // Unfinished setup makes open() a no-op
      settingsSvc.settings.finishedSetup.value = false;
      lifecycleSvc.open();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(recordingSyncSvc.incrementalCalls, hasLength(2)); // unchanged from the 2 resumes above
    });

    test('real SyncService enforces 30s incremental sync cooldown on rapid resumes and resets cooldown on sync failure', () async {
      // Replace recordingSyncSvc with a real SyncService backed by our fake GlobalIsolate
      GetIt.I.unregister<SyncService>();
      final realSyncSvc = SyncService();
      GetIt.I.registerSingleton<SyncService>(realSyncSvc);

      var isolateSyncCalls = 0;
      var shouldFail = false;
      fakeGlobalIsolate.onSend = (type, input) async {
        if (type == IsolateRequestType.performIncrementalSync) {
          isolateSyncCalls++;
          if (shouldFail) throw Exception('Server unreachable');
          return <int>[];
        }
        return null;
      };

      await lifecycleSvc.init();

      // First background -> resume triggers incremental sync
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(isolateSyncCalls, 1);

      // Immediate second background -> resume within 30s cooldown is suppressed
      setAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      setAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(isolateSyncCalls, 1);

      // catchUp: true during cooldown schedules a pending timer; quiesceForDatabaseSwitch cancels it cleanly
      await realSyncSvc.startIncrementalSync(useGlobalIsolate: true, catchUp: true);
      expect(isolateSyncCalls, 1);
      await realSyncSvc.quiesceForDatabaseSwitch();

      // Fresh SyncService whose first sync fails must NOT consume the cooldown — immediate retry succeeds!
      GetIt.I.unregister<SyncService>();
      final retrySyncSvc = SyncService();
      GetIt.I.registerSingleton<SyncService>(retrySyncSvc);

      shouldFail = true;
      await retrySyncSvc.startIncrementalSync(useGlobalIsolate: true);
      expect(isolateSyncCalls, 2);

      shouldFail = false;
      await retrySyncSvc.startIncrementalSync(useGlobalIsolate: true);
      expect(isolateSyncCalls, 3);
    });
  });
}
