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
  @Transient()
  Map<String, dynamic>? _metadata;
  @Transient()
  String? _rawMetadata;
  @Transient()
  bool _metadataDecoded = true;

  Map<String, dynamic>? get metadata {
    if (!_metadataDecoded) {
      if (_rawMetadata == null) {
        _metadata = null;
      } else {
        try {
          final decoded = jsonDecode(_rawMetadata!);
          _metadata = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
        } catch (_) {
          _metadata = null;
        }
      }
      _metadataDecoded = true;
    }
    return _metadata;
  }

  set metadata(Map<String, dynamic>? value) {
    _metadata = value;
    _rawMetadata = null;
    _metadataDecoded = true;
  }

  String? threadOriginatorGuid;
  String? threadOriginatorPart;

  List<Message> associatedMessages = [];
  bool? bigEmoji;

  @Transient()
  List<AttributedBody> _attributedBody = [];
  @Transient()
  String? _rawAttributedBody;
  @Transient()
  bool _attributedBodyDecoded = true;

  List<AttributedBody> get attributedBody {
    if (!_attributedBodyDecoded) {
      if (_rawAttributedBody == null || _rawAttributedBody == '[]') {
        _attributedBody = <AttributedBody>[];
      } else {
        try {
          final decoded = jsonDecode(_rawAttributedBody!);
          _attributedBody = decoded is List
              ? decoded.whereType<Map>().map((e) => AttributedBody.fromMap(Map<String, dynamic>.from(e))).toList()
              : <AttributedBody>[];
        } catch (_) {
          _attributedBody = <AttributedBody>[];
        }
      }
      _attributedBodyDecoded = true;
    }
    return _attributedBody;
  }

  set attributedBody(List<AttributedBody> value) {
    _attributedBody = value;
    _rawAttributedBody = null;
    _attributedBodyDecoded = true;
  }

  @Transient()
  List<MessageSummaryInfo> _messageSummaryInfo = [];
  @Transient()
  String? _rawMessageSummaryInfo;
  @Transient()
  bool _messageSummaryInfoDecoded = true;

  List<MessageSummaryInfo> get messageSummaryInfo {
    if (!_messageSummaryInfoDecoded) {
      if (_rawMessageSummaryInfo == null || _rawMessageSummaryInfo == '[]') {
        _messageSummaryInfo = <MessageSummaryInfo>[];
      } else {
        try {
          final decoded = jsonDecode(_rawMessageSummaryInfo!);
          _messageSummaryInfo = decoded is List
              ? decoded.whereType<Map>().map((e) => MessageSummaryInfo.fromJson(Map<String, dynamic>.from(e))).toList()
              : <MessageSummaryInfo>[];
        } catch (_) {
          _messageSummaryInfo = <MessageSummaryInfo>[];
        }
      }
      _messageSummaryInfoDecoded = true;
    }
    return _messageSummaryInfo;
  }

  set messageSummaryInfo(List<MessageSummaryInfo> value) {
    _messageSummaryInfo = value;
    _rawMessageSummaryInfo = null;
    _messageSummaryInfoDecoded = true;
  }

  @Transient()
  PayloadData? _payloadData;
  @Transient()
  String? _rawPayloadData;
  @Transient()
  bool _payloadDataDecoded = true;

  PayloadData? get payloadData {
    if (!_payloadDataDecoded) {
      if (_rawPayloadData == null) {
        _payloadData = null;
      } else {
        try {
          final decoded = jsonDecode(_rawPayloadData!);
          _payloadData = decoded is Map ? PayloadData.fromJson(Map<String, dynamic>.from(decoded)) : null;
        } catch (_) {
          _payloadData = null;
        }
      }
      _payloadDataDecoded = true;
    }
    return _payloadData;
  }

  set payloadData(PayloadData? value) {
    _payloadData = value;
    _rawPayloadData = null;
    _payloadDataDecoded = true;
  }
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

  String? get dbAttributedBody {
    if (!_attributedBodyDecoded) return _rawAttributedBody ?? '[]';
    if (_attributedBody.isEmpty) return '[]';
    return jsonEncode(_attributedBody.map((e) => e.toMap()).toList());
  }

  set dbAttributedBody(String? json) {
    if (json == null || json == '[]') {
      _rawAttributedBody = null;
      _attributedBody = <AttributedBody>[];
      _attributedBodyDecoded = true;
    } else {
      _rawAttributedBody = json;
      _attributedBodyDecoded = false;
    }
  }

  String? get dbMessageSummaryInfo {
    if (!_messageSummaryInfoDecoded) return _rawMessageSummaryInfo ?? '[]';
    if (_messageSummaryInfo.isEmpty) return '[]';
    return jsonEncode(_messageSummaryInfo.map((e) => e.toJson()).toList());
  }

  set dbMessageSummaryInfo(String? json) {
    if (json == null || json == '[]') {
      _rawMessageSummaryInfo = null;
      _messageSummaryInfo = <MessageSummaryInfo>[];
      _messageSummaryInfoDecoded = true;
    } else {
      _rawMessageSummaryInfo = json;
      _messageSummaryInfoDecoded = false;
    }
  }

  String? get dbPayloadData {
    if (!_payloadDataDecoded) return _rawPayloadData;
    return _payloadData == null ? null : jsonEncode(_payloadData!.toJson());
  }

  set dbPayloadData(String? json) {
    if (json == null) {
      _rawPayloadData = null;
      _payloadData = null;
      _payloadDataDecoded = true;
    } else {
      _rawPayloadData = json;
      _payloadDataDecoded = false;
    }
  }

  String? get dbMetadata {
    if (!_metadataDecoded) return _rawMetadata;
    return _metadata == null ? null : jsonEncode(_metadata);
  }

  set dbMetadata(String? json) {
    if (json == null) {
      _rawMetadata = null;
      _metadata = null;
      _metadataDecoded = true;
    } else {
      _rawMetadata = json;
      _metadataDecoded = false;
    }
  }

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
    Map<String, dynamic>? metadata,
    this.threadOriginatorGuid,
    this.threadOriginatorPart,
    List<AttributedBody> attributedBody = const [],
    List<MessageSummaryInfo> messageSummaryInfo = const [],
    PayloadData? payloadData,
    this.hasApplePayloadData = false,
    this.dateEdited,
    this.wasDeliveredQuietly = false,
    this.didNotifyRecipient = false,
    this.isBookmarked = false,
  })  : error = error ?? 0,
        _isDelivered = isDelievered ?? false,
        _metadata = metadata,
        _attributedBody = attributedBody.isEmpty ? <AttributedBody>[] : attributedBody,
        _messageSummaryInfo = messageSummaryInfo.isEmpty ? <MessageSummaryInfo>[] : messageSummaryInfo,
        _payloadData = payloadData {
    if (associatedMessages.isEmpty) associatedMessages = [];
  }
}
