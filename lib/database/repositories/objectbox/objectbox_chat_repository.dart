import 'dart:async';

import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/custom_group.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_mappers.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_worker.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';

/// Native ObjectBox repository for persisted [Chat] conversations and their participant handles.
class ObjectBoxChatRepository implements ChatRepository {
  final Store _store;

  ObjectBoxChatRepository(this._store);

  Box<obx.Chat> get _chatBox => _store.box<obx.Chat>();
  Box<obx.Handle> get _handleBox => _store.box<obx.Handle>();
  Box<obx.Message> get _messageBox => _store.box<obx.Message>();
  Box<obx.Attachment> get _attachmentBox => _store.box<obx.Attachment>();
  Box<obx.CustomGroup> get _customGroupBox => _store.box<obx.CustomGroup>();

  @override
  Future<List<Chat>> getActiveChats({int? limit, int? offset}) {
    return runObxReadOffMain(_store, _getActiveChatsTx, (limit: limit, offset: offset));
  }

  static List<Chat> _getActiveChatsTx(Store store, ({int? limit, int? offset}) args) {
    final query = store.box<obx.Chat>().query(Chat_.dateDeleted.isNull()).build();
    final List<obx.Chat> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }
    rows.sort(compareActiveObxChats);
    final sliced = _slice(rows, limit: args.limit, offset: args.offset);
    return hydrateObxChats(store, sliced);
  }

  @override
  Future<List<Chat>> getDeletedChats() {
    return runObxReadOffMain(_store, _getDeletedChatsTx, null);
  }

  static List<Chat> _getDeletedChatsTx(Store store, void _) {
    final builder = store.box<obx.Chat>().query(Chat_.dateDeleted.notNull())
      ..order(Chat_.dateDeleted, flags: Order.descending | Order.nullsLast);
    final query = builder.build();
    final List<obx.Chat> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }
    return hydrateObxChats(store, rows);
  }

  @override
  Future<List<Chat>> getAllChats() {
    return runObxReadOffMain(_store, _getAllChatsTx, null);
  }

  static List<Chat> _getAllChatsTx(Store store, void _) {
    final rows = store.box<obx.Chat>().getAll();
    rows.sort(compareActiveObxChats);
    return hydrateObxChats(store, rows);
  }

  @override
  Future<int> countActiveChats() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _chatBox.query(Chat_.dateDeleted.isNull()).build();
      try {
        return query.count();
      } finally {
        query.close();
      }
    });
  }

  @override
  Stream<int> watchActiveChatCount() {
    late StreamController<int> controller;
    StreamSubscription<Query<obx.Chat>>? subscription;
    Query<obx.Chat>? activeQuery;

    controller = StreamController<int>(
      onListen: () {
        subscription = _chatBox
            .query(Chat_.dateDeleted.isNull())
            .watch(triggerImmediately: true)
            .listen(
              (query) {
                activeQuery = query;
                if (!controller.isClosed) {
                  controller.add(query.count());
                }
              },
              onError: controller.addError,
              onDone: controller.close,
            );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        await subscription?.cancel();
        subscription = null;
        activeQuery?.close();
        activeQuery = null;
      },
    );

    return controller.stream.distinct();
  }

  @override
  Stream<Chat?> watchNewestActiveChat() {
    late StreamController<Chat?> controller;
    StreamSubscription<Query<obx.Chat>>? subscription;
    Query<obx.Chat>? activeQuery;

    controller = StreamController<Chat?>(
      onListen: () {
        final builder = _chatBox.query(Chat_.dateDeleted.isNull())..order(Chat_.id, flags: Order.descending);
        subscription = builder.watch(triggerImmediately: true).listen(
          (query) {
            activeQuery = query;
            if (!controller.isClosed) {
              final newest = _store.runInTransaction(TxMode.read, () {
                query.limit = 1;
                final row = query.findFirst();
                if (row == null) return null;
                return hydrateObxChats(_store, [row]).firstOrNull;
              });
              controller.add(newest);
            }
          },
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        await subscription?.cancel();
        subscription = null;
        activeQuery?.close();
        activeQuery = null;
      },
    );

    return controller.stream;
  }

  @override
  Future<List<Chat>> findActiveAfterId(int afterId) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _chatBox.query(Chat_.dateDeleted.isNull().and(Chat_.id.greaterThan(afterId)))
        ..order(Chat_.id);
      final query = builder.build();
      final List<obx.Chat> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxChats(_store, rows);
    });
  }

  @override
  Future<Chat?> findById(int id) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _chatBox.get(id);
      if (row == null) return null;
      return hydrateObxChats(_store, [row]).firstOrNull;
    });
  }

  @override
  Future<List<Chat>> findByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    return _store.runInTransaction(TxMode.read, () {
      final uniqueIds = ids.toSet().toList();
      final raw = _chatBox.getMany(uniqueIds).whereType<obx.Chat>().toList();
      if (raw.isEmpty) return const [];
      final hydrated = hydrateObxChats(_store, raw);
      final byId = {
        for (final c in hydrated)
          if (c.id != null) c.id!: c,
      };
      return [
        for (final id in ids)
          if (byId.containsKey(id)) byId[id]!,
      ];
    });
  }

  @override
  Future<Map<int, String>> findGuidsByIds(List<int> ids) async {
    if (ids.isEmpty) return const {};
    return _store.runInTransaction(TxMode.read, () {
      final uniqueIds = ids.toSet().toList();
      final rows = _chatBox.getMany(uniqueIds).whereType<obx.Chat>();
      return {
        for (final row in rows)
          if (row.id != null) row.id!: row.guid,
      };
    });
  }

  @override
  Future<List<int>> findChatIds({List<int>? ids, int limit = 15, int offset = 0}) async {
    return _store.runInTransaction(TxMode.read, () {
      if (ids != null && ids.isNotEmpty) {
        final query = _chatBox.query(Chat_.id.oneOf(ids)).build();
        try {
          query.offset = offset;
          query.limit = limit;
          return query.findIds();
        } finally {
          query.close();
        }
      }

      final builder = _chatBox.query(Chat_.dateDeleted.isNull())
        ..order(Chat_.dbOnlyLatestMessageDate, flags: Order.descending | Order.nullsLast);
      final query = builder.build();
      try {
        query.offset = offset;
        query.limit = limit;
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<Chat?> findByGuid(String guid) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _findRawByGuid(guid);
      if (row == null) return null;
      return hydrateObxChats(_store, [row]).firstOrNull;
    });
  }

  @override
  Future<Chat?> findByChatIdentifier(String identifier) async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _chatBox.query(Chat_.chatIdentifier.equals(identifier)).build();
      final List<obx.Chat> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      if (rows.isEmpty) return null;
      rows.sort((a, b) {
        final aDeleted = a.dateDeleted != null;
        final bDeleted = b.dateDeleted != null;
        if (aDeleted != bDeleted) return aDeleted ? 1 : -1;
        if (aDeleted && bDeleted) {
          final delCmp = a.dateDeleted!.compareTo(b.dateDeleted!);
          if (delCmp != 0) return delCmp;
        }
        final pinnedCmp = (b.isPinned == true ? 1 : 0).compareTo(a.isPinned == true ? 1 : 0);
        if (pinnedCmp != 0) return pinnedCmp;
        final aDate = a.dbOnlyLatestMessageDate?.millisecondsSinceEpoch;
        final bDate = b.dbOnlyLatestMessageDate?.millisecondsSinceEpoch;
        if (aDate != bDate) {
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return bDate.compareTo(aDate);
        }
        return (a.id ?? 0).compareTo(b.id ?? 0);
      });
      return hydrateObxChats(_store, [rows.first]).firstOrNull;
    });
  }

  @override
  Future<List<Chat>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    return _store.runInTransaction(TxMode.read, () {
      final query = _chatBox.query(Chat_.guid.oneOf(guids.toSet().toList())).build();
      final List<obx.Chat> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxChats(_store, rows);
    });
  }

  @override
  Future<List<Chat>> findByHandleAddress(String address, {bool includeDeleted = false}) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _chatBox.query(includeDeleted ? null : Chat_.dateDeleted.isNull());
      builder.linkMany(Chat_.handles, Handle_.address.equals(address));
      final query = builder.build();
      final List<obx.Chat> matched;
      try {
        matched = query.find();
      } finally {
        query.close();
      }

      final seenIds = <int>{};
      final uniqueChats = <obx.Chat>[];
      for (final row in matched) {
        final id = row.id;
        if (id != null && seenIds.add(id)) {
          uniqueChats.add(row);
        }
      }
      uniqueChats.sort(compareActiveObxChats);
      return hydrateObxChats(_store, uniqueChats);
    });
  }

  @override
  Future<Chat> upsertChat(Chat chat, {Set<ChatUpdateField>? updateFields, bool syncHandles = false}) async {
    final savedId = _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(chat.guid);

      if (existing == null) {
        final obxChat = chatToObx(chat, id: 0);
        if (syncHandles) {
          final resolvedHandles = _resolveOrInsertObxHandles(chat.handles);
          obxChat.handles.addAll(resolvedHandles);
        }
        return _chatBox.put(obxChat);
      }

      final chatId = existing.id!;
      bool shouldPut = false;

      if (updateFields == null) {
        applyChatFieldsToObx(existing, chat);
        shouldPut = true;
      } else {
        shouldPut = _applyUpdateFields(existing, chat, updateFields);
      }

      if (syncHandles) {
        final resolvedHandles = _resolveOrInsertObxHandles(chat.handles);
        existing.handles
          ..clear()
          ..addAll(resolvedHandles);
        shouldPut = true;
      }

      if (shouldPut) {
        _chatBox.put(existing);
      }
      return chatId;
    });

    chat.id = savedId;
    return (await findById(savedId))!;
  }

  @override
  Future<List<Chat>> bulkUpsertChats(List<Chat> chats) async {
    if (chats.isEmpty) return const [];

    _store.runInTransaction(TxMode.write, () {
      final guids = chats.map((c) => c.guid).toSet().toList();
      final query = _chatBox.query(Chat_.guid.oneOf(guids)).build();
      final existingByGuid = <String, obx.Chat>{};
      try {
        for (final row in query.find()) {
          existingByGuid[row.guid] = row;
        }
      } finally {
        query.close();
      }

      for (final chat in chats) {
        final existing = existingByGuid[chat.guid];
        if (existing != null) {
          applyChatFieldsToObx(existing, chat);
          _chatBox.put(existing);
          chat.id = existing.id;
        } else {
          final obxChat = chatToObx(chat, id: 0);
          final newId = _chatBox.put(obxChat);
          obxChat.id = newId;
          existingByGuid[chat.guid] = obxChat;
          chat.id = newId;
        }
      }
    });

    return chats;
  }

  @override
  Future<void> updateLatestMessage(int chatId, int? messageId, DateTime? latestDate) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _chatBox.get(chatId);
      if (existing == null) return;
      existing.dbLatestMessage.targetId = (messageId != null && messageId > 0) ? messageId : 0;
      existing.dbOnlyLatestMessageDate = latestDate;
      _chatBox.put(existing);
    });
  }

  @override
  Future<void> updatePinOrder(Map<int, int?> pinIndexesByChatId) async {
    if (pinIndexesByChatId.isEmpty) return;
    _store.runInTransaction(TxMode.write, () {
      final existing = _chatBox.getMany(pinIndexesByChatId.keys.toList()).whereType<obx.Chat>().toList();
      for (final chat in existing) {
        if (chat.id != null && pinIndexesByChatId.containsKey(chat.id)) {
          chat.pinIndex = pinIndexesByChatId[chat.id];
        }
      }
      if (existing.isNotEmpty) {
        _chatBox.putMany(existing);
      }
    });
  }

  @override
  Future<void> markAllRead(List<int> chatIds) async {
    if (chatIds.isEmpty) return;
    _store.runInTransaction(TxMode.write, () {
      final existing = _chatBox.getMany(chatIds.toSet().toList()).whereType<obx.Chat>().toList();
      for (final chat in existing) {
        chat.hasUnreadMessage = false;
      }
      if (existing.isNotEmpty) {
        _chatBox.putMany(existing);
      }
    });
  }

  @override
  Future<void> softDelete(String guid, DateTime deletedAt) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.dateDeleted = deletedAt;
      _chatBox.put(existing);
    });
  }

  @override
  Future<void> softDeleteAndMarkRead(String guid, DateTime deletedAt) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing
        ..dateDeleted = deletedAt
        ..hasUnreadMessage = false
        ..textFieldText = null
        ..textFieldRuns = null
        ..textFieldAttachments = [];
      _chatBox.put(existing);
    });
  }

  @override
  Future<void> unDelete(String guid) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.dateDeleted = null;
      _chatBox.put(existing);
    });
  }

  @override
  Future<void> deleteChat(int chatId) async {
    _store.runInTransaction(TxMode.write, () {
      final chat = _chatBox.get(chatId);
      if (chat == null) return;

      // Cascade-delete all messages belonging to this chat and their attachments.
      final msgQuery = _messageBox.query(Message_.chat.equals(chatId)).build();
      final List<obx.Message> messages;
      try {
        messages = msgQuery.find();
      } finally {
        msgQuery.close();
      }

      if (messages.isNotEmpty) {
        final attachmentIds = <int>[];
        final messageIds = <int>[];
        for (final msg in messages) {
          if (msg.id != null) {
            messageIds.add(msg.id!);
          }
          for (final att in msg.dbAttachments) {
            if (att.id != null) {
              attachmentIds.add(att.id!);
            }
          }
        }
        if (attachmentIds.isNotEmpty) {
          _attachmentBox.removeMany(attachmentIds);
        }
        if (messageIds.isNotEmpty) {
          _messageBox.removeMany(messageIds);
        }
      }

      // Unlink this chat from any custom groups.
      final linkedGroups = chat.customGroups.toList();
      for (final group in linkedGroups) {
        group.chats.removeWhere((c) => c.id == chatId);
        _customGroupBox.put(group);
      }

      _chatBox.remove(chatId);
    });
  }

  @override
  Future<void> clearTranscript(int chatId, {DateTime? deletedAt}) async {
    _store.runInTransaction(TxMode.write, () {
      final timestamp = deletedAt ?? DateTime.now().toUtc();
      final query = _messageBox.query(Message_.chat.equals(chatId).and(Message_.dateDeleted.isNull())).build();
      final List<obx.Message> messages;
      try {
        messages = query.find();
      } finally {
        query.close();
      }
      if (messages.isEmpty) return;
      for (final msg in messages) {
        msg.dateDeleted = timestamp;
      }
      _messageBox.putMany(messages);
    });
  }

  @override
  Future<void> setHandles(int chatId, List<int> handleIds) async {
    _store.runInTransaction(TxMode.write, () {
      final chat = _chatBox.get(chatId);
      if (chat == null) return;
      chat.handles.clear();
      if (handleIds.isNotEmpty) {
        final seen = <int>{};
        final orderedIds = [
          for (final id in handleIds)
            if (seen.add(id)) id,
        ];
        final resolved = _handleBox.getMany(orderedIds).whereType<obx.Handle>().toList();
        chat.handles.addAll(resolved);
      }
      _chatBox.put(chat);
    });
  }

  @override
  Future<int> linkHandleToEmptyChats(int handleId, String address) async {
    return _store.runInTransaction(TxMode.write, () {
      final handle = _handleBox.get(handleId);
      if (handle == null) return 0;

      final query = _chatBox
          .query(Chat_.chatIdentifier.equals(address).or(Chat_.guid.endsWith(';-;$address')))
          .build();
      final List<obx.Chat> matchingChats;
      try {
        matchingChats = query.find();
      } finally {
        query.close();
      }

      var updatedChatCount = 0;
      for (final chat in matchingChats) {
        if (chat.handles.isEmpty) {
          chat.handles.add(handle);
          _chatBox.put(chat);
          updatedChatCount++;
        }
      }
      return updatedChatCount;
    });
  }

  obx.Chat? _findRawByGuid(String guid) {
    final query = _chatBox.query(Chat_.guid.equals(guid)).build();
    try {
      query.limit = 1;
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  List<obx.Handle> _resolveOrInsertObxHandles(List<Handle> handles) {
    if (handles.isEmpty) return const [];

    final unresolvedKeys = <String>{
      for (final h in handles)
        if (h.id == null || h.id! <= 0) h.uniqueAddressAndService,
    }.toList();

    final existingByKey = <String, obx.Handle>{};
    if (unresolvedKeys.isNotEmpty) {
      final query = _handleBox.query(Handle_.uniqueAddressAndService.oneOf(unresolvedKeys)).build();
      try {
        for (final row in query.find()) {
          existingByKey[row.uniqueAddressAndService] = row;
        }
      } finally {
        query.close();
      }
    }

    final resolved = <obx.Handle>[];
    final seenIds = <int>{};
    for (final h in handles) {
      obx.Handle? obxHandle;
      if (h.id != null && h.id! > 0) {
        obxHandle = _handleBox.get(h.id!);
      }
      if (obxHandle == null) {
        obxHandle = existingByKey[h.uniqueAddressAndService];
        if (obxHandle == null && h.id != null && h.id! > 0) {
          // Stale h.id wasn't found by primary key; fall back to unique key lookup before inserting.
          final q = _handleBox.query(Handle_.uniqueAddressAndService.equals(h.uniqueAddressAndService)).build();
          try {
            q.limit = 1;
            obxHandle = q.findFirst();
          } finally {
            q.close();
          }
          if (obxHandle != null) {
            existingByKey[h.uniqueAddressAndService] = obxHandle;
          }
        }
      }
      if (obxHandle == null) {
        final created = handleToObx(h, id: 0);
        final insertedId = _handleBox.put(created);
        created.id = insertedId;
        existingByKey[created.uniqueAddressAndService] = created;
        obxHandle = created;
      }
      h.id = obxHandle.id;
      if (obxHandle.id != null && seenIds.add(obxHandle.id!)) {
        resolved.add(obxHandle);
      }
    }
    return resolved;
  }

  bool _applyUpdateFields(obx.Chat existing, Chat chat, Set<ChatUpdateField> fields) {
    if (fields.isEmpty) return false;

    for (final field in fields) {
      switch (field) {
        case ChatUpdateField.chatIdentifier:
          existing.chatIdentifier = chat.chatIdentifier;
        case ChatUpdateField.displayName:
          existing.displayName = chat.displayName;
        case ChatUpdateField.style:
          existing.style = chat.style;
        case ChatUpdateField.isArchived:
          existing.isArchived = chat.isArchived ?? false;
        case ChatUpdateField.isPinned:
          existing.isPinned = chat.isPinned ?? false;
        case ChatUpdateField.pinIndex:
          existing.pinIndex = chat.pinIndex;
        case ChatUpdateField.hasUnreadMessage:
          existing.hasUnreadMessage = chat.hasUnreadMessage ?? false;
        case ChatUpdateField.muteType:
          existing.muteType = chat.muteType;
        case ChatUpdateField.muteArgs:
          existing.muteArgs = chat.muteArgs;
        case ChatUpdateField.autoSendReadReceipts:
          existing.autoSendReadReceipts = chat.autoSendReadReceipts;
        case ChatUpdateField.autoSendTypingIndicators:
          existing.autoSendTypingIndicators = chat.autoSendTypingIndicators;
        case ChatUpdateField.textFieldText:
          existing.textFieldText = chat.textFieldText;
          existing.textFieldRuns = chat.textFieldRuns;
        case ChatUpdateField.textFieldAttachments:
          existing.textFieldAttachments = List<String>.of(chat.textFieldAttachments);
        case ChatUpdateField.latestMessage:
          final resolvedLatestId = chat.latestMessageId ?? chat.latestMessage?.id;
          final resolvedLatestDate = chat.latestMessageDate ?? chat.latestMessage?.dateCreated;
          existing.dbLatestMessage.targetId =
              (resolvedLatestId != null && resolvedLatestId > 0) ? resolvedLatestId : 0;
          existing.dbOnlyLatestMessageDate = resolvedLatestDate;
        case ChatUpdateField.dateDeleted:
          existing.dateDeleted = chat.dateDeleted;
        case ChatUpdateField.lockChatName:
          existing.lockChatName = chat.lockChatName;
        case ChatUpdateField.lockChatIcon:
          existing.lockChatIcon = chat.lockChatIcon;
        case ChatUpdateField.lastReadMessageGuid:
          existing.lastReadMessageGuid = chat.lastReadMessageGuid;
        case ChatUpdateField.customThemes:
          existing.customThemeLight = chat.customThemeLight;
          existing.customThemeDark = chat.customThemeDark;
        case ChatUpdateField.customAvatarPath:
          existing.customAvatarPath = chat.customAvatarPath;
        case ChatUpdateField.customBackgroundPath:
          existing.customBackgroundPath = chat.customBackgroundPath;
        case ChatUpdateField.wallpaperSettings:
          existing.wallpaperType = chat.wallpaperType;
          existing.dynamicWallpaperId = chat.dynamicWallpaperId;
          existing.dynamicWallpaperConfig = chat.dynamicWallpaperConfig;
        case ChatUpdateField.knownGroupPhotoGuid:
          existing.knownGroupPhotoGuid = chat.knownGroupPhotoGuid;
      }
    }

    return true;
  }

  static List<T> _slice<T>(List<T> items, {int? limit, int? offset}) {
    final start = (offset != null && offset > 0) ? offset : 0;
    if (start >= items.length) return const [];
    if (limit == null || limit < 0) {
      return start == 0 ? items : items.sublist(start);
    }
    final end = (start + limit < items.length) ? start + limit : items.length;
    return items.sublist(start, end);
  }
}
