import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/generated/objectbox.g.dart';

/// Maps a persisted ObjectBox [obx.ContactV2] row into a pure [ContactV2] domain entity.
ContactV2 contactV2FromObx(obx.ContactV2 row, {List<int>? handleIds, List<Handle>? handles}) {
  return ContactV2(
    id: row.id,
    nativeContactId: row.nativeContactId,
    displayName: row.displayName,
    avatarPath: row.avatarPath,
    addresses: List<String>.of(row.addresses),
    isNative: row.isNative,
    nickname: row.nickname,
    firstName: row.firstName,
    lastName: row.lastName,
    middleName: row.middleName,
    namePrefix: row.namePrefix,
    nameSuffix: row.nameSuffix,
    company: row.company,
    phoneNumbers: [for (final p in row.phoneNumbers) ContactPhone(number: p.number, label: p.label)],
    emailAddresses: [for (final e in row.emailAddresses) ContactEmail(address: e.address, label: e.label)],
    handleIds: handleIds,
    handles: handles,
  );
}

/// Maps a persisted ObjectBox [obx.Handle] row into a pure [Handle] domain entity.
Handle handleFromObx(obx.Handle row, {List<ContactV2>? contacts}) {
  return Handle(
    id: row.id,
    originalROWID: row.originalROWID,
    uniqueAddressAndService: row.uniqueAddressAndService,
    address: row.address,
    formattedAddress: row.formattedAddress,
    service: row.service,
    country: row.country,
    defaultEmail: row.defaultEmail,
    defaultPhone: row.defaultPhone,
    color: row.color,
    contacts: contacts,
  );
}

/// Maps a domain [Handle] entity into an ObjectBox [obx.Handle] row.
obx.Handle handleToObx(Handle entity, {int? id}) {
  final service = entity.service.isEmpty ? 'iMessage' : entity.service;
  final uniqueKey = entity.uniqueAddressAndService.isEmpty
      ? '${entity.address}/$service'
      : entity.uniqueAddressAndService;
  return obx.Handle(
    id: id ?? ((entity.id != null && entity.id! > 0) ? entity.id : 0),
    originalROWID: entity.originalROWID,
    address: entity.address,
    formattedAddress: entity.formattedAddress,
    service: service,
    uniqueAddressAndService: uniqueKey,
    country: entity.country,
    color: entity.color,
    defaultEmail: entity.defaultEmail,
    defaultPhone: entity.defaultPhone,
  );
}

/// Maps a persisted ObjectBox [obx.Attachment] row into a pure [Attachment] domain entity.
Attachment attachmentFromObx(obx.Attachment row, {Message? message}) {
  final targetMessageId = row.message.targetId;
  return Attachment(
    id: row.id,
    originalROWID: row.originalROWID,
    guid: row.guid,
    messageId: targetMessageId > 0 ? targetMessageId : null,
    message: message,
    uti: row.uti,
    mimeType: row.mimeType,
    isOutgoing: row.isOutgoing,
    transferName: row.transferName,
    totalBytes: row.totalBytes,
    height: row.height,
    width: row.width,
    webUrl: row.webUrl,
    hasLivePhoto: row.hasLivePhoto,
    isDownloaded: row.isDownloaded,
    metadata: row.metadata == null ? null : Map<String, dynamic>.from(row.metadata!),
    exif: row.exif == null ? null : Map<String, dynamic>.from(row.exif!),
    stickerPlacement: row.stickerPlacement == null ? null : Map<String, dynamic>.from(row.stickerPlacement!),
  );
}

