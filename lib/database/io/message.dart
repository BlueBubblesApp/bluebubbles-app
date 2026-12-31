import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/backend/interfaces/message_interface.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart' hide Condition;
// (needed when generating objectbox model code)
// ignore: unnecessary_import
import 'package:objectbox/objectbox.dart';

/// What an incoming copy of a stored message does to its Send Later schedule ([Message.scheduleUpdateFrom]).
enum ScheduleUpdate {
  /// Neither copy is a Send Later message: the rules for ordinary messages decide.
  none,

  /// The message was moved, changed, sent, refused or canceled: the incoming copy wins.
  apply,

  /// The incoming copy is from before the stored message was sent or canceled: it is ignored.
  stale,
}

@Entity()
class Message {
  int? id;
  int? originalROWID;

  @Index(type: IndexType.value)
  @Unique()
  String? guid;

  int? handleId;
  int? otherHandle;
  String? text;
  String? subject;
  String? country;

  @Index()
  DateTime? dateCreated;

  bool? isFromMe;
  // Data detector results
  bool? hasDdResults;
  DateTime? datePlayed;
  bool hasEffectPlayed;
  int? itemType;
  String? groupTitle;
  int? groupActionType;
  String? balloonBundleId;
  // Looked up for every message's reactions, and for each app session's turns
  @Index(type: IndexType.value)
  String? associatedMessageGuid;
  int? associatedMessagePart;
  String? associatedMessageType;
  // The emoji of an emoji tapback (type 2006/3006), sent by servers that read chat.db's associated_message_emoji
  @Property(uid: 4673117792989945365)
  String? associatedMessageEmoji;
  String? expressiveSendStyleId;
  /// chat.db's `schedule_type`: [sendLaterType] while a Send Later message hasn't been sent, null once it has and on
  /// every other message. See [isSendLater].
  @Property(uid: 7495848742453231999)
  int? scheduleType;
  /// chat.db's `schedule_state` of a Send Later message: 1 accepted, 2 waiting, 3 going out, 4 refused by Apple.
  @Property(uid: 8073788783514481244)
  int? scheduleState;
  Handle? handle;
  bool hasAttachments;
  bool hasReactions;

  // Phase 1: Add ToOne relationship for Handle
  // This will eventually replace the embedded Handle object above
  final handleRelation = ToOne<Handle>();
  DateTime? dateDeleted;
  Map<String, dynamic>? metadata;
  String? threadOriginatorGuid;
  String? threadOriginatorPart;

  List<Message> associatedMessages = [];
  bool? bigEmoji;
  List<AttributedBody> attributedBody;
  List<MessageSummaryInfo> messageSummaryInfo;
  PayloadData? payloadData;
  bool hasApplePayloadData;
  bool wasDeliveredQuietly;
  bool didNotifyRecipient;
  bool isBookmarked;

  final RxInt _error = RxInt(0);
  int get error => _error.value;
  set error(int i) => _error.value = i;

  /// Human-readable description of the send error. Populated by the client
  /// for client-side failures and by [serverErrorMessage] for server-side ones.
  String? errorMessage;

  final Rxn<DateTime> _dateRead = Rxn<DateTime>();
  DateTime? get dateRead => _dateRead.value;
  set dateRead(DateTime? d) => _dateRead.value = d;

  final Rxn<DateTime> _dateDelivered = Rxn<DateTime>();
  DateTime? get dateDelivered => _dateDelivered.value;
  set dateDelivered(DateTime? d) => _dateDelivered.value = d;

  final RxBool _isDelivered = RxBool(false);
  bool get isDelivered => (dateDelivered != null) ? true : _isDelivered.value;
  set isDelivered(bool b) => _isDelivered.value = b;

  final Rxn<DateTime> _dateEdited = Rxn<DateTime>();
  DateTime? get dateEdited => _dateEdited.value;
  set dateEdited(DateTime? d) => _dateEdited.value = d;

  /// Parts that have been unsent/retracted, as reported by [messageSummaryInfo].
  List<int> get retractedParts => messageSummaryInfo.firstOrNull?.retractedParts ?? [];

  /// True when this message has at least one retracted part.
  bool get hasUnsentParts => dateEdited != null && retractedParts.isNotEmpty;

  @Backlink('message')
  final dbAttachments = ToMany<Attachment>();

  final chat = ToOne<Chat>();

  String? get dbAttributedBody => jsonEncode(attributedBody.map((e) => e.toMap()).toList());
  set dbAttributedBody(String? json) => attributedBody =
      json == null ? <AttributedBody>[] : (jsonDecode(json) as List).map((e) => AttributedBody.fromMap(e)).toList();

  String? get dbMessageSummaryInfo => jsonEncode(messageSummaryInfo.map((e) => e.toJson()).toList());
  set dbMessageSummaryInfo(String? json) => messageSummaryInfo = json == null
      ? <MessageSummaryInfo>[]
      : (jsonDecode(json) as List).map((e) => MessageSummaryInfo.fromJson(e)).toList();

  String? get dbPayloadData => payloadData == null ? null : jsonEncode(payloadData!.toJson());
  set dbPayloadData(String? json) => payloadData = json == null ? null : PayloadData.fromJson(jsonDecode(json));

  String? get dbMetadata => metadata == null ? null : jsonEncode(metadata);
  set dbMetadata(String? json) => metadata = json == null ? null : jsonDecode(json) as Map<String, dynamic>;

  @Transient()
  bool get isKeptAudio => itemType == 5 && subject != null;

  // It's outgoing from this device is the guid starts with "temp" and isFromMe is true.
  // A temp GUID is only assigned to outgoing messages before they are sent to the server.
  @Transient()
  bool get isSending => isFromMe == true && guid != null && guid!.startsWith("temp");

  /// The [scheduleType] of a message scheduled with Apple's Send Later.
  static const int sendLaterType = 2;

  /// A Send Later message that hasn't been sent: waiting ([isPendingSendLater]), refused ([isRefusedSendLater]) or
  /// canceled ([dateDeleted] set). Its [dateCreated] is when it is due. It never counts as its chat's latest message.
  @Transient()
  bool get isSendLater => scheduleType == sendLaterType;

  /// A Send Later message still waiting to go out. The server reports these as sent, so nothing else tells them apart.
  @Transient()
  bool get isPendingSendLater =>
      isSendLater && dateDeleted == null && const {1, 2, 3}.contains(scheduleState);

  /// A Send Later message Apple refused, which won't go out.
  @Transient()
  bool get isRefusedSendLater => isSendLater && dateDeleted == null && scheduleState == 4;

