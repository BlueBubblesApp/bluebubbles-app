import 'dart:convert';
import 'dart:math';

import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/helpers/types/constants.dart'
    show MessageStatusIndicator, PayloadType, balloonBundleIdMap, emojiRegex, urlRegex;
import 'package:collection/collection.dart';

import 'attachment_entity.dart';
import 'chat_entity.dart';
import 'handle_entity.dart';

/// What an incoming copy of a stored message does to its Send Later schedule ([Message.scheduleUpdateFrom]).
enum ScheduleUpdate {
  /// Neither copy is a Send Later message: the rules for ordinary messages decide.
  none,

  /// The message was moved, changed, sent, refused or canceled: the incoming copy wins.
  apply,

  /// The incoming copy is from before the stored message was sent or canceled: it is ignored.
  stale,
}

class Message {
  int? id;
  int? originalROWID;
  String? guid;

  /// Foreign key to the owning chat row, paired with optional hydrated [chat].
  int? chatId;
  Chat? chat;

  /// Local foreign key to the sender's handle row.
  int? handleFk;

  /// Server-side sender handle ROWID.
  int? handleId;

  /// Optional hydrated sender [Handle].
  Handle? handle;

  int? otherHandle;
  String? text;
  String? subject;
  String? country;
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
  String? associatedMessageGuid;
  int? associatedMessagePart;
  String? associatedMessageType;

  /// The emoji of an emoji tapback (type 2006/3006), sent by servers that read chat.db's associated_message_emoji.
  String? associatedMessageEmoji;
  String? expressiveSendStyleId;

  /// chat.db's `schedule_type`: [sendLaterType] while a Send Later message hasn't been sent, null once it has and on
  /// every other message. See [isSendLater].
  int? scheduleType;

  /// chat.db's `schedule_state` of a Send Later message: 1 accepted, 2 waiting, 3 going out, 4 refused by Apple.
  int? scheduleState;

  bool hasAttachments;
  bool hasReactions;
  DateTime? dateDeleted;
  Map<String, dynamic>? metadata;
  String? threadOriginatorGuid;
  String? threadOriginatorPart;

  List<Attachment> attachments;
  List<Message> associatedMessages;

  bool? bigEmoji;
  List<AttributedBody> attributedBody;
  List<MessageSummaryInfo> messageSummaryInfo;
  PayloadData? payloadData;
  bool hasApplePayloadData;
  bool wasDeliveredQuietly;
  bool didNotifyRecipient;
  bool isBookmarked;

  int error;

  /// Human-readable description of the send error. Populated by the client
  /// for client-side failures and by server error messages for server-side ones.
  String? errorMessage;

  DateTime? dateRead;
  DateTime? dateDelivered;
  bool _isDelivered;
  DateTime? dateEdited;

  bool get isDelivered => dateDelivered != null ? true : _isDelivered;
  set isDelivered(bool b) => _isDelivered = b;

  /// Parts that have been unsent/retracted, as reported by [messageSummaryInfo].
  List<int> get retractedParts => messageSummaryInfo.firstOrNull?.retractedParts ?? [];

  /// True when this message has at least one retracted part.
  bool get hasUnsentParts => dateEdited != null && retractedParts.isNotEmpty;

  bool get isKeptAudio => itemType == 5 && subject != null;

  /// True when outgoing from this device with an unassigned temp GUID before server confirmation.
  bool get isSending => isFromMe == true && guid != null && guid!.startsWith("temp");

  /// The [scheduleType] of a message scheduled with Apple's Send Later.
  static const int sendLaterType = 2;

  /// A Send Later message that hasn't been sent: waiting ([isPendingSendLater]), refused ([isRefusedSendLater]) or
  /// canceled ([dateDeleted] set). Its [dateCreated] is when it is due. It never counts as its chat's latest message.
  bool get isSendLater => scheduleType == sendLaterType;