/// Maps a domain [Attachment] entity into an ObjectBox [obx.Attachment] row.
obx.Attachment attachmentToObx(Attachment entity, {int? id, int? messageId}) {
  final resolvedMessageId = messageId ?? entity.messageId ?? entity.message?.id;
  final row = obx.Attachment(
    id: id ?? ((entity.id != null && entity.id! > 0) ? entity.id : 0),
    originalROWID: entity.originalROWID,
    guid: entity.guid,
    uti: entity.uti,
    mimeType: entity.mimeType,
    isOutgoing: entity.isOutgoing,
    transferName: entity.transferName,
    totalBytes: entity.totalBytes,
    height: entity.height,
    width: entity.width,
    webUrl: entity.webUrl,
    hasLivePhoto: entity.hasLivePhoto,
    isDownloaded: entity.isDownloaded,
    metadata: entity.metadata == null ? null : Map<String, dynamic>.from(entity.metadata!),
    exif: entity.exif == null ? null : Map<String, dynamic>.from(entity.exif!),
    stickerPlacement: entity.stickerPlacement == null ? null : Map<String, dynamic>.from(entity.stickerPlacement!),
  );
  row.message.targetId = (resolvedMessageId != null && resolvedMessageId > 0) ? resolvedMessageId : 0;
  return row;
}

/// Maps a persisted ObjectBox [obx.Message] row into a pure [Message] domain entity.
Message messageFromObx(
  obx.Message row, {
  Chat? chat,
  Handle? handle,
  List<Attachment>? attachments,
  List<Message>? associatedMessages,
}) {
  final targetChatId = row.chat.targetId;
  final targetHandleFk = row.handleRelation.targetId;
  return Message(
    id: row.id,
    originalROWID: row.originalROWID,
    guid: row.guid,
    chatId: targetChatId > 0 ? targetChatId : null,
    chat: chat,
    handleFk: targetHandleFk > 0 ? targetHandleFk : null,
    handleId: row.handleId,
    handle: handle,
    otherHandle: row.otherHandle,
    text: row.text,
    subject: row.subject,
    country: row.country,
    dateCreated: row.dateCreated,
    dateRead: row.dateRead,
    dateDelivered: row.dateDelivered,
    isDelivered: row.isDelivered,
    isFromMe: row.isFromMe ?? false,
    hasDdResults: row.hasDdResults ?? false,
    datePlayed: row.datePlayed,
    hasEffectPlayed: row.hasEffectPlayed,
    itemType: row.itemType,
    groupTitle: row.groupTitle,
    groupActionType: row.groupActionType,
    balloonBundleId: row.balloonBundleId,
    associatedMessageGuid: row.associatedMessageGuid,
    associatedMessagePart: row.associatedMessagePart,
    associatedMessageType: row.associatedMessageType,
    associatedMessageEmoji: row.associatedMessageEmoji,
    expressiveSendStyleId: row.expressiveSendStyleId,
    scheduleType: row.scheduleType,
    scheduleState: row.scheduleState,
    hasAttachments: row.hasAttachments,
    hasReactions: row.hasReactions,
    dateDeleted: row.dateDeleted,
    threadOriginatorGuid: row.threadOriginatorGuid,
    threadOriginatorPart: row.threadOriginatorPart,
    bigEmoji: row.bigEmoji,
    hasApplePayloadData: row.hasApplePayloadData,
    dateEdited: row.dateEdited,
    wasDeliveredQuietly: row.wasDeliveredQuietly,
    didNotifyRecipient: row.didNotifyRecipient,
    isBookmarked: row.isBookmarked,
    error: row.error,
    errorMessage: row.errorMessage,
    attributedBody: List.of(row.attributedBody),
    messageSummaryInfo: List.of(row.messageSummaryInfo),
    payloadData: row.payloadData,
    metadata: row.metadata == null ? null : Map<String, dynamic>.from(row.metadata!),
    attachments: attachments,
    associatedMessages: associatedMessages,
  );
}

