import 'dart:convert';

import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:objectbox/objectbox.dart';

import 'attachment.dart';
import 'chat.dart';
import 'handle.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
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
  bool? hasDdResults;
  DateTime? datePlayed;
  bool hasEffectPlayed;
  int? itemType;
  String? groupTitle;
  int? groupActionType;
  String? balloonBundleId;

  @Index(type: IndexType.value)
  String? associatedMessageGuid;

  int? associatedMessagePart;
  String? associatedMessageType;

  @Property(uid: 4673117792989945365)
  String? associatedMessageEmoji;

  String? expressiveSendStyleId;

  @Property(uid: 7495848742453231999)
  int? scheduleType;

  @Property(uid: 8073788783514481244)
  int? scheduleState;

  Handle? handle;
  bool hasAttachments;
  bool hasReactions;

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

  int error;
  String? errorMessage;
  DateTime? dateRead;
  DateTime? dateDelivered;

  bool _isDelivered;
  bool get isDelivered => (dateDelivered != null) ? true : _isDelivered;
  set isDelivered(bool b) => _isDelivered = b;

  DateTime? dateEdited;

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
    this.dateRead,
    this.dateDelivered,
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
    this.dateEdited,
    this.wasDeliveredQuietly = false,
    this.didNotifyRecipient = false,
    this.isBookmarked = false,
  })  : error = error ?? 0,
        _isDelivered = isDelievered ?? false {
    if (associatedMessages.isEmpty) associatedMessages = [];
    if (attributedBody.isEmpty) attributedBody = [];
    if (messageSummaryInfo.isEmpty) messageSummaryInfo = [];
  }
}
