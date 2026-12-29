import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/chat_selector_view/chat_selector_view.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/app/layouts/settings/pages/custom_groups/custom_groups_controller.dart';
import 'package:bluebubbles/app/layouts/settings/pages/server/custom_groups_backup.dart';
import 'package:flutter/material.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/custom_group_actions.dart';
import 'package:bluebubbles/services/backend/interfaces/custom_group_interface.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get_it/get_it.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = [];

  set handler(Future<ResponseBody> Function(RequestOptions options) next) => _handler = next;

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

ResponseBody _okJson([Map<String, dynamic> body = const {'status': 200, 'data': null}]) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json; charset=utf-8'],
  },
);

void main() {
  group('CustomGroupsService & CustomGroupActions against in-memory Drift', () {
    late CustomGroupsService customGroupsSvc;
    late EventDispatcher eventDispatcher;
    late ChatsService chatsSvc;

    setUp(() async {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        final settingsSvc = SettingsService()..settings = Settings();
        settingsSvc.initCompleted.complete();
        GetIt.I.registerSingleton<SettingsService>(settingsSvc);
      }
      if (!GetIt.I.isRegistered<HandleService>()) {
        GetIt.I.registerSingleton<HandleService>(HandleService());
      }
      eventDispatcher = EventDispatcher();
      if (!GetIt.I.isRegistered<EventDispatcher>()) {
        GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);
      }
      chatsSvc = ChatsService();
      if (!GetIt.I.isRegistered<ChatsService>()) {
        GetIt.I.registerSingleton<ChatsService>(chatsSvc);
      }
      customGroupsSvc = CustomGroupsService();
      if (!GetIt.I.isRegistered<CustomGroupsService>()) {
        GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);
      }

      await Database.init(testOverride: AppDatabase.inMemory());
    });

    tearDown(() async {
      customGroupsSvc.dispose();
      await Database.close();
      if (GetIt.I.isRegistered<CustomGroupsService>()) {
        GetIt.I.unregister<CustomGroupsService>();
      }
      if (GetIt.I.isRegistered<ChatsService>()) {
        GetIt.I.unregister<ChatsService>();
      }
      if (GetIt.I.isRegistered<EventDispatcher>()) {
        GetIt.I.unregister<EventDispatcher>();
      }
      if (GetIt.I.isRegistered<HandleService>()) {
        GetIt.I.unregister<HandleService>();
      }
      if (GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.unregister<SettingsService>();
      }
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('create, rename, duplicate validation, updateChats across overlapping groups, showUnreadBadge, reorder, and delete', () async {
      final c1 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;alice', chatIdentifier: 'alice'));
      final c2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;bob', chatIdentifier: 'bob'));
      final c3 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;carol', chatIdentifier: 'carol'));

      // Create with duplicate + unknown chatGuids — dedupes and ignores missing GUIDs
      final workId = await CustomGroupActions.create({
        'name': 'Work',
        'chatGuids': [c1.guid, c2.guid, c1.guid, 'iMessage;-;nonexistent'],
      });
      final familyId = await CustomGroupActions.create({
        'name': 'Family',
        'chatGuids': [c2.guid, c3.guid],
      });
      final vipId = await CustomGroupActions.create({
        'name': 'VIP',
        'chatGuids': <String>[],
      });

      // Duplicate name on create throws StateError
      await expectLater(
        CustomGroupActions.create({'name': 'Work', 'chatGuids': <String>[]}),
        throwsA(isA<StateError>()),
      );

      // Verify overlapping chat membership (c2 in both Work and Family)
      final work = await CustomGroupRepo.findById(workId);
      final family = await CustomGroupRepo.findById(familyId);
      expect(work!.chatIds, unorderedEquals([c1.id, c2.id]));
      expect(family!.chatIds, unorderedEquals([c2.id, c3.id]));

      // Rename to another group's name fails; rename to own name succeeds; rename missing ID fails
      await expectLater(
        CustomGroupActions.rename({'id': familyId, 'name': 'Work'}),
        throwsA(isA<StateError>()),
      );
      await CustomGroupActions.rename({'id': workId, 'name': 'Work'});
      await CustomGroupActions.rename({'id': workId, 'name': 'Office'});
      expect((await CustomGroupRepo.findById(workId))!.name, 'Office');
      // Renaming preserves chat memberships
      expect((await CustomGroupRepo.findById(workId))!.chatIds, unorderedEquals([c1.id, c2.id]));

      await expectLater(
        CustomGroupActions.rename({'id': 99999, 'name': 'Ghost'}),
        throwsA(isA<StateError>()),
      );

      // setShowUnreadBadge persists and preserves chats; throws for missing ID
      await CustomGroupActions.setShowUnreadBadge({'id': workId, 'value': false});
      final updatedBadge = await CustomGroupRepo.findById(workId);
      expect(updatedBadge!.showUnreadBadge, isFalse);
      expect(updatedBadge.chatIds, unorderedEquals([c1.id, c2.id]));
      await expectLater(
        CustomGroupActions.setShowUnreadBadge({'id': 99999, 'value': true}),
        throwsA(isA<StateError>()),
      );

      // updateChats replaces membership (including clearing to empty)
      await CustomGroupActions.updateChats({'id': workId, 'chatGuids': [c3.guid]});
      expect((await CustomGroupRepo.findById(workId))!.chatIds, [c3.id]);
      await CustomGroupActions.updateChats({'id': workId, 'chatGuids': <String>[]});
      expect((await CustomGroupRepo.findById(workId))!.chatIds, isEmpty);

      // Reorder persists sortOrder and updates getAllIds order
      await CustomGroupActions.reorder({'ids': [vipId, familyId, workId]});
      expect(await CustomGroupActions.getAllIds(null), [vipId, familyId, workId]);

      // Delete removes the group
      await CustomGroupActions.delete({'id': familyId});
      expect(await CustomGroupRepo.findById(familyId), isNull);
      expect(await CustomGroupActions.getAllIds(null), [vipId, workId]);
    });

    test('CustomGroupsService hydrates from ChatsSvc in-memory cache + DB fallback, reacts to events, prunes stale filter IDs, and cleans up on dispose', () async {
      final c1 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;mem-chat', chatIdentifier: 'mem-chat'));
      final c2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;db-only-chat', chatIdentifier: 'db-only-chat'));

      // Put ONLY c1 into ChatsSvc in-memory cache; c2 must fall back to ChatRepo.findByIds
      await chatsSvc.addChat(c1, immediate: true);

      final g1 = await CustomGroupInterface.create(name: 'Alpha', chatGuids: [c1.guid, c2.guid]);
      final g2 = await CustomGroupInterface.create(name: 'Beta', chatGuids: [c2.guid]);

      // Calling init() twice must not leak/duplicate event subscriptions
      await customGroupsSvc.init();
      await customGroupsSvc.init();

      expect(customGroupsSvc.groups.map((g) => g.name).toList(), ['Alpha', 'Beta']);
      final alpha = customGroupsSvc.groups.first;
      expect(alpha.chats.length, 2);
      // c1 came from in-memory ChatsSvc cache (same instance)
      expect(identical(alpha.chats.firstWhere((c) => c.id == c1.id), c1), isTrue);
      // c2 was fetched from Drift via ChatRepo.findByIds
      expect(alpha.chats.firstWhere((c) => c.id == c2.id).guid, c2.guid);

      // Select both groups in ChatsSvc filters, then delete g2 through CustomGroupInterface
      chatsSvc.chatListFilters.value = ChatListFilters(customGroupIds: {g1.id!, g2.id!});

      final updatedCompleter = Completer<void>();
      final sub = customGroupsSvc.groups.listen((list) {
        if (list.length == 1 && !updatedCompleter.isCompleted) {
          updatedCompleter.complete();
        }
      });

      await CustomGroupInterface.delete(id: g2.id!);
      await updatedCompleter.future.timeout(const Duration(seconds: 2));
      await sub.cancel();

      expect(customGroupsSvc.groups.map((g) => g.id).toList(), [g1.id]);
      // ChatsSvc.pruneStaleCustomGroupIds() dropped the deleted group ID
      expect(chatsSvc.chatListFilters.value.customGroupIds, {g1.id!});

      // After dispose(), further events no longer trigger refresh
      customGroupsSvc.dispose();
      await CustomGroupActions.create({'name': 'Gamma', 'chatGuids': <String>[]});
      eventDispatcher.emit('custom-groups-updated', null);
      await Future<void>.delayed(Duration.zero);
      expect(customGroupsSvc.groups.map((g) => g.name).toList(), ['Alpha']);
    });

    test('ChatRepo.findByIds preserves caller ID order, omits missing IDs, and handles empty list', () async {
      final a = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;order-a', chatIdentifier: 'order-a'));
      final b = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;order-b', chatIdentifier: 'order-b'));
      final c = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;order-c', chatIdentifier: 'order-c'));

      expect(await ChatRepo.findByIds(const []), isEmpty);

      final ordered = await ChatRepo.findByIds([c.id!, 999999, a.id!, b.id!]);
      expect(ordered.map((chat) => chat.id).toList(), [c.id, a.id, b.id]);
    });

    test('CustomGroupRepo.addChat / removeChat are idempotent and empty-name group round-trips cleanly', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;solo', chatIdentifier: 'solo'));
      final id = await CustomGroupActions.create({'name': '', 'chatGuids': <String>[]});

      await CustomGroupRepo.addChat(id, chat.id!);
      await CustomGroupRepo.addChat(id, chat.id!); // duplicate ignored
      expect((await CustomGroupRepo.findById(id))!.chatIds, [chat.id]);

      final removed = await CustomGroupRepo.removeChat(id, chat.id!);
      expect(removed, 1);
      expect(await CustomGroupRepo.removeChat(id, chat.id!), 0);
      expect((await CustomGroupRepo.findById(id))!.chatIds, isEmpty);
    });

    test('CustomGroupInterface, CustomGroupsController, and CustomGroupsBackup always hydrate group.chats after create & updateChats', () async {
      final c1 = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;cg-1', chatIdentifier: 'cg-1', displayName: 'Work Team'),
      );
      final c2 = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;cg-2', chatIdentifier: 'cg-2', displayName: 'Family Chat'),
      );
      await chatsSvc.addChat(c1, immediate: true);
      await chatsSvc.addChat(c2, immediate: true);

      // Creating an empty group then adding chats via updateChats must populate group.chats
      final created = await CustomGroupInterface.create(name: 'Favorites', chatGuids: const []);
      expect(created.chats, isEmpty);

      final updated = await CustomGroupInterface.updateChats(id: created.id!, chatGuids: [c1.guid, c2.guid]);
      expect(updated.chatIds, unorderedEquals([c1.id, c2.id]));
      expect(updated.chats.map((c) => c.guid), unorderedEquals([c1.guid, c2.guid]));

      // CustomGroupsController.loadGroups() (used by Material/Cupertino/Samsung panels) sees hydrated chats
      final ctrl = CustomGroupsController();
      await ctrl.loadGroups();
      expect(ctrl.groups, hasLength(1));
      expect(ctrl.groups.single.chats.map((c) => c.guid), unorderedEquals([c1.guid, c2.guid]));

      // Updating through controller reloads hydrated chats cleanly
      await ctrl.updateGroupChats(ctrl.groups.single, [c2.guid]);
      await ctrl.loadGroups();
      expect(ctrl.groups.single.chats.map((c) => c.guid), [c2.guid]);

      // CustomGroupsBackup.exportList() exports the hydrated chats (not empty)
      final exported = await CustomGroupsBackup.exportList();
      expect(exported, hasLength(1));
      expect(exported.single['chats'] as List, hasLength(1));

      ctrl.onClose();
    });

    testWidgets('ChatSelectorView multiSelect Done preserves selected chats outside the active search filter', (
      tester,
    ) async {
      final registeredFs = !GetIt.I.isRegistered<FilesystemService>();
      if (registeredFs) {
        GetIt.I.registerSingleton<FilesystemService>(FilesystemService());
      }
      final registeredThemes = !GetIt.I.isRegistered<ThemesService>();
      if (registeredThemes) {
        GetIt.I.registerSingleton<ThemesService>(ThemesService());
      }
      final registeredHandles = !GetIt.I.isRegistered<HandleService>();
      if (registeredHandles) {
        GetIt.I.registerSingleton<HandleService>(HandleService());
      }
      addTearDown(() {
        if (registeredHandles && GetIt.I.isRegistered<HandleService>()) {
          GetIt.I.unregister<HandleService>();
        }
        if (registeredThemes && GetIt.I.isRegistered<ThemesService>()) {
          GetIt.I.unregister<ThemesService>();
        }
        if (registeredFs && GetIt.I.isRegistered<FilesystemService>()) {
          GetIt.I.unregister<FilesystemService>();
        }
      });
      final c1 = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;sel-alpha', chatIdentifier: 'sel-alpha', displayName: 'Alpha Friends'),
      );
      final c2 = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;sel-beta', chatIdentifier: 'sel-beta', displayName: 'Beta Squad'),
      );
      await chatsSvc.addChat(c1, immediate: true);
      await chatsSvc.addChat(c2, immediate: true);
      if (!chatsSvc.loadedAllChats.isCompleted) {
        chatsSvc.loadedAllChats.complete();
      }

      List<Chat>? callbackResult;
      List<Chat>? poppedResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedResult = await Navigator.of(context).push<List<Chat>>(
                    MaterialPageRoute(
                      builder: (_) => ChatSelectorView(
                        multiSelect: true,
                        onMultiSelect: (chats) => callbackResult = chats,
                      ),
                    ),
                  );
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      // 1. Select Alpha Friends
      await tester.tap(find.byKey(ValueKey(c1.guid)));
      await tester.pump();

      // 2. Search for "Beta" so Alpha Friends is no longer in filteredChats
      await tester.enterText(find.byType(TextField), 'Beta');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(c1.guid)), findsNothing);
      expect(find.byKey(ValueKey(c2.guid)), findsOneWidget);

      // 3. Select Beta Squad and tap Done while search filter is still active
      await tester.tap(find.byKey(ValueKey(c2.guid)));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(callbackResult?.map((c) => c.guid), unorderedEquals([c1.guid, c2.guid]));
      expect(poppedResult?.map((c) => c.guid), unorderedEquals([c1.guid, c2.guid]));
    });
  });

  group('TypingIndicatorService', () {
    late _RecordingAdapter adapter;
    late TypingIndicatorService typingSvc;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        final settingsSvc = SettingsService()..settings = Settings();
        settingsSvc.settings.serverAddress.value = 'https://test.bluebubbles.local';
        settingsSvc.settings.guidAuthKey.value = 'test-pass';
        settingsSvc.initCompleted.complete();
        GetIt.I.registerSingleton<SettingsService>(settingsSvc);
      }

      adapter = _RecordingAdapter((_) async => _okJson());
      final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = adapter;
      final httpSvc = HttpService()
        ..dio = dio
        ..originOverride = 'https://test.bluebubbles.local';
      httpSvc.chat = ChatApi(httpSvc);
      if (!GetIt.I.isRegistered<HttpService>()) {
        GetIt.I.registerSingleton<HttpService>(httpSvc);
      }

      typingSvc = TypingIndicatorService();
      if (!GetIt.I.isRegistered<TypingIndicatorService>()) {
        GetIt.I.registerSingleton<TypingIndicatorService>(typingSvc);
      }
    });

    tearDown(() {
      if (GetIt.I.isRegistered<TypingIndicatorService>()) {
        GetIt.I.unregister<TypingIndicatorService>();
      }
      if (GetIt.I.isRegistered<HttpService>()) {
        GetIt.I.unregister<HttpService>();
      }
      if (GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.unregister<SettingsService>();
      }
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('startTyping and stopTyping toggle isTyping and hit POST/DELETE /chat/:guid/typing', () async {
      expect(typingSvc.isTyping, isFalse);

      await typingSvc.startTyping('iMessage;-;chatA');
      expect(typingSvc.isTyping, isTrue);
      expect(adapter.requests.length, 1);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, endsWith('/api/v1/chat/iMessage;-;chatA/typing'));

      await typingSvc.stopTyping('iMessage;-;chatA');
      expect(typingSvc.isTyping, isFalse);
      expect(adapter.requests.length, 2);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, endsWith('/api/v1/chat/iMessage;-;chatA/typing'));
    });

    test('multi-chat switching preserves active typing state when stopping a non-active chat, and stopAllTyping clears the active chat once', () async {
      await typingSvc.startTyping('iMessage;-;chatA');
      await typingSvc.startTyping('iMessage;-;chatB');
      expect(typingSvc.isTyping, isTrue);

      // Stopping chatA sends DELETE for chatA, but active typing chat is still chatB
      await typingSvc.stopTyping('iMessage;-;chatA');
      expect(typingSvc.isTyping, isTrue);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, endsWith('/api/v1/chat/iMessage;-;chatA/typing'));

      // Concurrent stopAllTyping calls only issue a single DELETE for chatB (re-entrancy safe)
      final gate = Completer<ResponseBody>();
      adapter.handler = (_) => gate.future;
      final f1 = typingSvc.stopAllTyping();
      final f2 = typingSvc.stopAllTyping();
      expect(typingSvc.isTyping, isFalse);
      gate.complete(_okJson());
      await Future.wait([f1, f2]);

      final deleteRequests = adapter.requests.where((r) => r.method == 'DELETE').toList();
      expect(deleteRequests.length, 2);
      expect(deleteRequests.last.path, endsWith('/api/v1/chat/iMessage;-;chatB/typing'));

      // Subsequent stopAllTyping when idle makes zero HTTP calls
      final countBefore = adapter.requests.length;
      await typingSvc.stopAllTyping();
      expect(adapter.requests.length, countBefore);
    });

    test('propagates server errors from startTyping and stopTyping', () async {
      adapter.handler = (_) async => ResponseBody.fromString(
        jsonEncode({'status': 500, 'error': {'message': 'Private API unavailable'}}),
        500,
        headers: {
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        },
      );

      await expectLater(typingSvc.startTyping('iMessage;-;chatErr'), throwsA(isA<Response>()));
      await expectLater(typingSvc.stopTyping('iMessage;-;chatErr'), throwsA(isA<Response>()));
    });
  });
}
