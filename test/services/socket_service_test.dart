import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;

import '../helpers/mock_bluebubbles_server.dart';

class _FakeConnectivityPlatform extends ConnectivityPlatform {
  final StreamController<List<ConnectivityResult>> controller =
      StreamController<List<ConnectivityResult>>.broadcast();
  List<ConnectivityResult> nextCheckResult = [ConnectivityResult.wifi];
  Object? checkError;
  int checkCalls = 0;

  void emit(List<ConnectivityResult> results) {
    if (!controller.isClosed) controller.add(results);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    checkCalls++;
    if (checkError != null) throw checkError!;
    return nextCheckResult;
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => controller.stream;

  Future<void> dispose() => controller.close();
}

class _SpySyncService extends SyncService {
  int incrementalSyncCalls = 0;
  final List<bool> catchUpArgs = [];

  @override
  Future<void> startIncrementalSync({bool useGlobalIsolate = false, bool catchUp = false}) async {
    incrementalSyncCalls++;
    catchUpArgs.add(catchUp);
  }
}

class _SpyFirebaseDatabaseService extends FirebaseDatabaseService {
  int fetchNewUrlCalls = 0;
  final List<bool> restartSocketArgs = [];
  Future<String?> Function(bool restartSocket)? onFetchNewUrl;

  @override
  Future<String?> fetchNewUrl({bool restartSocket = true}) async {
    fetchNewUrlCalls++;
    restartSocketArgs.add(restartSocket);
    if (onFetchNewUrl != null) return onFetchNewUrl!(restartSocket);
    return SettingsSvc.settings.serverAddress.value;
  }
}

class _SpyActionHandler extends ActionHandler {
  final List<({String event, Map<String, dynamic> data, String source})> events = [];

  @override
  Future<void> handleEvent(String event, Map<String, dynamic> data, String source, {bool useQueue = true}) async {
    events.add((event: event, data: data, source: source));
  }
}

class _SpyNotificationsService extends NotificationsService {
  final List<List<String>> aliasesRemoved = [];
  final List<({String? uuid, String caller, bool isAudio})> incomingFacetimes = [];
  final List<String> failedToSendChatGuids = [];

  @override
  Future<void> tryCreateNewMessageNotification(Message message, Chat chat) async {}

  @override
  Future<void> createNotification(Chat chat, Message message, {bool notify = true}) async {}

  @override
  Future<void> clearFailedToSend(int id) async {}

  @override
  Future<void> createAliasesRemovedNotification(List<String> aliases) async {
    aliasesRemoved.add(aliases);
  }

  @override
  Future<void> createIncomingFaceTimeNotification(
    String? callUuid,
    String caller,
    Uint8List? chatIcon,
    bool isAudio,
  ) async {
    incomingFacetimes.add((uuid: callUuid, caller: caller, isAudio: isAudio));
  }

  @override
  Future<void> createFailedToSend(Chat chat, {bool scheduled = false}) async {
    failedToSendChatGuids.add(chat.guid);
  }
}

class _CapturingLogger extends BaseLogger {
  final List<String> errors = [];
  final List<String> warnings = [];
  final List<String> infos = [];
  final List<String> debugs = [];

  @override
  void error(dynamic message, {Object? error, StackTrace? trace, String? tag}) {
    errors.add('$message ${error ?? ''}');
  }

  @override
  void warn(dynamic message, {Object? error, StackTrace? trace, String? tag}) {
    warnings.add('$message ${error ?? ''}');
  }

  @override
  void info(dynamic message, {Object? error, StackTrace? trace, String? tag}) {
    infos.add(message.toString());
  }