  /// Matches messages that aren't [isSendLater] in a query.
  static Condition<Message> get notSendLaterCondition =>
      Message_.scheduleType.isNull() | Message_.scheduleType.notEquals(sendLaterType);

  @Transient()
  bool get isSticker => associatedMessageType == "sticker" && associatedMessageGuid != null;

  /// A tapback or sticker on another message. Messages can be associated with others for other reasons (each turn of
  /// an iMessage app session points at the session's first message), so the type decides, not the link.
  bool get isReaction => associatedMessageGuid != null && ReactionTypes.isReactionType(associatedMessageType);

  /// Matches [isReaction] in a query.
  static Condition<Message> get reactionCondition =>
      Message_.associatedMessageGuid.notNull() & Message_.associatedMessageType.oneOf(ReactionTypes.associatedTypes);

  /// Matches messages that aren't [isReaction] in a query. Strings have no `notOneOf`, hence the chain.
  static Condition<Message> get notReactionCondition =>
      Message_.associatedMessageGuid.isNull() |
      Message_.associatedMessageType.isNull() |
      ReactionTypes.associatedTypes
          .map((type) => Message_.associatedMessageType.notEquals(type))
          .reduce((a, b) => a & b);

  @Transient()
  bool get isNameChange => itemType == 2;

  @Transient()
  bool get isGroupPhotoEvent => itemType == 3 && (groupActionType ?? 0) > 0;

  @Transient()
  bool get isGroupPhotoChanged => itemType == 3 && groupActionType == 1;

  @Transient()
  bool get isGroupPhotoRemoved => itemType == 3 && groupActionType == 2;

  /// The group's current photo as state (`item_type` 3, `group_action_type` 3): the image is attached and no
  /// sender is recorded. Messages writes it again, under the GUID it already has and dated now, when it resends a
  /// group's photo, which can happen on any send into the group. It is not a person changing the photo; that is
  /// [isGroupPhotoChanged].
  @Transient()
  bool get isGroupPhotoState => itemType == 3 && groupActionType == 3;

  @Transient()
  bool get isReply => threadOriginatorGuid != null;

  Message({
    this.id,
    this.originalROWID,
    this.guid,
    this.handleId,
    this.otherHandle,
    this.text,
    this.subject,
    this.country,
    int? error,
    this.errorMessage,
    this.dateCreated,
    DateTime? dateRead,
    DateTime? dateDelivered,
    bool? isDelievered,
    this.isFromMe = true,
    this.hasDdResults = false,
    this.datePlayed,
    this.hasEffectPlayed = false,
    this.itemType = 0,
    this.groupTitle,
    this.groupActionType = 0,
    this.balloonBundleId,
    this.associatedMessageGuid,
    this.associatedMessagePart,
    this.associatedMessageType,
    this.associatedMessageEmoji,
    this.expressiveSendStyleId,
    this.scheduleType,
    this.scheduleState,
    this.handle,
    this.hasAttachments = false,
    this.hasReactions = false,
    this.associatedMessages = const [],
    this.dateDeleted,
    this.metadata,
    this.threadOriginatorGuid,
    this.threadOriginatorPart,
    this.attributedBody = const [],
    this.messageSummaryInfo = const [],
    this.payloadData,
    this.hasApplePayloadData = false,
    DateTime? dateEdited,
    this.wasDeliveredQuietly = false,
    this.didNotifyRecipient = false,
    this.isBookmarked = false,
  }) {
    if (error != null) _error.value = error;
    if (dateRead != null) _dateRead.value = dateRead;
    if (dateDelivered != null) _dateDelivered.value = dateDelivered;
    if (dateEdited != null) _dateEdited.value = dateEdited;
    if (isDelievered != null) _isDelivered.value = isDelievered;
    if (associatedMessages.isEmpty) associatedMessages = [];
    if (attributedBody.isEmpty) attributedBody = [];
    if (messageSummaryInfo.isEmpty) messageSummaryInfo = [];
  }