/// Maps a domain [Message] entity into an ObjectBox [obx.Message] row.
obx.Message messageToObx(Message entity, {int? id, int? chatId, int? handleFk}) {
  final resolvedChatId = chatId ?? entity.chatId ?? entity.chat?.id;
  final resolvedHandleFk = handleFk ?? entity.handleFk ?? entity.handle?.id;
  final row = obx.Message(
    id: id ?? ((entity.id != null && entity.id! > 0) ? entity.id : 0),
    originalROWID: entity.originalROWID,
    guid: entity.guid,
    handleId: entity.handleId,
    otherHandle: entity.otherHandle,
    text: entity.text,
    subject: entity.subject,
    country: entity.country,
    error: entity.error,
    errorMessage: entity.errorMessage,
    dateCreated: entity.dateCreated,
    dateRead: entity.dateRead,
    dateDelivered: entity.dateDelivered,
    isFromMe: entity.isFromMe ?? false,
    hasDdResults: entity.hasDdResults ?? false,
    datePlayed: entity.datePlayed,
    hasEffectPlayed: entity.hasEffectPlayed,
    itemType: entity.itemType,
    groupTitle: entity.groupTitle,
    groupActionType: entity.groupActionType,
    balloonBundleId: entity.balloonBundleId,
    associatedMessageGuid: entity.associatedMessageGuid,
    associatedMessagePart: entity.associatedMessagePart,
    associatedMessageType: entity.associatedMessageType,
    associatedMessageEmoji: entity.associatedMessageEmoji,
    expressiveSendStyleId: entity.expressiveSendStyleId,
    scheduleType: entity.scheduleType,
    scheduleState: entity.scheduleState,
    hasAttachments: entity.hasAttachments,
    hasReactions: entity.hasReactions,
    dateDeleted: entity.dateDeleted,
    metadata: entity.metadata == null ? null : Map<String, dynamic>.from(entity.metadata!),
    threadOriginatorGuid: entity.threadOriginatorGuid,
    threadOriginatorPart: entity.threadOriginatorPart,
    attributedBody: List.of(entity.attributedBody),
    messageSummaryInfo: List.of(entity.messageSummaryInfo),
    payloadData: entity.payloadData,
    hasApplePayloadData: entity.hasApplePayloadData,
    dateEdited: entity.dateEdited,
    wasDeliveredQuietly: entity.wasDeliveredQuietly,
    didNotifyRecipient: entity.didNotifyRecipient,
    isBookmarked: entity.isBookmarked,
  );
  row.bigEmoji = entity.bigEmoji;
  row.isDelivered = entity.isDelivered;
  row.chat.targetId = (resolvedChatId != null && resolvedChatId > 0) ? resolvedChatId : 0;
  row.handleRelation.targetId = (resolvedHandleFk != null && resolvedHandleFk > 0) ? resolvedHandleFk : 0;
  return row;
}

/// Maps a persisted ObjectBox [obx.Chat] row into a pure [Chat] domain entity.
Chat chatFromObx(obx.Chat row, {Message? latestMessage, List<Handle>? handles, List<int>? customGroupIds}) {
  final targetLatestId = row.dbLatestMessage.targetId;
  return Chat(
    id: row.id,
    guid: row.guid,
    chatIdentifier: row.chatIdentifier,
    displayName: row.displayName,
    style: row.style,
    isArchived: row.isArchived ?? false,
    isPinned: row.isPinned ?? false,
    pinIndex: row.pinIndex,
    hasUnreadMessage: row.hasUnreadMessage ?? false,
    muteType: row.muteType,
    muteArgs: row.muteArgs,
    autoSendReadReceipts: row.autoSendReadReceipts,
    autoSendTypingIndicators: row.autoSendTypingIndicators,
    textFieldText: row.textFieldText,
    textFieldRuns: row.textFieldRuns,
    textFieldAttachments: List<String>.of(row.textFieldAttachments),
    latestMessageId: targetLatestId > 0 ? targetLatestId : null,
    latestMessage: latestMessage,
    latestMessageDate: row.dbOnlyLatestMessageDate,
    dateDeleted: row.dateDeleted,
    lockChatName: row.lockChatName,
    lockChatIcon: row.lockChatIcon,
    lastReadMessageGuid: row.lastReadMessageGuid,
    customThemeLight: row.customThemeLight,
    customThemeDark: row.customThemeDark,
    customAvatarPath: row.customAvatarPath,
    customBackgroundPath: row.customBackgroundPath,
    wallpaperType: row.wallpaperType,
    dynamicWallpaperId: row.dynamicWallpaperId,
    dynamicWallpaperConfig: row.dynamicWallpaperConfig,
    knownGroupPhotoGuid: row.knownGroupPhotoGuid,
    handles: handles,
    customGroupIds: customGroupIds,
  );
}

