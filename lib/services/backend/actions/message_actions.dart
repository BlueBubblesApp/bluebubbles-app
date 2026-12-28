import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/helpers/message_helper.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:drift/drift.dart';

class MessageActions {
  /// Marks the turns of [turn]'s iMessage app session that it replaced as [AppSessionTypes.SUPERSEDED], linked to the
  /// session's first message (which links to itself), as Messages does once a newer turn arrives. Messages rewrites
  /// those rows in place, so sync, which only fetches new rows, would never see it. Which rows count is
  /// [AppSessionTypes.isReplacedBy], shared with the on-screen copy in MessagesService.
  /// Returns the rows it rewrote, so a caller holding its own copies of them can match.
  static Future<List<Message>> retireEarlierTurns(Message turn) async {
    if (!AppSessionTypes.replacesEarlierTurns(turn)) return const [];
    final first = turn.associatedMessageGuid!;
    final turnDate = turn.dateCreated;
    if (turnDate == null || turn.guid == null) return const [];

    final candidates = <Message>[];
    final root = await MessageRepo.findByGuid(first);
    if (root != null) candidates.add(root);
    final associated = await MessageRepo.findByAssociatedGuid(first);
    final seenGuids = <String>{if (root?.guid != null) root!.guid!};
    for (final m in associated) {
      if (m.guid != null && seenGuids.add(m.guid!)) {
        candidates.add(m);
      }
    }

    final earlier = candidates
        .where(
          (m) =>
              m.guid != turn.guid &&
              m.dateCreated != null &&
              m.dateCreated!.isBefore(turnDate) &&
              AppSessionTypes.isReplacedBy(m, turn),
        )
        .toList();

    for (final message in earlier) {
      message.associatedMessageType = AppSessionTypes.SUPERSEDED;
      message.associatedMessageGuid = first;
    }
    if (earlier.isNotEmpty) {
      await MessageRepo.bulkUpsertMessages(earlier);
    }
    return earlier;
  }

  /// The messages of the poll first sent as `rootGuid`: its states (the first message and every re-send with a new
  /// choice, which link to it) and the votes on any of them (a vote names the state that was newest when it was cast).
  /// Returns their IDs.
  static Future<List<int>> loadPollThread(dynamic data) async {
    final rootGuid = data['rootGuid'] as String;
    final threadMessages = await loadPollThreadMessages(rootGuid);
    return [for (final m in threadMessages) ?m.id];
  }

  /// Hydrated version of [loadPollThread] for direct repository callers.
  static Future<List<Message>> loadPollThreadMessages(String rootGuid) async {
    final rawThread = await MessageRepo.findByThreadOriginator(
      rootGuid,
      includeOriginator: true,
      includeAssociated: true,
    );
    final thread = rawThread
        .where((m) => m.dateDeleted == null && (AppSessionTypes.isPoll(m) || AppSessionTypes.isPollVote(m)))
        .toList();

    final seenIds = <int>{for (final m in thread) ?m.id};
    final laterStates = [
      for (final m in thread)
        if (AppSessionTypes.isPoll(m) && m.guid != null && m.guid != rootGuid) m.guid!,
    ];

    if (laterStates.isNotEmpty) {
      final votesByState = await MessageRepo.findAssociatedMessagesForGuids(laterStates);
      for (final list in votesByState.values) {
        for (final m in list) {
          if (m.dateDeleted == null &&
              AppSessionTypes.pollVoteTypes.contains(m.associatedMessageType) &&
              m.id != null &&
              seenIds.add(m.id!)) {
            thread.add(m);
          }
        }
      }
    }

    return thread;
  }

  static Future<List<Message>?> getMessages() async {
    final oneDayAgo = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    final rows = await (AppDb.select(
      AppDb.messagesTable,
    )..where((t) => t.dateCreated.isBiggerThanValue(oneDayAgo))).get();
    if (rows.isEmpty) return null;
    final messages = await MessageRepo.findManyByIds(rows.map((r) => r.id).toList());
    return messages.isNotEmpty ? messages : null;
  }

  static Future<int> replaceMessage(dynamic data) async {
    final oldGuid = data['oldGuid'] as String?;
    final newMessageData = data['newMessageData'] as Map<String, dynamic>;
    final inputNewMessage = Message.fromMap(newMessageData);

    final replaced = await replaceMessageEntity(oldGuid, inputNewMessage);
    return replaced.id!;
  }

