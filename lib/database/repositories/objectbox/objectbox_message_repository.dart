import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_mappers.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_worker.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';

/// Native ObjectBox repository for persisted [Message] rows, text search, and batched hydration.
class ObjectBoxMessageRepository implements MessageRepository {
  final Store _store;

  ObjectBoxMessageRepository(this._store);

  Box<obx.Message> get _messageBox => _store.box<obx.Message>();
  Box<obx.Attachment> get _attachmentBox => _store.box<obx.Attachment>();
  Box<obx.Chat> get _chatBox => _store.box<obx.Chat>();

  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static const Set<String> _reactionAssociatedTypes = {
    'love',
    'like',
    'dislike',
    'laugh',
    'emphasize',
    'question',
    '-love',
    '-like',
    '-dislike',
    '-laugh',
    '-emphasize',
    '-question',
    '2000',
    '2001',
    '2002',
    '2003',
    '2004',
    '2005',
    '2006',
    '2007',
    '3000',
    '3001',
    '3002',
    '3003',
    '3004',
    '3005',
    '3006',
    '3007',
    'sticker',
    '1000',
    '4000',
    '4001',
  };

  @override
  Future<List<Message>> getMessagesForChat(
    int chatId, {
    int limit = 25,
    int offset = 0,
    bool includeDeleted = false,
    bool includeSendLater = true,
  }) {
    return runObxReadOffMain(
      _store,
      _getMessagesForChatTx,
      (
        chatId: chatId,
        limit: limit,
        offset: offset,
        includeDeleted: includeDeleted,
        includeSendLater: includeSendLater,
      ),
    );
  }

  static List<Message> _getMessagesForChatTx(
    Store store,
    ({int chatId, int limit, int offset, bool includeDeleted, bool includeSendLater}) args,
  ) {
    Condition<obx.Message> cond = Message_.chat.equals(args.chatId);
    if (!args.includeDeleted) {
      cond = cond.and(Message_.dateDeleted.isNull());
    }
    if (!args.includeSendLater) {
      cond = cond.and(
        Message_.scheduleType.isNull().or(Message_.scheduleType.notEquals(Message.sendLaterType)),
      );
    }

    final builder = store.box<obx.Message>().query(cond)
      ..order(Message_.dateCreated, flags: Order.descending | Order.nullsLast);
    final query = builder.build();
    final List<obx.Message> rows;
    try {
      query.offset = args.offset;
      query.limit = args.limit;
      rows = query.find();
    } finally {
      query.close();
    }
    return hydrateObxMessages(store, rows);
  }

  @override
  Future<List<int>> findIdsForChat(
    int chatId, {
    int offset = 0,
    int limit = 25,
    bool includeDeleted = false,
    int? since,
    int? searchAround,
  }) async {
    return _store.runInTransaction(TxMode.read, () {
      if (searchAround == null) {
        Condition<obx.Message> cond = Message_.chat.equals(chatId).and(Message_.dateCreated.notNull());
        if (!includeDeleted) {
          cond = cond.and(Message_.dateDeleted.isNull());
        }
        if (since != null) {
          cond = cond.and(Message_.dateCreated.greaterOrEqual(since));
        }

        final builder = _messageBox.query(cond)..order(Message_.dateCreated, flags: Order.descending);
        final query = builder.build();
        try {
          if (since == null) {
            query.offset = offset;
            query.limit = limit;
          } else if (offset > 0) {
            query.offset = offset;
          }
          return query.findIds();
        } finally {
          query.close();
        }
      }

      Condition<obx.Message> beforeCond = Message_.chat
          .equals(chatId)
          .and(Message_.dateCreated.notNull())
          .and(Message_.dateCreated.lessThan(searchAround));
      if (!includeDeleted) {
        beforeCond = beforeCond.and(Message_.dateDeleted.isNull());
      }

      final beforeBuilder = _messageBox.query(beforeCond)..order(Message_.dateCreated, flags: Order.descending);
      final beforeQuery = beforeBuilder.build();
      final List<int> beforeIds;
      try {
        beforeQuery.limit = limit;
        beforeIds = beforeQuery.findIds();
      } finally {
        beforeQuery.close();
      }

      Condition<obx.Message> afterCond = Message_.chat
          .equals(chatId)
          .and(Message_.dateCreated.notNull())
          .and(Message_.dateCreated.greaterThan(searchAround));
      if (!includeDeleted) {
        afterCond = afterCond.and(Message_.dateDeleted.isNull());
      }

      final afterBuilder = _messageBox.query(afterCond)..order(Message_.dateCreated);
      final afterQuery = afterBuilder.build();
      final List<int> afterIds;
      try {
        afterQuery.limit = limit;
        afterIds = afterQuery.findIds();
      } finally {
        afterQuery.close();
      }

      return [...beforeIds, ...afterIds];
    });
  }