/// Maps a domain [Chat] entity into an ObjectBox [obx.Chat] row.
obx.Chat chatToObx(Chat entity, {int? id}) {
  final resolvedLatestMessageId = entity.latestMessageId ?? entity.latestMessage?.id;
  final resolvedLatestDate = entity.latestMessageDate ?? entity.latestMessage?.dateCreated;
  final row = obx.Chat(
    id: id ?? ((entity.id != null && entity.id! > 0) ? entity.id : 0),
    guid: entity.guid,
    chatIdentifier: entity.chatIdentifier,
    isArchived: entity.isArchived ?? false,
    isPinned: entity.isPinned ?? false,
    muteType: entity.muteType,
    muteArgs: entity.muteArgs,
    hasUnreadMessage: entity.hasUnreadMessage ?? false,
    displayName: entity.displayName,
    customAvatar: entity.customAvatarPath,
    customBackground: entity.customBackgroundPath,
    pinnedIndex: entity.pinIndex,
    autoSendReadReceipts: entity.autoSendReadReceipts,
    autoSendTypingIndicators: entity.autoSendTypingIndicators,
    textFieldText: entity.textFieldText,
    textFieldRuns: entity.textFieldRuns,
    textFieldAttachments: List<String>.of(entity.textFieldAttachments),
    dateDeleted: entity.dateDeleted,
    style: entity.style,
    lockChatName: entity.lockChatName,
    lockChatIcon: entity.lockChatIcon,
    lastReadMessageGuid: entity.lastReadMessageGuid,
    customThemeLight: entity.customThemeLight,
    customThemeDark: entity.customThemeDark,
    wallpaperType: entity.wallpaperType,
    dynamicWallpaperId: entity.dynamicWallpaperId,
    dynamicWallpaperConfig: entity.dynamicWallpaperConfig,
    knownGroupPhotoGuid: entity.knownGroupPhotoGuid,
  );
  row.dbLatestMessage.targetId =
      (resolvedLatestMessageId != null && resolvedLatestMessageId > 0) ? resolvedLatestMessageId : 0;
  row.dbOnlyLatestMessageDate = resolvedLatestDate;
  return row;
}

/// Copies all scalar and `latestMessage` fields from domain [entity] onto an existing [obx.Chat] row in place,
/// preserving its `id` and `handles` relation.
void applyChatFieldsToObx(obx.Chat target, Chat entity) {
  final resolvedLatestMessageId = entity.latestMessageId ?? entity.latestMessage?.id;
  final resolvedLatestDate = entity.latestMessageDate ?? entity.latestMessage?.dateCreated;
  target
    ..guid = entity.guid
    ..chatIdentifier = entity.chatIdentifier
    ..displayName = entity.displayName
    ..style = entity.style
    ..isArchived = entity.isArchived ?? false
    ..isPinned = entity.isPinned ?? false
    ..pinIndex = entity.pinIndex
    ..hasUnreadMessage = entity.hasUnreadMessage ?? false
    ..muteType = entity.muteType
    ..muteArgs = entity.muteArgs
    ..autoSendReadReceipts = entity.autoSendReadReceipts
    ..autoSendTypingIndicators = entity.autoSendTypingIndicators
    ..textFieldText = entity.textFieldText
    ..textFieldRuns = entity.textFieldRuns
    ..textFieldAttachments = List<String>.of(entity.textFieldAttachments)
    ..dbOnlyLatestMessageDate = resolvedLatestDate
    ..dateDeleted = entity.dateDeleted
    ..lockChatName = entity.lockChatName
    ..lockChatIcon = entity.lockChatIcon
    ..lastReadMessageGuid = entity.lastReadMessageGuid
    ..customThemeLight = entity.customThemeLight
    ..customThemeDark = entity.customThemeDark
    ..customAvatarPath = entity.customAvatarPath
    ..customBackgroundPath = entity.customBackgroundPath
    ..wallpaperType = entity.wallpaperType
    ..dynamicWallpaperId = entity.dynamicWallpaperId
    ..dynamicWallpaperConfig = entity.dynamicWallpaperConfig
    ..knownGroupPhotoGuid = entity.knownGroupPhotoGuid;
  target.dbLatestMessage.targetId =
      (resolvedLatestMessageId != null && resolvedLatestMessageId > 0) ? resolvedLatestMessageId : 0;
}