  factory Message.fromMap(Map<String, dynamic> json) {
    List<AttributedBody> attributedBody = [];
    if (json["attributedBody"] != null) {
      if (json['attributedBody'] is Map) {
        json['attributedBody'] = [json['attributedBody']!.cast<String, dynamic>()];
      }
      try {
        attributedBody =
            (json['attributedBody'] as List).map((a) => AttributedBody.fromMap(a!.cast<String, dynamic>())).toList();
      } catch (e, stack) {
        Logger.error('Failed to parse attributed body!', error: e, trace: stack);
      }
    }

    Map<String, dynamic> metadata = {};
    if (!isNullOrEmpty(json["metadata"])) {
      if (json["metadata"] is String) {
        try {
          metadata = jsonDecode(json["metadata"]);
        } catch (_) {}
      } else {
        metadata = json["metadata"]?.cast<String, dynamic>();
      }
    }

    List<MessageSummaryInfo> msi = [];
    try {
      msi = (json['messageSummaryInfo'] as List? ?? [])
          .map((e) => MessageSummaryInfo.fromJson(e!.cast<String, dynamic>()))
          .toList();
    } catch (e, stack) {
      Logger.error('Failed to parse summary info!', error: e, trace: stack);
    }

    PayloadData? payloadData;
    try {
      payloadData = json['payloadData'] == null ? null : PayloadData.fromJson(json['payloadData']);
    } catch (e, s) {
      Logger.error('Failed to parse payload data!', error: e, trace: s);
    }
    // v2 servers decode the app balloon's archive themselves (`with=appPayload`), and read fields ours misses. Where
    // ours found no app at all, theirs is the app
    final appPayload = json['appPayload'];
    final app = payloadData?.appData?.firstOrNull;
    if (appPayload is Map && app != null) {
      app.sessionId = appPayload['session_id'] as String? ?? app.sessionId;
      app.ldText = appPayload['summary'] as String? ?? app.ldText;
      app.url = appPayload['url'] as String? ?? app.url;
    } else if (appPayload is Map) {
      final caption = appPayload['caption'] as String?;
      payloadData = PayloadData(type: PayloadType.app, appData: [
        iMessageAppData(
          appName: appPayload['app_name'] as String?,
          ldText: appPayload['summary'] as String?,
          url: appPayload['url'] as String?,
          sessionId: appPayload['session_id'] as String?,
          userInfo: caption == null ? null : UserInfo(caption: caption),
        ),
      ]);
    }

    return Message(
      id: json["ROWID"] ?? json['id'],
      originalROWID: json["originalROWID"],
      guid: json["guid"],
      handleId: json["handleId"] ?? 0,
      otherHandle: json["otherHandle"],
      text: sanitizeString(attributedBody.firstOrNull?.string ?? json["text"]),
      subject: json["subject"],
      country: json["country"],
      error: json["error"] ?? json["_error"] ?? 0,
      errorMessage: json['errorMessage'] as String?,
      dateCreated: parseDate(json["dateCreated"]),
      dateRead: parseDate(json["dateRead"]),
      dateDelivered: parseDate(json["dateDelivered"]),
      isDelievered: json["isDelivered"] ?? false,
      isFromMe: json['isFromMe'] == true,
      hasDdResults: json['hasDdResults'] == true,
      datePlayed: parseDate(json["datePlayed"]),
      itemType: json["itemType"],
      groupTitle: json["groupTitle"],
      groupActionType: json["groupActionType"] ?? 0,
      balloonBundleId: json["balloonBundleId"],
      associatedMessageGuid: json["associatedMessageGuid"]?.toString().replaceAll("bp:", "").split("/").last,
      associatedMessagePart: json["associatedMessagePart"] ??
          int.tryParse(json["associatedMessageGuid"].toString().replaceAll("p:", "").split("/").first),
      associatedMessageType: json["associatedMessageType"],
      associatedMessageEmoji: json["associatedMessageEmoji"],
      expressiveSendStyleId: json["expressiveSendStyleId"],
      scheduleType: json["scheduleType"] as int?,
      scheduleState: json["scheduleState"] as int?,
      handle: json['handle'] != null ? Handle.fromMap(json['handle']!.cast<String, dynamic>()) : null,
      hasAttachments: (json['attachments'] as List? ?? []).isNotEmpty || json['hasAttachments'] == true,
      hasReactions: json['hasReactions'] == true,
      dateDeleted: parseDate(json["dateDeleted"]),
      metadata: metadata is String ? null : metadata,
      threadOriginatorGuid: json['threadOriginatorGuid'],
      threadOriginatorPart: json['threadOriginatorPart'],
      attributedBody: attributedBody,
      messageSummaryInfo: msi,
      payloadData: payloadData,
      hasApplePayloadData: json['hasApplePayloadData'] == true || payloadData != null,
      dateEdited: parseDate(json["dateEdited"]),
      wasDeliveredQuietly: json['wasDeliveredQuietly'] ?? false,
      didNotifyRecipient: json['didNotifyRecipient'] ?? false,
      isBookmarked: json['isBookmarked'] ?? false,
    );
  }

  /// Save a single message - prefer [bulkSave] for multiple messages rather
  /// than iterating through them
  Message save({Chat? chat, bool updateIsBookmarked = false}) {
    if (kIsWeb) return this;
    Database.runInTransaction(TxMode.write, () {
      Message? existing = Message.findOne(guid: guid);
      if (existing != null) {
        id = existing.id;
        text ??= existing.text;

        // Phase 2: Preserve the handle relationship from existing message
        if (existing.handleRelation.hasValue) {
          handleRelation.target = existing.handleRelation.target;
        }

        // Preserve the chat relationship from the existing message
        if (chat == null && !this.chat.hasValue && existing.chat.hasValue) {
          this.chat.target = existing.chat.target;
        }
      }

      // Phase 2: Set up handle relationship if we have a handle
      if (handle != null && !handleRelation.hasValue) {
        if (handle!.id != null) {
          handleRelation.targetId = handle!.id!;
        } else if (handleId != null) {
          final foundHandle = Handle.findOne(originalROWID: handleId);
          if (foundHandle != null) {
            handleRelation.target = foundHandle;
          }
        }
      }
      // Save associated messages or the original message (depending on whether
      // this message is a reaction or regular message
      if (associatedMessageType != null && isReaction) {
        Message? associatedMessage = Message.findOne(guid: associatedMessageGuid);
        if (associatedMessage != null) {
          associatedMessage.hasReactions = true;
          associatedMessage.save();
        }
      } else if (!hasReactions) {
        Message? reaction = Message.findOne(associatedMessageGuid: guid);
        if (reaction != null) {
          hasReactions = true;
        }
      }
      if (!updateIsBookmarked) {
        isBookmarked = existing?.isBookmarked ?? isBookmarked;
      }

      try {
        if (chat != null) this.chat.target = chat;

        // CRITICAL: Preserve dbAttachments ToMany relationship
        // ObjectBox will clear ToMany relationships on put() if not explicitly preserved
        final attachmentsToPreserve = List<Attachment>.from(dbAttachments);

        id = Database.messages.put(this);

        // Restore attachments after put
        if (attachmentsToPreserve.isNotEmpty) {
          dbAttachments.clear();
          dbAttachments.addAll(attachmentsToPreserve);
          dbAttachments.applyToDb();
        }
      } on UniqueViolationException catch (_) {}
    });
    return this;
  }

  Future<Message> saveAsync({Chat? chat, bool updateIsBookmarked = false}) async {
    if (kIsWeb) return this;

    final result = await MessageInterface.saveMessageAsync(
      messageData: toMap(),
      chatData: chat?.toMap(),
      updateIsBookmarked: updateIsBookmarked,
    );

    if (result != null) {
      id = result.id;
    }
    return this;
  }

  /// Replace a temp message with the message from the server
  static Future<Message> replaceMessage(String? oldGuid, Message newMessage) async {
    if (kIsWeb) throw Exception("Web does not support replacing messages!");

    return await MessageInterface.replaceMessage(
      oldGuid: oldGuid,
      newMessageData: newMessage.toMap(),
    );
  }

  Message setPlayedDate({DateTime? timestamp}) {
    datePlayed = timestamp ?? DateTime.now().toUtc();
    save();
    return this;
  }

  /// Saves only the flag, onto the stored copy: a message just sent can be getting its real GUID in the database right
  /// now, which saving this copy would put back to the temp one.
  Message setEffectPlayed() {
    hasEffectPlayed = true;
    if (kIsWeb) return this;
    Database.runInTransaction(TxMode.write, () {
      final stored = (id == null ? null : Database.messages.get(id!)) ?? Message.findOne(guid: guid);
      if (stored == null || stored.hasEffectPlayed) return;
      stored.hasEffectPlayed = true;
      Database.messages.put(stored);
    });
    return this;
  }