  /// A Send Later message still waiting to go out. The server reports these as sent, so nothing else tells them apart.
  bool get isPendingSendLater => isSendLater && dateDeleted == null && const {1, 2, 3}.contains(scheduleState);

  /// A Send Later message Apple refused, which won't go out.
  bool get isRefusedSendLater => isSendLater && dateDeleted == null && scheduleState == 4;

  bool get isSticker => associatedMessageType == "sticker" && associatedMessageGuid != null;

  bool get isStickerTapback => associatedMessageType == "2007" || associatedMessageType == "3007";

  /// A tapback or sticker on another message. Messages can be associated with others for other reasons (each turn of
  /// an iMessage app session points at the session's first message), so the type decides, not the link.
  bool get isReaction => associatedMessageGuid != null && _isReactionType(associatedMessageType);

  bool get isNameChange => itemType == 2;

  bool get isGroupPhotoEvent => itemType == 3 && (groupActionType ?? 0) > 0;

  bool get isGroupPhotoChanged => itemType == 3 && groupActionType == 1;

  bool get isGroupPhotoRemoved => itemType == 3 && groupActionType == 2;

  /// The group's current photo as state (`item_type` 3, `group_action_type` 3): the image is attached and no
  /// sender is recorded. Messages writes it again, under the GUID it already has and dated now, when it resends a
  /// group's photo, which can happen on any send into the group. It is not a person changing the photo; that is
  /// [isGroupPhotoChanged].
  bool get isGroupPhotoState => itemType == 3 && groupActionType == 3;

  bool get isReply => threadOriginatorGuid != null;

  Message({
    this.id,
    this.originalROWID,
    this.guid,
    this.chatId,
    this.chat,
    this.handleFk,
    this.handleId,
    this.handle,
    this.otherHandle,
    this.text,
    this.subject,
    this.country,
    this.error = 0,
    this.errorMessage,
    this.dateCreated,
    this.dateRead,
    this.dateDelivered,
    this._isDelivered = false,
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
    this.hasAttachments = false,
    this.hasReactions = false,
    List<Attachment>? attachments,
    List<Message>? associatedMessages,
    this.dateDeleted,
    this.metadata,
    this.threadOriginatorGuid,
    this.threadOriginatorPart,
    this.bigEmoji,
    List<AttributedBody>? attributedBody,
    List<MessageSummaryInfo>? messageSummaryInfo,
    this.payloadData,
    this.hasApplePayloadData = false,
    this.dateEdited,
    this.wasDeliveredQuietly = false,
    this.didNotifyRecipient = false,
    this.isBookmarked = false,
  }) : attachments = List<Attachment>.from(attachments ?? const []),
       associatedMessages = List<Message>.from(associatedMessages ?? const []),
       attributedBody = List<AttributedBody>.from(attributedBody ?? const []),
       messageSummaryInfo = List<MessageSummaryInfo>.from(messageSummaryInfo ?? const []) {
    chatId ??= chat?.id;
    handleFk ??= handle?.id;
  }

