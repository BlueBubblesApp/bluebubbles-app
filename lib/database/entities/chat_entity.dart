import 'package:bluebubbles/helpers/types/classes/chat_service_type.dart';
import 'package:bluebubbles/helpers/types/helpers/group_photo_helpers.dart';
import 'package:faker/faker.dart';

import 'handle_entity.dart';
import 'message_entity.dart';

/// Typed notification mute mode persisted in [Chat.muteType].
enum ChatMuteType {
  mute('mute'),
  muteIndividuals('mute_individuals'),
  temporaryMute('temporary_mute'),
  textDetection('text_detection');

  const ChatMuteType(this.key);

  /// Stable database string value.
  final String key;

  /// Parses a persisted [Chat.muteType] string, returning `null` if unmuted or unrecognized.
  static ChatMuteType? fromKey(String? key) {
    return switch (key) {
      'mute' => ChatMuteType.mute,
      'mute_individuals' => ChatMuteType.muteIndividuals,
      'temporary_mute' => ChatMuteType.temporaryMute,
      'text_detection' => ChatMuteType.textDetection,
      _ => null,
    };
  }
}

class Chat {
  int? id;
  String guid;
  String? chatIdentifier;
  bool? isArchived;
  String? muteType;
  String? muteArgs;

  /// Parsed [ChatMuteType] corresponding to [muteType], or `null` when unmuted.
  ChatMuteType? get parsedMuteType => ChatMuteType.fromKey(muteType);

  /// Whether all notifications for this chat are completely muted.
  bool get isMuted => parsedMuteType == ChatMuteType.mute;
  bool? isPinned;
  bool? hasUnreadMessage;
  String? displayName;
  bool? autoSendReadReceipts;
  bool? autoSendTypingIndicators;
  String? textFieldText;

  /// JSON list of the draft's runs over [textFieldText].
  String? textFieldRuns;
  List<String> textFieldAttachments;

  /// Foreign key to the latest message row, paired with optional hydrated [latestMessage].
  int? latestMessageId;
  Message? latestMessage;

  /// Sort-key timestamp of the latest message for O(1) chat-list ordering.
  DateTime? latestMessageDate;

  DateTime? dateDeleted;
  int? style;
  bool lockChatName;
  bool lockChatIcon;
  String? lastReadMessageGuid;
  String? customThemeLight;
  String? customThemeDark;

  /// [ChatWallpaperType.name] — "none" (default/absent), "image", or "dynamic".
  String? wallpaperType;

  /// [DynamicWallpaperDefinition.id] of the selected dynamic wallpaper, when
  /// [wallpaperType] is "dynamic". Null otherwise.
  String? dynamicWallpaperId;

  /// JSON-encoded config map for [dynamicWallpaperId], via [WallpaperConfigCodec].
  String? dynamicWallpaperConfig;

  /// The group photo this app last showed an event for, as chat.db names it (`groupPhotoGuid`). Written only when a
  /// group-photo message is kept, never from a chat the server sends, so a sync that also carries the photo's row
  /// cannot overwrite it before the row is compared. See `group_photo_helpers.dart`.
  String? knownGroupPhotoGuid;

  /// The group photo the server says this chat has now, read from its `properties`. Not stored: it is only compared
  /// with [knownGroupPhotoGuid] while the message that came with it is handled.
  String? serverGroupPhotoGuid;

  String? customAvatarPath;
  String? customBackgroundPath;
  int? pinIndex;

  /// Every handle linked to this chat. A person can appear here twice: macOS links a merged iMessage/SMS
  /// conversation to both of their handles, one per service, with the same address.
  ///
  /// Wherever the number or the list of members matters (titles, member counts, avatars, pickers, matching a
  /// chat to a set of addresses), read [people]. Read [handles] for the handle rows themselves: ids, ROWIDs,
  /// sync, and finding the handle a message came from. `handles.first` is always `people.first`.
  List<Handle> handles;