  /// Fetch reactions
  Future<Message> fetchAssociatedMessages({MessagesService? service, bool shouldRefresh = false}) async {
    if (kIsWeb) return this;

    final result = await MessageInterface.fetchAssociatedMessagesAsync(
      messageGuid: guid!,
      messageId: id,
      threadOriginatorGuid: threadOriginatorGuid,
    );

    final associatedMessagesData = (result['associatedMessages'] as List).cast<Map<String, dynamic>>();
    associatedMessages = associatedMessagesData.map((e) => Message.fromMap(e)).toList();

    // Check if we need to add the thread originator from the service's struct
    if (threadOriginatorGuid != null) {
      final existing = service?.struct.getMessage(threadOriginatorGuid!);
      if (existing != null && !associatedMessages.any((m) => m.guid == threadOriginatorGuid)) {
        associatedMessages.add(existing);
      } else if (existing == null && associatedMessages.any((m) => m.guid == threadOriginatorGuid)) {
        final threadOriginator = associatedMessages.firstWhere((m) => m.guid == threadOriginatorGuid);
        service?.struct.addThreadOriginator(threadOriginator);
      }
    }

    return this;
  }

  Handle? getHandle() {
    // Phase 2: Prefer ToOne relationship if available
    if (handleRelation.target != null) return handleRelation.target;

    // Fallback to manual lookup for backward compatibility
    if (kIsWeb || handleId == 0 || handleId == null) return null;
    return Handle.findOne(originalROWID: handleId!);
  }

  static Message? findOne({String? guid, String? associatedMessageGuid}) {
    if (kIsWeb) return null;
    if (guid != null) {
      final query = Database.messages.query(Message_.guid.equals(guid)).build();
      query.limit = 1;
      final result = query.findFirst();
      query.close();
      return result;
    } else if (associatedMessageGuid != null) {
      // Looks for a reaction to that message
      final query = Database.messages
          .query(Message_.associatedMessageGuid.equals(associatedMessageGuid) & Message.reactionCondition)
          .build();
      query.limit = 1;
      final result = query.findFirst();
      query.close();
      return result;
    }
    return null;
  }

  /// The sticker tapback [removal] (a `3007`) takes back: the same sender's latest sticker tapback on that message
  /// part before it. A removal from another device can come without the sticker, which is on this one.
  static Message? findRemovedStickerTapback(Message removal) {
    if (kIsWeb || removal.associatedMessageGuid == null) return null;
    var condition = Message_.associatedMessageGuid.equals(removal.associatedMessageGuid!) &
        Message_.associatedMessageType.equals(ReactionTypes.STICKER) &
        Message_.isFromMe.equals(removal.isFromMe ?? false);
    if (removal.isFromMe != true && removal.handleId != null) {
      condition = condition & Message_.handleId.equals(removal.handleId!);
    }
    if (removal.dateCreated != null) {
      condition = condition & Message_.dateCreated.lessOrEqual(removal.dateCreated!.millisecondsSinceEpoch);
    }
    final query = (Database.messages.query(condition)..order(Message_.dateCreated, flags: Order.descending)).build();
    final candidates = query.find();
    query.close();
    return candidates.firstWhereOrNull((m) => (m.associatedMessagePart ?? 0) == (removal.associatedMessagePart ?? 0));
  }

  static Future<Message?> findOneAsync({String? guid, String? associatedMessageGuid}) async {
    if (kIsWeb) return null;

    final result = await MessageInterface.findOneAsync(
      guid: guid,
      associatedMessageGuid: associatedMessageGuid,
    );

    return result;
  }

  /// Find a list of messages by the specified condition, or return all messages
  /// when no condition is specified
  static List<Message> find({Condition<Message>? cond}) {
    final query = Database.messages.query(cond).build();
    return query.find();
  }

  static Future<List<Message>> findAsync({Condition<Message>? cond}) async {
    if (kIsWeb) return [];

    // Note: For now, we pass null for conditionJson since serializing ObjectBox Condition
    // is complex. This will return all messages. Future enhancement can add condition serialization.
    return await MessageInterface.findAsync(
      conditionJson: null,
    );
  }

  /// Delete a message and remove all instances of that message in the DB
  static Future<void> delete(String guid) async {
    if (kIsWeb) return;
    await MessageInterface.deleteMessage(guid: guid);
  }

  static Future<void> softDelete(String guid) async {
    if (kIsWeb) return;
    await MessageInterface.softDeleteMessage(guid: guid);
  }

  /// Re-links messages whose `handleId` (the sender's server-side ROWID)
  /// matches [handleId] to [localHandleId]'s `handleRelation`. Used by the
  /// Developer Tools "Handle Auditing" remediation flow, after a handle's
  /// `originalROWID` is repaired, to re-attach any message that was left
  /// unlinked because the lookup failed when it was first saved. Returns the
  /// number of messages relinked.
  static Future<int> relinkMessagesToHandle({required int handleId, required int localHandleId}) async {
    if (kIsWeb) return 0;
    return await MessageInterface.relinkMessagesToHandle(handleId: handleId, localHandleId: localHandleId);
  }

  /// This is purely because some Macs incorrectly report the dateCreated time
  static int sort(Message a, Message b, {bool descending = true}) {
    late DateTime aDateToUse;

    if (a.dateDelivered == null) {
      aDateToUse = a.dateCreated!;
    } else {
      aDateToUse = a.dateCreated!.isBefore(a.dateDelivered!) ? a.dateCreated! : a.dateDelivered!;
    }

    late DateTime bDateToUse;
    if (b.dateDelivered == null) {
      bDateToUse = b.dateCreated!;
    } else {
      bDateToUse = b.dateCreated!.isBefore(b.dateDelivered!) ? b.dateCreated! : b.dateDelivered!;
    }

    return descending ? bDateToUse.compareTo(aDateToUse) : aDateToUse.compareTo(bDateToUse);
  }

  String get fullText => sanitizeString([subject, text].where((e) => !isNullOrEmpty(e)).join("\n"));

  // first condition is for macOS < 11 and second condition is for macOS >= 11
  bool get isLegacyUrlPreview =>
      (balloonBundleId == "com.apple.messages.URLBalloonProvider" && hasDdResults!) ||
      ((hasDdResults! || isFromMe!) && (text ?? "").trim().isURL);

  String? get url => text?.replaceAll("\n", " ").split(" ").firstWhereOrNull((String e) => e.hasUrl);

  bool get isInteractive => balloonBundleId != null && !isLegacyUrlPreview;

  bool get isPhotoSlideshow => balloonBundleId?.split(":").last == 'com.apple.mobileslideshow.PhotosMessagesApp';

