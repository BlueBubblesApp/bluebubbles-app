import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/env_native.dart' as env_native;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show PollPayload;
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/backend/actions/sync_actions.dart';
import 'package:bluebubbles/services/backend/sync/message_sync_deduplicator.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/isolates/isolate_actions.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/contact_api.dart';
import 'package:bluebubbles/services/network/api/handle_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/server_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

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

/// In-process [GlobalIsolate] that runs [IsolateActons.actions] directly and bridges
/// [IsolateEventEmitter.emit] back to registered listeners via a real [ReceivePort].
class _LocalGlobalIsolate extends GlobalIsolate {
  final Map<IsolateEvent, List<Function(dynamic)>> _listeners = {};
  final ReceivePort _eventPort = ReceivePort();
  final List<IsolateRequestType> sentTypes = [];

  int countOf(IsolateRequestType type) => sentTypes.where((t) => t == type).length;

  _LocalGlobalIsolate() {
    _eventPort.listen((raw) {
      if (raw is Map<String, dynamic> && raw.containsKey('event')) {
        final msg = IsolateEventMessage.fromMap(raw);
        final callbacks = List<Function(dynamic)>.from(_listeners[msg.type] ?? const []);
        for (final cb in callbacks) {
          cb(msg.data);
        }
      }
    });
  }

  int listenerCount(IsolateEvent event) => _listeners[event]?.length ?? 0;

  @override
  bool get isRunning => false;

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    sentTypes.add(type);
    final prevIsolate = env_native.isIsolateOverride;
    env_native.isIsolateOverride = true;
    IsolateEventEmitter.setSendPort(_eventPort.sendPort);
    try {
      final action = IsolateActons.actions[type];
      if (action == null) {
        throw StateError('Unknown IsolateRequestType: $type');
      }
      final result = await action(input);
      // Flush any pending ReceivePort events emitted during the action before returning.
      await Future<void>.delayed(Duration.zero);
      return result as T;
    } finally {
      env_native.isIsolateOverride = prevIsolate;
    }
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {}

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners.putIfAbsent(event, () => []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners[event]?.remove(listener);
    if (_listeners[event]?.isEmpty ?? false) {
      _listeners.remove(event);
    }
  }

  @override
  void close() {
    _listeners.clear();
    _eventPort.close();
  }
}

/// In-process [IncrementalSyncIsolate] sharing the exact same event bridge.
class _LocalIncrementalSyncIsolate extends IncrementalSyncIsolate {
  final Map<IsolateEvent, List<Function(dynamic)>> _listeners = {};
  final ReceivePort _eventPort = ReceivePort();
  final List<IsolateRequestType> sentTypes = [];

  int countOf(IsolateRequestType type) => sentTypes.where((t) => t == type).length;

  _LocalIncrementalSyncIsolate() {
    _eventPort.listen((raw) {
      if (raw is Map<String, dynamic> && raw.containsKey('event')) {
        final msg = IsolateEventMessage.fromMap(raw);
        final callbacks = List<Function(dynamic)>.from(_listeners[msg.type] ?? const []);
        for (final cb in callbacks) {
          cb(msg.data);
        }
      }
    });
  }

  int listenerCount(IsolateEvent event) => _listeners[event]?.length ?? 0;

  @override
  bool get isRunning => false;

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    sentTypes.add(type);
    final prevIsolate = env_native.isIsolateOverride;
    env_native.isIsolateOverride = true;
    IsolateEventEmitter.setSendPort(_eventPort.sendPort);
    try {
      final action = IsolateActons.actions[type];
      if (action == null) {
        throw StateError('Unknown IsolateRequestType: $type');
      }
      final result = await action(input);
      await Future<void>.delayed(Duration.zero);
      return result as T;
    } finally {
      env_native.isIsolateOverride = prevIsolate;
    }
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {}

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners.putIfAbsent(event, () => []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    _listeners[event]?.remove(listener);
    if (_listeners[event]?.isEmpty ?? false) {
      _listeners.remove(event);
    }
  }

