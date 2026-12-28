import 'package:objectbox/objectbox.dart';

import 'custom_group.dart';
import 'handle.dart';
import 'message.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class Chat {
  int? id;

  @Index(type: IndexType.value)
  @Unique()
  String guid;

  String? chatIdentifier;
  bool? isArchived;
  String? muteType;
  String? muteArgs;
  bool? isPinned;
  bool? hasUnreadMessage;

  String? displayName;
  bool? autoSendReadReceipts;
  bool? autoSendTypingIndicators;
  String? textFieldText;

  @Property(uid: 4875992845906556952)
  String? textFieldRuns;

  List<String> textFieldAttachments = [];

  final dbLatestMessage = ToOne<Message>();

  @Property(uid: 526293286661780207)
  DateTime? dbOnlyLatestMessageDate;

  DateTime? dateDeleted;
  int? style;
  bool lockChatName;
  bool lockChatIcon;
  String? lastReadMessageGuid;
  String? customThemeLight;
  String? customThemeDark;

  @Property(uid: 699362128358203439)
  String? wallpaperType;

  @Property(uid: 3728602269935984680)
  String? dynamicWallpaperId;

  @Property(uid: 738307263391205523)
  String? dynamicWallpaperConfig;

  @Property(uid: 2602396250608668078)
  String? knownGroupPhotoGuid;

  @Transient()
  String? serverGroupPhotoGuid;

  String? customAvatarPath;
  String? customBackgroundPath;
  int? pinIndex;

  final handles = ToMany<Handle>();

  @Transient()
  List<Handle> participants = [];

  @Backlink('chat')
  final messages = ToMany<Message>();

  @Backlink('chats')
  final customGroups = ToMany<CustomGroup>();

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
    String? customAvatar,
    String? customBackground,
    int? pinnedIndex,
    Message? latestMessage,
    this.participants = const [],
    this.autoSendReadReceipts,
    this.autoSendTypingIndicators,
    this.textFieldText,
    this.textFieldRuns,
    this.textFieldAttachments = const [],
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
  }) {
    customAvatarPath = customAvatar;
    customBackgroundPath = customBackground;
    pinIndex = pinnedIndex;
    if (textFieldAttachments.isEmpty) textFieldAttachments = [];
    if (latestMessage != null) dbOnlyLatestMessageDate ??= latestMessage.dateCreated;
  }
}
