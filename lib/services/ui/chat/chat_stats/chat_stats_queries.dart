import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_models.dart';
import 'package:collection/collection.dart';

/// Query facade backing the Chat Stats page.
///
/// Delegates database projections and aggregations to [StatsRepo] and resolves
/// merged iMessage/SMS handles via [HandleRepo] — completely backend-agnostic
/// across Drift and ObjectBox adapters.
class ChatStatsQueries {
  static int _senderId(int? handleFk, ParticipantResolver resolver) {
    if (handleFk == null || handleFk <= 0) return kUnattributedParticipantId;
    return resolver.participantOf(handleFk);
  }

  /// Ascending epoch-millis for every participant in the chat.
  ///
  /// Key is a participant id (see [ParticipantResolver]), except the local
  /// user, who is [kMeParticipantId]. A 1:1 chat yields 2 entries; a group
  /// yields N+1. Includes departed historical members automatically because
  /// participants are sourced from the messages themselves.
  static Future<Map<int, List<int>>> timestampsByParticipant(
    Chat chat,
    ParticipantResolver resolver, {
    int? sinceMillis,
  }) async {
    final result = <int, List<int>>{kMeParticipantId: <int>[]};
    final chatId = chat.id;
    if (chatId == null) return result;

    final rows = await StatsRepo.getRealMessageTimestamps(chatId, sinceMillis: sinceMillis);

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    await resolver.resolve(incomingHandleIds);

    for (final row in rows) {
      if (row.isFromMe) {
        result[kMeParticipantId]!.add(row.dateCreated);
      } else {
        final handleFk = row.handleFk;
        if (handleFk != null && handleFk > 0) {
          final pid = resolver.participantOf(handleFk);
          (result[pid] ??= <int>[]).add(row.dateCreated);
        }
      }
    }

    return result;
  }

  /// Distinct participant ids (see [ParticipantResolver]) of the senders of
  /// this chat's incoming messages.
  static Future<List<int>> participantIds(Chat chat, ParticipantResolver resolver, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rawIds = await StatsRepo.getDistinctIncomingHandleIds(chatId, sinceMillis: sinceMillis);
    await resolver.resolve(rawIds);
    return rawIds.map(resolver.participantOf).toSet().toList();
  }

  /// Incoming messages whose sender could not be attributed to a local handle.
  static Future<int> unattributedCount(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;
    return StatsRepo.getUnattributedMessageCount(chatId, sinceMillis: sinceMillis);
  }

  /// Ascending `dateRead` millis for outgoing messages that were read (1:1 only).
  static Future<List<int>> readTimestamps(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return const [];
    return StatsRepo.getReadTimestamps(chatId, sinceMillis: sinceMillis);
  }

  static Future<int> totalMessages(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 0;
    return StatsRepo.getRealMessageCount(chatId);
  }

  static Future<int> sentCount(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 0;
    return StatsRepo.getSentMessageCount(chatId);
  }

  /// Incoming real message count, optionally narrowed to a single [participantId].
  static Future<int> receivedCount(Chat chat, ParticipantResolver resolver, {int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    List<int>? handles;
    if (participantId != null) {
      handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
    }

    return StatsRepo.getReceivedMessageCount(chatId, handleIds: handles);
  }

  static Future<int> attachmentMessageCount(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;
    return StatsRepo.getAttachmentMessageCount(chatId, sinceMillis: sinceMillis);
  }

  /// Count of edited real messages, optionally scoped to [fromMe] and/or [participantId].
  static Future<int> editedCount(Chat chat, ParticipantResolver resolver, {bool? fromMe, int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    List<int>? handles;
    if (fromMe == false && participantId != null) {
      handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
    }

    return StatsRepo.getEditedMessageCount(chatId, fromMe: fromMe, handleIds: handles);
  }

  /// Raw reaction rows (deliberately includes removals; normalization happens in the computer).
  static Future<List<({String type, int participantId})>> reactions(Chat chat, ParticipantResolver resolver) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await StatsRepo.getRawReactionRows(chatId);

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    await resolver.resolve(incomingHandleIds);

    return rows
        .map(
          (row) => (
            type: row.type,
            participantId: row.isFromMe ? kMeParticipantId : _senderId(row.handleFk, resolver),
          ),
        )
        .toList();
  }

  /// Attachment MIME types — feeds the attachment-mix donut.
  static Future<List<String>> attachmentMimeTypes(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return const [];
    return StatsRepo.getAttachmentMimeTypes(chatId);
  }

  /// Cheap size probe — drives the adaptive detail tier.
  static Future<int> messageCountForTier(Chat chat) => totalMessages(chat);

  /// Share of real messages that have non-null `text`.
  static Future<double> textCoverage(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 1.0;
    return StatsRepo.getTextCoverage(chatId);
  }

  /// Most recent [limit] message texts for one side of the conversation, newest first.
  static Future<List<String>> recentTexts(
    Chat chat,
    ParticipantResolver resolver, {
    required bool fromMe,
    int? limit,
    int? participantId,
  }) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    List<int>? handles;
    if (!fromMe && participantId != null) {
      handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return const [];
    }

    return StatsRepo.getRecentMessageTexts(chatId, fromMe: fromMe, limit: limit, handleIds: handles);
  }

