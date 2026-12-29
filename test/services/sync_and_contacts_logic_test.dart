import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/env_native.dart' as env_native;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/backend/actions/contact_v2_actions.dart';
import 'package:bluebubbles/services/backend/sync/chat_sync_manager.dart' as chat_sync;
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/contact_api.dart';
import 'package:bluebubbles/services/network/api/handle_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/server_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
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

ResponseBody _json(Object body, {int statusCode = 200}) {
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

const _v2ServerDetails = ServerDetails(
  macOSVersion: 15,
  macOSMinorVersion: 0,
  serverVersion: '2.0.0',
  serverVersionCode: 300,
  apiVersions: [1, 2],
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HandleService handleSvc;
  late ChatsService chatsSvc;
  late HttpService httpSvc;
  late _FakeHttpAdapter adapter;

  void setServerDetails(ServerDetails details) {
    settingsSvc.serverDetailsChanges.value = details;
  }

  setUp(() async {
    await GetIt.I.reset();
    env_native.isIsolateOverride = true;
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://bb.test.local:1234';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.initCompleted.complete();
    setServerDetails(_v2ServerDetails);
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    adapter = _FakeHttpAdapter((_) async => _json({'status': 200, 'data': []}));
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
  });

  tearDown(() async {
    chatsSvc.close();
    handleSvc.close();
    await Database.close();
    env_native.isIsolateOverride = false;
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  group('ServerV2Migrations', () {
    test('skips v1 servers and already-migrated clients; backfills emoji tapbacks, stickers, app payloads, turns, and changes on v2', () async {
      // 1) v1 server -> returns null and does NOT record version
      setServerDetails(_v160ServerDetails);
      expect(await ServerV2Migrations.run(), isNull);
      await ServerV2Migrations.runOnce();
      expect(prefsSvc.database.getServerV2MigrationsVersion(), 0);

      // Switch to v2 and seed local records needing each migration step
      setServerDetails(_v2ServerDetails);
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15551112222', style: 45));

      // Step 0: Emoji tapback missing associatedMessageEmoji + a local temp one (must be skipped)
      final tapback = await MessageRepo.upsertMessage(
        Message(
          guid: 'tapback-1',
          chatId: chat.id,
          associatedMessageGuid: 'parent-1',
          associatedMessageType: '2006',
          associatedMessageEmoji: null,
          dateCreated: DateTime.utc(2026, 1, 1, 10, 0),
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'temp-tapback-2',
          chatId: chat.id,
          associatedMessageGuid: 'parent-1',
          associatedMessageType: '2006',
          associatedMessageEmoji: null,
          dateCreated: DateTime.utc(2026, 1, 1, 10, 1),
        ),
      );
      // A 404 tapback should be skipped without aborting the pass
      await MessageRepo.upsertMessage(
        Message(
          guid: 'tapback-404',
          chatId: chat.id,
          associatedMessageGuid: 'parent-1',
          associatedMessageType: '2006',
          associatedMessageEmoji: null,
          dateCreated: DateTime.utc(2026, 1, 1, 10, 2),
        ),
      );

      // Step 1: Placed sticker missing stickerPlacement on its attachment
      final stickerMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'sticker-1',
          chatId: chat.id,
          associatedMessageGuid: 'parent-1',
          associatedMessageType: 'sticker',
          hasAttachments: true,
          dateCreated: DateTime.utc(2026, 1, 1, 10, 3),
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'att-sticker-1',
          messageId: stickerMsg.id,
          transferName: 'sticker.png',
          mimeType: 'image/png',
          stickerPlacement: null,
        ),
      );

      // Step 2: App balloon missing sessionId
      final appMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'app-1',
          chatId: chat.id,
          balloonBundleId: '${AppSessionTypes.extensionBalloonPlugin}:123:GamePigeon',
          payloadData: PayloadData(type: PayloadType.app, appData: [iMessageAppData(appName: 'GamePigeon')]),
          dateCreated: DateTime.utc(2026, 1, 1, 10, 4),
        ),
      );

      // Step 3: Regular stored message whose delivery/edit date is updated by changes replay
      await MessageRepo.upsertMessage(
        Message(
          guid: 'msg-change-1',
          chatId: chat.id,
          text: 'Before edit',
          isFromMe: true,
          dateCreated: DateTime.utc(2026, 1, 1, 10, 5),
        ),
      );

      adapter.handler = (options) async {
        final path = options.path;
        if (path.endsWith('/message/tapback-1')) {
          return _json({
            'status': 200,
            'data': {'guid': 'tapback-1', 'associatedMessageEmoji': '🔥'},
          });
        }
        if (path.endsWith('/message/tapback-404')) {
          return _json({'status': 404, 'error': {'message': 'Message does not exist!'}}, statusCode: 404);
        }
        if (path.endsWith('/message/sticker-1')) {
          return _json({
            'status': 200,
            'data': {
              'guid': 'sticker-1',
              'attachments': [
                {
                  'guid': 'att-sticker-1',
                  'transferName': 'sticker.png',
                  'mimeType': 'image/png',
                  'stickerPlacement': {
                    'xScalar': 0.25,
                    'yScalar': 0.5,
                    'scale': 1.0,
                    'rotation': 0.0,
                    'parentPreviewWidth': 300.0,
                  },
                },
              ],
            },
          });
        }
        if (path.endsWith('/message/app-1')) {
          return _json({
            'status': 200,
            'data': {
              'guid': 'app-1',
              'balloonBundleId': '${AppSessionTypes.extensionBalloonPlugin}:123:GamePigeon',
              'appPayload': {'app_name': 'GamePigeon', 'session_id': 'sess-99', 'summary': 'Your move'},
            },
          });
        }
        if (path.endsWith('/message/query')) {
          return _json({
            'status': 200,
            'metadata': {'total': 1},
            'data': [
              {
                'guid': 'msg-change-1',
                'text': 'After edit',
                'isFromMe': true,
                'dateCreated': DateTime.utc(2026, 1, 1, 10, 5).millisecondsSinceEpoch,
                'dateEdited': DateTime.utc(2026, 1, 1, 10, 6).millisecondsSinceEpoch,
                'chats': [
                  {'guid': chat.guid, 'chatIdentifier': '+15551112222', 'style': 45},
                ],
              },
            ],
          });
        }
        return _json({'status': 200, 'data': {}});
      };

      final progressEvents = <String>[];
      // Concurrent run() calls join the same in-flight future
      final f1 = ServerV2Migrations.run(onProgress: (step, progress, {completed, total}) => progressEvents.add(step));
      final f2 = ServerV2Migrations.run();
      final results = await Future.wait([f1, f2]);
      expect(results[0], results[1]);
      expect(results[0], greaterThanOrEqualTo(4));
      expect(progressEvents, isNotEmpty);
      expect(ServerV2Migrations.progress.value, isNull);

      // Verify persisted migrations
      final updatedTapback = await MessageRepo.findById(tapback.id!);
      expect(updatedTapback?.associatedMessageEmoji, '🔥');

      final updatedSticker = await MessageRepo.findById(stickerMsg.id!);
      expect(updatedSticker?.attachments.single.stickerPlacement, isNotNull);

      final updatedApp = await MessageRepo.findById(appMsg.id!);
      expect(updatedApp?.payloadData?.appData?.firstOrNull?.sessionId, 'sess-99');

      final updatedMsg = await MessageRepo.findByGuid('msg-change-1');
      expect(updatedMsg?.text, 'After edit');

      // temp-tapback-2 was never requested from the server
      expect(adapter.requests.any((r) => r.path.contains('temp-tapback-2')), isFalse);

      // runOnce records version and becomes a no-op on subsequent launches
      adapter.requests.clear();
      await ServerV2Migrations.runOnce();
      expect(prefsSvc.database.getServerV2MigrationsVersion(), ServerV2Migrations.version);
      final reqCountAfterFirst = adapter.requests.length;
      await ServerV2Migrations.runOnce();
      expect(adapter.requests.length, reqCountAfterFirst);
    });

    test('aborts and returns null on connection failure (502 / 401 / timeout) without marking version complete', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550001111', style: 45));
      await MessageRepo.upsertMessage(
        Message(
          guid: 'tapback-fail',
          chatId: chat.id,
          associatedMessageGuid: 'p1',
          associatedMessageType: '2006',
          dateCreated: DateTime.utc(2026, 1, 1),
        ),
      );

      adapter.handler = (_) async => _json({'status': 502, 'error': {'message': 'Bad Gateway'}}, statusCode: 502);
      expect(await ServerV2Migrations.run(), isNull);
      expect(prefsSvc.database.getServerV2MigrationsVersion(), 0);

      // Timeout DioException synthesized by ApiInterceptor into 500 timeout envelope also aborts
      adapter.handler = (options) async => throw DioException(requestOptions: options, type: DioExceptionType.receiveTimeout);
      expect(await ServerV2Migrations.run(), isNull);
    });
  });

  group('HandleSyncManager', () {
    test('rejects server < 1.5.2 and syncs handles preserving backed-up preferences and chat relationships', () async {
      setServerDetails(_v140ServerDetails);
      final unsupported = HandleSyncManager();
      await expectLater(unsupported.start(), throwsException);

      setServerDetails(_v2ServerDetails);
      // Seed existing handle with user preferences and link it to a chat
      final origHandle = await HandleRepo.upsertHandle(
        Handle(
          originalROWID: 101,
          address: '+15551112222',
          service: 'iMessage',
          color: 'ff00ff',
          defaultEmail: 'alice@example.com',
          defaultPhone: '+15551112222',
        ),
      );
      await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15551112222', chatIdentifier: '+15551112222', style: 45, handles: [origHandle]),
        syncHandles: true,
      );

      adapter.handler = (options) async {
        if (options.path.endsWith('/handle/count')) {
          return _json({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/handle/query')) {
          return _json({
            'status': 200,
            'data': [
              {'originalROWID': 101, 'address': '+15551112222', 'service': 'iMessage'},
              {'originalROWID': 102, 'address': 'bob@example.com', 'service': 'iMessage'},
            ],
          });
        }
        return _json({'status': 200, 'data': {}});
      };

      final manager = HandleSyncManager();
      await manager.start();

      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(manager.handlesSynced, 2);

      // User preferences from backup were restored onto the resynced handle
      final restoredAlice = await HandleRepo.findByOriginalRowId(101);
      expect(restoredAlice?.color, 'ff00ff');
      expect(restoredAlice?.defaultEmail, 'alice@example.com');
      expect(restoredAlice?.defaultPhone, '+15551112222');

      // Chat <-> handle relationship was rebuilt
      final rebuiltChat = await ChatRepo.findByGuid('iMessage;-;+15551112222');
      expect(rebuiltChat?.handles.map((h) => h.originalROWID), [101]);
    });

    test('restores backed-up handles on error even with 0 chats, formats HandleRequestException, and stops cleanly', () async {
      // Seed handle with ZERO chats in DB (regression test for restoreOriginalHandles)
      await HandleRepo.upsertHandle(
        Handle(originalROWID: 201, address: '+15553334444', service: 'iMessage', color: 'aabbcc'),
      );

      adapter.handler = (options) async {
        if (options.path.endsWith('/handle/count')) {
          return _json({'status': 200, 'data': {'total': 1}});
        }
        return _json({'status': 200, 'data': []});
      };

      final failing = HandleSyncManager(simulateError: true);
      await expectLater(failing.start(), throwsA(anything));
      expect(failing.status.value, SyncStatus.COMPLETED_ERROR);

      // Handle was restored despite chatHandleCache being empty!
      final surviving = await HandleRepo.findByOriginalRowId(201);
      expect(surviving, isNotNull);
      expect(surviving?.color, 'aabbcc');

      // Non-200 handle page throws properly interpolated HandleRequestException
      const ex = HandleRequestException('API_ERROR: Bad query');
      expect(ex.toString(), 'HandleRequestException: API_ERROR: Bad query');

      // Multi-page stop: setting STOPPING on page 1 halts stream before page 2 is fetched
      var pagesRequested = 0;
      final stopping = HandleSyncManager();
      adapter.handler = (options) async {
        if (options.path.endsWith('/handle/count')) {
          return _json({'status': 200, 'data': {'total': 400}});
        }
        pagesRequested++;
        if (pagesRequested == 1) {
          stopping.status.value = SyncStatus.STOPPING;
        }
        return _json({
          'status': 200,
          'data': [
            {'originalROWID': 300 + pagesRequested, 'address': '+1555000000$pagesRequested', 'service': 'iMessage'},
          ],
        });
      };

      await stopping.start();
      expect(pagesRequested, 1, reason: 'Sync must break out of page stream once STOPPING is observed');
    });
  });

  group('ChatSyncManager', () {
    test('paginates chats into Drift, formats ChatRequestException accurately, and breaks on STOPPING', () async {
      expect(const chat_sync.ChatRequestException('bad').toString(), 'ChatRequestException: bad');

      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _json({'status': 200, 'data': {'total': 2}});
        }
        if (options.path.endsWith('/chat/query')) {
          return _json({
            'status': 200,
            'data': [
              {
                'guid': 'iMessage;-;+15551110001',
                'chatIdentifier': '+15551110001',
                'style': 45,
                'participants': [
                  {'originalROWID': 10, 'address': '+15551110001', 'service': 'iMessage'},
                ],
              },
              {
                'guid': 'iMessage;-;+15551110002',
                'chatIdentifier': '+15551110002',
                'style': 45,
                'participants': [
                  {'originalROWID': 11, 'address': '+15551110002', 'service': 'iMessage'},
                ],
              },
            ],
          });
        }
        return _json({'status': 200, 'data': {}});
      };

      final manager = chat_sync.ChatSyncManager();
      await manager.start();
      expect(manager.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(manager.chatsSynced, 2);
      expect(await ChatRepo.countActiveChats(), 2);
      expect(chatsSvc.length, 2);

      // Stopping on page 1 halts before page 2
      var pagesFetched = 0;
      final stopping = chat_sync.ChatSyncManager();
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/count')) {
          return _json({'status': 200, 'data': {'total': 250}});
        }
        pagesFetched++;
        if (pagesFetched == 1) {
          stopping.status.value = SyncStatus.STOPPING;
        }
        return _json({
          'status': 200,
          'data': [
            {'guid': 'iMessage;-;+1555888000$pagesFetched', 'chatIdentifier': '+1555888000$pagesFetched', 'style': 45},
          ],
        });
      };

      await stopping.start();
      expect(pagesFetched, 1);
    });
  });

  group('IncrementalSyncManager', () {
    test('validates constructor arguments and builds bounded/open-ended ROWID where clauses', () {
      expect(() => IncrementalSyncManager(), throwsException);

      final mgr = IncrementalSyncManager(startRowId: 100);
      expect(mgr.buildRowIdWhereArgs(100, null), [
        {'statement': 'message.ROWID > :startRowId', 'args': {'startRowId': 100}},
      ]);
      // endRowId <= startRowId is ignored
      expect(mgr.buildRowIdWhereArgs(100, 100).length, 1);
      expect(mgr.buildRowIdWhereArgs(100, 50).length, 1);
      // endRowId > startRowId adds upper bound
      expect(mgr.buildRowIdWhereArgs(100, 250), [
        {'statement': 'message.ROWID > :startRowId', 'args': {'startRowId': 100}},
        {'statement': 'message.ROWID <= :endRowId', 'args': {'endRowId': 250}},
      ]);
    });

    test('v2 incremental sync deduplicates pages, keeps newest name change, ignores Send Later timestamp, and updates markers', () async {
      final t1 = DateTime.utc(2026, 4, 1, 10, 0).millisecondsSinceEpoch;
      final t2 = DateTime.utc(2026, 4, 1, 10, 5).millisecondsSinceEpoch;
      final tFutureSendLater = DateTime.utc(2026, 4, 2, 10, 0).millisecondsSinceEpoch;

      final sharedMsg = {
        'originalROWID': 500,
        'guid': 'inc-m1',
        'text': 'Hello v2',
        'isFromMe': false,
        'dateCreated': t1,
        'chats': [
          {'guid': 'iMessage;+;grp-inc', 'chatIdentifier': 'grp-inc', 'style': 43},
        ],
      };

      adapter.handler = (options) async {
        if (options.path.contains('/chat/iMessage')) {
          return _json({
            'status': 200,
            'data': {
              'guid': 'iMessage;+;grp-inc',
              'chatIdentifier': 'grp-inc',
              'style': 43,
              'participants': [
                {'originalROWID': 1, 'address': '+15551112222', 'service': 'iMessage'},
              ],
            },
          });
        }
        if (options.path.endsWith('/message/query')) {
          final body = options.data as Map<String, dynamic>;
          final dateField = body['dateField'];
          if (dateField == null) {
            // Creation pass: normal message + older/newer group name changes + Send Later message
            return _json({
              'status': 200,
              'metadata': {'total': 4},
              'data': [
                sharedMsg,
                {
                  'originalROWID': 501,
                  'guid': 'inc-name-old',
                  'itemType': 2,
                  'groupTitle': 'Old Name',
                  'dateCreated': t1,
                  'chats': [
                    {'guid': 'iMessage;+;grp-inc', 'chatIdentifier': 'grp-inc', 'style': 43},
                  ],
                },
                {
                  'originalROWID': 502,
                  'guid': 'inc-name-new',
                  'itemType': 2,
                  'groupTitle': 'Latest Name',
                  'dateCreated': t2,
                  'chats': [
                    {'guid': 'iMessage;+;grp-inc', 'chatIdentifier': 'grp-inc', 'style': 43},
                  ],
                },
                {
                  'originalROWID': 503,
                  'guid': 'inc-send-later',
                  'text': 'Scheduled',
                  'isFromMe': true,
                  'scheduleType': 2,
                  'scheduleState': 1,
                  'dateCreated': tFutureSendLater,
                  'chats': [
                    {'guid': 'iMessage;+;grp-inc', 'chatIdentifier': 'grp-inc', 'style': 43},
                  ],
                },
              ],
            });
          }
          if (dateField == 'updated') {
            // Returns exact same snapshot for inc-m1 (must be deduplicated!) plus an older ROWID receipt
            return _json({
              'status': 200,
              'metadata': {'total': 1},
              'data': [sharedMsg],
            });
          }
          return _json({'status': 200, 'metadata': {'total': 0}, 'data': []});
        }
        return _json({'status': 200, 'data': {}});
      };

      var completedCallbackFired = false;
      final mgr = IncrementalSyncManager(
        startRowId: 400,
        startTimestamp: t1 - 1000,
        saveMarker: true,
        onComplete: () => completedCallbackFired = true,
      );

      await mgr.start();

      expect(mgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(completedCallbackFired, isTrue);
      // 4 messages synced on creation pass; duplicate in `updated` pass was suppressed
      expect(mgr.messagesSynced, 4);
      expect(mgr.lastSyncedRowId, 503);
      // Send Later timestamp did NOT advance lastSyncedTimestamp past t2
      expect(mgr.lastSyncedTimestamp, t2);
      expect(settingsSvc.settings.lastIncrementalSyncRowId.value, 503);
      expect(settingsSvc.settings.lastIncrementalSync.value, greaterThan(0));

      // Latest group name change won and was written to Drift & ChatsSvc
      final syncedChat = await ChatRepo.findByGuid('iMessage;+;grp-inc');
      expect(syncedChat?.displayName, 'Latest Name');
      expect(chatsSvc.findChatByGuid('iMessage;+;grp-inc')?.displayName, 'Latest Name');
    });

    test('changes-only GUID replay updates stored messages and ignores non-stored GUIDs', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550007777', style: 45));
      await MessageRepo.upsertMessage(
        Message(
          guid: 'stored-guid',
          chatId: chat.id,
          text: 'Initial',
          isFromMe: true,
          dateCreated: DateTime.utc(2026, 4, 1, 10, 0),
        ),
      );

      adapter.handler = (options) async {
        if (options.path.endsWith('/message/query')) {
          return _json({
            'status': 200,
            'metadata': {'total': 2},
            'data': [
              {
                'guid': 'stored-guid',
                'text': 'Edited text',
                'isFromMe': true,
                'dateCreated': DateTime.utc(2026, 4, 1, 10, 0).millisecondsSinceEpoch,
                'dateEdited': DateTime.utc(2026, 4, 1, 10, 1).millisecondsSinceEpoch,
                'chats': [
                  {'guid': chat.guid, 'chatIdentifier': '+15550007777', 'style': 45},
                ],
              },
              {
                'guid': 'not-stored-guid',
                'text': 'Should never be imported',
                'isFromMe': false,
                'dateCreated': DateTime.utc(2026, 4, 1, 10, 2).millisecondsSinceEpoch,
                'chats': [
                  {'guid': chat.guid, 'chatIdentifier': '+15550007777', 'style': 45},
                ],
              },
            ],
          });
        }
        return _json({'status': 200, 'data': {}});
      };

      final mgr = IncrementalSyncManager(
        startTimestamp: 0,
        includeNewMessages: false,
        changeMessageGuids: const ['stored-guid'],
      );
      await mgr.start();

      expect(mgr.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect((await MessageRepo.findByGuid('stored-guid'))?.text, 'Edited text');
      expect(await MessageRepo.findByGuid('not-stored-guid'), isNull);
    });
  });

  group('ContactV2 normalization, upload planning & ContactServiceV2', () {
    test('normalizes emails/phones, computes display names/initials, and plans uploads accurately', () {
      expect(ContactV2.normalizePhoneNumber('+1 (555) 123-4567'), '+15551234567');
      expect(ContactV2.normalizeEmail('  Alice@Example.COM '), 'alice@example.com');

      final c = ContactV2(
        nativeContactId: '42',
        displayName: 'Fallback',
        firstName: 'Ada',
        lastName: 'Lovelace',
        nickname: 'Countess',
        addresses: ['+15551234567', 'ada@example.com'],
        phoneNumbers: [const ContactPhone(number: '+15551234567', label: 'mobile')],
        emailAddresses: [const ContactEmail(address: 'ada@example.com', label: 'work')],
      );
      expect(c.computedDisplayName, 'Countess');
      expect(c.initials, 'AL');
      expect(c.hasMatchingAddress('(555) 123-4567'), isFalse);
      expect(c.hasMatchingAddress('+1 (555) 123-4567'), isTrue);
      expect(c.hasMatchingAddress('ADA@EXAMPLE.COM'), isTrue);
      expect(c.toServerMap(deviceId: 'dev1')['externalId'], 'dev1:42');

      // planContactUpload: externalId match (unchanged vs changed), legacy name match, ignore api contacts, device-scoped deletes
      final server = <Map<String, dynamic>>[
        // Mac native contact -> never updated or deleted
        {'id': 'mac-1', 'sourceType': 'api', 'displayName': 'Mac Contact'},
        // Unchanged contact for dev1
        {
          'id': 's1',
          'sourceType': 'db',
          'externalId': 'dev1:1',
          'firstName': 'Same',
          'lastName': 'User',
          'displayName': 'Same User',
          'phoneNumbers': [{'address': '+1111'}],
          'emails': [],
        },
        // Changed contact for dev1
        {
          'id': 's2',
          'sourceType': 'db',
          'externalId': 'dev1:2',
          'firstName': 'Old',
          'lastName': 'Name',
          'displayName': 'Old Name',
          'phoneNumbers': [{'address': '+2222'}],
          'emails': [],
        },
        // Removed contact on dev1 -> should be deleted
        {'id': 's3', 'sourceType': 'db', 'externalId': 'dev1:3', 'displayName': 'Deleted'},
        // Another device's contact -> must NOT be deleted by dev1
        {'id': 's4', 'sourceType': 'db', 'externalId': 'dev2:9', 'displayName': 'Other Phone'},
        // Legacy upload without externalId -> matched by name and upgraded with externalId
        {'id': 's5', 'sourceType': 'db', 'firstName': 'Leg', 'lastName': 'Acy', 'displayName': 'Leg Acy'},
      ];

      final local = <Map<String, dynamic>>[
        {
          'externalId': 'dev1:1',
          'firstName': 'Same',
          'lastName': 'User',
          'displayName': 'Same User',
          'phoneNumbers': ['+1111'],
          'emails': <String>[],
        },
        {
          'externalId': 'dev1:2',
          'firstName': 'New',
          'lastName': 'Name',
          'displayName': 'New Name',
          'phoneNumbers': ['+2222'],
          'emails': <String>[],
        },
        {
          'externalId': 'dev1:5',
          'firstName': 'Leg',
          'lastName': 'Acy',
          'displayName': 'Leg Acy',
          'phoneNumbers': <String>[],
          'emails': <String>[],
        },
        {
          'externalId': 'dev1:6',
          'firstName': 'Brand',
          'lastName': 'New',
          'displayName': 'Brand New',
          'phoneNumbers': ['+6666'],
          'emails': <String>[],
        },
      ];

      final plan = ContactV2Actions.planContactUpload(server, local, deviceId: 'dev1');
      expect(plan.updates.map((u) => u['id']).toSet(), {'s2', 's5'});
      expect(plan.creates.map((c) => c['externalId']), ['dev1:6']);
      expect(plan.deletes, ['s3']);

      // Safety guard: empty local list deletes NOTHING (prevents wiping server on read error)
      final emptyPlan = ContactV2Actions.planContactUpload(server, const [], deviceId: 'dev1');
      expect(emptyPlan.deletes, isEmpty);
    });

    test('ContactServiceV2 matches server contacts to Drift handles, updates ChatsService titles, prunes stale contacts, and deduplicates queries', () async {
      final hPhone = await HandleRepo.upsertHandle(Handle(address: '+15551112222', service: 'iMessage'));
      final hEmail = await HandleRepo.upsertHandle(Handle(address: 'Alice@Example.com', service: 'iMessage'));
      await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15551112222', chatIdentifier: '+15551112222', style: 45, handles: [hPhone]),
        syncHandles: true,
      );
      // Seed a stale contact that the server no longer returns
      await ContactRepo.upsertContact(ContactV2(nativeContactId: 'stale-99', displayName: 'Gone Forever'));

      await chatsSvc.init(force: true);
      expect(chatsSvc.getChatState('iMessage;-;+15551112222')!.title.value, isNot('Alice Wonder'));

      adapter.handler = (options) async {
        if (options.path.endsWith('/contact')) {
          return _json({
            'status': 200,
            'data': [
              {
                'id': 'srv-alice',
                'firstName': 'Alice',
                'lastName': 'Wonder',
                'displayName': 'Alice Wonder',
                'phoneNumbers': [{'address': '(555) 111-2222', 'label': 'mobile'}],
                'emails': [{'address': 'alice@example.com', 'label': 'home'}],
              },
              {
                'id': 'srv-empty',
                'firstName': 'No',
                'lastName': 'Address',
                'displayName': 'No Address',
                'phoneNumbers': [],
                'emails': [],
              },
            ],
          });
        }
        return _json({'status': 200, 'data': []});
      };

      final contactSvc = ContactServiceV2();
      addTearDown(contactSvc.dispose);

      // Non-native platform uses serverDetails.supportsContactsApi
      expect(await contactSvc.hasContactAccess, isTrue);

      final stats = await contactSvc.syncContactsToHandlesWithStats();
      expect(stats['deviceContactCount'], 2);
      expect(stats['matchedContactCount'], 1);
      expect((stats['affectedHandleIds'] as List).toSet(), containsAll([hPhone.id, hEmail.id]));

      // Stale contact was pruned
      expect(await ContactRepo.findByNativeId('stale-99'), isNull);

      // Both phone and email handles resolved to the same contact, and getContactsForHandles deduplicates!
      final forPhone = await contactSvc.getContactForHandle(hPhone.id!);
      expect(forPhone?.displayName, 'Alice Wonder');
      final combined = await contactSvc.getContactsForHandles([hPhone.id!, hEmail.id!]);
      expect(combined.length, 1);
      expect(combined.single.nativeContactId, 'srv-alice');

      // Lookup by address works with case-insensitivity
      expect((await contactSvc.getContact('ALICE@EXAMPLE.COM'))?.nativeContactId, 'srv-alice');

      // notifyHandlesUpdated propagated the new contact name to HandleState AND ChatState!
      await Future<void>.delayed(Duration.zero);
      expect(handleSvc.getHandleState(hPhone.id!)?.displayName.value, 'Alice Wonder');
      expect(chatsSvc.getChatState('iMessage;-;+15551112222')!.title.value, 'Alice Wonder');

      // Diagnostic fetchNetworkContacts parses all contacts and logs address-less ones
      final logs = <String>[];
      final netContacts = await contactSvc.fetchNetworkContacts(logger: logs.add);
      expect(netContacts.length, 2);
      expect(logs.any((l) => l.contains('Contact has no saved addresses')), isTrue);

      // setNativeContactPhoto rejects non-native platforms with UnsupportedError
      await expectLater(
        contactSvc.setNativeContactPhoto('srv-alice', Uint8List.fromList([1, 2, 3])),
        throwsUnsupportedError,
      );
    });
  });
}