/// Hydrates linked [ContactV2] rows for [row] ordered by `isNative DESC, id ASC`.
List<ContactV2> contactsForObxHandle(obx.Handle row) {
  final contacts = [for (final c in row.contactsV2) contactV2FromObx(c)];
  contacts.sort((a, b) {
    final nativeCmp = (b.isNative ? 1 : 0).compareTo(a.isNative ? 1 : 0);
    if (nativeCmp != 0) return nativeCmp;
    return a.id.compareTo(b.id);
  });
  return contacts;
}

/// Converts a single [obx.Handle] into a domain [Handle], optionally hydrating [Handle.contacts].
Handle hydrateObxHandle(obx.Handle row, {bool hydrateContacts = true}) {
  return handleFromObx(row, contacts: hydrateContacts ? contactsForObxHandle(row) : const []);
}

/// Converts a batch of [obx.Handle] rows into domain [Handle]s, optionally hydrating contacts.
List<Handle> hydrateObxHandles(List<obx.Handle> rows, {bool hydrateContacts = true}) {
  if (rows.isEmpty) return const [];
  return [for (final row in rows) hydrateObxHandle(row, hydrateContacts: hydrateContacts)];
}

/// Returns attachments for an ObjectBox [obx.Message] sorted by `id ASC` using the
/// indexed `@Backlink('message')` B-tree lookup (O(log N + k), avoiding full-table `link()` scans).
List<Attachment> attachmentsForObxMessage(obx.Message row) {
  final raw = row.dbAttachments.toList()..sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
  return [for (final a in raw) attachmentFromObx(a)];
}

/// Batch-hydrates [obx.Message] rows inside an active ObjectBox read transaction with sender [Message.handle]
/// (including contacts), ordered [Message.attachments], and optionally owning [Message.chat].
List<Message> hydrateObxMessages(Store store, List<obx.Message> rows, {bool includeChat = false}) {
  if (rows.isEmpty) return const [];

  final handleBox = store.box<obx.Handle>();
  final chatBox = store.box<obx.Chat>();

  // Batch-load all referenced handles and chats in 1 getMany() each instead of N+1 per row.
  final neededHandleIds = <int>{
    for (final r in rows)
      if (r.handleRelation.targetId > 0) r.handleRelation.targetId,
  }.toList();
  final handleCache = <int, Handle>{};
  if (neededHandleIds.isNotEmpty) {
    for (final obxHandle in handleBox.getMany(neededHandleIds).whereType<obx.Handle>()) {
      if (obxHandle.id != null) {
        handleCache[obxHandle.id!] = hydrateObxHandle(obxHandle);
      }
    }
  }

  final chatCache = <int, Chat>{};
  if (includeChat) {
    final neededChatIds = <int>{
      for (final r in rows)
        if (r.chat.targetId > 0) r.chat.targetId,
    }.toList();
    if (neededChatIds.isNotEmpty) {
      for (final obxChat in chatBox.getMany(neededChatIds).whereType<obx.Chat>()) {
        if (obxChat.id == null) continue;
        final handles = <Handle>[];
        for (final h in obxChat.handles) {
          final hid = h.id;
          if (hid != null && hid > 0) {
            final existing = handleCache[hid];
            if (existing != null) {
              handles.add(existing.copyWith());
            } else {
              final hydrated = hydrateObxHandle(h);
              handleCache[hid] = hydrated;
              handles.add(hydrated.copyWith());
            }
          }
        }
        chatCache[obxChat.id!] = chatFromObx(obxChat, handles: handles);
      }
    }
  }

  return [
    for (final row in rows)
      () {
        final hid = row.handleRelation.targetId;
        final cid = row.chat.targetId;
        final msg = messageFromObx(
          row,
          chat: (includeChat && cid > 0) ? chatCache[cid]?.copyWith() : null,
          handle: hid > 0 ? handleCache[hid]?.copyWith() : null,
          attachments: attachmentsForObxMessage(row),
        );
        for (final att in msg.attachments) {
          att.message = msg;
        }
        return msg;
      }(),
  ];
}