  /// Text lengths (characters) for every participant in the chat, newest first
  /// per participant and optionally capped by [limitPerParticipant].
  static Future<Map<int, List<int>>> textLengthsByParticipant(
    Chat chat,
    ParticipantResolver resolver, {
    int? sinceMillis,
    int? limitPerParticipant,
  }) async {
    final result = <int, List<int>>{kMeParticipantId: <int>[]};
    final chatId = chat.id;
    if (chatId == null) return result;

    final rows = await StatsRepo.getMessageTextLengths(chatId, sinceMillis: sinceMillis);

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    await resolver.resolve(incomingHandleIds);

    for (final row in rows) {
      if (row.isFromMe) {
        final list = result[kMeParticipantId]!;
        if (limitPerParticipant == null || list.length < limitPerParticipant) {
          list.add(row.textLength);
        }
      } else {
        final handleFk = row.handleFk;
        if (handleFk != null && handleFk > 0) {
          final pid = resolver.participantOf(handleFk);
          final list = result[pid] ??= <int>[];
          if (limitPerParticipant == null || list.length < limitPerParticipant) {
            list.add(row.textLength);
          }
        }
      }
    }

    return result;
  }

  /// Raw `expressiveSendStyleId` values — feeds the effects-used bar.
  static Future<List<String>> expressiveSendStyleIds(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return const [];
    return StatsRepo.getExpressiveSendStyleIds(chatId);
  }

  /// Edited messages whose `messageSummaryInfo` reports at least one retracted part.
  static Future<int> unsentCount(Chat chat, ParticipantResolver resolver, {bool? fromMe, int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    List<int>? handles;
    if (fromMe == false && participantId != null) {
      handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
    }

    return StatsRepo.getUnsentMessageCount(chatId, fromMe: fromMe, handleIds: handles);
  }

  /// Sent vs. received audio-attachment counts, plus what share of received audio was played.
  static Future<({int sent, int received, double? playedOfReceived})> audioStats(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return (sent: 0, received: 0, playedOfReceived: null);
    return StatsRepo.getAudioStats(chatId);
  }

  /// Group-membership/name/photo events (`item_type != 0`), ascending by date.
  static Future<List<GroupEventRecord>> groupEvents(Chat chat, ParticipantResolver resolver) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await StatsRepo.getGroupEventRows(chatId);

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    await resolver.resolve(incomingHandleIds);

    return rows
        .map(
          (row) => GroupEventRecord(
            itemType: row.itemType,
            groupActionType: row.groupActionType,
            groupTitle: row.groupTitle,
            dateMillis: row.dateMillis,
            senderId: row.isFromMe ? kMeParticipantId : _senderId(row.handleFk, resolver),
          ),
        )
        .toList();
  }