  factory Message.fromMap(Map<String, dynamic> json) {
    final parsedAttachments = (json['attachments'] as List? ?? const [])
        .whereType<Map>()
        .map((a) => Attachment.fromMap(Map<String, dynamic>.from(a)))
        .toList();

    List<AttributedBody> attributedBody = [];
    final rawAttributedBody = json["attributedBody"];
    if (rawAttributedBody != null) {
      final list = rawAttributedBody is Map
          ? [rawAttributedBody]
          : (rawAttributedBody is List ? rawAttributedBody : const []);
      try {
        attributedBody = list
            .whereType<Map>()
            .map((a) => AttributedBody.fromMap(Map<String, dynamic>.from(a)))
            .toList();
      } catch (_) {}
    }

    Map<String, dynamic>? metadata;
    final rawMetadata = json["metadata"];
    if (rawMetadata is String && rawMetadata.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMetadata);
        if (decoded is Map) {
          metadata = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    } else if (rawMetadata is Map) {
      metadata = Map<String, dynamic>.from(rawMetadata);
    }

    List<MessageSummaryInfo> msi = [];
    try {
      msi = (json['messageSummaryInfo'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => MessageSummaryInfo.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {}

    PayloadData? payloadData;
    try {
      payloadData = json['payloadData'] == null ? null : PayloadData.fromJson(json['payloadData']);
    } catch (_) {}

    // v2 servers decode the app balloon's archive themselves (`with=appPayload`), and read fields ours misses.
    // Where ours found no app at all, theirs is the app.
    final appPayload = json['appPayload'];
    final app = payloadData?.appData?.firstOrNull;
    if (appPayload is Map && app != null) {
      app.sessionId = appPayload['session_id'] as String? ?? app.sessionId;
      app.ldText = appPayload['summary'] as String? ?? app.ldText;
      app.url = appPayload['url'] as String? ?? app.url;
    } else if (appPayload is Map) {
      final caption = appPayload['caption'] as String?;
      payloadData = PayloadData(
        type: PayloadType.app,
        appData: [
          iMessageAppData(
            appName: appPayload['app_name'] as String?,
            ldText: appPayload['summary'] as String?,
            url: appPayload['url'] as String?,
            sessionId: appPayload['session_id'] as String?,
            userInfo: caption == null ? null : UserInfo(caption: caption),
          ),
        ],
      );
    }

    final rawHandle = json['handle'];
    final parsedHandle = rawHandle is Map ? Handle.fromMap(Map<String, dynamic>.from(rawHandle)) : null;

    return Message(
      id: json["ROWID"] ?? json['id'],
      originalROWID: json["originalROWID"],
      guid: json["guid"] as String?,
      chatId: json["chatId"] as int?,
      handleFk: json["handleFk"] as int? ?? parsedHandle?.id,
      handleId: json["handleId"] ?? 0,
      otherHandle: json["otherHandle"],
      text: _sanitizeString(attributedBody.firstOrNull?.string ?? json["text"] as String?),
      subject: json["subject"] as String?,
      country: json["country"] as String?,
      error: json["error"] ?? json["_error"] ?? 0,
      errorMessage: json['errorMessage'] as String?,
      dateCreated: _parseDate(json["dateCreated"]),
      dateRead: _parseDate(json["dateRead"]),
      dateDelivered: _parseDate(json["dateDelivered"]),
      isDelivered: json["isDelivered"] == true,
      isFromMe: json['isFromMe'] == true,
      hasDdResults: json['hasDdResults'] == true,
      datePlayed: _parseDate(json["datePlayed"]),
      hasEffectPlayed: json['hasEffectPlayed'] == true,
      itemType: json["itemType"] as int?,
      groupTitle: json["groupTitle"] as String?,
      groupActionType: json["groupActionType"] ?? 0,
      balloonBundleId: json["balloonBundleId"] as String?,
      associatedMessageGuid: json["associatedMessageGuid"]?.toString().replaceAll("bp:", "").split("/").last,
      associatedMessagePart: json["associatedMessagePart"] ??
          int.tryParse(json["associatedMessageGuid"].toString().replaceAll("p:", "").split("/").first),
      associatedMessageType: json["associatedMessageType"] as String?,
      associatedMessageEmoji: json["associatedMessageEmoji"] as String?,
      expressiveSendStyleId: json["expressiveSendStyleId"] as String?,
      scheduleType: json["scheduleType"] as int?,
      scheduleState: json["scheduleState"] as int?,
      handle: parsedHandle,
      attachments: parsedAttachments,
      hasAttachments: parsedAttachments.isNotEmpty || json['hasAttachments'] == true,
      hasReactions: json['hasReactions'] == true,
      dateDeleted: _parseDate(json["dateDeleted"]),
      metadata: metadata,
      threadOriginatorGuid: json['threadOriginatorGuid'] as String?,
      threadOriginatorPart: json['threadOriginatorPart'] as String?,
      attributedBody: attributedBody,
      messageSummaryInfo: msi,
      payloadData: payloadData,
      hasApplePayloadData: json['hasApplePayloadData'] == true || payloadData != null,
      dateEdited: _parseDate(json["dateEdited"]),
      wasDeliveredQuietly: json['wasDeliveredQuietly'] ?? false,
      didNotifyRecipient: json['didNotifyRecipient'] ?? false,
      isBookmarked: json['isBookmarked'] ?? false,
    );
  }

  /// This is purely because some Macs incorrectly report the dateCreated time.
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

  String get fullText => _sanitizeString([subject, text].where((e) => e != null && e.trim().isNotEmpty).join("\n"));

  // First condition is for macOS < 11 and second condition is for macOS >= 11.
  bool get isLegacyUrlPreview =>
      (balloonBundleId == "com.apple.messages.URLBalloonProvider" && (hasDdResults ?? false)) ||
      (((hasDdResults ?? false) || (isFromMe ?? false)) && _isUrl((text ?? "").trim()));

  String? get url => text?.replaceAll("\n", " ").split(" ").firstWhereOrNull((String e) => urlRegex.hasMatch(e));

  bool get isInteractive => balloonBundleId != null && !isLegacyUrlPreview;

  bool get isPhotoSlideshow => balloonBundleId?.split(":").last == 'com.apple.mobileslideshow.PhotosMessagesApp';

  String get interactiveText {
    if (payloadData?.urlData != null && payloadData!.urlData!.isNotEmpty && payloadData?.urlData?.first.url != null) {
      final uri = Uri.parse(payloadData!.urlData!.first.url!);
      return "Website: ${payloadData!.urlData!.first.title} (${uri.host.replaceFirst('www.', '')})";
    }

    final temp =
        balloonBundleIdMap[balloonBundleId?.split(":").first] ?? (balloonBundleId?.split(":").first ?? "Unknown");
    if (temp is Map) {
      return temp[balloonBundleId?.split(":").last] ?? (balloonBundleId?.split(":").last ?? "Unknown");
    }
    return temp.toString();
  }

  bool get isGroupEvent => groupTitle != null || (itemType ?? 0) > 0 || (groupActionType ?? 0) > 0;

  /// Resolved sender name for the group event from the hydrated [handle].
  String get groupEventText {
    final name = handle?.displayName ?? ((isFromMe ?? false) || handle == null ? 'You' : 'Unknown');
    return buildGroupEventText(name);
  }

  /// Build the group-event description string with a pre-resolved [senderName] and optional [otherName]
  /// (for add/remove participant events where the caller resolves [otherHandle] from the DB/state).
  String buildGroupEventText(String senderName, {String? otherName}) {
    // Before the sender is used: this row names nobody, and the fallback for a missing handle is "You".
    if (isGroupPhotoState) return "The group photo was updated.";

    String result = "Unknown group event";
    final name = senderName;
    final other = otherName ?? "someone";

    if (itemType == 1) {
      if (groupActionType == 0) {
        result = "$name added $other to the conversation.";
      } else if (groupActionType == 1) {
        result = "$name removed $other from the conversation.";
      }
    } else if (itemType == 2) {
      if (groupTitle != null) {
        result = "$name named the conversation \"$groupTitle\".";
      } else {
        result = "$name removed the name from the conversation.";
      }
    } else if (itemType == 3) {
      if (groupActionType == null || groupActionType == 0) {
        result = "$name left the conversation.";
      } else if (groupActionType == 1) {
        result = "$name changed the group photo.";
      } else if (groupActionType == 2) {
        result = "$name removed the group photo.";
      }
    } else if (itemType == 4 && groupActionType == 0) {
      result = "$name shared ${name == "You" ? "your" : "their"} location.";
    } else if (itemType == 5) {
      result = "$name kept an audio message.";
    } else if (itemType == 6) {
      result = "$name started a FaceTime call.";
    }

    return result;
  }

  bool get isParticipantEvent =>
      isGroupEvent && ((itemType == 1 && [0, 1].contains(groupActionType)) || [2, 3].contains(itemType));

  bool get isBigEmoji => bigEmoji ?? _shouldShowBigEmoji(fullText);

  List<Attachment> get realAttachments => attachments.where((e) => e.mimeType != null).toList();

  List<Attachment> get previewAttachments => attachments.where((e) => e.mimeType == null).toList();

  List<Message> get reactions => associatedMessages.where(_isTapback).toList();

  MessageStatusIndicator get indicatorToShow {
    if (!(isFromMe ?? false) || isSendLater) return MessageStatusIndicator.NONE;
    if (dateRead != null) return MessageStatusIndicator.READ;
    if (isDelivered) return MessageStatusIndicator.DELIVERED;
    if (dateDelivered != null) return MessageStatusIndicator.DELIVERED;
    if (dateCreated != null) return MessageStatusIndicator.SENT;
    return MessageStatusIndicator.NONE;
  }

  bool get hasAudioTranscript => attributedBody.any((i) => i.runs.any((e) => e.attributes?.audioTranscript != null));

  bool showTail(Message? newer) {
    // If there is no newer, or if the newer is a different sender.
    if (newer == null || !sameSender(newer) || newer.isGroupEvent || (threadOriginatorGuid == null && newer.isReply)) {
      return true;
    }
    // If newer is over a minute newer.
    return newer.dateCreated!.difference(dateCreated!).inMinutes.abs() > 1;
  }

  bool sameSender(Message? other) {
    return ((isFromMe ?? false) && isFromMe == other?.isFromMe) ||
        (!(isFromMe ?? false) && !(other?.isFromMe ?? true) && handleId == other?.handleId);
  }

  void generateTempGuid() {
    guid = "temp-${_randomString(8)}";
  }

  Message mergeWith(Message otherMessage) {
    return Message.mergeOnto(this, otherMessage);
  }

  int get normalizedThreadPart => threadOriginatorPart == null ? 0 : int.parse(threadOriginatorPart![0]);

  /// Pure thread-bubble visibility predicate; callers provide [olderPartCount] from message state (defaults to 1).
  bool showUpperMessage(Message olderMessage, {int olderPartCount = 1}) {
    // Make sure the older message is none of the following:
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

  /// What [incoming], a full or push copy of this stored message from the server, does to its schedule. A copy without
  /// schedule fields is an ordinary message, so on a Send Later message it means it was sent.
  ///
  /// Every place an incoming copy meets a stored one asks this, as copies arrive out of order.
  ScheduleUpdate scheduleUpdateFrom(Message incoming) {
    if (!isSendLater && !incoming.isSendLater) return ScheduleUpdate.none;
    if (!incoming.isSendLater) return ScheduleUpdate.apply;
    // Canceled or deleted here: only a sent copy says anything new.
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
    // Taken first: merging puts the later date, and an edited or missing text, of the two into newer.
    final (:date, :text, :body) = (date: newer.dateCreated, text: newer.text, body: newer.attributedBody);
    _mergeFields(newer, older);
    if (update == ScheduleUpdate.apply) {
      newer.dateCreated = date ?? newer.dateCreated;
      newer.text = text ?? older.text;
      // The older copy's formatting only fits the older text.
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
    if ((existing.dateDelivered == null && newMessage.dateDelivered != null) ||
        (existing.dateDelivered != null &&
            newMessage.dateDelivered != null &&
            existing.dateDelivered!.millisecondsSinceEpoch < newMessage.dateDelivered!.millisecondsSinceEpoch)) {
      existing.dateDelivered = newMessage.dateDelivered;
    }

    // Update is delivered
    if (existing._isDelivered != newMessage._isDelivered) {
      existing._isDelivered = newMessage._isDelivered;
    }

    // Update date read
    if ((existing.dateRead == null && newMessage.dateRead != null) ||
        (existing.dateRead != null &&
            newMessage.dateRead != null &&
            existing.dateRead!.millisecondsSinceEpoch < newMessage.dateRead!.millisecondsSinceEpoch)) {
      existing.dateRead = newMessage.dateRead;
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
    if (existing.dateEdited == null && newMessage.attributedBody.isNotEmpty) {
      existing.attributedBody = newMessage.attributedBody;
    }
    if (existing.dateEdited == null && newMessage.messageSummaryInfo.isNotEmpty) {
      existing.messageSummaryInfo = newMessage.messageSummaryInfo;
    }

    // Update error
    if (existing.error != newMessage.error) {
      existing.error = newMessage.error;
      existing.errorMessage = newMessage.errorMessage;
    } else {
      existing.errorMessage ??= newMessage.errorMessage;
    }

    // Update has Dd results
    if ((existing.hasDdResults == null && newMessage.hasDdResults != null) ||
        (!(existing.hasDdResults ?? false) && (newMessage.hasDdResults ?? false))) {
      existing.hasDdResults = newMessage.hasDdResults;
    }

    // Update metadata
    existing.metadata = _mergeTopLevelDicts(existing.metadata, newMessage.metadata);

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
    if (existing.chat == null && newMessage.chat != null) {
      existing.chat = newMessage.chat;
    }
    existing.chatId ??= newMessage.chatId ?? existing.chat?.id;

    // Update handle relationship
    if (existing.handle == null && newMessage.handle != null) {
      existing.handle = newMessage.handle;
    }
    existing.handleFk ??= newMessage.handleFk ?? existing.handle?.id;

    // Update attachments
    if (existing.attachments.isEmpty && newMessage.attachments.isNotEmpty) {
      existing.attachments.addAll(newMessage.attachments);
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

    // Bookmarks are local-only user state, so server merges never clear an existing bookmark.
    if (newMessage.isBookmarked) {
      existing.isBookmarked = true;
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
    // If the other message has an error, we want to show that.
    if (error == 0 && other.error != 0) return false;

    // Check null dates in order of what should be filled in first -> last.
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

    // Once we verify that all aren't null, compare dates in reverse order (last -> first).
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
    // An app balloon's session is only in a full copy.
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

  Message copyWith({
    int? id,
    int? originalROWID,
    String? guid,
    int? chatId,
    Chat? chat,
    int? handleFk,
    int? handleId,
    Handle? handle,
    int? otherHandle,
    String? text,
    String? subject,
    String? country,
    int? error,
    String? errorMessage,
    DateTime? dateCreated,
    DateTime? dateRead,
    DateTime? dateDelivered,
    bool? isDelivered,
    bool? isFromMe,
    bool? hasDdResults,
    DateTime? datePlayed,
    bool? hasEffectPlayed,
    int? itemType,
    String? groupTitle,
    int? groupActionType,
    String? balloonBundleId,
    String? associatedMessageGuid,
    int? associatedMessagePart,
    String? associatedMessageType,
    String? associatedMessageEmoji,
    String? expressiveSendStyleId,
    int? scheduleType,
    int? scheduleState,
    bool? hasAttachments,
    bool? hasReactions,
    List<Attachment>? attachments,
    List<Message>? associatedMessages,
    DateTime? dateDeleted,
    Map<String, dynamic>? metadata,
    String? threadOriginatorGuid,
    String? threadOriginatorPart,
    bool? bigEmoji,
    List<AttributedBody>? attributedBody,
    List<MessageSummaryInfo>? messageSummaryInfo,
    PayloadData? payloadData,
    bool? hasApplePayloadData,
    DateTime? dateEdited,
    bool? wasDeliveredQuietly,
    bool? didNotifyRecipient,
    bool? isBookmarked,
  }) {
    return Message(
      id: id ?? this.id,
      originalROWID: originalROWID ?? this.originalROWID,
      guid: guid ?? this.guid,
      chatId: chatId ?? this.chatId,
      chat: chat ?? this.chat,
      handleFk: handleFk ?? this.handleFk,
      handleId: handleId ?? this.handleId,
      handle: handle ?? this.handle,
      otherHandle: otherHandle ?? this.otherHandle,
      text: text ?? this.text,
      subject: subject ?? this.subject,
      country: country ?? this.country,
      error: error ?? this.error,
      errorMessage: errorMessage ?? this.errorMessage,
      dateCreated: dateCreated ?? this.dateCreated,
      dateRead: dateRead ?? this.dateRead,
      dateDelivered: dateDelivered ?? this.dateDelivered,
      isDelivered: isDelivered ?? _isDelivered,
      isFromMe: isFromMe ?? this.isFromMe,
      hasDdResults: hasDdResults ?? this.hasDdResults,
      datePlayed: datePlayed ?? this.datePlayed,
      hasEffectPlayed: hasEffectPlayed ?? this.hasEffectPlayed,
      itemType: itemType ?? this.itemType,
      groupTitle: groupTitle ?? this.groupTitle,
      groupActionType: groupActionType ?? this.groupActionType,
      balloonBundleId: balloonBundleId ?? this.balloonBundleId,
      associatedMessageGuid: associatedMessageGuid ?? this.associatedMessageGuid,
      associatedMessagePart: associatedMessagePart ?? this.associatedMessagePart,
      associatedMessageType: associatedMessageType ?? this.associatedMessageType,
      associatedMessageEmoji: associatedMessageEmoji ?? this.associatedMessageEmoji,
      expressiveSendStyleId: expressiveSendStyleId ?? this.expressiveSendStyleId,
      scheduleType: scheduleType ?? this.scheduleType,
      scheduleState: scheduleState ?? this.scheduleState,
      hasAttachments: hasAttachments ?? this.hasAttachments,
      hasReactions: hasReactions ?? this.hasReactions,
      attachments: attachments ?? List<Attachment>.from(this.attachments),
      associatedMessages: associatedMessages ?? List<Message>.from(this.associatedMessages),
      dateDeleted: dateDeleted ?? this.dateDeleted,
      metadata: metadata ?? (this.metadata == null ? null : Map<String, dynamic>.from(this.metadata!)),
      threadOriginatorGuid: threadOriginatorGuid ?? this.threadOriginatorGuid,
      threadOriginatorPart: threadOriginatorPart ?? this.threadOriginatorPart,
      bigEmoji: bigEmoji ?? this.bigEmoji,
      attributedBody: attributedBody ?? List<AttributedBody>.from(this.attributedBody),
      messageSummaryInfo: messageSummaryInfo ?? List<MessageSummaryInfo>.from(this.messageSummaryInfo),
      payloadData: payloadData ?? this.payloadData,
      hasApplePayloadData: hasApplePayloadData ?? this.hasApplePayloadData,
      dateEdited: dateEdited ?? this.dateEdited,
      wasDeliveredQuietly: wasDeliveredQuietly ?? this.wasDeliveredQuietly,
      didNotifyRecipient: didNotifyRecipient ?? this.didNotifyRecipient,
      isBookmarked: isBookmarked ?? this.isBookmarked,
    );
  }

  Map<String, dynamic> toMap() {
    final resolvedChatId = chatId ?? chat?.id;
    final resolvedHandleFk = handleFk ?? handle?.id;
    return {
      "ROWID": id,
      "originalROWID": originalROWID,
      "guid": guid,
      "chatId": ?resolvedChatId,
      "handleFk": ?resolvedHandleFk,
      "handleId": handleId,
      "otherHandle": otherHandle,
      "text": _sanitizeString(text),
      "subject": subject,
      "country": country,
      "_error": error,
      "errorMessage": errorMessage,
      "dateCreated": dateCreated?.millisecondsSinceEpoch,
      "dateRead": dateRead?.millisecondsSinceEpoch,
      "dateDelivered": dateDelivered?.millisecondsSinceEpoch,
      "isDelivered": _isDelivered,
      "isFromMe": isFromMe ?? false,
      "hasDdResults": hasDdResults ?? false,
      "datePlayed": datePlayed?.millisecondsSinceEpoch,
      "hasEffectPlayed": hasEffectPlayed,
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
      "handle": handle?.toMap(),
      "hasAttachments": hasAttachments,
      "attachments": attachments.map((a) => a.toMap()).toList(),
      "hasReactions": hasReactions,
      "dateDeleted": dateDeleted?.millisecondsSinceEpoch,
      "metadata": metadata == null ? null : jsonEncode(metadata),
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

const _baseTapbackTypes = {'love', 'like', 'dislike', 'laugh', 'emphasize', 'question'};

final _reactionAssociatedTypes = <String>{
  ..._baseTapbackTypes,
  ..._baseTapbackTypes.map((e) => '-$e'),
  for (int i = 0; i <= 7; i++) ...['${2000 + i}', '${3000 + i}'],
  'sticker',
  '1000',
  '4000',
  '4001',
};

bool _isReactionType(String? type) => type != null && _reactionAssociatedTypes.contains(type);

bool _isTapback(Message message) {
  final type = message.associatedMessageType;
  if (type == '2006' || type == '3006') {
    return message.associatedMessageEmoji?.isNotEmpty ?? false;
  }
  if (type == '2007' || type == '3007') return true;
  return _baseTapbackTypes.contains(type?.replaceAll('-', ''));
}

final _strictUrlRegex = RegExp(
  r"^((((H|h)(T|t)|(F|f))(T|t)(P|p)((S|s)?))\://)?"
  r"(www\.|[a-zA-Z0-9]\.)?[a-zA-Z0-9\-\.]+\.[a-zA-Z]{2,6}"
  r"(\:[0-9]{1,5})*(/($|[a-zA-Z0-9\.\,\;\?\'\\\+&%\$#\=~_\-]+))*$",
);

bool _isUrl(String value) => value.isNotEmpty && _strictUrlRegex.hasMatch(value);

const _objectReplacementChar = '\uFFFC';

String _sanitizeString(String? input) => input?.replaceAll(_objectReplacementChar, '') ?? '';

bool _shouldShowBigEmoji(String text) {
  final sanitized = _sanitizeString(text);
  if (sanitized.isEmpty) return false;
  if (emojiRegex.firstMatch(sanitized) == null) return false;

  final matches = emojiRegex.allMatches(sanitized).toList();
  final replaced = sanitized.replaceAll(emojiRegex, '').replaceAll(String.fromCharCode(65039), '').trim();
  return matches.length <= 3 && replaced.isEmpty;
}

const _randomChars = 'AaBbCcDdEeFfGgHhIiJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz1234567890';

String _randomString(int length) {
  final rng = Random();
  return String.fromCharCodes(
    Iterable.generate(length, (_) => _randomChars.codeUnitAt(rng.nextInt(_randomChars.length))),
  );
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  if (value is DateTime) return value;
  return null;
}

Map<String, dynamic> _mergeTopLevelDicts(Map<String, dynamic>? d1, Map<String, dynamic>? d2) {
  if (d1 == null && d2 == null) return {};
  if (d1 == null && d2 != null) return Map<String, dynamic>.from(d2);
  if (d1 != null && d2 == null) return d1;

  for (final entry in d2!.entries) {
    if (d1!.containsKey(entry.key)) continue;
    d1[entry.key] = entry.value;
  }
  return d1!;
}
