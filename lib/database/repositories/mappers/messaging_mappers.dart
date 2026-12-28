import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:drift/drift.dart';

/// Default chunk size for SQL `IN (...)` queries to stay safely below SQLite's bind parameter limit.
const int kSqlInChunkSize = 500;

/// Splits [items] into consecutive sublists of at most [chunkSize] elements.
Iterable<List<T>> chunkList<T>(List<T> items, {int chunkSize = kSqlInChunkSize}) sync* {
  if (items.isEmpty) return;
  for (int i = 0; i < items.length; i += chunkSize) {
    final end = i + chunkSize < items.length ? i + chunkSize : items.length;
    yield items.sublist(i, end);
  }
}

/// Maps a persisted [ChatRow] to a domain [Chat] entity with optional hydrated relations.
Chat chatFromRow(ChatRow row, {Message? latestMessage, List<Handle>? handles, List<int>? customGroupIds}) {
  return Chat(
    id: row.id,
    guid: row.guid,
    chatIdentifier: row.chatIdentifier,
    displayName: row.displayName,
    style: row.style,
    isArchived: row.isArchived,
    isPinned: row.isPinned,
    pinIndex: row.pinIndex,
    hasUnreadMessage: row.hasUnreadMessage,
    muteType: row.muteType,
    muteArgs: row.muteArgs,
    autoSendReadReceipts: row.autoSendReadReceipts,
    autoSendTypingIndicators: row.autoSendTypingIndicators,
    textFieldText: row.textFieldText,
    textFieldRuns: row.textFieldRuns,
    textFieldAttachments: decodeStringList(row.textFieldAttachmentsJson),
    latestMessageId: row.latestMessageId,
    latestMessage: latestMessage,
    latestMessageDate: epochMillisToDateTime(row.latestMessageDate),
    dateDeleted: epochMillisToDateTime(row.dateDeleted),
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

/// Maps a domain [Chat] entity to a Drift [ChatsTableCompanion].
ChatsTableCompanion chatToCompanion(Chat chat, {bool includeId = false}) {
  final resolvedLatestMessageId = chat.latestMessageId ?? chat.latestMessage?.id;
  final resolvedLatestDate = chat.latestMessageDate ?? chat.latestMessage?.dateCreated;

  return ChatsTableCompanion(
    id: (includeId && chat.id != null && chat.id! > 0) ? Value(chat.id!) : const Value.absent(),
    guid: Value(chat.guid),
    chatIdentifier: Value(chat.chatIdentifier),
    displayName: Value(chat.displayName),
    style: Value(chat.style),
    isArchived: Value(chat.isArchived ?? false),
    isPinned: Value(chat.isPinned ?? false),
    pinIndex: Value(chat.pinIndex),
    hasUnreadMessage: Value(chat.hasUnreadMessage ?? false),
    muteType: Value(chat.muteType),
    muteArgs: Value(chat.muteArgs),
    autoSendReadReceipts: Value(chat.autoSendReadReceipts),
    autoSendTypingIndicators: Value(chat.autoSendTypingIndicators),
    textFieldText: Value(chat.textFieldText),
    textFieldRuns: Value(chat.textFieldRuns),
    textFieldAttachmentsJson: Value(encodeStringList(chat.textFieldAttachments)),
    latestMessageId: Value(resolvedLatestMessageId),
    latestMessageDate: Value(dateTimeToEpochMillis(resolvedLatestDate)),
    dateDeleted: Value(dateTimeToEpochMillis(chat.dateDeleted)),
    lockChatName: Value(chat.lockChatName),
    lockChatIcon: Value(chat.lockChatIcon),
    lastReadMessageGuid: Value(chat.lastReadMessageGuid),
    customThemeLight: Value(chat.customThemeLight),
    customThemeDark: Value(chat.customThemeDark),
    customAvatarPath: Value(chat.customAvatarPath),
    customBackgroundPath: Value(chat.customBackgroundPath),
    wallpaperType: Value(chat.wallpaperType),
    dynamicWallpaperId: Value(chat.dynamicWallpaperId),
    dynamicWallpaperConfig: Value(chat.dynamicWallpaperConfig),
    knownGroupPhotoGuid: Value(chat.knownGroupPhotoGuid),
  );
}

/// Maps a persisted [MessageRow] to a domain [Message] entity with optional hydrated relations.
Message messageFromRow(
  MessageRow row, {
  Chat? chat,
  Handle? handle,
  List<Attachment>? attachments,
  List<Message>? associatedMessages,
}) {
  return Message(
    id: row.id,
    originalROWID: row.originalRowid,
    guid: row.guid,
    chatId: row.chatId,
    chat: chat,
    handleFk: row.handleFk,
    handleId: row.handleId,
    handle: handle,
    otherHandle: row.otherHandle,
    text: row.messageText,
    subject: row.subject,
    country: row.country,
    dateCreated: epochMillisToDateTime(row.dateCreated),
    dateRead: epochMillisToDateTime(row.dateRead),
    dateDelivered: epochMillisToDateTime(row.dateDelivered),
    isDelivered: row.isDelivered,
    isFromMe: row.isFromMe,
    hasDdResults: row.hasDdResults,
    datePlayed: epochMillisToDateTime(row.datePlayed),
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
    dateDeleted: epochMillisToDateTime(row.dateDeleted),
    threadOriginatorGuid: row.threadOriginatorGuid,
    threadOriginatorPart: row.threadOriginatorPart,
    bigEmoji: row.bigEmoji,
    hasApplePayloadData: row.hasApplePayloadData,
    dateEdited: epochMillisToDateTime(row.dateEdited),
    wasDeliveredQuietly: row.wasDeliveredQuietly,
    didNotifyRecipient: row.didNotifyRecipient,
    isBookmarked: row.isBookmarked,
    error: row.error,
    errorMessage: row.errorMessage,
    attributedBody: decodeAttributedBodies(row.attributedBodyJson),
    messageSummaryInfo: decodeMessageSummaryInfos(row.messageSummaryInfoJson),
    payloadData: decodePayloadData(row.payloadDataJson),
    metadata: decodeJsonMap(row.metadataJson),
    attachments: attachments,
    associatedMessages: associatedMessages,
  );
}

/// Maps a domain [Message] entity to a Drift [MessagesTableCompanion].
MessagesTableCompanion messageToCompanion(Message message, {bool includeId = false}) {
  final resolvedChatId = message.chatId ?? message.chat?.id;
  final resolvedHandleFk = message.handleFk ?? message.handle?.id;

  return MessagesTableCompanion(
    id: (includeId && message.id != null && message.id! > 0) ? Value(message.id!) : const Value.absent(),
    originalRowid: Value(message.originalROWID),
    guid: Value(message.guid),
    chatId: Value(resolvedChatId),
    handleId: Value(message.handleId),
    handleFk: Value(resolvedHandleFk),
    otherHandle: Value(message.otherHandle),
    messageText: Value(message.text),
    subject: Value(message.subject),
    country: Value(message.country),
    dateCreated: Value(dateTimeToEpochMillis(message.dateCreated)),
    dateRead: Value(dateTimeToEpochMillis(message.dateRead)),
    dateDelivered: Value(dateTimeToEpochMillis(message.dateDelivered)),
    isDelivered: Value(message.isDelivered),
    isFromMe: Value(message.isFromMe ?? false),
    hasDdResults: Value(message.hasDdResults ?? false),
    datePlayed: Value(dateTimeToEpochMillis(message.datePlayed)),
    hasEffectPlayed: Value(message.hasEffectPlayed),
    itemType: Value(message.itemType),
    groupTitle: Value(message.groupTitle),
    groupActionType: Value(message.groupActionType),
    balloonBundleId: Value(message.balloonBundleId),
    associatedMessageGuid: Value(message.associatedMessageGuid),
    associatedMessagePart: Value(message.associatedMessagePart),
    associatedMessageType: Value(message.associatedMessageType),
    associatedMessageEmoji: Value(message.associatedMessageEmoji),
    expressiveSendStyleId: Value(message.expressiveSendStyleId),
    scheduleType: Value(message.scheduleType),
    scheduleState: Value(message.scheduleState),
    hasAttachments: Value(message.hasAttachments),
    hasReactions: Value(message.hasReactions),
    dateDeleted: Value(dateTimeToEpochMillis(message.dateDeleted)),
    threadOriginatorGuid: Value(message.threadOriginatorGuid),
    threadOriginatorPart: Value(message.threadOriginatorPart),
    bigEmoji: Value(message.bigEmoji),
    hasApplePayloadData: Value(message.hasApplePayloadData),
    dateEdited: Value(dateTimeToEpochMillis(message.dateEdited)),
    wasDeliveredQuietly: Value(message.wasDeliveredQuietly),
    didNotifyRecipient: Value(message.didNotifyRecipient),
    isBookmarked: Value(message.isBookmarked),
    error: Value(message.error),
    errorMessage: Value(message.errorMessage),
    attributedBodyJson: Value(encodeAttributedBodies(message.attributedBody)),
    messageSummaryInfoJson: Value(encodeMessageSummaryInfos(message.messageSummaryInfo)),
    payloadDataJson: Value(encodePayloadData(message.payloadData)),
    metadataJson: Value(encodeJsonMap(message.metadata)),
  );
}

/// Maps a persisted [AttachmentRow] to a domain [Attachment] entity with optional hydrated [message].
Attachment attachmentFromRow(AttachmentRow row, {Message? message}) {
  return Attachment(
    id: row.id,
    originalROWID: row.originalRowid,
    guid: row.guid,
    messageId: row.messageId,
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
    metadata: decodeJsonMap(row.metadataJson),
    exif: decodeJsonMap(row.exifJson),
    stickerPlacement: decodeJsonMap(row.stickerPlacementJson),
  );
}

/// Maps a domain [Attachment] entity to a Drift [AttachmentsTableCompanion].
AttachmentsTableCompanion attachmentToCompanion(Attachment attachment, {bool includeId = false}) {
  final resolvedMessageId = attachment.messageId ?? attachment.message?.id;

  return AttachmentsTableCompanion(
    id: (includeId && attachment.id != null && attachment.id! > 0) ? Value(attachment.id!) : const Value.absent(),
    originalRowid: Value(attachment.originalROWID),
    guid: Value(attachment.guid),
    messageId: Value(resolvedMessageId),
    uti: Value(attachment.uti),
    mimeType: Value(attachment.mimeType),
    isOutgoing: Value(attachment.isOutgoing),
    transferName: Value(attachment.transferName),
    totalBytes: Value(attachment.totalBytes),
    height: Value(attachment.height),
    width: Value(attachment.width),
    webUrl: Value(attachment.webUrl),
    hasLivePhoto: Value(attachment.hasLivePhoto),
    isDownloaded: Value(attachment.isDownloaded),
    metadataJson: Value(encodeJsonMap(attachment.metadata)),
    exifJson: Value(encodeJsonMap(attachment.exif)),
    stickerPlacementJson: Value(encodeJsonMap(attachment.stickerPlacement)),
  );
}

/// Self-contained lightweight mapper from [HandleRow] to domain [Handle] for messaging hydration.
Handle messagingHandleFromRow(HandleRow row, {List<ContactV2>? contacts}) {
  return Handle(
    id: row.id,
    originalROWID: row.originalRowid,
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

/// Self-contained lightweight mapper from [ContactV2Row] to domain [ContactV2] for handle hydration.
ContactV2 messagingContactFromRow(ContactV2Row row, {List<int>? handleIds, List<Handle>? handles}) {
  return ContactV2(
    id: row.id,
    nativeContactId: row.nativeContactId,
    displayName: row.displayName,
    avatarPath: row.avatarPath,
    addresses: decodeStringList(row.addressesJson),
    isNative: row.isNative,
    nickname: row.nickname,
    firstName: row.firstName,
    lastName: row.lastName,
    middleName: row.middleName,
    namePrefix: row.namePrefix,
    nameSuffix: row.nameSuffix,
    company: row.company,
    phoneNumbers: decodeContactPhones(row.phoneNumbersJson),
    emailAddresses: decodeContactEmails(row.emailAddressesJson),
    handleIds: handleIds,
    handles: handles,
  );
}