  String get interactiveText {
    String text = "";

    if (payloadData?.urlData != null && payloadData!.urlData!.isNotEmpty && payloadData?.urlData?.first.url != null) {
      final uri = Uri.parse(payloadData!.urlData!.first.url!);
      return "Website: ${payloadData!.urlData!.first.title} (${uri.host.replaceFirst('www.', '')})";
    }

    final temp =
        balloonBundleIdMap[balloonBundleId?.split(":").first] ?? (balloonBundleId?.split(":").first ?? "Unknown");
    if (temp is Map) {
      text = temp[balloonBundleId?.split(":").last] ?? ((balloonBundleId?.split(":").last ?? "Unknown"));
    } else {
      text = temp.toString();
    }
    return text;
  }

  String? get interactiveMediaPath {
    final extension = balloonBundleId!.contains("com.apple.Digital")
        ? ".mov"
        : balloonBundleId!.contains("com.apple.Handwriting")
            ? ".png"
            : null;
    return "${FilesystemSvc.messagesPath}/$guid/embedded-media/$balloonBundleId$extension";
  }

  bool get isGroupEvent => groupTitle != null || (itemType ?? 0) > 0 || (groupActionType ?? 0) > 0;

  /// Resolved sender name for the group event — prefers [handleRelation.target]
  /// over the transient [handle] field since ObjectBox hydrates the relation, not
  /// the transient field.
  String get groupEventText {
    final h = handle ?? handleRelation.target;
    final name = h?.displayName ?? (isFromMe! || handleRelation.target == null ? 'You' : 'Unknown');
    return buildGroupEventText(name);
  }

  /// Build the group-event description string with a pre-resolved [senderName].
  /// Call this from the UI with a reactive name (e.g. from [HandleState.displayName])
  /// so that contact-sync updates are reflected without rebuilding the whole tree.
  String buildGroupEventText(String senderName) {
    // Before the sender is used: this row names nobody, and the fallback for a missing handle is "You".
    if (isGroupPhotoState) return "The group photo was updated.";

    String text = "Unknown group event";
    final name = senderName;

    String? other = "someone";
    if (otherHandle != null && isParticipantEvent) {
      // Keep the "someone" fallback if the handle isn't in the DB yet.
      other = Handle.findOne(originalROWID: otherHandle)?.displayName ?? other;
    }

    if (itemType == 1) {
      if (groupActionType == 0) {
        text = "$name added $other to the conversation.";
      } else if (groupActionType == 1) {
        text = "$name removed $other from the conversation.";
      }
    } else if (itemType == 2) {
      if (groupTitle != null) {
        text = "$name named the conversation \"$groupTitle\".";
      } else {
        text = "$name removed the name from the conversation.";
      }
    } else if (itemType == 3) {
      if (groupActionType == null || groupActionType == 0) {
        text = "$name left the conversation.";
      } else if (groupActionType == 1) {
        text = "$name changed the group photo.";
      } else if (groupActionType == 2) {
        text = "$name removed the group photo.";
      }
    } else if (itemType == 4 && groupActionType == 0) {
      text = "$name shared ${name == "You" ? "your" : "their"} location.";
    } else if (itemType == 5) {
      text = "$name kept an audio message.";
    } else if (itemType == 6) {
      text = "$name started a FaceTime call.";
    }

    return text;
  }

  bool get isParticipantEvent =>
      isGroupEvent && ((itemType == 1 && [0, 1].contains(groupActionType)) || [2, 3].contains(itemType));

  bool get isBigEmoji => bigEmoji ?? MessageHelper.shouldShowBigEmoji(fullText);

  List<Attachment> get realAttachments => dbAttachments.where((e) => e.mimeType != null).toList();

  List<Attachment> get previewAttachments => dbAttachments.where((e) => e.mimeType == null).toList();

  List<Message> get reactions => associatedMessages
      .where(ReactionTypes.isTapback)
      .toList();

  MessageStatusIndicator get indicatorToShow {
    if (!isFromMe! || isSendLater) return MessageStatusIndicator.NONE;
    if (dateRead != null) return MessageStatusIndicator.READ;
    if (isDelivered) return MessageStatusIndicator.DELIVERED;
    if (dateDelivered != null) return MessageStatusIndicator.DELIVERED;
    if (dateCreated != null) return MessageStatusIndicator.SENT;
    return MessageStatusIndicator.NONE;
  }

  bool get hasAudioTranscript => attributedBody.any((i) => i.runs.any((e) => e.attributes?.audioTranscript != null));

  bool showTail(Message? newer) {
    // if there is no newer, or if the newer is a different sender
    if (newer == null || !sameSender(newer) || newer.isGroupEvent || (threadOriginatorGuid == null && newer.isReply)) return true;
    // if newer is over a minute newer
    return newer.dateCreated!.difference(dateCreated!).inMinutes.abs() > 1;
  }

  bool sameSender(Message? other) {
    return (isFromMe! && isFromMe == other?.isFromMe) ||
        (!isFromMe! && !(other?.isFromMe ?? true) && handleId == other?.handleId);
  }

  void generateTempGuid() {
    guid = "temp-${randomString(8)}";
  }

  /// Find how many messages exist in the DB for a chat
  static int? countForChat(Chat? chat) {
    if (kIsWeb || chat == null || chat.id == null) return 0;
    return chat.messages.length;
  }

  Message mergeWith(Message otherMessage) {
    return Message.mergeOnto(this, otherMessage);
  }

  int get normalizedThreadPart => threadOriginatorPart == null ? 0 : int.parse(threadOriginatorPart![0]);

  bool showUpperMessage(Message olderMessage) {
    // find the part count of the older message
    final olderPartCount = chat.target?.guid != null
        ? maybeFindMessagesSvc(chat.target!.guid)?.getMessageStateIfExists(olderMessage.guid!)?.parts.length ?? 1
        : 1;
    // make sure the older message is none of the following:
    // 1) thread originator
    // 2) part of the thread with the same thread partIndex
    // OR
    // 1) It is the thread originator but the part is not the last part of the older message
    // 2) It is part of the thread but has multiple parts
    return (olderMessage.guid != threadOriginatorGuid &&
            (olderMessage.threadOriginatorGuid != threadOriginatorGuid ||
                olderMessage.normalizedThreadPart != normalizedThreadPart)) ||
        (olderMessage.guid == threadOriginatorGuid && normalizedThreadPart != olderPartCount - 1) ||
        (olderMessage.threadOriginatorGuid == threadOriginatorGuid && olderPartCount > 1);
  }