  @override
  Future<List<Message>> findAroundTimestamp(int chatId, DateTime target, {int before = 25, int after = 25}) async {
    return _store.runInTransaction(TxMode.read, () {
      final targetMs = target.millisecondsSinceEpoch;

      final beforeBuilder = _messageBox.query(
        Message_.chat
            .equals(chatId)
            .and(Message_.dateDeleted.isNull())
            .and(Message_.dateCreated.notNull())
            .and(Message_.dateCreated.lessThan(targetMs)),
      )..order(Message_.dateCreated, flags: Order.descending);
      final beforeQuery = beforeBuilder.build();
      final List<int> beforeIds;
      try {
        beforeQuery.limit = before;
        beforeIds = beforeQuery.findIds();
      } finally {
        beforeQuery.close();
      }

      final afterBuilder = _messageBox.query(
        Message_.chat
            .equals(chatId)
            .and(Message_.dateDeleted.isNull())
            .and(Message_.dateCreated.notNull())
            .and(Message_.dateCreated.greaterThan(targetMs)),
      )..order(Message_.dateCreated);
      final afterQuery = afterBuilder.build();
      final List<int> afterIds;
      try {
        afterQuery.limit = after;
        afterIds = afterQuery.findIds();
      } finally {
        afterQuery.close();
      }

      final ids = [...beforeIds, ...afterIds];
      if (ids.isEmpty) return const [];
      final rows = _messageBox.getMany(ids).whereType<obx.Message>().toList();
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<int> countNewerInChat(int chatId, DateTime after) async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox
          .query(
            Message_.chat
                .equals(chatId)
                .and(Message_.dateDeleted.isNull())
                .and(Message_.dateCreated.notNull())
                .and(Message_.dateCreated.greaterThan(after.millisecondsSinceEpoch)),
          )
          .build();
      try {
        return query.count();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<int>> findAllIds() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox.query().build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<String>> findAllNonNullGuids() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox.query(Message_.guid.notNull()).build();
      try {
        final propQuery = query.property(Message_.guid);
        try {
          return propQuery.find();
        } finally {
          propQuery.close();
        }
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<Message>> findCreatedAfter(DateTime after) async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox.query(Message_.dateCreated.greaterThan(after.millisecondsSinceEpoch)).build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      if (rows.isEmpty) return const [];
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<List<int>> findChatlessMetadataMessageIds() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox
          .query(
            Message_.chat.equals(0).and(
              Message_.dbMetadata
                  .contains('FetchedAt', caseSensitive: false)
                  .or(Message_.dbMetadata.contains('Md5', caseSensitive: false)),
            ),
          )
          .build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<int>> findIdsByBalloonBundleSubstring(
    String substring, {
    String? associatedMessageType,
    bool requireGuid = false,
  }) async {
    return _store.runInTransaction(TxMode.read, () {
      Condition<obx.Message> cond = Message_.balloonBundleId.contains(substring, caseSensitive: false);
      if (associatedMessageType != null) {
        cond = cond.and(Message_.associatedMessageType.equals(associatedMessageType));
      }
      if (requireGuid) {
        cond = cond.and(Message_.guid.notNull());
      }
      final query = _messageBox.query(cond).build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<int>> findPlacedStickerIds() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox
          .query(Message_.associatedMessageType.equals('sticker').and(Message_.guid.notNull()))
          .build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<int>> findEmojiReactionIdsMissingEmoji() async {
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox
          .query(
            Message_.associatedMessageType
                .oneOf(const ['2006', '3006'])
                .and(Message_.associatedMessageEmoji.isNull())
                .and(Message_.guid.notNull()),
          )
          .build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<Message?> findById(int id) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _messageBox.get(id);
      if (row == null) return null;
      return hydrateObxMessages(_store, [row]).firstOrNull;
    });
  }

  @override
  Future<List<Message>> findManyByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    return _store.runInTransaction(TxMode.read, () {
      final rows = _messageBox.getMany(ids).whereType<obx.Message>().toList();
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<Message?> findByGuid(String guid) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _findRawByGuid(guid);
      if (row == null) return null;
      return hydrateObxMessages(_store, [row]).firstOrNull;
    });
  }

  @override
  Future<List<Message>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox.query(Message_.guid.oneOf(guids.toSet().toList())).build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<Set<String>> findExistingGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    return _store.runInTransaction(TxMode.read, () {
      final query = _messageBox.query(Message_.guid.oneOf(guids.toSet().toList())).build();
      try {
        final propQuery = query.property(Message_.guid);
        try {
          return propQuery.find().toSet();
        } finally {
          propQuery.close();
        }
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<Message?> findLatestForChat(int chatId, {bool excludeSendLater = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      Condition<obx.Message> cond = Message_.chat.equals(chatId).and(Message_.dateDeleted.isNull());
      if (excludeSendLater) {
        cond = cond.and(
          Message_.scheduleType.isNull().or(Message_.scheduleType.notEquals(Message.sendLaterType)),
        );
      }

      final builder = _messageBox.query(cond)
        ..order(Message_.dateCreated, flags: Order.descending | Order.nullsLast);
      final query = builder.build();
      final obx.Message? row;
      try {
        query.limit = 1;
        row = query.findFirst();
      } finally {
        query.close();
      }
      if (row == null) return null;
      return hydrateObxMessages(_store, [row]).firstOrNull;
    });
  }

  @override
  Future<List<Message>> findByAssociatedGuid(String associatedGuid) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _messageBox.query(Message_.associatedMessageGuid.equals(associatedGuid))
        ..order(Message_.dateCreated);
      final query = builder.build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<Map<String, List<Message>>> findAssociatedMessagesForGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    return _store.runInTransaction(TxMode.read, () {
      final builder = _messageBox.query(Message_.associatedMessageGuid.oneOf(guids.toSet().toList()))
        ..order(Message_.dateCreated);
      final query = builder.build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }

      final hydrated = hydrateObxMessages(_store, rows);
      final grouped = <String, List<Message>>{};
      for (final msg in hydrated) {
        final key = msg.associatedMessageGuid;
        if (key != null) {
          (grouped[key] ??= <Message>[]).add(msg);
        }
      }
      return grouped;
    });
  }

  @override
  Future<List<Message>> findByThreadOriginator(
    String rootGuid, {
    bool includeOriginator = false,
    bool includeAssociated = false,
  }) async {
    return _store.runInTransaction(TxMode.read, () {
      Condition<obx.Message> match = Message_.threadOriginatorGuid.equals(rootGuid);
      if (includeOriginator) {
        match = match.or(Message_.guid.equals(rootGuid));
      }
      if (includeAssociated) {
        match = match.or(Message_.associatedMessageGuid.equals(rootGuid));
      }

      final builder = _messageBox.query(match.and(Message_.dateDeleted.isNull()))..order(Message_.dateCreated);
      final query = builder.build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<List<Message>> findBookmarked({int? chatId}) {
    return runObxReadOffMain(_store, _findBookmarkedTx, chatId);
  }

  static List<Message> _findBookmarkedTx(Store store, int? chatId) {
    Condition<obx.Message> cond = Message_.isBookmarked.equals(true).and(Message_.dateDeleted.isNull());
    if (chatId != null) {
      cond = cond.and(Message_.chat.equals(chatId));
    }

    final builder = store.box<obx.Message>().query(cond)
      ..order(Message_.dateCreated, flags: Order.descending | Order.nullsLast);
    final query = builder.build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }
    return hydrateObxMessages(store, rows);
  }

  @override
  Future<List<Message>> findSendLaterMessages({bool includeDeleted = false}) async {
    return _store.runInTransaction(TxMode.read, () {
      Condition<obx.Message> cond = Message_.scheduleType.equals(Message.sendLaterType);
      if (!includeDeleted) {
        cond = cond.and(Message_.dateDeleted.isNull());
      }

      final builder = _messageBox.query(cond)..order(Message_.dateCreated);
      final query = builder.build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxMessages(_store, rows);
    });
  }

  @override
  Future<List<Message>> findMessagesWithLinks(int chatId, {int limit = 50, int offset = 0}) {
    return runObxReadOffMain(_store, _findMessagesWithLinksTx, (chatId: chatId, limit: limit, offset: offset));
  }

  static List<Message> _findMessagesWithLinksTx(Store store, ({int chatId, int limit, int offset}) args) {
    final urlMatch = Message_.balloonBundleId
        .contains('URLBalloonProvider', caseSensitive: false)
        .or(
          Message_.hasDdResults.equals(true).and(
            Message_.text
                .contains('http://', caseSensitive: false)
                .or(Message_.text.contains('https://', caseSensitive: false))
                .or(Message_.text.contains('www.', caseSensitive: false)),
          ),
        );

    final builder = store.box<obx.Message>().query(
      Message_.chat.equals(args.chatId).and(Message_.dateDeleted.isNull()).and(urlMatch),
    )..order(Message_.dateCreated, flags: Order.descending | Order.nullsLast);
    final query = builder.build();
    final List<obx.Message> rows;
    try {
      query.offset = args.offset;
      query.limit = args.limit;
      rows = query.find();
    } finally {
      query.close();
    }
    return hydrateObxMessages(store, rows);
  }

  @override
  Future<List<Message>> searchMessages(
    String query, {
    int? chatId,
    bool excludeReactions = false,
    bool? isFromMe,
    int? handleFk,
    int? handleId,
    int? sinceMs,
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit <= 0) return const [];
    final cleaned = query.replaceAll('"', ' ').replaceAll('\u0000', ' ').trim();
    if (cleaned.isEmpty) return const [];
    final tokens = cleaned.split(_whitespacePattern).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];

    return runObxReadOffMain(
      _store,
      _searchMessagesTx,
      (
        tokens: tokens,
        chatId: chatId,
        excludeReactions: excludeReactions,
        isFromMe: isFromMe,
        handleFk: handleFk,
        handleId: handleId,
        sinceMs: sinceMs,
        limit: limit,
        offset: offset,
      ),
    );
  }

  static List<Message> _searchMessagesTx(
    Store store,
    ({
      List<String> tokens,
      int? chatId,
      bool excludeReactions,
      bool? isFromMe,
      int? handleFk,
      int? handleId,
      int? sinceMs,
      int limit,
      int offset,
    })
    args,
  ) {
    Condition<obx.Message> cond = Message_.dateDeleted.isNull();
    if (args.chatId != null) {
      cond = cond.and(Message_.chat.equals(args.chatId!));
    }
    if (args.isFromMe != null) {
      cond = cond.and(Message_.isFromMe.equals(args.isFromMe!));
    }
    if (args.handleFk != null && args.handleId != null) {
      cond = cond.and(Message_.handleRelation.equals(args.handleFk!).or(Message_.handleId.equals(args.handleId!)));
    } else if (args.handleFk != null) {
      cond = cond.and(Message_.handleRelation.equals(args.handleFk!));
    } else if (args.handleId != null) {
      cond = cond.and(Message_.handleId.equals(args.handleId!));
    }
    if (args.sinceMs != null) {
      cond = cond.and(Message_.dateCreated.notNull().and(Message_.dateCreated.greaterOrEqual(args.sinceMs!)));
    }
    for (final token in args.tokens) {
      cond = cond.and(
        Message_.text
            .contains(token, caseSensitive: false)
            .or(Message_.subject.contains(token, caseSensitive: false)),
      );
    }

    final builder = store.box<obx.Message>().query(cond)
      ..order(Message_.dateCreated, flags: Order.descending | Order.nullsLast);
    final obxQuery = builder.build();
    final List<obx.Message> rows;
    try {
      if (!args.excludeReactions) {
        obxQuery.offset = args.offset;
        obxQuery.limit = args.limit;
        rows = obxQuery.find();
      } else {
        final candidates = obxQuery.find();
        final filtered = <obx.Message>[];
        var skipped = 0;
        for (final row in candidates) {
          final isReaction =
              row.associatedMessageGuid != null &&
              row.associatedMessageType != null &&
              _reactionAssociatedTypes.contains(row.associatedMessageType);
          if (isReaction) continue;
          if (skipped < args.offset) {
            skipped++;
            continue;
          }
          filtered.add(row);
          if (filtered.length >= args.limit) break;
        }
        rows = filtered;
      }
    } finally {
      obxQuery.close();
    }
    return hydrateObxMessages(store, rows, includeChat: true);
  }

  @override
  Future<Message> upsertMessage(Message message) async {
    final savedId = _store.runInTransaction(TxMode.write, () {
      obx.Message? existing;
      if (message.guid != null) {
        existing = _findRawByGuid(message.guid!);
      } else if (message.id != null && message.id! > 0) {
        existing = _messageBox.get(message.id!);
      }

      if (existing != null) {
        final effectiveChatId = message.chatId ?? message.chat?.id ?? _targetOrNull(existing.chat.targetId);
        final effectiveHandleFk =
            message.handleFk ?? message.handle?.id ?? _targetOrNull(existing.handleRelation.targetId);
        final obxMsg = messageToObx(
          message,
          id: existing.id!,
          chatId: effectiveChatId,
          handleFk: effectiveHandleFk,
        );
        return _messageBox.put(obxMsg);
      }

      return _messageBox.put(messageToObx(message, id: 0));
    });

    message.id = savedId;
    return (await findById(savedId))!;
  }

  @override
  Future<List<Message>> bulkUpsertMessages(List<Message> messages) async {
    if (messages.isEmpty) return const [];

    _store.runInTransaction(TxMode.write, () {
      final guids = <String>{for (final m in messages) ?m.guid}.toList();
      final existingByGuid = <String, ({int id, int? chatId, int? handleFk})>{};

      if (guids.isNotEmpty) {
        final query = _messageBox.query(Message_.guid.oneOf(guids)).build();
        try {
          for (final row in query.find()) {
            final id = row.id;
            final guid = row.guid;
            if (id != null && guid != null) {
              existingByGuid[guid] = (
                id: id,
                chatId: _targetOrNull(row.chat.targetId),
                handleFk: _targetOrNull(row.handleRelation.targetId),
              );
            }
          }
        } finally {
          query.close();
        }
      }

      final toPut = <obx.Message>[];
      final toPutEntities = <Message>[];
      final pendingByGuid = <String, int>{};

      for (final message in messages) {
        final guid = message.guid;
        if (guid == null) {
          if (message.id != null && message.id! > 0) {
            final existingRow = _messageBox.get(message.id!);
            if (existingRow != null) {
              final effectiveChatId = message.chatId ?? message.chat?.id ?? _targetOrNull(existingRow.chat.targetId);
              final effectiveHandleFk =
                  message.handleFk ?? message.handle?.id ?? _targetOrNull(existingRow.handleRelation.targetId);
              toPut.add(
                messageToObx(
                  message,
                  id: existingRow.id!,
                  chatId: effectiveChatId,
                  handleFk: effectiveHandleFk,
                ),
              );
              toPutEntities.add(message);
              continue;
            }
          }
          toPut.add(messageToObx(message, id: 0));
          toPutEntities.add(message);
          continue;
        }

        final existing = existingByGuid[guid];
        if (existing != null) {
          final effectiveChatId = message.chatId ?? message.chat?.id ?? existing.chatId;
          final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? existing.handleFk;
          final obxMsg = messageToObx(
            message,
            id: existing.id,
            chatId: effectiveChatId,
            handleFk: effectiveHandleFk,
          );
          final prevIdx = pendingByGuid[guid];
          if (prevIdx != null) {
            toPut[prevIdx] = obxMsg;
          } else {
            pendingByGuid[guid] = toPut.length;
            toPut.add(obxMsg);
            toPutEntities.add(message);
          }
          message.id = existing.id;
          existingByGuid[guid] = (id: existing.id, chatId: effectiveChatId, handleFk: effectiveHandleFk);
        } else {
          final prevIdx = pendingByGuid[guid];
          if (prevIdx != null) {
            final prevObx = toPut[prevIdx];
            final effectiveChatId = message.chatId ?? message.chat?.id ?? _targetOrNull(prevObx.chat.targetId);
            final effectiveHandleFk =
                message.handleFk ?? message.handle?.id ?? _targetOrNull(prevObx.handleRelation.targetId);
            toPut[prevIdx] = messageToObx(message, id: 0, chatId: effectiveChatId, handleFk: effectiveHandleFk);
          } else {
            pendingByGuid[guid] = toPut.length;
            toPut.add(messageToObx(message, id: 0));
            toPutEntities.add(message);
          }
        }
      }

      if (toPut.isNotEmpty) {
        final assignedIds = _messageBox.putMany(toPut);
        final idByGuid = <String, int>{};
        for (var i = 0; i < toPutEntities.length; i++) {
          toPutEntities[i].id = assignedIds[i];
          final g = toPutEntities[i].guid;
          if (g != null) idByGuid[g] = assignedIds[i];
        }
        for (final message in messages) {
          if (message.guid != null && idByGuid.containsKey(message.guid)) {
            message.id = idByGuid[message.guid!];
          }
        }
      }
    });

    return messages;
  }

  @override
  Future<Message?> replaceMessage(String oldGuid, Message replacement) async {
    final targetId = _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(oldGuid);
      if (existing == null) return null;

      obx.Message? conflicting;
      if (replacement.guid != null && replacement.guid != oldGuid) {
        conflicting = _findRawByGuid(replacement.guid!);
      }

      if (conflicting != null && conflicting.id != existing.id) {
        final effectiveChatId =
            replacement.chatId ??
            replacement.chat?.id ??
            _targetOrNull(conflicting.chat.targetId) ??
            _targetOrNull(existing.chat.targetId);
        final effectiveHandleFk =
            replacement.handleFk ??
            replacement.handle?.id ??
            _targetOrNull(conflicting.handleRelation.targetId) ??
            _targetOrNull(existing.handleRelation.targetId);
        final stickyEffectPlayed =
            replacement.hasEffectPlayed || conflicting.hasEffectPlayed || existing.hasEffectPlayed;
        final stickyBookmarked = replacement.isBookmarked || conflicting.isBookmarked || existing.isBookmarked;

        final updated = messageToObx(
          replacement,
          id: conflicting.id!,
          chatId: effectiveChatId,
          handleFk: effectiveHandleFk,
        )
          ..hasEffectPlayed = stickyEffectPlayed
          ..isBookmarked = stickyBookmarked;
        _messageBox.put(updated);

        // Reparent attachments and chat latestMessage pointers from the stale temp row.
        final attQuery = _attachmentBox.query(Attachment_.message.equals(existing.id!)).build();
        final List<obx.Attachment> atts;
        try {
          atts = attQuery.find();
        } finally {
          attQuery.close();
        }
        if (atts.isNotEmpty) {
          for (final att in atts) {
            att.message.targetId = conflicting.id!;
          }
          _attachmentBox.putMany(atts);
        }

        final chatQuery = _chatBox.query(Chat_.dbLatestMessage.equals(existing.id!)).build();
        final List<obx.Chat> chats;
        try {
          chats = chatQuery.find();
        } finally {
          chatQuery.close();
        }
        if (chats.isNotEmpty) {
          for (final chat in chats) {
            chat.dbLatestMessage.targetId = conflicting.id!;
          }
          _chatBox.putMany(chats);
        }

        _messageBox.remove(existing.id!);
        return conflicting.id!;
      }

      final effectiveChatId = replacement.chatId ?? replacement.chat?.id ?? _targetOrNull(existing.chat.targetId);
      final effectiveHandleFk =
          replacement.handleFk ?? replacement.handle?.id ?? _targetOrNull(existing.handleRelation.targetId);
      final stickyEffectPlayed = replacement.hasEffectPlayed || existing.hasEffectPlayed;
      final stickyBookmarked = replacement.isBookmarked || existing.isBookmarked;

      final updated = messageToObx(
        replacement,
        id: existing.id!,
        chatId: effectiveChatId,
        handleFk: effectiveHandleFk,
      )
        ..hasEffectPlayed = stickyEffectPlayed
        ..isBookmarked = stickyBookmarked;
      _messageBox.put(updated);
      return existing.id!;
    });

    if (targetId == null) return null;
    replacement.id = targetId;
    return findById(targetId);
  }

  @override
  Future<void> softDelete(String guid, DateTime deletedAt) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.dateDeleted = deletedAt;
      _messageBox.put(existing);
    });
  }

  @override
  Future<void> deleteByGuid(String guid) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null || existing.id == null) return;
      _deleteMessagesInTx([existing]);
    });
  }

  @override
  Future<void> deleteManyByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    _store.runInTransaction(TxMode.write, () {
      final rows = _messageBox.getMany(ids.toSet().toList()).whereType<obx.Message>().toList();
      if (rows.isEmpty) return;
      _deleteMessagesInTx(rows);
    });
  }

  @override
  Future<void> setEffectPlayed(String guid) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.hasEffectPlayed = true;
      _messageBox.put(existing);
    });
  }

  @override
  Future<void> setDatePlayed(String guid, DateTime played) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.datePlayed = played;
      _messageBox.put(existing);
    });
  }

  @override
  Future<int> relinkMessagesToHandle(int oldHandleId, int newHandleId) async {
    return _store.runInTransaction(TxMode.write, () {
      final query = _messageBox.query(Message_.handleRelation.equals(oldHandleId)).build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      if (rows.isEmpty) return 0;
      for (final msg in rows) {
        msg.handleRelation.targetId = newHandleId;
      }
      _messageBox.putMany(rows);
      return rows.length;
    });
  }

  @override
  Future<int> relinkHandleByRowId(
    int handleId,
    int originalRowId, {
    bool onlyUnlinked = true,
    bool incomingOnly = false,
  }) async {
    return _store.runInTransaction(TxMode.write, () {
      Condition<obx.Message> cond = Message_.handleId.equals(originalRowId);
      if (incomingOnly) {
        cond = cond.and(Message_.isFromMe.equals(false));
      }
      if (onlyUnlinked) {
        cond = cond.and(Message_.handleRelation.equals(0));
      } else {
        cond = cond.and(Message_.handleRelation.equals(0).or(Message_.handleRelation.notEquals(handleId)));
      }

      final query = _messageBox.query(cond).build();
      final List<obx.Message> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      if (rows.isEmpty) return 0;
      for (final msg in rows) {
        msg.handleRelation.targetId = handleId;
      }
      _messageBox.putMany(rows);
      return rows.length;
    });
  }

  @override
  Future<int> countForChat(int chatId, {bool includeDeleted = false}) async {
    return _store.runInTransaction(TxMode.read, () {
      final cond = includeDeleted
          ? Message_.chat.equals(chatId)
          : Message_.chat.equals(chatId).and(Message_.dateDeleted.isNull());
      final query = _messageBox.query(cond).build();
      try {
        return query.count();
      } finally {
        query.close();
      }
    });
  }

  obx.Message? _findRawByGuid(String guid) {
    final query = _messageBox.query(Message_.guid.equals(guid)).build();
    try {
      query.limit = 1;
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  void _deleteMessagesInTx(List<obx.Message> messages) {
    final messageIds = <int>[];
    final messageIdSet = <int>{};
    final knownChatIds = <int>{};
    final orphanMessageIds = <int>[];
    final attachmentIds = <int>[];

    for (final msg in messages) {
      final mid = msg.id;
      if (mid != null) {
        messageIds.add(mid);
        messageIdSet.add(mid);
        final cid = msg.chat.targetId;
        if (cid > 0) {
          knownChatIds.add(cid);
        } else {
          orphanMessageIds.add(mid);
        }
      }
      for (final att in msg.dbAttachments) {
        if (att.id != null) {
          attachmentIds.add(att.id!);
        }
      }
    }

    final affectedChats = <obx.Chat>[];
    if (knownChatIds.isNotEmpty) {
      for (final chat in _chatBox.getMany(knownChatIds.toList()).whereType<obx.Chat>()) {
        if (messageIdSet.contains(chat.dbLatestMessage.targetId)) {
          chat.dbLatestMessage.targetId = 0;
          affectedChats.add(chat);
        }
      }
    }
    for (final mid in orphanMessageIds) {
      final chatQuery = _chatBox.query(Chat_.dbLatestMessage.equals(mid)).build();
      try {
        for (final chat in chatQuery.find()) {
          chat.dbLatestMessage.targetId = 0;
          affectedChats.add(chat);
        }
      } finally {
        chatQuery.close();
      }
    }
    if (affectedChats.isNotEmpty) {
      _chatBox.putMany(affectedChats);
    }
    if (attachmentIds.isNotEmpty) {
      _attachmentBox.removeMany(attachmentIds);
    }
    if (messageIds.isNotEmpty) {
      _messageBox.removeMany(messageIds);
    }
  }

  @override
  Stream<void> watchMessageChanges() => _store.watch<obx.Message>().map((_) {});

  static int? _targetOrNull(int id) => id > 0 ? id : null;
}