/// Batch-hydrates [obx.Chat] rows inside an active ObjectBox read transaction with [Chat.latestMessage]
/// (including sender handle + attachments), [Chat.handles] (with each handle's contacts), and [Chat.customGroupIds].
List<Chat> hydrateObxChats(Store store, List<obx.Chat> rows) {
  if (rows.isEmpty) return const [];

  final msgBox = store.box<obx.Message>();
  final handleBox = store.box<obx.Handle>();

  final latestMsgIds = <int>{
    for (final r in rows)
      if (r.dbLatestMessage.targetId > 0) r.dbLatestMessage.targetId,
  }.toList();

  final latestMsgById = <int, obx.Message>{};
  if (latestMsgIds.isNotEmpty) {
    for (final msg in msgBox.getMany(latestMsgIds).whereType<obx.Message>()) {
      if (msg.id != null) {
        latestMsgById[msg.id!] = msg;
      }
    }
  }

  final handleCache = <int, Handle>{};
  Handle cacheObxHandle(obx.Handle obxHandle) {
    final hid = obxHandle.id;
    if (hid != null && handleCache.containsKey(hid)) {
      return handleCache[hid]!.copyWith();
    }
    final hydrated = hydrateObxHandle(obxHandle);
    if (hid != null) {
      handleCache[hid] = hydrated;
    }
    return hydrated.copyWith();
  }

  // Batch-load sender handles for all latest messages in 1 getMany() call.
  final latestHandleIds = <int>{
    for (final m in latestMsgById.values)
      if (m.handleRelation.targetId > 0) m.handleRelation.targetId,
  }.toList();
  if (latestHandleIds.isNotEmpty) {
    for (final h in handleBox.getMany(latestHandleIds).whereType<obx.Handle>()) {
      if (h.id != null && !handleCache.containsKey(h.id!)) {
        handleCache[h.id!] = hydrateObxHandle(h);
      }
    }
  }

  Handle? resolveHandleById(int handleId) {
    if (handleId <= 0) return null;
    final cached = handleCache[handleId];
    if (cached != null) return cached.copyWith();
    final obxHandle = handleBox.get(handleId);
    if (obxHandle == null) return null;
    return cacheObxHandle(obxHandle);
  }

  return [
    for (final row in rows)
      chatFromObx(
        row,
        latestMessage: () {
          final latestId = row.dbLatestMessage.targetId;
          if (latestId <= 0) return null;
          final msgRow = latestMsgById[latestId];
          if (msgRow == null) return null;
          final latestMsg = messageFromObx(
            msgRow,
            handle: resolveHandleById(msgRow.handleRelation.targetId),
            attachments: attachmentsForObxMessage(msgRow),
          );
          for (final att in latestMsg.attachments) {
            att.message = latestMsg;
          }
          return latestMsg;
        }(),
        handles: [for (final h in row.handles) cacheObxHandle(h)],
        customGroupIds: [
          for (final g in row.customGroups)
            if (g.id != null) g.id!,
        ],
      ),
  ];
}

/// Compares two ObjectBox chats using active chat ordering:
/// `isPinned DESC, pinIndex ASC (nulls last), latestMessageDate DESC (nulls last)`.
int compareActiveObxChats(obx.Chat a, obx.Chat b) {
  final pinnedCmp = (b.isPinned == true ? 1 : 0).compareTo(a.isPinned == true ? 1 : 0);
  if (pinnedCmp != 0) return pinnedCmp;

  final aPin = a.pinIndex;
  final bPin = b.pinIndex;
  if (aPin != bPin) {
    if (aPin == null) return 1;
    if (bPin == null) return -1;
    final pinCmp = aPin.compareTo(bPin);
    if (pinCmp != 0) return pinCmp;
  }

  final aDate = a.dbOnlyLatestMessageDate?.millisecondsSinceEpoch;
  final bDate = b.dbOnlyLatestMessageDate?.millisecondsSinceEpoch;
  if (aDate != bDate) {
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    final dateCmp = bDate.compareTo(aDate);
    if (dateCmp != 0) return dateCmp;
  }

  return (a.id ?? 0).compareTo(b.id ?? 0);
}