  /// Calculate the size of the message bubble by calculating text size or
  /// attachment size
  Size getBubbleSize(BuildContext context,
      {double? maxWidthOverride, double? minHeightOverride, String? textOverride}) {
    // cache this value because the calculation can be expensive
    if (MessagesService.cachedBubbleSizes[guid!] != null) return MessagesService.cachedBubbleSizes[guid!]!;
    // if attachment, then grab width / height
    if (fullText.isEmpty && dbAttachments.isNotEmpty) {
      return Size(
          dbAttachments
              .map((e) => e.width)
              .fold(0, (p, e) => max(p, (e ?? NavigationSvc.width(context) / 2).toDouble()) + 28),
          dbAttachments
              .map((e) => e.height)
              .fold(0, (p, e) => max(p, (e ?? NavigationSvc.width(context) / 2).toDouble())));
    }
    // initialize constraints for text rendering
    final fontSizeFactor = isBigEmoji ? bigEmojiScaleFactor : 1.0;
    final constraints = BoxConstraints(
      maxWidth: maxWidthOverride ?? TranscriptMetrics.current.maxBubbleWidth(context) - 30,
      minHeight: minHeightOverride ?? Theme.of(context).textTheme.bodySmall!.fontSize! * fontSizeFactor,
    );
    final renderParagraph = RichText(
      text: TextSpan(
        text: textOverride ?? fullText,
        style: context.theme.textTheme.bodySmall!.apply(color: Colors.white, fontSizeFactor: fontSizeFactor),
      ),
    ).createRenderObject(context);
    // get the text size
    Size size = renderParagraph.getDryLayout(constraints);
    // if the text is shorter than the full width, add 28 to account for the
    // container margins
    if (size.height < context.theme.textTheme.bodySmall!.fontSize! * 2 * fontSizeFactor ||
        (subject != null && size.height < context.theme.textTheme.bodySmall!.fontSize! * 3 * fontSizeFactor)) {
      size = Size(size.width + 28, size.height);
    }
    // if we have a URL preview, extend to the full width
    if (isLegacyUrlPreview) {
      size = Size(NavigationSvc.width(context) * 2 / 3 - 30, size.height);
    }
    // if we have reactions, account for the extra height they add
    if (hasReactions) {
      size = Size(size.width, size.height + 25);
    }
    // add 16 to the height to account for container margins
    size = Size(size.width, size.height + 16);
    // cache the value
    MessagesService.cachedBubbleSizes[guid!] = size;
    return size;
  }

  /// What [incoming], a full or push copy of this stored message from the server, does to its schedule. A copy without
  /// schedule fields is an ordinary message, so on a Send Later message it means it was sent.
  ///
  /// Every place an incoming copy meets a stored one asks this, as copies arrive out of order.
  ScheduleUpdate scheduleUpdateFrom(Message incoming) {
    if (!isSendLater && !incoming.isSendLater) return ScheduleUpdate.none;
    if (!incoming.isSendLater) return ScheduleUpdate.apply;
    // Canceled or deleted here: only a sent copy says anything new
    if (dateDeleted != null) return ScheduleUpdate.stale;
    if (isSendLater || guid != incoming.guid) return ScheduleUpdate.apply;
    // Stored as an ordinary message, so it was sent and this copy (pending, or canceled) is late. One dated ahead
    // can't have been: an app version without these fields stored it. The minute allows for this device's clock running
    // behind the server's.
    final storedDate = dateCreated;
    return storedDate != null && storedDate.isAfter(DateTime.now().add(const Duration(minutes: 1)))
        ? ScheduleUpdate.apply
        : ScheduleUpdate.stale;
  }

  /// Takes what [incoming] says about a Send Later message, for [ScheduleUpdate.apply]. Its date can move back, which
  /// an ordinary message's never does: it may be moved or sent earlier than it was due. Its text can change without an
  /// edit date.
  void takeScheduleFrom(Message incoming) {
    takeOmittableFieldsFrom(incoming);
    text = incoming.text ?? text;
    dateCreated = incoming.dateCreated ?? dateCreated;
    dateDeleted ??= incoming.dateDeleted;
    scheduleType = incoming.scheduleType;
    scheduleState = incoming.scheduleState;
  }

  /// Merges [newMessage], the newer copy, into [existing], the stored one.
  static Message merge(Message existing, Message newMessage) {
    final update = existing.scheduleUpdateFrom(newMessage);
    if (update == ScheduleUpdate.stale) return existing;
    _mergeFields(existing, newMessage);
    if (update == ScheduleUpdate.apply) existing.takeScheduleFrom(newMessage);
    return existing;
  }

  /// [merge] the other way around: fills in [newer] with what only [older], the stored copy, has.
  static Message mergeOnto(Message newer, Message older) {
    final update = older.scheduleUpdateFrom(newer);
    if (update == ScheduleUpdate.stale) return older;
    // Taken first: merging puts the later date, and an edited or missing text, of the two into newer
    final (:date, :text, :body) = (date: newer.dateCreated, text: newer.text, body: newer.attributedBody);
    _mergeFields(newer, older);
    if (update == ScheduleUpdate.apply) {
      newer.dateCreated = date ?? newer.dateCreated;
      newer.text = text ?? older.text;
      // The older copy's formatting only fits the older text
      newer.attributedBody = body.isNotEmpty || newer.text != older.text ? body : older.attributedBody;
    }
    return newer;
  }