  /// Hydrated Drift implementation of message replacement (temp -> real GUID swap & live updates).
  static Future<Message> replaceMessageEntity(String? oldGuid, Message inputNewMessage) async {
    return AppDb.transaction(() async {
      final existing = await MessageRepo.findByGuid(oldGuid ?? '');
      if (existing == null) {
        throw Exception("Cannot replace on a null existing message!!");
      }

      final scheduleUpdate = existing.scheduleUpdateFrom(inputNewMessage);
      // From before the stored message was sent or canceled
      if (scheduleUpdate == ScheduleUpdate.stale) return existing;

      // Update GUID, timestamps & error
      if (existing.guid != inputNewMessage.guid) {
        existing.guid = inputNewMessage.guid;
      }
      // Before the text and edit date: whether formatting is kept depends on whether they changed
      existing.takeOmittableFieldsFrom(inputNewMessage);
      if (inputNewMessage.text != null) {
        existing.text = inputNewMessage.text;
      }

      existing.dateDelivered = inputNewMessage.dateDelivered ?? existing.dateDelivered;
      existing.isDelivered = inputNewMessage.isDelivered;
      existing.dateRead = inputNewMessage.dateRead ?? existing.dateRead;
      existing.dateEdited = inputNewMessage.dateEdited ?? existing.dateEdited;
      existing.wasDeliveredQuietly = inputNewMessage.wasDeliveredQuietly
          ? inputNewMessage.wasDeliveredQuietly
          : existing.wasDeliveredQuietly;
      existing.didNotifyRecipient = inputNewMessage.didNotifyRecipient
          ? inputNewMessage.didNotifyRecipient
          : existing.didNotifyRecipient;
      existing.error = inputNewMessage.error;
      existing.errorMessage = inputNewMessage.errorMessage;

      // An iMessage app turn is re-linked when a newer turn replaces it (type 2 to 3, or a first turn to itself), and
      // never back: a stale copy that still says type 2 leaves a replaced turn as it is
      final type = AppSessionTypes.mergedType(
        existing.balloonBundleId ?? inputNewMessage.balloonBundleId,
        existing.associatedMessageType,
        inputNewMessage.associatedMessageType,
      );
      if (type == inputNewMessage.associatedMessageType) {
        existing.associatedMessageGuid = inputNewMessage.associatedMessageGuid ?? existing.associatedMessageGuid;
      }
      existing.associatedMessageType = type;
      // Only here do the date and deletion change: an ordinary message keeps those it was saved with
      if (scheduleUpdate == ScheduleUpdate.apply) existing.takeScheduleFrom(inputNewMessage);

      try {
        final saved = await MessageRepo.replaceMessage(oldGuid ?? '', existing) ?? existing;
        // Our own turn is saved here, when its temp GUID is swapped for the real one
        await retireEarlierTurns(saved);
        return saved;
      } catch (ex) {
        Logger.warn(
          'Failed to replace message! This is likely due to a unique constraint being violated: ${ex.toString()}',
        );
        return existing;
      }
    });
  }

  static Future<void> deleteMessage(dynamic data) async {
    final guid = data['guid'] as String;
    await MessageRepo.deleteByGuid(guid);
  }

  static Future<void> softDeleteMessage(dynamic data) async {
    final guid = data['guid'] as String;
    await MessageRepo.softDelete(guid, DateTime.now().toUtc());
  }

  static Future<Map<String, dynamic>> fetchAssociatedMessagesAsync(dynamic data) async {
    final messageGuid = data['messageGuid'] as String;
    final threadOriginatorGuid = data['threadOriginatorGuid'] as String?;

    final associatedMessages = await fetchAssociatedMessagesEntities(
      messageGuid: messageGuid,
      threadOriginatorGuid: threadOriginatorGuid,
    );

    return {'associatedMessages': associatedMessages.map((e) => e.toMap()).toList()};
  }

  /// Direct Drift implementation returning hydrated associated messages + optional thread originator.
  static Future<List<Message>> fetchAssociatedMessagesEntities({
    required String messageGuid,
    String? threadOriginatorGuid,
  }) async {
    List<Message> associatedMessages = await MessageRepo.findByAssociatedGuid(messageGuid);
    associatedMessages = MessageHelper.normalizedAssociatedMessages(associatedMessages);

    if (threadOriginatorGuid != null) {
      final threadOriginator = await MessageRepo.findByGuid(threadOriginatorGuid);
      if (threadOriginator != null) {
        associatedMessages.add(threadOriginator);
      }
    }

    associatedMessages.sort((a, b) => (a.originalROWID ?? 0).compareTo(b.originalROWID ?? 0));
    return associatedMessages;
  }