  /// IDs of custom chat groups this chat belongs to.
  List<int> customGroupIds;

  /// Alias for [handles], preserved for serialization/caller compatibility.
  List<Handle> get participants => handles;
  set participants(List<Handle> value) => handles = value;

  /// The members of this chat, one handle per address, in [handles] order.
  List<Handle> get people => peopleIn(handles);

  /// [handles] collapsed to one handle per address, keeping the first. Which of a person's handles survives
  /// does not matter to a caller: contacts, names and avatars all resolve by address. The service cannot pick
  /// one either, because [service] is read from the GUID prefix, which macOS 26 rewrote to `any`.
  static List<Handle> peopleIn(Iterable<Handle> handles) {
    final seen = <String>{};
    return handles.where((h) => seen.add(h.address)).toList();
  }

  String? _fakeName;

  String get fakeName {
    if (_fakeName != null) return _fakeName!;
    final color = faker.color.color();
    final animal = faker.animal.name();
    _fakeName = "${_capitalizeWords(color)} ${_capitalizeWords(animal)}";
    return _fakeName!;
  }

  Chat({
    this.id,
    required this.guid,
    this.chatIdentifier,
    this.isArchived = false,
    this.isPinned = false,
    this.muteType,
    this.muteArgs,
    this.hasUnreadMessage = false,
    this.displayName,
    this.customAvatarPath,
    this.customBackgroundPath,
    this.pinIndex,
    this.latestMessageId,
    this.latestMessage,
    DateTime? latestMessageDate,
    List<Handle>? handles,
    List<Handle>? participants,
    List<int>? customGroupIds,
    this.autoSendReadReceipts,
    this.autoSendTypingIndicators,
    this.textFieldText,
    this.textFieldRuns,
    List<String>? textFieldAttachments,
    this.dateDeleted,
    this.style,
    this.lockChatName = false,
    this.lockChatIcon = false,
    this.lastReadMessageGuid,
    this.customThemeLight,
    this.customThemeDark,
    this.wallpaperType,
    this.dynamicWallpaperId,
    this.dynamicWallpaperConfig,
    this.knownGroupPhotoGuid,
    this.serverGroupPhotoGuid,
  }) : handles = List<Handle>.from(handles ?? participants ?? const []),
       customGroupIds = List<int>.from(customGroupIds ?? const []),
       textFieldAttachments = List<String>.from(textFieldAttachments ?? const []),
       latestMessageDate = latestMessageDate ?? latestMessage?.dateCreated {
    latestMessageId ??= latestMessage?.id;
  }