  static Message _mergeFields(Message existing, Message newMessage) {
    existing.id ??= newMessage.id;
    existing.guid ??= newMessage.guid;

    // Update date created
    if ((existing.dateCreated == null && newMessage.dateCreated != null) ||
        (existing.dateCreated != null &&
            newMessage.dateCreated != null &&
            existing.dateCreated!.millisecondsSinceEpoch < newMessage.dateCreated!.millisecondsSinceEpoch)) {
      existing.dateCreated = newMessage.dateCreated;
    }

    // Update date delivered
    if ((existing._dateDelivered.value == null && newMessage._dateDelivered.value != null) ||
        (existing._dateDelivered.value != null &&
            newMessage.dateDelivered != null &&
            existing._dateDelivered.value!.millisecondsSinceEpoch <
                newMessage._dateDelivered.value!.millisecondsSinceEpoch)) {
      existing._dateDelivered.value = newMessage.dateDelivered;
    }

    // Update is delivered
    if (existing._isDelivered.value != newMessage._isDelivered.value) {
      existing._isDelivered.value = newMessage._isDelivered.value;
    }

    // Update date read
    if ((existing._dateRead.value == null && newMessage._dateRead.value != null) ||
        (existing._dateRead.value != null &&
            newMessage._dateRead.value != null &&
            existing._dateRead.value!.millisecondsSinceEpoch < newMessage._dateRead.value!.millisecondsSinceEpoch)) {
      existing._dateRead.value = newMessage.dateRead;
    }

    // Update date played
    if ((existing.datePlayed == null && newMessage.datePlayed != null) ||
        (existing.datePlayed != null &&
            newMessage.datePlayed != null &&
            existing.datePlayed!.millisecondsSinceEpoch < newMessage.datePlayed!.millisecondsSinceEpoch)) {
      existing.datePlayed = newMessage.datePlayed;
    }

    // Update date deleted
    if ((existing.dateDeleted == null && newMessage.dateDeleted != null) ||
        (existing.dateDeleted != null &&
            newMessage.dateDeleted != null &&
            existing.dateDeleted!.millisecondsSinceEpoch < newMessage.dateDeleted!.millisecondsSinceEpoch)) {
      existing.dateDeleted = newMessage.dateDeleted;
    }

    // Sync queries can bring back an edit or unsend of a message already stored.
    // Its text may be null and its body empty, so copy the whole edited snapshot.
    if (newMessage.dateEdited != null &&
        (existing.dateEdited == null || !newMessage.dateEdited!.isBefore(existing.dateEdited!))) {
      existing.dateEdited = newMessage.dateEdited;
      existing.text = newMessage.text;
      existing.subject = newMessage.subject;
      existing.attributedBody = newMessage.attributedBody;
      existing.messageSummaryInfo = newMessage.messageSummaryInfo;
    }

    // Also update attributedBody / messageSummaryInfo when the existing record
    // has no data but the incoming message does (independent of edit date).
    if (existing.dateEdited == null && !isNullOrEmpty(newMessage.attributedBody)) {
      existing.attributedBody = newMessage.attributedBody;
    }
    if (existing.dateEdited == null && !isNullOrEmpty(newMessage.messageSummaryInfo)) {
      existing.messageSummaryInfo = newMessage.messageSummaryInfo;
    }

    // Update error
    if (existing._error.value != newMessage._error.value) {
      existing._error.value = newMessage._error.value;
    }

    // Update has Dd results
    if ((existing.hasDdResults == null && newMessage.hasDdResults != null) ||
        (!existing.hasDdResults! && newMessage.hasDdResults!)) {
      existing.hasDdResults = newMessage.hasDdResults;
    }

    // Update metadata
    existing.metadata = mergeTopLevelDicts(existing.metadata, newMessage.metadata);

    // Update original ROWID
    if (existing.originalROWID == null && newMessage.originalROWID != null) {
      existing.originalROWID = newMessage.originalROWID;
    }

    // Update attachments flag
    if (!existing.hasAttachments && newMessage.hasAttachments) {
      existing.hasAttachments = newMessage.hasAttachments;
    }

    // Update has reactions flag
    if (!existing.hasReactions && newMessage.hasReactions) {
      existing.hasReactions = newMessage.hasReactions;
    }

    // Send effects only ever play once, so the flag is sticky from either side.
    // Without this, a temp -> real GUID swap (merge is called with the server's
    // record as `existing`) would clear the flag on a message whose effect just
    // played, and it would play again the next time the chat was opened.
    if (newMessage.hasEffectPlayed) {
      existing.hasEffectPlayed = true;
    }

    // Update chat
    if (!existing.chat.hasValue && newMessage.chat.hasValue) {
      existing.chat.target = newMessage.chat.target;
    }

    // Update handle relationship
    if (!existing.handleRelation.hasValue && newMessage.handleRelation.hasValue) {
      existing.handleRelation.target = newMessage.handleRelation.target;
    }

    // Update attachments
    if (existing.dbAttachments.isEmpty && newMessage.dbAttachments.isNotEmpty) {
      existing.dbAttachments.addAll(newMessage.dbAttachments);
    }

    // Fills in what a push copy saved first left out.
    if ((existing.payloadData == null && newMessage.payloadData != null) ||
        (!existing.payloadData.hasAppSession && newMessage.payloadData.hasAppSession)) {
      existing.payloadData = newMessage.payloadData;
    }
    existing.threadOriginatorPart ??= newMessage.threadOriginatorPart;
    existing.country ??= newMessage.country;

    existing.associatedMessageEmoji ??= newMessage.associatedMessageEmoji;

    if (!existing.wasDeliveredQuietly && newMessage.wasDeliveredQuietly) {
      existing.wasDeliveredQuietly = newMessage.wasDeliveredQuietly;
    }

    if (!existing.didNotifyRecipient && newMessage.didNotifyRecipient) {
      existing.didNotifyRecipient = newMessage.didNotifyRecipient;
    }

    existing.isBookmarked = newMessage.isBookmarked;

    // Update attachments
    if (existing.dbAttachments.isEmpty && newMessage.dbAttachments.isNotEmpty) {
      existing.dbAttachments.addAll(newMessage.dbAttachments);
    }

    return existing;
  }

  String getLastUpdate() {
    if (dateEdited != null) {
      return "Edited at $dateEdited";
    } else if (datePlayed != null) {
      return "Played at $datePlayed";
    } else if (dateRead != null) {
      return "Read at $dateRead";
    } else if (dateDelivered != null) {
      return "Delivered at $dateDelivered";
    } else if (isDelivered) {
      return "Delivered";
    } else {
      return "Sent at $dateCreated";
    }
  }