  @override
  void debug(dynamic message, {Object? error, StackTrace? trace, String? tag}) {
    debugs.add(message.toString());
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

/// Stops background engine.io connection attempts/reconnect timers on [s]
/// without triggering `disconnect` or setting `skipReconnect`.
void _silenceEngine(sio.Socket? s) {
  if (s == null) return;
  s.io.cleanup();
  s.io.engine?.close();
}

/// Mobile capability preset without `hasCustomCertificates` so `WebsocketAdapter`
/// does not invoke `WebSocket.connect` against Flutter test's mock HttpClient.
PlatformCapabilities _mobileCapabilitiesForSocketTest() => const PlatformCapabilities(
  isWeb: false,
  isDesktopOs: false,
  isMobileOs: true,
  isAndroid: true,
  isWindows: false,
  isLinux: false,
  isMacOS: false,
  hasWindowControls: false,
  hasSystemTray: false,
  hasDesktopAcrylic: false,
  hasLaunchAtStartup: false,
  hasLocalFileSystem: true,
  hasDownloadFolder: true,
  hasNativeMediaKit: false,
  hasFfmpeg: false,
  hasBackgroundIsolates: false,
  hasCustomCertificates: false,
  hasLocalNetworkScan: false,
  hasNativeContacts: false,
  hasFcmPush: true,
  hasLocalNotifications: false,
  hasWebNotifications: false,
  hasNativeShare: false,
  hasDragAndDrop: false,
  hasClipboardImages: false,
  hasBiometricLock: false,
  hasSmsAndMobilePermissions: false,
  hasNativeCameraScanner: false,
  prefersDesktopInteractions: false,
);

/// Desktop capability preset without `hasCustomCertificates` for SocketService tests.
PlatformCapabilities _desktopCapabilitiesForSocketTest({bool isLinux = false}) => PlatformCapabilities(
  isWeb: false,
  isDesktopOs: true,
  isMobileOs: false,
  isAndroid: false,
  isWindows: false,
  isLinux: isLinux,
  isMacOS: !isLinux,
  hasWindowControls: true,
  hasSystemTray: true,
  hasDesktopAcrylic: false,
  hasLaunchAtStartup: true,
  hasLocalFileSystem: true,
  hasDownloadFolder: true,
  hasNativeMediaKit: false,
  hasFfmpeg: false,
  hasBackgroundIsolates: false,
  hasCustomCertificates: false,
  hasLocalNetworkScan: false,
  hasNativeContacts: false,
  hasFcmPush: false,
  hasLocalNotifications: false,
  hasWebNotifications: false,
  hasNativeShare: false,
  hasDragAndDrop: false,
  hasClipboardImages: false,
  hasBiometricLock: false,
  hasSmsAndMobilePermissions: false,
  hasNativeCameraScanner: false,
  prefersDesktopInteractions: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ConnectivityPlatform originalConnectivity;
  late _FakeConnectivityPlatform fakeConnectivity;
  late FirebaseDatabaseService originalFdb;
  late _SpyFirebaseDatabaseService spyFdb;
  late _CapturingLogger logger;
  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HttpService httpSvc;
  late MockBlueBubblesServer mockServer;
  late _SpySyncService spySyncSvc;
  late _SpyNotificationsService spyNotifSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;
  late IncomingMessageHandler incomingHandler;
  late OutgoingMessageHandler outgoingHandler;
  late InProcessGlobalIsolate fakeIsolate;
  late SocketService socketSvc;

  const testServerUrl = 'https://bb-socket.test.local:1234';
  const testPassword = 'super-secret-password';
  const testChatGuid = 'any;-;person@example.com';

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    tempDir = await Directory.systemTemp.createTemp('bb_socket_svc_test_');

    originalConnectivity = ConnectivityPlatform.instance;
    fakeConnectivity = _FakeConnectivityPlatform();
    ConnectivityPlatform.instance = fakeConnectivity;

    // Default to web capabilities (no FCM push, no custom certs) so all socket
    // events including desktop/web-only group & facetime events are wired.
    setCapabilitiesForTesting(PlatformCapabilities.web());

    logger = _CapturingLogger();
    GetIt.I.registerSingleton<BaseLogger>(logger);

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);
    await prefsSvc.database.setServerV2MigrationsVersion(ServerV2Migrations.version);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.serverAddress.value = testServerUrl;
    settingsSvc.settings.guidAuthKey.value = testPassword;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    fakeIsolate = InProcessGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    httpSvc = HttpService();
    GetIt.I.registerSingleton<HttpService>(httpSvc);
    mockServer = MockBlueBubblesServer(expectedPassword: testPassword);
    mockServer.attachTo(httpSvc, serverAddress: testServerUrl, password: testPassword);
    final infoRes = await httpSvc.server.info();
    settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(
      Map<String, dynamic>.from(infoRes.data['data'] as Map),
    );
    mockServer.clearRequests();

    spySyncSvc = _SpySyncService();
    GetIt.I.registerSingleton<SyncService>(spySyncSvc);

    spyNotifSvc = _SpyNotificationsService();
    GetIt.I.registerSingletonAsync<NotificationsService>(() async => spyNotifSvc);
    await GetIt.I.isReady<NotificationsService>();

    incomingHandler = IncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(incomingHandler);

    outgoingHandler = OutgoingMessageHandler();
    GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingHandler);

    originalFdb = fdb;
    spyFdb = _SpyFirebaseDatabaseService();
    fdb = spyFdb;

    MessageHandlerSvc = Get.put(ActionHandler());