  static Future<int> saveMessageAsync(dynamic data) async {
    final messageData = data['messageData'] as Map<String, dynamic>;
    final chatData = data['chatData'] as Map<String, dynamic>?;
    final updateIsBookmarked = data['updateIsBookmarked'] as bool;

    final inputMessage = Message.fromMap(messageData);
    final inputChat = chatData != null ? Chat.fromMap(chatData) : null;
    final saved = await saveMessageEntity(inputMessage, chat: inputChat, updateIsBookmarked: updateIsBookmarked);
    return saved.id!;
  }

  /// Direct Drift implementation of saving a single message with handle/chat/reaction wiring.
  static Future<Message> saveMessageEntity(Message inputMessage, {Chat? chat, bool updateIsBookmarked = false}) async {
    return AppDb.transaction(() async {
      final existing = inputMessage.guid != null ? await MessageRepo.findByGuid(inputMessage.guid!) : null;

      if (existing != null) {
        inputMessage.id = existing.id;
        inputMessage.text ??= existing.text;

        if (existing.handleFk != null && inputMessage.handleFk == null && inputMessage.handle == null) {
          inputMessage.handleFk = existing.handleFk;
          inputMessage.handle = existing.handle;
        }

        if (chat == null && inputMessage.chatId == null && existing.chatId != null) {
          inputMessage.chatId = existing.chatId;
        }
      }

      if (inputMessage.handle == null &&
          inputMessage.handleFk == null &&
          !(inputMessage.isFromMe ?? false) &&
          inputMessage.handleId != null &&
          inputMessage.handleId != 0) {
        final foundHandle = await HandleRepo.findByOriginalRowId(inputMessage.handleId!, hydrateContacts: false);
        if (foundHandle != null) {
          inputMessage.handle = foundHandle;
          inputMessage.handleFk = foundHandle.id;
        }
      } else if (inputMessage.handle != null && inputMessage.handleFk == null) {
        inputMessage.handleFk = inputMessage.handle!.id;
      }

      if (inputMessage.associatedMessageType != null && inputMessage.isReaction) {
        final associatedMessage = await MessageRepo.findByGuid(inputMessage.associatedMessageGuid!);
        if (associatedMessage != null && !associatedMessage.hasReactions) {
          associatedMessage.hasReactions = true;
          await MessageRepo.upsertMessage(associatedMessage);
        }
      } else if (!inputMessage.hasReactions && inputMessage.guid != null) {
        final reactions = await MessageRepo.findByAssociatedGuid(inputMessage.guid!);
        if (reactions.isNotEmpty) {
          inputMessage.hasReactions = true;
        }
      }

      if (!updateIsBookmarked) {
        inputMessage.isBookmarked = existing?.isBookmarked ?? inputMessage.isBookmarked;
      }

      if (chat != null) {
        inputMessage.chat = chat;
        if (chat.id != null) {
          inputMessage.chatId = chat.id;
        } else {
          final dbChat = await ChatRepo.findByGuid(chat.guid);
          inputMessage.chatId = dbChat?.id;
        }
      }

      return MessageRepo.upsertMessage(inputMessage);
    });
  }

  static Future<int?> findOneAsync(dynamic data) async {
    final guid = data['guid'] as String?;
    final associatedMessageGuid = data['associatedMessageGuid'] as String?;
    final found = await findOneEntity(guid: guid, associatedMessageGuid: associatedMessageGuid);
    return found?.id;
  }

  /// Direct Drift lookup by GUID or reaction associatedMessageGuid.
  static Future<Message?> findOneEntity({String? guid, String? associatedMessageGuid}) async {
    if (guid != null) {
      return MessageRepo.findByGuid(guid);
    }
    if (associatedMessageGuid != null) {
      final associated = await MessageRepo.findByAssociatedGuid(associatedMessageGuid);
      for (final m in associated) {
        if (m.isReaction) return m;
      }
    }
    return null;
  }

  static Future<List<int>> findAsync(dynamic data) async {
    final rows = await AppDb.select(AppDb.messagesTable).get();
    return rows.map((r) => r.id).toList();
  }

  /// Re-links messages whose `handleId` (the sender's server-side ROWID)
  /// matches `serverHandleId` to `localHandleId`'s `handleFk`.
  static Future<int> relinkMessagesToHandle(dynamic data) async {
    final serverHandleId = data['handleId'] as int;
    final localHandleId = data['localHandleId'] as int;

    return (AppDb.update(AppDb.messagesTable)..where(
          (t) =>
              t.handleId.equals(serverHandleId) &
              t.isFromMe.equals(false) &
              (t.handleFk.isNull() | t.handleFk.isNotValue(localHandleId)),
        ))
        .write(MessagesTableCompanion(handleFk: Value(localHandleId)));
  }
}