  factory Chat.fromMap(Map<String, dynamic> json) {
    final lastMsgRaw = json['lastMessage'];
    final message = lastMsgRaw is Map ? Message.fromMap(Map<String, dynamic>.from(lastMsgRaw)) : null;
    final rawParticipants = (json['participants'] ?? json['handles']) as List? ?? const [];
    return Chat(
      id: json["ROWID"] ?? json["id"],
      guid: json["guid"] as String,
      chatIdentifier: json["chatIdentifier"] as String?,
      handles: rawParticipants.whereType<Map>().map((e) => Handle.fromMap(Map<String, dynamic>.from(e))).toList(),
      customGroupIds: (json["customGroupIds"] as List?)?.cast<int>() ?? const [],
      isArchived: json['isArchived'] ?? false,
      muteType: json["muteType"] as String?,
      muteArgs: json["muteArgs"] as String?,
      isPinned: json["isPinned"] ?? false,
      hasUnreadMessage: json["hasUnreadMessage"] ?? false,
      latestMessageId: (json["dbLatestMessageId"] ?? json["latestMessageId"]) as int? ?? message?.id,
      latestMessage: message,
      latestMessageDate: _parseDate(json["dbOnlyLatestMessageDate"] ?? json["latestMessageDate"]) ??
          message?.dateCreated,
      displayName: json["displayName"] as String?,
      customAvatarPath: (json['_customAvatarPath'] ?? json['customAvatarPath']) as String?,
      customBackgroundPath: (json['_customBackgroundPath'] ?? json['customBackgroundPath']) as String?,
      pinIndex: (json['_pinIndex'] ?? json['pinIndex']) as int?,
      autoSendReadReceipts: json["autoSendReadReceipts"] as bool?,
      autoSendTypingIndicators: json["autoSendTypingIndicators"] as bool?,
      dateDeleted: _parseDate(json["dateDeleted"]),
      style: json["style"] as int?,
      lockChatName: json["lockChatName"] ?? false,
      lockChatIcon: json["lockChatIcon"] ?? false,
      lastReadMessageGuid: json["lastReadMessageGuid"] as String?,
      customThemeLight: json["customThemeLight"] as String?,
      customThemeDark: json["customThemeDark"] as String?,
      wallpaperType: json["wallpaperType"] as String?,
      dynamicWallpaperId: json["dynamicWallpaperId"] as String?,
      dynamicWallpaperConfig: json["dynamicWallpaperConfig"] as String?,
      knownGroupPhotoGuid: json["knownGroupPhotoGuid"] as String?,
      // `serverGroupPhotoGuid` when the map is our own `toMap`, `properties` when it came from the server.
      serverGroupPhotoGuid: json["serverGroupPhotoGuid"] as String? ?? groupPhotoGuidInProperties(json["properties"]),
      textFieldText: json["textFieldText"] as String?,
      textFieldRuns: json["textFieldRuns"] as String?,
      textFieldAttachments: (json["textFieldAttachments"] as List?)?.cast<String>() ?? const [],
    );
  }

  /// Get a chat's title.
  String getTitle() => (displayName == null || displayName!.trim().isEmpty) ? getChatCreatorSubtitle() : displayName!;

  /// Get a chat's fallback title derived from its members or identifier.
  String getChatCreatorSubtitle() {
    final people = this.people;
    final count = people.length;
    if (count == 0) {
      final identifier = chatIdentifier ?? guid;
      if (identifier.startsWith("urn:biz")) {
        return "Business Chat";
      }
      return identifier;
    } else if (count == 1) {
      return people.first.displayName;
    }

    if (count <= 4) {
      final buffer = StringBuffer();
      for (int i = 0; i < count; i++) {
        if (i > 0) buffer.write(i == count - 1 ? ' & ' : ', ');
        buffer.write(people[i].shortName);
      }
      return buffer.toString();
    } else {
      final buffer = StringBuffer();
      for (int i = 0; i < 3; i++) {
        if (i > 0) buffer.write(', ');
        buffer.write(people[i].shortName);
      }
      buffer.write(' & ${count - 3} others');
      return buffer.toString();
    }
  }

  /// The messaging service this chat belongs to, derived from the GUID prefix.
  ChatServiceType get service => ChatServiceType.fromGuid(guid);

  bool get isTextForwarding => service == ChatServiceType.sms;

  bool get isSMS => service == ChatServiceType.sms;

  bool get isIMessage => service == ChatServiceType.iMessage;

  /// chat.db's style (43 group, 45 one-to-one) is authoritative. Without it, fall back to counting [people]:
  /// a merged iMessage/SMS chat links two handles for one person, so the raw handle count would call it a group.
  bool get isGroup => style != null ? style == 43 : people.length > 1;