    socketSvc = SocketService();
    GetIt.I.registerSingleton<SocketService>(socketSvc);
  });

  tearDown(() async {
    socketSvc.closeSocket();
    socketSvc.disconnect();
    fdb = originalFdb;
    ConnectivityPlatform.instance = originalConnectivity;
    await fakeConnectivity.dispose();
    outgoingHandler.dispose();
    incomingHandler.dispose();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    fakeIsolate.close();
    Get.reset();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<Chat> seedChat({String guid = testChatGuid, String? displayName, int style = 45}) async {
    final handle = await HandleRepo.upsertHandle(
      Handle(originalROWID: 4, address: 'person@example.com', service: 'iMessage', country: 'US'),
    );
    final chat = await ChatRepo.upsertChat(
      Chat(
        guid: guid,
        chatIdentifier: 'person@example.com',
        displayName: displayName,
        style: style,
        handles: [handle],
        latestMessageDate: DateTime.utc(2026, 1, 1),
      ),
      syncHandles: true,
    );
    await ChatsSvc.init(force: true);
    final msgSvc = ensureMessagesSvc(guid);
    msgSvc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);
    return chat;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. State Machine & Validation
  // ═══════════════════════════════════════════════════════════════════════════

  group('SocketState state machine & startup validation', () {
    test('fails cleanly when server address is empty or uses an invalid URL scheme', () {
      settingsSvc.settings.serverAddress.value = '';
      socketSvc.startSocket();
      expect(socketSvc.socket, isNull);
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'Server address not configured');

      // Invalid scheme via originOverride exercises SocketService.startSocket()'s URL scheme guard
      // (disable finishedSetup so _noteConnectionFailure does not immediately clear originOverride & restart).
      settingsSvc.settings.finishedSetup.value = false;
      settingsSvc.settings.serverAddress.value = testServerUrl;
      httpSvc.originOverride = 'ftp://invalid.example.com';
      socketSvc.startSocket();
      expect(socketSvc.socket, isNull);
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'Invalid server URL format: ftp://invalid.example.com');
      httpSvc.originOverride = null;
      settingsSvc.settings.finishedSetup.value = true;

      // Non-http(s) serverAddress safely resolves to empty origin instead of throwing StateError.
      settingsSvc.settings.serverAddress.value = 'ftp://invalid.example.com';
      socketSvc.startSocket();
      expect(socketSvc.socket, isNull);
      expect(socketSvc.state.value, SocketState.error);
      settingsSvc.settings.serverAddress.value = testServerUrl;
    });

    test('drives full state machine through real socket & Manager event callbacks', () async {
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      expect(socketSvc.state.value, SocketState.connecting);
      expect(spySyncSvc.incrementalSyncCalls, 0);

      // connect -> connected + triggers NetworkTasks.onConnect() exactly once
      s.emitReserved('connect');
      expect(socketSvc.state.value, SocketState.connected);
      expect(spySyncSvc.incrementalSyncCalls, 1);

      // Duplicate connect while already connected must NOT re-trigger onConnect()
      s.emitReserved('connect');
      expect(spySyncSvc.incrementalSyncCalls, 1);

      // reconnect_attempt (on Manager) -> reconnecting
      s.io.emit('reconnect_attempt', 1);
      expect(socketSvc.state.value, SocketState.reconnecting);

      // reconnect (on Manager) -> connected + triggers onConnect() again
      s.io.emit('reconnect', 1);
      expect(socketSvc.state.value, SocketState.connected);
      expect(spySyncSvc.incrementalSyncCalls, 2);

      // disconnect -> disconnected
      s.emitReserved('disconnect', 'transport close');
      expect(socketSvc.state.value, SocketState.disconnected);

      // connect_error with sensitive password in URL -> error + masked lastError
      s.emitReserved(
        'connect_error',
        'WebSocketException: Connection to https://bb-socket.test.local:1234/socket.io/?guid=$testPassword&EIO=4 failed',
      );
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, isNot(contains(testPassword)));
      expect(socketSvc.lastError.value, contains('guid=***'));

      // reconnect_error (on Manager) -> error + updates lastError even while already in error state
      s.io.emit('reconnect_error', 'timeout');
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'timeout');

      // generic Manager error with null payload -> falls back to "Unknown error"
      s.io.emit('error', null);
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'Unknown error');

      // reconnect_failed (on Manager) -> logs warning without crashing
      s.io.emit('reconnect_failed', null);
      expect(logger.warnings.any((w) => w.contains('stopped reconnecting')), isTrue);
    });

    test('handleSocketException classifies DNS, refusal, timeout, unreachable, TLS, and generic errors', () {
      // DNS lookup with hostname extracted from message
      socketSvc.handleStatusUpdate(
        SocketState.error,
        const SocketException("Failed host lookup: 'my-mac.example.com' (OS Error: nodename nor servname)"),
      );
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'Failed to resolve hostname: my-mac.example.com');

      // DNS lookup without hostname in message falls back to configured host
      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Failed host lookup'));
      expect(socketSvc.lastError.value, 'Failed to resolve hostname: bb-socket.test.local');

      // DNS lookup with neither message host nor configured host falls back to 'unknown'
      settingsSvc.settings.serverAddress.value = '';
      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Failed host lookup'));
      expect(socketSvc.lastError.value, 'Failed to resolve hostname: unknown');
      settingsSvc.settings.serverAddress.value = testServerUrl;

      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Connection refused'));
      expect(socketSvc.lastError.value, 'Connection refused - server may be offline');

      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Connection timed out'));
      expect(socketSvc.lastError.value, 'Connection timed out');

      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Network is unreachable'));
      expect(socketSvc.lastError.value, 'Network is unreachable');

      socketSvc.handleStatusUpdate(
        SocketState.error,
        const SocketException('CERTIFICATE_VERIFY_FAILED: self signed certificate'),
      );
      expect(socketSvc.lastError.value, startsWith('SSL/TLS certificate error: '));

      socketSvc.handleStatusUpdate(SocketState.error, const SocketException('Broken pipe'));
      expect(socketSvc.lastError.value, 'Broken pipe');
    });

    test('throttles repeated identical error signatures, prunes past 32 distinct signatures, and resets on connect', () {
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);
      logger.errors.clear();

      // Same error emitted 5 times within throttle window logs only once
      for (var i = 0; i < 5; i++) {
        socketSvc.handleStatusUpdate(SocketState.error, 'repeated-boom');
      }
      expect(logger.errors.where((m) => m.contains('repeated-boom')), hasLength(1));

      // Distinct error signatures are NOT collapsed against each other, and >32 evicts LRU entries
      for (var i = 0; i < 40; i++) {
        socketSvc.handleStatusUpdate(SocketState.error, 'distinct-err-$i');
      }
      expect(logger.errors.where((m) => m.contains('distinct-err-')), hasLength(40));

      // 'repeated-boom' was evicted by LRU (>32 entries added since), so it logs fresh now
      socketSvc.handleStatusUpdate(SocketState.error, 'repeated-boom');
      expect(logger.errors.where((m) => m.contains('repeated-boom')), hasLength(2));

      // Connecting resets the error log so the next occurrence logs immediately
      socketSvc.handleStatusUpdate(SocketState.connected, null);
      socketSvc.handleStatusUpdate(SocketState.error, 'distinct-err-39');
      expect(logger.errors.where((m) => m.contains('distinct-err-39')), hasLength(2));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. Auth Failure Detection & Recovery
  // ═══════════════════════════════════════════════════════════════════════════

  group('Auth failure detection & recovery', () {
    test('io server disconnect + 401 ping flags authFailed, blocks onConnect, and clears when ping accepts', () async {
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      // Server rejects password with 401 on ping
      settingsSvc.settings.guidAuthKey.value = 'wrong-pw';
      s.emitReserved('disconnect', 'io server disconnect');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(socketSvc.authFailed.value, isTrue);
      expect(socketSvc.state.value, SocketState.error);
      expect(socketSvc.lastError.value, 'Incorrect password');

      // Restarting with the SAME rejected password keeps authFailed = true
      socketSvc.restartSocket();
      final s2 = socketSvc.socket!;
      _silenceEngine(s2);
      expect(socketSvc.authFailed.value, isTrue);

      // Connecting while authFailed still fails ping -> does NOT call NetworkTasks.onConnect()
      s2.emitReserved('connect');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(socketSvc.authFailed.value, isTrue);
      expect(spySyncSvc.incrementalSyncCalls, 0);

      // Server-side password is fixed (mock now accepts 'wrong-pw') -> reconnect clears authFailed & triggers sync
      mockServer.expectedPassword = 'wrong-pw';
      s2.emitReserved('disconnect', 'transport close');
      s2.emitReserved('connect');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(socketSvc.authFailed.value, isFalse);
      expect(spySyncSvc.incrementalSyncCalls, 1);
    });

    test('changing password locally clears authFailed on next startSocket and ignores stale 401 ping', () async {
      // Disable default auth short-circuit so pingGate captures the request and returns a delayed 401
      mockServer.enforceAuth = false;
      final pingGate = mockServer.gate('GET', '/api/v1/ping');
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      // Trigger _checkAuth() with old password, hold the ping, then change password before 401 arrives
      settingsSvc.settings.guidAuthKey.value = 'old-bad-pw';
      s.emitReserved('disconnect', 'io server disconnect');
      await pingGate.arrived;

      settingsSvc.settings.guidAuthKey.value = testPassword;
      pingGate.releaseWith(MockResponse.json({'status': 401, 'message': 'Unauthorized'}, statusCode: 401));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Stale 401 must NOT poison the new password
      expect(socketSvc.authFailed.value, isFalse);

      // Also verify that changing password after a real auth failure clears authFailed on startSocket()
      mockServer.enforceAuth = true;
      settingsSvc.settings.guidAuthKey.value = 'rejected-pw';
      s.emitReserved('disconnect', 'io server disconnect');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(socketSvc.authFailed.value, isTrue);

      settingsSvc.settings.guidAuthKey.value = testPassword;
      socketSvc.startSocket();
      _silenceEngine(socketSvc.socket);
      expect(socketSvc.authFailed.value, isFalse);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. Socket Event Routing & Platform Gating
  // ═══════════════════════════════════════════════════════════════════════════

  group('Socket event routing & platform gating', () {
    test('routes every registered event to MessageHandlerSvc or EventDispatcherSvc with exact payload', () async {
      final spyHandler = _SpyActionHandler();
      MessageHandlerSvc = spyHandler;

      final findMyEvents = <dynamic>[];
      final sub = EventDispatcherSvc.stream.listen((e) {
        if (e.type == 'new-findmy-location') findMyEvents.add(e.data);
      });
      addTearDown(sub.cancel);

      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      final directEvents = <String, Map<String, dynamic>>{
        'new-message': {'guid': 'M1'},
        'updated-message': {'guid': 'M1', 'dateDelivered': 123},
        'message-send-error': {'guid': 'M2', 'error': 4},
        'typing-indicator': {'guid': testChatGuid, 'display': true},
        'chat-read-status-changed': {'chatGuid': testChatGuid, 'read': true},
        'ft-call-status-changed': {'status_id': 6, 'uuid': 'call-1'},
        'imessage-aliases-removed': {
          'aliases': ['a@example.com'],
        },
        'group-name-change': {
          'chats': [
            {'guid': 'any;+;grp1'},
          ],
        },
        'participant-added': {
          'chats': [
            {'guid': 'any;+;grp1'},
          ],
        },
        'participant-removed': {
          'chats': [
            {'guid': 'any;+;grp1'},
          ],
        },
        'participant-left': {
          'chats': [
            {'guid': 'any;+;grp1'},
          ],
        },
      };

      for (final entry in directEvents.entries) {
        s.emitEvent([entry.key, entry.value]);
      }

      // incoming-facetime arrives as a JSON-encoded string and is decoded by SocketService
      s.emitEvent([
        'incoming-facetime',
        jsonEncode({'caller': '+15551234567'}),
      ]);

      // new-findmy-location bypasses ActionHandler and emits on EventDispatcherSvc
      final findMyPayload = {'handle': 'person@example.com', 'coordinates': [37.77, -122.42]};
      s.emitEvent(['new-findmy-location', findMyPayload]);
      await Future<void>.delayed(Duration.zero);

      expect(spyHandler.events, hasLength(directEvents.length + 1));
      for (final entry in directEvents.entries) {
        final match = spyHandler.events.where((e) => e.event == entry.key).toList();
        expect(match, hasLength(1), reason: 'Expected 1 routed call for ${entry.key}');
        expect(match.single.data, entry.value);
        expect(match.single.source, 'DartSocket');
      }

      final ftLegacy = spyHandler.events.singleWhere((e) => e.event == 'incoming-facetime');
      expect(ftLegacy.data, {'caller': '+15551234567'});
      expect(ftLegacy.source, 'DartSocket');

      expect(findMyEvents, [findMyPayload]);
      expect(spyHandler.events.where((e) => e.event == 'new-findmy-location'), isEmpty);
    });

    test('omits FCM-handled group & legacy FaceTime socket listeners when Capabilities.hasFcmPush is true', () {
      setCapabilitiesForTesting(_mobileCapabilitiesForSocketTest());
      final spyHandler = _SpyActionHandler();
      MessageHandlerSvc = spyHandler;

      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      // FCM-only events on Android must NOT be wired on the Dart socket
      s.emitEvent(['group-name-change', {'chats': []}]);
      s.emitEvent(['participant-added', {'chats': []}]);
      s.emitEvent(['participant-removed', {'chats': []}]);
      s.emitEvent(['participant-left', {'chats': []}]);
      s.emitEvent(['incoming-facetime', jsonEncode({'caller': '+1555'})]);
      expect(spyHandler.events, isEmpty);

      // Core live events MUST still be wired on Android
      s.emitEvent(['new-message', {'guid': 'M-AND'}]);
      s.emitEvent(['typing-indicator', {'guid': testChatGuid, 'display': true}]);
      s.emitEvent(['chat-read-status-changed', {'chatGuid': testChatGuid, 'read': true}]);
      expect(spyHandler.events.map((e) => e.event).toList(), [
        'new-message',
        'typing-indicator',
        'chat-read-status-changed',
      ]);
    });

    test('end-to-end socket events flow through real ActionHandler into Drift and ChatState', () async {
      await seedChat(guid: testChatGuid);
      const groupGuid = 'any;+;group-routing-1';
      await seedChat(guid: groupGuid, displayName: 'Before', style: 43);

      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      final t0 = DateTime.utc(2026, 3, 1, 10, 0).millisecondsSinceEpoch;

      // 1. new-message
      s.emitEvent([
        'new-message',
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SOCK-MSG-1',
          chatGuid: testChatGuid,
          text: 'Via DartSocket',
          isFromMe: false,
          dateCreatedMs: t0,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect((await MessageRepo.findByGuid('SOCK-MSG-1'))?.text, 'Via DartSocket');
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, 'SOCK-MSG-1');

      // 2. updated-message
      s.emitEvent([
        'updated-message',
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SOCK-MSG-1',
          chatGuid: testChatGuid,
          text: 'Via DartSocket',
          isFromMe: false,
          dateCreatedMs: t0,
          dateReadMs: t0 + 5000,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect((await MessageRepo.findByGuid('SOCK-MSG-1'))?.dateRead?.millisecondsSinceEpoch, t0 + 5000);

      // 3. message-send-error: ignored for ordinary messages, applied for Send Later messages
      s.emitEvent([
        'message-send-error',
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SOCK-MSG-1',
          chatGuid: testChatGuid,
          text: 'Via DartSocket',
          isFromMe: true,
          dateCreatedMs: t0,
          error: 4,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect((await MessageRepo.findByGuid('SOCK-MSG-1'))?.error, 0);

      // Insert a pending Send Later message, then refuse it via message-send-error
      s.emitEvent([
        'new-message',
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SOCK-SL-1',
          chatGuid: testChatGuid,
          text: 'Scheduled hello',
          isFromMe: true,
          dateCreatedMs: t0 + 60000,
          scheduleType: Message.sendLaterType,
          scheduleState: 1,
          tempGuid: 'temp-sl-sock',
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      s.emitEvent([
        'message-send-error',
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SOCK-SL-1',
          chatGuid: testChatGuid,
          text: 'Scheduled hello',
          isFromMe: true,
          dateCreatedMs: t0 + 60000,
          scheduleType: Message.sendLaterType,
          scheduleState: 1,
          error: 4,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final erroredSl = await MessageRepo.findByGuid('SOCK-SL-1');
      expect(erroredSl?.error, 4);
      expect(erroredSl?.errorMessage, isNotEmpty);

      // 4. typing-indicator
      s.emitEvent(['typing-indicator', {'guid': testChatGuid, 'display': true}]);
      expect(ChatsSvc.getChatState(testChatGuid)?.showTypingIndicator.value, isTrue);
      s.emitEvent(['typing-indicator', {'guid': testChatGuid, 'display': false}]);
      expect(ChatsSvc.getChatState(testChatGuid)?.showTypingIndicator.value, isFalse);

      // 5. chat-read-status-changed
      s.emitEvent(['chat-read-status-changed', {'chatGuid': testChatGuid, 'read': false}]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ChatsSvc.getChatState(testChatGuid)?.hasUnreadMessage.value, isTrue);
      s.emitEvent(['chat-read-status-changed', {'chatGuid': testChatGuid, 'read': true}]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ChatsSvc.getChatState(testChatGuid)?.hasUnreadMessage.value, isFalse);

      // 6. group-name-change / participant-added / participant-removed / participant-left
      var fetchCount = 0;
      mockServer.on('GET', '/api/v1/chat/$groupGuid', (_) {
        fetchCount++;
        final fixture = mockServer.loadFixture('chat_one');
        final data = (fixture['body'] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
        data['guid'] = groupGuid;
        data['style'] = 43;
        data['displayName'] = 'Updated #$fetchCount';
        return MockResponse.json(fixture['body']!);
      });

      for (final evt in ['group-name-change', 'participant-added', 'participant-removed', 'participant-left']) {
        s.emitEvent([
          evt,
          {
            'chats': [
              {'guid': groupGuid, 'style': 43},
            ],
          },
        ]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(fetchCount, 4);
      expect(ChatsSvc.getChatState(groupGuid)?.displayName.value, 'Updated #4');

      // 7. imessage-aliases-removed
      s.emitEvent([
        'imessage-aliases-removed',
        {
          'aliases': ['old@example.com', '+15550001111'],
        },
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(spyNotifSvc.aliasesRemoved, [
        ['old@example.com', '+15550001111'],
      ]);
    });

    test('unregistered socket events (group-icon-*, scheduled-message-*) are safe no-ops and do not crash', () async {
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      // SocketService does not currently register socket listeners for these
      // (group-icon-changed and scheduled-message-error are only handled on the Android
      // MethodChannel; group-icon-removed and scheduled-message-created/updated/deleted
      // have no Dart socket handlers). Emitting them must never throw.
      for (final evt in [
        'group-icon-changed',
        'group-icon-removed',
        'scheduled-message-created',
        'scheduled-message-updated',
        'scheduled-message-deleted',
        'scheduled-message-error',
      ]) {
        expect(() => s.emitEvent([evt, {'chatGuid': testChatGuid}]), returnsNormally);
        await expectLater(MessageHandlerSvc.handleEvent(evt, {'chatGuid': testChatGuid}, 'DartSocket'), completes);
      }
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 4. Malformed / Null Payloads
  // ═══════════════════════════════════════════════════════════════════════════

  group('Malformed & null payload resilience', () {
    test('ActionHandler.handleEvent safely ignores empty/malformed maps for standard events', () async {
      // Empty maps must not crash
      for (final evt in [
        'new-message',
        'updated-message',
        'message-send-error',
        'chat-read-status-changed',
        'typing-indicator',
        'ft-call-status-changed',
        'incoming-facetime',
      ]) {
        await expectLater(MessageHandlerSvc.handleEvent(evt, <String, dynamic>{}, 'DartSocket'), completes);
      }

      // Group/participant events wrap chat extraction in try/catch -> malformed payloads must not crash
      for (final evt in ['group-name-change', 'participant-added', 'participant-removed', 'participant-left']) {
        await expectLater(MessageHandlerSvc.handleEvent(evt, <String, dynamic>{}, 'DartSocket'), completes);
        await expectLater(MessageHandlerSvc.handleEvent(evt, {'chats': []}, 'DartSocket'), completes);
        await expectLater(MessageHandlerSvc.handleEvent(evt, {'chats': 'not-a-list'}, 'DartSocket'), completes);
      }

      // Unknown chatGuid or non-boolean read flag on chat-read-status-changed must not crash
      await expectLater(
        MessageHandlerSvc.handleEvent(
          'chat-read-status-changed',
          {'chatGuid': 'nonexistent', 'read': 'yes'},
          'DartSocket',
        ),
        completes,
      );

      // typing-indicator with null guid or non-bool display must not crash
      await expectLater(
        MessageHandlerSvc.handleEvent('typing-indicator', {'guid': null, 'display': 'truthy'}, 'DartSocket'),
        completes,
      );

      // new-findmy-location with null payload emits cleanly on EventDispatcher without crashing
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);
      expect(() => s.emitEvent(['new-findmy-location', null]), returnsNormally);
    });

    test('safely handles null, Map, and malformed JSON payloads on incoming-facetime without throwing', () {
      final spyHandler = _SpyActionHandler();
      MessageHandlerSvc = spyHandler;
      socketSvc.startSocket();
      final s = socketSvc.socket!;
      _silenceEngine(s);

      expect(() => s.emitEvent(['incoming-facetime', null]), returnsNormally);
      expect(() => s.emitEvent(['incoming-facetime', {'caller': '+1555'}]), returnsNormally);
      expect(() => s.emitEvent(['incoming-facetime', '{not valid json']), returnsNormally);
      expect(spyHandler.events.where((e) => e.event == 'incoming-facetime'), hasLength(1));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 5. Listener Cleanup, Teardown, Restart, FollowOrigin, Lifecycle
  // ═══════════════════════════════════════════════════════════════════════════

  group('Teardown, duplicate-listener guard, restart & lifecycle gating', () {
    test('startSocket() and closeSocket() unsubscribe ALL listeners on old Socket AND old Manager', () {
      final spyHandler = _SpyActionHandler();
      MessageHandlerSvc = spyHandler;

      socketSvc.startSocket();
      final firstSocket = socketSvc.socket!;
      _silenceEngine(firstSocket);

      // Restart creates a brand new Socket and must tear down every listener on the first
      socketSvc.restartSocket();
      final secondSocket = socketSvc.socket!;
      _silenceEngine(secondSocket);

      expect(identical(firstSocket, secondSocket), isFalse);

      // Emitting events on the OLD socket and OLD Manager must have ZERO effect
      firstSocket.emitEvent(['new-message', {'guid': 'GHOST-1'}]);
      firstSocket.emitReserved('connect');
      firstSocket.io.emit('reconnect', 1);
      firstSocket.io.emit('reconnect_error', 'ghost-err');
      firstSocket.io.emit('error', 'ghost-err');

      expect(spyHandler.events, isEmpty);
      expect(socketSvc.state.value, SocketState.connecting);
      expect(socketSvc.lastError.value, isEmpty);

      // Emitting on the NEW socket delivers exactly once (no duplicate listeners!)
      secondSocket.emitEvent(['new-message', {'guid': 'LIVE-1'}]);
      expect(spyHandler.events, hasLength(1));
      expect(spyHandler.events.single.data, {'guid': 'LIVE-1'});

      // closeSocket() clears reference, unsubscribes all listeners, sets disconnected, keeps connectionDesired=true
      socketSvc.closeSocket();
      expect(socketSvc.socket, isNull);
      expect(socketSvc.state.value, SocketState.disconnected);
      expect(socketSvc.connectionDesired, isTrue);

      secondSocket.emitEvent(['new-message', {'guid': 'AFTER-CLOSE'}]);
      secondSocket.io.emit('error', 'after-close-err');
      expect(spyHandler.events, hasLength(1));
      expect(socketSvc.state.value, SocketState.disconnected);
    });

    test('disconnect() blocks startSocket(), followOrigin(), and connectivity events until resumeConnection()', () {
      socketSvc.startSocket();
      final initialSocket = socketSvc.socket!;
      _silenceEngine(initialSocket);

      socketSvc.disconnect();
      expect(socketSvc.connectionDesired, isFalse);
      expect(socketSvc.state.value, SocketState.disconnected);

      // startSocket() while backgrounded must be a strict no-op
      socketSvc.startSocket();
      expect(identical(socketSvc.socket, initialSocket), isTrue);
      expect(socketSvc.state.value, SocketState.disconnected);

      // followOrigin() while backgrounded must be a strict no-op
      httpSvc.originOverride = 'http://192.168.1.50:1234';
      socketSvc.followOrigin();
      expect(identical(socketSvc.socket, initialSocket), isTrue);

      // Connectivity events while backgrounded are ignored
      fakeConnectivity.emit([ConnectivityResult.none]);
      fakeConnectivity.emit([ConnectivityResult.wifi]);
      expect(socketSvc.state.value, SocketState.disconnected);
      expect(identical(socketSvc.socket, initialSocket), isTrue);
    });

    test('followOrigin() rebuilds only when origin actually changed', () {
      // No-op when socket is null
      socketSvc.followOrigin();
      expect(socketSvc.socket, isNull);

      socketSvc.startSocket();
      final s1 = socketSvc.socket!;
      _silenceEngine(s1);

      // Same origin -> no-op
      socketSvc.followOrigin();
      expect(identical(socketSvc.socket, s1), isTrue);

      // Changed origin (e.g. LAN override discovered) -> rebuilds onto new origin
      httpSvc.originOverride = 'http://192.168.1.42:1234';
      socketSvc.followOrigin();
      final s2 = socketSvc.socket!;
      _silenceEngine(s2);

      expect(identical(s1, s2), isFalse);
      expect(s2.io.uri, 'http://192.168.1.42:1234');
    });

    test('forgetConnection() tears down socket and clears password and server address', () async {
      socketSvc.startSocket();
      _silenceEngine(socketSvc.socket);

      socketSvc.forgetConnection();
      await Future<void>.delayed(Duration.zero);
      expect(socketSvc.socket, isNull);
      expect(socketSvc.state.value, SocketState.disconnected);
      expect(settingsSvc.settings.guidAuthKey.value, isEmpty);
      expect(settingsSvc.settings.serverAddress.value, isEmpty);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 6. Connectivity, Heartbeat & URL Rediscovery (Deterministic FakeAsync)
  // ═══════════════════════════════════════════════════════════════════════════

  group('Connectivity, heartbeat & URL rediscovery', () {
    test('mobile connectivity loss closes socket & reports offline; regain reconnects; burst debounces', () {
      setCapabilitiesForTesting(_mobileCapabilitiesForSocketTest());

      fakeAsync((async) {
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);

        // Network lost on mobile -> closes socket and reports offline
        fakeConnectivity.emit([ConnectivityResult.none]);
        async.flushMicrotasks();
        expect(socketSvc.socket, isNull);
        expect(socketSvc.state.value, SocketState.error);
        expect(socketSvc.lastError.value, 'No network connection');

        // Calling startSocket() while still offline stays offline
        socketSvc.startSocket();
        expect(socketSvc.socket, isNull);
        expect(socketSvc.state.value, SocketState.error);

        // Network returns -> immediately starts a new socket
        fakeConnectivity.emit([ConnectivityResult.wifi]);
        async.flushMicrotasks();
        final s2 = socketSvc.socket!;
        _silenceEngine(s2);
        expect(socketSvc.state.value, SocketState.connecting);

        // Put socket in error state (waiting on backoff), then emit rapid connectivity burst
        s2.emitReserved('connect_error', 'transient');
        expect(socketSvc.state.value, SocketState.error);

        fakeConnectivity.emit([ConnectivityResult.mobile]);
        async.elapse(const Duration(seconds: 2));
        // Debounce not elapsed yet -> same socket
        expect(identical(socketSvc.socket, s2), isTrue);

        // Another event resets the 3s debounce window
        fakeConnectivity.emit([ConnectivityResult.wifi]);
        async.elapse(const Duration(seconds: 2));
        expect(identical(socketSvc.socket, s2), isTrue);

        // Full 3s after last burst event -> rebuilds socket once
        async.elapse(const Duration(seconds: 1));
        final s3 = socketSvc.socket!;
        _silenceEngine(s3);
        expect(identical(s2, s3), isFalse);
        expect(socketSvc.state.value, SocketState.connecting);
      });
    });

    test('desktop ignores ConnectivityResult.none; leaving wifi clears originOverride and rebuilds', () {
      setCapabilitiesForTesting(_desktopCapabilitiesForSocketTest());

      fakeAsync((async) {
        httpSvc.originOverride = 'http://192.168.1.77:1234';
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);
        expect(s1.io.uri, 'http://192.168.1.77:1234');

        // Desktop ignores ConnectivityResult.none (LAN servers can be reachable without internet)
        fakeConnectivity.emit([ConnectivityResult.none]);
        async.flushMicrotasks();
        expect(identical(socketSvc.socket, s1), isTrue);

        // Switching to cellular drops the LAN override and follows the remote origin
        fakeConnectivity.emit([ConnectivityResult.mobile]);
        async.flushMicrotasks();
        final s2 = socketSvc.socket!;
        _silenceEngine(s2);
        expect(httpSvc.originOverride, isNull);
        expect(identical(s1, s2), isFalse);
        expect(s2.io.uri, testServerUrl);
      });
    });

    test('heartbeat ack resets miss counter; 2 missed heartbeats clear originOverride and rebuild socket', () {
      fakeAsync((async) {
        httpSvc.originOverride = 'http://192.168.1.99:1234';
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);

        s1.emitReserved('connect');
        expect(socketSvc.state.value, SocketState.connected);

        // Advance 30s -> first heartbeat sent (get-fcm-client queued in sendBuffer with ack id '0')
        async.elapse(const Duration(seconds: 30));
        expect(s1.acks, isNotEmpty);
        final firstAckId = s1.acks.keys.first;
        // Simulate server ack arriving within 5s timeout
        s1.onack({'id': firstAckId, 'data': [{}]});
        async.elapse(const Duration(seconds: 5));
        // Socket must remain intact
        expect(identical(socketSvc.socket, s1), isTrue);
        expect(socketSvc.state.value, SocketState.connected);

        // Next heartbeat at +25s (total 60s): do NOT ack it!
        async.elapse(const Duration(seconds: 25));
        expect(s1.acks, isNotEmpty);
        // After 5s (miss #1 < limit 2): retries immediately without rebuilding
        async.elapse(const Duration(seconds: 5));
        expect(identical(socketSvc.socket, s1), isTrue);
        expect(socketSvc.state.value, SocketState.connected);

        // After another 5s (miss #2 == limit 2): clears originOverride and rebuilds socket!
        async.elapse(const Duration(seconds: 5));
        final s2 = socketSvc.socket!;
        _silenceEngine(s2);
        expect(identical(s1, s2), isFalse);
        expect(httpSvc.originOverride, isNull);
        expect(socketSvc.state.value, SocketState.connecting);
      });
    });

    test('URL rediscovery backs off, rebuilds on URL change or _socketGaveUp, and respects backgrounding', () {
      fakeAsync((async) {
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);

        // Failure arms initial 30s URL discovery timer
        s1.emitReserved('connect_error', 'offline');
        // Repeated errors must NOT re-arm or duplicate the timer
        s1.emitReserved('connect_error', 'offline');

        async.elapse(const Duration(seconds: 29));
        expect(spyFdb.fetchNewUrlCalls, 0);

        // At 30s: first discovery runs with restartSocket: false; URL unchanged & socket still retrying -> no rebuild
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(spyFdb.fetchNewUrlCalls, 1);
        expect(spyFdb.restartSocketArgs, [false]);
        expect(identical(socketSvc.socket, s1), isTrue);

        // Backoff doubled to 60s for attempt #2
        async.elapse(const Duration(seconds: 59));
        expect(spyFdb.fetchNewUrlCalls, 1);

        // Simulate server URL changed in Firebase on attempt #2 -> rebuilds socket onto new URL!
        spyFdb.onFetchNewUrl = (_) async {
          settingsSvc.settings.serverAddress.value = 'https://moved-server.test.local:5678';
          return 'https://moved-server.test.local:5678';
        };
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        final s2 = socketSvc.socket!;
        _silenceEngine(s2);
        expect(spyFdb.fetchNewUrlCalls, 2);
        expect(identical(s1, s2), isFalse);
        expect(s2.io.uri, 'https://moved-server.test.local:5678');

        // Connecting cancels any pending URL discovery timer: fail once to arm 30s timer, then connect at 10s
        s2.emitReserved('connect_error', 'brief-blip');
        async.elapse(const Duration(seconds: 10));
        s2.emitReserved('connect');
        // Advance 25s (past the 30s mark where the cancelled discovery would have fired, before 30s heartbeat timeout)
        async.elapse(const Duration(seconds: 25));
        expect(spyFdb.fetchNewUrlCalls, 2);

        // When socket.io gives up (skipReconnect = true) on disconnect, rediscovery rebuilds even if URL unchanged
        spyFdb.onFetchNewUrl = null;
        s2.io.skipReconnect = true;
        s2.emitReserved('disconnect', 'io server disconnect');
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        final s3 = socketSvc.socket!;
        _silenceEngine(s3);
        expect(spyFdb.fetchNewUrlCalls, 3);
        expect(identical(s2, s3), isFalse);
      });
    });

    test('connection failure with LAN originOverride immediately clears override and restarts without waiting 30s', () {
      httpSvc.originOverride = 'http://192.168.1.55:1234';
      socketSvc.startSocket();
      final s1 = socketSvc.socket!;
      _silenceEngine(s1);
      expect(s1.io.uri, 'http://192.168.1.55:1234');

      s1.emitReserved('connect_error', 'EHOSTUNREACH');
      final s2 = socketSvc.socket!;
      _silenceEngine(s2);

      expect(httpSvc.originOverride, isNull);
      expect(identical(s1, s2), isFalse);
      expect(s2.io.uri, testServerUrl);
      expect(spyFdb.fetchNewUrlCalls, 0);
    });

    test('resumeConnection() rebuilds socket after connectivity check and debounce', () {
      fakeAsync((async) {
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);

        socketSvc.disconnect();
        expect(socketSvc.connectionDesired, isFalse);
        expect(socketSvc.state.value, SocketState.disconnected);

        fakeConnectivity.nextCheckResult = [ConnectivityResult.wifi];
        socketSvc.resumeConnection();
        async.flushMicrotasks();
        expect(socketSvc.connectionDesired, isTrue);

        // After the 3s connectivity debounce, socket rebuilds cleanly
        async.elapse(const Duration(seconds: 3));
        final s2 = socketSvc.socket!;
        _silenceEngine(s2);
        expect(identical(s1, s2), isFalse);
        expect(socketSvc.state.value, SocketState.connecting);
      });
    });

    test('resumeConnection() reconnects even when checkConnectivity fails or returns none on desktop', () {
      setCapabilitiesForTesting(_desktopCapabilitiesForSocketTest(isLinux: true));

      fakeAsync((async) {
        socketSvc.startSocket();
        final s1 = socketSvc.socket!;
        _silenceEngine(s1);

        socketSvc.disconnect();
        expect(socketSvc.state.value, SocketState.disconnected);

        // Case 1: checkConnectivity throws (Linux without NetworkManager)
        fakeConnectivity.checkError = Exception('DBus NetworkManager unavailable');
        socketSvc.resumeConnection();
        async.elapse(const Duration(seconds: 1));
        final s2 = socketSvc.socket;
        expect(s2, isNotNull);
        expect(identical(s2, s1), isFalse);
        expect(socketSvc.state.value, SocketState.connecting);
        _silenceEngine(s2!);

        socketSvc.disconnect();
        expect(socketSvc.state.value, SocketState.disconnected);

        // Case 2: checkConnectivity returns [none] on desktop (LAN-only server)
        fakeConnectivity.checkError = null;
        fakeConnectivity.nextCheckResult = [ConnectivityResult.none];
        socketSvc.resumeConnection();
        async.elapse(const Duration(seconds: 1));
        final s3 = socketSvc.socket;
        expect(s3, isNotNull);
        expect(identical(s3, s2), isFalse);
        expect(socketSvc.state.value, SocketState.connecting);
        _silenceEngine(s3!);
      });
    });
  });
}