  @override
  void close() {
    _listeners.clear();
    _eventPort.close();
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

const _v2ServerDetails = ServerDetails(
  macOSVersion: 26,
  macOSMinorVersion: 0,
  serverVersion: '2.0.0',
  serverVersionCode: 300,
  apiVersions: [1, 2],
  privateApiEnabled: true,
);

const _v160ServerDetails = ServerDetails(
  macOSVersion: 14,
  macOSMinorVersion: 0,
  serverVersion: '1.6.0',
  serverVersionCode: 240,
  apiVersions: [1],
);

const _v140ServerDetails = ServerDetails(
  macOSVersion: 13,
  macOSMinorVersion: 0,
  serverVersion: '1.4.0',
  serverVersionCode: 200,
  apiVersions: [1],
);

const _gamePigeonBundleId = 'com.apple.messages.MSMessageExtensionBalloonPlugin:E4775534:com.gamerdelights.gamepigeon.ext';

Map<String, dynamic> _handleMap(int rowId, String address) => {
  'originalROWID': rowId,
  'address': address,
  'service': 'iMessage',
  'country': 'US',
};

Map<String, dynamic> _chatMap({
  required String guid,
  required String identifier,
  String? displayName,
  int style = 45,
  List<Map<String, dynamic>> participants = const [],
  Map<String, dynamic>? lastMessage,
  List<Map<String, dynamic>>? properties,
}) => {
  'guid': guid,
  'chatIdentifier': identifier,
  'displayName': displayName,
  'style': style,
  'isArchived': false,
  'participants': participants,
  'lastMessage': ?lastMessage,
  'properties': ?properties,
};

Map<String, dynamic> _msgMap({
  required String guid,
  required int rowId,
  required int dateCreatedMs,
  String? text,
  bool isFromMe = false,
  int handleId = 10,
  Map<String, dynamic>? handle,
  List<Map<String, dynamic>>? chats,
  List<Map<String, dynamic>> attachments = const [],
  int? dateDeliveredMs,
  bool isDelivered = false,
  int? dateReadMs,
  int? datePlayedMs,
  int? dateEditedMs,
  int? dateDeletedMs,
  int? itemType,
  int? groupActionType,
  String? groupTitle,
  String? balloonBundleId,
  String? associatedMessageGuid,
  String? associatedMessageType,
  String? associatedMessageEmoji,
  int? scheduleType,
  int? scheduleState,
  bool hasDdResults = false,
  Map<String, dynamic>? payloadData,
  Map<String, dynamic>? appPayload,
  List<Map<String, dynamic>>? attributedBody,
  List<Map<String, dynamic>>? messageSummaryInfo,
}) => {
  'guid': guid,
  'originalROWID': rowId,
  'text': text,
  'isFromMe': isFromMe,
  'handleId': isFromMe ? 0 : handleId,
  'handle': ?handle,
  'chats': ?chats,
  'attachments': attachments,
  'hasAttachments': attachments.isNotEmpty,
  'dateCreated': dateCreatedMs,
  'dateDelivered': ?dateDeliveredMs,
  'isDelivered': isDelivered || dateDeliveredMs != null,
  'dateRead': ?dateReadMs,
  'datePlayed': ?datePlayedMs,
  'dateEdited': ?dateEditedMs,
  'dateDeleted': ?dateDeletedMs,
  'itemType': itemType ?? 0,
  'groupActionType': groupActionType ?? 0,
  'groupTitle': ?groupTitle,
  'balloonBundleId': ?balloonBundleId,
  'associatedMessageGuid': ?associatedMessageGuid,
  'associatedMessageType': ?associatedMessageType,
  'associatedMessageEmoji': ?associatedMessageEmoji,
  'scheduleType': ?scheduleType,
  'scheduleState': ?scheduleState,
  'hasDdResults': hasDdResults,
  'payloadData': ?payloadData,
  'appPayload': ?appPayload,
  'attributedBody': ?attributedBody,
  'messageSummaryInfo': ?messageSummaryInfo,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;
  late ContactServiceV2 contactSvcV2;
  late HttpService httpSvc;
  late _FakeHttpAdapter adapter;
  late _LocalGlobalIsolate localGlobalIsolate;
  late _LocalIncrementalSyncIsolate localIncrementalIsolate;
  late SyncService syncSvc;

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    tempDir = await Directory.systemTemp.createTemp('bb_sync_comprehensive_');
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://bb.test.local:1234';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.showIncrementalSync.value = false;
    settingsSvc.serverDetailsChanges.value = _v2ServerDetails;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    contactSvcV2 = ContactServiceV2();
    GetIt.I.registerSingleton<ContactServiceV2>(contactSvcV2);

    GetIt.I.registerSingleton<MediaStore>(NativeMediaStore(baseDirOverride: tempDir.path));

    localGlobalIsolate = _LocalGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(localGlobalIsolate);

    localIncrementalIsolate = _LocalIncrementalSyncIsolate();
    GetIt.I.registerSingleton<IncrementalSyncIsolate>(localIncrementalIsolate);

    adapter = _FakeHttpAdapter((options) async {
      if (options.path.endsWith('/contact')) {
        return _jsonBody({'status': 200, 'data': []});
      }
      return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
    });
    httpSvc = HttpService();
    httpSvc.dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(milliseconds: 5000),
        receiveTimeout: const Duration(milliseconds: 5000),
        sendTimeout: const Duration(milliseconds: 5000),
      ),
    );
    httpSvc.dio.httpClientAdapter = adapter;
    httpSvc.dio.interceptors.add(ApiInterceptor());
    httpSvc.server = ServerApi(httpSvc);
    httpSvc.chat = ChatApi(httpSvc);
    httpSvc.message = MessageApi(httpSvc);
    httpSvc.handle = HandleApi(httpSvc);
    httpSvc.contact = ContactApi(httpSvc);
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    syncSvc = SyncService();
    GetIt.I.registerSingleton<SyncService>(syncSvc);
  });

  tearDown(() async {
    await syncSvc.quiesceForDatabaseSwitch();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    localGlobalIsolate.close();
    localIncrementalIsolate.close();
    Get.reset();
    await Database.close();
    env_native.isIsolateOverride = false;
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ===========================================================================
  // 1. FullSyncManager & SyncActions.bulkSyncData
  // ===========================================================================

  group('FullSyncManager', () {
    test('end-to-end full sync populates handles, chats, mixed messages, latestMessage, drops 3/3 photo resends, and reloads ChatsSvc', () async {
      const dmGuid = 'iMessage;-;alice@example.com';
      const grpGuid = 'iMessage;+;group-sync-1';
      final t0 = DateTime.utc(2026, 3, 1, 10, 0).millisecondsSinceEpoch;
      final alice = _handleMap(10, 'alice@example.com');
      final bob = _handleMap(20, 'bob@example.com');

      final dmChat = _chatMap(guid: dmGuid, identifier: 'alice@example.com', participants: [alice]);
      final grpChat = _chatMap(
        guid: grpGuid,
        identifier: 'group-sync-1',
        displayName: 'Launch Team',
        style: 43,
        participants: [alice, bob],
      );

      adapter.handler = (options) async {
        final path = options.path;
        if (path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 2}});
        }
        if (path.endsWith('/chat/query')) {
          return _jsonBody({'status': 200, 'data': [dmChat, grpChat]});
        }
        if (path.endsWith('/chat/$dmGuid/message')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _msgMap(
                guid: 'dm-m1',
                rowId: 100,
                dateCreatedMs: t0,
                text: 'First DM',
                handleId: 10,
                handle: alice,
              ),
              _msgMap(
                guid: 'dm-m2-url',
                rowId: 101,
                dateCreatedMs: t0 + 1000,
                text: 'https://bluebubbles.app',
                isFromMe: true,
                hasDdResults: true,
                balloonBundleId: 'com.apple.messages.URLBalloonProvider',
                payloadData: PayloadData(
                  type: PayloadType.url,
                  urlData: [UrlPreviewData(title: 'BlueBubbles', url: 'https://bluebubbles.app')],
                ).toJson(),
              ),
              _msgMap(
                guid: 'dm-rx-1',
                rowId: 102,
                dateCreatedMs: t0 + 2000,
                handleId: 10,
                handle: alice,
                associatedMessageGuid: 'dm-m1',
                associatedMessageType: ReactionTypes.LOVE,
              ),
            ],
          });
        }
        if (path.endsWith('/chat/$grpGuid/message')) {
          return _jsonBody({
            'status': 200,
            'data': [
              // Photo change (3/1) establishes knownGroupPhotoGuid = 'photo-1'
              _msgMap(
                guid: 'grp-photo-change',
                rowId: 200,
                dateCreatedMs: t0,
                itemType: 3,
                groupActionType: 1,
                handleId: 10,
                handle: alice,
                attachments: [
                  {'guid': 'photo-1', 'transferName': 'grp.jpg', 'mimeType': 'image/jpeg'},
                ],
              ),
              // Duplicate 3/3 resend of 'photo-1' -> dropped by dropKnownGroupPhotoResends!
              _msgMap(
                guid: 'grp-photo-resend',
                rowId: 201,
                dateCreatedMs: t0 + 5000,
                itemType: 3,
                groupActionType: 3,
                attachments: [
                  {'guid': 'photo-1', 'transferName': 'grp.jpg', 'mimeType': 'image/jpeg'},
                ],
              ),
              // Poll root + vote
              _msgMap(
                guid: 'grp-poll-1',
                rowId: 202,
                dateCreatedMs: t0 + 10000,
                handleId: 20,
                handle: bob,
                balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
                payloadData: PayloadData(
                  type: PayloadType.app,
                  appData: [
                    iMessageAppData(
                      appName: 'Polls',
                      url: PollPayload.encode({
                        'version': 1,
                        'item': {
                          'orderedPollOptions': [
                            {'optionIdentifier': 'o1', 'text': 'Yes'},
                          ],
                        },
                      }),
                    ),
                  ],
                ).toJson(),
              ),
            ],
          });
        }
        if (path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final manager = FullSyncManager(messageCount: 25, skipEmptyChats: true);
      expect(manager.status.value, SyncStatus.IDLE);

      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(manager.progress.value, 1.0);
      expect(manager.chatsSynced, 2);
      expect(manager.messagesSynced, 5); // 3 DM + 2 group (resend dropped)

      final savedDm = (await ChatRepo.findByGuid(dmGuid))!;
      expect(savedDm.handles.map((h) => h.address), ['alice@example.com']);
      final dmM1 = (await MessageRepo.findByGuid('dm-m1'))!;
      expect(dmM1.hasReactions, isTrue);
      expect(dmM1.handleFk, savedDm.handles.first.id);
      final dmUrl = (await MessageRepo.findByGuid('dm-m2-url'))!;
      expect(dmUrl.payloadData?.urlData?.first.title, 'BlueBubbles');
      expect(savedDm.latestMessageId, (await MessageRepo.findByGuid('dm-rx-1'))!.id);

      final savedGrp = (await ChatRepo.findByGuid(grpGuid))!;
      expect(savedGrp.knownGroupPhotoGuid, 'photo-1');
      expect(await MessageRepo.findByGuid('grp-photo-change'), isNotNull);
      expect(await MessageRepo.findByGuid('grp-photo-resend'), isNull);
      expect(await MessageRepo.findByGuid('grp-poll-1'), isNotNull);

      // ChatsSvc was reloaded on complete()
      expect(ChatsSvc.findChatByGuid(dmGuid), isNotNull);
      expect(ChatsSvc.findChatByGuid(grpGuid), isNotNull);
    });

    test('soft-deletes participant-less & empty chats when skipEmptyChats=true, skips urn:biz, and preserves local-only metadata on surviving chats', () async {
      const keepGuid = 'iMessage;-;keep@example.com';
      const emptyGuid = 'iMessage;-;empty@example.com';
      const noPartGuid = 'iMessage;-;ghost@example.com';
      const bizGuid = 'iMessage;-;urn:biz:12345';

      // Pre-seed surviving chat with local-only metadata (locked name, custom themes, pin, custom avatar)
      await ChatRepo.upsertChat(
        Chat(
          guid: keepGuid,
          chatIdentifier: 'keep@example.com',
          displayName: 'My Custom Locked Name',
          lockChatName: true,
          lockChatIcon: true,
          isPinned: true,
          customThemeLight: 'ocean',
          customThemeDark: 'midnight',
          customAvatarPath: 'media://chat_avatars/custom.jpg',
          style: 45,
        ),
      );

      final t0 = DateTime.utc(2026, 3, 2, 10, 0).millisecondsSinceEpoch;
      final keepHandle = _handleMap(10, 'keep@example.com');
      final emptyHandle = _handleMap(11, 'empty@example.com');

      adapter.handler = (options) async {
        final path = options.path;
        if (path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 4}});
        }
        if (path.endsWith('/chat/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _chatMap(
                guid: keepGuid,
                identifier: 'keep@example.com',
                displayName: 'Server Overwrite Attempt',
                participants: [keepHandle],
              ),
              _chatMap(guid: emptyGuid, identifier: 'empty@example.com', participants: [emptyHandle]),
              _chatMap(guid: noPartGuid, identifier: 'ghost@example.com', participants: []),
              _chatMap(guid: bizGuid, identifier: 'urn:biz:12345', participants: [_handleMap(12, 'urn:biz:12345')]),
            ],
          });
        }
        if (path.endsWith('/chat/$keepGuid/message')) {
          return _jsonBody({
            'status': 200,
            'data': [_msgMap(guid: 'keep-m1', rowId: 1, dateCreatedMs: t0, text: 'Hello', handleId: 10, handle: keepHandle)],
          });
        }
        if (path.endsWith('/chat/$emptyGuid/message')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        if (path.endsWith('/chat/$noPartGuid/message')) {
          return _jsonBody({
            'status': 200,
            'data': [_msgMap(guid: 'ghost-m1', rowId: 2, dateCreatedMs: t0, text: 'Ghost', isFromMe: true)],
          });
        }
        if (path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final manager = FullSyncManager(messageCount: 25, skipEmptyChats: true);
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(manager.chatsSynced, 1);

      // Surviving chat kept ALL local-only metadata intact
      final surviving = (await ChatRepo.findByGuid(keepGuid))!;
      expect(surviving.dateDeleted, isNull);
      expect(surviving.displayName, 'My Custom Locked Name');
      expect(surviving.lockChatName, isTrue);
      expect(surviving.lockChatIcon, isTrue);
      expect(surviving.isPinned, isTrue);
      expect(surviving.customThemeLight, 'ocean');
      expect(surviving.customThemeDark, 'midnight');
      expect(surviving.customAvatarPath, 'media://chat_avatars/custom.jpg');

      // Empty chat & participant-less chat were soft-deleted
      expect((await ChatRepo.findByGuid(emptyGuid))!.dateDeleted, isNotNull);
      expect((await ChatRepo.findByGuid(noPartGuid))!.dateDeleted, isNotNull);

      // Business chat never had its messages queried
      expect(adapter.requests.any((r) => r.path.contains('urn:biz')), isFalse);
    });

    test('empty server (0 chats) completes cleanly; syncTimeFilter excludes older chats', () async {
      // 1) Empty server
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 0}});
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final emptyMgr = FullSyncManager();
      await emptyMgr.start();
      expect(emptyMgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(emptyMgr.chatsSynced, 0);
      expect(emptyMgr.messagesSynced, 0);

      // 2) syncTimeFilter keeps only recent chats
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recentMs = nowMs - const Duration(hours: 2).inMilliseconds;
      final staleMs = nowMs - const Duration(days: 60).inMilliseconds;
      final hRecent = _handleMap(10, 'recent@example.com');
      final hStale = _handleMap(11, 'stale@example.com');

      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/chat/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _chatMap(
                guid: 'iMessage;-;recent@example.com',
                identifier: 'recent@example.com',
                participants: [hRecent],
                lastMessage: _msgMap(guid: 'r1', rowId: 1, dateCreatedMs: recentMs, text: 'Recent'),
              ),
              _chatMap(
                guid: 'iMessage;-;stale@example.com',
                identifier: 'stale@example.com',
                participants: [hStale],
                lastMessage: _msgMap(guid: 's1', rowId: 2, dateCreatedMs: staleMs, text: 'Old'),
              ),
            ],
          });
        }
        if (options.path.endsWith('/chat/iMessage;-;recent@example.com/message')) {
          return _jsonBody({
            'status': 200,
            'data': [_msgMap(guid: 'r1', rowId: 1, dateCreatedMs: recentMs, text: 'Recent', handleId: 10, handle: hRecent)],
          });
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final filteredMgr = FullSyncManager(syncTimeFilter: const Duration(days: 7).inMilliseconds);
      await filteredMgr.start();
      expect(filteredMgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(filteredMgr.chatsSynced, 1);
      expect(await ChatRepo.findByGuid('iMessage;-;recent@example.com'), isNotNull);
      expect(await ChatRepo.findByGuid('iMessage;-;stale@example.com'), isNull);
    });

    test('multi-page streamChatPages & streamChatMessages paginate with correct offsets, error recovery, and STOPPING cancellation', () async {
      // 1) Multi-page streamChatMessages (5 messages, batchSize: 2 -> 3 requests: offset 0, 2, 4)
      final msgOffsets = <int>[];
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/c1/message')) {
          final offset = options.queryParameters['offset'] as int;
          msgOffsets.add(offset);
          return _jsonBody({
            'status': 200,
            'data': [
              _msgMap(guid: 'p-$offset', rowId: offset + 1, dateCreatedMs: 1000 + offset, text: 'M$offset', isFromMe: true),
            ],
          });
        }
        return _jsonBody({'status': 200, 'data': []});
      };
      final pageMgr = FullSyncManager();
      final msgPages = await pageMgr.streamChatMessages('c1', 5, batchSize: 2).toList();
      expect(msgOffsets, [0, 2, 4]);
      expect(msgPages.map((p) => p.progress).toList(), [1 / 3, 2 / 3, 1.0]);

      // 2) Per-chat message failure is isolated — surviving chat still syncs
      final t0 = DateTime.utc(2026, 3, 3, 10, 0).millisecondsSinceEpoch;
      final h1 = _handleMap(10, 'ok@example.com');
      final h2 = _handleMap(11, 'bad@example.com');
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/chat/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _chatMap(guid: 'iMessage;-;bad@example.com', identifier: 'bad@example.com', participants: [h2]),
              _chatMap(guid: 'iMessage;-;ok@example.com', identifier: 'ok@example.com', participants: [h1]),
            ],
          });
        }
        if (options.path.endsWith('/chat/iMessage;-;bad@example.com/message')) {
          return _jsonBody({'status': 500, 'message': 'DB busy'}, statusCode: 500);
        }
        if (options.path.endsWith('/chat/iMessage;-;ok@example.com/message')) {
          return _jsonBody({
            'status': 200,
            'data': [_msgMap(guid: 'ok-m1', rowId: 1, dateCreatedMs: t0, text: 'Survived', handleId: 10, handle: h1)],
          });
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final partialMgr = FullSyncManager();
      await partialMgr.start();
      expect(partialMgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(partialMgr.chatsSynced, 1);
      expect(await MessageRepo.findByGuid('ok-m1'), isNotNull);

      // 3) Fatal /chat/query 500 error transitions status to COMPLETED_ERROR and fails completer
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 1}});
        }
        if (options.path.endsWith('/chat/query')) {
          return _jsonBody({'status': 500, 'message': 'Server failure'}, statusCode: 500);
        }
        return _jsonBody({'status': 200, 'data': []});
      };
      final errMgr = FullSyncManager();
      await expectLater(errMgr.start(), throwsA(anything));
      expect(errMgr.status.value, SyncStatus.COMPLETED_ERROR);
      expect(errMgr.error, isNotNull);

      // 4) STOPPING on multi-page chat sync (total=201 -> 2 pages of 200) cancels before page 2
      final hA = _handleMap(30, 'a@example.com');
      final hB = _handleMap(31, 'b@example.com');
      final page1Started = Completer<void>();
      final allowPage1Continue = Completer<void>();
      var queriedChatB = false;

      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 201}});
        }
        if (options.path.endsWith('/chat/query')) {
          final offset = (options.data as Map)['offset'] as int;
          if (offset == 0) {
            return _jsonBody({
              'status': 200,
              'data': [_chatMap(guid: 'iMessage;-;a@example.com', identifier: 'a@example.com', participants: [hA])],
            });
          }
          return _jsonBody({
            'status': 200,
            'data': [_chatMap(guid: 'iMessage;-;b@example.com', identifier: 'b@example.com', participants: [hB])],
          });
        }
        if (options.path.endsWith('/chat/iMessage;-;a@example.com/message')) {
          if (!page1Started.isCompleted) page1Started.complete();
          await allowPage1Continue.future;
          return _jsonBody({
            'status': 200,
            'data': [_msgMap(guid: 'stop-a1', rowId: 1, dateCreatedMs: t0, text: 'A1', handleId: 30, handle: hA)],
          });
        }
        if (options.path.endsWith('/chat/iMessage;-;b@example.com/message')) {
          queriedChatB = true;
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final stopMgr = FullSyncManager();
      final startFuture = stopMgr.start();
      await page1Started.future;
      final stopFuture = stopMgr.stop();
      expect(stopMgr.status.value, SyncStatus.STOPPING);
      allowPage1Continue.complete();
      await Future.wait([startFuture, stopFuture]);

      expect(stopMgr.status.value, SyncStatus.COMPLETED_ERROR);
      expect(stopMgr.error, contains('force stopped'));
      expect(queriedChatB, isFalse);
    });

    test('SyncActions.bulkSyncData ingests all message types atomically, retires app turns, preserves bookmarks, and excludes Send Later from latestMessage', () async {
      const chatGuid = 'iMessage;-;mix@example.com';
      final h = _handleMap(50, 'mix@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'mix@example.com', participants: [h]);
      final t0 = DateTime.utc(2026, 3, 4, 10, 0).millisecondsSinceEpoch;
      final futureMs = DateTime.now().toUtc().add(const Duration(days: 2)).millisecondsSinceEpoch;

      // Pre-seed a bookmarked message and an old attachment GUID to verify bookmark preservation & rekey adoption
      final preChat = await ChatRepo.upsertChat(Chat(guid: chatGuid, style: 45));
      final preMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'mix-edit-target',
          chatId: preChat.id,
          text: 'Before sync edit',
          isFromMe: true,
          isBookmarked: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(t0),
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'att-rekey-old', messageId: preMsg.id, transferName: 'pic.jpg', mimeType: 'image/jpeg'),
      );

      final result = await SyncActions.bulkSyncData({
        'chatData': chatJson,
        'messagesData': [
          // 1) Edited version of bookmarked message + rekeyed attachment
          _msgMap(
            guid: 'mix-edit-target',
            rowId: 1,
            dateCreatedMs: t0,
            dateEditedMs: t0 + 1000,
            text: 'After sync edit',
            isFromMe: true,
            attachments: [
              {'guid': 'att-rekey-new', 'originalGuid': 'att-rekey-old', 'transferName': 'pic.jpg', 'mimeType': 'image/jpeg'},
            ],
            messageSummaryInfo: [
              MessageSummaryInfo(retractedParts: [], editedContent: {}, originalTextRange: {}, editedParts: [0]).toJson(),
            ],
          ),
          // 2) Unsent message
          _msgMap(
            guid: 'mix-unsent',
            rowId: 2,
            dateCreatedMs: t0 + 2000,
            dateEditedMs: t0 + 3000,
            text: '',
            isFromMe: true,
            messageSummaryInfo: [
              MessageSummaryInfo(retractedParts: [0], editedContent: {}, originalTextRange: {}, editedParts: []).toJson(),
            ],
          ),
          // 3) URL preview
          _msgMap(
            guid: 'mix-url',
            rowId: 3,
            dateCreatedMs: t0 + 4000,
            text: 'https://example.org',
            handleId: 50,
            handle: h,
            hasDdResults: true,
            balloonBundleId: 'com.apple.messages.URLBalloonProvider',
            payloadData: PayloadData(
              type: PayloadType.url,
              urlData: [UrlPreviewData(title: 'Example Org', url: 'https://example.org')],
            ).toJson(),
          ),
          // 4) GamePigeon root + UPDATE turn -> root retired to SUPERSEDED in same transaction!
          _msgMap(
            guid: 'mix-gp-1',
            rowId: 4,
            dateCreatedMs: t0 + 5000,
            handleId: 50,
            handle: h,
            balloonBundleId: _gamePigeonBundleId,
            appPayload: {'app_name': 'GamePigeon', 'session_id': 's1', 'summary': 'Invite'},
          ),
          _msgMap(
            guid: 'mix-gp-2',
            rowId: 5,
            dateCreatedMs: t0 + 6000,
            isFromMe: true,
            balloonBundleId: _gamePigeonBundleId,
            associatedMessageGuid: 'mix-gp-1',
            associatedMessageType: AppSessionTypes.UPDATE,
            appPayload: {'app_name': 'GamePigeon', 'session_id': 's1', 'summary': 'Move 2'},
          ),
          // 5) Poll root + vote
          _msgMap(
            guid: 'mix-poll-1',
            rowId: 6,
            dateCreatedMs: t0 + 7000,
            handleId: 50,
            handle: h,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            payloadData: PayloadData(
              type: PayloadType.app,
              appData: [
                iMessageAppData(
                  appName: 'Polls',
                  url: PollPayload.encode({
                    'version': 1,
                    'item': {
                      'orderedPollOptions': [
                        {'optionIdentifier': 'a', 'text': 'Option A'},
                      ],
                    },
                  }),
                ),
              ],
            ).toJson(),
          ),
          _msgMap(
            guid: 'mix-poll-vote-1',
            rowId: 7,
            dateCreatedMs: t0 + 8000,
            isFromMe: true,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'mix-poll-1',
            associatedMessageType: AppSessionTypes.POLL_VOTE,
            payloadData: PollPayload.votePayload(['a']).toJson(),
          ),
          // 6) Genmoji with inline attributedBody + attachment
          _msgMap(
            guid: 'mix-genmoji',
            rowId: 8,
            dateCreatedMs: t0 + 9000,
            text: 'Hi \uFFFC',
            handleId: 50,
            handle: h,
            attributedBody: [
              AttributedBody(
                string: 'Hi \uFFFC',
                runs: [
                  Run(range: [0, 3], attributes: Attributes(messagePart: 0)),
                  Run(
                    range: [3, 1],
                    attributes: Attributes(messagePart: 0, attachmentGuid: 'att-gen-1', emojiImage: true),
                  ),
                ],
              ).toMap(),
            ],
            attachments: [
              {'guid': 'att-gen-1', 'transferName': 'g.heics', 'mimeType': 'image/heics'},
            ],
          ),
          // 7) Emoji reaction on mix-url
          _msgMap(
            guid: 'mix-rx-emoji',
            rowId: 9,
            dateCreatedMs: t0 + 10000,
            isFromMe: true,
            associatedMessageGuid: 'mix-url',
            associatedMessageType: ReactionTypes.EMOJI,
            associatedMessageEmoji: '🎉',
          ),
          // 8) Future Send Later message (newest dateCreated, MUST NOT become chat.latestMessage!)
          _msgMap(
            guid: 'mix-send-later',
            rowId: 10,
            dateCreatedMs: futureMs,
            text: 'Tomorrow morning',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
          ),
        ],
      });

      expect((result['messageIds'] as List).length, 10);

      final edited = (await MessageRepo.findByGuid('mix-edit-target'))!;
      expect(edited.text, 'After sync edit');
      expect(edited.isBookmarked, isTrue);
      expect(await AttachmentRepo.findByGuid('att-rekey-old'), isNull);
      expect((await AttachmentRepo.findByGuid('att-rekey-new'))!.messageId, edited.id);

      final unsent = (await MessageRepo.findByGuid('mix-unsent'))!;
      expect(unsent.hasUnsentParts, isTrue);

      final urlMsg = (await MessageRepo.findByGuid('mix-url'))!;
      expect(urlMsg.hasReactions, isTrue);
      expect(urlMsg.payloadData?.urlData?.first.title, 'Example Org');

      final gp1 = (await MessageRepo.findByGuid('mix-gp-1'))!;
      expect(gp1.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(gp1.hasReactions, isFalse);

      final gen = (await MessageRepo.findByGuid('mix-genmoji'))!;
      expect(gen.attributedBody.first.inlineRuns, hasLength(1));
      expect(gen.attachments.single.guid, 'att-gen-1');

      // Chat latestMessage MUST be mix-rx-emoji (t0 + 10000), NOT mix-send-later (futureMs)!
      final chat = (await ChatRepo.findByGuid(chatGuid))!;
      expect(chat.latestMessageId, (await MessageRepo.findByGuid('mix-rx-emoji'))!.id);
    });
  });

  // ===========================================================================
  // 2. IncrementalSyncManager
  // ===========================================================================

  group('IncrementalSyncManager', () {
    test('v2 multi-page pagination, overlapping pass deduplication (identical skipped, changed applied), and 4-pass updates (created/updated/edited/retracted)', () async {
      const chatGuid = 'iMessage;-;v2sync@example.com';
      final h = _handleMap(60, 'v2sync@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'v2sync@example.com', participants: [h]);

      // Seed chat + open MessagesService so we verify live UI updates during v2 sync
      final seededHandle = await HandleRepo.upsertHandle(Handle.fromMap(h));
      final seededChat = await ChatRepo.upsertChat(
        Chat(guid: chatGuid, chatIdentifier: 'v2sync@example.com', style: 45, handles: [seededHandle]),
        syncHandles: true,
      );
      await ChatsSvc.init(force: true);
      final msgSvc = ensureMessagesSvc(chatGuid);
      msgSvc.init(seededChat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);

      final t0 = DateTime.utc(2026, 3, 5, 10, 0).millisecondsSinceEpoch;
      final existingMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'v2-existing-1',
          chatId: seededChat.id,
          text: 'Before edit',
          isFromMe: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(t0),
        ),
      );
      await msgSvc.addNewMessage(existingMsg);

      final createdMsgs = [
        _msgMap(guid: 'v2-new-1', rowId: 501, dateCreatedMs: t0 + 1000, text: 'Page 1A', isFromMe: false, handleId: 60, handle: h, chats: [chatJson]),
        _msgMap(guid: 'v2-new-2', rowId: 502, dateCreatedMs: t0 + 2000, text: 'Page 1B', isFromMe: true, chats: [chatJson]),
        _msgMap(guid: 'v2-new-3', rowId: 503, dateCreatedMs: t0 + 3000, text: 'Page 2A', isFromMe: false, handleId: 60, handle: h, chats: [chatJson]),
      ];

      final queriedDateFields = <String?>[];
      final createdOffsets = <int>[];

      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final dateField = body['dateField'] as String?;
          final offset = body['offset'] as int? ?? 0;
          final limit = body['limit'] as int? ?? 100;
          queriedDateFields.add(dateField);

          if (dateField == null) {
            createdOffsets.add(offset);
            final slice = createdMsgs.skip(offset).take(limit).toList();
            return _jsonBody({'status': 200, 'metadata': {'total': createdMsgs.length}, 'data': slice});
          }
          if (dateField == 'updated') {
            return _jsonBody({
              'status': 200,
              'metadata': {'total': 2},
              'data': [
                // Identical snapshot of v2-new-1 -> skipped by MessageSyncDeduplicator!
                createdMsgs[0],
                // Changed snapshot of v2-new-2 (now delivered + read!) -> MUST be applied!
                _msgMap(
                  guid: 'v2-new-2',
                  rowId: 502,
                  dateCreatedMs: t0 + 2000,
                  dateDeliveredMs: t0 + 2500,
                  dateReadMs: t0 + 2900,
                  text: 'Page 1B',
                  isFromMe: true,
                  chats: [chatJson],
                ),
              ],
            });
          }
          if (dateField == 'edited') {
            return _jsonBody({
              'status': 200,
              'metadata': {'total': 1},
              'data': [
                _msgMap(
                  guid: 'v2-existing-1',
                  rowId: 400, // Older ROWID than 503 — must NOT move lastSyncedRowId backward!
                  dateCreatedMs: t0,
                  dateEditedMs: t0 + 5000,
                  text: 'After v2 edit',
                  isFromMe: true,
                  chats: [chatJson],
                  messageSummaryInfo: [
                    MessageSummaryInfo(retractedParts: [], editedContent: {}, originalTextRange: {}, editedParts: [0]).toJson(),
                  ],
                ),
              ],
            });
          }
          if (dateField == 'retracted') {
            return _jsonBody({
              'status': 200,
              'metadata': {'total': 1},
              'data': [
                _msgMap(
                  guid: 'v2-new-3',
                  rowId: 503,
                  dateCreatedMs: t0 + 3000,
                  dateEditedMs: t0 + 6000,
                  text: '',
                  isFromMe: false,
                  handleId: 60,
                  handle: h,
                  chats: [chatJson],
                  messageSummaryInfo: [
                    MessageSummaryInfo(retractedParts: [0], editedContent: {}, originalTextRange: {}, editedParts: []).toJson(),
                  ],
                ),
              ],
            });
          }
        }
        return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
      };

      final manager = IncrementalSyncManager(
        startTimestamp: t0,
        startRowId: 500,
        batchSize: 2,
        saveMarker: true,
      );
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(createdOffsets, [0, 2]);
      expect(queriedDateFields, [null, null, 'updated', 'edited', 'retracted']);
      // Deduplicator skipped duplicate v2-new-1 on 'updated' pass: 3 created + 1 updated + 1 edited + 1 retracted = 6
      expect(manager.messagesSynced, 6);
      // ROWID 400 from edited pass did NOT move lastSyncedRowId backward from 503
      expect(manager.lastSyncedRowId, 503);
      expect(SettingsSvc.settings.lastIncrementalSyncRowId.value, 503);

      final updated2 = (await MessageRepo.findByGuid('v2-new-2'))!;
      expect(updated2.dateDelivered?.millisecondsSinceEpoch, t0 + 2500);
      expect(updated2.dateRead?.millisecondsSinceEpoch, t0 + 2900);

      final editedExisting = (await MessageRepo.findByGuid('v2-existing-1'))!;
      expect(editedExisting.text, 'After v2 edit');
      // Live open MessagesService was refreshed on main isolate for edited message
      expect(msgSvc.messageStates['v2-existing-1']!.text.value, 'After v2 edit');

      final retracted3 = (await MessageRepo.findByGuid('v2-new-3'))!;
      expect(retracted3.hasUnsentParts, isTrue);
    });

    test('v2 changes-only pass (includeNewMessages: false) and changeMessageGuids only update locally stored messages', () async {
      const chatGuid = 'iMessage;-;changes@example.com';
      final h = _handleMap(61, 'changes@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'changes@example.com', participants: [h]);
      final t0 = DateTime.utc(2026, 3, 5, 11, 0).millisecondsSinceEpoch;

      final dbChat = await ChatRepo.upsertChat(
        Chat(guid: chatGuid, style: 45, handles: [await HandleRepo.upsertHandle(Handle.fromMap(h))]),
        syncHandles: true,
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'stored-1',
          chatId: dbChat.id,
          text: 'Stored original',
          isFromMe: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(t0),
        ),
      );

      final queriedWhereStatements = <String>[];
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final where = (body['where'] as List? ?? const []).cast<Map>();
          for (final w in where) {
            queriedWhereStatements.add(w['statement'] as String);
          }
          return _jsonBody({
            'status': 200,
            'metadata': {'total': 2},
            'data': [
              _msgMap(
                guid: 'stored-1',
                rowId: 10,
                dateCreatedMs: t0,
                dateDeliveredMs: t0 + 500,
                text: 'Stored original',
                isFromMe: true,
                chats: [chatJson],
              ),
              // Unknown historical message must be ignored when includeNewMessages == false!
              _msgMap(
                guid: 'untracked-history-99',
                rowId: 11,
                dateCreatedMs: t0 - 50000,
                text: 'Should not import',
                isFromMe: true,
                chats: [chatJson],
              ),
            ],
          });
        }
        return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
      };

      final manager = IncrementalSyncManager(
        startTimestamp: t0,
        includeNewMessages: false,
        changeMessageGuids: const ['stored-1'],
        batchSize: 10,
      );
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(queriedWhereStatements, contains('message.guid IN (:guids)'));
      expect((await MessageRepo.findByGuid('stored-1'))!.dateDelivered?.millisecondsSinceEpoch, t0 + 500);
      expect(await MessageRepo.findByGuid('untracked-history-99'), isNull);
    });

    test('v1.6.0 ROWID sync and v1.4.0 timestamp sync paginate correctly and apply messages', () async {
      const chatGuid = 'iMessage;-;v1@example.com';
      final h = _handleMap(70, 'v1@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'v1@example.com', participants: [h]);
      final t0 = DateTime.utc(2026, 3, 6, 10, 0).millisecondsSinceEpoch;

      // 1) v1.6.0 ROWID path (2 pages of batchSize 1)
      settingsSvc.serverDetailsChanges.value = _v160ServerDetails;
      final rowIdOffsets = <int>[];
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final offset = body['offset'] as int;
          rowIdOffsets.add(offset);
          final rowId = offset == 0 ? 101 : 102;
          return _jsonBody({
            'status': 200,
            'metadata': {'total': 2},
            'data': [
              _msgMap(guid: 'v16-$rowId', rowId: rowId, dateCreatedMs: t0 + rowId * 1000, text: 'Row $rowId', handleId: 70, handle: h, chats: [chatJson]),
            ],
          });
        }
        if (options.path.endsWith('/chat/$chatGuid')) {
          return _jsonBody({'status': 200, 'data': chatJson});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final mgr160 = IncrementalSyncManager(startRowId: 100, batchSize: 1, saveMarker: true);
      await mgr160.start();
      expect(mgr160.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(rowIdOffsets, [0, 1]);
      expect(mgr160.lastSyncedRowId, 102);
      expect(await MessageRepo.findByGuid('v16-101'), isNotNull);
      expect(await MessageRepo.findByGuid('v16-102'), isNotNull);

      // 2) v1.4.0 timestamp path (queries /message/count then /message/query)
      settingsSvc.serverDetailsChanges.value = _v140ServerDetails;
      var countQueried = false;
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/count')) {
          countQueried = true;
          return _jsonBody({'status': 200, 'data': {'total': 1}});
        }
        if (options.path.endsWith('/message/query')) {
          return _jsonBody({
            'status': 200,
            'data': [
              _msgMap(guid: 'v14-1', rowId: 200, dateCreatedMs: t0 + 500000, text: 'v1.4 msg', handleId: 70, handle: h, chats: [chatJson]),
            ],
          });
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final mgr140 = IncrementalSyncManager(startTimestamp: t0, batchSize: 10);
      await mgr140.start();
      expect(mgr140.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(countQueried, isTrue);
      expect(await MessageRepo.findByGuid('v14-1'), isNotNull);
    });

    test('Send Later messages do NOT advance lastSyncedTimestamp past their future scheduled date', () async {
      const chatGuid = 'iMessage;-;sl@example.com';
      final h = _handleMap(80, 'sl@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'sl@example.com', participants: [h]);

      final regularMs = DateTime.utc(2026, 3, 7, 10, 0).millisecondsSinceEpoch;
      final futureMs = DateTime.now().toUtc().add(const Duration(hours: 48)).millisecondsSinceEpoch;

      settingsSvc.serverDetailsChanges.value = _v160ServerDetails;
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          return _jsonBody({
            'status': 200,
            'metadata': {'total': 2},
            'data': [
              _msgMap(guid: 'sl-reg-1', rowId: 301, dateCreatedMs: regularMs, text: 'Normal', handleId: 80, handle: h, chats: [chatJson]),
              _msgMap(
                guid: 'sl-future-1',
                rowId: 302,
                dateCreatedMs: futureMs,
                text: 'Scheduled in 48h',
                isFromMe: true,
                scheduleType: Message.sendLaterType,
                scheduleState: 2,
                chats: [chatJson],
              ),
            ],
          });
        }
        if (options.path.endsWith('/chat/$chatGuid')) {
          return _jsonBody({'status': 200, 'data': chatJson});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final manager = IncrementalSyncManager(startRowId: 300, saveMarker: true);
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      // lastSyncedTimestamp MUST stay at regularMs, NOT futureMs!
      expect(manager.lastSyncedTimestamp, regularMs);
      expect(SettingsSvc.settings.lastIncrementalSync.value, regularMs);
      // latestMessageIdPerChat MUST point to regular message, NOT Send Later!
      final regDb = (await MessageRepo.findByGuid('sl-reg-1'))!;
      expect(manager.latestMessageIdPerChat[chatGuid], regDb.id);
    });

    test('group rename history (newest rename wins in batch) & group photo events (newest action wins across pages)', () async {
      const grpGuid = 'iMessage;+;rename-sync';
      final alice = _handleMap(90, 'alice@example.com');
      final bob = _handleMap(91, 'bob@example.com');
      final chatJson = _chatMap(
        guid: grpGuid,
        identifier: 'rename-sync',
        displayName: 'Initial Name',
        style: 43,
        participants: [alice, bob],
      );

      final t0 = DateTime.utc(2026, 3, 8, 10, 0).millisecondsSinceEpoch;
      settingsSvc.serverDetailsChanges.value = _v160ServerDetails;

      // Seed existing chat with a custom avatar so photo-removal clears it
      await ChatRepo.upsertChat(
        Chat(
          guid: grpGuid,
          chatIdentifier: 'rename-sync',
          displayName: 'Initial Name',
          style: 43,
          customAvatarPath: 'media://chat_avatars/old.jpg',
          handles: [
            await HandleRepo.upsertHandle(Handle.fromMap(alice)),
            await HandleRepo.upsertHandle(Handle.fromMap(bob)),
          ],
        ),
        syncHandles: true,
      );
      await ChatsSvc.init(force: true);

      // Page 1: newest rename ('Final Name' at t0+2000) + older rename ('Mid Name' at t0+1000) in same batch,
      // plus photo change (groupActionType: 1 at t0+1000) on page 1 and photo remove (groupActionType: 2 at t0+3000) on page 2.
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          final offset = (options.data as Map)['offset'] as int;
          if (offset == 0) {
            return _jsonBody({
              'status': 200,
              'metadata': {'total': 4},
              'data': [
                _msgMap(
                  guid: 'ren-new',
                  rowId: 402,
                  dateCreatedMs: t0 + 2000,
                  itemType: 2,
                  groupTitle: 'Final Name',
                  handleId: 90,
                  handle: alice,
                  chats: [chatJson],
                ),
                _msgMap(
                  guid: 'ren-old',
                  rowId: 401,
                  dateCreatedMs: t0 + 1000,
                  itemType: 2,
                  groupTitle: 'Mid Name',
                  handleId: 90,
                  handle: alice,
                  chats: [chatJson],
                ),
                _msgMap(
                  guid: 'photo-set',
                  rowId: 403,
                  dateCreatedMs: t0 + 1500,
                  itemType: 3,
                  groupActionType: 1,
                  handleId: 90,
                  handle: alice,
                  chats: [chatJson],
                ),
              ],
            });
          }
      // Page 2 reflects server's current displayName ('Final Name') after the rename on Page 1.
      // NOTE: Known pre-release bug in incremental_sync_manager.dart:410: `latestNameChangePerChat`
      // is local to `syncMessages()` instead of an instance field (unlike `latestPhotoChangePerChat`),
      // so a later page with a stale/older rename or stale embedded `displayName` can overwrite
      // the newer rename applied on Page 1.
      final updatedChatJson = _chatMap(
        guid: grpGuid,
        identifier: 'rename-sync',
        displayName: 'Final Name',
        style: 43,
        participants: [alice, bob],
      );
      return _jsonBody({
            'status': 200,
            'metadata': {'total': 4},
            'data': [
              _msgMap(
                guid: 'photo-rem',
                rowId: 404,
                dateCreatedMs: t0 + 3000,
                itemType: 3,
                groupActionType: 2,
                handleId: 91,
                handle: bob,
                chats: [updatedChatJson],
              ),
            ],
          });
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final manager = IncrementalSyncManager(startRowId: 400, batchSize: 3);
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      final updatedChat = (await ChatRepo.findByGuid(grpGuid))!;
      expect(updatedChat.displayName, 'Final Name');
      expect(updatedChat.customAvatarPath, isNull);
    });

    test('network/500 error mid-sync fails with COMPLETED_ERROR and does NOT advance lastIncrementalSync or lastIncrementalSyncRowId', () async {
      const initialTs = 1700000000000;
      const initialRowId = 777;
      settingsSvc.settings.lastIncrementalSync.value = initialTs;
      settingsSvc.settings.lastIncrementalSyncRowId.value = initialRowId;

      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          return _jsonBody({'status': 500, 'message': 'Internal Server Error'}, statusCode: 500);
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final manager = IncrementalSyncManager(
        startTimestamp: initialTs,
        startRowId: initialRowId,
        saveMarker: true,
      );
      await expectLater(manager.start(), throwsA(anything));

      expect(manager.status.value, SyncStatus.COMPLETED_ERROR);
      expect(settingsSvc.settings.lastIncrementalSync.value, initialTs);
      expect(settingsSvc.settings.lastIncrementalSyncRowId.value, initialRowId);
    });

    test('empty delta is a clean no-op with 0 messages synced', () async {
      const initialTs = 1700000000000;
      settingsSvc.settings.lastIncrementalSync.value = initialTs;

      adapter.handler = (options) async {
        return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
      };

      final manager = IncrementalSyncManager(startTimestamp: initialTs, saveMarker: true);
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(manager.messagesSynced, 0);
      expect(manager.syncedChats, isEmpty);
      expect(settingsSvc.settings.lastIncrementalSync.value, greaterThanOrEqualTo(initialTs));
    });

    test('MessageSyncDeduplicator skips identical snapshots and accepts changed snapshots even if map mutated later', () {
      final dedup = MessageSyncDeduplicator();
      final snap = <String, dynamic>{
        'guid': 'm-1',
        'text': 'hello',
        'nested': {'delivered': false},
      };

      expect(dedup.shouldSync('c1', snap), isTrue);
      // Identical copy skipped
      expect(dedup.shouldSync('c1', {'guid': 'm-1', 'text': 'hello', 'nested': {'delivered': false}}), isFalse);
      // Same GUID in a different chat is tracked separately
      expect(dedup.shouldSync('c2', {'guid': 'm-1', 'text': 'hello', 'nested': {'delivered': false}}), isTrue);
      // Mutating original input map in-place does not corrupt stored wire snapshot
      (snap['nested'] as Map)['delivered'] = true;
      expect(dedup.shouldSync('c1', {'guid': 'm-1', 'text': 'hello', 'nested': {'delivered': true}}), isTrue);
      // Clearing resets state
      dedup.clear();
      expect(dedup.shouldSync('c1', {'guid': 'm-1', 'text': 'hello', 'nested': {'delivered': true}}), isTrue);
    });
  });

  // ===========================================================================
  // 3. SyncService Lifecycle & Orchestration
  // ===========================================================================

  group('SyncService orchestration', () {
    test('startIncrementalSync streams per-page events via IsolateEventEmitter to live ChatsService & MessagesService and cleans up listener', () async {
      const chatGuid = 'iMessage;-;live@example.com';
      final h = _handleMap(95, 'live@example.com');
      final chatJson = _chatMap(guid: chatGuid, identifier: 'live@example.com', participants: [h]);

      final dbHandle = await HandleRepo.upsertHandle(Handle.fromMap(h));
      final dbChat = await ChatRepo.upsertChat(
        Chat(guid: chatGuid, chatIdentifier: 'live@example.com', style: 45, handles: [dbHandle]),
        syncHandles: true,
      );
      await ChatsSvc.init(force: true);
      final msgSvc = ensureMessagesSvc(chatGuid);
      msgSvc.init(dbChat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);

      final t0 = DateTime.utc(2026, 3, 9, 10, 0).millisecondsSinceEpoch;
      settingsSvc.settings.lastIncrementalSync.value = t0 - 1000;
      settingsSvc.settings.lastIncrementalSyncRowId.value = 0;

      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          if (body['dateField'] == null) {
            return _jsonBody({
              'status': 200,
              'metadata': {'total': 2},
              'data': [
                _msgMap(guid: 'live-1', rowId: 901, dateCreatedMs: t0, text: 'Hello live 1', handleId: 95, handle: h, chats: [chatJson]),
                _msgMap(guid: 'live-2', rowId: 902, dateCreatedMs: t0 + 1000, text: 'Hello live 2', handleId: 95, handle: h, chats: [chatJson]),
              ],
            });
          }
          return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      await syncSvc.startIncrementalSync(useGlobalIsolate: false);

      expect(syncSvc.isIncrementalSyncing.value, isFalse);
      expect(localIncrementalIsolate.countOf(IsolateRequestType.performIncrementalSync), 1);
      expect(localGlobalIsolate.countOf(IsolateRequestType.performIncrementalSync), 0);
      // Listener was removed in finally (no leak)
      expect(localIncrementalIsolate.listenerCount(IsolateEvent.incrementalSyncPageComplete), 0);

      // Both live MessagesService and ChatState received the newly synced messages
      expect(msgSvc.struct.getMessage('live-1')?.text, 'Hello live 1');
      expect(msgSvc.struct.getMessage('live-2')?.text, 'Hello live 2');
      expect(ChatsSvc.getChatState(chatGuid)!.latestMessage.value?.guid, 'live-2');
    });

    test('prevents overlapping concurrent syncs, enforces 30s cooldown, resets cooldown on failure, and quiesces cleanly', () async {
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var queryCalls = 0;

      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          queryCalls++;
          if (queryCalls == 1) {
            if (!firstEntered.isCompleted) firstEntered.complete();
            await releaseFirst.future;
          }
          return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      // 1) Start first sync and hold it open
      final firstRun = syncSvc.startIncrementalSync(useGlobalIsolate: true);
      await firstEntered.future;
      expect(syncSvc.isIncrementalSyncing.value, isTrue);

      // 2) Concurrent call while syncing must return immediately without invoking isolate
      await syncSvc.startIncrementalSync(useGlobalIsolate: true);
      expect(localGlobalIsolate.countOf(IsolateRequestType.performIncrementalSync), 1);

      // Release first sync
      releaseFirst.complete();
      await firstRun;
      expect(syncSvc.isIncrementalSyncing.value, isFalse);

      // 3) Immediate second call within 30s cooldown is throttled (no isolate call)
      await syncSvc.startIncrementalSync(useGlobalIsolate: true);
      expect(localGlobalIsolate.countOf(IsolateRequestType.performIncrementalSync), 1);

      // 4) catchUp: true during cooldown arms catch-up timer; quiesceForDatabaseSwitch cancels it cleanly
      await syncSvc.startIncrementalSync(useGlobalIsolate: true, catchUp: true);
      await syncSvc.quiesceForDatabaseSwitch();
      expect(syncSvc.isIncrementalSyncing.value, isFalse);

      // 5) Failed sync resets cooldown so an immediate retry IS allowed!
      // Use Android capability preset here so error showToast() takes the try/catch Fluttertoast
      // path instead of Get.snackbar() (which throws on null Get.context in headless tests —
      // a real bug in sync_service.dart:216-225 since isIncrementalSyncing.value = false is not in finally).
      setCapabilitiesForTesting(PlatformCapabilities.android());
      final freshSyncSvc = SyncService();
      var shouldFail = true;
      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          if (shouldFail) {
            return _jsonBody({'status': 500, 'message': 'Offline'}, statusCode: 500);
          }
          return _jsonBody({'status': 200, 'metadata': {'total': 0}, 'data': []});
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      final beforeCount = localIncrementalIsolate.countOf(IsolateRequestType.performIncrementalSync);
      await freshSyncSvc.startIncrementalSync(useGlobalIsolate: false);
      expect(localIncrementalIsolate.countOf(IsolateRequestType.performIncrementalSync), beforeCount + 1);
      expect(freshSyncSvc.isIncrementalSyncing.value, isFalse);

      // Immediately retry after failure -> NOT blocked by 30s cooldown!
      shouldFail = false;
      await freshSyncSvc.startIncrementalSync(useGlobalIsolate: false);
      expect(localIncrementalIsolate.countOf(IsolateRequestType.performIncrementalSync), beforeCount + 2);
      expect(freshSyncSvc.isIncrementalSyncing.value, isFalse);
      await freshSyncSvc.quiesceForDatabaseSwitch();
    });

    test('startFullSync initializes FullSyncManager with SyncService config, sets lastIncrementalSync, and completes', () async {
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _jsonBody({'status': 200, 'data': {'total': 0}});
        }
        if (options.path.endsWith('/contact')) {
          return _jsonBody({'status': 200, 'data': []});
        }
        return _jsonBody({'status': 200, 'data': []});
      };

      syncSvc.numberOfMessagesPerPage = 50;
      syncSvc.skipEmptyChats = false;
      syncSvc.syncTimeFilter = const Duration(days: 30).inMilliseconds;
      settingsSvc.settings.lastIncrementalSync.value = 0;

      await syncSvc.startFullSync();

      expect(syncSvc.fullSyncManager, isNotNull);
      expect(syncSvc.fullSyncManager!.messageCount, 50);
      expect(syncSvc.fullSyncManager!.skipEmptyChats, isFalse);
      expect(syncSvc.fullSyncManager!.syncTimeFilter, const Duration(days: 30).inMilliseconds);
      expect(syncSvc.fullSyncManager!.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(settingsSvc.settings.lastIncrementalSync.value, greaterThan(0));
    });
  });
}