  Chat merge(Chat other) {
    id ??= other.id;
    customAvatarPath ??= other.customAvatarPath;
    customBackgroundPath ??= other.customBackgroundPath;
    pinIndex ??= other.pinIndex;
    autoSendReadReceipts ??= other.autoSendReadReceipts;
    autoSendTypingIndicators ??= other.autoSendTypingIndicators;
    if (textFieldText == null) {
      textFieldText = other.textFieldText;
      textFieldRuns = other.textFieldRuns;
    }
    if (textFieldAttachments.isEmpty) {
      textFieldAttachments.addAll(other.textFieldAttachments);
    }
    chatIdentifier ??= other.chatIdentifier;
    displayName ??= other.displayName;
    if (handles.isEmpty) {
      handles.addAll(other.handles);
    }
    if (customGroupIds.isEmpty) {
      customGroupIds.addAll(other.customGroupIds);
    }
    hasUnreadMessage ??= other.hasUnreadMessage;
    isArchived ??= other.isArchived;
    isPinned ??= other.isPinned;
    if (latestMessage == null && other.latestMessage != null) {
      latestMessage = other.latestMessage;
      latestMessageId ??= other.latestMessage!.id;
      latestMessageDate ??= other.latestMessage!.dateCreated;
    }
    latestMessageId ??= other.latestMessageId;
    latestMessageDate ??= other.latestMessageDate;
    muteType ??= other.muteType;
    muteArgs ??= other.muteArgs;
    dateDeleted ??= other.dateDeleted;
    style ??= other.style;
    lastReadMessageGuid ??= other.lastReadMessageGuid;
    customThemeLight ??= other.customThemeLight;
    customThemeDark ??= other.customThemeDark;
    wallpaperType ??= other.wallpaperType;
    dynamicWallpaperId ??= other.dynamicWallpaperId;
    dynamicWallpaperConfig ??= other.dynamicWallpaperConfig;
    knownGroupPhotoGuid ??= other.knownGroupPhotoGuid;
    serverGroupPhotoGuid ??= other.serverGroupPhotoGuid;
    return this;
  }

  /// Sorts pinned chats by [pinIndex] first, then pinned chats without index, then newest [latestMessageDate] first.
  static int sort(Chat a, Chat b) {
    final aPinned = a.isPinned ?? false;
    final bPinned = b.isPinned ?? false;

    if (aPinned && bPinned && a.pinIndex != null && b.pinIndex != null) {
      return a.pinIndex!.compareTo(b.pinIndex!);
    }
    if (bPinned && b.pinIndex != null && (!aPinned || a.pinIndex == null)) return 1;
    if (aPinned && a.pinIndex != null && (!bPinned || b.pinIndex == null)) return -1;

    if (!aPinned && bPinned) return 1;
    if (aPinned && !bPinned) return -1;

    final aDate = a.latestMessageDate ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bDate = b.latestMessageDate ?? DateTime.fromMillisecondsSinceEpoch(0);
    return bDate.compareTo(aDate);
  }