  bool isNewerThan(Message other) {
    // If one message has an error and the other hasn't been delivered, the errored one takes precedence.
    if (error == 0 && other.error != 0) return false;
    if (error != 0 && other.error == 0 && !other.isDelivered && other.dateDelivered == null) return true;

    // Check null dates in order of what should be filled in first -> last
    if (dateCreated == null && other.dateCreated != null) return false;
    if (dateCreated != null && other.dateCreated == null) return true;
    if (!isDelivered && other.isDelivered) return false;
    if (isDelivered && !other.isDelivered) return true;
    if (dateDelivered == null && other.dateDelivered != null) return false;
    if (dateDelivered != null && other.dateDelivered == null) return true;
    if (dateRead == null && other.dateRead != null) return false;
    if (dateRead != null && other.dateRead == null) return true;
    if (datePlayed == null && other.datePlayed != null) return false;
    if (datePlayed != null && other.datePlayed == null) return true;
    if (dateEdited == null && other.dateEdited != null) return false;
    if (dateEdited != null && other.dateEdited == null) return true;

    // Once we verify that all aren't null, we can start comparing dates.
    // Compare the dates in the opposite order of what should be filled in last -> first
    if (dateEdited != null && other.dateEdited != null) {
      return dateEdited!.millisecondsSinceEpoch > other.dateEdited!.millisecondsSinceEpoch;
    } else if (datePlayed != null && other.datePlayed != null) {
      return datePlayed!.millisecondsSinceEpoch > other.datePlayed!.millisecondsSinceEpoch;
    } else if (dateRead != null && other.dateRead != null) {
      return dateRead!.millisecondsSinceEpoch > other.dateRead!.millisecondsSinceEpoch;
    } else if (dateDelivered != null && other.dateDelivered != null) {
      return dateDelivered!.millisecondsSinceEpoch > other.dateDelivered!.millisecondsSinceEpoch;
    } else if (dateCreated != null && other.dateCreated != null) {
      return dateCreated!.millisecondsSinceEpoch > other.dateCreated!.millisecondsSinceEpoch;
    }

    return false;
  }

  /// Takes [incoming]'s values for the fields a push copy can leave out (the server trims it to fit FCM's 4KB limit),
  /// keeping this message's own where [incoming] has none. Every merge of an incoming copy into a stored one goes
  /// through here so they agree; [Message.merge] (sync) has its own rules for full copies.
  ///
  /// Formatting and edit history are only kept while they still describe the text: a push copy of an edit has the new
  /// text without them. So call this before this message takes [incoming]'s text and edit date.
  void takeOmittableFieldsFrom(Message incoming) {
    final sameContent = (incoming.text ?? text) == text &&
        (incoming.dateEdited ?? dateEdited)?.millisecondsSinceEpoch == dateEdited?.millisecondsSinceEpoch;
    if (incoming.attributedBody.isNotEmpty || !sameContent) attributedBody = incoming.attributedBody;
    if (incoming.messageSummaryInfo.isNotEmpty || !sameContent) messageSummaryInfo = incoming.messageSummaryInfo;
    // An app balloon's session is only in a full copy
    if (incoming.payloadData.hasAppSession || !payloadData.hasAppSession) {
      payloadData = incoming.payloadData ?? payloadData;
    }
    threadOriginatorPart = incoming.threadOriginatorPart ?? threadOriginatorPart;
    datePlayed = incoming.datePlayed ?? datePlayed;
    country = incoming.country ?? country;
  }

  /// Whether this copy has fields [stored] lacks of those a push copy leaves out, so replacing an equally recent
  /// [stored] with it adds something.
  bool fillsGapsIn(Message stored) =>
      (attributedBody.isNotEmpty && stored.attributedBody.isEmpty) ||
      (messageSummaryInfo.isNotEmpty && stored.messageSummaryInfo.isEmpty) ||
      (payloadData != null && stored.payloadData == null) ||
      (payloadData.hasAppSession && !stored.payloadData.hasAppSession) ||
      (threadOriginatorPart != null && stored.threadOriginatorPart == null) ||
      (datePlayed != null && stored.datePlayed == null) ||
      (country != null && stored.country == null);

  /// Whether [incoming], another copy of this message, should replace it. The dates [isNewerThan] compares aren't
  /// enough:
  /// - A Send Later message is moved, canceled or sent without any date getting later, so its schedule decides alone.
  /// - An equally recent copy can have fields this one lacks (a push copy saved first).
  /// - An iMessage app turn becomes type 3 when a newer turn replaces it. A stale copy that would take a replaced turn
  ///   back to type 2 doesn't count.
  bool shouldTake(Message incoming) {
    final scheduleUpdate = scheduleUpdateFrom(incoming);
    if (scheduleUpdate != ScheduleUpdate.none) return scheduleUpdate == ScheduleUpdate.apply;
    if (incoming.isNewerThan(this) || (!isNewerThan(incoming) && incoming.fillsGapsIn(this))) return true;
    final type = AppSessionTypes.mergedType(balloonBundleId, associatedMessageType, incoming.associatedMessageType);
    return type != associatedMessageType ||
        (type == incoming.associatedMessageType && incoming.associatedMessageGuid != associatedMessageGuid);
  }

  Map<String, dynamic> toMap() {
    return {
      "ROWID": id,
      "originalROWID": originalROWID,
      "guid": guid,
      "handleId": handleId,
      "otherHandle": otherHandle,
      "text": sanitizeString(text),
      "subject": subject,
      "country": country,
      "_error": _error.value,
      "errorMessage": errorMessage,
      "dateCreated": dateCreated?.millisecondsSinceEpoch,
      "dateRead": _dateRead.value?.millisecondsSinceEpoch,
      "dateDelivered": _dateDelivered.value?.millisecondsSinceEpoch,
      "isDelivered": _isDelivered.value,
      "isFromMe": isFromMe!,
      "hasDdResults": hasDdResults!,
      "datePlayed": datePlayed?.millisecondsSinceEpoch,
      "itemType": itemType,
      "groupTitle": groupTitle,
      "groupActionType": groupActionType,
      "balloonBundleId": balloonBundleId,
      "associatedMessageGuid": associatedMessageGuid,
      "associatedMessagePart": associatedMessagePart,
      "associatedMessageType": associatedMessageType,
      "associatedMessageEmoji": associatedMessageEmoji,
      "expressiveSendStyleId": expressiveSendStyleId,
      "scheduleType": scheduleType,
      "scheduleState": scheduleState,
      "handle": getHandle()?.toMap(),
      "hasAttachments": hasAttachments,
      "attachments": dbAttachments.map((a) => a.toMap()).toList(),
      "hasReactions": hasReactions,
      "dateDeleted": dateDeleted?.millisecondsSinceEpoch,
      "metadata": jsonEncode(metadata),
      "threadOriginatorGuid": threadOriginatorGuid,
      "threadOriginatorPart": threadOriginatorPart,
      "hasApplePayloadData": hasApplePayloadData,
      "dateEdited": dateEdited?.millisecondsSinceEpoch,
      "wasDeliveredQuietly": wasDeliveredQuietly,
      "didNotifyRecipient": didNotifyRecipient,
      "isBookmarked": isBookmarked,
      "attributedBody": attributedBody.map((e) => e.toMap()).toList(),
      "messageSummaryInfo": messageSummaryInfo.map((e) => e.toJson()).toList(),
      "payloadData": payloadData?.toJson(),
    };
  }
}