  /// Raw who-reacts-to-whom inputs, windowed strictly after [sinceMillis].
  static Future<({List<ReactionMatrixRow> reactionRows, Map<String, int> guidToSender})> reactionMatrixData(
    Chat chat,
    ParticipantResolver resolver, {
    required int sinceMillis,
  }) async {
    final chatId = chat.id;
    if (chatId == null) {
      return (reactionRows: const <ReactionMatrixRow>[], guidToSender: const <String, int>{});
    }

    final raw = await StatsRepo.getReactionMatrixRawData(chatId, sinceMillis: sinceMillis);

    final incomingHandleIds = <int>{};
    for (final row in raw.messages) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    for (final row in raw.reactions) {
      if (!row.isFromMe && row.handleFk != null && row.handleFk! > 0) {
        incomingHandleIds.add(row.handleFk!);
      }
    }
    await resolver.resolve(incomingHandleIds);

    final guidToSender = <String, int>{};
    for (final row in raw.messages) {
      guidToSender[row.guid] = row.isFromMe ? kMeParticipantId : _senderId(row.handleFk, resolver);
    }

    final reactionRows = <ReactionMatrixRow>[
      for (final row in raw.reactions)
        ReactionMatrixRow(
          targetGuid: row.targetGuid,
          reactorId: row.isFromMe ? kMeParticipantId : _senderId(row.handleFk, resolver),
          type: row.type,
        ),
    ];

    return (reactionRows: reactionRows, guidToSender: guidToSender);
  }

  /// Absolute earliest "real" message in the chat across its full history.
  static Future<int?> firstMessageMillis(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return null;
    return StatsRepo.getFirstRealMessageMillis(chatId);
  }

  /// Cache key input — changes whenever the chat gains or loses real messages.
  static Future<({int count, int latestMillis})> cacheKey(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return (count: 0, latestMillis: 0);
    return StatsRepo.getChatStatsCacheKey(chatId);
  }
}

/// Who sent what in one chat's stats, by person rather than by handle.
///
/// macOS links a merged iMessage/SMS conversation to both of a person's
/// handles and their messages arrive under either one, so keying by
/// `Handle.id` would show one person as two. A participant id is one of the
/// person's local `Handle.id`s: the lowest among their handles linked to the
/// chat (so a current member's id is always in `chat.handles`), or, for someone
/// who has left, the lowest among every handle with their address.
class ParticipantResolver {
  ParticipantResolver(this.chat);

  final Chat chat;
  final Map<int, int> _participantOfHandle = {};
  final Map<int, List<int>> _handlesOfParticipant = {};

  /// Resolves whichever of [handleIds] are new via [HandleRepo].
  Future<void> resolve(Iterable<int> handleIds) async {
    final unknown = handleIds.where((id) => id > 0 && !_participantOfHandle.containsKey(id)).toSet();
    if (unknown.isEmpty) return;

    final fetched = await HandleRepo.findManyByIds(unknown.toList(), hydrateContacts: false);
    final addresses = fetched.map((h) => h.address).where((a) => a.isNotEmpty).toSet();
    final List<Handle> sameAddress = addresses.isEmpty
        ? const []
        : await HandleRepo.findByAddresses(addresses.toList(), hydrateContacts: false);

    final memberIds = chat.handles.map((h) => h.id).whereType<int>().toSet();
    // A handle linked to this chat beats one that is not; between equals, the lower id wins.
    int better(int a, int b) {
      final aIsMember = memberIds.contains(a);
      final bIsMember = memberIds.contains(b);
      return (aIsMember != bIsMember ? aIsMember : a < b) ? a : b;
    }

    for (final group in groupBy(sameAddress, (Handle h) => h.address).values) {
      final ids = group.map((h) => h.id).whereType<int>().toList();
      if (ids.isEmpty) continue;
      final participantId = ids.reduce(better);
      _handlesOfParticipant[participantId] = ids;
      for (final id in ids) {
        _participantOfHandle[id] = participantId;
      }
    }

    // A handle id with no row left stands for itself, and is not looked up again.
    for (final id in unknown) {
      if (_participantOfHandle.containsKey(id)) continue;
      _participantOfHandle[id] = id;
      _handlesOfParticipant[id] = [id];
    }
  }

  /// The participant id for the local `Handle.id` [handleId] (call [resolve] first).
  int participantOf(int handleId) => _participantOfHandle[handleId] ?? handleId;

  /// Every local `Handle.id` [participantId] stands for (call [resolve] first).
  List<int> handlesOf(int participantId) =>
      _handlesOfParticipant[_participantOfHandle[participantId] ?? participantId] ?? [participantId];

  /// Ensures [participantId] is resolved, then returns every local `Handle.id` it stands for.
  Future<List<int>> handlesOfAsync(int participantId) async {
    await resolve([participantId]);
    return handlesOf(participantId);
  }
}