  Chat copyWith({
    int? id,
    String? guid,
    String? chatIdentifier,
    bool? isArchived,
    String? muteType,
    String? muteArgs,
    bool? isPinned,
    bool? hasUnreadMessage,
    String? displayName,
    String? customAvatarPath,
    String? customBackgroundPath,
    int? pinIndex,
    int? latestMessageId,
    Message? latestMessage,
    DateTime? latestMessageDate,
    List<Handle>? handles,
    List<int>? customGroupIds,
    bool? autoSendReadReceipts,
    bool? autoSendTypingIndicators,
    String? textFieldText,
    String? textFieldRuns,
    List<String>? textFieldAttachments,
    DateTime? dateDeleted,
    int? style,
    bool? lockChatName,
    bool? lockChatIcon,
    String? lastReadMessageGuid,
    String? customThemeLight,
    String? customThemeDark,
    String? wallpaperType,
    String? dynamicWallpaperId,
    String? dynamicWallpaperConfig,
    String? knownGroupPhotoGuid,
    String? serverGroupPhotoGuid,
  }) {
    return Chat(
      id: id ?? this.id,
      guid: guid ?? this.guid,
      chatIdentifier: chatIdentifier ?? this.chatIdentifier,
      isArchived: isArchived ?? this.isArchived,
      muteType: muteType ?? this.muteType,
      muteArgs: muteArgs ?? this.muteArgs,
      isPinned: isPinned ?? this.isPinned,
      hasUnreadMessage: hasUnreadMessage ?? this.hasUnreadMessage,
      displayName: displayName ?? this.displayName,
      customAvatarPath: customAvatarPath ?? this.customAvatarPath,
      customBackgroundPath: customBackgroundPath ?? this.customBackgroundPath,
      pinIndex: pinIndex ?? this.pinIndex,
      latestMessageId: latestMessageId ?? this.latestMessageId,
      latestMessage: latestMessage ?? this.latestMessage,
      latestMessageDate: latestMessageDate ?? this.latestMessageDate,
      handles: handles ?? List<Handle>.from(this.handles),
      customGroupIds: customGroupIds ?? List<int>.from(this.customGroupIds),
      autoSendReadReceipts: autoSendReadReceipts ?? this.autoSendReadReceipts,
      autoSendTypingIndicators: autoSendTypingIndicators ?? this.autoSendTypingIndicators,
      textFieldText: textFieldText ?? this.textFieldText,
      textFieldRuns: textFieldRuns ?? this.textFieldRuns,
      textFieldAttachments: textFieldAttachments ?? List<String>.from(this.textFieldAttachments),
      dateDeleted: dateDeleted ?? this.dateDeleted,
      style: style ?? this.style,
      lockChatName: lockChatName ?? this.lockChatName,
      lockChatIcon: lockChatIcon ?? this.lockChatIcon,
      lastReadMessageGuid: lastReadMessageGuid ?? this.lastReadMessageGuid,
      customThemeLight: customThemeLight ?? this.customThemeLight,
      customThemeDark: customThemeDark ?? this.customThemeDark,
      wallpaperType: wallpaperType ?? this.wallpaperType,
      dynamicWallpaperId: dynamicWallpaperId ?? this.dynamicWallpaperId,
      dynamicWallpaperConfig: dynamicWallpaperConfig ?? this.dynamicWallpaperConfig,
      knownGroupPhotoGuid: knownGroupPhotoGuid ?? this.knownGroupPhotoGuid,
      serverGroupPhotoGuid: serverGroupPhotoGuid ?? this.serverGroupPhotoGuid,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "ROWID": id,
      "guid": guid,
      "chatIdentifier": chatIdentifier,
      "isArchived": isArchived ?? false,
      "muteType": muteType,
      "muteArgs": muteArgs,
      "isPinned": isPinned ?? false,
      "displayName": displayName,
      "participants": handles.map((item) => item.toMap()).toList(),
      "hasUnreadMessage": hasUnreadMessage ?? false,
      "_customAvatarPath": customAvatarPath,
      "_customBackgroundPath": customBackgroundPath,
      "_pinIndex": pinIndex,
      "autoSendReadReceipts": autoSendReadReceipts,
      "autoSendTypingIndicators": autoSendTypingIndicators,
      "dateDeleted": dateDeleted?.millisecondsSinceEpoch,
      "style": style,
      "lockChatName": lockChatName,
      "lockChatIcon": lockChatIcon,
      "lastReadMessageGuid": lastReadMessageGuid,
      "customThemeLight": customThemeLight,
      "customThemeDark": customThemeDark,
      "wallpaperType": wallpaperType,
      "dynamicWallpaperId": dynamicWallpaperId,
      "dynamicWallpaperConfig": dynamicWallpaperConfig,
      "knownGroupPhotoGuid": knownGroupPhotoGuid,
      "serverGroupPhotoGuid": serverGroupPhotoGuid,
      "textFieldText": textFieldText,
      "textFieldRuns": textFieldRuns,
      "textFieldAttachments": textFieldAttachments,
      "dbOnlyLatestMessageDate": latestMessageDate?.millisecondsSinceEpoch,
      "dbLatestMessageId": latestMessageId ?? latestMessage?.id,
      if (customGroupIds.isNotEmpty) "customGroupIds": customGroupIds,
    };
  }
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  if (value is DateTime) return value;
  return null;
}

String _capitalizeWords(String input) {
  if (input.isEmpty) return input;
  return input
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');
}
