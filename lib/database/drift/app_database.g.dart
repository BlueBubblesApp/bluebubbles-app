// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ChatsTableTable extends ChatsTable
    with TableInfo<$ChatsTableTable, ChatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _chatIdentifierMeta = const VerificationMeta(
    'chatIdentifier',
  );
  @override
  late final GeneratedColumn<String> chatIdentifier = GeneratedColumn<String>(
    'chat_identifier',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _styleMeta = const VerificationMeta('style');
  @override
  late final GeneratedColumn<int> style = GeneratedColumn<int>(
    'style',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isArchivedMeta = const VerificationMeta(
    'isArchived',
  );
  @override
  late final GeneratedColumn<bool> isArchived = GeneratedColumn<bool>(
    'is_archived',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_archived" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<bool> isPinned = GeneratedColumn<bool>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _pinIndexMeta = const VerificationMeta(
    'pinIndex',
  );
  @override
  late final GeneratedColumn<int> pinIndex = GeneratedColumn<int>(
    'pin_index',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hasUnreadMessageMeta = const VerificationMeta(
    'hasUnreadMessage',
  );
  @override
  late final GeneratedColumn<bool> hasUnreadMessage = GeneratedColumn<bool>(
    'has_unread_message',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_unread_message" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _muteTypeMeta = const VerificationMeta(
    'muteType',
  );
  @override
  late final GeneratedColumn<String> muteType = GeneratedColumn<String>(
    'mute_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _muteArgsMeta = const VerificationMeta(
    'muteArgs',
  );
  @override
  late final GeneratedColumn<String> muteArgs = GeneratedColumn<String>(
    'mute_args',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _autoSendReadReceiptsMeta =
      const VerificationMeta('autoSendReadReceipts');
  @override
  late final GeneratedColumn<bool> autoSendReadReceipts = GeneratedColumn<bool>(
    'auto_send_read_receipts',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_send_read_receipts" IN (0, 1))',
    ),
  );
  static const VerificationMeta _autoSendTypingIndicatorsMeta =
      const VerificationMeta('autoSendTypingIndicators');
  @override
  late final GeneratedColumn<bool> autoSendTypingIndicators =
      GeneratedColumn<bool>(
        'auto_send_typing_indicators',
        aliasedName,
        true,
        type: DriftSqlType.bool,
        requiredDuringInsert: false,
        defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("auto_send_typing_indicators" IN (0, 1))',
        ),
      );
  static const VerificationMeta _textFieldTextMeta = const VerificationMeta(
    'textFieldText',
  );
  @override
  late final GeneratedColumn<String> textFieldText = GeneratedColumn<String>(
    'text_field_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _textFieldRunsMeta = const VerificationMeta(
    'textFieldRuns',
  );
  @override
  late final GeneratedColumn<String> textFieldRuns = GeneratedColumn<String>(
    'text_field_runs',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _textFieldAttachmentsJsonMeta =
      const VerificationMeta('textFieldAttachmentsJson');
  @override
  late final GeneratedColumn<String> textFieldAttachmentsJson =
      GeneratedColumn<String>(
        'text_field_attachments_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('[]'),
      );
  static const VerificationMeta _latestMessageIdMeta = const VerificationMeta(
    'latestMessageId',
  );
  @override
  late final GeneratedColumn<int> latestMessageId = GeneratedColumn<int>(
    'latest_message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NULL REFERENCES messages(id) ON DELETE SET NULL',
  );
  static const VerificationMeta _latestMessageDateMeta = const VerificationMeta(
    'latestMessageDate',
  );
  @override
  late final GeneratedColumn<int> latestMessageDate = GeneratedColumn<int>(
    'latest_message_date',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateDeletedMeta = const VerificationMeta(
    'dateDeleted',
  );
  @override
  late final GeneratedColumn<int> dateDeleted = GeneratedColumn<int>(
    'date_deleted',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lockChatNameMeta = const VerificationMeta(
    'lockChatName',
  );
  @override
  late final GeneratedColumn<bool> lockChatName = GeneratedColumn<bool>(
    'lock_chat_name',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("lock_chat_name" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lockChatIconMeta = const VerificationMeta(
    'lockChatIcon',
  );
  @override
  late final GeneratedColumn<bool> lockChatIcon = GeneratedColumn<bool>(
    'lock_chat_icon',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("lock_chat_icon" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastReadMessageGuidMeta =
      const VerificationMeta('lastReadMessageGuid');
  @override
  late final GeneratedColumn<String> lastReadMessageGuid =
      GeneratedColumn<String>(
        'last_read_message_guid',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _customThemeLightMeta = const VerificationMeta(
    'customThemeLight',
  );
  @override
  late final GeneratedColumn<String> customThemeLight = GeneratedColumn<String>(
    'custom_theme_light',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customThemeDarkMeta = const VerificationMeta(
    'customThemeDark',
  );
  @override
  late final GeneratedColumn<String> customThemeDark = GeneratedColumn<String>(
    'custom_theme_dark',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customAvatarPathMeta = const VerificationMeta(
    'customAvatarPath',
  );
  @override
  late final GeneratedColumn<String> customAvatarPath = GeneratedColumn<String>(
    'custom_avatar_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customBackgroundPathMeta =
      const VerificationMeta('customBackgroundPath');
  @override
  late final GeneratedColumn<String> customBackgroundPath =
      GeneratedColumn<String>(
        'custom_background_path',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _wallpaperTypeMeta = const VerificationMeta(
    'wallpaperType',
  );
  @override
  late final GeneratedColumn<String> wallpaperType = GeneratedColumn<String>(
    'wallpaper_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dynamicWallpaperIdMeta =
      const VerificationMeta('dynamicWallpaperId');
  @override
  late final GeneratedColumn<String> dynamicWallpaperId =
      GeneratedColumn<String>(
        'dynamic_wallpaper_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _dynamicWallpaperConfigMeta =
      const VerificationMeta('dynamicWallpaperConfig');
  @override
  late final GeneratedColumn<String> dynamicWallpaperConfig =
      GeneratedColumn<String>(
        'dynamic_wallpaper_config',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _knownGroupPhotoGuidMeta =
      const VerificationMeta('knownGroupPhotoGuid');
  @override
  late final GeneratedColumn<String> knownGroupPhotoGuid =
      GeneratedColumn<String>(
        'known_group_photo_guid',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    guid,
    chatIdentifier,
    displayName,
    style,
    isArchived,
    isPinned,
    pinIndex,
    hasUnreadMessage,
    muteType,
    muteArgs,
    autoSendReadReceipts,
    autoSendTypingIndicators,
    textFieldText,
    textFieldRuns,
    textFieldAttachmentsJson,
    latestMessageId,
    latestMessageDate,
    dateDeleted,
    lockChatName,
    lockChatIcon,
    lastReadMessageGuid,
    customThemeLight,
    customThemeDark,
    customAvatarPath,
    customBackgroundPath,
    wallpaperType,
    dynamicWallpaperId,
    dynamicWallpaperConfig,
    knownGroupPhotoGuid,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('chat_identifier')) {
      context.handle(
        _chatIdentifierMeta,
        chatIdentifier.isAcceptableOrUnknown(
          data['chat_identifier']!,
          _chatIdentifierMeta,
        ),
      );
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    }
    if (data.containsKey('style')) {
      context.handle(
        _styleMeta,
        style.isAcceptableOrUnknown(data['style']!, _styleMeta),
      );
    }
    if (data.containsKey('is_archived')) {
      context.handle(
        _isArchivedMeta,
        isArchived.isAcceptableOrUnknown(data['is_archived']!, _isArchivedMeta),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    if (data.containsKey('pin_index')) {
      context.handle(
        _pinIndexMeta,
        pinIndex.isAcceptableOrUnknown(data['pin_index']!, _pinIndexMeta),
      );
    }
    if (data.containsKey('has_unread_message')) {
      context.handle(
        _hasUnreadMessageMeta,
        hasUnreadMessage.isAcceptableOrUnknown(
          data['has_unread_message']!,
          _hasUnreadMessageMeta,
        ),
      );
    }
    if (data.containsKey('mute_type')) {
      context.handle(
        _muteTypeMeta,
        muteType.isAcceptableOrUnknown(data['mute_type']!, _muteTypeMeta),
      );
    }
    if (data.containsKey('mute_args')) {
      context.handle(
        _muteArgsMeta,
        muteArgs.isAcceptableOrUnknown(data['mute_args']!, _muteArgsMeta),
      );
    }
    if (data.containsKey('auto_send_read_receipts')) {
      context.handle(
        _autoSendReadReceiptsMeta,
        autoSendReadReceipts.isAcceptableOrUnknown(
          data['auto_send_read_receipts']!,
          _autoSendReadReceiptsMeta,
        ),
      );
    }
    if (data.containsKey('auto_send_typing_indicators')) {
      context.handle(
        _autoSendTypingIndicatorsMeta,
        autoSendTypingIndicators.isAcceptableOrUnknown(
          data['auto_send_typing_indicators']!,
          _autoSendTypingIndicatorsMeta,
        ),
      );
    }
    if (data.containsKey('text_field_text')) {
      context.handle(
        _textFieldTextMeta,
        textFieldText.isAcceptableOrUnknown(
          data['text_field_text']!,
          _textFieldTextMeta,
        ),
      );
    }
    if (data.containsKey('text_field_runs')) {
      context.handle(
        _textFieldRunsMeta,
        textFieldRuns.isAcceptableOrUnknown(
          data['text_field_runs']!,
          _textFieldRunsMeta,
        ),
      );
    }
    if (data.containsKey('text_field_attachments_json')) {
      context.handle(
        _textFieldAttachmentsJsonMeta,
        textFieldAttachmentsJson.isAcceptableOrUnknown(
          data['text_field_attachments_json']!,
          _textFieldAttachmentsJsonMeta,
        ),
      );
    }
    if (data.containsKey('latest_message_id')) {
      context.handle(
        _latestMessageIdMeta,
        latestMessageId.isAcceptableOrUnknown(
          data['latest_message_id']!,
          _latestMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('latest_message_date')) {
      context.handle(
        _latestMessageDateMeta,
        latestMessageDate.isAcceptableOrUnknown(
          data['latest_message_date']!,
          _latestMessageDateMeta,
        ),
      );
    }
    if (data.containsKey('date_deleted')) {
      context.handle(
        _dateDeletedMeta,
        dateDeleted.isAcceptableOrUnknown(
          data['date_deleted']!,
          _dateDeletedMeta,
        ),
      );
    }
    if (data.containsKey('lock_chat_name')) {
      context.handle(
        _lockChatNameMeta,
        lockChatName.isAcceptableOrUnknown(
          data['lock_chat_name']!,
          _lockChatNameMeta,
        ),
      );
    }
    if (data.containsKey('lock_chat_icon')) {
      context.handle(
        _lockChatIconMeta,
        lockChatIcon.isAcceptableOrUnknown(
          data['lock_chat_icon']!,
          _lockChatIconMeta,
        ),
      );
    }
    if (data.containsKey('last_read_message_guid')) {
      context.handle(
        _lastReadMessageGuidMeta,
        lastReadMessageGuid.isAcceptableOrUnknown(
          data['last_read_message_guid']!,
          _lastReadMessageGuidMeta,
        ),
      );
    }
    if (data.containsKey('custom_theme_light')) {
      context.handle(
        _customThemeLightMeta,
        customThemeLight.isAcceptableOrUnknown(
          data['custom_theme_light']!,
          _customThemeLightMeta,
        ),
      );
    }
    if (data.containsKey('custom_theme_dark')) {
      context.handle(
        _customThemeDarkMeta,
        customThemeDark.isAcceptableOrUnknown(
          data['custom_theme_dark']!,
          _customThemeDarkMeta,
        ),
      );
    }
    if (data.containsKey('custom_avatar_path')) {
      context.handle(
        _customAvatarPathMeta,
        customAvatarPath.isAcceptableOrUnknown(
          data['custom_avatar_path']!,
          _customAvatarPathMeta,
        ),
      );
    }
    if (data.containsKey('custom_background_path')) {
      context.handle(
        _customBackgroundPathMeta,
        customBackgroundPath.isAcceptableOrUnknown(
          data['custom_background_path']!,
          _customBackgroundPathMeta,
        ),
      );
    }
    if (data.containsKey('wallpaper_type')) {
      context.handle(
        _wallpaperTypeMeta,
        wallpaperType.isAcceptableOrUnknown(
          data['wallpaper_type']!,
          _wallpaperTypeMeta,
        ),
      );
    }
    if (data.containsKey('dynamic_wallpaper_id')) {
      context.handle(
        _dynamicWallpaperIdMeta,
        dynamicWallpaperId.isAcceptableOrUnknown(
          data['dynamic_wallpaper_id']!,
          _dynamicWallpaperIdMeta,
        ),
      );
    }
    if (data.containsKey('dynamic_wallpaper_config')) {
      context.handle(
        _dynamicWallpaperConfigMeta,
        dynamicWallpaperConfig.isAcceptableOrUnknown(
          data['dynamic_wallpaper_config']!,
          _dynamicWallpaperConfigMeta,
        ),
      );
    }
    if (data.containsKey('known_group_photo_guid')) {
      context.handle(
        _knownGroupPhotoGuidMeta,
        knownGroupPhotoGuid.isAcceptableOrUnknown(
          data['known_group_photo_guid']!,
          _knownGroupPhotoGuidMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ChatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      chatIdentifier: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chat_identifier'],
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      ),
      style: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}style'],
      ),
      isArchived: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_archived'],
      )!,
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_pinned'],
      )!,
      pinIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}pin_index'],
      ),
      hasUnreadMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_unread_message'],
      )!,
      muteType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mute_type'],
      ),
      muteArgs: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mute_args'],
      ),
      autoSendReadReceipts: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_send_read_receipts'],
      ),
      autoSendTypingIndicators: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_send_typing_indicators'],
      ),
      textFieldText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_field_text'],
      ),
      textFieldRuns: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_field_runs'],
      ),
      textFieldAttachmentsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_field_attachments_json'],
      )!,
      latestMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}latest_message_id'],
      ),
      latestMessageDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}latest_message_date'],
      ),
      dateDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_deleted'],
      ),
      lockChatName: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}lock_chat_name'],
      )!,
      lockChatIcon: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}lock_chat_icon'],
      )!,
      lastReadMessageGuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_read_message_guid'],
      ),
      customThemeLight: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_theme_light'],
      ),
      customThemeDark: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_theme_dark'],
      ),
      customAvatarPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_avatar_path'],
      ),
      customBackgroundPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_background_path'],
      ),
      wallpaperType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wallpaper_type'],
      ),
      dynamicWallpaperId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dynamic_wallpaper_id'],
      ),
      dynamicWallpaperConfig: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dynamic_wallpaper_config'],
      ),
      knownGroupPhotoGuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}known_group_photo_guid'],
      ),
    );
  }

  @override
  $ChatsTableTable createAlias(String alias) {
    return $ChatsTableTable(attachedDatabase, alias);
  }
}

class ChatRow extends DataClass implements Insertable<ChatRow> {
  final int id;
  final String guid;
  final String? chatIdentifier;
  final String? displayName;
  final int? style;
  final bool isArchived;
  final bool isPinned;
  final int? pinIndex;
  final bool hasUnreadMessage;
  final String? muteType;
  final String? muteArgs;
  final bool? autoSendReadReceipts;
  final bool? autoSendTypingIndicators;
  final String? textFieldText;
  final String? textFieldRuns;
  final String textFieldAttachmentsJson;

  /// Foreign key to the latest message row; uses a raw SQL constraint to break
  /// the cyclic Dart import between `ChatsTable` and `MessagesTable`.
  final int? latestMessageId;

  /// Sort-key timestamp of the latest message in Unix epoch milliseconds.
  final int? latestMessageDate;

  /// Soft-delete timestamp in Unix epoch milliseconds.
  final int? dateDeleted;
  final bool lockChatName;
  final bool lockChatIcon;
  final String? lastReadMessageGuid;
  final String? customThemeLight;
  final String? customThemeDark;
  final String? customAvatarPath;
  final String? customBackgroundPath;
  final String? wallpaperType;
  final String? dynamicWallpaperId;
  final String? dynamicWallpaperConfig;
  final String? knownGroupPhotoGuid;
  const ChatRow({
    required this.id,
    required this.guid,
    this.chatIdentifier,
    this.displayName,
    this.style,
    required this.isArchived,
    required this.isPinned,
    this.pinIndex,
    required this.hasUnreadMessage,
    this.muteType,
    this.muteArgs,
    this.autoSendReadReceipts,
    this.autoSendTypingIndicators,
    this.textFieldText,
    this.textFieldRuns,
    required this.textFieldAttachmentsJson,
    this.latestMessageId,
    this.latestMessageDate,
    this.dateDeleted,
    required this.lockChatName,
    required this.lockChatIcon,
    this.lastReadMessageGuid,
    this.customThemeLight,
    this.customThemeDark,
    this.customAvatarPath,
    this.customBackgroundPath,
    this.wallpaperType,
    this.dynamicWallpaperId,
    this.dynamicWallpaperConfig,
    this.knownGroupPhotoGuid,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['guid'] = Variable<String>(guid);
    if (!nullToAbsent || chatIdentifier != null) {
      map['chat_identifier'] = Variable<String>(chatIdentifier);
    }
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    if (!nullToAbsent || style != null) {
      map['style'] = Variable<int>(style);
    }
    map['is_archived'] = Variable<bool>(isArchived);
    map['is_pinned'] = Variable<bool>(isPinned);
    if (!nullToAbsent || pinIndex != null) {
      map['pin_index'] = Variable<int>(pinIndex);
    }
    map['has_unread_message'] = Variable<bool>(hasUnreadMessage);
    if (!nullToAbsent || muteType != null) {
      map['mute_type'] = Variable<String>(muteType);
    }
    if (!nullToAbsent || muteArgs != null) {
      map['mute_args'] = Variable<String>(muteArgs);
    }
    if (!nullToAbsent || autoSendReadReceipts != null) {
      map['auto_send_read_receipts'] = Variable<bool>(autoSendReadReceipts);
    }
    if (!nullToAbsent || autoSendTypingIndicators != null) {
      map['auto_send_typing_indicators'] = Variable<bool>(
        autoSendTypingIndicators,
      );
    }
    if (!nullToAbsent || textFieldText != null) {
      map['text_field_text'] = Variable<String>(textFieldText);
    }
    if (!nullToAbsent || textFieldRuns != null) {
      map['text_field_runs'] = Variable<String>(textFieldRuns);
    }
    map['text_field_attachments_json'] = Variable<String>(
      textFieldAttachmentsJson,
    );
    if (!nullToAbsent || latestMessageId != null) {
      map['latest_message_id'] = Variable<int>(latestMessageId);
    }
    if (!nullToAbsent || latestMessageDate != null) {
      map['latest_message_date'] = Variable<int>(latestMessageDate);
    }
    if (!nullToAbsent || dateDeleted != null) {
      map['date_deleted'] = Variable<int>(dateDeleted);
    }
    map['lock_chat_name'] = Variable<bool>(lockChatName);
    map['lock_chat_icon'] = Variable<bool>(lockChatIcon);
    if (!nullToAbsent || lastReadMessageGuid != null) {
      map['last_read_message_guid'] = Variable<String>(lastReadMessageGuid);
    }
    if (!nullToAbsent || customThemeLight != null) {
      map['custom_theme_light'] = Variable<String>(customThemeLight);
    }
    if (!nullToAbsent || customThemeDark != null) {
      map['custom_theme_dark'] = Variable<String>(customThemeDark);
    }
    if (!nullToAbsent || customAvatarPath != null) {
      map['custom_avatar_path'] = Variable<String>(customAvatarPath);
    }
    if (!nullToAbsent || customBackgroundPath != null) {
      map['custom_background_path'] = Variable<String>(customBackgroundPath);
    }
    if (!nullToAbsent || wallpaperType != null) {
      map['wallpaper_type'] = Variable<String>(wallpaperType);
    }
    if (!nullToAbsent || dynamicWallpaperId != null) {
      map['dynamic_wallpaper_id'] = Variable<String>(dynamicWallpaperId);
    }
    if (!nullToAbsent || dynamicWallpaperConfig != null) {
      map['dynamic_wallpaper_config'] = Variable<String>(
        dynamicWallpaperConfig,
      );
    }
    if (!nullToAbsent || knownGroupPhotoGuid != null) {
      map['known_group_photo_guid'] = Variable<String>(knownGroupPhotoGuid);
    }
    return map;
  }

  ChatsTableCompanion toCompanion(bool nullToAbsent) {
    return ChatsTableCompanion(
      id: Value(id),
      guid: Value(guid),
      chatIdentifier: chatIdentifier == null && nullToAbsent
          ? const Value.absent()
          : Value(chatIdentifier),
      displayName: displayName == null && nullToAbsent
          ? const Value.absent()
          : Value(displayName),
      style: style == null && nullToAbsent
          ? const Value.absent()
          : Value(style),
      isArchived: Value(isArchived),
      isPinned: Value(isPinned),
      pinIndex: pinIndex == null && nullToAbsent
          ? const Value.absent()
          : Value(pinIndex),
      hasUnreadMessage: Value(hasUnreadMessage),
      muteType: muteType == null && nullToAbsent
          ? const Value.absent()
          : Value(muteType),
      muteArgs: muteArgs == null && nullToAbsent
          ? const Value.absent()
          : Value(muteArgs),
      autoSendReadReceipts: autoSendReadReceipts == null && nullToAbsent
          ? const Value.absent()
          : Value(autoSendReadReceipts),
      autoSendTypingIndicators: autoSendTypingIndicators == null && nullToAbsent
          ? const Value.absent()
          : Value(autoSendTypingIndicators),
      textFieldText: textFieldText == null && nullToAbsent
          ? const Value.absent()
          : Value(textFieldText),
      textFieldRuns: textFieldRuns == null && nullToAbsent
          ? const Value.absent()
          : Value(textFieldRuns),
      textFieldAttachmentsJson: Value(textFieldAttachmentsJson),
      latestMessageId: latestMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(latestMessageId),
      latestMessageDate: latestMessageDate == null && nullToAbsent
          ? const Value.absent()
          : Value(latestMessageDate),
      dateDeleted: dateDeleted == null && nullToAbsent
          ? const Value.absent()
          : Value(dateDeleted),
      lockChatName: Value(lockChatName),
      lockChatIcon: Value(lockChatIcon),
      lastReadMessageGuid: lastReadMessageGuid == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadMessageGuid),
      customThemeLight: customThemeLight == null && nullToAbsent
          ? const Value.absent()
          : Value(customThemeLight),
      customThemeDark: customThemeDark == null && nullToAbsent
          ? const Value.absent()
          : Value(customThemeDark),
      customAvatarPath: customAvatarPath == null && nullToAbsent
          ? const Value.absent()
          : Value(customAvatarPath),
      customBackgroundPath: customBackgroundPath == null && nullToAbsent
          ? const Value.absent()
          : Value(customBackgroundPath),
      wallpaperType: wallpaperType == null && nullToAbsent
          ? const Value.absent()
          : Value(wallpaperType),
      dynamicWallpaperId: dynamicWallpaperId == null && nullToAbsent
          ? const Value.absent()
          : Value(dynamicWallpaperId),
      dynamicWallpaperConfig: dynamicWallpaperConfig == null && nullToAbsent
          ? const Value.absent()
          : Value(dynamicWallpaperConfig),
      knownGroupPhotoGuid: knownGroupPhotoGuid == null && nullToAbsent
          ? const Value.absent()
          : Value(knownGroupPhotoGuid),
    );
  }

  factory ChatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatRow(
      id: serializer.fromJson<int>(json['id']),
      guid: serializer.fromJson<String>(json['guid']),
      chatIdentifier: serializer.fromJson<String?>(json['chatIdentifier']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      style: serializer.fromJson<int?>(json['style']),
      isArchived: serializer.fromJson<bool>(json['isArchived']),
      isPinned: serializer.fromJson<bool>(json['isPinned']),
      pinIndex: serializer.fromJson<int?>(json['pinIndex']),
      hasUnreadMessage: serializer.fromJson<bool>(json['hasUnreadMessage']),
      muteType: serializer.fromJson<String?>(json['muteType']),
      muteArgs: serializer.fromJson<String?>(json['muteArgs']),
      autoSendReadReceipts: serializer.fromJson<bool?>(
        json['autoSendReadReceipts'],
      ),
      autoSendTypingIndicators: serializer.fromJson<bool?>(
        json['autoSendTypingIndicators'],
      ),
      textFieldText: serializer.fromJson<String?>(json['textFieldText']),
      textFieldRuns: serializer.fromJson<String?>(json['textFieldRuns']),
      textFieldAttachmentsJson: serializer.fromJson<String>(
        json['textFieldAttachmentsJson'],
      ),
      latestMessageId: serializer.fromJson<int?>(json['latestMessageId']),
      latestMessageDate: serializer.fromJson<int?>(json['latestMessageDate']),
      dateDeleted: serializer.fromJson<int?>(json['dateDeleted']),
      lockChatName: serializer.fromJson<bool>(json['lockChatName']),
      lockChatIcon: serializer.fromJson<bool>(json['lockChatIcon']),
      lastReadMessageGuid: serializer.fromJson<String?>(
        json['lastReadMessageGuid'],
      ),
      customThemeLight: serializer.fromJson<String?>(json['customThemeLight']),
      customThemeDark: serializer.fromJson<String?>(json['customThemeDark']),
      customAvatarPath: serializer.fromJson<String?>(json['customAvatarPath']),
      customBackgroundPath: serializer.fromJson<String?>(
        json['customBackgroundPath'],
      ),
      wallpaperType: serializer.fromJson<String?>(json['wallpaperType']),
      dynamicWallpaperId: serializer.fromJson<String?>(
        json['dynamicWallpaperId'],
      ),
      dynamicWallpaperConfig: serializer.fromJson<String?>(
        json['dynamicWallpaperConfig'],
      ),
      knownGroupPhotoGuid: serializer.fromJson<String?>(
        json['knownGroupPhotoGuid'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'guid': serializer.toJson<String>(guid),
      'chatIdentifier': serializer.toJson<String?>(chatIdentifier),
      'displayName': serializer.toJson<String?>(displayName),
      'style': serializer.toJson<int?>(style),
      'isArchived': serializer.toJson<bool>(isArchived),
      'isPinned': serializer.toJson<bool>(isPinned),
      'pinIndex': serializer.toJson<int?>(pinIndex),
      'hasUnreadMessage': serializer.toJson<bool>(hasUnreadMessage),
      'muteType': serializer.toJson<String?>(muteType),
      'muteArgs': serializer.toJson<String?>(muteArgs),
      'autoSendReadReceipts': serializer.toJson<bool?>(autoSendReadReceipts),
      'autoSendTypingIndicators': serializer.toJson<bool?>(
        autoSendTypingIndicators,
      ),
      'textFieldText': serializer.toJson<String?>(textFieldText),
      'textFieldRuns': serializer.toJson<String?>(textFieldRuns),
      'textFieldAttachmentsJson': serializer.toJson<String>(
        textFieldAttachmentsJson,
      ),
      'latestMessageId': serializer.toJson<int?>(latestMessageId),
      'latestMessageDate': serializer.toJson<int?>(latestMessageDate),
      'dateDeleted': serializer.toJson<int?>(dateDeleted),
      'lockChatName': serializer.toJson<bool>(lockChatName),
      'lockChatIcon': serializer.toJson<bool>(lockChatIcon),
      'lastReadMessageGuid': serializer.toJson<String?>(lastReadMessageGuid),
      'customThemeLight': serializer.toJson<String?>(customThemeLight),
      'customThemeDark': serializer.toJson<String?>(customThemeDark),
      'customAvatarPath': serializer.toJson<String?>(customAvatarPath),
      'customBackgroundPath': serializer.toJson<String?>(customBackgroundPath),
      'wallpaperType': serializer.toJson<String?>(wallpaperType),
      'dynamicWallpaperId': serializer.toJson<String?>(dynamicWallpaperId),
      'dynamicWallpaperConfig': serializer.toJson<String?>(
        dynamicWallpaperConfig,
      ),
      'knownGroupPhotoGuid': serializer.toJson<String?>(knownGroupPhotoGuid),
    };
  }

  ChatRow copyWith({
    int? id,
    String? guid,
    Value<String?> chatIdentifier = const Value.absent(),
    Value<String?> displayName = const Value.absent(),
    Value<int?> style = const Value.absent(),
    bool? isArchived,
    bool? isPinned,
    Value<int?> pinIndex = const Value.absent(),
    bool? hasUnreadMessage,
    Value<String?> muteType = const Value.absent(),
    Value<String?> muteArgs = const Value.absent(),
    Value<bool?> autoSendReadReceipts = const Value.absent(),
    Value<bool?> autoSendTypingIndicators = const Value.absent(),
    Value<String?> textFieldText = const Value.absent(),
    Value<String?> textFieldRuns = const Value.absent(),
    String? textFieldAttachmentsJson,
    Value<int?> latestMessageId = const Value.absent(),
    Value<int?> latestMessageDate = const Value.absent(),
    Value<int?> dateDeleted = const Value.absent(),
    bool? lockChatName,
    bool? lockChatIcon,
    Value<String?> lastReadMessageGuid = const Value.absent(),
    Value<String?> customThemeLight = const Value.absent(),
    Value<String?> customThemeDark = const Value.absent(),
    Value<String?> customAvatarPath = const Value.absent(),
    Value<String?> customBackgroundPath = const Value.absent(),
    Value<String?> wallpaperType = const Value.absent(),
    Value<String?> dynamicWallpaperId = const Value.absent(),
    Value<String?> dynamicWallpaperConfig = const Value.absent(),
    Value<String?> knownGroupPhotoGuid = const Value.absent(),
  }) => ChatRow(
    id: id ?? this.id,
    guid: guid ?? this.guid,
    chatIdentifier: chatIdentifier.present
        ? chatIdentifier.value
        : this.chatIdentifier,
    displayName: displayName.present ? displayName.value : this.displayName,
    style: style.present ? style.value : this.style,
    isArchived: isArchived ?? this.isArchived,
    isPinned: isPinned ?? this.isPinned,
    pinIndex: pinIndex.present ? pinIndex.value : this.pinIndex,
    hasUnreadMessage: hasUnreadMessage ?? this.hasUnreadMessage,
    muteType: muteType.present ? muteType.value : this.muteType,
    muteArgs: muteArgs.present ? muteArgs.value : this.muteArgs,
    autoSendReadReceipts: autoSendReadReceipts.present
        ? autoSendReadReceipts.value
        : this.autoSendReadReceipts,
    autoSendTypingIndicators: autoSendTypingIndicators.present
        ? autoSendTypingIndicators.value
        : this.autoSendTypingIndicators,
    textFieldText: textFieldText.present
        ? textFieldText.value
        : this.textFieldText,
    textFieldRuns: textFieldRuns.present
        ? textFieldRuns.value
        : this.textFieldRuns,
    textFieldAttachmentsJson:
        textFieldAttachmentsJson ?? this.textFieldAttachmentsJson,
    latestMessageId: latestMessageId.present
        ? latestMessageId.value
        : this.latestMessageId,
    latestMessageDate: latestMessageDate.present
        ? latestMessageDate.value
        : this.latestMessageDate,
    dateDeleted: dateDeleted.present ? dateDeleted.value : this.dateDeleted,
    lockChatName: lockChatName ?? this.lockChatName,
    lockChatIcon: lockChatIcon ?? this.lockChatIcon,
    lastReadMessageGuid: lastReadMessageGuid.present
        ? lastReadMessageGuid.value
        : this.lastReadMessageGuid,
    customThemeLight: customThemeLight.present
        ? customThemeLight.value
        : this.customThemeLight,
    customThemeDark: customThemeDark.present
        ? customThemeDark.value
        : this.customThemeDark,
    customAvatarPath: customAvatarPath.present
        ? customAvatarPath.value
        : this.customAvatarPath,
    customBackgroundPath: customBackgroundPath.present
        ? customBackgroundPath.value
        : this.customBackgroundPath,
    wallpaperType: wallpaperType.present
        ? wallpaperType.value
        : this.wallpaperType,
    dynamicWallpaperId: dynamicWallpaperId.present
        ? dynamicWallpaperId.value
        : this.dynamicWallpaperId,
    dynamicWallpaperConfig: dynamicWallpaperConfig.present
        ? dynamicWallpaperConfig.value
        : this.dynamicWallpaperConfig,
    knownGroupPhotoGuid: knownGroupPhotoGuid.present
        ? knownGroupPhotoGuid.value
        : this.knownGroupPhotoGuid,
  );
  ChatRow copyWithCompanion(ChatsTableCompanion data) {
    return ChatRow(
      id: data.id.present ? data.id.value : this.id,
      guid: data.guid.present ? data.guid.value : this.guid,
      chatIdentifier: data.chatIdentifier.present
          ? data.chatIdentifier.value
          : this.chatIdentifier,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      style: data.style.present ? data.style.value : this.style,
      isArchived: data.isArchived.present
          ? data.isArchived.value
          : this.isArchived,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
      pinIndex: data.pinIndex.present ? data.pinIndex.value : this.pinIndex,
      hasUnreadMessage: data.hasUnreadMessage.present
          ? data.hasUnreadMessage.value
          : this.hasUnreadMessage,
      muteType: data.muteType.present ? data.muteType.value : this.muteType,
      muteArgs: data.muteArgs.present ? data.muteArgs.value : this.muteArgs,
      autoSendReadReceipts: data.autoSendReadReceipts.present
          ? data.autoSendReadReceipts.value
          : this.autoSendReadReceipts,
      autoSendTypingIndicators: data.autoSendTypingIndicators.present
          ? data.autoSendTypingIndicators.value
          : this.autoSendTypingIndicators,
      textFieldText: data.textFieldText.present
          ? data.textFieldText.value
          : this.textFieldText,
      textFieldRuns: data.textFieldRuns.present
          ? data.textFieldRuns.value
          : this.textFieldRuns,
      textFieldAttachmentsJson: data.textFieldAttachmentsJson.present
          ? data.textFieldAttachmentsJson.value
          : this.textFieldAttachmentsJson,
      latestMessageId: data.latestMessageId.present
          ? data.latestMessageId.value
          : this.latestMessageId,
      latestMessageDate: data.latestMessageDate.present
          ? data.latestMessageDate.value
          : this.latestMessageDate,
      dateDeleted: data.dateDeleted.present
          ? data.dateDeleted.value
          : this.dateDeleted,
      lockChatName: data.lockChatName.present
          ? data.lockChatName.value
          : this.lockChatName,
      lockChatIcon: data.lockChatIcon.present
          ? data.lockChatIcon.value
          : this.lockChatIcon,
      lastReadMessageGuid: data.lastReadMessageGuid.present
          ? data.lastReadMessageGuid.value
          : this.lastReadMessageGuid,
      customThemeLight: data.customThemeLight.present
          ? data.customThemeLight.value
          : this.customThemeLight,
      customThemeDark: data.customThemeDark.present
          ? data.customThemeDark.value
          : this.customThemeDark,
      customAvatarPath: data.customAvatarPath.present
          ? data.customAvatarPath.value
          : this.customAvatarPath,
      customBackgroundPath: data.customBackgroundPath.present
          ? data.customBackgroundPath.value
          : this.customBackgroundPath,
      wallpaperType: data.wallpaperType.present
          ? data.wallpaperType.value
          : this.wallpaperType,
      dynamicWallpaperId: data.dynamicWallpaperId.present
          ? data.dynamicWallpaperId.value
          : this.dynamicWallpaperId,
      dynamicWallpaperConfig: data.dynamicWallpaperConfig.present
          ? data.dynamicWallpaperConfig.value
          : this.dynamicWallpaperConfig,
      knownGroupPhotoGuid: data.knownGroupPhotoGuid.present
          ? data.knownGroupPhotoGuid.value
          : this.knownGroupPhotoGuid,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatRow(')
          ..write('id: $id, ')
          ..write('guid: $guid, ')
          ..write('chatIdentifier: $chatIdentifier, ')
          ..write('displayName: $displayName, ')
          ..write('style: $style, ')
          ..write('isArchived: $isArchived, ')
          ..write('isPinned: $isPinned, ')
          ..write('pinIndex: $pinIndex, ')
          ..write('hasUnreadMessage: $hasUnreadMessage, ')
          ..write('muteType: $muteType, ')
          ..write('muteArgs: $muteArgs, ')
          ..write('autoSendReadReceipts: $autoSendReadReceipts, ')
          ..write('autoSendTypingIndicators: $autoSendTypingIndicators, ')
          ..write('textFieldText: $textFieldText, ')
          ..write('textFieldRuns: $textFieldRuns, ')
          ..write('textFieldAttachmentsJson: $textFieldAttachmentsJson, ')
          ..write('latestMessageId: $latestMessageId, ')
          ..write('latestMessageDate: $latestMessageDate, ')
          ..write('dateDeleted: $dateDeleted, ')
          ..write('lockChatName: $lockChatName, ')
          ..write('lockChatIcon: $lockChatIcon, ')
          ..write('lastReadMessageGuid: $lastReadMessageGuid, ')
          ..write('customThemeLight: $customThemeLight, ')
          ..write('customThemeDark: $customThemeDark, ')
          ..write('customAvatarPath: $customAvatarPath, ')
          ..write('customBackgroundPath: $customBackgroundPath, ')
          ..write('wallpaperType: $wallpaperType, ')
          ..write('dynamicWallpaperId: $dynamicWallpaperId, ')
          ..write('dynamicWallpaperConfig: $dynamicWallpaperConfig, ')
          ..write('knownGroupPhotoGuid: $knownGroupPhotoGuid')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    guid,
    chatIdentifier,
    displayName,
    style,
    isArchived,
    isPinned,
    pinIndex,
    hasUnreadMessage,
    muteType,
    muteArgs,
    autoSendReadReceipts,
    autoSendTypingIndicators,
    textFieldText,
    textFieldRuns,
    textFieldAttachmentsJson,
    latestMessageId,
    latestMessageDate,
    dateDeleted,
    lockChatName,
    lockChatIcon,
    lastReadMessageGuid,
    customThemeLight,
    customThemeDark,
    customAvatarPath,
    customBackgroundPath,
    wallpaperType,
    dynamicWallpaperId,
    dynamicWallpaperConfig,
    knownGroupPhotoGuid,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatRow &&
          other.id == this.id &&
          other.guid == this.guid &&
          other.chatIdentifier == this.chatIdentifier &&
          other.displayName == this.displayName &&
          other.style == this.style &&
          other.isArchived == this.isArchived &&
          other.isPinned == this.isPinned &&
          other.pinIndex == this.pinIndex &&
          other.hasUnreadMessage == this.hasUnreadMessage &&
          other.muteType == this.muteType &&
          other.muteArgs == this.muteArgs &&
          other.autoSendReadReceipts == this.autoSendReadReceipts &&
          other.autoSendTypingIndicators == this.autoSendTypingIndicators &&
          other.textFieldText == this.textFieldText &&
          other.textFieldRuns == this.textFieldRuns &&
          other.textFieldAttachmentsJson == this.textFieldAttachmentsJson &&
          other.latestMessageId == this.latestMessageId &&
          other.latestMessageDate == this.latestMessageDate &&
          other.dateDeleted == this.dateDeleted &&
          other.lockChatName == this.lockChatName &&
          other.lockChatIcon == this.lockChatIcon &&
          other.lastReadMessageGuid == this.lastReadMessageGuid &&
          other.customThemeLight == this.customThemeLight &&
          other.customThemeDark == this.customThemeDark &&
          other.customAvatarPath == this.customAvatarPath &&
          other.customBackgroundPath == this.customBackgroundPath &&
          other.wallpaperType == this.wallpaperType &&
          other.dynamicWallpaperId == this.dynamicWallpaperId &&
          other.dynamicWallpaperConfig == this.dynamicWallpaperConfig &&
          other.knownGroupPhotoGuid == this.knownGroupPhotoGuid);
}

class ChatsTableCompanion extends UpdateCompanion<ChatRow> {
  final Value<int> id;
  final Value<String> guid;
  final Value<String?> chatIdentifier;
  final Value<String?> displayName;
  final Value<int?> style;
  final Value<bool> isArchived;
  final Value<bool> isPinned;
  final Value<int?> pinIndex;
  final Value<bool> hasUnreadMessage;
  final Value<String?> muteType;
  final Value<String?> muteArgs;
  final Value<bool?> autoSendReadReceipts;
  final Value<bool?> autoSendTypingIndicators;
  final Value<String?> textFieldText;
  final Value<String?> textFieldRuns;
  final Value<String> textFieldAttachmentsJson;
  final Value<int?> latestMessageId;
  final Value<int?> latestMessageDate;
  final Value<int?> dateDeleted;
  final Value<bool> lockChatName;
  final Value<bool> lockChatIcon;
  final Value<String?> lastReadMessageGuid;
  final Value<String?> customThemeLight;
  final Value<String?> customThemeDark;
  final Value<String?> customAvatarPath;
  final Value<String?> customBackgroundPath;
  final Value<String?> wallpaperType;
  final Value<String?> dynamicWallpaperId;
  final Value<String?> dynamicWallpaperConfig;
  final Value<String?> knownGroupPhotoGuid;
  const ChatsTableCompanion({
    this.id = const Value.absent(),
    this.guid = const Value.absent(),
    this.chatIdentifier = const Value.absent(),
    this.displayName = const Value.absent(),
    this.style = const Value.absent(),
    this.isArchived = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.pinIndex = const Value.absent(),
    this.hasUnreadMessage = const Value.absent(),
    this.muteType = const Value.absent(),
    this.muteArgs = const Value.absent(),
    this.autoSendReadReceipts = const Value.absent(),
    this.autoSendTypingIndicators = const Value.absent(),
    this.textFieldText = const Value.absent(),
    this.textFieldRuns = const Value.absent(),
    this.textFieldAttachmentsJson = const Value.absent(),
    this.latestMessageId = const Value.absent(),
    this.latestMessageDate = const Value.absent(),
    this.dateDeleted = const Value.absent(),
    this.lockChatName = const Value.absent(),
    this.lockChatIcon = const Value.absent(),
    this.lastReadMessageGuid = const Value.absent(),
    this.customThemeLight = const Value.absent(),
    this.customThemeDark = const Value.absent(),
    this.customAvatarPath = const Value.absent(),
    this.customBackgroundPath = const Value.absent(),
    this.wallpaperType = const Value.absent(),
    this.dynamicWallpaperId = const Value.absent(),
    this.dynamicWallpaperConfig = const Value.absent(),
    this.knownGroupPhotoGuid = const Value.absent(),
  });
  ChatsTableCompanion.insert({
    this.id = const Value.absent(),
    required String guid,
    this.chatIdentifier = const Value.absent(),
    this.displayName = const Value.absent(),
    this.style = const Value.absent(),
    this.isArchived = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.pinIndex = const Value.absent(),
    this.hasUnreadMessage = const Value.absent(),
    this.muteType = const Value.absent(),
    this.muteArgs = const Value.absent(),
    this.autoSendReadReceipts = const Value.absent(),
    this.autoSendTypingIndicators = const Value.absent(),
    this.textFieldText = const Value.absent(),
    this.textFieldRuns = const Value.absent(),
    this.textFieldAttachmentsJson = const Value.absent(),
    this.latestMessageId = const Value.absent(),
    this.latestMessageDate = const Value.absent(),
    this.dateDeleted = const Value.absent(),
    this.lockChatName = const Value.absent(),
    this.lockChatIcon = const Value.absent(),
    this.lastReadMessageGuid = const Value.absent(),
    this.customThemeLight = const Value.absent(),
    this.customThemeDark = const Value.absent(),
    this.customAvatarPath = const Value.absent(),
    this.customBackgroundPath = const Value.absent(),
    this.wallpaperType = const Value.absent(),
    this.dynamicWallpaperId = const Value.absent(),
    this.dynamicWallpaperConfig = const Value.absent(),
    this.knownGroupPhotoGuid = const Value.absent(),
  }) : guid = Value(guid);
  static Insertable<ChatRow> custom({
    Expression<int>? id,
    Expression<String>? guid,
    Expression<String>? chatIdentifier,
    Expression<String>? displayName,
    Expression<int>? style,
    Expression<bool>? isArchived,
    Expression<bool>? isPinned,
    Expression<int>? pinIndex,
    Expression<bool>? hasUnreadMessage,
    Expression<String>? muteType,
    Expression<String>? muteArgs,
    Expression<bool>? autoSendReadReceipts,
    Expression<bool>? autoSendTypingIndicators,
    Expression<String>? textFieldText,
    Expression<String>? textFieldRuns,
    Expression<String>? textFieldAttachmentsJson,
    Expression<int>? latestMessageId,
    Expression<int>? latestMessageDate,
    Expression<int>? dateDeleted,
    Expression<bool>? lockChatName,
    Expression<bool>? lockChatIcon,
    Expression<String>? lastReadMessageGuid,
    Expression<String>? customThemeLight,
    Expression<String>? customThemeDark,
    Expression<String>? customAvatarPath,
    Expression<String>? customBackgroundPath,
    Expression<String>? wallpaperType,
    Expression<String>? dynamicWallpaperId,
    Expression<String>? dynamicWallpaperConfig,
    Expression<String>? knownGroupPhotoGuid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (guid != null) 'guid': guid,
      if (chatIdentifier != null) 'chat_identifier': chatIdentifier,
      if (displayName != null) 'display_name': displayName,
      if (style != null) 'style': style,
      if (isArchived != null) 'is_archived': isArchived,
      if (isPinned != null) 'is_pinned': isPinned,
      if (pinIndex != null) 'pin_index': pinIndex,
      if (hasUnreadMessage != null) 'has_unread_message': hasUnreadMessage,
      if (muteType != null) 'mute_type': muteType,
      if (muteArgs != null) 'mute_args': muteArgs,
      if (autoSendReadReceipts != null)
        'auto_send_read_receipts': autoSendReadReceipts,
      if (autoSendTypingIndicators != null)
        'auto_send_typing_indicators': autoSendTypingIndicators,
      if (textFieldText != null) 'text_field_text': textFieldText,
      if (textFieldRuns != null) 'text_field_runs': textFieldRuns,
      if (textFieldAttachmentsJson != null)
        'text_field_attachments_json': textFieldAttachmentsJson,
      if (latestMessageId != null) 'latest_message_id': latestMessageId,
      if (latestMessageDate != null) 'latest_message_date': latestMessageDate,
      if (dateDeleted != null) 'date_deleted': dateDeleted,
      if (lockChatName != null) 'lock_chat_name': lockChatName,
      if (lockChatIcon != null) 'lock_chat_icon': lockChatIcon,
      if (lastReadMessageGuid != null)
        'last_read_message_guid': lastReadMessageGuid,
      if (customThemeLight != null) 'custom_theme_light': customThemeLight,
      if (customThemeDark != null) 'custom_theme_dark': customThemeDark,
      if (customAvatarPath != null) 'custom_avatar_path': customAvatarPath,
      if (customBackgroundPath != null)
        'custom_background_path': customBackgroundPath,
      if (wallpaperType != null) 'wallpaper_type': wallpaperType,
      if (dynamicWallpaperId != null)
        'dynamic_wallpaper_id': dynamicWallpaperId,
      if (dynamicWallpaperConfig != null)
        'dynamic_wallpaper_config': dynamicWallpaperConfig,
      if (knownGroupPhotoGuid != null)
        'known_group_photo_guid': knownGroupPhotoGuid,
    });
  }

  ChatsTableCompanion copyWith({
    Value<int>? id,
    Value<String>? guid,
    Value<String?>? chatIdentifier,
    Value<String?>? displayName,
    Value<int?>? style,
    Value<bool>? isArchived,
    Value<bool>? isPinned,
    Value<int?>? pinIndex,
    Value<bool>? hasUnreadMessage,
    Value<String?>? muteType,
    Value<String?>? muteArgs,
    Value<bool?>? autoSendReadReceipts,
    Value<bool?>? autoSendTypingIndicators,
    Value<String?>? textFieldText,
    Value<String?>? textFieldRuns,
    Value<String>? textFieldAttachmentsJson,
    Value<int?>? latestMessageId,
    Value<int?>? latestMessageDate,
    Value<int?>? dateDeleted,
    Value<bool>? lockChatName,
    Value<bool>? lockChatIcon,
    Value<String?>? lastReadMessageGuid,
    Value<String?>? customThemeLight,
    Value<String?>? customThemeDark,
    Value<String?>? customAvatarPath,
    Value<String?>? customBackgroundPath,
    Value<String?>? wallpaperType,
    Value<String?>? dynamicWallpaperId,
    Value<String?>? dynamicWallpaperConfig,
    Value<String?>? knownGroupPhotoGuid,
  }) {
    return ChatsTableCompanion(
      id: id ?? this.id,
      guid: guid ?? this.guid,
      chatIdentifier: chatIdentifier ?? this.chatIdentifier,
      displayName: displayName ?? this.displayName,
      style: style ?? this.style,
      isArchived: isArchived ?? this.isArchived,
      isPinned: isPinned ?? this.isPinned,
      pinIndex: pinIndex ?? this.pinIndex,
      hasUnreadMessage: hasUnreadMessage ?? this.hasUnreadMessage,
      muteType: muteType ?? this.muteType,
      muteArgs: muteArgs ?? this.muteArgs,
      autoSendReadReceipts: autoSendReadReceipts ?? this.autoSendReadReceipts,
      autoSendTypingIndicators:
          autoSendTypingIndicators ?? this.autoSendTypingIndicators,
      textFieldText: textFieldText ?? this.textFieldText,
      textFieldRuns: textFieldRuns ?? this.textFieldRuns,
      textFieldAttachmentsJson:
          textFieldAttachmentsJson ?? this.textFieldAttachmentsJson,
      latestMessageId: latestMessageId ?? this.latestMessageId,
      latestMessageDate: latestMessageDate ?? this.latestMessageDate,
      dateDeleted: dateDeleted ?? this.dateDeleted,
      lockChatName: lockChatName ?? this.lockChatName,
      lockChatIcon: lockChatIcon ?? this.lockChatIcon,
      lastReadMessageGuid: lastReadMessageGuid ?? this.lastReadMessageGuid,
      customThemeLight: customThemeLight ?? this.customThemeLight,
      customThemeDark: customThemeDark ?? this.customThemeDark,
      customAvatarPath: customAvatarPath ?? this.customAvatarPath,
      customBackgroundPath: customBackgroundPath ?? this.customBackgroundPath,
      wallpaperType: wallpaperType ?? this.wallpaperType,
      dynamicWallpaperId: dynamicWallpaperId ?? this.dynamicWallpaperId,
      dynamicWallpaperConfig:
          dynamicWallpaperConfig ?? this.dynamicWallpaperConfig,
      knownGroupPhotoGuid: knownGroupPhotoGuid ?? this.knownGroupPhotoGuid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (chatIdentifier.present) {
      map['chat_identifier'] = Variable<String>(chatIdentifier.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (style.present) {
      map['style'] = Variable<int>(style.value);
    }
    if (isArchived.present) {
      map['is_archived'] = Variable<bool>(isArchived.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<bool>(isPinned.value);
    }
    if (pinIndex.present) {
      map['pin_index'] = Variable<int>(pinIndex.value);
    }
    if (hasUnreadMessage.present) {
      map['has_unread_message'] = Variable<bool>(hasUnreadMessage.value);
    }
    if (muteType.present) {
      map['mute_type'] = Variable<String>(muteType.value);
    }
    if (muteArgs.present) {
      map['mute_args'] = Variable<String>(muteArgs.value);
    }
    if (autoSendReadReceipts.present) {
      map['auto_send_read_receipts'] = Variable<bool>(
        autoSendReadReceipts.value,
      );
    }
    if (autoSendTypingIndicators.present) {
      map['auto_send_typing_indicators'] = Variable<bool>(
        autoSendTypingIndicators.value,
      );
    }
    if (textFieldText.present) {
      map['text_field_text'] = Variable<String>(textFieldText.value);
    }
    if (textFieldRuns.present) {
      map['text_field_runs'] = Variable<String>(textFieldRuns.value);
    }
    if (textFieldAttachmentsJson.present) {
      map['text_field_attachments_json'] = Variable<String>(
        textFieldAttachmentsJson.value,
      );
    }
    if (latestMessageId.present) {
      map['latest_message_id'] = Variable<int>(latestMessageId.value);
    }
    if (latestMessageDate.present) {
      map['latest_message_date'] = Variable<int>(latestMessageDate.value);
    }
    if (dateDeleted.present) {
      map['date_deleted'] = Variable<int>(dateDeleted.value);
    }
    if (lockChatName.present) {
      map['lock_chat_name'] = Variable<bool>(lockChatName.value);
    }
    if (lockChatIcon.present) {
      map['lock_chat_icon'] = Variable<bool>(lockChatIcon.value);
    }
    if (lastReadMessageGuid.present) {
      map['last_read_message_guid'] = Variable<String>(
        lastReadMessageGuid.value,
      );
    }
    if (customThemeLight.present) {
      map['custom_theme_light'] = Variable<String>(customThemeLight.value);
    }
    if (customThemeDark.present) {
      map['custom_theme_dark'] = Variable<String>(customThemeDark.value);
    }
    if (customAvatarPath.present) {
      map['custom_avatar_path'] = Variable<String>(customAvatarPath.value);
    }
    if (customBackgroundPath.present) {
      map['custom_background_path'] = Variable<String>(
        customBackgroundPath.value,
      );
    }
    if (wallpaperType.present) {
      map['wallpaper_type'] = Variable<String>(wallpaperType.value);
    }
    if (dynamicWallpaperId.present) {
      map['dynamic_wallpaper_id'] = Variable<String>(dynamicWallpaperId.value);
    }
    if (dynamicWallpaperConfig.present) {
      map['dynamic_wallpaper_config'] = Variable<String>(
        dynamicWallpaperConfig.value,
      );
    }
    if (knownGroupPhotoGuid.present) {
      map['known_group_photo_guid'] = Variable<String>(
        knownGroupPhotoGuid.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatsTableCompanion(')
          ..write('id: $id, ')
          ..write('guid: $guid, ')
          ..write('chatIdentifier: $chatIdentifier, ')
          ..write('displayName: $displayName, ')
          ..write('style: $style, ')
          ..write('isArchived: $isArchived, ')
          ..write('isPinned: $isPinned, ')
          ..write('pinIndex: $pinIndex, ')
          ..write('hasUnreadMessage: $hasUnreadMessage, ')
          ..write('muteType: $muteType, ')
          ..write('muteArgs: $muteArgs, ')
          ..write('autoSendReadReceipts: $autoSendReadReceipts, ')
          ..write('autoSendTypingIndicators: $autoSendTypingIndicators, ')
          ..write('textFieldText: $textFieldText, ')
          ..write('textFieldRuns: $textFieldRuns, ')
          ..write('textFieldAttachmentsJson: $textFieldAttachmentsJson, ')
          ..write('latestMessageId: $latestMessageId, ')
          ..write('latestMessageDate: $latestMessageDate, ')
          ..write('dateDeleted: $dateDeleted, ')
          ..write('lockChatName: $lockChatName, ')
          ..write('lockChatIcon: $lockChatIcon, ')
          ..write('lastReadMessageGuid: $lastReadMessageGuid, ')
          ..write('customThemeLight: $customThemeLight, ')
          ..write('customThemeDark: $customThemeDark, ')
          ..write('customAvatarPath: $customAvatarPath, ')
          ..write('customBackgroundPath: $customBackgroundPath, ')
          ..write('wallpaperType: $wallpaperType, ')
          ..write('dynamicWallpaperId: $dynamicWallpaperId, ')
          ..write('dynamicWallpaperConfig: $dynamicWallpaperConfig, ')
          ..write('knownGroupPhotoGuid: $knownGroupPhotoGuid')
          ..write(')'))
        .toString();
  }
}

class $HandlesTableTable extends HandlesTable
    with TableInfo<$HandlesTableTable, HandleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HandlesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _originalRowidMeta = const VerificationMeta(
    'originalRowid',
  );
  @override
  late final GeneratedColumn<int> originalRowid = GeneratedColumn<int>(
    'original_rowid',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _uniqueAddressAndServiceMeta =
      const VerificationMeta('uniqueAddressAndService');
  @override
  late final GeneratedColumn<String> uniqueAddressAndService =
      GeneratedColumn<String>(
        'unique_address_and_service',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
      );
  static const VerificationMeta _addressMeta = const VerificationMeta(
    'address',
  );
  @override
  late final GeneratedColumn<String> address = GeneratedColumn<String>(
    'address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _formattedAddressMeta = const VerificationMeta(
    'formattedAddress',
  );
  @override
  late final GeneratedColumn<String> formattedAddress = GeneratedColumn<String>(
    'formatted_address',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _serviceMeta = const VerificationMeta(
    'service',
  );
  @override
  late final GeneratedColumn<String> service = GeneratedColumn<String>(
    'service',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('iMessage'),
  );
  static const VerificationMeta _countryMeta = const VerificationMeta(
    'country',
  );
  @override
  late final GeneratedColumn<String> country = GeneratedColumn<String>(
    'country',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _defaultEmailMeta = const VerificationMeta(
    'defaultEmail',
  );
  @override
  late final GeneratedColumn<String> defaultEmail = GeneratedColumn<String>(
    'default_email',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _defaultPhoneMeta = const VerificationMeta(
    'defaultPhone',
  );
  @override
  late final GeneratedColumn<String> defaultPhone = GeneratedColumn<String>(
    'default_phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _colorMeta = const VerificationMeta('color');
  @override
  late final GeneratedColumn<String> color = GeneratedColumn<String>(
    'color',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    originalRowid,
    uniqueAddressAndService,
    address,
    formattedAddress,
    service,
    country,
    defaultEmail,
    defaultPhone,
    color,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'handles';
  @override
  VerificationContext validateIntegrity(
    Insertable<HandleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('original_rowid')) {
      context.handle(
        _originalRowidMeta,
        originalRowid.isAcceptableOrUnknown(
          data['original_rowid']!,
          _originalRowidMeta,
        ),
      );
    }
    if (data.containsKey('unique_address_and_service')) {
      context.handle(
        _uniqueAddressAndServiceMeta,
        uniqueAddressAndService.isAcceptableOrUnknown(
          data['unique_address_and_service']!,
          _uniqueAddressAndServiceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_uniqueAddressAndServiceMeta);
    }
    if (data.containsKey('address')) {
      context.handle(
        _addressMeta,
        address.isAcceptableOrUnknown(data['address']!, _addressMeta),
      );
    } else if (isInserting) {
      context.missing(_addressMeta);
    }
    if (data.containsKey('formatted_address')) {
      context.handle(
        _formattedAddressMeta,
        formattedAddress.isAcceptableOrUnknown(
          data['formatted_address']!,
          _formattedAddressMeta,
        ),
      );
    }
    if (data.containsKey('service')) {
      context.handle(
        _serviceMeta,
        service.isAcceptableOrUnknown(data['service']!, _serviceMeta),
      );
    }
    if (data.containsKey('country')) {
      context.handle(
        _countryMeta,
        country.isAcceptableOrUnknown(data['country']!, _countryMeta),
      );
    }
    if (data.containsKey('default_email')) {
      context.handle(
        _defaultEmailMeta,
        defaultEmail.isAcceptableOrUnknown(
          data['default_email']!,
          _defaultEmailMeta,
        ),
      );
    }
    if (data.containsKey('default_phone')) {
      context.handle(
        _defaultPhoneMeta,
        defaultPhone.isAcceptableOrUnknown(
          data['default_phone']!,
          _defaultPhoneMeta,
        ),
      );
    }
    if (data.containsKey('color')) {
      context.handle(
        _colorMeta,
        color.isAcceptableOrUnknown(data['color']!, _colorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  HandleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HandleRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      originalRowid: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_rowid'],
      ),
      uniqueAddressAndService: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unique_address_and_service'],
      )!,
      address: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address'],
      )!,
      formattedAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}formatted_address'],
      ),
      service: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}service'],
      )!,
      country: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}country'],
      ),
      defaultEmail: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_email'],
      ),
      defaultPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_phone'],
      ),
      color: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color'],
      ),
    );
  }

  @override
  $HandlesTableTable createAlias(String alias) {
    return $HandlesTableTable(attachedDatabase, alias);
  }
}

class HandleRow extends DataClass implements Insertable<HandleRow> {
  final int id;
  final int? originalRowid;
  final String uniqueAddressAndService;
  final String address;
  final String? formattedAddress;
  final String service;
  final String? country;
  final String? defaultEmail;
  final String? defaultPhone;
  final String? color;
  const HandleRow({
    required this.id,
    this.originalRowid,
    required this.uniqueAddressAndService,
    required this.address,
    this.formattedAddress,
    required this.service,
    this.country,
    this.defaultEmail,
    this.defaultPhone,
    this.color,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || originalRowid != null) {
      map['original_rowid'] = Variable<int>(originalRowid);
    }
    map['unique_address_and_service'] = Variable<String>(
      uniqueAddressAndService,
    );
    map['address'] = Variable<String>(address);
    if (!nullToAbsent || formattedAddress != null) {
      map['formatted_address'] = Variable<String>(formattedAddress);
    }
    map['service'] = Variable<String>(service);
    if (!nullToAbsent || country != null) {
      map['country'] = Variable<String>(country);
    }
    if (!nullToAbsent || defaultEmail != null) {
      map['default_email'] = Variable<String>(defaultEmail);
    }
    if (!nullToAbsent || defaultPhone != null) {
      map['default_phone'] = Variable<String>(defaultPhone);
    }
    if (!nullToAbsent || color != null) {
      map['color'] = Variable<String>(color);
    }
    return map;
  }

  HandlesTableCompanion toCompanion(bool nullToAbsent) {
    return HandlesTableCompanion(
      id: Value(id),
      originalRowid: originalRowid == null && nullToAbsent
          ? const Value.absent()
          : Value(originalRowid),
      uniqueAddressAndService: Value(uniqueAddressAndService),
      address: Value(address),
      formattedAddress: formattedAddress == null && nullToAbsent
          ? const Value.absent()
          : Value(formattedAddress),
      service: Value(service),
      country: country == null && nullToAbsent
          ? const Value.absent()
          : Value(country),
      defaultEmail: defaultEmail == null && nullToAbsent
          ? const Value.absent()
          : Value(defaultEmail),
      defaultPhone: defaultPhone == null && nullToAbsent
          ? const Value.absent()
          : Value(defaultPhone),
      color: color == null && nullToAbsent
          ? const Value.absent()
          : Value(color),
    );
  }

  factory HandleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HandleRow(
      id: serializer.fromJson<int>(json['id']),
      originalRowid: serializer.fromJson<int?>(json['originalRowid']),
      uniqueAddressAndService: serializer.fromJson<String>(
        json['uniqueAddressAndService'],
      ),
      address: serializer.fromJson<String>(json['address']),
      formattedAddress: serializer.fromJson<String?>(json['formattedAddress']),
      service: serializer.fromJson<String>(json['service']),
      country: serializer.fromJson<String?>(json['country']),
      defaultEmail: serializer.fromJson<String?>(json['defaultEmail']),
      defaultPhone: serializer.fromJson<String?>(json['defaultPhone']),
      color: serializer.fromJson<String?>(json['color']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'originalRowid': serializer.toJson<int?>(originalRowid),
      'uniqueAddressAndService': serializer.toJson<String>(
        uniqueAddressAndService,
      ),
      'address': serializer.toJson<String>(address),
      'formattedAddress': serializer.toJson<String?>(formattedAddress),
      'service': serializer.toJson<String>(service),
      'country': serializer.toJson<String?>(country),
      'defaultEmail': serializer.toJson<String?>(defaultEmail),
      'defaultPhone': serializer.toJson<String?>(defaultPhone),
      'color': serializer.toJson<String?>(color),
    };
  }

  HandleRow copyWith({
    int? id,
    Value<int?> originalRowid = const Value.absent(),
    String? uniqueAddressAndService,
    String? address,
    Value<String?> formattedAddress = const Value.absent(),
    String? service,
    Value<String?> country = const Value.absent(),
    Value<String?> defaultEmail = const Value.absent(),
    Value<String?> defaultPhone = const Value.absent(),
    Value<String?> color = const Value.absent(),
  }) => HandleRow(
    id: id ?? this.id,
    originalRowid: originalRowid.present
        ? originalRowid.value
        : this.originalRowid,
    uniqueAddressAndService:
        uniqueAddressAndService ?? this.uniqueAddressAndService,
    address: address ?? this.address,
    formattedAddress: formattedAddress.present
        ? formattedAddress.value
        : this.formattedAddress,
    service: service ?? this.service,
    country: country.present ? country.value : this.country,
    defaultEmail: defaultEmail.present ? defaultEmail.value : this.defaultEmail,
    defaultPhone: defaultPhone.present ? defaultPhone.value : this.defaultPhone,
    color: color.present ? color.value : this.color,
  );
  HandleRow copyWithCompanion(HandlesTableCompanion data) {
    return HandleRow(
      id: data.id.present ? data.id.value : this.id,
      originalRowid: data.originalRowid.present
          ? data.originalRowid.value
          : this.originalRowid,
      uniqueAddressAndService: data.uniqueAddressAndService.present
          ? data.uniqueAddressAndService.value
          : this.uniqueAddressAndService,
      address: data.address.present ? data.address.value : this.address,
      formattedAddress: data.formattedAddress.present
          ? data.formattedAddress.value
          : this.formattedAddress,
      service: data.service.present ? data.service.value : this.service,
      country: data.country.present ? data.country.value : this.country,
      defaultEmail: data.defaultEmail.present
          ? data.defaultEmail.value
          : this.defaultEmail,
      defaultPhone: data.defaultPhone.present
          ? data.defaultPhone.value
          : this.defaultPhone,
      color: data.color.present ? data.color.value : this.color,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HandleRow(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('uniqueAddressAndService: $uniqueAddressAndService, ')
          ..write('address: $address, ')
          ..write('formattedAddress: $formattedAddress, ')
          ..write('service: $service, ')
          ..write('country: $country, ')
          ..write('defaultEmail: $defaultEmail, ')
          ..write('defaultPhone: $defaultPhone, ')
          ..write('color: $color')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    originalRowid,
    uniqueAddressAndService,
    address,
    formattedAddress,
    service,
    country,
    defaultEmail,
    defaultPhone,
    color,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HandleRow &&
          other.id == this.id &&
          other.originalRowid == this.originalRowid &&
          other.uniqueAddressAndService == this.uniqueAddressAndService &&
          other.address == this.address &&
          other.formattedAddress == this.formattedAddress &&
          other.service == this.service &&
          other.country == this.country &&
          other.defaultEmail == this.defaultEmail &&
          other.defaultPhone == this.defaultPhone &&
          other.color == this.color);
}

class HandlesTableCompanion extends UpdateCompanion<HandleRow> {
  final Value<int> id;
  final Value<int?> originalRowid;
  final Value<String> uniqueAddressAndService;
  final Value<String> address;
  final Value<String?> formattedAddress;
  final Value<String> service;
  final Value<String?> country;
  final Value<String?> defaultEmail;
  final Value<String?> defaultPhone;
  final Value<String?> color;
  const HandlesTableCompanion({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    this.uniqueAddressAndService = const Value.absent(),
    this.address = const Value.absent(),
    this.formattedAddress = const Value.absent(),
    this.service = const Value.absent(),
    this.country = const Value.absent(),
    this.defaultEmail = const Value.absent(),
    this.defaultPhone = const Value.absent(),
    this.color = const Value.absent(),
  });
  HandlesTableCompanion.insert({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    required String uniqueAddressAndService,
    required String address,
    this.formattedAddress = const Value.absent(),
    this.service = const Value.absent(),
    this.country = const Value.absent(),
    this.defaultEmail = const Value.absent(),
    this.defaultPhone = const Value.absent(),
    this.color = const Value.absent(),
  }) : uniqueAddressAndService = Value(uniqueAddressAndService),
       address = Value(address);
  static Insertable<HandleRow> custom({
    Expression<int>? id,
    Expression<int>? originalRowid,
    Expression<String>? uniqueAddressAndService,
    Expression<String>? address,
    Expression<String>? formattedAddress,
    Expression<String>? service,
    Expression<String>? country,
    Expression<String>? defaultEmail,
    Expression<String>? defaultPhone,
    Expression<String>? color,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (originalRowid != null) 'original_rowid': originalRowid,
      if (uniqueAddressAndService != null)
        'unique_address_and_service': uniqueAddressAndService,
      if (address != null) 'address': address,
      if (formattedAddress != null) 'formatted_address': formattedAddress,
      if (service != null) 'service': service,
      if (country != null) 'country': country,
      if (defaultEmail != null) 'default_email': defaultEmail,
      if (defaultPhone != null) 'default_phone': defaultPhone,
      if (color != null) 'color': color,
    });
  }

  HandlesTableCompanion copyWith({
    Value<int>? id,
    Value<int?>? originalRowid,
    Value<String>? uniqueAddressAndService,
    Value<String>? address,
    Value<String?>? formattedAddress,
    Value<String>? service,
    Value<String?>? country,
    Value<String?>? defaultEmail,
    Value<String?>? defaultPhone,
    Value<String?>? color,
  }) {
    return HandlesTableCompanion(
      id: id ?? this.id,
      originalRowid: originalRowid ?? this.originalRowid,
      uniqueAddressAndService:
          uniqueAddressAndService ?? this.uniqueAddressAndService,
      address: address ?? this.address,
      formattedAddress: formattedAddress ?? this.formattedAddress,
      service: service ?? this.service,
      country: country ?? this.country,
      defaultEmail: defaultEmail ?? this.defaultEmail,
      defaultPhone: defaultPhone ?? this.defaultPhone,
      color: color ?? this.color,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (originalRowid.present) {
      map['original_rowid'] = Variable<int>(originalRowid.value);
    }
    if (uniqueAddressAndService.present) {
      map['unique_address_and_service'] = Variable<String>(
        uniqueAddressAndService.value,
      );
    }
    if (address.present) {
      map['address'] = Variable<String>(address.value);
    }
    if (formattedAddress.present) {
      map['formatted_address'] = Variable<String>(formattedAddress.value);
    }
    if (service.present) {
      map['service'] = Variable<String>(service.value);
    }
    if (country.present) {
      map['country'] = Variable<String>(country.value);
    }
    if (defaultEmail.present) {
      map['default_email'] = Variable<String>(defaultEmail.value);
    }
    if (defaultPhone.present) {
      map['default_phone'] = Variable<String>(defaultPhone.value);
    }
    if (color.present) {
      map['color'] = Variable<String>(color.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HandlesTableCompanion(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('uniqueAddressAndService: $uniqueAddressAndService, ')
          ..write('address: $address, ')
          ..write('formattedAddress: $formattedAddress, ')
          ..write('service: $service, ')
          ..write('country: $country, ')
          ..write('defaultEmail: $defaultEmail, ')
          ..write('defaultPhone: $defaultPhone, ')
          ..write('color: $color')
          ..write(')'))
        .toString();
  }
}

class $MessagesTableTable extends MessagesTable
    with TableInfo<$MessagesTableTable, MessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _originalRowidMeta = const VerificationMeta(
    'originalRowid',
  );
  @override
  late final GeneratedColumn<int> originalRowid = GeneratedColumn<int>(
    'original_rowid',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<int> chatId = GeneratedColumn<int>(
    'chat_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chats (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _handleIdMeta = const VerificationMeta(
    'handleId',
  );
  @override
  late final GeneratedColumn<int> handleId = GeneratedColumn<int>(
    'handle_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _handleFkMeta = const VerificationMeta(
    'handleFk',
  );
  @override
  late final GeneratedColumn<int> handleFk = GeneratedColumn<int>(
    'handle_fk',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NULL REFERENCES handles(id) ON DELETE SET NULL',
  );
  static const VerificationMeta _otherHandleMeta = const VerificationMeta(
    'otherHandle',
  );
  @override
  late final GeneratedColumn<int> otherHandle = GeneratedColumn<int>(
    'other_handle',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _messageTextMeta = const VerificationMeta(
    'messageText',
  );
  @override
  late final GeneratedColumn<String> messageText = GeneratedColumn<String>(
    'text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _subjectMeta = const VerificationMeta(
    'subject',
  );
  @override
  late final GeneratedColumn<String> subject = GeneratedColumn<String>(
    'subject',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _countryMeta = const VerificationMeta(
    'country',
  );
  @override
  late final GeneratedColumn<String> country = GeneratedColumn<String>(
    'country',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateCreatedMeta = const VerificationMeta(
    'dateCreated',
  );
  @override
  late final GeneratedColumn<int> dateCreated = GeneratedColumn<int>(
    'date_created',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateReadMeta = const VerificationMeta(
    'dateRead',
  );
  @override
  late final GeneratedColumn<int> dateRead = GeneratedColumn<int>(
    'date_read',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateDeliveredMeta = const VerificationMeta(
    'dateDelivered',
  );
  @override
  late final GeneratedColumn<int> dateDelivered = GeneratedColumn<int>(
    'date_delivered',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isDeliveredMeta = const VerificationMeta(
    'isDelivered',
  );
  @override
  late final GeneratedColumn<bool> isDelivered = GeneratedColumn<bool>(
    'is_delivered',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_delivered" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isFromMeMeta = const VerificationMeta(
    'isFromMe',
  );
  @override
  late final GeneratedColumn<bool> isFromMe = GeneratedColumn<bool>(
    'is_from_me',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_from_me" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _hasDdResultsMeta = const VerificationMeta(
    'hasDdResults',
  );
  @override
  late final GeneratedColumn<bool> hasDdResults = GeneratedColumn<bool>(
    'has_dd_results',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_dd_results" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _datePlayedMeta = const VerificationMeta(
    'datePlayed',
  );
  @override
  late final GeneratedColumn<int> datePlayed = GeneratedColumn<int>(
    'date_played',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hasEffectPlayedMeta = const VerificationMeta(
    'hasEffectPlayed',
  );
  @override
  late final GeneratedColumn<bool> hasEffectPlayed = GeneratedColumn<bool>(
    'has_effect_played',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_effect_played" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _itemTypeMeta = const VerificationMeta(
    'itemType',
  );
  @override
  late final GeneratedColumn<int> itemType = GeneratedColumn<int>(
    'item_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _groupTitleMeta = const VerificationMeta(
    'groupTitle',
  );
  @override
  late final GeneratedColumn<String> groupTitle = GeneratedColumn<String>(
    'group_title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _groupActionTypeMeta = const VerificationMeta(
    'groupActionType',
  );
  @override
  late final GeneratedColumn<int> groupActionType = GeneratedColumn<int>(
    'group_action_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _balloonBundleIdMeta = const VerificationMeta(
    'balloonBundleId',
  );
  @override
  late final GeneratedColumn<String> balloonBundleId = GeneratedColumn<String>(
    'balloon_bundle_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _associatedMessageGuidMeta =
      const VerificationMeta('associatedMessageGuid');
  @override
  late final GeneratedColumn<String> associatedMessageGuid =
      GeneratedColumn<String>(
        'associated_message_guid',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _associatedMessagePartMeta =
      const VerificationMeta('associatedMessagePart');
  @override
  late final GeneratedColumn<int> associatedMessagePart = GeneratedColumn<int>(
    'associated_message_part',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _associatedMessageTypeMeta =
      const VerificationMeta('associatedMessageType');
  @override
  late final GeneratedColumn<String> associatedMessageType =
      GeneratedColumn<String>(
        'associated_message_type',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _associatedMessageEmojiMeta =
      const VerificationMeta('associatedMessageEmoji');
  @override
  late final GeneratedColumn<String> associatedMessageEmoji =
      GeneratedColumn<String>(
        'associated_message_emoji',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _expressiveSendStyleIdMeta =
      const VerificationMeta('expressiveSendStyleId');
  @override
  late final GeneratedColumn<String> expressiveSendStyleId =
      GeneratedColumn<String>(
        'expressive_send_style_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _scheduleTypeMeta = const VerificationMeta(
    'scheduleType',
  );
  @override
  late final GeneratedColumn<int> scheduleType = GeneratedColumn<int>(
    'schedule_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scheduleStateMeta = const VerificationMeta(
    'scheduleState',
  );
  @override
  late final GeneratedColumn<int> scheduleState = GeneratedColumn<int>(
    'schedule_state',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hasAttachmentsMeta = const VerificationMeta(
    'hasAttachments',
  );
  @override
  late final GeneratedColumn<bool> hasAttachments = GeneratedColumn<bool>(
    'has_attachments',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_attachments" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _hasReactionsMeta = const VerificationMeta(
    'hasReactions',
  );
  @override
  late final GeneratedColumn<bool> hasReactions = GeneratedColumn<bool>(
    'has_reactions',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_reactions" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _dateDeletedMeta = const VerificationMeta(
    'dateDeleted',
  );
  @override
  late final GeneratedColumn<int> dateDeleted = GeneratedColumn<int>(
    'date_deleted',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _threadOriginatorGuidMeta =
      const VerificationMeta('threadOriginatorGuid');
  @override
  late final GeneratedColumn<String> threadOriginatorGuid =
      GeneratedColumn<String>(
        'thread_originator_guid',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _threadOriginatorPartMeta =
      const VerificationMeta('threadOriginatorPart');
  @override
  late final GeneratedColumn<String> threadOriginatorPart =
      GeneratedColumn<String>(
        'thread_originator_part',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _bigEmojiMeta = const VerificationMeta(
    'bigEmoji',
  );
  @override
  late final GeneratedColumn<bool> bigEmoji = GeneratedColumn<bool>(
    'big_emoji',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("big_emoji" IN (0, 1))',
    ),
  );
  static const VerificationMeta _hasApplePayloadDataMeta =
      const VerificationMeta('hasApplePayloadData');
  @override
  late final GeneratedColumn<bool> hasApplePayloadData = GeneratedColumn<bool>(
    'has_apple_payload_data',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_apple_payload_data" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _dateEditedMeta = const VerificationMeta(
    'dateEdited',
  );
  @override
  late final GeneratedColumn<int> dateEdited = GeneratedColumn<int>(
    'date_edited',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _wasDeliveredQuietlyMeta =
      const VerificationMeta('wasDeliveredQuietly');
  @override
  late final GeneratedColumn<bool> wasDeliveredQuietly = GeneratedColumn<bool>(
    'was_delivered_quietly',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("was_delivered_quietly" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _didNotifyRecipientMeta =
      const VerificationMeta('didNotifyRecipient');
  @override
  late final GeneratedColumn<bool> didNotifyRecipient = GeneratedColumn<bool>(
    'did_notify_recipient',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("did_notify_recipient" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isBookmarkedMeta = const VerificationMeta(
    'isBookmarked',
  );
  @override
  late final GeneratedColumn<bool> isBookmarked = GeneratedColumn<bool>(
    'is_bookmarked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_bookmarked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<int> error = GeneratedColumn<int>(
    'error',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _attributedBodyJsonMeta =
      const VerificationMeta('attributedBodyJson');
  @override
  late final GeneratedColumn<String> attributedBodyJson =
      GeneratedColumn<String>(
        'attributed_body_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _messageSummaryInfoJsonMeta =
      const VerificationMeta('messageSummaryInfoJson');
  @override
  late final GeneratedColumn<String> messageSummaryInfoJson =
      GeneratedColumn<String>(
        'message_summary_info_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _payloadDataJsonMeta = const VerificationMeta(
    'payloadDataJson',
  );
  @override
  late final GeneratedColumn<String> payloadDataJson = GeneratedColumn<String>(
    'payload_data_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    originalRowid,
    guid,
    chatId,
    handleId,
    handleFk,
    otherHandle,
    messageText,
    subject,
    country,
    dateCreated,
    dateRead,
    dateDelivered,
    isDelivered,
    isFromMe,
    hasDdResults,
    datePlayed,
    hasEffectPlayed,
    itemType,
    groupTitle,
    groupActionType,
    balloonBundleId,
    associatedMessageGuid,
    associatedMessagePart,
    associatedMessageType,
    associatedMessageEmoji,
    expressiveSendStyleId,
    scheduleType,
    scheduleState,
    hasAttachments,
    hasReactions,
    dateDeleted,
    threadOriginatorGuid,
    threadOriginatorPart,
    bigEmoji,
    hasApplePayloadData,
    dateEdited,
    wasDeliveredQuietly,
    didNotifyRecipient,
    isBookmarked,
    error,
    errorMessage,
    attributedBodyJson,
    messageSummaryInfoJson,
    payloadDataJson,
    metadataJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('original_rowid')) {
      context.handle(
        _originalRowidMeta,
        originalRowid.isAcceptableOrUnknown(
          data['original_rowid']!,
          _originalRowidMeta,
        ),
      );
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    }
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    }
    if (data.containsKey('handle_id')) {
      context.handle(
        _handleIdMeta,
        handleId.isAcceptableOrUnknown(data['handle_id']!, _handleIdMeta),
      );
    }
    if (data.containsKey('handle_fk')) {
      context.handle(
        _handleFkMeta,
        handleFk.isAcceptableOrUnknown(data['handle_fk']!, _handleFkMeta),
      );
    }
    if (data.containsKey('other_handle')) {
      context.handle(
        _otherHandleMeta,
        otherHandle.isAcceptableOrUnknown(
          data['other_handle']!,
          _otherHandleMeta,
        ),
      );
    }
    if (data.containsKey('text')) {
      context.handle(
        _messageTextMeta,
        messageText.isAcceptableOrUnknown(data['text']!, _messageTextMeta),
      );
    }
    if (data.containsKey('subject')) {
      context.handle(
        _subjectMeta,
        subject.isAcceptableOrUnknown(data['subject']!, _subjectMeta),
      );
    }
    if (data.containsKey('country')) {
      context.handle(
        _countryMeta,
        country.isAcceptableOrUnknown(data['country']!, _countryMeta),
      );
    }
    if (data.containsKey('date_created')) {
      context.handle(
        _dateCreatedMeta,
        dateCreated.isAcceptableOrUnknown(
          data['date_created']!,
          _dateCreatedMeta,
        ),
      );
    }
    if (data.containsKey('date_read')) {
      context.handle(
        _dateReadMeta,
        dateRead.isAcceptableOrUnknown(data['date_read']!, _dateReadMeta),
      );
    }
    if (data.containsKey('date_delivered')) {
      context.handle(
        _dateDeliveredMeta,
        dateDelivered.isAcceptableOrUnknown(
          data['date_delivered']!,
          _dateDeliveredMeta,
        ),
      );
    }
    if (data.containsKey('is_delivered')) {
      context.handle(
        _isDeliveredMeta,
        isDelivered.isAcceptableOrUnknown(
          data['is_delivered']!,
          _isDeliveredMeta,
        ),
      );
    }
    if (data.containsKey('is_from_me')) {
      context.handle(
        _isFromMeMeta,
        isFromMe.isAcceptableOrUnknown(data['is_from_me']!, _isFromMeMeta),
      );
    }
    if (data.containsKey('has_dd_results')) {
      context.handle(
        _hasDdResultsMeta,
        hasDdResults.isAcceptableOrUnknown(
          data['has_dd_results']!,
          _hasDdResultsMeta,
        ),
      );
    }
    if (data.containsKey('date_played')) {
      context.handle(
        _datePlayedMeta,
        datePlayed.isAcceptableOrUnknown(data['date_played']!, _datePlayedMeta),
      );
    }
    if (data.containsKey('has_effect_played')) {
      context.handle(
        _hasEffectPlayedMeta,
        hasEffectPlayed.isAcceptableOrUnknown(
          data['has_effect_played']!,
          _hasEffectPlayedMeta,
        ),
      );
    }
    if (data.containsKey('item_type')) {
      context.handle(
        _itemTypeMeta,
        itemType.isAcceptableOrUnknown(data['item_type']!, _itemTypeMeta),
      );
    }
    if (data.containsKey('group_title')) {
      context.handle(
        _groupTitleMeta,
        groupTitle.isAcceptableOrUnknown(data['group_title']!, _groupTitleMeta),
      );
    }
    if (data.containsKey('group_action_type')) {
      context.handle(
        _groupActionTypeMeta,
        groupActionType.isAcceptableOrUnknown(
          data['group_action_type']!,
          _groupActionTypeMeta,
        ),
      );
    }
    if (data.containsKey('balloon_bundle_id')) {
      context.handle(
        _balloonBundleIdMeta,
        balloonBundleId.isAcceptableOrUnknown(
          data['balloon_bundle_id']!,
          _balloonBundleIdMeta,
        ),
      );
    }
    if (data.containsKey('associated_message_guid')) {
      context.handle(
        _associatedMessageGuidMeta,
        associatedMessageGuid.isAcceptableOrUnknown(
          data['associated_message_guid']!,
          _associatedMessageGuidMeta,
        ),
      );
    }
    if (data.containsKey('associated_message_part')) {
      context.handle(
        _associatedMessagePartMeta,
        associatedMessagePart.isAcceptableOrUnknown(
          data['associated_message_part']!,
          _associatedMessagePartMeta,
        ),
      );
    }
    if (data.containsKey('associated_message_type')) {
      context.handle(
        _associatedMessageTypeMeta,
        associatedMessageType.isAcceptableOrUnknown(
          data['associated_message_type']!,
          _associatedMessageTypeMeta,
        ),
      );
    }
    if (data.containsKey('associated_message_emoji')) {
      context.handle(
        _associatedMessageEmojiMeta,
        associatedMessageEmoji.isAcceptableOrUnknown(
          data['associated_message_emoji']!,
          _associatedMessageEmojiMeta,
        ),
      );
    }
    if (data.containsKey('expressive_send_style_id')) {
      context.handle(
        _expressiveSendStyleIdMeta,
        expressiveSendStyleId.isAcceptableOrUnknown(
          data['expressive_send_style_id']!,
          _expressiveSendStyleIdMeta,
        ),
      );
    }
    if (data.containsKey('schedule_type')) {
      context.handle(
        _scheduleTypeMeta,
        scheduleType.isAcceptableOrUnknown(
          data['schedule_type']!,
          _scheduleTypeMeta,
        ),
      );
    }
    if (data.containsKey('schedule_state')) {
      context.handle(
        _scheduleStateMeta,
        scheduleState.isAcceptableOrUnknown(
          data['schedule_state']!,
          _scheduleStateMeta,
        ),
      );
    }
    if (data.containsKey('has_attachments')) {
      context.handle(
        _hasAttachmentsMeta,
        hasAttachments.isAcceptableOrUnknown(
          data['has_attachments']!,
          _hasAttachmentsMeta,
        ),
      );
    }
    if (data.containsKey('has_reactions')) {
      context.handle(
        _hasReactionsMeta,
        hasReactions.isAcceptableOrUnknown(
          data['has_reactions']!,
          _hasReactionsMeta,
        ),
      );
    }
    if (data.containsKey('date_deleted')) {
      context.handle(
        _dateDeletedMeta,
        dateDeleted.isAcceptableOrUnknown(
          data['date_deleted']!,
          _dateDeletedMeta,
        ),
      );
    }
    if (data.containsKey('thread_originator_guid')) {
      context.handle(
        _threadOriginatorGuidMeta,
        threadOriginatorGuid.isAcceptableOrUnknown(
          data['thread_originator_guid']!,
          _threadOriginatorGuidMeta,
        ),
      );
    }
    if (data.containsKey('thread_originator_part')) {
      context.handle(
        _threadOriginatorPartMeta,
        threadOriginatorPart.isAcceptableOrUnknown(
          data['thread_originator_part']!,
          _threadOriginatorPartMeta,
        ),
      );
    }
    if (data.containsKey('big_emoji')) {
      context.handle(
        _bigEmojiMeta,
        bigEmoji.isAcceptableOrUnknown(data['big_emoji']!, _bigEmojiMeta),
      );
    }
    if (data.containsKey('has_apple_payload_data')) {
      context.handle(
        _hasApplePayloadDataMeta,
        hasApplePayloadData.isAcceptableOrUnknown(
          data['has_apple_payload_data']!,
          _hasApplePayloadDataMeta,
        ),
      );
    }
    if (data.containsKey('date_edited')) {
      context.handle(
        _dateEditedMeta,
        dateEdited.isAcceptableOrUnknown(data['date_edited']!, _dateEditedMeta),
      );
    }
    if (data.containsKey('was_delivered_quietly')) {
      context.handle(
        _wasDeliveredQuietlyMeta,
        wasDeliveredQuietly.isAcceptableOrUnknown(
          data['was_delivered_quietly']!,
          _wasDeliveredQuietlyMeta,
        ),
      );
    }
    if (data.containsKey('did_notify_recipient')) {
      context.handle(
        _didNotifyRecipientMeta,
        didNotifyRecipient.isAcceptableOrUnknown(
          data['did_notify_recipient']!,
          _didNotifyRecipientMeta,
        ),
      );
    }
    if (data.containsKey('is_bookmarked')) {
      context.handle(
        _isBookmarkedMeta,
        isBookmarked.isAcceptableOrUnknown(
          data['is_bookmarked']!,
          _isBookmarkedMeta,
        ),
      );
    }
    if (data.containsKey('error')) {
      context.handle(
        _errorMeta,
        error.isAcceptableOrUnknown(data['error']!, _errorMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('attributed_body_json')) {
      context.handle(
        _attributedBodyJsonMeta,
        attributedBodyJson.isAcceptableOrUnknown(
          data['attributed_body_json']!,
          _attributedBodyJsonMeta,
        ),
      );
    }
    if (data.containsKey('message_summary_info_json')) {
      context.handle(
        _messageSummaryInfoJsonMeta,
        messageSummaryInfoJson.isAcceptableOrUnknown(
          data['message_summary_info_json']!,
          _messageSummaryInfoJsonMeta,
        ),
      );
    }
    if (data.containsKey('payload_data_json')) {
      context.handle(
        _payloadDataJsonMeta,
        payloadDataJson.isAcceptableOrUnknown(
          data['payload_data_json']!,
          _payloadDataJsonMeta,
        ),
      );
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      originalRowid: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_rowid'],
      ),
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      ),
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat_id'],
      ),
      handleId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}handle_id'],
      ),
      handleFk: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}handle_fk'],
      ),
      otherHandle: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}other_handle'],
      ),
      messageText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text'],
      ),
      subject: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject'],
      ),
      country: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}country'],
      ),
      dateCreated: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_created'],
      ),
      dateRead: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_read'],
      ),
      dateDelivered: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_delivered'],
      ),
      isDelivered: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_delivered'],
      )!,
      isFromMe: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_from_me'],
      )!,
      hasDdResults: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_dd_results'],
      )!,
      datePlayed: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_played'],
      ),
      hasEffectPlayed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_effect_played'],
      )!,
      itemType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}item_type'],
      ),
      groupTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}group_title'],
      ),
      groupActionType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}group_action_type'],
      ),
      balloonBundleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}balloon_bundle_id'],
      ),
      associatedMessageGuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}associated_message_guid'],
      ),
      associatedMessagePart: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}associated_message_part'],
      ),
      associatedMessageType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}associated_message_type'],
      ),
      associatedMessageEmoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}associated_message_emoji'],
      ),
      expressiveSendStyleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}expressive_send_style_id'],
      ),
      scheduleType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}schedule_type'],
      ),
      scheduleState: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}schedule_state'],
      ),
      hasAttachments: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_attachments'],
      )!,
      hasReactions: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_reactions'],
      )!,
      dateDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_deleted'],
      ),
      threadOriginatorGuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_originator_guid'],
      ),
      threadOriginatorPart: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_originator_part'],
      ),
      bigEmoji: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}big_emoji'],
      ),
      hasApplePayloadData: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_apple_payload_data'],
      )!,
      dateEdited: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_edited'],
      ),
      wasDeliveredQuietly: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}was_delivered_quietly'],
      )!,
      didNotifyRecipient: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}did_notify_recipient'],
      )!,
      isBookmarked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_bookmarked'],
      )!,
      error: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}error'],
      )!,
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      attributedBodyJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attributed_body_json'],
      ),
      messageSummaryInfoJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_summary_info_json'],
      ),
      payloadDataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_data_json'],
      ),
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      ),
    );
  }

  @override
  $MessagesTableTable createAlias(String alias) {
    return $MessagesTableTable(attachedDatabase, alias);
  }
}

class MessageRow extends DataClass implements Insertable<MessageRow> {
  final int id;
  final int? originalRowid;
  final String? guid;

  /// Owning chat foreign key (nullable because orphaned preview messages can briefly exist before chat attach).
  final int? chatId;

  /// Server-side sender handle ROWID (legacy fallback).
  final int? handleId;

  /// Local foreign key to the sender's handle row; uses a raw SQL constraint to avoid cross-module table imports.
  final int? handleFk;
  final int? otherHandle;

  /// Plain text content of the message (stored in SQL column `text`; Dart getter avoids colliding with `Table.text()`).
  final String? messageText;
  final String? subject;
  final String? country;

  /// Creation timestamp in Unix epoch milliseconds.
  final int? dateCreated;

  /// Read timestamp in Unix epoch milliseconds.
  final int? dateRead;

  /// Delivery timestamp in Unix epoch milliseconds.
  final int? dateDelivered;
  final bool isDelivered;
  final bool isFromMe;
  final bool hasDdResults;

  /// Played timestamp (audio/video/effects) in Unix epoch milliseconds.
  final int? datePlayed;
  final bool hasEffectPlayed;
  final int? itemType;
  final String? groupTitle;
  final int? groupActionType;
  final String? balloonBundleId;
  final String? associatedMessageGuid;
  final int? associatedMessagePart;
  final String? associatedMessageType;
  final String? associatedMessageEmoji;
  final String? expressiveSendStyleId;
  final int? scheduleType;
  final int? scheduleState;
  final bool hasAttachments;
  final bool hasReactions;

  /// Soft-delete timestamp in Unix epoch milliseconds.
  final int? dateDeleted;
  final String? threadOriginatorGuid;
  final String? threadOriginatorPart;
  final bool? bigEmoji;
  final bool hasApplePayloadData;

  /// Last edit/retraction timestamp in Unix epoch milliseconds.
  final int? dateEdited;
  final bool wasDeliveredQuietly;
  final bool didNotifyRecipient;
  final bool isBookmarked;
  final int error;
  final String? errorMessage;
  final String? attributedBodyJson;
  final String? messageSummaryInfoJson;
  final String? payloadDataJson;
  final String? metadataJson;
  const MessageRow({
    required this.id,
    this.originalRowid,
    this.guid,
    this.chatId,
    this.handleId,
    this.handleFk,
    this.otherHandle,
    this.messageText,
    this.subject,
    this.country,
    this.dateCreated,
    this.dateRead,
    this.dateDelivered,
    required this.isDelivered,
    required this.isFromMe,
    required this.hasDdResults,
    this.datePlayed,
    required this.hasEffectPlayed,
    this.itemType,
    this.groupTitle,
    this.groupActionType,
    this.balloonBundleId,
    this.associatedMessageGuid,
    this.associatedMessagePart,
    this.associatedMessageType,
    this.associatedMessageEmoji,
    this.expressiveSendStyleId,
    this.scheduleType,
    this.scheduleState,
    required this.hasAttachments,
    required this.hasReactions,
    this.dateDeleted,
    this.threadOriginatorGuid,
    this.threadOriginatorPart,
    this.bigEmoji,
    required this.hasApplePayloadData,
    this.dateEdited,
    required this.wasDeliveredQuietly,
    required this.didNotifyRecipient,
    required this.isBookmarked,
    required this.error,
    this.errorMessage,
    this.attributedBodyJson,
    this.messageSummaryInfoJson,
    this.payloadDataJson,
    this.metadataJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || originalRowid != null) {
      map['original_rowid'] = Variable<int>(originalRowid);
    }
    if (!nullToAbsent || guid != null) {
      map['guid'] = Variable<String>(guid);
    }
    if (!nullToAbsent || chatId != null) {
      map['chat_id'] = Variable<int>(chatId);
    }
    if (!nullToAbsent || handleId != null) {
      map['handle_id'] = Variable<int>(handleId);
    }
    if (!nullToAbsent || handleFk != null) {
      map['handle_fk'] = Variable<int>(handleFk);
    }
    if (!nullToAbsent || otherHandle != null) {
      map['other_handle'] = Variable<int>(otherHandle);
    }
    if (!nullToAbsent || messageText != null) {
      map['text'] = Variable<String>(messageText);
    }
    if (!nullToAbsent || subject != null) {
      map['subject'] = Variable<String>(subject);
    }
    if (!nullToAbsent || country != null) {
      map['country'] = Variable<String>(country);
    }
    if (!nullToAbsent || dateCreated != null) {
      map['date_created'] = Variable<int>(dateCreated);
    }
    if (!nullToAbsent || dateRead != null) {
      map['date_read'] = Variable<int>(dateRead);
    }
    if (!nullToAbsent || dateDelivered != null) {
      map['date_delivered'] = Variable<int>(dateDelivered);
    }
    map['is_delivered'] = Variable<bool>(isDelivered);
    map['is_from_me'] = Variable<bool>(isFromMe);
    map['has_dd_results'] = Variable<bool>(hasDdResults);
    if (!nullToAbsent || datePlayed != null) {
      map['date_played'] = Variable<int>(datePlayed);
    }
    map['has_effect_played'] = Variable<bool>(hasEffectPlayed);
    if (!nullToAbsent || itemType != null) {
      map['item_type'] = Variable<int>(itemType);
    }
    if (!nullToAbsent || groupTitle != null) {
      map['group_title'] = Variable<String>(groupTitle);
    }
    if (!nullToAbsent || groupActionType != null) {
      map['group_action_type'] = Variable<int>(groupActionType);
    }
    if (!nullToAbsent || balloonBundleId != null) {
      map['balloon_bundle_id'] = Variable<String>(balloonBundleId);
    }
    if (!nullToAbsent || associatedMessageGuid != null) {
      map['associated_message_guid'] = Variable<String>(associatedMessageGuid);
    }
    if (!nullToAbsent || associatedMessagePart != null) {
      map['associated_message_part'] = Variable<int>(associatedMessagePart);
    }
    if (!nullToAbsent || associatedMessageType != null) {
      map['associated_message_type'] = Variable<String>(associatedMessageType);
    }
    if (!nullToAbsent || associatedMessageEmoji != null) {
      map['associated_message_emoji'] = Variable<String>(
        associatedMessageEmoji,
      );
    }
    if (!nullToAbsent || expressiveSendStyleId != null) {
      map['expressive_send_style_id'] = Variable<String>(expressiveSendStyleId);
    }
    if (!nullToAbsent || scheduleType != null) {
      map['schedule_type'] = Variable<int>(scheduleType);
    }
    if (!nullToAbsent || scheduleState != null) {
      map['schedule_state'] = Variable<int>(scheduleState);
    }
    map['has_attachments'] = Variable<bool>(hasAttachments);
    map['has_reactions'] = Variable<bool>(hasReactions);
    if (!nullToAbsent || dateDeleted != null) {
      map['date_deleted'] = Variable<int>(dateDeleted);
    }
    if (!nullToAbsent || threadOriginatorGuid != null) {
      map['thread_originator_guid'] = Variable<String>(threadOriginatorGuid);
    }
    if (!nullToAbsent || threadOriginatorPart != null) {
      map['thread_originator_part'] = Variable<String>(threadOriginatorPart);
    }
    if (!nullToAbsent || bigEmoji != null) {
      map['big_emoji'] = Variable<bool>(bigEmoji);
    }
    map['has_apple_payload_data'] = Variable<bool>(hasApplePayloadData);
    if (!nullToAbsent || dateEdited != null) {
      map['date_edited'] = Variable<int>(dateEdited);
    }
    map['was_delivered_quietly'] = Variable<bool>(wasDeliveredQuietly);
    map['did_notify_recipient'] = Variable<bool>(didNotifyRecipient);
    map['is_bookmarked'] = Variable<bool>(isBookmarked);
    map['error'] = Variable<int>(error);
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    if (!nullToAbsent || attributedBodyJson != null) {
      map['attributed_body_json'] = Variable<String>(attributedBodyJson);
    }
    if (!nullToAbsent || messageSummaryInfoJson != null) {
      map['message_summary_info_json'] = Variable<String>(
        messageSummaryInfoJson,
      );
    }
    if (!nullToAbsent || payloadDataJson != null) {
      map['payload_data_json'] = Variable<String>(payloadDataJson);
    }
    if (!nullToAbsent || metadataJson != null) {
      map['metadata_json'] = Variable<String>(metadataJson);
    }
    return map;
  }

  MessagesTableCompanion toCompanion(bool nullToAbsent) {
    return MessagesTableCompanion(
      id: Value(id),
      originalRowid: originalRowid == null && nullToAbsent
          ? const Value.absent()
          : Value(originalRowid),
      guid: guid == null && nullToAbsent ? const Value.absent() : Value(guid),
      chatId: chatId == null && nullToAbsent
          ? const Value.absent()
          : Value(chatId),
      handleId: handleId == null && nullToAbsent
          ? const Value.absent()
          : Value(handleId),
      handleFk: handleFk == null && nullToAbsent
          ? const Value.absent()
          : Value(handleFk),
      otherHandle: otherHandle == null && nullToAbsent
          ? const Value.absent()
          : Value(otherHandle),
      messageText: messageText == null && nullToAbsent
          ? const Value.absent()
          : Value(messageText),
      subject: subject == null && nullToAbsent
          ? const Value.absent()
          : Value(subject),
      country: country == null && nullToAbsent
          ? const Value.absent()
          : Value(country),
      dateCreated: dateCreated == null && nullToAbsent
          ? const Value.absent()
          : Value(dateCreated),
      dateRead: dateRead == null && nullToAbsent
          ? const Value.absent()
          : Value(dateRead),
      dateDelivered: dateDelivered == null && nullToAbsent
          ? const Value.absent()
          : Value(dateDelivered),
      isDelivered: Value(isDelivered),
      isFromMe: Value(isFromMe),
      hasDdResults: Value(hasDdResults),
      datePlayed: datePlayed == null && nullToAbsent
          ? const Value.absent()
          : Value(datePlayed),
      hasEffectPlayed: Value(hasEffectPlayed),
      itemType: itemType == null && nullToAbsent
          ? const Value.absent()
          : Value(itemType),
      groupTitle: groupTitle == null && nullToAbsent
          ? const Value.absent()
          : Value(groupTitle),
      groupActionType: groupActionType == null && nullToAbsent
          ? const Value.absent()
          : Value(groupActionType),
      balloonBundleId: balloonBundleId == null && nullToAbsent
          ? const Value.absent()
          : Value(balloonBundleId),
      associatedMessageGuid: associatedMessageGuid == null && nullToAbsent
          ? const Value.absent()
          : Value(associatedMessageGuid),
      associatedMessagePart: associatedMessagePart == null && nullToAbsent
          ? const Value.absent()
          : Value(associatedMessagePart),
      associatedMessageType: associatedMessageType == null && nullToAbsent
          ? const Value.absent()
          : Value(associatedMessageType),
      associatedMessageEmoji: associatedMessageEmoji == null && nullToAbsent
          ? const Value.absent()
          : Value(associatedMessageEmoji),
      expressiveSendStyleId: expressiveSendStyleId == null && nullToAbsent
          ? const Value.absent()
          : Value(expressiveSendStyleId),
      scheduleType: scheduleType == null && nullToAbsent
          ? const Value.absent()
          : Value(scheduleType),
      scheduleState: scheduleState == null && nullToAbsent
          ? const Value.absent()
          : Value(scheduleState),
      hasAttachments: Value(hasAttachments),
      hasReactions: Value(hasReactions),
      dateDeleted: dateDeleted == null && nullToAbsent
          ? const Value.absent()
          : Value(dateDeleted),
      threadOriginatorGuid: threadOriginatorGuid == null && nullToAbsent
          ? const Value.absent()
          : Value(threadOriginatorGuid),
      threadOriginatorPart: threadOriginatorPart == null && nullToAbsent
          ? const Value.absent()
          : Value(threadOriginatorPart),
      bigEmoji: bigEmoji == null && nullToAbsent
          ? const Value.absent()
          : Value(bigEmoji),
      hasApplePayloadData: Value(hasApplePayloadData),
      dateEdited: dateEdited == null && nullToAbsent
          ? const Value.absent()
          : Value(dateEdited),
      wasDeliveredQuietly: Value(wasDeliveredQuietly),
      didNotifyRecipient: Value(didNotifyRecipient),
      isBookmarked: Value(isBookmarked),
      error: Value(error),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      attributedBodyJson: attributedBodyJson == null && nullToAbsent
          ? const Value.absent()
          : Value(attributedBodyJson),
      messageSummaryInfoJson: messageSummaryInfoJson == null && nullToAbsent
          ? const Value.absent()
          : Value(messageSummaryInfoJson),
      payloadDataJson: payloadDataJson == null && nullToAbsent
          ? const Value.absent()
          : Value(payloadDataJson),
      metadataJson: metadataJson == null && nullToAbsent
          ? const Value.absent()
          : Value(metadataJson),
    );
  }

  factory MessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageRow(
      id: serializer.fromJson<int>(json['id']),
      originalRowid: serializer.fromJson<int?>(json['originalRowid']),
      guid: serializer.fromJson<String?>(json['guid']),
      chatId: serializer.fromJson<int?>(json['chatId']),
      handleId: serializer.fromJson<int?>(json['handleId']),
      handleFk: serializer.fromJson<int?>(json['handleFk']),
      otherHandle: serializer.fromJson<int?>(json['otherHandle']),
      messageText: serializer.fromJson<String?>(json['messageText']),
      subject: serializer.fromJson<String?>(json['subject']),
      country: serializer.fromJson<String?>(json['country']),
      dateCreated: serializer.fromJson<int?>(json['dateCreated']),
      dateRead: serializer.fromJson<int?>(json['dateRead']),
      dateDelivered: serializer.fromJson<int?>(json['dateDelivered']),
      isDelivered: serializer.fromJson<bool>(json['isDelivered']),
      isFromMe: serializer.fromJson<bool>(json['isFromMe']),
      hasDdResults: serializer.fromJson<bool>(json['hasDdResults']),
      datePlayed: serializer.fromJson<int?>(json['datePlayed']),
      hasEffectPlayed: serializer.fromJson<bool>(json['hasEffectPlayed']),
      itemType: serializer.fromJson<int?>(json['itemType']),
      groupTitle: serializer.fromJson<String?>(json['groupTitle']),
      groupActionType: serializer.fromJson<int?>(json['groupActionType']),
      balloonBundleId: serializer.fromJson<String?>(json['balloonBundleId']),
      associatedMessageGuid: serializer.fromJson<String?>(
        json['associatedMessageGuid'],
      ),
      associatedMessagePart: serializer.fromJson<int?>(
        json['associatedMessagePart'],
      ),
      associatedMessageType: serializer.fromJson<String?>(
        json['associatedMessageType'],
      ),
      associatedMessageEmoji: serializer.fromJson<String?>(
        json['associatedMessageEmoji'],
      ),
      expressiveSendStyleId: serializer.fromJson<String?>(
        json['expressiveSendStyleId'],
      ),
      scheduleType: serializer.fromJson<int?>(json['scheduleType']),
      scheduleState: serializer.fromJson<int?>(json['scheduleState']),
      hasAttachments: serializer.fromJson<bool>(json['hasAttachments']),
      hasReactions: serializer.fromJson<bool>(json['hasReactions']),
      dateDeleted: serializer.fromJson<int?>(json['dateDeleted']),
      threadOriginatorGuid: serializer.fromJson<String?>(
        json['threadOriginatorGuid'],
      ),
      threadOriginatorPart: serializer.fromJson<String?>(
        json['threadOriginatorPart'],
      ),
      bigEmoji: serializer.fromJson<bool?>(json['bigEmoji']),
      hasApplePayloadData: serializer.fromJson<bool>(
        json['hasApplePayloadData'],
      ),
      dateEdited: serializer.fromJson<int?>(json['dateEdited']),
      wasDeliveredQuietly: serializer.fromJson<bool>(
        json['wasDeliveredQuietly'],
      ),
      didNotifyRecipient: serializer.fromJson<bool>(json['didNotifyRecipient']),
      isBookmarked: serializer.fromJson<bool>(json['isBookmarked']),
      error: serializer.fromJson<int>(json['error']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      attributedBodyJson: serializer.fromJson<String?>(
        json['attributedBodyJson'],
      ),
      messageSummaryInfoJson: serializer.fromJson<String?>(
        json['messageSummaryInfoJson'],
      ),
      payloadDataJson: serializer.fromJson<String?>(json['payloadDataJson']),
      metadataJson: serializer.fromJson<String?>(json['metadataJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'originalRowid': serializer.toJson<int?>(originalRowid),
      'guid': serializer.toJson<String?>(guid),
      'chatId': serializer.toJson<int?>(chatId),
      'handleId': serializer.toJson<int?>(handleId),
      'handleFk': serializer.toJson<int?>(handleFk),
      'otherHandle': serializer.toJson<int?>(otherHandle),
      'messageText': serializer.toJson<String?>(messageText),
      'subject': serializer.toJson<String?>(subject),
      'country': serializer.toJson<String?>(country),
      'dateCreated': serializer.toJson<int?>(dateCreated),
      'dateRead': serializer.toJson<int?>(dateRead),
      'dateDelivered': serializer.toJson<int?>(dateDelivered),
      'isDelivered': serializer.toJson<bool>(isDelivered),
      'isFromMe': serializer.toJson<bool>(isFromMe),
      'hasDdResults': serializer.toJson<bool>(hasDdResults),
      'datePlayed': serializer.toJson<int?>(datePlayed),
      'hasEffectPlayed': serializer.toJson<bool>(hasEffectPlayed),
      'itemType': serializer.toJson<int?>(itemType),
      'groupTitle': serializer.toJson<String?>(groupTitle),
      'groupActionType': serializer.toJson<int?>(groupActionType),
      'balloonBundleId': serializer.toJson<String?>(balloonBundleId),
      'associatedMessageGuid': serializer.toJson<String?>(
        associatedMessageGuid,
      ),
      'associatedMessagePart': serializer.toJson<int?>(associatedMessagePart),
      'associatedMessageType': serializer.toJson<String?>(
        associatedMessageType,
      ),
      'associatedMessageEmoji': serializer.toJson<String?>(
        associatedMessageEmoji,
      ),
      'expressiveSendStyleId': serializer.toJson<String?>(
        expressiveSendStyleId,
      ),
      'scheduleType': serializer.toJson<int?>(scheduleType),
      'scheduleState': serializer.toJson<int?>(scheduleState),
      'hasAttachments': serializer.toJson<bool>(hasAttachments),
      'hasReactions': serializer.toJson<bool>(hasReactions),
      'dateDeleted': serializer.toJson<int?>(dateDeleted),
      'threadOriginatorGuid': serializer.toJson<String?>(threadOriginatorGuid),
      'threadOriginatorPart': serializer.toJson<String?>(threadOriginatorPart),
      'bigEmoji': serializer.toJson<bool?>(bigEmoji),
      'hasApplePayloadData': serializer.toJson<bool>(hasApplePayloadData),
      'dateEdited': serializer.toJson<int?>(dateEdited),
      'wasDeliveredQuietly': serializer.toJson<bool>(wasDeliveredQuietly),
      'didNotifyRecipient': serializer.toJson<bool>(didNotifyRecipient),
      'isBookmarked': serializer.toJson<bool>(isBookmarked),
      'error': serializer.toJson<int>(error),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'attributedBodyJson': serializer.toJson<String?>(attributedBodyJson),
      'messageSummaryInfoJson': serializer.toJson<String?>(
        messageSummaryInfoJson,
      ),
      'payloadDataJson': serializer.toJson<String?>(payloadDataJson),
      'metadataJson': serializer.toJson<String?>(metadataJson),
    };
  }

  MessageRow copyWith({
    int? id,
    Value<int?> originalRowid = const Value.absent(),
    Value<String?> guid = const Value.absent(),
    Value<int?> chatId = const Value.absent(),
    Value<int?> handleId = const Value.absent(),
    Value<int?> handleFk = const Value.absent(),
    Value<int?> otherHandle = const Value.absent(),
    Value<String?> messageText = const Value.absent(),
    Value<String?> subject = const Value.absent(),
    Value<String?> country = const Value.absent(),
    Value<int?> dateCreated = const Value.absent(),
    Value<int?> dateRead = const Value.absent(),
    Value<int?> dateDelivered = const Value.absent(),
    bool? isDelivered,
    bool? isFromMe,
    bool? hasDdResults,
    Value<int?> datePlayed = const Value.absent(),
    bool? hasEffectPlayed,
    Value<int?> itemType = const Value.absent(),
    Value<String?> groupTitle = const Value.absent(),
    Value<int?> groupActionType = const Value.absent(),
    Value<String?> balloonBundleId = const Value.absent(),
    Value<String?> associatedMessageGuid = const Value.absent(),
    Value<int?> associatedMessagePart = const Value.absent(),
    Value<String?> associatedMessageType = const Value.absent(),
    Value<String?> associatedMessageEmoji = const Value.absent(),
    Value<String?> expressiveSendStyleId = const Value.absent(),
    Value<int?> scheduleType = const Value.absent(),
    Value<int?> scheduleState = const Value.absent(),
    bool? hasAttachments,
    bool? hasReactions,
    Value<int?> dateDeleted = const Value.absent(),
    Value<String?> threadOriginatorGuid = const Value.absent(),
    Value<String?> threadOriginatorPart = const Value.absent(),
    Value<bool?> bigEmoji = const Value.absent(),
    bool? hasApplePayloadData,
    Value<int?> dateEdited = const Value.absent(),
    bool? wasDeliveredQuietly,
    bool? didNotifyRecipient,
    bool? isBookmarked,
    int? error,
    Value<String?> errorMessage = const Value.absent(),
    Value<String?> attributedBodyJson = const Value.absent(),
    Value<String?> messageSummaryInfoJson = const Value.absent(),
    Value<String?> payloadDataJson = const Value.absent(),
    Value<String?> metadataJson = const Value.absent(),
  }) => MessageRow(
    id: id ?? this.id,
    originalRowid: originalRowid.present
        ? originalRowid.value
        : this.originalRowid,
    guid: guid.present ? guid.value : this.guid,
    chatId: chatId.present ? chatId.value : this.chatId,
    handleId: handleId.present ? handleId.value : this.handleId,
    handleFk: handleFk.present ? handleFk.value : this.handleFk,
    otherHandle: otherHandle.present ? otherHandle.value : this.otherHandle,
    messageText: messageText.present ? messageText.value : this.messageText,
    subject: subject.present ? subject.value : this.subject,
    country: country.present ? country.value : this.country,
    dateCreated: dateCreated.present ? dateCreated.value : this.dateCreated,
    dateRead: dateRead.present ? dateRead.value : this.dateRead,
    dateDelivered: dateDelivered.present
        ? dateDelivered.value
        : this.dateDelivered,
    isDelivered: isDelivered ?? this.isDelivered,
    isFromMe: isFromMe ?? this.isFromMe,
    hasDdResults: hasDdResults ?? this.hasDdResults,
    datePlayed: datePlayed.present ? datePlayed.value : this.datePlayed,
    hasEffectPlayed: hasEffectPlayed ?? this.hasEffectPlayed,
    itemType: itemType.present ? itemType.value : this.itemType,
    groupTitle: groupTitle.present ? groupTitle.value : this.groupTitle,
    groupActionType: groupActionType.present
        ? groupActionType.value
        : this.groupActionType,
    balloonBundleId: balloonBundleId.present
        ? balloonBundleId.value
        : this.balloonBundleId,
    associatedMessageGuid: associatedMessageGuid.present
        ? associatedMessageGuid.value
        : this.associatedMessageGuid,
    associatedMessagePart: associatedMessagePart.present
        ? associatedMessagePart.value
        : this.associatedMessagePart,
    associatedMessageType: associatedMessageType.present
        ? associatedMessageType.value
        : this.associatedMessageType,
    associatedMessageEmoji: associatedMessageEmoji.present
        ? associatedMessageEmoji.value
        : this.associatedMessageEmoji,
    expressiveSendStyleId: expressiveSendStyleId.present
        ? expressiveSendStyleId.value
        : this.expressiveSendStyleId,
    scheduleType: scheduleType.present ? scheduleType.value : this.scheduleType,
    scheduleState: scheduleState.present
        ? scheduleState.value
        : this.scheduleState,
    hasAttachments: hasAttachments ?? this.hasAttachments,
    hasReactions: hasReactions ?? this.hasReactions,
    dateDeleted: dateDeleted.present ? dateDeleted.value : this.dateDeleted,
    threadOriginatorGuid: threadOriginatorGuid.present
        ? threadOriginatorGuid.value
        : this.threadOriginatorGuid,
    threadOriginatorPart: threadOriginatorPart.present
        ? threadOriginatorPart.value
        : this.threadOriginatorPart,
    bigEmoji: bigEmoji.present ? bigEmoji.value : this.bigEmoji,
    hasApplePayloadData: hasApplePayloadData ?? this.hasApplePayloadData,
    dateEdited: dateEdited.present ? dateEdited.value : this.dateEdited,
    wasDeliveredQuietly: wasDeliveredQuietly ?? this.wasDeliveredQuietly,
    didNotifyRecipient: didNotifyRecipient ?? this.didNotifyRecipient,
    isBookmarked: isBookmarked ?? this.isBookmarked,
    error: error ?? this.error,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    attributedBodyJson: attributedBodyJson.present
        ? attributedBodyJson.value
        : this.attributedBodyJson,
    messageSummaryInfoJson: messageSummaryInfoJson.present
        ? messageSummaryInfoJson.value
        : this.messageSummaryInfoJson,
    payloadDataJson: payloadDataJson.present
        ? payloadDataJson.value
        : this.payloadDataJson,
    metadataJson: metadataJson.present ? metadataJson.value : this.metadataJson,
  );
  MessageRow copyWithCompanion(MessagesTableCompanion data) {
    return MessageRow(
      id: data.id.present ? data.id.value : this.id,
      originalRowid: data.originalRowid.present
          ? data.originalRowid.value
          : this.originalRowid,
      guid: data.guid.present ? data.guid.value : this.guid,
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
      handleId: data.handleId.present ? data.handleId.value : this.handleId,
      handleFk: data.handleFk.present ? data.handleFk.value : this.handleFk,
      otherHandle: data.otherHandle.present
          ? data.otherHandle.value
          : this.otherHandle,
      messageText: data.messageText.present
          ? data.messageText.value
          : this.messageText,
      subject: data.subject.present ? data.subject.value : this.subject,
      country: data.country.present ? data.country.value : this.country,
      dateCreated: data.dateCreated.present
          ? data.dateCreated.value
          : this.dateCreated,
      dateRead: data.dateRead.present ? data.dateRead.value : this.dateRead,
      dateDelivered: data.dateDelivered.present
          ? data.dateDelivered.value
          : this.dateDelivered,
      isDelivered: data.isDelivered.present
          ? data.isDelivered.value
          : this.isDelivered,
      isFromMe: data.isFromMe.present ? data.isFromMe.value : this.isFromMe,
      hasDdResults: data.hasDdResults.present
          ? data.hasDdResults.value
          : this.hasDdResults,
      datePlayed: data.datePlayed.present
          ? data.datePlayed.value
          : this.datePlayed,
      hasEffectPlayed: data.hasEffectPlayed.present
          ? data.hasEffectPlayed.value
          : this.hasEffectPlayed,
      itemType: data.itemType.present ? data.itemType.value : this.itemType,
      groupTitle: data.groupTitle.present
          ? data.groupTitle.value
          : this.groupTitle,
      groupActionType: data.groupActionType.present
          ? data.groupActionType.value
          : this.groupActionType,
      balloonBundleId: data.balloonBundleId.present
          ? data.balloonBundleId.value
          : this.balloonBundleId,
      associatedMessageGuid: data.associatedMessageGuid.present
          ? data.associatedMessageGuid.value
          : this.associatedMessageGuid,
      associatedMessagePart: data.associatedMessagePart.present
          ? data.associatedMessagePart.value
          : this.associatedMessagePart,
      associatedMessageType: data.associatedMessageType.present
          ? data.associatedMessageType.value
          : this.associatedMessageType,
      associatedMessageEmoji: data.associatedMessageEmoji.present
          ? data.associatedMessageEmoji.value
          : this.associatedMessageEmoji,
      expressiveSendStyleId: data.expressiveSendStyleId.present
          ? data.expressiveSendStyleId.value
          : this.expressiveSendStyleId,
      scheduleType: data.scheduleType.present
          ? data.scheduleType.value
          : this.scheduleType,
      scheduleState: data.scheduleState.present
          ? data.scheduleState.value
          : this.scheduleState,
      hasAttachments: data.hasAttachments.present
          ? data.hasAttachments.value
          : this.hasAttachments,
      hasReactions: data.hasReactions.present
          ? data.hasReactions.value
          : this.hasReactions,
      dateDeleted: data.dateDeleted.present
          ? data.dateDeleted.value
          : this.dateDeleted,
      threadOriginatorGuid: data.threadOriginatorGuid.present
          ? data.threadOriginatorGuid.value
          : this.threadOriginatorGuid,
      threadOriginatorPart: data.threadOriginatorPart.present
          ? data.threadOriginatorPart.value
          : this.threadOriginatorPart,
      bigEmoji: data.bigEmoji.present ? data.bigEmoji.value : this.bigEmoji,
      hasApplePayloadData: data.hasApplePayloadData.present
          ? data.hasApplePayloadData.value
          : this.hasApplePayloadData,
      dateEdited: data.dateEdited.present
          ? data.dateEdited.value
          : this.dateEdited,
      wasDeliveredQuietly: data.wasDeliveredQuietly.present
          ? data.wasDeliveredQuietly.value
          : this.wasDeliveredQuietly,
      didNotifyRecipient: data.didNotifyRecipient.present
          ? data.didNotifyRecipient.value
          : this.didNotifyRecipient,
      isBookmarked: data.isBookmarked.present
          ? data.isBookmarked.value
          : this.isBookmarked,
      error: data.error.present ? data.error.value : this.error,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      attributedBodyJson: data.attributedBodyJson.present
          ? data.attributedBodyJson.value
          : this.attributedBodyJson,
      messageSummaryInfoJson: data.messageSummaryInfoJson.present
          ? data.messageSummaryInfoJson.value
          : this.messageSummaryInfoJson,
      payloadDataJson: data.payloadDataJson.present
          ? data.payloadDataJson.value
          : this.payloadDataJson,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageRow(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('guid: $guid, ')
          ..write('chatId: $chatId, ')
          ..write('handleId: $handleId, ')
          ..write('handleFk: $handleFk, ')
          ..write('otherHandle: $otherHandle, ')
          ..write('messageText: $messageText, ')
          ..write('subject: $subject, ')
          ..write('country: $country, ')
          ..write('dateCreated: $dateCreated, ')
          ..write('dateRead: $dateRead, ')
          ..write('dateDelivered: $dateDelivered, ')
          ..write('isDelivered: $isDelivered, ')
          ..write('isFromMe: $isFromMe, ')
          ..write('hasDdResults: $hasDdResults, ')
          ..write('datePlayed: $datePlayed, ')
          ..write('hasEffectPlayed: $hasEffectPlayed, ')
          ..write('itemType: $itemType, ')
          ..write('groupTitle: $groupTitle, ')
          ..write('groupActionType: $groupActionType, ')
          ..write('balloonBundleId: $balloonBundleId, ')
          ..write('associatedMessageGuid: $associatedMessageGuid, ')
          ..write('associatedMessagePart: $associatedMessagePart, ')
          ..write('associatedMessageType: $associatedMessageType, ')
          ..write('associatedMessageEmoji: $associatedMessageEmoji, ')
          ..write('expressiveSendStyleId: $expressiveSendStyleId, ')
          ..write('scheduleType: $scheduleType, ')
          ..write('scheduleState: $scheduleState, ')
          ..write('hasAttachments: $hasAttachments, ')
          ..write('hasReactions: $hasReactions, ')
          ..write('dateDeleted: $dateDeleted, ')
          ..write('threadOriginatorGuid: $threadOriginatorGuid, ')
          ..write('threadOriginatorPart: $threadOriginatorPart, ')
          ..write('bigEmoji: $bigEmoji, ')
          ..write('hasApplePayloadData: $hasApplePayloadData, ')
          ..write('dateEdited: $dateEdited, ')
          ..write('wasDeliveredQuietly: $wasDeliveredQuietly, ')
          ..write('didNotifyRecipient: $didNotifyRecipient, ')
          ..write('isBookmarked: $isBookmarked, ')
          ..write('error: $error, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('attributedBodyJson: $attributedBodyJson, ')
          ..write('messageSummaryInfoJson: $messageSummaryInfoJson, ')
          ..write('payloadDataJson: $payloadDataJson, ')
          ..write('metadataJson: $metadataJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    originalRowid,
    guid,
    chatId,
    handleId,
    handleFk,
    otherHandle,
    messageText,
    subject,
    country,
    dateCreated,
    dateRead,
    dateDelivered,
    isDelivered,
    isFromMe,
    hasDdResults,
    datePlayed,
    hasEffectPlayed,
    itemType,
    groupTitle,
    groupActionType,
    balloonBundleId,
    associatedMessageGuid,
    associatedMessagePart,
    associatedMessageType,
    associatedMessageEmoji,
    expressiveSendStyleId,
    scheduleType,
    scheduleState,
    hasAttachments,
    hasReactions,
    dateDeleted,
    threadOriginatorGuid,
    threadOriginatorPart,
    bigEmoji,
    hasApplePayloadData,
    dateEdited,
    wasDeliveredQuietly,
    didNotifyRecipient,
    isBookmarked,
    error,
    errorMessage,
    attributedBodyJson,
    messageSummaryInfoJson,
    payloadDataJson,
    metadataJson,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageRow &&
          other.id == this.id &&
          other.originalRowid == this.originalRowid &&
          other.guid == this.guid &&
          other.chatId == this.chatId &&
          other.handleId == this.handleId &&
          other.handleFk == this.handleFk &&
          other.otherHandle == this.otherHandle &&
          other.messageText == this.messageText &&
          other.subject == this.subject &&
          other.country == this.country &&
          other.dateCreated == this.dateCreated &&
          other.dateRead == this.dateRead &&
          other.dateDelivered == this.dateDelivered &&
          other.isDelivered == this.isDelivered &&
          other.isFromMe == this.isFromMe &&
          other.hasDdResults == this.hasDdResults &&
          other.datePlayed == this.datePlayed &&
          other.hasEffectPlayed == this.hasEffectPlayed &&
          other.itemType == this.itemType &&
          other.groupTitle == this.groupTitle &&
          other.groupActionType == this.groupActionType &&
          other.balloonBundleId == this.balloonBundleId &&
          other.associatedMessageGuid == this.associatedMessageGuid &&
          other.associatedMessagePart == this.associatedMessagePart &&
          other.associatedMessageType == this.associatedMessageType &&
          other.associatedMessageEmoji == this.associatedMessageEmoji &&
          other.expressiveSendStyleId == this.expressiveSendStyleId &&
          other.scheduleType == this.scheduleType &&
          other.scheduleState == this.scheduleState &&
          other.hasAttachments == this.hasAttachments &&
          other.hasReactions == this.hasReactions &&
          other.dateDeleted == this.dateDeleted &&
          other.threadOriginatorGuid == this.threadOriginatorGuid &&
          other.threadOriginatorPart == this.threadOriginatorPart &&
          other.bigEmoji == this.bigEmoji &&
          other.hasApplePayloadData == this.hasApplePayloadData &&
          other.dateEdited == this.dateEdited &&
          other.wasDeliveredQuietly == this.wasDeliveredQuietly &&
          other.didNotifyRecipient == this.didNotifyRecipient &&
          other.isBookmarked == this.isBookmarked &&
          other.error == this.error &&
          other.errorMessage == this.errorMessage &&
          other.attributedBodyJson == this.attributedBodyJson &&
          other.messageSummaryInfoJson == this.messageSummaryInfoJson &&
          other.payloadDataJson == this.payloadDataJson &&
          other.metadataJson == this.metadataJson);
}

class MessagesTableCompanion extends UpdateCompanion<MessageRow> {
  final Value<int> id;
  final Value<int?> originalRowid;
  final Value<String?> guid;
  final Value<int?> chatId;
  final Value<int?> handleId;
  final Value<int?> handleFk;
  final Value<int?> otherHandle;
  final Value<String?> messageText;
  final Value<String?> subject;
  final Value<String?> country;
  final Value<int?> dateCreated;
  final Value<int?> dateRead;
  final Value<int?> dateDelivered;
  final Value<bool> isDelivered;
  final Value<bool> isFromMe;
  final Value<bool> hasDdResults;
  final Value<int?> datePlayed;
  final Value<bool> hasEffectPlayed;
  final Value<int?> itemType;
  final Value<String?> groupTitle;
  final Value<int?> groupActionType;
  final Value<String?> balloonBundleId;
  final Value<String?> associatedMessageGuid;
  final Value<int?> associatedMessagePart;
  final Value<String?> associatedMessageType;
  final Value<String?> associatedMessageEmoji;
  final Value<String?> expressiveSendStyleId;
  final Value<int?> scheduleType;
  final Value<int?> scheduleState;
  final Value<bool> hasAttachments;
  final Value<bool> hasReactions;
  final Value<int?> dateDeleted;
  final Value<String?> threadOriginatorGuid;
  final Value<String?> threadOriginatorPart;
  final Value<bool?> bigEmoji;
  final Value<bool> hasApplePayloadData;
  final Value<int?> dateEdited;
  final Value<bool> wasDeliveredQuietly;
  final Value<bool> didNotifyRecipient;
  final Value<bool> isBookmarked;
  final Value<int> error;
  final Value<String?> errorMessage;
  final Value<String?> attributedBodyJson;
  final Value<String?> messageSummaryInfoJson;
  final Value<String?> payloadDataJson;
  final Value<String?> metadataJson;
  const MessagesTableCompanion({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    this.guid = const Value.absent(),
    this.chatId = const Value.absent(),
    this.handleId = const Value.absent(),
    this.handleFk = const Value.absent(),
    this.otherHandle = const Value.absent(),
    this.messageText = const Value.absent(),
    this.subject = const Value.absent(),
    this.country = const Value.absent(),
    this.dateCreated = const Value.absent(),
    this.dateRead = const Value.absent(),
    this.dateDelivered = const Value.absent(),
    this.isDelivered = const Value.absent(),
    this.isFromMe = const Value.absent(),
    this.hasDdResults = const Value.absent(),
    this.datePlayed = const Value.absent(),
    this.hasEffectPlayed = const Value.absent(),
    this.itemType = const Value.absent(),
    this.groupTitle = const Value.absent(),
    this.groupActionType = const Value.absent(),
    this.balloonBundleId = const Value.absent(),
    this.associatedMessageGuid = const Value.absent(),
    this.associatedMessagePart = const Value.absent(),
    this.associatedMessageType = const Value.absent(),
    this.associatedMessageEmoji = const Value.absent(),
    this.expressiveSendStyleId = const Value.absent(),
    this.scheduleType = const Value.absent(),
    this.scheduleState = const Value.absent(),
    this.hasAttachments = const Value.absent(),
    this.hasReactions = const Value.absent(),
    this.dateDeleted = const Value.absent(),
    this.threadOriginatorGuid = const Value.absent(),
    this.threadOriginatorPart = const Value.absent(),
    this.bigEmoji = const Value.absent(),
    this.hasApplePayloadData = const Value.absent(),
    this.dateEdited = const Value.absent(),
    this.wasDeliveredQuietly = const Value.absent(),
    this.didNotifyRecipient = const Value.absent(),
    this.isBookmarked = const Value.absent(),
    this.error = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.attributedBodyJson = const Value.absent(),
    this.messageSummaryInfoJson = const Value.absent(),
    this.payloadDataJson = const Value.absent(),
    this.metadataJson = const Value.absent(),
  });
  MessagesTableCompanion.insert({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    this.guid = const Value.absent(),
    this.chatId = const Value.absent(),
    this.handleId = const Value.absent(),
    this.handleFk = const Value.absent(),
    this.otherHandle = const Value.absent(),
    this.messageText = const Value.absent(),
    this.subject = const Value.absent(),
    this.country = const Value.absent(),
    this.dateCreated = const Value.absent(),
    this.dateRead = const Value.absent(),
    this.dateDelivered = const Value.absent(),
    this.isDelivered = const Value.absent(),
    this.isFromMe = const Value.absent(),
    this.hasDdResults = const Value.absent(),
    this.datePlayed = const Value.absent(),
    this.hasEffectPlayed = const Value.absent(),
    this.itemType = const Value.absent(),
    this.groupTitle = const Value.absent(),
    this.groupActionType = const Value.absent(),
    this.balloonBundleId = const Value.absent(),
    this.associatedMessageGuid = const Value.absent(),
    this.associatedMessagePart = const Value.absent(),
    this.associatedMessageType = const Value.absent(),
    this.associatedMessageEmoji = const Value.absent(),
    this.expressiveSendStyleId = const Value.absent(),
    this.scheduleType = const Value.absent(),
    this.scheduleState = const Value.absent(),
    this.hasAttachments = const Value.absent(),
    this.hasReactions = const Value.absent(),
    this.dateDeleted = const Value.absent(),
    this.threadOriginatorGuid = const Value.absent(),
    this.threadOriginatorPart = const Value.absent(),
    this.bigEmoji = const Value.absent(),
    this.hasApplePayloadData = const Value.absent(),
    this.dateEdited = const Value.absent(),
    this.wasDeliveredQuietly = const Value.absent(),
    this.didNotifyRecipient = const Value.absent(),
    this.isBookmarked = const Value.absent(),
    this.error = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.attributedBodyJson = const Value.absent(),
    this.messageSummaryInfoJson = const Value.absent(),
    this.payloadDataJson = const Value.absent(),
    this.metadataJson = const Value.absent(),
  });
  static Insertable<MessageRow> custom({
    Expression<int>? id,
    Expression<int>? originalRowid,
    Expression<String>? guid,
    Expression<int>? chatId,
    Expression<int>? handleId,
    Expression<int>? handleFk,
    Expression<int>? otherHandle,
    Expression<String>? messageText,
    Expression<String>? subject,
    Expression<String>? country,
    Expression<int>? dateCreated,
    Expression<int>? dateRead,
    Expression<int>? dateDelivered,
    Expression<bool>? isDelivered,
    Expression<bool>? isFromMe,
    Expression<bool>? hasDdResults,
    Expression<int>? datePlayed,
    Expression<bool>? hasEffectPlayed,
    Expression<int>? itemType,
    Expression<String>? groupTitle,
    Expression<int>? groupActionType,
    Expression<String>? balloonBundleId,
    Expression<String>? associatedMessageGuid,
    Expression<int>? associatedMessagePart,
    Expression<String>? associatedMessageType,
    Expression<String>? associatedMessageEmoji,
    Expression<String>? expressiveSendStyleId,
    Expression<int>? scheduleType,
    Expression<int>? scheduleState,
    Expression<bool>? hasAttachments,
    Expression<bool>? hasReactions,
    Expression<int>? dateDeleted,
    Expression<String>? threadOriginatorGuid,
    Expression<String>? threadOriginatorPart,
    Expression<bool>? bigEmoji,
    Expression<bool>? hasApplePayloadData,
    Expression<int>? dateEdited,
    Expression<bool>? wasDeliveredQuietly,
    Expression<bool>? didNotifyRecipient,
    Expression<bool>? isBookmarked,
    Expression<int>? error,
    Expression<String>? errorMessage,
    Expression<String>? attributedBodyJson,
    Expression<String>? messageSummaryInfoJson,
    Expression<String>? payloadDataJson,
    Expression<String>? metadataJson,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (originalRowid != null) 'original_rowid': originalRowid,
      if (guid != null) 'guid': guid,
      if (chatId != null) 'chat_id': chatId,
      if (handleId != null) 'handle_id': handleId,
      if (handleFk != null) 'handle_fk': handleFk,
      if (otherHandle != null) 'other_handle': otherHandle,
      if (messageText != null) 'text': messageText,
      if (subject != null) 'subject': subject,
      if (country != null) 'country': country,
      if (dateCreated != null) 'date_created': dateCreated,
      if (dateRead != null) 'date_read': dateRead,
      if (dateDelivered != null) 'date_delivered': dateDelivered,
      if (isDelivered != null) 'is_delivered': isDelivered,
      if (isFromMe != null) 'is_from_me': isFromMe,
      if (hasDdResults != null) 'has_dd_results': hasDdResults,
      if (datePlayed != null) 'date_played': datePlayed,
      if (hasEffectPlayed != null) 'has_effect_played': hasEffectPlayed,
      if (itemType != null) 'item_type': itemType,
      if (groupTitle != null) 'group_title': groupTitle,
      if (groupActionType != null) 'group_action_type': groupActionType,
      if (balloonBundleId != null) 'balloon_bundle_id': balloonBundleId,
      if (associatedMessageGuid != null)
        'associated_message_guid': associatedMessageGuid,
      if (associatedMessagePart != null)
        'associated_message_part': associatedMessagePart,
      if (associatedMessageType != null)
        'associated_message_type': associatedMessageType,
      if (associatedMessageEmoji != null)
        'associated_message_emoji': associatedMessageEmoji,
      if (expressiveSendStyleId != null)
        'expressive_send_style_id': expressiveSendStyleId,
      if (scheduleType != null) 'schedule_type': scheduleType,
      if (scheduleState != null) 'schedule_state': scheduleState,
      if (hasAttachments != null) 'has_attachments': hasAttachments,
      if (hasReactions != null) 'has_reactions': hasReactions,
      if (dateDeleted != null) 'date_deleted': dateDeleted,
      if (threadOriginatorGuid != null)
        'thread_originator_guid': threadOriginatorGuid,
      if (threadOriginatorPart != null)
        'thread_originator_part': threadOriginatorPart,
      if (bigEmoji != null) 'big_emoji': bigEmoji,
      if (hasApplePayloadData != null)
        'has_apple_payload_data': hasApplePayloadData,
      if (dateEdited != null) 'date_edited': dateEdited,
      if (wasDeliveredQuietly != null)
        'was_delivered_quietly': wasDeliveredQuietly,
      if (didNotifyRecipient != null)
        'did_notify_recipient': didNotifyRecipient,
      if (isBookmarked != null) 'is_bookmarked': isBookmarked,
      if (error != null) 'error': error,
      if (errorMessage != null) 'error_message': errorMessage,
      if (attributedBodyJson != null)
        'attributed_body_json': attributedBodyJson,
      if (messageSummaryInfoJson != null)
        'message_summary_info_json': messageSummaryInfoJson,
      if (payloadDataJson != null) 'payload_data_json': payloadDataJson,
      if (metadataJson != null) 'metadata_json': metadataJson,
    });
  }

  MessagesTableCompanion copyWith({
    Value<int>? id,
    Value<int?>? originalRowid,
    Value<String?>? guid,
    Value<int?>? chatId,
    Value<int?>? handleId,
    Value<int?>? handleFk,
    Value<int?>? otherHandle,
    Value<String?>? messageText,
    Value<String?>? subject,
    Value<String?>? country,
    Value<int?>? dateCreated,
    Value<int?>? dateRead,
    Value<int?>? dateDelivered,
    Value<bool>? isDelivered,
    Value<bool>? isFromMe,
    Value<bool>? hasDdResults,
    Value<int?>? datePlayed,
    Value<bool>? hasEffectPlayed,
    Value<int?>? itemType,
    Value<String?>? groupTitle,
    Value<int?>? groupActionType,
    Value<String?>? balloonBundleId,
    Value<String?>? associatedMessageGuid,
    Value<int?>? associatedMessagePart,
    Value<String?>? associatedMessageType,
    Value<String?>? associatedMessageEmoji,
    Value<String?>? expressiveSendStyleId,
    Value<int?>? scheduleType,
    Value<int?>? scheduleState,
    Value<bool>? hasAttachments,
    Value<bool>? hasReactions,
    Value<int?>? dateDeleted,
    Value<String?>? threadOriginatorGuid,
    Value<String?>? threadOriginatorPart,
    Value<bool?>? bigEmoji,
    Value<bool>? hasApplePayloadData,
    Value<int?>? dateEdited,
    Value<bool>? wasDeliveredQuietly,
    Value<bool>? didNotifyRecipient,
    Value<bool>? isBookmarked,
    Value<int>? error,
    Value<String?>? errorMessage,
    Value<String?>? attributedBodyJson,
    Value<String?>? messageSummaryInfoJson,
    Value<String?>? payloadDataJson,
    Value<String?>? metadataJson,
  }) {
    return MessagesTableCompanion(
      id: id ?? this.id,
      originalRowid: originalRowid ?? this.originalRowid,
      guid: guid ?? this.guid,
      chatId: chatId ?? this.chatId,
      handleId: handleId ?? this.handleId,
      handleFk: handleFk ?? this.handleFk,
      otherHandle: otherHandle ?? this.otherHandle,
      messageText: messageText ?? this.messageText,
      subject: subject ?? this.subject,
      country: country ?? this.country,
      dateCreated: dateCreated ?? this.dateCreated,
      dateRead: dateRead ?? this.dateRead,
      dateDelivered: dateDelivered ?? this.dateDelivered,
      isDelivered: isDelivered ?? this.isDelivered,
      isFromMe: isFromMe ?? this.isFromMe,
      hasDdResults: hasDdResults ?? this.hasDdResults,
      datePlayed: datePlayed ?? this.datePlayed,
      hasEffectPlayed: hasEffectPlayed ?? this.hasEffectPlayed,
      itemType: itemType ?? this.itemType,
      groupTitle: groupTitle ?? this.groupTitle,
      groupActionType: groupActionType ?? this.groupActionType,
      balloonBundleId: balloonBundleId ?? this.balloonBundleId,
      associatedMessageGuid:
          associatedMessageGuid ?? this.associatedMessageGuid,
      associatedMessagePart:
          associatedMessagePart ?? this.associatedMessagePart,
      associatedMessageType:
          associatedMessageType ?? this.associatedMessageType,
      associatedMessageEmoji:
          associatedMessageEmoji ?? this.associatedMessageEmoji,
      expressiveSendStyleId:
          expressiveSendStyleId ?? this.expressiveSendStyleId,
      scheduleType: scheduleType ?? this.scheduleType,
      scheduleState: scheduleState ?? this.scheduleState,
      hasAttachments: hasAttachments ?? this.hasAttachments,
      hasReactions: hasReactions ?? this.hasReactions,
      dateDeleted: dateDeleted ?? this.dateDeleted,
      threadOriginatorGuid: threadOriginatorGuid ?? this.threadOriginatorGuid,
      threadOriginatorPart: threadOriginatorPart ?? this.threadOriginatorPart,
      bigEmoji: bigEmoji ?? this.bigEmoji,
      hasApplePayloadData: hasApplePayloadData ?? this.hasApplePayloadData,
      dateEdited: dateEdited ?? this.dateEdited,
      wasDeliveredQuietly: wasDeliveredQuietly ?? this.wasDeliveredQuietly,
      didNotifyRecipient: didNotifyRecipient ?? this.didNotifyRecipient,
      isBookmarked: isBookmarked ?? this.isBookmarked,
      error: error ?? this.error,
      errorMessage: errorMessage ?? this.errorMessage,
      attributedBodyJson: attributedBodyJson ?? this.attributedBodyJson,
      messageSummaryInfoJson:
          messageSummaryInfoJson ?? this.messageSummaryInfoJson,
      payloadDataJson: payloadDataJson ?? this.payloadDataJson,
      metadataJson: metadataJson ?? this.metadataJson,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (originalRowid.present) {
      map['original_rowid'] = Variable<int>(originalRowid.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (chatId.present) {
      map['chat_id'] = Variable<int>(chatId.value);
    }
    if (handleId.present) {
      map['handle_id'] = Variable<int>(handleId.value);
    }
    if (handleFk.present) {
      map['handle_fk'] = Variable<int>(handleFk.value);
    }
    if (otherHandle.present) {
      map['other_handle'] = Variable<int>(otherHandle.value);
    }
    if (messageText.present) {
      map['text'] = Variable<String>(messageText.value);
    }
    if (subject.present) {
      map['subject'] = Variable<String>(subject.value);
    }
    if (country.present) {
      map['country'] = Variable<String>(country.value);
    }
    if (dateCreated.present) {
      map['date_created'] = Variable<int>(dateCreated.value);
    }
    if (dateRead.present) {
      map['date_read'] = Variable<int>(dateRead.value);
    }
    if (dateDelivered.present) {
      map['date_delivered'] = Variable<int>(dateDelivered.value);
    }
    if (isDelivered.present) {
      map['is_delivered'] = Variable<bool>(isDelivered.value);
    }
    if (isFromMe.present) {
      map['is_from_me'] = Variable<bool>(isFromMe.value);
    }
    if (hasDdResults.present) {
      map['has_dd_results'] = Variable<bool>(hasDdResults.value);
    }
    if (datePlayed.present) {
      map['date_played'] = Variable<int>(datePlayed.value);
    }
    if (hasEffectPlayed.present) {
      map['has_effect_played'] = Variable<bool>(hasEffectPlayed.value);
    }
    if (itemType.present) {
      map['item_type'] = Variable<int>(itemType.value);
    }
    if (groupTitle.present) {
      map['group_title'] = Variable<String>(groupTitle.value);
    }
    if (groupActionType.present) {
      map['group_action_type'] = Variable<int>(groupActionType.value);
    }
    if (balloonBundleId.present) {
      map['balloon_bundle_id'] = Variable<String>(balloonBundleId.value);
    }
    if (associatedMessageGuid.present) {
      map['associated_message_guid'] = Variable<String>(
        associatedMessageGuid.value,
      );
    }
    if (associatedMessagePart.present) {
      map['associated_message_part'] = Variable<int>(
        associatedMessagePart.value,
      );
    }
    if (associatedMessageType.present) {
      map['associated_message_type'] = Variable<String>(
        associatedMessageType.value,
      );
    }
    if (associatedMessageEmoji.present) {
      map['associated_message_emoji'] = Variable<String>(
        associatedMessageEmoji.value,
      );
    }
    if (expressiveSendStyleId.present) {
      map['expressive_send_style_id'] = Variable<String>(
        expressiveSendStyleId.value,
      );
    }
    if (scheduleType.present) {
      map['schedule_type'] = Variable<int>(scheduleType.value);
    }
    if (scheduleState.present) {
      map['schedule_state'] = Variable<int>(scheduleState.value);
    }
    if (hasAttachments.present) {
      map['has_attachments'] = Variable<bool>(hasAttachments.value);
    }
    if (hasReactions.present) {
      map['has_reactions'] = Variable<bool>(hasReactions.value);
    }
    if (dateDeleted.present) {
      map['date_deleted'] = Variable<int>(dateDeleted.value);
    }
    if (threadOriginatorGuid.present) {
      map['thread_originator_guid'] = Variable<String>(
        threadOriginatorGuid.value,
      );
    }
    if (threadOriginatorPart.present) {
      map['thread_originator_part'] = Variable<String>(
        threadOriginatorPart.value,
      );
    }
    if (bigEmoji.present) {
      map['big_emoji'] = Variable<bool>(bigEmoji.value);
    }
    if (hasApplePayloadData.present) {
      map['has_apple_payload_data'] = Variable<bool>(hasApplePayloadData.value);
    }
    if (dateEdited.present) {
      map['date_edited'] = Variable<int>(dateEdited.value);
    }
    if (wasDeliveredQuietly.present) {
      map['was_delivered_quietly'] = Variable<bool>(wasDeliveredQuietly.value);
    }
    if (didNotifyRecipient.present) {
      map['did_notify_recipient'] = Variable<bool>(didNotifyRecipient.value);
    }
    if (isBookmarked.present) {
      map['is_bookmarked'] = Variable<bool>(isBookmarked.value);
    }
    if (error.present) {
      map['error'] = Variable<int>(error.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (attributedBodyJson.present) {
      map['attributed_body_json'] = Variable<String>(attributedBodyJson.value);
    }
    if (messageSummaryInfoJson.present) {
      map['message_summary_info_json'] = Variable<String>(
        messageSummaryInfoJson.value,
      );
    }
    if (payloadDataJson.present) {
      map['payload_data_json'] = Variable<String>(payloadDataJson.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesTableCompanion(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('guid: $guid, ')
          ..write('chatId: $chatId, ')
          ..write('handleId: $handleId, ')
          ..write('handleFk: $handleFk, ')
          ..write('otherHandle: $otherHandle, ')
          ..write('messageText: $messageText, ')
          ..write('subject: $subject, ')
          ..write('country: $country, ')
          ..write('dateCreated: $dateCreated, ')
          ..write('dateRead: $dateRead, ')
          ..write('dateDelivered: $dateDelivered, ')
          ..write('isDelivered: $isDelivered, ')
          ..write('isFromMe: $isFromMe, ')
          ..write('hasDdResults: $hasDdResults, ')
          ..write('datePlayed: $datePlayed, ')
          ..write('hasEffectPlayed: $hasEffectPlayed, ')
          ..write('itemType: $itemType, ')
          ..write('groupTitle: $groupTitle, ')
          ..write('groupActionType: $groupActionType, ')
          ..write('balloonBundleId: $balloonBundleId, ')
          ..write('associatedMessageGuid: $associatedMessageGuid, ')
          ..write('associatedMessagePart: $associatedMessagePart, ')
          ..write('associatedMessageType: $associatedMessageType, ')
          ..write('associatedMessageEmoji: $associatedMessageEmoji, ')
          ..write('expressiveSendStyleId: $expressiveSendStyleId, ')
          ..write('scheduleType: $scheduleType, ')
          ..write('scheduleState: $scheduleState, ')
          ..write('hasAttachments: $hasAttachments, ')
          ..write('hasReactions: $hasReactions, ')
          ..write('dateDeleted: $dateDeleted, ')
          ..write('threadOriginatorGuid: $threadOriginatorGuid, ')
          ..write('threadOriginatorPart: $threadOriginatorPart, ')
          ..write('bigEmoji: $bigEmoji, ')
          ..write('hasApplePayloadData: $hasApplePayloadData, ')
          ..write('dateEdited: $dateEdited, ')
          ..write('wasDeliveredQuietly: $wasDeliveredQuietly, ')
          ..write('didNotifyRecipient: $didNotifyRecipient, ')
          ..write('isBookmarked: $isBookmarked, ')
          ..write('error: $error, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('attributedBodyJson: $attributedBodyJson, ')
          ..write('messageSummaryInfoJson: $messageSummaryInfoJson, ')
          ..write('payloadDataJson: $payloadDataJson, ')
          ..write('metadataJson: $metadataJson')
          ..write(')'))
        .toString();
  }
}

class $AttachmentsTableTable extends AttachmentsTable
    with TableInfo<$AttachmentsTableTable, AttachmentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AttachmentsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _originalRowidMeta = const VerificationMeta(
    'originalRowid',
  );
  @override
  late final GeneratedColumn<int> originalRowid = GeneratedColumn<int>(
    'original_rowid',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<int> messageId = GeneratedColumn<int>(
    'message_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES messages (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _utiMeta = const VerificationMeta('uti');
  @override
  late final GeneratedColumn<String> uti = GeneratedColumn<String>(
    'uti',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isOutgoingMeta = const VerificationMeta(
    'isOutgoing',
  );
  @override
  late final GeneratedColumn<bool> isOutgoing = GeneratedColumn<bool>(
    'is_outgoing',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_outgoing" IN (0, 1))',
    ),
  );
  static const VerificationMeta _transferNameMeta = const VerificationMeta(
    'transferName',
  );
  @override
  late final GeneratedColumn<String> transferName = GeneratedColumn<String>(
    'transfer_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalBytesMeta = const VerificationMeta(
    'totalBytes',
  );
  @override
  late final GeneratedColumn<int> totalBytes = GeneratedColumn<int>(
    'total_bytes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _heightMeta = const VerificationMeta('height');
  @override
  late final GeneratedColumn<int> height = GeneratedColumn<int>(
    'height',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _widthMeta = const VerificationMeta('width');
  @override
  late final GeneratedColumn<int> width = GeneratedColumn<int>(
    'width',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _webUrlMeta = const VerificationMeta('webUrl');
  @override
  late final GeneratedColumn<String> webUrl = GeneratedColumn<String>(
    'web_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hasLivePhotoMeta = const VerificationMeta(
    'hasLivePhoto',
  );
  @override
  late final GeneratedColumn<bool> hasLivePhoto = GeneratedColumn<bool>(
    'has_live_photo',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_live_photo" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isDownloadedMeta = const VerificationMeta(
    'isDownloaded',
  );
  @override
  late final GeneratedColumn<bool> isDownloaded = GeneratedColumn<bool>(
    'is_downloaded',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_downloaded" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _exifJsonMeta = const VerificationMeta(
    'exifJson',
  );
  @override
  late final GeneratedColumn<String> exifJson = GeneratedColumn<String>(
    'exif_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stickerPlacementJsonMeta =
      const VerificationMeta('stickerPlacementJson');
  @override
  late final GeneratedColumn<String> stickerPlacementJson =
      GeneratedColumn<String>(
        'sticker_placement_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    originalRowid,
    guid,
    messageId,
    uti,
    mimeType,
    isOutgoing,
    transferName,
    totalBytes,
    height,
    width,
    webUrl,
    hasLivePhoto,
    isDownloaded,
    metadataJson,
    exifJson,
    stickerPlacementJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'attachments';
  @override
  VerificationContext validateIntegrity(
    Insertable<AttachmentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('original_rowid')) {
      context.handle(
        _originalRowidMeta,
        originalRowid.isAcceptableOrUnknown(
          data['original_rowid']!,
          _originalRowidMeta,
        ),
      );
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    }
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    }
    if (data.containsKey('uti')) {
      context.handle(
        _utiMeta,
        uti.isAcceptableOrUnknown(data['uti']!, _utiMeta),
      );
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    }
    if (data.containsKey('is_outgoing')) {
      context.handle(
        _isOutgoingMeta,
        isOutgoing.isAcceptableOrUnknown(data['is_outgoing']!, _isOutgoingMeta),
      );
    }
    if (data.containsKey('transfer_name')) {
      context.handle(
        _transferNameMeta,
        transferName.isAcceptableOrUnknown(
          data['transfer_name']!,
          _transferNameMeta,
        ),
      );
    }
    if (data.containsKey('total_bytes')) {
      context.handle(
        _totalBytesMeta,
        totalBytes.isAcceptableOrUnknown(data['total_bytes']!, _totalBytesMeta),
      );
    }
    if (data.containsKey('height')) {
      context.handle(
        _heightMeta,
        height.isAcceptableOrUnknown(data['height']!, _heightMeta),
      );
    }
    if (data.containsKey('width')) {
      context.handle(
        _widthMeta,
        width.isAcceptableOrUnknown(data['width']!, _widthMeta),
      );
    }
    if (data.containsKey('web_url')) {
      context.handle(
        _webUrlMeta,
        webUrl.isAcceptableOrUnknown(data['web_url']!, _webUrlMeta),
      );
    }
    if (data.containsKey('has_live_photo')) {
      context.handle(
        _hasLivePhotoMeta,
        hasLivePhoto.isAcceptableOrUnknown(
          data['has_live_photo']!,
          _hasLivePhotoMeta,
        ),
      );
    }
    if (data.containsKey('is_downloaded')) {
      context.handle(
        _isDownloadedMeta,
        isDownloaded.isAcceptableOrUnknown(
          data['is_downloaded']!,
          _isDownloadedMeta,
        ),
      );
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    }
    if (data.containsKey('exif_json')) {
      context.handle(
        _exifJsonMeta,
        exifJson.isAcceptableOrUnknown(data['exif_json']!, _exifJsonMeta),
      );
    }
    if (data.containsKey('sticker_placement_json')) {
      context.handle(
        _stickerPlacementJsonMeta,
        stickerPlacementJson.isAcceptableOrUnknown(
          data['sticker_placement_json']!,
          _stickerPlacementJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AttachmentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AttachmentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      originalRowid: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_rowid'],
      ),
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      ),
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}message_id'],
      ),
      uti: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uti'],
      ),
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      ),
      isOutgoing: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_outgoing'],
      ),
      transferName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}transfer_name'],
      ),
      totalBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_bytes'],
      ),
      height: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}height'],
      ),
      width: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}width'],
      ),
      webUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}web_url'],
      ),
      hasLivePhoto: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_live_photo'],
      )!,
      isDownloaded: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_downloaded'],
      )!,
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      ),
      exifJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exif_json'],
      ),
      stickerPlacementJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sticker_placement_json'],
      ),
    );
  }

  @override
  $AttachmentsTableTable createAlias(String alias) {
    return $AttachmentsTableTable(attachedDatabase, alias);
  }
}

class AttachmentRow extends DataClass implements Insertable<AttachmentRow> {
  final int id;
  final int? originalRowid;
  final String? guid;
  final int? messageId;
  final String? uti;
  final String? mimeType;
  final bool? isOutgoing;
  final String? transferName;
  final int? totalBytes;
  final int? height;
  final int? width;
  final String? webUrl;
  final bool hasLivePhoto;
  final bool isDownloaded;
  final String? metadataJson;
  final String? exifJson;
  final String? stickerPlacementJson;
  const AttachmentRow({
    required this.id,
    this.originalRowid,
    this.guid,
    this.messageId,
    this.uti,
    this.mimeType,
    this.isOutgoing,
    this.transferName,
    this.totalBytes,
    this.height,
    this.width,
    this.webUrl,
    required this.hasLivePhoto,
    required this.isDownloaded,
    this.metadataJson,
    this.exifJson,
    this.stickerPlacementJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || originalRowid != null) {
      map['original_rowid'] = Variable<int>(originalRowid);
    }
    if (!nullToAbsent || guid != null) {
      map['guid'] = Variable<String>(guid);
    }
    if (!nullToAbsent || messageId != null) {
      map['message_id'] = Variable<int>(messageId);
    }
    if (!nullToAbsent || uti != null) {
      map['uti'] = Variable<String>(uti);
    }
    if (!nullToAbsent || mimeType != null) {
      map['mime_type'] = Variable<String>(mimeType);
    }
    if (!nullToAbsent || isOutgoing != null) {
      map['is_outgoing'] = Variable<bool>(isOutgoing);
    }
    if (!nullToAbsent || transferName != null) {
      map['transfer_name'] = Variable<String>(transferName);
    }
    if (!nullToAbsent || totalBytes != null) {
      map['total_bytes'] = Variable<int>(totalBytes);
    }
    if (!nullToAbsent || height != null) {
      map['height'] = Variable<int>(height);
    }
    if (!nullToAbsent || width != null) {
      map['width'] = Variable<int>(width);
    }
    if (!nullToAbsent || webUrl != null) {
      map['web_url'] = Variable<String>(webUrl);
    }
    map['has_live_photo'] = Variable<bool>(hasLivePhoto);
    map['is_downloaded'] = Variable<bool>(isDownloaded);
    if (!nullToAbsent || metadataJson != null) {
      map['metadata_json'] = Variable<String>(metadataJson);
    }
    if (!nullToAbsent || exifJson != null) {
      map['exif_json'] = Variable<String>(exifJson);
    }
    if (!nullToAbsent || stickerPlacementJson != null) {
      map['sticker_placement_json'] = Variable<String>(stickerPlacementJson);
    }
    return map;
  }

  AttachmentsTableCompanion toCompanion(bool nullToAbsent) {
    return AttachmentsTableCompanion(
      id: Value(id),
      originalRowid: originalRowid == null && nullToAbsent
          ? const Value.absent()
          : Value(originalRowid),
      guid: guid == null && nullToAbsent ? const Value.absent() : Value(guid),
      messageId: messageId == null && nullToAbsent
          ? const Value.absent()
          : Value(messageId),
      uti: uti == null && nullToAbsent ? const Value.absent() : Value(uti),
      mimeType: mimeType == null && nullToAbsent
          ? const Value.absent()
          : Value(mimeType),
      isOutgoing: isOutgoing == null && nullToAbsent
          ? const Value.absent()
          : Value(isOutgoing),
      transferName: transferName == null && nullToAbsent
          ? const Value.absent()
          : Value(transferName),
      totalBytes: totalBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(totalBytes),
      height: height == null && nullToAbsent
          ? const Value.absent()
          : Value(height),
      width: width == null && nullToAbsent
          ? const Value.absent()
          : Value(width),
      webUrl: webUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(webUrl),
      hasLivePhoto: Value(hasLivePhoto),
      isDownloaded: Value(isDownloaded),
      metadataJson: metadataJson == null && nullToAbsent
          ? const Value.absent()
          : Value(metadataJson),
      exifJson: exifJson == null && nullToAbsent
          ? const Value.absent()
          : Value(exifJson),
      stickerPlacementJson: stickerPlacementJson == null && nullToAbsent
          ? const Value.absent()
          : Value(stickerPlacementJson),
    );
  }

  factory AttachmentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AttachmentRow(
      id: serializer.fromJson<int>(json['id']),
      originalRowid: serializer.fromJson<int?>(json['originalRowid']),
      guid: serializer.fromJson<String?>(json['guid']),
      messageId: serializer.fromJson<int?>(json['messageId']),
      uti: serializer.fromJson<String?>(json['uti']),
      mimeType: serializer.fromJson<String?>(json['mimeType']),
      isOutgoing: serializer.fromJson<bool?>(json['isOutgoing']),
      transferName: serializer.fromJson<String?>(json['transferName']),
      totalBytes: serializer.fromJson<int?>(json['totalBytes']),
      height: serializer.fromJson<int?>(json['height']),
      width: serializer.fromJson<int?>(json['width']),
      webUrl: serializer.fromJson<String?>(json['webUrl']),
      hasLivePhoto: serializer.fromJson<bool>(json['hasLivePhoto']),
      isDownloaded: serializer.fromJson<bool>(json['isDownloaded']),
      metadataJson: serializer.fromJson<String?>(json['metadataJson']),
      exifJson: serializer.fromJson<String?>(json['exifJson']),
      stickerPlacementJson: serializer.fromJson<String?>(
        json['stickerPlacementJson'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'originalRowid': serializer.toJson<int?>(originalRowid),
      'guid': serializer.toJson<String?>(guid),
      'messageId': serializer.toJson<int?>(messageId),
      'uti': serializer.toJson<String?>(uti),
      'mimeType': serializer.toJson<String?>(mimeType),
      'isOutgoing': serializer.toJson<bool?>(isOutgoing),
      'transferName': serializer.toJson<String?>(transferName),
      'totalBytes': serializer.toJson<int?>(totalBytes),
      'height': serializer.toJson<int?>(height),
      'width': serializer.toJson<int?>(width),
      'webUrl': serializer.toJson<String?>(webUrl),
      'hasLivePhoto': serializer.toJson<bool>(hasLivePhoto),
      'isDownloaded': serializer.toJson<bool>(isDownloaded),
      'metadataJson': serializer.toJson<String?>(metadataJson),
      'exifJson': serializer.toJson<String?>(exifJson),
      'stickerPlacementJson': serializer.toJson<String?>(stickerPlacementJson),
    };
  }

  AttachmentRow copyWith({
    int? id,
    Value<int?> originalRowid = const Value.absent(),
    Value<String?> guid = const Value.absent(),
    Value<int?> messageId = const Value.absent(),
    Value<String?> uti = const Value.absent(),
    Value<String?> mimeType = const Value.absent(),
    Value<bool?> isOutgoing = const Value.absent(),
    Value<String?> transferName = const Value.absent(),
    Value<int?> totalBytes = const Value.absent(),
    Value<int?> height = const Value.absent(),
    Value<int?> width = const Value.absent(),
    Value<String?> webUrl = const Value.absent(),
    bool? hasLivePhoto,
    bool? isDownloaded,
    Value<String?> metadataJson = const Value.absent(),
    Value<String?> exifJson = const Value.absent(),
    Value<String?> stickerPlacementJson = const Value.absent(),
  }) => AttachmentRow(
    id: id ?? this.id,
    originalRowid: originalRowid.present
        ? originalRowid.value
        : this.originalRowid,
    guid: guid.present ? guid.value : this.guid,
    messageId: messageId.present ? messageId.value : this.messageId,
    uti: uti.present ? uti.value : this.uti,
    mimeType: mimeType.present ? mimeType.value : this.mimeType,
    isOutgoing: isOutgoing.present ? isOutgoing.value : this.isOutgoing,
    transferName: transferName.present ? transferName.value : this.transferName,
    totalBytes: totalBytes.present ? totalBytes.value : this.totalBytes,
    height: height.present ? height.value : this.height,
    width: width.present ? width.value : this.width,
    webUrl: webUrl.present ? webUrl.value : this.webUrl,
    hasLivePhoto: hasLivePhoto ?? this.hasLivePhoto,
    isDownloaded: isDownloaded ?? this.isDownloaded,
    metadataJson: metadataJson.present ? metadataJson.value : this.metadataJson,
    exifJson: exifJson.present ? exifJson.value : this.exifJson,
    stickerPlacementJson: stickerPlacementJson.present
        ? stickerPlacementJson.value
        : this.stickerPlacementJson,
  );
  AttachmentRow copyWithCompanion(AttachmentsTableCompanion data) {
    return AttachmentRow(
      id: data.id.present ? data.id.value : this.id,
      originalRowid: data.originalRowid.present
          ? data.originalRowid.value
          : this.originalRowid,
      guid: data.guid.present ? data.guid.value : this.guid,
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      uti: data.uti.present ? data.uti.value : this.uti,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      isOutgoing: data.isOutgoing.present
          ? data.isOutgoing.value
          : this.isOutgoing,
      transferName: data.transferName.present
          ? data.transferName.value
          : this.transferName,
      totalBytes: data.totalBytes.present
          ? data.totalBytes.value
          : this.totalBytes,
      height: data.height.present ? data.height.value : this.height,
      width: data.width.present ? data.width.value : this.width,
      webUrl: data.webUrl.present ? data.webUrl.value : this.webUrl,
      hasLivePhoto: data.hasLivePhoto.present
          ? data.hasLivePhoto.value
          : this.hasLivePhoto,
      isDownloaded: data.isDownloaded.present
          ? data.isDownloaded.value
          : this.isDownloaded,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
      exifJson: data.exifJson.present ? data.exifJson.value : this.exifJson,
      stickerPlacementJson: data.stickerPlacementJson.present
          ? data.stickerPlacementJson.value
          : this.stickerPlacementJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentRow(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('guid: $guid, ')
          ..write('messageId: $messageId, ')
          ..write('uti: $uti, ')
          ..write('mimeType: $mimeType, ')
          ..write('isOutgoing: $isOutgoing, ')
          ..write('transferName: $transferName, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('height: $height, ')
          ..write('width: $width, ')
          ..write('webUrl: $webUrl, ')
          ..write('hasLivePhoto: $hasLivePhoto, ')
          ..write('isDownloaded: $isDownloaded, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('exifJson: $exifJson, ')
          ..write('stickerPlacementJson: $stickerPlacementJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    originalRowid,
    guid,
    messageId,
    uti,
    mimeType,
    isOutgoing,
    transferName,
    totalBytes,
    height,
    width,
    webUrl,
    hasLivePhoto,
    isDownloaded,
    metadataJson,
    exifJson,
    stickerPlacementJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AttachmentRow &&
          other.id == this.id &&
          other.originalRowid == this.originalRowid &&
          other.guid == this.guid &&
          other.messageId == this.messageId &&
          other.uti == this.uti &&
          other.mimeType == this.mimeType &&
          other.isOutgoing == this.isOutgoing &&
          other.transferName == this.transferName &&
          other.totalBytes == this.totalBytes &&
          other.height == this.height &&
          other.width == this.width &&
          other.webUrl == this.webUrl &&
          other.hasLivePhoto == this.hasLivePhoto &&
          other.isDownloaded == this.isDownloaded &&
          other.metadataJson == this.metadataJson &&
          other.exifJson == this.exifJson &&
          other.stickerPlacementJson == this.stickerPlacementJson);
}

class AttachmentsTableCompanion extends UpdateCompanion<AttachmentRow> {
  final Value<int> id;
  final Value<int?> originalRowid;
  final Value<String?> guid;
  final Value<int?> messageId;
  final Value<String?> uti;
  final Value<String?> mimeType;
  final Value<bool?> isOutgoing;
  final Value<String?> transferName;
  final Value<int?> totalBytes;
  final Value<int?> height;
  final Value<int?> width;
  final Value<String?> webUrl;
  final Value<bool> hasLivePhoto;
  final Value<bool> isDownloaded;
  final Value<String?> metadataJson;
  final Value<String?> exifJson;
  final Value<String?> stickerPlacementJson;
  const AttachmentsTableCompanion({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    this.guid = const Value.absent(),
    this.messageId = const Value.absent(),
    this.uti = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.isOutgoing = const Value.absent(),
    this.transferName = const Value.absent(),
    this.totalBytes = const Value.absent(),
    this.height = const Value.absent(),
    this.width = const Value.absent(),
    this.webUrl = const Value.absent(),
    this.hasLivePhoto = const Value.absent(),
    this.isDownloaded = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.exifJson = const Value.absent(),
    this.stickerPlacementJson = const Value.absent(),
  });
  AttachmentsTableCompanion.insert({
    this.id = const Value.absent(),
    this.originalRowid = const Value.absent(),
    this.guid = const Value.absent(),
    this.messageId = const Value.absent(),
    this.uti = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.isOutgoing = const Value.absent(),
    this.transferName = const Value.absent(),
    this.totalBytes = const Value.absent(),
    this.height = const Value.absent(),
    this.width = const Value.absent(),
    this.webUrl = const Value.absent(),
    this.hasLivePhoto = const Value.absent(),
    this.isDownloaded = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.exifJson = const Value.absent(),
    this.stickerPlacementJson = const Value.absent(),
  });
  static Insertable<AttachmentRow> custom({
    Expression<int>? id,
    Expression<int>? originalRowid,
    Expression<String>? guid,
    Expression<int>? messageId,
    Expression<String>? uti,
    Expression<String>? mimeType,
    Expression<bool>? isOutgoing,
    Expression<String>? transferName,
    Expression<int>? totalBytes,
    Expression<int>? height,
    Expression<int>? width,
    Expression<String>? webUrl,
    Expression<bool>? hasLivePhoto,
    Expression<bool>? isDownloaded,
    Expression<String>? metadataJson,
    Expression<String>? exifJson,
    Expression<String>? stickerPlacementJson,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (originalRowid != null) 'original_rowid': originalRowid,
      if (guid != null) 'guid': guid,
      if (messageId != null) 'message_id': messageId,
      if (uti != null) 'uti': uti,
      if (mimeType != null) 'mime_type': mimeType,
      if (isOutgoing != null) 'is_outgoing': isOutgoing,
      if (transferName != null) 'transfer_name': transferName,
      if (totalBytes != null) 'total_bytes': totalBytes,
      if (height != null) 'height': height,
      if (width != null) 'width': width,
      if (webUrl != null) 'web_url': webUrl,
      if (hasLivePhoto != null) 'has_live_photo': hasLivePhoto,
      if (isDownloaded != null) 'is_downloaded': isDownloaded,
      if (metadataJson != null) 'metadata_json': metadataJson,
      if (exifJson != null) 'exif_json': exifJson,
      if (stickerPlacementJson != null)
        'sticker_placement_json': stickerPlacementJson,
    });
  }

  AttachmentsTableCompanion copyWith({
    Value<int>? id,
    Value<int?>? originalRowid,
    Value<String?>? guid,
    Value<int?>? messageId,
    Value<String?>? uti,
    Value<String?>? mimeType,
    Value<bool?>? isOutgoing,
    Value<String?>? transferName,
    Value<int?>? totalBytes,
    Value<int?>? height,
    Value<int?>? width,
    Value<String?>? webUrl,
    Value<bool>? hasLivePhoto,
    Value<bool>? isDownloaded,
    Value<String?>? metadataJson,
    Value<String?>? exifJson,
    Value<String?>? stickerPlacementJson,
  }) {
    return AttachmentsTableCompanion(
      id: id ?? this.id,
      originalRowid: originalRowid ?? this.originalRowid,
      guid: guid ?? this.guid,
      messageId: messageId ?? this.messageId,
      uti: uti ?? this.uti,
      mimeType: mimeType ?? this.mimeType,
      isOutgoing: isOutgoing ?? this.isOutgoing,
      transferName: transferName ?? this.transferName,
      totalBytes: totalBytes ?? this.totalBytes,
      height: height ?? this.height,
      width: width ?? this.width,
      webUrl: webUrl ?? this.webUrl,
      hasLivePhoto: hasLivePhoto ?? this.hasLivePhoto,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      metadataJson: metadataJson ?? this.metadataJson,
      exifJson: exifJson ?? this.exifJson,
      stickerPlacementJson: stickerPlacementJson ?? this.stickerPlacementJson,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (originalRowid.present) {
      map['original_rowid'] = Variable<int>(originalRowid.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (messageId.present) {
      map['message_id'] = Variable<int>(messageId.value);
    }
    if (uti.present) {
      map['uti'] = Variable<String>(uti.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (isOutgoing.present) {
      map['is_outgoing'] = Variable<bool>(isOutgoing.value);
    }
    if (transferName.present) {
      map['transfer_name'] = Variable<String>(transferName.value);
    }
    if (totalBytes.present) {
      map['total_bytes'] = Variable<int>(totalBytes.value);
    }
    if (height.present) {
      map['height'] = Variable<int>(height.value);
    }
    if (width.present) {
      map['width'] = Variable<int>(width.value);
    }
    if (webUrl.present) {
      map['web_url'] = Variable<String>(webUrl.value);
    }
    if (hasLivePhoto.present) {
      map['has_live_photo'] = Variable<bool>(hasLivePhoto.value);
    }
    if (isDownloaded.present) {
      map['is_downloaded'] = Variable<bool>(isDownloaded.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    if (exifJson.present) {
      map['exif_json'] = Variable<String>(exifJson.value);
    }
    if (stickerPlacementJson.present) {
      map['sticker_placement_json'] = Variable<String>(
        stickerPlacementJson.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentsTableCompanion(')
          ..write('id: $id, ')
          ..write('originalRowid: $originalRowid, ')
          ..write('guid: $guid, ')
          ..write('messageId: $messageId, ')
          ..write('uti: $uti, ')
          ..write('mimeType: $mimeType, ')
          ..write('isOutgoing: $isOutgoing, ')
          ..write('transferName: $transferName, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('height: $height, ')
          ..write('width: $width, ')
          ..write('webUrl: $webUrl, ')
          ..write('hasLivePhoto: $hasLivePhoto, ')
          ..write('isDownloaded: $isDownloaded, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('exifJson: $exifJson, ')
          ..write('stickerPlacementJson: $stickerPlacementJson')
          ..write(')'))
        .toString();
  }
}

class $ContactsV2TableTable extends ContactsV2Table
    with TableInfo<$ContactsV2TableTable, ContactV2Row> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ContactsV2TableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nativeContactIdMeta = const VerificationMeta(
    'nativeContactId',
  );
  @override
  late final GeneratedColumn<String> nativeContactId = GeneratedColumn<String>(
    'native_contact_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _avatarPathMeta = const VerificationMeta(
    'avatarPath',
  );
  @override
  late final GeneratedColumn<String> avatarPath = GeneratedColumn<String>(
    'avatar_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addressesJsonMeta = const VerificationMeta(
    'addressesJson',
  );
  @override
  late final GeneratedColumn<String> addressesJson = GeneratedColumn<String>(
    'addresses_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _isNativeMeta = const VerificationMeta(
    'isNative',
  );
  @override
  late final GeneratedColumn<bool> isNative = GeneratedColumn<bool>(
    'is_native',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_native" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _nicknameMeta = const VerificationMeta(
    'nickname',
  );
  @override
  late final GeneratedColumn<String> nickname = GeneratedColumn<String>(
    'nickname',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _firstNameMeta = const VerificationMeta(
    'firstName',
  );
  @override
  late final GeneratedColumn<String> firstName = GeneratedColumn<String>(
    'first_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastNameMeta = const VerificationMeta(
    'lastName',
  );
  @override
  late final GeneratedColumn<String> lastName = GeneratedColumn<String>(
    'last_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _middleNameMeta = const VerificationMeta(
    'middleName',
  );
  @override
  late final GeneratedColumn<String> middleName = GeneratedColumn<String>(
    'middle_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _namePrefixMeta = const VerificationMeta(
    'namePrefix',
  );
  @override
  late final GeneratedColumn<String> namePrefix = GeneratedColumn<String>(
    'name_prefix',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameSuffixMeta = const VerificationMeta(
    'nameSuffix',
  );
  @override
  late final GeneratedColumn<String> nameSuffix = GeneratedColumn<String>(
    'name_suffix',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _companyMeta = const VerificationMeta(
    'company',
  );
  @override
  late final GeneratedColumn<String> company = GeneratedColumn<String>(
    'company',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _phoneNumbersJsonMeta = const VerificationMeta(
    'phoneNumbersJson',
  );
  @override
  late final GeneratedColumn<String> phoneNumbersJson = GeneratedColumn<String>(
    'phone_numbers_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _emailAddressesJsonMeta =
      const VerificationMeta('emailAddressesJson');
  @override
  late final GeneratedColumn<String> emailAddressesJson =
      GeneratedColumn<String>(
        'email_addresses_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    nativeContactId,
    displayName,
    avatarPath,
    addressesJson,
    isNative,
    nickname,
    firstName,
    lastName,
    middleName,
    namePrefix,
    nameSuffix,
    company,
    phoneNumbersJson,
    emailAddressesJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'contacts_v2';
  @override
  VerificationContext validateIntegrity(
    Insertable<ContactV2Row> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('native_contact_id')) {
      context.handle(
        _nativeContactIdMeta,
        nativeContactId.isAcceptableOrUnknown(
          data['native_contact_id']!,
          _nativeContactIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_nativeContactIdMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('avatar_path')) {
      context.handle(
        _avatarPathMeta,
        avatarPath.isAcceptableOrUnknown(data['avatar_path']!, _avatarPathMeta),
      );
    }
    if (data.containsKey('addresses_json')) {
      context.handle(
        _addressesJsonMeta,
        addressesJson.isAcceptableOrUnknown(
          data['addresses_json']!,
          _addressesJsonMeta,
        ),
      );
    }
    if (data.containsKey('is_native')) {
      context.handle(
        _isNativeMeta,
        isNative.isAcceptableOrUnknown(data['is_native']!, _isNativeMeta),
      );
    }
    if (data.containsKey('nickname')) {
      context.handle(
        _nicknameMeta,
        nickname.isAcceptableOrUnknown(data['nickname']!, _nicknameMeta),
      );
    }
    if (data.containsKey('first_name')) {
      context.handle(
        _firstNameMeta,
        firstName.isAcceptableOrUnknown(data['first_name']!, _firstNameMeta),
      );
    }
    if (data.containsKey('last_name')) {
      context.handle(
        _lastNameMeta,
        lastName.isAcceptableOrUnknown(data['last_name']!, _lastNameMeta),
      );
    }
    if (data.containsKey('middle_name')) {
      context.handle(
        _middleNameMeta,
        middleName.isAcceptableOrUnknown(data['middle_name']!, _middleNameMeta),
      );
    }
    if (data.containsKey('name_prefix')) {
      context.handle(
        _namePrefixMeta,
        namePrefix.isAcceptableOrUnknown(data['name_prefix']!, _namePrefixMeta),
      );
    }
    if (data.containsKey('name_suffix')) {
      context.handle(
        _nameSuffixMeta,
        nameSuffix.isAcceptableOrUnknown(data['name_suffix']!, _nameSuffixMeta),
      );
    }
    if (data.containsKey('company')) {
      context.handle(
        _companyMeta,
        company.isAcceptableOrUnknown(data['company']!, _companyMeta),
      );
    }
    if (data.containsKey('phone_numbers_json')) {
      context.handle(
        _phoneNumbersJsonMeta,
        phoneNumbersJson.isAcceptableOrUnknown(
          data['phone_numbers_json']!,
          _phoneNumbersJsonMeta,
        ),
      );
    }
    if (data.containsKey('email_addresses_json')) {
      context.handle(
        _emailAddressesJsonMeta,
        emailAddressesJson.isAcceptableOrUnknown(
          data['email_addresses_json']!,
          _emailAddressesJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ContactV2Row map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ContactV2Row(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      nativeContactId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}native_contact_id'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      avatarPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}avatar_path'],
      ),
      addressesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}addresses_json'],
      )!,
      isNative: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_native'],
      )!,
      nickname: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}nickname'],
      ),
      firstName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}first_name'],
      ),
      lastName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_name'],
      ),
      middleName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}middle_name'],
      ),
      namePrefix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_prefix'],
      ),
      nameSuffix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_suffix'],
      ),
      company: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}company'],
      ),
      phoneNumbersJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone_numbers_json'],
      ),
      emailAddressesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}email_addresses_json'],
      ),
    );
  }

  @override
  $ContactsV2TableTable createAlias(String alias) {
    return $ContactsV2TableTable(attachedDatabase, alias);
  }
}

class ContactV2Row extends DataClass implements Insertable<ContactV2Row> {
  final int id;
  final String nativeContactId;
  final String displayName;
  final String? avatarPath;
  final String addressesJson;
  final bool isNative;
  final String? nickname;
  final String? firstName;
  final String? lastName;
  final String? middleName;
  final String? namePrefix;
  final String? nameSuffix;
  final String? company;
  final String? phoneNumbersJson;
  final String? emailAddressesJson;
  const ContactV2Row({
    required this.id,
    required this.nativeContactId,
    required this.displayName,
    this.avatarPath,
    required this.addressesJson,
    required this.isNative,
    this.nickname,
    this.firstName,
    this.lastName,
    this.middleName,
    this.namePrefix,
    this.nameSuffix,
    this.company,
    this.phoneNumbersJson,
    this.emailAddressesJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['native_contact_id'] = Variable<String>(nativeContactId);
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || avatarPath != null) {
      map['avatar_path'] = Variable<String>(avatarPath);
    }
    map['addresses_json'] = Variable<String>(addressesJson);
    map['is_native'] = Variable<bool>(isNative);
    if (!nullToAbsent || nickname != null) {
      map['nickname'] = Variable<String>(nickname);
    }
    if (!nullToAbsent || firstName != null) {
      map['first_name'] = Variable<String>(firstName);
    }
    if (!nullToAbsent || lastName != null) {
      map['last_name'] = Variable<String>(lastName);
    }
    if (!nullToAbsent || middleName != null) {
      map['middle_name'] = Variable<String>(middleName);
    }
    if (!nullToAbsent || namePrefix != null) {
      map['name_prefix'] = Variable<String>(namePrefix);
    }
    if (!nullToAbsent || nameSuffix != null) {
      map['name_suffix'] = Variable<String>(nameSuffix);
    }
    if (!nullToAbsent || company != null) {
      map['company'] = Variable<String>(company);
    }
    if (!nullToAbsent || phoneNumbersJson != null) {
      map['phone_numbers_json'] = Variable<String>(phoneNumbersJson);
    }
    if (!nullToAbsent || emailAddressesJson != null) {
      map['email_addresses_json'] = Variable<String>(emailAddressesJson);
    }
    return map;
  }

  ContactsV2TableCompanion toCompanion(bool nullToAbsent) {
    return ContactsV2TableCompanion(
      id: Value(id),
      nativeContactId: Value(nativeContactId),
      displayName: Value(displayName),
      avatarPath: avatarPath == null && nullToAbsent
          ? const Value.absent()
          : Value(avatarPath),
      addressesJson: Value(addressesJson),
      isNative: Value(isNative),
      nickname: nickname == null && nullToAbsent
          ? const Value.absent()
          : Value(nickname),
      firstName: firstName == null && nullToAbsent
          ? const Value.absent()
          : Value(firstName),
      lastName: lastName == null && nullToAbsent
          ? const Value.absent()
          : Value(lastName),
      middleName: middleName == null && nullToAbsent
          ? const Value.absent()
          : Value(middleName),
      namePrefix: namePrefix == null && nullToAbsent
          ? const Value.absent()
          : Value(namePrefix),
      nameSuffix: nameSuffix == null && nullToAbsent
          ? const Value.absent()
          : Value(nameSuffix),
      company: company == null && nullToAbsent
          ? const Value.absent()
          : Value(company),
      phoneNumbersJson: phoneNumbersJson == null && nullToAbsent
          ? const Value.absent()
          : Value(phoneNumbersJson),
      emailAddressesJson: emailAddressesJson == null && nullToAbsent
          ? const Value.absent()
          : Value(emailAddressesJson),
    );
  }

  factory ContactV2Row.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ContactV2Row(
      id: serializer.fromJson<int>(json['id']),
      nativeContactId: serializer.fromJson<String>(json['nativeContactId']),
      displayName: serializer.fromJson<String>(json['displayName']),
      avatarPath: serializer.fromJson<String?>(json['avatarPath']),
      addressesJson: serializer.fromJson<String>(json['addressesJson']),
      isNative: serializer.fromJson<bool>(json['isNative']),
      nickname: serializer.fromJson<String?>(json['nickname']),
      firstName: serializer.fromJson<String?>(json['firstName']),
      lastName: serializer.fromJson<String?>(json['lastName']),
      middleName: serializer.fromJson<String?>(json['middleName']),
      namePrefix: serializer.fromJson<String?>(json['namePrefix']),
      nameSuffix: serializer.fromJson<String?>(json['nameSuffix']),
      company: serializer.fromJson<String?>(json['company']),
      phoneNumbersJson: serializer.fromJson<String?>(json['phoneNumbersJson']),
      emailAddressesJson: serializer.fromJson<String?>(
        json['emailAddressesJson'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'nativeContactId': serializer.toJson<String>(nativeContactId),
      'displayName': serializer.toJson<String>(displayName),
      'avatarPath': serializer.toJson<String?>(avatarPath),
      'addressesJson': serializer.toJson<String>(addressesJson),
      'isNative': serializer.toJson<bool>(isNative),
      'nickname': serializer.toJson<String?>(nickname),
      'firstName': serializer.toJson<String?>(firstName),
      'lastName': serializer.toJson<String?>(lastName),
      'middleName': serializer.toJson<String?>(middleName),
      'namePrefix': serializer.toJson<String?>(namePrefix),
      'nameSuffix': serializer.toJson<String?>(nameSuffix),
      'company': serializer.toJson<String?>(company),
      'phoneNumbersJson': serializer.toJson<String?>(phoneNumbersJson),
      'emailAddressesJson': serializer.toJson<String?>(emailAddressesJson),
    };
  }

  ContactV2Row copyWith({
    int? id,
    String? nativeContactId,
    String? displayName,
    Value<String?> avatarPath = const Value.absent(),
    String? addressesJson,
    bool? isNative,
    Value<String?> nickname = const Value.absent(),
    Value<String?> firstName = const Value.absent(),
    Value<String?> lastName = const Value.absent(),
    Value<String?> middleName = const Value.absent(),
    Value<String?> namePrefix = const Value.absent(),
    Value<String?> nameSuffix = const Value.absent(),
    Value<String?> company = const Value.absent(),
    Value<String?> phoneNumbersJson = const Value.absent(),
    Value<String?> emailAddressesJson = const Value.absent(),
  }) => ContactV2Row(
    id: id ?? this.id,
    nativeContactId: nativeContactId ?? this.nativeContactId,
    displayName: displayName ?? this.displayName,
    avatarPath: avatarPath.present ? avatarPath.value : this.avatarPath,
    addressesJson: addressesJson ?? this.addressesJson,
    isNative: isNative ?? this.isNative,
    nickname: nickname.present ? nickname.value : this.nickname,
    firstName: firstName.present ? firstName.value : this.firstName,
    lastName: lastName.present ? lastName.value : this.lastName,
    middleName: middleName.present ? middleName.value : this.middleName,
    namePrefix: namePrefix.present ? namePrefix.value : this.namePrefix,
    nameSuffix: nameSuffix.present ? nameSuffix.value : this.nameSuffix,
    company: company.present ? company.value : this.company,
    phoneNumbersJson: phoneNumbersJson.present
        ? phoneNumbersJson.value
        : this.phoneNumbersJson,
    emailAddressesJson: emailAddressesJson.present
        ? emailAddressesJson.value
        : this.emailAddressesJson,
  );
  ContactV2Row copyWithCompanion(ContactsV2TableCompanion data) {
    return ContactV2Row(
      id: data.id.present ? data.id.value : this.id,
      nativeContactId: data.nativeContactId.present
          ? data.nativeContactId.value
          : this.nativeContactId,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      avatarPath: data.avatarPath.present
          ? data.avatarPath.value
          : this.avatarPath,
      addressesJson: data.addressesJson.present
          ? data.addressesJson.value
          : this.addressesJson,
      isNative: data.isNative.present ? data.isNative.value : this.isNative,
      nickname: data.nickname.present ? data.nickname.value : this.nickname,
      firstName: data.firstName.present ? data.firstName.value : this.firstName,
      lastName: data.lastName.present ? data.lastName.value : this.lastName,
      middleName: data.middleName.present
          ? data.middleName.value
          : this.middleName,
      namePrefix: data.namePrefix.present
          ? data.namePrefix.value
          : this.namePrefix,
      nameSuffix: data.nameSuffix.present
          ? data.nameSuffix.value
          : this.nameSuffix,
      company: data.company.present ? data.company.value : this.company,
      phoneNumbersJson: data.phoneNumbersJson.present
          ? data.phoneNumbersJson.value
          : this.phoneNumbersJson,
      emailAddressesJson: data.emailAddressesJson.present
          ? data.emailAddressesJson.value
          : this.emailAddressesJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ContactV2Row(')
          ..write('id: $id, ')
          ..write('nativeContactId: $nativeContactId, ')
          ..write('displayName: $displayName, ')
          ..write('avatarPath: $avatarPath, ')
          ..write('addressesJson: $addressesJson, ')
          ..write('isNative: $isNative, ')
          ..write('nickname: $nickname, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('middleName: $middleName, ')
          ..write('namePrefix: $namePrefix, ')
          ..write('nameSuffix: $nameSuffix, ')
          ..write('company: $company, ')
          ..write('phoneNumbersJson: $phoneNumbersJson, ')
          ..write('emailAddressesJson: $emailAddressesJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    nativeContactId,
    displayName,
    avatarPath,
    addressesJson,
    isNative,
    nickname,
    firstName,
    lastName,
    middleName,
    namePrefix,
    nameSuffix,
    company,
    phoneNumbersJson,
    emailAddressesJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ContactV2Row &&
          other.id == this.id &&
          other.nativeContactId == this.nativeContactId &&
          other.displayName == this.displayName &&
          other.avatarPath == this.avatarPath &&
          other.addressesJson == this.addressesJson &&
          other.isNative == this.isNative &&
          other.nickname == this.nickname &&
          other.firstName == this.firstName &&
          other.lastName == this.lastName &&
          other.middleName == this.middleName &&
          other.namePrefix == this.namePrefix &&
          other.nameSuffix == this.nameSuffix &&
          other.company == this.company &&
          other.phoneNumbersJson == this.phoneNumbersJson &&
          other.emailAddressesJson == this.emailAddressesJson);
}

class ContactsV2TableCompanion extends UpdateCompanion<ContactV2Row> {
  final Value<int> id;
  final Value<String> nativeContactId;
  final Value<String> displayName;
  final Value<String?> avatarPath;
  final Value<String> addressesJson;
  final Value<bool> isNative;
  final Value<String?> nickname;
  final Value<String?> firstName;
  final Value<String?> lastName;
  final Value<String?> middleName;
  final Value<String?> namePrefix;
  final Value<String?> nameSuffix;
  final Value<String?> company;
  final Value<String?> phoneNumbersJson;
  final Value<String?> emailAddressesJson;
  const ContactsV2TableCompanion({
    this.id = const Value.absent(),
    this.nativeContactId = const Value.absent(),
    this.displayName = const Value.absent(),
    this.avatarPath = const Value.absent(),
    this.addressesJson = const Value.absent(),
    this.isNative = const Value.absent(),
    this.nickname = const Value.absent(),
    this.firstName = const Value.absent(),
    this.lastName = const Value.absent(),
    this.middleName = const Value.absent(),
    this.namePrefix = const Value.absent(),
    this.nameSuffix = const Value.absent(),
    this.company = const Value.absent(),
    this.phoneNumbersJson = const Value.absent(),
    this.emailAddressesJson = const Value.absent(),
  });
  ContactsV2TableCompanion.insert({
    this.id = const Value.absent(),
    required String nativeContactId,
    required String displayName,
    this.avatarPath = const Value.absent(),
    this.addressesJson = const Value.absent(),
    this.isNative = const Value.absent(),
    this.nickname = const Value.absent(),
    this.firstName = const Value.absent(),
    this.lastName = const Value.absent(),
    this.middleName = const Value.absent(),
    this.namePrefix = const Value.absent(),
    this.nameSuffix = const Value.absent(),
    this.company = const Value.absent(),
    this.phoneNumbersJson = const Value.absent(),
    this.emailAddressesJson = const Value.absent(),
  }) : nativeContactId = Value(nativeContactId),
       displayName = Value(displayName);
  static Insertable<ContactV2Row> custom({
    Expression<int>? id,
    Expression<String>? nativeContactId,
    Expression<String>? displayName,
    Expression<String>? avatarPath,
    Expression<String>? addressesJson,
    Expression<bool>? isNative,
    Expression<String>? nickname,
    Expression<String>? firstName,
    Expression<String>? lastName,
    Expression<String>? middleName,
    Expression<String>? namePrefix,
    Expression<String>? nameSuffix,
    Expression<String>? company,
    Expression<String>? phoneNumbersJson,
    Expression<String>? emailAddressesJson,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (nativeContactId != null) 'native_contact_id': nativeContactId,
      if (displayName != null) 'display_name': displayName,
      if (avatarPath != null) 'avatar_path': avatarPath,
      if (addressesJson != null) 'addresses_json': addressesJson,
      if (isNative != null) 'is_native': isNative,
      if (nickname != null) 'nickname': nickname,
      if (firstName != null) 'first_name': firstName,
      if (lastName != null) 'last_name': lastName,
      if (middleName != null) 'middle_name': middleName,
      if (namePrefix != null) 'name_prefix': namePrefix,
      if (nameSuffix != null) 'name_suffix': nameSuffix,
      if (company != null) 'company': company,
      if (phoneNumbersJson != null) 'phone_numbers_json': phoneNumbersJson,
      if (emailAddressesJson != null)
        'email_addresses_json': emailAddressesJson,
    });
  }

  ContactsV2TableCompanion copyWith({
    Value<int>? id,
    Value<String>? nativeContactId,
    Value<String>? displayName,
    Value<String?>? avatarPath,
    Value<String>? addressesJson,
    Value<bool>? isNative,
    Value<String?>? nickname,
    Value<String?>? firstName,
    Value<String?>? lastName,
    Value<String?>? middleName,
    Value<String?>? namePrefix,
    Value<String?>? nameSuffix,
    Value<String?>? company,
    Value<String?>? phoneNumbersJson,
    Value<String?>? emailAddressesJson,
  }) {
    return ContactsV2TableCompanion(
      id: id ?? this.id,
      nativeContactId: nativeContactId ?? this.nativeContactId,
      displayName: displayName ?? this.displayName,
      avatarPath: avatarPath ?? this.avatarPath,
      addressesJson: addressesJson ?? this.addressesJson,
      isNative: isNative ?? this.isNative,
      nickname: nickname ?? this.nickname,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      middleName: middleName ?? this.middleName,
      namePrefix: namePrefix ?? this.namePrefix,
      nameSuffix: nameSuffix ?? this.nameSuffix,
      company: company ?? this.company,
      phoneNumbersJson: phoneNumbersJson ?? this.phoneNumbersJson,
      emailAddressesJson: emailAddressesJson ?? this.emailAddressesJson,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (nativeContactId.present) {
      map['native_contact_id'] = Variable<String>(nativeContactId.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (avatarPath.present) {
      map['avatar_path'] = Variable<String>(avatarPath.value);
    }
    if (addressesJson.present) {
      map['addresses_json'] = Variable<String>(addressesJson.value);
    }
    if (isNative.present) {
      map['is_native'] = Variable<bool>(isNative.value);
    }
    if (nickname.present) {
      map['nickname'] = Variable<String>(nickname.value);
    }
    if (firstName.present) {
      map['first_name'] = Variable<String>(firstName.value);
    }
    if (lastName.present) {
      map['last_name'] = Variable<String>(lastName.value);
    }
    if (middleName.present) {
      map['middle_name'] = Variable<String>(middleName.value);
    }
    if (namePrefix.present) {
      map['name_prefix'] = Variable<String>(namePrefix.value);
    }
    if (nameSuffix.present) {
      map['name_suffix'] = Variable<String>(nameSuffix.value);
    }
    if (company.present) {
      map['company'] = Variable<String>(company.value);
    }
    if (phoneNumbersJson.present) {
      map['phone_numbers_json'] = Variable<String>(phoneNumbersJson.value);
    }
    if (emailAddressesJson.present) {
      map['email_addresses_json'] = Variable<String>(emailAddressesJson.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ContactsV2TableCompanion(')
          ..write('id: $id, ')
          ..write('nativeContactId: $nativeContactId, ')
          ..write('displayName: $displayName, ')
          ..write('avatarPath: $avatarPath, ')
          ..write('addressesJson: $addressesJson, ')
          ..write('isNative: $isNative, ')
          ..write('nickname: $nickname, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('middleName: $middleName, ')
          ..write('namePrefix: $namePrefix, ')
          ..write('nameSuffix: $nameSuffix, ')
          ..write('company: $company, ')
          ..write('phoneNumbersJson: $phoneNumbersJson, ')
          ..write('emailAddressesJson: $emailAddressesJson')
          ..write(')'))
        .toString();
  }
}

class $CustomGroupsTableTable extends CustomGroupsTable
    with TableInfo<$CustomGroupsTableTable, CustomGroupRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomGroupsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _showUnreadBadgeMeta = const VerificationMeta(
    'showUnreadBadge',
  );
  @override
  late final GeneratedColumn<bool> showUnreadBadge = GeneratedColumn<bool>(
    'show_unread_badge',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("show_unread_badge" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, sortOrder, showUnreadBadge];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_groups';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomGroupRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('show_unread_badge')) {
      context.handle(
        _showUnreadBadgeMeta,
        showUnreadBadge.isAcceptableOrUnknown(
          data['show_unread_badge']!,
          _showUnreadBadgeMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CustomGroupRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomGroupRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      showUnreadBadge: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}show_unread_badge'],
      )!,
    );
  }

  @override
  $CustomGroupsTableTable createAlias(String alias) {
    return $CustomGroupsTableTable(attachedDatabase, alias);
  }
}

class CustomGroupRow extends DataClass implements Insertable<CustomGroupRow> {
  final int id;
  final String name;
  final int sortOrder;
  final bool showUnreadBadge;
  const CustomGroupRow({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.showUnreadBadge,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['sort_order'] = Variable<int>(sortOrder);
    map['show_unread_badge'] = Variable<bool>(showUnreadBadge);
    return map;
  }

  CustomGroupsTableCompanion toCompanion(bool nullToAbsent) {
    return CustomGroupsTableCompanion(
      id: Value(id),
      name: Value(name),
      sortOrder: Value(sortOrder),
      showUnreadBadge: Value(showUnreadBadge),
    );
  }

  factory CustomGroupRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomGroupRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      showUnreadBadge: serializer.fromJson<bool>(json['showUnreadBadge']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'showUnreadBadge': serializer.toJson<bool>(showUnreadBadge),
    };
  }

  CustomGroupRow copyWith({
    int? id,
    String? name,
    int? sortOrder,
    bool? showUnreadBadge,
  }) => CustomGroupRow(
    id: id ?? this.id,
    name: name ?? this.name,
    sortOrder: sortOrder ?? this.sortOrder,
    showUnreadBadge: showUnreadBadge ?? this.showUnreadBadge,
  );
  CustomGroupRow copyWithCompanion(CustomGroupsTableCompanion data) {
    return CustomGroupRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      showUnreadBadge: data.showUnreadBadge.present
          ? data.showUnreadBadge.value
          : this.showUnreadBadge,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroupRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('showUnreadBadge: $showUnreadBadge')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, sortOrder, showUnreadBadge);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomGroupRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.sortOrder == this.sortOrder &&
          other.showUnreadBadge == this.showUnreadBadge);
}

class CustomGroupsTableCompanion extends UpdateCompanion<CustomGroupRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<int> sortOrder;
  final Value<bool> showUnreadBadge;
  const CustomGroupsTableCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.showUnreadBadge = const Value.absent(),
  });
  CustomGroupsTableCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.sortOrder = const Value.absent(),
    this.showUnreadBadge = const Value.absent(),
  }) : name = Value(name);
  static Insertable<CustomGroupRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<int>? sortOrder,
    Expression<bool>? showUnreadBadge,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (showUnreadBadge != null) 'show_unread_badge': showUnreadBadge,
    });
  }

  CustomGroupsTableCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<int>? sortOrder,
    Value<bool>? showUnreadBadge,
  }) {
    return CustomGroupsTableCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      showUnreadBadge: showUnreadBadge ?? this.showUnreadBadge,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (showUnreadBadge.present) {
      map['show_unread_badge'] = Variable<bool>(showUnreadBadge.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroupsTableCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('showUnreadBadge: $showUnreadBadge')
          ..write(')'))
        .toString();
  }
}

class $ThemesTableTable extends ThemesTable
    with TableInfo<$ThemesTableTable, ThemeRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ThemesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _gradientBgMeta = const VerificationMeta(
    'gradientBg',
  );
  @override
  late final GeneratedColumn<bool> gradientBg = GeneratedColumn<bool>(
    'gradient_bg',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("gradient_bg" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _googleFontMeta = const VerificationMeta(
    'googleFont',
  );
  @override
  late final GeneratedColumn<String> googleFont = GeneratedColumn<String>(
    'google_font',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _themeDataJsonMeta = const VerificationMeta(
    'themeDataJson',
  );
  @override
  late final GeneratedColumn<String> themeDataJson = GeneratedColumn<String>(
    'theme_data_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    gradientBg,
    googleFont,
    themeDataJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'themes';
  @override
  VerificationContext validateIntegrity(
    Insertable<ThemeRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('gradient_bg')) {
      context.handle(
        _gradientBgMeta,
        gradientBg.isAcceptableOrUnknown(data['gradient_bg']!, _gradientBgMeta),
      );
    }
    if (data.containsKey('google_font')) {
      context.handle(
        _googleFontMeta,
        googleFont.isAcceptableOrUnknown(data['google_font']!, _googleFontMeta),
      );
    }
    if (data.containsKey('theme_data_json')) {
      context.handle(
        _themeDataJsonMeta,
        themeDataJson.isAcceptableOrUnknown(
          data['theme_data_json']!,
          _themeDataJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_themeDataJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ThemeRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ThemeRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      gradientBg: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}gradient_bg'],
      )!,
      googleFont: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}google_font'],
      ),
      themeDataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}theme_data_json'],
      )!,
    );
  }

  @override
  $ThemesTableTable createAlias(String alias) {
    return $ThemesTableTable(attachedDatabase, alias);
  }
}

class ThemeRow extends DataClass implements Insertable<ThemeRow> {
  final int id;
  final String name;
  final bool gradientBg;
  final String? googleFont;
  final String themeDataJson;
  const ThemeRow({
    required this.id,
    required this.name,
    required this.gradientBg,
    this.googleFont,
    required this.themeDataJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['gradient_bg'] = Variable<bool>(gradientBg);
    if (!nullToAbsent || googleFont != null) {
      map['google_font'] = Variable<String>(googleFont);
    }
    map['theme_data_json'] = Variable<String>(themeDataJson);
    return map;
  }

  ThemesTableCompanion toCompanion(bool nullToAbsent) {
    return ThemesTableCompanion(
      id: Value(id),
      name: Value(name),
      gradientBg: Value(gradientBg),
      googleFont: googleFont == null && nullToAbsent
          ? const Value.absent()
          : Value(googleFont),
      themeDataJson: Value(themeDataJson),
    );
  }

  factory ThemeRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ThemeRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      gradientBg: serializer.fromJson<bool>(json['gradientBg']),
      googleFont: serializer.fromJson<String?>(json['googleFont']),
      themeDataJson: serializer.fromJson<String>(json['themeDataJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'gradientBg': serializer.toJson<bool>(gradientBg),
      'googleFont': serializer.toJson<String?>(googleFont),
      'themeDataJson': serializer.toJson<String>(themeDataJson),
    };
  }

  ThemeRow copyWith({
    int? id,
    String? name,
    bool? gradientBg,
    Value<String?> googleFont = const Value.absent(),
    String? themeDataJson,
  }) => ThemeRow(
    id: id ?? this.id,
    name: name ?? this.name,
    gradientBg: gradientBg ?? this.gradientBg,
    googleFont: googleFont.present ? googleFont.value : this.googleFont,
    themeDataJson: themeDataJson ?? this.themeDataJson,
  );
  ThemeRow copyWithCompanion(ThemesTableCompanion data) {
    return ThemeRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      gradientBg: data.gradientBg.present
          ? data.gradientBg.value
          : this.gradientBg,
      googleFont: data.googleFont.present
          ? data.googleFont.value
          : this.googleFont,
      themeDataJson: data.themeDataJson.present
          ? data.themeDataJson.value
          : this.themeDataJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ThemeRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('gradientBg: $gradientBg, ')
          ..write('googleFont: $googleFont, ')
          ..write('themeDataJson: $themeDataJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, gradientBg, googleFont, themeDataJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ThemeRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.gradientBg == this.gradientBg &&
          other.googleFont == this.googleFont &&
          other.themeDataJson == this.themeDataJson);
}

class ThemesTableCompanion extends UpdateCompanion<ThemeRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<bool> gradientBg;
  final Value<String?> googleFont;
  final Value<String> themeDataJson;
  const ThemesTableCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.gradientBg = const Value.absent(),
    this.googleFont = const Value.absent(),
    this.themeDataJson = const Value.absent(),
  });
  ThemesTableCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.gradientBg = const Value.absent(),
    this.googleFont = const Value.absent(),
    required String themeDataJson,
  }) : name = Value(name),
       themeDataJson = Value(themeDataJson);
  static Insertable<ThemeRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<bool>? gradientBg,
    Expression<String>? googleFont,
    Expression<String>? themeDataJson,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (gradientBg != null) 'gradient_bg': gradientBg,
      if (googleFont != null) 'google_font': googleFont,
      if (themeDataJson != null) 'theme_data_json': themeDataJson,
    });
  }

  ThemesTableCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<bool>? gradientBg,
    Value<String?>? googleFont,
    Value<String>? themeDataJson,
  }) {
    return ThemesTableCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      gradientBg: gradientBg ?? this.gradientBg,
      googleFont: googleFont ?? this.googleFont,
      themeDataJson: themeDataJson ?? this.themeDataJson,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (gradientBg.present) {
      map['gradient_bg'] = Variable<bool>(gradientBg.value);
    }
    if (googleFont.present) {
      map['google_font'] = Variable<String>(googleFont.value);
    }
    if (themeDataJson.present) {
      map['theme_data_json'] = Variable<String>(themeDataJson.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ThemesTableCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('gradientBg: $gradientBg, ')
          ..write('googleFont: $googleFont, ')
          ..write('themeDataJson: $themeDataJson')
          ..write(')'))
        .toString();
  }
}

class $FcmDataTableTable extends FcmDataTable
    with TableInfo<$FcmDataTableTable, FcmDataRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FcmDataTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _projectIdMeta = const VerificationMeta(
    'projectId',
  );
  @override
  late final GeneratedColumn<String> projectId = GeneratedColumn<String>(
    'project_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _storageBucketMeta = const VerificationMeta(
    'storageBucket',
  );
  @override
  late final GeneratedColumn<String> storageBucket = GeneratedColumn<String>(
    'storage_bucket',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _apiKeyMeta = const VerificationMeta('apiKey');
  @override
  late final GeneratedColumn<String> apiKey = GeneratedColumn<String>(
    'api_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _firebaseUrlMeta = const VerificationMeta(
    'firebaseUrl',
  );
  @override
  late final GeneratedColumn<String> firebaseUrl = GeneratedColumn<String>(
    'firebase_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta(
    'clientId',
  );
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _applicationIdMeta = const VerificationMeta(
    'applicationId',
  );
  @override
  late final GeneratedColumn<String> applicationId = GeneratedColumn<String>(
    'application_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    projectId,
    storageBucket,
    apiKey,
    firebaseUrl,
    clientId,
    applicationId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fcm_data';
  @override
  VerificationContext validateIntegrity(
    Insertable<FcmDataRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('project_id')) {
      context.handle(
        _projectIdMeta,
        projectId.isAcceptableOrUnknown(data['project_id']!, _projectIdMeta),
      );
    }
    if (data.containsKey('storage_bucket')) {
      context.handle(
        _storageBucketMeta,
        storageBucket.isAcceptableOrUnknown(
          data['storage_bucket']!,
          _storageBucketMeta,
        ),
      );
    }
    if (data.containsKey('api_key')) {
      context.handle(
        _apiKeyMeta,
        apiKey.isAcceptableOrUnknown(data['api_key']!, _apiKeyMeta),
      );
    }
    if (data.containsKey('firebase_url')) {
      context.handle(
        _firebaseUrlMeta,
        firebaseUrl.isAcceptableOrUnknown(
          data['firebase_url']!,
          _firebaseUrlMeta,
        ),
      );
    }
    if (data.containsKey('client_id')) {
      context.handle(
        _clientIdMeta,
        clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta),
      );
    }
    if (data.containsKey('application_id')) {
      context.handle(
        _applicationIdMeta,
        applicationId.isAcceptableOrUnknown(
          data['application_id']!,
          _applicationIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FcmDataRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FcmDataRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      projectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}project_id'],
      ),
      storageBucket: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}storage_bucket'],
      ),
      apiKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}api_key'],
      ),
      firebaseUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}firebase_url'],
      ),
      clientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_id'],
      ),
      applicationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}application_id'],
      ),
    );
  }

  @override
  $FcmDataTableTable createAlias(String alias) {
    return $FcmDataTableTable(attachedDatabase, alias);
  }
}

class FcmDataRow extends DataClass implements Insertable<FcmDataRow> {
  final int id;
  final String? projectId;
  final String? storageBucket;
  final String? apiKey;
  final String? firebaseUrl;
  final String? clientId;
  final String? applicationId;
  const FcmDataRow({
    required this.id,
    this.projectId,
    this.storageBucket,
    this.apiKey,
    this.firebaseUrl,
    this.clientId,
    this.applicationId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || projectId != null) {
      map['project_id'] = Variable<String>(projectId);
    }
    if (!nullToAbsent || storageBucket != null) {
      map['storage_bucket'] = Variable<String>(storageBucket);
    }
    if (!nullToAbsent || apiKey != null) {
      map['api_key'] = Variable<String>(apiKey);
    }
    if (!nullToAbsent || firebaseUrl != null) {
      map['firebase_url'] = Variable<String>(firebaseUrl);
    }
    if (!nullToAbsent || clientId != null) {
      map['client_id'] = Variable<String>(clientId);
    }
    if (!nullToAbsent || applicationId != null) {
      map['application_id'] = Variable<String>(applicationId);
    }
    return map;
  }

  FcmDataTableCompanion toCompanion(bool nullToAbsent) {
    return FcmDataTableCompanion(
      id: Value(id),
      projectId: projectId == null && nullToAbsent
          ? const Value.absent()
          : Value(projectId),
      storageBucket: storageBucket == null && nullToAbsent
          ? const Value.absent()
          : Value(storageBucket),
      apiKey: apiKey == null && nullToAbsent
          ? const Value.absent()
          : Value(apiKey),
      firebaseUrl: firebaseUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(firebaseUrl),
      clientId: clientId == null && nullToAbsent
          ? const Value.absent()
          : Value(clientId),
      applicationId: applicationId == null && nullToAbsent
          ? const Value.absent()
          : Value(applicationId),
    );
  }

  factory FcmDataRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FcmDataRow(
      id: serializer.fromJson<int>(json['id']),
      projectId: serializer.fromJson<String?>(json['projectId']),
      storageBucket: serializer.fromJson<String?>(json['storageBucket']),
      apiKey: serializer.fromJson<String?>(json['apiKey']),
      firebaseUrl: serializer.fromJson<String?>(json['firebaseUrl']),
      clientId: serializer.fromJson<String?>(json['clientId']),
      applicationId: serializer.fromJson<String?>(json['applicationId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'projectId': serializer.toJson<String?>(projectId),
      'storageBucket': serializer.toJson<String?>(storageBucket),
      'apiKey': serializer.toJson<String?>(apiKey),
      'firebaseUrl': serializer.toJson<String?>(firebaseUrl),
      'clientId': serializer.toJson<String?>(clientId),
      'applicationId': serializer.toJson<String?>(applicationId),
    };
  }

  FcmDataRow copyWith({
    int? id,
    Value<String?> projectId = const Value.absent(),
    Value<String?> storageBucket = const Value.absent(),
    Value<String?> apiKey = const Value.absent(),
    Value<String?> firebaseUrl = const Value.absent(),
    Value<String?> clientId = const Value.absent(),
    Value<String?> applicationId = const Value.absent(),
  }) => FcmDataRow(
    id: id ?? this.id,
    projectId: projectId.present ? projectId.value : this.projectId,
    storageBucket: storageBucket.present
        ? storageBucket.value
        : this.storageBucket,
    apiKey: apiKey.present ? apiKey.value : this.apiKey,
    firebaseUrl: firebaseUrl.present ? firebaseUrl.value : this.firebaseUrl,
    clientId: clientId.present ? clientId.value : this.clientId,
    applicationId: applicationId.present
        ? applicationId.value
        : this.applicationId,
  );
  FcmDataRow copyWithCompanion(FcmDataTableCompanion data) {
    return FcmDataRow(
      id: data.id.present ? data.id.value : this.id,
      projectId: data.projectId.present ? data.projectId.value : this.projectId,
      storageBucket: data.storageBucket.present
          ? data.storageBucket.value
          : this.storageBucket,
      apiKey: data.apiKey.present ? data.apiKey.value : this.apiKey,
      firebaseUrl: data.firebaseUrl.present
          ? data.firebaseUrl.value
          : this.firebaseUrl,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      applicationId: data.applicationId.present
          ? data.applicationId.value
          : this.applicationId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FcmDataRow(')
          ..write('id: $id, ')
          ..write('projectId: $projectId, ')
          ..write('storageBucket: $storageBucket, ')
          ..write('apiKey: $apiKey, ')
          ..write('firebaseUrl: $firebaseUrl, ')
          ..write('clientId: $clientId, ')
          ..write('applicationId: $applicationId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    projectId,
    storageBucket,
    apiKey,
    firebaseUrl,
    clientId,
    applicationId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FcmDataRow &&
          other.id == this.id &&
          other.projectId == this.projectId &&
          other.storageBucket == this.storageBucket &&
          other.apiKey == this.apiKey &&
          other.firebaseUrl == this.firebaseUrl &&
          other.clientId == this.clientId &&
          other.applicationId == this.applicationId);
}

class FcmDataTableCompanion extends UpdateCompanion<FcmDataRow> {
  final Value<int> id;
  final Value<String?> projectId;
  final Value<String?> storageBucket;
  final Value<String?> apiKey;
  final Value<String?> firebaseUrl;
  final Value<String?> clientId;
  final Value<String?> applicationId;
  const FcmDataTableCompanion({
    this.id = const Value.absent(),
    this.projectId = const Value.absent(),
    this.storageBucket = const Value.absent(),
    this.apiKey = const Value.absent(),
    this.firebaseUrl = const Value.absent(),
    this.clientId = const Value.absent(),
    this.applicationId = const Value.absent(),
  });
  FcmDataTableCompanion.insert({
    this.id = const Value.absent(),
    this.projectId = const Value.absent(),
    this.storageBucket = const Value.absent(),
    this.apiKey = const Value.absent(),
    this.firebaseUrl = const Value.absent(),
    this.clientId = const Value.absent(),
    this.applicationId = const Value.absent(),
  });
  static Insertable<FcmDataRow> custom({
    Expression<int>? id,
    Expression<String>? projectId,
    Expression<String>? storageBucket,
    Expression<String>? apiKey,
    Expression<String>? firebaseUrl,
    Expression<String>? clientId,
    Expression<String>? applicationId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (projectId != null) 'project_id': projectId,
      if (storageBucket != null) 'storage_bucket': storageBucket,
      if (apiKey != null) 'api_key': apiKey,
      if (firebaseUrl != null) 'firebase_url': firebaseUrl,
      if (clientId != null) 'client_id': clientId,
      if (applicationId != null) 'application_id': applicationId,
    });
  }

  FcmDataTableCompanion copyWith({
    Value<int>? id,
    Value<String?>? projectId,
    Value<String?>? storageBucket,
    Value<String?>? apiKey,
    Value<String?>? firebaseUrl,
    Value<String?>? clientId,
    Value<String?>? applicationId,
  }) {
    return FcmDataTableCompanion(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      storageBucket: storageBucket ?? this.storageBucket,
      apiKey: apiKey ?? this.apiKey,
      firebaseUrl: firebaseUrl ?? this.firebaseUrl,
      clientId: clientId ?? this.clientId,
      applicationId: applicationId ?? this.applicationId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (projectId.present) {
      map['project_id'] = Variable<String>(projectId.value);
    }
    if (storageBucket.present) {
      map['storage_bucket'] = Variable<String>(storageBucket.value);
    }
    if (apiKey.present) {
      map['api_key'] = Variable<String>(apiKey.value);
    }
    if (firebaseUrl.present) {
      map['firebase_url'] = Variable<String>(firebaseUrl.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (applicationId.present) {
      map['application_id'] = Variable<String>(applicationId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FcmDataTableCompanion(')
          ..write('id: $id, ')
          ..write('projectId: $projectId, ')
          ..write('storageBucket: $storageBucket, ')
          ..write('apiKey: $apiKey, ')
          ..write('firebaseUrl: $firebaseUrl, ')
          ..write('clientId: $clientId, ')
          ..write('applicationId: $applicationId')
          ..write(')'))
        .toString();
  }
}

class $ChatHandlesTableTable extends ChatHandlesTable
    with TableInfo<$ChatHandlesTableTable, ChatHandleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatHandlesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<int> chatId = GeneratedColumn<int>(
    'chat_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _handleIdMeta = const VerificationMeta(
    'handleId',
  );
  @override
  late final GeneratedColumn<int> handleId = GeneratedColumn<int>(
    'handle_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES handles (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [chatId, handleId, sortOrder];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chat_handles';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatHandleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chatIdMeta);
    }
    if (data.containsKey('handle_id')) {
      context.handle(
        _handleIdMeta,
        handleId.isAcceptableOrUnknown(data['handle_id']!, _handleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_handleIdMeta);
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {chatId, handleId};
  @override
  ChatHandleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatHandleRow(
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat_id'],
      )!,
      handleId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}handle_id'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
    );
  }

  @override
  $ChatHandlesTableTable createAlias(String alias) {
    return $ChatHandlesTableTable(attachedDatabase, alias);
  }
}

class ChatHandleRow extends DataClass implements Insertable<ChatHandleRow> {
  final int chatId;
  final int handleId;
  final int sortOrder;
  const ChatHandleRow({
    required this.chatId,
    required this.handleId,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['chat_id'] = Variable<int>(chatId);
    map['handle_id'] = Variable<int>(handleId);
    map['sort_order'] = Variable<int>(sortOrder);
    return map;
  }

  ChatHandlesTableCompanion toCompanion(bool nullToAbsent) {
    return ChatHandlesTableCompanion(
      chatId: Value(chatId),
      handleId: Value(handleId),
      sortOrder: Value(sortOrder),
    );
  }

  factory ChatHandleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatHandleRow(
      chatId: serializer.fromJson<int>(json['chatId']),
      handleId: serializer.fromJson<int>(json['handleId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'chatId': serializer.toJson<int>(chatId),
      'handleId': serializer.toJson<int>(handleId),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  ChatHandleRow copyWith({int? chatId, int? handleId, int? sortOrder}) =>
      ChatHandleRow(
        chatId: chatId ?? this.chatId,
        handleId: handleId ?? this.handleId,
        sortOrder: sortOrder ?? this.sortOrder,
      );
  ChatHandleRow copyWithCompanion(ChatHandlesTableCompanion data) {
    return ChatHandleRow(
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
      handleId: data.handleId.present ? data.handleId.value : this.handleId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatHandleRow(')
          ..write('chatId: $chatId, ')
          ..write('handleId: $handleId, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(chatId, handleId, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatHandleRow &&
          other.chatId == this.chatId &&
          other.handleId == this.handleId &&
          other.sortOrder == this.sortOrder);
}

class ChatHandlesTableCompanion extends UpdateCompanion<ChatHandleRow> {
  final Value<int> chatId;
  final Value<int> handleId;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const ChatHandlesTableCompanion({
    this.chatId = const Value.absent(),
    this.handleId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChatHandlesTableCompanion.insert({
    required int chatId,
    required int handleId,
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : chatId = Value(chatId),
       handleId = Value(handleId);
  static Insertable<ChatHandleRow> custom({
    Expression<int>? chatId,
    Expression<int>? handleId,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (chatId != null) 'chat_id': chatId,
      if (handleId != null) 'handle_id': handleId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChatHandlesTableCompanion copyWith({
    Value<int>? chatId,
    Value<int>? handleId,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return ChatHandlesTableCompanion(
      chatId: chatId ?? this.chatId,
      handleId: handleId ?? this.handleId,
      sortOrder: sortOrder ?? this.sortOrder,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (chatId.present) {
      map['chat_id'] = Variable<int>(chatId.value);
    }
    if (handleId.present) {
      map['handle_id'] = Variable<int>(handleId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatHandlesTableCompanion(')
          ..write('chatId: $chatId, ')
          ..write('handleId: $handleId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ContactHandlesTableTable extends ContactHandlesTable
    with TableInfo<$ContactHandlesTableTable, ContactHandleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ContactHandlesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _contactIdMeta = const VerificationMeta(
    'contactId',
  );
  @override
  late final GeneratedColumn<int> contactId = GeneratedColumn<int>(
    'contact_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES contacts_v2 (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _handleIdMeta = const VerificationMeta(
    'handleId',
  );
  @override
  late final GeneratedColumn<int> handleId = GeneratedColumn<int>(
    'handle_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES handles (id) ON DELETE CASCADE',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [contactId, handleId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'contact_handles';
  @override
  VerificationContext validateIntegrity(
    Insertable<ContactHandleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('contact_id')) {
      context.handle(
        _contactIdMeta,
        contactId.isAcceptableOrUnknown(data['contact_id']!, _contactIdMeta),
      );
    } else if (isInserting) {
      context.missing(_contactIdMeta);
    }
    if (data.containsKey('handle_id')) {
      context.handle(
        _handleIdMeta,
        handleId.isAcceptableOrUnknown(data['handle_id']!, _handleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_handleIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {contactId, handleId};
  @override
  ContactHandleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ContactHandleRow(
      contactId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}contact_id'],
      )!,
      handleId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}handle_id'],
      )!,
    );
  }

  @override
  $ContactHandlesTableTable createAlias(String alias) {
    return $ContactHandlesTableTable(attachedDatabase, alias);
  }
}

class ContactHandleRow extends DataClass
    implements Insertable<ContactHandleRow> {
  final int contactId;
  final int handleId;
  const ContactHandleRow({required this.contactId, required this.handleId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['contact_id'] = Variable<int>(contactId);
    map['handle_id'] = Variable<int>(handleId);
    return map;
  }

  ContactHandlesTableCompanion toCompanion(bool nullToAbsent) {
    return ContactHandlesTableCompanion(
      contactId: Value(contactId),
      handleId: Value(handleId),
    );
  }

  factory ContactHandleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ContactHandleRow(
      contactId: serializer.fromJson<int>(json['contactId']),
      handleId: serializer.fromJson<int>(json['handleId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'contactId': serializer.toJson<int>(contactId),
      'handleId': serializer.toJson<int>(handleId),
    };
  }

  ContactHandleRow copyWith({int? contactId, int? handleId}) =>
      ContactHandleRow(
        contactId: contactId ?? this.contactId,
        handleId: handleId ?? this.handleId,
      );
  ContactHandleRow copyWithCompanion(ContactHandlesTableCompanion data) {
    return ContactHandleRow(
      contactId: data.contactId.present ? data.contactId.value : this.contactId,
      handleId: data.handleId.present ? data.handleId.value : this.handleId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ContactHandleRow(')
          ..write('contactId: $contactId, ')
          ..write('handleId: $handleId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(contactId, handleId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ContactHandleRow &&
          other.contactId == this.contactId &&
          other.handleId == this.handleId);
}

class ContactHandlesTableCompanion extends UpdateCompanion<ContactHandleRow> {
  final Value<int> contactId;
  final Value<int> handleId;
  final Value<int> rowid;
  const ContactHandlesTableCompanion({
    this.contactId = const Value.absent(),
    this.handleId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ContactHandlesTableCompanion.insert({
    required int contactId,
    required int handleId,
    this.rowid = const Value.absent(),
  }) : contactId = Value(contactId),
       handleId = Value(handleId);
  static Insertable<ContactHandleRow> custom({
    Expression<int>? contactId,
    Expression<int>? handleId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (contactId != null) 'contact_id': contactId,
      if (handleId != null) 'handle_id': handleId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ContactHandlesTableCompanion copyWith({
    Value<int>? contactId,
    Value<int>? handleId,
    Value<int>? rowid,
  }) {
    return ContactHandlesTableCompanion(
      contactId: contactId ?? this.contactId,
      handleId: handleId ?? this.handleId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (contactId.present) {
      map['contact_id'] = Variable<int>(contactId.value);
    }
    if (handleId.present) {
      map['handle_id'] = Variable<int>(handleId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ContactHandlesTableCompanion(')
          ..write('contactId: $contactId, ')
          ..write('handleId: $handleId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CustomGroupChatsTableTable extends CustomGroupChatsTable
    with TableInfo<$CustomGroupChatsTableTable, CustomGroupChatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomGroupChatsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  @override
  late final GeneratedColumn<int> groupId = GeneratedColumn<int>(
    'group_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES custom_groups (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<int> chatId = GeneratedColumn<int>(
    'chat_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  @override
  List<GeneratedColumn> get $columns => [groupId, chatId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_group_chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomGroupChatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('group_id')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta),
      );
    } else if (isInserting) {
      context.missing(_groupIdMeta);
    }
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chatIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {groupId, chatId};
  @override
  CustomGroupChatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomGroupChatRow(
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}group_id'],
      )!,
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat_id'],
      )!,
    );
  }

  @override
  $CustomGroupChatsTableTable createAlias(String alias) {
    return $CustomGroupChatsTableTable(attachedDatabase, alias);
  }
}

class CustomGroupChatRow extends DataClass
    implements Insertable<CustomGroupChatRow> {
  final int groupId;
  final int chatId;
  const CustomGroupChatRow({required this.groupId, required this.chatId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['group_id'] = Variable<int>(groupId);
    map['chat_id'] = Variable<int>(chatId);
    return map;
  }

  CustomGroupChatsTableCompanion toCompanion(bool nullToAbsent) {
    return CustomGroupChatsTableCompanion(
      groupId: Value(groupId),
      chatId: Value(chatId),
    );
  }

  factory CustomGroupChatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomGroupChatRow(
      groupId: serializer.fromJson<int>(json['groupId']),
      chatId: serializer.fromJson<int>(json['chatId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'groupId': serializer.toJson<int>(groupId),
      'chatId': serializer.toJson<int>(chatId),
    };
  }

  CustomGroupChatRow copyWith({int? groupId, int? chatId}) =>
      CustomGroupChatRow(
        groupId: groupId ?? this.groupId,
        chatId: chatId ?? this.chatId,
      );
  CustomGroupChatRow copyWithCompanion(CustomGroupChatsTableCompanion data) {
    return CustomGroupChatRow(
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroupChatRow(')
          ..write('groupId: $groupId, ')
          ..write('chatId: $chatId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(groupId, chatId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomGroupChatRow &&
          other.groupId == this.groupId &&
          other.chatId == this.chatId);
}

class CustomGroupChatsTableCompanion
    extends UpdateCompanion<CustomGroupChatRow> {
  final Value<int> groupId;
  final Value<int> chatId;
  final Value<int> rowid;
  const CustomGroupChatsTableCompanion({
    this.groupId = const Value.absent(),
    this.chatId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomGroupChatsTableCompanion.insert({
    required int groupId,
    required int chatId,
    this.rowid = const Value.absent(),
  }) : groupId = Value(groupId),
       chatId = Value(chatId);
  static Insertable<CustomGroupChatRow> custom({
    Expression<int>? groupId,
    Expression<int>? chatId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (groupId != null) 'group_id': groupId,
      if (chatId != null) 'chat_id': chatId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomGroupChatsTableCompanion copyWith({
    Value<int>? groupId,
    Value<int>? chatId,
    Value<int>? rowid,
  }) {
    return CustomGroupChatsTableCompanion(
      groupId: groupId ?? this.groupId,
      chatId: chatId ?? this.chatId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (groupId.present) {
      map['group_id'] = Variable<int>(groupId.value);
    }
    if (chatId.present) {
      map['chat_id'] = Variable<int>(chatId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroupChatsTableCompanion(')
          ..write('groupId: $groupId, ')
          ..write('chatId: $chatId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ChatsTableTable chatsTable = $ChatsTableTable(this);
  late final $HandlesTableTable handlesTable = $HandlesTableTable(this);
  late final $MessagesTableTable messagesTable = $MessagesTableTable(this);
  late final $AttachmentsTableTable attachmentsTable = $AttachmentsTableTable(
    this,
  );
  late final $ContactsV2TableTable contactsV2Table = $ContactsV2TableTable(
    this,
  );
  late final $CustomGroupsTableTable customGroupsTable =
      $CustomGroupsTableTable(this);
  late final $ThemesTableTable themesTable = $ThemesTableTable(this);
  late final $FcmDataTableTable fcmDataTable = $FcmDataTableTable(this);
  late final $ChatHandlesTableTable chatHandlesTable = $ChatHandlesTableTable(
    this,
  );
  late final $ContactHandlesTableTable contactHandlesTable =
      $ContactHandlesTableTable(this);
  late final $CustomGroupChatsTableTable customGroupChatsTable =
      $CustomGroupChatsTableTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    chatsTable,
    handlesTable,
    messagesTable,
    attachmentsTable,
    contactsV2Table,
    customGroupsTable,
    themesTable,
    fcmDataTable,
    chatHandlesTable,
    contactHandlesTable,
    customGroupChatsTable,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chats',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('messages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'messages',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('attachments', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'handles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chat_handles', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'contacts_v2',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('contact_handles', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'handles',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('contact_handles', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'custom_groups',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('custom_group_chats', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ChatsTableTableCreateCompanionBuilder =
    ChatsTableCompanion Function({
      Value<int> id,
      required String guid,
      Value<String?> chatIdentifier,
      Value<String?> displayName,
      Value<int?> style,
      Value<bool> isArchived,
      Value<bool> isPinned,
      Value<int?> pinIndex,
      Value<bool> hasUnreadMessage,
      Value<String?> muteType,
      Value<String?> muteArgs,
      Value<bool?> autoSendReadReceipts,
      Value<bool?> autoSendTypingIndicators,
      Value<String?> textFieldText,
      Value<String?> textFieldRuns,
      Value<String> textFieldAttachmentsJson,
      Value<int?> latestMessageId,
      Value<int?> latestMessageDate,
      Value<int?> dateDeleted,
      Value<bool> lockChatName,
      Value<bool> lockChatIcon,
      Value<String?> lastReadMessageGuid,
      Value<String?> customThemeLight,
      Value<String?> customThemeDark,
      Value<String?> customAvatarPath,
      Value<String?> customBackgroundPath,
      Value<String?> wallpaperType,
      Value<String?> dynamicWallpaperId,
      Value<String?> dynamicWallpaperConfig,
      Value<String?> knownGroupPhotoGuid,
    });
typedef $$ChatsTableTableUpdateCompanionBuilder =
    ChatsTableCompanion Function({
      Value<int> id,
      Value<String> guid,
      Value<String?> chatIdentifier,
      Value<String?> displayName,
      Value<int?> style,
      Value<bool> isArchived,
      Value<bool> isPinned,
      Value<int?> pinIndex,
      Value<bool> hasUnreadMessage,
      Value<String?> muteType,
      Value<String?> muteArgs,
      Value<bool?> autoSendReadReceipts,
      Value<bool?> autoSendTypingIndicators,
      Value<String?> textFieldText,
      Value<String?> textFieldRuns,
      Value<String> textFieldAttachmentsJson,
      Value<int?> latestMessageId,
      Value<int?> latestMessageDate,
      Value<int?> dateDeleted,
      Value<bool> lockChatName,
      Value<bool> lockChatIcon,
      Value<String?> lastReadMessageGuid,
      Value<String?> customThemeLight,
      Value<String?> customThemeDark,
      Value<String?> customAvatarPath,
      Value<String?> customBackgroundPath,
      Value<String?> wallpaperType,
      Value<String?> dynamicWallpaperId,
      Value<String?> dynamicWallpaperConfig,
      Value<String?> knownGroupPhotoGuid,
    });

final class $$ChatsTableTableReferences
    extends BaseReferences<_$AppDatabase, $ChatsTableTable, ChatRow> {
  $$ChatsTableTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$MessagesTableTable, List<MessageRow>>
  _messagesTableRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.messagesTable,
    aliasName: 'chats__id__messages__chat_id',
  );

  $$MessagesTableTableProcessedTableManager get messagesTableRefs {
    final manager = $$MessagesTableTableTableManager(
      $_db,
      $_db.messagesTable,
    ).filter((f) => f.chatId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_messagesTableRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ChatsTableTableFilterComposer
    extends Composer<_$AppDatabase, $ChatsTableTable> {
  $$ChatsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chatIdentifier => $composableBuilder(
    column: $table.chatIdentifier,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pinIndex => $composableBuilder(
    column: $table.pinIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasUnreadMessage => $composableBuilder(
    column: $table.hasUnreadMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get muteType => $composableBuilder(
    column: $table.muteType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get muteArgs => $composableBuilder(
    column: $table.muteArgs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoSendReadReceipts => $composableBuilder(
    column: $table.autoSendReadReceipts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoSendTypingIndicators => $composableBuilder(
    column: $table.autoSendTypingIndicators,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textFieldText => $composableBuilder(
    column: $table.textFieldText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textFieldRuns => $composableBuilder(
    column: $table.textFieldRuns,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textFieldAttachmentsJson => $composableBuilder(
    column: $table.textFieldAttachmentsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get latestMessageDate => $composableBuilder(
    column: $table.latestMessageDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get lockChatName => $composableBuilder(
    column: $table.lockChatName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get lockChatIcon => $composableBuilder(
    column: $table.lockChatIcon,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastReadMessageGuid => $composableBuilder(
    column: $table.lastReadMessageGuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customThemeLight => $composableBuilder(
    column: $table.customThemeLight,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customThemeDark => $composableBuilder(
    column: $table.customThemeDark,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customAvatarPath => $composableBuilder(
    column: $table.customAvatarPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customBackgroundPath => $composableBuilder(
    column: $table.customBackgroundPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wallpaperType => $composableBuilder(
    column: $table.wallpaperType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dynamicWallpaperId => $composableBuilder(
    column: $table.dynamicWallpaperId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dynamicWallpaperConfig => $composableBuilder(
    column: $table.dynamicWallpaperConfig,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get knownGroupPhotoGuid => $composableBuilder(
    column: $table.knownGroupPhotoGuid,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> messagesTableRefs(
    Expression<bool> Function($$MessagesTableTableFilterComposer f) f,
  ) {
    final $$MessagesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.chatId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableFilterComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ChatsTableTableOrderingComposer
    extends Composer<_$AppDatabase, $ChatsTableTable> {
  $$ChatsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chatIdentifier => $composableBuilder(
    column: $table.chatIdentifier,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pinIndex => $composableBuilder(
    column: $table.pinIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasUnreadMessage => $composableBuilder(
    column: $table.hasUnreadMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get muteType => $composableBuilder(
    column: $table.muteType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get muteArgs => $composableBuilder(
    column: $table.muteArgs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoSendReadReceipts => $composableBuilder(
    column: $table.autoSendReadReceipts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoSendTypingIndicators => $composableBuilder(
    column: $table.autoSendTypingIndicators,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textFieldText => $composableBuilder(
    column: $table.textFieldText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textFieldRuns => $composableBuilder(
    column: $table.textFieldRuns,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textFieldAttachmentsJson => $composableBuilder(
    column: $table.textFieldAttachmentsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get latestMessageDate => $composableBuilder(
    column: $table.latestMessageDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get lockChatName => $composableBuilder(
    column: $table.lockChatName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get lockChatIcon => $composableBuilder(
    column: $table.lockChatIcon,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastReadMessageGuid => $composableBuilder(
    column: $table.lastReadMessageGuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customThemeLight => $composableBuilder(
    column: $table.customThemeLight,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customThemeDark => $composableBuilder(
    column: $table.customThemeDark,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customAvatarPath => $composableBuilder(
    column: $table.customAvatarPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customBackgroundPath => $composableBuilder(
    column: $table.customBackgroundPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wallpaperType => $composableBuilder(
    column: $table.wallpaperType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dynamicWallpaperId => $composableBuilder(
    column: $table.dynamicWallpaperId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dynamicWallpaperConfig => $composableBuilder(
    column: $table.dynamicWallpaperConfig,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get knownGroupPhotoGuid => $composableBuilder(
    column: $table.knownGroupPhotoGuid,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ChatsTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $ChatsTableTable> {
  $$ChatsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<String> get chatIdentifier => $composableBuilder(
    column: $table.chatIdentifier,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get style =>
      $composableBuilder(column: $table.style, builder: (column) => column);

  GeneratedColumn<bool> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  GeneratedColumn<int> get pinIndex =>
      $composableBuilder(column: $table.pinIndex, builder: (column) => column);

  GeneratedColumn<bool> get hasUnreadMessage => $composableBuilder(
    column: $table.hasUnreadMessage,
    builder: (column) => column,
  );

  GeneratedColumn<String> get muteType =>
      $composableBuilder(column: $table.muteType, builder: (column) => column);

  GeneratedColumn<String> get muteArgs =>
      $composableBuilder(column: $table.muteArgs, builder: (column) => column);

  GeneratedColumn<bool> get autoSendReadReceipts => $composableBuilder(
    column: $table.autoSendReadReceipts,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get autoSendTypingIndicators => $composableBuilder(
    column: $table.autoSendTypingIndicators,
    builder: (column) => column,
  );

  GeneratedColumn<String> get textFieldText => $composableBuilder(
    column: $table.textFieldText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get textFieldRuns => $composableBuilder(
    column: $table.textFieldRuns,
    builder: (column) => column,
  );

  GeneratedColumn<String> get textFieldAttachmentsJson => $composableBuilder(
    column: $table.textFieldAttachmentsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get latestMessageId => $composableBuilder(
    column: $table.latestMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get latestMessageDate => $composableBuilder(
    column: $table.latestMessageDate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get lockChatName => $composableBuilder(
    column: $table.lockChatName,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get lockChatIcon => $composableBuilder(
    column: $table.lockChatIcon,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastReadMessageGuid => $composableBuilder(
    column: $table.lastReadMessageGuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customThemeLight => $composableBuilder(
    column: $table.customThemeLight,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customThemeDark => $composableBuilder(
    column: $table.customThemeDark,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customAvatarPath => $composableBuilder(
    column: $table.customAvatarPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customBackgroundPath => $composableBuilder(
    column: $table.customBackgroundPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get wallpaperType => $composableBuilder(
    column: $table.wallpaperType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dynamicWallpaperId => $composableBuilder(
    column: $table.dynamicWallpaperId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dynamicWallpaperConfig => $composableBuilder(
    column: $table.dynamicWallpaperConfig,
    builder: (column) => column,
  );

  GeneratedColumn<String> get knownGroupPhotoGuid => $composableBuilder(
    column: $table.knownGroupPhotoGuid,
    builder: (column) => column,
  );

  Expression<T> messagesTableRefs<T extends Object>(
    Expression<T> Function($$MessagesTableTableAnnotationComposer a) f,
  ) {
    final $$MessagesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.chatId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ChatsTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ChatsTableTable,
          ChatRow,
          $$ChatsTableTableFilterComposer,
          $$ChatsTableTableOrderingComposer,
          $$ChatsTableTableAnnotationComposer,
          $$ChatsTableTableCreateCompanionBuilder,
          $$ChatsTableTableUpdateCompanionBuilder,
          (ChatRow, $$ChatsTableTableReferences),
          ChatRow,
          PrefetchHooks Function({bool messagesTableRefs})
        > {
  $$ChatsTableTableTableManager(_$AppDatabase db, $ChatsTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<String?> chatIdentifier = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> style = const Value.absent(),
                Value<bool> isArchived = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<int?> pinIndex = const Value.absent(),
                Value<bool> hasUnreadMessage = const Value.absent(),
                Value<String?> muteType = const Value.absent(),
                Value<String?> muteArgs = const Value.absent(),
                Value<bool?> autoSendReadReceipts = const Value.absent(),
                Value<bool?> autoSendTypingIndicators = const Value.absent(),
                Value<String?> textFieldText = const Value.absent(),
                Value<String?> textFieldRuns = const Value.absent(),
                Value<String> textFieldAttachmentsJson = const Value.absent(),
                Value<int?> latestMessageId = const Value.absent(),
                Value<int?> latestMessageDate = const Value.absent(),
                Value<int?> dateDeleted = const Value.absent(),
                Value<bool> lockChatName = const Value.absent(),
                Value<bool> lockChatIcon = const Value.absent(),
                Value<String?> lastReadMessageGuid = const Value.absent(),
                Value<String?> customThemeLight = const Value.absent(),
                Value<String?> customThemeDark = const Value.absent(),
                Value<String?> customAvatarPath = const Value.absent(),
                Value<String?> customBackgroundPath = const Value.absent(),
                Value<String?> wallpaperType = const Value.absent(),
                Value<String?> dynamicWallpaperId = const Value.absent(),
                Value<String?> dynamicWallpaperConfig = const Value.absent(),
                Value<String?> knownGroupPhotoGuid = const Value.absent(),
              }) => ChatsTableCompanion(
                id: id,
                guid: guid,
                chatIdentifier: chatIdentifier,
                displayName: displayName,
                style: style,
                isArchived: isArchived,
                isPinned: isPinned,
                pinIndex: pinIndex,
                hasUnreadMessage: hasUnreadMessage,
                muteType: muteType,
                muteArgs: muteArgs,
                autoSendReadReceipts: autoSendReadReceipts,
                autoSendTypingIndicators: autoSendTypingIndicators,
                textFieldText: textFieldText,
                textFieldRuns: textFieldRuns,
                textFieldAttachmentsJson: textFieldAttachmentsJson,
                latestMessageId: latestMessageId,
                latestMessageDate: latestMessageDate,
                dateDeleted: dateDeleted,
                lockChatName: lockChatName,
                lockChatIcon: lockChatIcon,
                lastReadMessageGuid: lastReadMessageGuid,
                customThemeLight: customThemeLight,
                customThemeDark: customThemeDark,
                customAvatarPath: customAvatarPath,
                customBackgroundPath: customBackgroundPath,
                wallpaperType: wallpaperType,
                dynamicWallpaperId: dynamicWallpaperId,
                dynamicWallpaperConfig: dynamicWallpaperConfig,
                knownGroupPhotoGuid: knownGroupPhotoGuid,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String guid,
                Value<String?> chatIdentifier = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> style = const Value.absent(),
                Value<bool> isArchived = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<int?> pinIndex = const Value.absent(),
                Value<bool> hasUnreadMessage = const Value.absent(),
                Value<String?> muteType = const Value.absent(),
                Value<String?> muteArgs = const Value.absent(),
                Value<bool?> autoSendReadReceipts = const Value.absent(),
                Value<bool?> autoSendTypingIndicators = const Value.absent(),
                Value<String?> textFieldText = const Value.absent(),
                Value<String?> textFieldRuns = const Value.absent(),
                Value<String> textFieldAttachmentsJson = const Value.absent(),
                Value<int?> latestMessageId = const Value.absent(),
                Value<int?> latestMessageDate = const Value.absent(),
                Value<int?> dateDeleted = const Value.absent(),
                Value<bool> lockChatName = const Value.absent(),
                Value<bool> lockChatIcon = const Value.absent(),
                Value<String?> lastReadMessageGuid = const Value.absent(),
                Value<String?> customThemeLight = const Value.absent(),
                Value<String?> customThemeDark = const Value.absent(),
                Value<String?> customAvatarPath = const Value.absent(),
                Value<String?> customBackgroundPath = const Value.absent(),
                Value<String?> wallpaperType = const Value.absent(),
                Value<String?> dynamicWallpaperId = const Value.absent(),
                Value<String?> dynamicWallpaperConfig = const Value.absent(),
                Value<String?> knownGroupPhotoGuid = const Value.absent(),
              }) => ChatsTableCompanion.insert(
                id: id,
                guid: guid,
                chatIdentifier: chatIdentifier,
                displayName: displayName,
                style: style,
                isArchived: isArchived,
                isPinned: isPinned,
                pinIndex: pinIndex,
                hasUnreadMessage: hasUnreadMessage,
                muteType: muteType,
                muteArgs: muteArgs,
                autoSendReadReceipts: autoSendReadReceipts,
                autoSendTypingIndicators: autoSendTypingIndicators,
                textFieldText: textFieldText,
                textFieldRuns: textFieldRuns,
                textFieldAttachmentsJson: textFieldAttachmentsJson,
                latestMessageId: latestMessageId,
                latestMessageDate: latestMessageDate,
                dateDeleted: dateDeleted,
                lockChatName: lockChatName,
                lockChatIcon: lockChatIcon,
                lastReadMessageGuid: lastReadMessageGuid,
                customThemeLight: customThemeLight,
                customThemeDark: customThemeDark,
                customAvatarPath: customAvatarPath,
                customBackgroundPath: customBackgroundPath,
                wallpaperType: wallpaperType,
                dynamicWallpaperId: dynamicWallpaperId,
                dynamicWallpaperConfig: dynamicWallpaperConfig,
                knownGroupPhotoGuid: knownGroupPhotoGuid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChatsTableTable, ChatRow>(table),
                  $$ChatsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({messagesTableRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (messagesTableRefs) db.messagesTable,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (messagesTableRefs)
                    await $_getPrefetchedDataByColumns<
                      ChatRow,
                      $ChatsTableTable,
                      MessageRow,
                      $MessagesTableTable
                    >(
                      currentTable: table,
                      referencedTable: $$ChatsTableTableReferences
                          ._messagesTableRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$ChatsTableTableReferences(
                            db,
                            table,
                            p0,
                          ).messagesTableRefs,
                      currentColumn: 'id',
                      referencedColumn: 'chat_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$ChatsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ChatsTableTable,
      ChatRow,
      $$ChatsTableTableFilterComposer,
      $$ChatsTableTableOrderingComposer,
      $$ChatsTableTableAnnotationComposer,
      $$ChatsTableTableCreateCompanionBuilder,
      $$ChatsTableTableUpdateCompanionBuilder,
      (ChatRow, $$ChatsTableTableReferences),
      ChatRow,
      PrefetchHooks Function({bool messagesTableRefs})
    >;
typedef $$HandlesTableTableCreateCompanionBuilder =
    HandlesTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      required String uniqueAddressAndService,
      required String address,
      Value<String?> formattedAddress,
      Value<String> service,
      Value<String?> country,
      Value<String?> defaultEmail,
      Value<String?> defaultPhone,
      Value<String?> color,
    });
typedef $$HandlesTableTableUpdateCompanionBuilder =
    HandlesTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      Value<String> uniqueAddressAndService,
      Value<String> address,
      Value<String?> formattedAddress,
      Value<String> service,
      Value<String?> country,
      Value<String?> defaultEmail,
      Value<String?> defaultPhone,
      Value<String?> color,
    });

final class $$HandlesTableTableReferences
    extends BaseReferences<_$AppDatabase, $HandlesTableTable, HandleRow> {
  $$HandlesTableTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ChatHandlesTableTable, List<ChatHandleRow>>
  _chatHandlesTableRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.chatHandlesTable,
    aliasName: 'handles__id__chat_handles__handle_id',
  );

  $$ChatHandlesTableTableProcessedTableManager get chatHandlesTableRefs {
    final manager = $$ChatHandlesTableTableTableManager(
      $_db,
      $_db.chatHandlesTable,
    ).filter((f) => f.handleId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _chatHandlesTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ContactHandlesTableTable, List<ContactHandleRow>>
  _contactHandlesTableRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.contactHandlesTable,
        aliasName: 'handles__id__contact_handles__handle_id',
      );

  $$ContactHandlesTableTableProcessedTableManager get contactHandlesTableRefs {
    final manager = $$ContactHandlesTableTableTableManager(
      $_db,
      $_db.contactHandlesTable,
    ).filter((f) => f.handleId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _contactHandlesTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$HandlesTableTableFilterComposer
    extends Composer<_$AppDatabase, $HandlesTableTable> {
  $$HandlesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uniqueAddressAndService => $composableBuilder(
    column: $table.uniqueAddressAndService,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get formattedAddress => $composableBuilder(
    column: $table.formattedAddress,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get service => $composableBuilder(
    column: $table.service,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get country => $composableBuilder(
    column: $table.country,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultEmail => $composableBuilder(
    column: $table.defaultEmail,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultPhone => $composableBuilder(
    column: $table.defaultPhone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> chatHandlesTableRefs(
    Expression<bool> Function($$ChatHandlesTableTableFilterComposer f) f,
  ) {
    final $$ChatHandlesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chatHandlesTable,
      getReferencedColumn: (t) => t.handleId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChatHandlesTableTableFilterComposer(
            $db: $db,
            $table: $db.chatHandlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> contactHandlesTableRefs(
    Expression<bool> Function($$ContactHandlesTableTableFilterComposer f) f,
  ) {
    final $$ContactHandlesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.contactHandlesTable,
      getReferencedColumn: (t) => t.handleId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ContactHandlesTableTableFilterComposer(
            $db: $db,
            $table: $db.contactHandlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$HandlesTableTableOrderingComposer
    extends Composer<_$AppDatabase, $HandlesTableTable> {
  $$HandlesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uniqueAddressAndService => $composableBuilder(
    column: $table.uniqueAddressAndService,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get formattedAddress => $composableBuilder(
    column: $table.formattedAddress,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get service => $composableBuilder(
    column: $table.service,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get country => $composableBuilder(
    column: $table.country,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultEmail => $composableBuilder(
    column: $table.defaultEmail,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultPhone => $composableBuilder(
    column: $table.defaultPhone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HandlesTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $HandlesTableTable> {
  $$HandlesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get uniqueAddressAndService => $composableBuilder(
    column: $table.uniqueAddressAndService,
    builder: (column) => column,
  );

  GeneratedColumn<String> get address =>
      $composableBuilder(column: $table.address, builder: (column) => column);

  GeneratedColumn<String> get formattedAddress => $composableBuilder(
    column: $table.formattedAddress,
    builder: (column) => column,
  );

  GeneratedColumn<String> get service =>
      $composableBuilder(column: $table.service, builder: (column) => column);

  GeneratedColumn<String> get country =>
      $composableBuilder(column: $table.country, builder: (column) => column);

  GeneratedColumn<String> get defaultEmail => $composableBuilder(
    column: $table.defaultEmail,
    builder: (column) => column,
  );

  GeneratedColumn<String> get defaultPhone => $composableBuilder(
    column: $table.defaultPhone,
    builder: (column) => column,
  );

  GeneratedColumn<String> get color =>
      $composableBuilder(column: $table.color, builder: (column) => column);

  Expression<T> chatHandlesTableRefs<T extends Object>(
    Expression<T> Function($$ChatHandlesTableTableAnnotationComposer a) f,
  ) {
    final $$ChatHandlesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chatHandlesTable,
      getReferencedColumn: (t) => t.handleId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChatHandlesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.chatHandlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> contactHandlesTableRefs<T extends Object>(
    Expression<T> Function($$ContactHandlesTableTableAnnotationComposer a) f,
  ) {
    final $$ContactHandlesTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.contactHandlesTable,
          getReferencedColumn: (t) => t.handleId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ContactHandlesTableTableAnnotationComposer(
                $db: $db,
                $table: $db.contactHandlesTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$HandlesTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $HandlesTableTable,
          HandleRow,
          $$HandlesTableTableFilterComposer,
          $$HandlesTableTableOrderingComposer,
          $$HandlesTableTableAnnotationComposer,
          $$HandlesTableTableCreateCompanionBuilder,
          $$HandlesTableTableUpdateCompanionBuilder,
          (HandleRow, $$HandlesTableTableReferences),
          HandleRow,
          PrefetchHooks Function({
            bool chatHandlesTableRefs,
            bool contactHandlesTableRefs,
          })
        > {
  $$HandlesTableTableTableManager(_$AppDatabase db, $HandlesTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HandlesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HandlesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HandlesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                Value<String> uniqueAddressAndService = const Value.absent(),
                Value<String> address = const Value.absent(),
                Value<String?> formattedAddress = const Value.absent(),
                Value<String> service = const Value.absent(),
                Value<String?> country = const Value.absent(),
                Value<String?> defaultEmail = const Value.absent(),
                Value<String?> defaultPhone = const Value.absent(),
                Value<String?> color = const Value.absent(),
              }) => HandlesTableCompanion(
                id: id,
                originalRowid: originalRowid,
                uniqueAddressAndService: uniqueAddressAndService,
                address: address,
                formattedAddress: formattedAddress,
                service: service,
                country: country,
                defaultEmail: defaultEmail,
                defaultPhone: defaultPhone,
                color: color,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                required String uniqueAddressAndService,
                required String address,
                Value<String?> formattedAddress = const Value.absent(),
                Value<String> service = const Value.absent(),
                Value<String?> country = const Value.absent(),
                Value<String?> defaultEmail = const Value.absent(),
                Value<String?> defaultPhone = const Value.absent(),
                Value<String?> color = const Value.absent(),
              }) => HandlesTableCompanion.insert(
                id: id,
                originalRowid: originalRowid,
                uniqueAddressAndService: uniqueAddressAndService,
                address: address,
                formattedAddress: formattedAddress,
                service: service,
                country: country,
                defaultEmail: defaultEmail,
                defaultPhone: defaultPhone,
                color: color,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HandlesTableTable, HandleRow>(table),
                  $$HandlesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                chatHandlesTableRefs = false,
                contactHandlesTableRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (chatHandlesTableRefs) db.chatHandlesTable,
                    if (contactHandlesTableRefs) db.contactHandlesTable,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (chatHandlesTableRefs)
                        await $_getPrefetchedDataByColumns<
                          HandleRow,
                          $HandlesTableTable,
                          ChatHandleRow,
                          $ChatHandlesTableTable
                        >(
                          currentTable: table,
                          referencedTable: $$HandlesTableTableReferences
                              ._chatHandlesTableRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$HandlesTableTableReferences(
                                db,
                                table,
                                p0,
                              ).chatHandlesTableRefs,
                          currentColumn: 'id',
                          referencedColumn: 'handle_id',
                          typedResults: items,
                        ),
                      if (contactHandlesTableRefs)
                        await $_getPrefetchedDataByColumns<
                          HandleRow,
                          $HandlesTableTable,
                          ContactHandleRow,
                          $ContactHandlesTableTable
                        >(
                          currentTable: table,
                          referencedTable: $$HandlesTableTableReferences
                              ._contactHandlesTableRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$HandlesTableTableReferences(
                                db,
                                table,
                                p0,
                              ).contactHandlesTableRefs,
                          currentColumn: 'id',
                          referencedColumn: 'handle_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$HandlesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $HandlesTableTable,
      HandleRow,
      $$HandlesTableTableFilterComposer,
      $$HandlesTableTableOrderingComposer,
      $$HandlesTableTableAnnotationComposer,
      $$HandlesTableTableCreateCompanionBuilder,
      $$HandlesTableTableUpdateCompanionBuilder,
      (HandleRow, $$HandlesTableTableReferences),
      HandleRow,
      PrefetchHooks Function({
        bool chatHandlesTableRefs,
        bool contactHandlesTableRefs,
      })
    >;
typedef $$MessagesTableTableCreateCompanionBuilder =
    MessagesTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      Value<String?> guid,
      Value<int?> chatId,
      Value<int?> handleId,
      Value<int?> handleFk,
      Value<int?> otherHandle,
      Value<String?> messageText,
      Value<String?> subject,
      Value<String?> country,
      Value<int?> dateCreated,
      Value<int?> dateRead,
      Value<int?> dateDelivered,
      Value<bool> isDelivered,
      Value<bool> isFromMe,
      Value<bool> hasDdResults,
      Value<int?> datePlayed,
      Value<bool> hasEffectPlayed,
      Value<int?> itemType,
      Value<String?> groupTitle,
      Value<int?> groupActionType,
      Value<String?> balloonBundleId,
      Value<String?> associatedMessageGuid,
      Value<int?> associatedMessagePart,
      Value<String?> associatedMessageType,
      Value<String?> associatedMessageEmoji,
      Value<String?> expressiveSendStyleId,
      Value<int?> scheduleType,
      Value<int?> scheduleState,
      Value<bool> hasAttachments,
      Value<bool> hasReactions,
      Value<int?> dateDeleted,
      Value<String?> threadOriginatorGuid,
      Value<String?> threadOriginatorPart,
      Value<bool?> bigEmoji,
      Value<bool> hasApplePayloadData,
      Value<int?> dateEdited,
      Value<bool> wasDeliveredQuietly,
      Value<bool> didNotifyRecipient,
      Value<bool> isBookmarked,
      Value<int> error,
      Value<String?> errorMessage,
      Value<String?> attributedBodyJson,
      Value<String?> messageSummaryInfoJson,
      Value<String?> payloadDataJson,
      Value<String?> metadataJson,
    });
typedef $$MessagesTableTableUpdateCompanionBuilder =
    MessagesTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      Value<String?> guid,
      Value<int?> chatId,
      Value<int?> handleId,
      Value<int?> handleFk,
      Value<int?> otherHandle,
      Value<String?> messageText,
      Value<String?> subject,
      Value<String?> country,
      Value<int?> dateCreated,
      Value<int?> dateRead,
      Value<int?> dateDelivered,
      Value<bool> isDelivered,
      Value<bool> isFromMe,
      Value<bool> hasDdResults,
      Value<int?> datePlayed,
      Value<bool> hasEffectPlayed,
      Value<int?> itemType,
      Value<String?> groupTitle,
      Value<int?> groupActionType,
      Value<String?> balloonBundleId,
      Value<String?> associatedMessageGuid,
      Value<int?> associatedMessagePart,
      Value<String?> associatedMessageType,
      Value<String?> associatedMessageEmoji,
      Value<String?> expressiveSendStyleId,
      Value<int?> scheduleType,
      Value<int?> scheduleState,
      Value<bool> hasAttachments,
      Value<bool> hasReactions,
      Value<int?> dateDeleted,
      Value<String?> threadOriginatorGuid,
      Value<String?> threadOriginatorPart,
      Value<bool?> bigEmoji,
      Value<bool> hasApplePayloadData,
      Value<int?> dateEdited,
      Value<bool> wasDeliveredQuietly,
      Value<bool> didNotifyRecipient,
      Value<bool> isBookmarked,
      Value<int> error,
      Value<String?> errorMessage,
      Value<String?> attributedBodyJson,
      Value<String?> messageSummaryInfoJson,
      Value<String?> payloadDataJson,
      Value<String?> metadataJson,
    });

final class $$MessagesTableTableReferences
    extends BaseReferences<_$AppDatabase, $MessagesTableTable, MessageRow> {
  $$MessagesTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ChatsTableTable _chatIdTable(_$AppDatabase db) =>
      db.chatsTable.createAlias('messages__chat_id__chats__id');

  $$ChatsTableTableProcessedTableManager? get chatId {
    final $_column = $_itemColumn<int>('chat_id');
    if ($_column == null) return null;
    final manager = $$ChatsTableTableTableManager(
      $_db,
      $_db.chatsTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chatIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$AttachmentsTableTable, List<AttachmentRow>>
  _attachmentsTableRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.attachmentsTable,
    aliasName: 'messages__id__attachments__message_id',
  );

  $$AttachmentsTableTableProcessedTableManager get attachmentsTableRefs {
    final manager = $$AttachmentsTableTableTableManager(
      $_db,
      $_db.attachmentsTable,
    ).filter((f) => f.messageId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _attachmentsTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$MessagesTableTableFilterComposer
    extends Composer<_$AppDatabase, $MessagesTableTable> {
  $$MessagesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get handleId => $composableBuilder(
    column: $table.handleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get handleFk => $composableBuilder(
    column: $table.handleFk,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get otherHandle => $composableBuilder(
    column: $table.otherHandle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get messageText => $composableBuilder(
    column: $table.messageText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get country => $composableBuilder(
    column: $table.country,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateCreated => $composableBuilder(
    column: $table.dateCreated,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateRead => $composableBuilder(
    column: $table.dateRead,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateDelivered => $composableBuilder(
    column: $table.dateDelivered,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDelivered => $composableBuilder(
    column: $table.isDelivered,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isFromMe => $composableBuilder(
    column: $table.isFromMe,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasDdResults => $composableBuilder(
    column: $table.hasDdResults,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get datePlayed => $composableBuilder(
    column: $table.datePlayed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasEffectPlayed => $composableBuilder(
    column: $table.hasEffectPlayed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get groupTitle => $composableBuilder(
    column: $table.groupTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get groupActionType => $composableBuilder(
    column: $table.groupActionType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get balloonBundleId => $composableBuilder(
    column: $table.balloonBundleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get associatedMessageGuid => $composableBuilder(
    column: $table.associatedMessageGuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get associatedMessagePart => $composableBuilder(
    column: $table.associatedMessagePart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get associatedMessageType => $composableBuilder(
    column: $table.associatedMessageType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get associatedMessageEmoji => $composableBuilder(
    column: $table.associatedMessageEmoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get expressiveSendStyleId => $composableBuilder(
    column: $table.expressiveSendStyleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scheduleType => $composableBuilder(
    column: $table.scheduleType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scheduleState => $composableBuilder(
    column: $table.scheduleState,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasReactions => $composableBuilder(
    column: $table.hasReactions,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadOriginatorGuid => $composableBuilder(
    column: $table.threadOriginatorGuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadOriginatorPart => $composableBuilder(
    column: $table.threadOriginatorPart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get bigEmoji => $composableBuilder(
    column: $table.bigEmoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasApplePayloadData => $composableBuilder(
    column: $table.hasApplePayloadData,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateEdited => $composableBuilder(
    column: $table.dateEdited,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get wasDeliveredQuietly => $composableBuilder(
    column: $table.wasDeliveredQuietly,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get didNotifyRecipient => $composableBuilder(
    column: $table.didNotifyRecipient,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isBookmarked => $composableBuilder(
    column: $table.isBookmarked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get attributedBodyJson => $composableBuilder(
    column: $table.attributedBodyJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get messageSummaryInfoJson => $composableBuilder(
    column: $table.messageSummaryInfoJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadDataJson => $composableBuilder(
    column: $table.payloadDataJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );

  $$ChatsTableTableFilterComposer get chatId {
    final $$ChatsTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chatId,
      referencedTable: $db.chatsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChatsTableTableFilterComposer(
            $db: $db,
            $table: $db.chatsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> attachmentsTableRefs(
    Expression<bool> Function($$AttachmentsTableTableFilterComposer f) f,
  ) {
    final $$AttachmentsTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachmentsTable,
      getReferencedColumn: (t) => t.messageId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableTableFilterComposer(
            $db: $db,
            $table: $db.attachmentsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$MessagesTableTableOrderingComposer
    extends Composer<_$AppDatabase, $MessagesTableTable> {
  $$MessagesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get handleId => $composableBuilder(
    column: $table.handleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get handleFk => $composableBuilder(
    column: $table.handleFk,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get otherHandle => $composableBuilder(
    column: $table.otherHandle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get messageText => $composableBuilder(
    column: $table.messageText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get country => $composableBuilder(
    column: $table.country,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateCreated => $composableBuilder(
    column: $table.dateCreated,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateRead => $composableBuilder(
    column: $table.dateRead,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateDelivered => $composableBuilder(
    column: $table.dateDelivered,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDelivered => $composableBuilder(
    column: $table.isDelivered,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isFromMe => $composableBuilder(
    column: $table.isFromMe,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasDdResults => $composableBuilder(
    column: $table.hasDdResults,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get datePlayed => $composableBuilder(
    column: $table.datePlayed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasEffectPlayed => $composableBuilder(
    column: $table.hasEffectPlayed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get groupTitle => $composableBuilder(
    column: $table.groupTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get groupActionType => $composableBuilder(
    column: $table.groupActionType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get balloonBundleId => $composableBuilder(
    column: $table.balloonBundleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get associatedMessageGuid => $composableBuilder(
    column: $table.associatedMessageGuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get associatedMessagePart => $composableBuilder(
    column: $table.associatedMessagePart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get associatedMessageType => $composableBuilder(
    column: $table.associatedMessageType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get associatedMessageEmoji => $composableBuilder(
    column: $table.associatedMessageEmoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get expressiveSendStyleId => $composableBuilder(
    column: $table.expressiveSendStyleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scheduleType => $composableBuilder(
    column: $table.scheduleType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scheduleState => $composableBuilder(
    column: $table.scheduleState,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasReactions => $composableBuilder(
    column: $table.hasReactions,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadOriginatorGuid => $composableBuilder(
    column: $table.threadOriginatorGuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadOriginatorPart => $composableBuilder(
    column: $table.threadOriginatorPart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get bigEmoji => $composableBuilder(
    column: $table.bigEmoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasApplePayloadData => $composableBuilder(
    column: $table.hasApplePayloadData,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateEdited => $composableBuilder(
    column: $table.dateEdited,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get wasDeliveredQuietly => $composableBuilder(
    column: $table.wasDeliveredQuietly,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get didNotifyRecipient => $composableBuilder(
    column: $table.didNotifyRecipient,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isBookmarked => $composableBuilder(
    column: $table.isBookmarked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get attributedBodyJson => $composableBuilder(
    column: $table.attributedBodyJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get messageSummaryInfoJson => $composableBuilder(
    column: $table.messageSummaryInfoJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadDataJson => $composableBuilder(
    column: $table.payloadDataJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );

  $$ChatsTableTableOrderingComposer get chatId {
    final $$ChatsTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chatId,
      referencedTable: $db.chatsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChatsTableTableOrderingComposer(
            $db: $db,
            $table: $db.chatsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$MessagesTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $MessagesTableTable> {
  $$MessagesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<int> get handleId =>
      $composableBuilder(column: $table.handleId, builder: (column) => column);

  GeneratedColumn<int> get handleFk =>
      $composableBuilder(column: $table.handleFk, builder: (column) => column);

  GeneratedColumn<int> get otherHandle => $composableBuilder(
    column: $table.otherHandle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get messageText => $composableBuilder(
    column: $table.messageText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get subject =>
      $composableBuilder(column: $table.subject, builder: (column) => column);

  GeneratedColumn<String> get country =>
      $composableBuilder(column: $table.country, builder: (column) => column);

  GeneratedColumn<int> get dateCreated => $composableBuilder(
    column: $table.dateCreated,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dateRead =>
      $composableBuilder(column: $table.dateRead, builder: (column) => column);

  GeneratedColumn<int> get dateDelivered => $composableBuilder(
    column: $table.dateDelivered,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDelivered => $composableBuilder(
    column: $table.isDelivered,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isFromMe =>
      $composableBuilder(column: $table.isFromMe, builder: (column) => column);

  GeneratedColumn<bool> get hasDdResults => $composableBuilder(
    column: $table.hasDdResults,
    builder: (column) => column,
  );

  GeneratedColumn<int> get datePlayed => $composableBuilder(
    column: $table.datePlayed,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get hasEffectPlayed => $composableBuilder(
    column: $table.hasEffectPlayed,
    builder: (column) => column,
  );

  GeneratedColumn<int> get itemType =>
      $composableBuilder(column: $table.itemType, builder: (column) => column);

  GeneratedColumn<String> get groupTitle => $composableBuilder(
    column: $table.groupTitle,
    builder: (column) => column,
  );

  GeneratedColumn<int> get groupActionType => $composableBuilder(
    column: $table.groupActionType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get balloonBundleId => $composableBuilder(
    column: $table.balloonBundleId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get associatedMessageGuid => $composableBuilder(
    column: $table.associatedMessageGuid,
    builder: (column) => column,
  );

  GeneratedColumn<int> get associatedMessagePart => $composableBuilder(
    column: $table.associatedMessagePart,
    builder: (column) => column,
  );

  GeneratedColumn<String> get associatedMessageType => $composableBuilder(
    column: $table.associatedMessageType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get associatedMessageEmoji => $composableBuilder(
    column: $table.associatedMessageEmoji,
    builder: (column) => column,
  );

  GeneratedColumn<String> get expressiveSendStyleId => $composableBuilder(
    column: $table.expressiveSendStyleId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get scheduleType => $composableBuilder(
    column: $table.scheduleType,
    builder: (column) => column,
  );

  GeneratedColumn<int> get scheduleState => $composableBuilder(
    column: $table.scheduleState,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get hasAttachments => $composableBuilder(
    column: $table.hasAttachments,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get hasReactions => $composableBuilder(
    column: $table.hasReactions,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dateDeleted => $composableBuilder(
    column: $table.dateDeleted,
    builder: (column) => column,
  );

  GeneratedColumn<String> get threadOriginatorGuid => $composableBuilder(
    column: $table.threadOriginatorGuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get threadOriginatorPart => $composableBuilder(
    column: $table.threadOriginatorPart,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get bigEmoji =>
      $composableBuilder(column: $table.bigEmoji, builder: (column) => column);

  GeneratedColumn<bool> get hasApplePayloadData => $composableBuilder(
    column: $table.hasApplePayloadData,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dateEdited => $composableBuilder(
    column: $table.dateEdited,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get wasDeliveredQuietly => $composableBuilder(
    column: $table.wasDeliveredQuietly,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get didNotifyRecipient => $composableBuilder(
    column: $table.didNotifyRecipient,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isBookmarked => $composableBuilder(
    column: $table.isBookmarked,
    builder: (column) => column,
  );

  GeneratedColumn<int> get error =>
      $composableBuilder(column: $table.error, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<String> get attributedBodyJson => $composableBuilder(
    column: $table.attributedBodyJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get messageSummaryInfoJson => $composableBuilder(
    column: $table.messageSummaryInfoJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadDataJson => $composableBuilder(
    column: $table.payloadDataJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );

  $$ChatsTableTableAnnotationComposer get chatId {
    final $$ChatsTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chatId,
      referencedTable: $db.chatsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChatsTableTableAnnotationComposer(
            $db: $db,
            $table: $db.chatsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> attachmentsTableRefs<T extends Object>(
    Expression<T> Function($$AttachmentsTableTableAnnotationComposer a) f,
  ) {
    final $$AttachmentsTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachmentsTable,
      getReferencedColumn: (t) => t.messageId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableTableAnnotationComposer(
            $db: $db,
            $table: $db.attachmentsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$MessagesTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MessagesTableTable,
          MessageRow,
          $$MessagesTableTableFilterComposer,
          $$MessagesTableTableOrderingComposer,
          $$MessagesTableTableAnnotationComposer,
          $$MessagesTableTableCreateCompanionBuilder,
          $$MessagesTableTableUpdateCompanionBuilder,
          (MessageRow, $$MessagesTableTableReferences),
          MessageRow,
          PrefetchHooks Function({bool chatId, bool attachmentsTableRefs})
        > {
  $$MessagesTableTableTableManager(_$AppDatabase db, $MessagesTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                Value<String?> guid = const Value.absent(),
                Value<int?> chatId = const Value.absent(),
                Value<int?> handleId = const Value.absent(),
                Value<int?> handleFk = const Value.absent(),
                Value<int?> otherHandle = const Value.absent(),
                Value<String?> messageText = const Value.absent(),
                Value<String?> subject = const Value.absent(),
                Value<String?> country = const Value.absent(),
                Value<int?> dateCreated = const Value.absent(),
                Value<int?> dateRead = const Value.absent(),
                Value<int?> dateDelivered = const Value.absent(),
                Value<bool> isDelivered = const Value.absent(),
                Value<bool> isFromMe = const Value.absent(),
                Value<bool> hasDdResults = const Value.absent(),
                Value<int?> datePlayed = const Value.absent(),
                Value<bool> hasEffectPlayed = const Value.absent(),
                Value<int?> itemType = const Value.absent(),
                Value<String?> groupTitle = const Value.absent(),
                Value<int?> groupActionType = const Value.absent(),
                Value<String?> balloonBundleId = const Value.absent(),
                Value<String?> associatedMessageGuid = const Value.absent(),
                Value<int?> associatedMessagePart = const Value.absent(),
                Value<String?> associatedMessageType = const Value.absent(),
                Value<String?> associatedMessageEmoji = const Value.absent(),
                Value<String?> expressiveSendStyleId = const Value.absent(),
                Value<int?> scheduleType = const Value.absent(),
                Value<int?> scheduleState = const Value.absent(),
                Value<bool> hasAttachments = const Value.absent(),
                Value<bool> hasReactions = const Value.absent(),
                Value<int?> dateDeleted = const Value.absent(),
                Value<String?> threadOriginatorGuid = const Value.absent(),
                Value<String?> threadOriginatorPart = const Value.absent(),
                Value<bool?> bigEmoji = const Value.absent(),
                Value<bool> hasApplePayloadData = const Value.absent(),
                Value<int?> dateEdited = const Value.absent(),
                Value<bool> wasDeliveredQuietly = const Value.absent(),
                Value<bool> didNotifyRecipient = const Value.absent(),
                Value<bool> isBookmarked = const Value.absent(),
                Value<int> error = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<String?> attributedBodyJson = const Value.absent(),
                Value<String?> messageSummaryInfoJson = const Value.absent(),
                Value<String?> payloadDataJson = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
              }) => MessagesTableCompanion(
                id: id,
                originalRowid: originalRowid,
                guid: guid,
                chatId: chatId,
                handleId: handleId,
                handleFk: handleFk,
                otherHandle: otherHandle,
                messageText: messageText,
                subject: subject,
                country: country,
                dateCreated: dateCreated,
                dateRead: dateRead,
                dateDelivered: dateDelivered,
                isDelivered: isDelivered,
                isFromMe: isFromMe,
                hasDdResults: hasDdResults,
                datePlayed: datePlayed,
                hasEffectPlayed: hasEffectPlayed,
                itemType: itemType,
                groupTitle: groupTitle,
                groupActionType: groupActionType,
                balloonBundleId: balloonBundleId,
                associatedMessageGuid: associatedMessageGuid,
                associatedMessagePart: associatedMessagePart,
                associatedMessageType: associatedMessageType,
                associatedMessageEmoji: associatedMessageEmoji,
                expressiveSendStyleId: expressiveSendStyleId,
                scheduleType: scheduleType,
                scheduleState: scheduleState,
                hasAttachments: hasAttachments,
                hasReactions: hasReactions,
                dateDeleted: dateDeleted,
                threadOriginatorGuid: threadOriginatorGuid,
                threadOriginatorPart: threadOriginatorPart,
                bigEmoji: bigEmoji,
                hasApplePayloadData: hasApplePayloadData,
                dateEdited: dateEdited,
                wasDeliveredQuietly: wasDeliveredQuietly,
                didNotifyRecipient: didNotifyRecipient,
                isBookmarked: isBookmarked,
                error: error,
                errorMessage: errorMessage,
                attributedBodyJson: attributedBodyJson,
                messageSummaryInfoJson: messageSummaryInfoJson,
                payloadDataJson: payloadDataJson,
                metadataJson: metadataJson,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                Value<String?> guid = const Value.absent(),
                Value<int?> chatId = const Value.absent(),
                Value<int?> handleId = const Value.absent(),
                Value<int?> handleFk = const Value.absent(),
                Value<int?> otherHandle = const Value.absent(),
                Value<String?> messageText = const Value.absent(),
                Value<String?> subject = const Value.absent(),
                Value<String?> country = const Value.absent(),
                Value<int?> dateCreated = const Value.absent(),
                Value<int?> dateRead = const Value.absent(),
                Value<int?> dateDelivered = const Value.absent(),
                Value<bool> isDelivered = const Value.absent(),
                Value<bool> isFromMe = const Value.absent(),
                Value<bool> hasDdResults = const Value.absent(),
                Value<int?> datePlayed = const Value.absent(),
                Value<bool> hasEffectPlayed = const Value.absent(),
                Value<int?> itemType = const Value.absent(),
                Value<String?> groupTitle = const Value.absent(),
                Value<int?> groupActionType = const Value.absent(),
                Value<String?> balloonBundleId = const Value.absent(),
                Value<String?> associatedMessageGuid = const Value.absent(),
                Value<int?> associatedMessagePart = const Value.absent(),
                Value<String?> associatedMessageType = const Value.absent(),
                Value<String?> associatedMessageEmoji = const Value.absent(),
                Value<String?> expressiveSendStyleId = const Value.absent(),
                Value<int?> scheduleType = const Value.absent(),
                Value<int?> scheduleState = const Value.absent(),
                Value<bool> hasAttachments = const Value.absent(),
                Value<bool> hasReactions = const Value.absent(),
                Value<int?> dateDeleted = const Value.absent(),
                Value<String?> threadOriginatorGuid = const Value.absent(),
                Value<String?> threadOriginatorPart = const Value.absent(),
                Value<bool?> bigEmoji = const Value.absent(),
                Value<bool> hasApplePayloadData = const Value.absent(),
                Value<int?> dateEdited = const Value.absent(),
                Value<bool> wasDeliveredQuietly = const Value.absent(),
                Value<bool> didNotifyRecipient = const Value.absent(),
                Value<bool> isBookmarked = const Value.absent(),
                Value<int> error = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<String?> attributedBodyJson = const Value.absent(),
                Value<String?> messageSummaryInfoJson = const Value.absent(),
                Value<String?> payloadDataJson = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
              }) => MessagesTableCompanion.insert(
                id: id,
                originalRowid: originalRowid,
                guid: guid,
                chatId: chatId,
                handleId: handleId,
                handleFk: handleFk,
                otherHandle: otherHandle,
                messageText: messageText,
                subject: subject,
                country: country,
                dateCreated: dateCreated,
                dateRead: dateRead,
                dateDelivered: dateDelivered,
                isDelivered: isDelivered,
                isFromMe: isFromMe,
                hasDdResults: hasDdResults,
                datePlayed: datePlayed,
                hasEffectPlayed: hasEffectPlayed,
                itemType: itemType,
                groupTitle: groupTitle,
                groupActionType: groupActionType,
                balloonBundleId: balloonBundleId,
                associatedMessageGuid: associatedMessageGuid,
                associatedMessagePart: associatedMessagePart,
                associatedMessageType: associatedMessageType,
                associatedMessageEmoji: associatedMessageEmoji,
                expressiveSendStyleId: expressiveSendStyleId,
                scheduleType: scheduleType,
                scheduleState: scheduleState,
                hasAttachments: hasAttachments,
                hasReactions: hasReactions,
                dateDeleted: dateDeleted,
                threadOriginatorGuid: threadOriginatorGuid,
                threadOriginatorPart: threadOriginatorPart,
                bigEmoji: bigEmoji,
                hasApplePayloadData: hasApplePayloadData,
                dateEdited: dateEdited,
                wasDeliveredQuietly: wasDeliveredQuietly,
                didNotifyRecipient: didNotifyRecipient,
                isBookmarked: isBookmarked,
                error: error,
                errorMessage: errorMessage,
                attributedBodyJson: attributedBodyJson,
                messageSummaryInfoJson: messageSummaryInfoJson,
                payloadDataJson: payloadDataJson,
                metadataJson: metadataJson,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MessagesTableTable, MessageRow>(table),
                  $$MessagesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({chatId = false, attachmentsTableRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (attachmentsTableRefs) db.attachmentsTable,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (chatId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.chatId,
                                    referencedTable:
                                        $$MessagesTableTableReferences
                                            ._chatIdTable(db),
                                    referencedColumn:
                                        $$MessagesTableTableReferences
                                            ._chatIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (attachmentsTableRefs)
                        await $_getPrefetchedDataByColumns<
                          MessageRow,
                          $MessagesTableTable,
                          AttachmentRow,
                          $AttachmentsTableTable
                        >(
                          currentTable: table,
                          referencedTable: $$MessagesTableTableReferences
                              ._attachmentsTableRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$MessagesTableTableReferences(
                                db,
                                table,
                                p0,
                              ).attachmentsTableRefs,
                          currentColumn: 'id',
                          referencedColumn: 'message_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$MessagesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MessagesTableTable,
      MessageRow,
      $$MessagesTableTableFilterComposer,
      $$MessagesTableTableOrderingComposer,
      $$MessagesTableTableAnnotationComposer,
      $$MessagesTableTableCreateCompanionBuilder,
      $$MessagesTableTableUpdateCompanionBuilder,
      (MessageRow, $$MessagesTableTableReferences),
      MessageRow,
      PrefetchHooks Function({bool chatId, bool attachmentsTableRefs})
    >;
typedef $$AttachmentsTableTableCreateCompanionBuilder =
    AttachmentsTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      Value<String?> guid,
      Value<int?> messageId,
      Value<String?> uti,
      Value<String?> mimeType,
      Value<bool?> isOutgoing,
      Value<String?> transferName,
      Value<int?> totalBytes,
      Value<int?> height,
      Value<int?> width,
      Value<String?> webUrl,
      Value<bool> hasLivePhoto,
      Value<bool> isDownloaded,
      Value<String?> metadataJson,
      Value<String?> exifJson,
      Value<String?> stickerPlacementJson,
    });
typedef $$AttachmentsTableTableUpdateCompanionBuilder =
    AttachmentsTableCompanion Function({
      Value<int> id,
      Value<int?> originalRowid,
      Value<String?> guid,
      Value<int?> messageId,
      Value<String?> uti,
      Value<String?> mimeType,
      Value<bool?> isOutgoing,
      Value<String?> transferName,
      Value<int?> totalBytes,
      Value<int?> height,
      Value<int?> width,
      Value<String?> webUrl,
      Value<bool> hasLivePhoto,
      Value<bool> isDownloaded,
      Value<String?> metadataJson,
      Value<String?> exifJson,
      Value<String?> stickerPlacementJson,
    });

final class $$AttachmentsTableTableReferences
    extends
        BaseReferences<_$AppDatabase, $AttachmentsTableTable, AttachmentRow> {
  $$AttachmentsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $MessagesTableTable _messageIdTable(_$AppDatabase db) =>
      db.messagesTable.createAlias('attachments__message_id__messages__id');

  $$MessagesTableTableProcessedTableManager? get messageId {
    final $_column = $_itemColumn<int>('message_id');
    if ($_column == null) return null;
    final manager = $$MessagesTableTableTableManager(
      $_db,
      $_db.messagesTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_messageIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AttachmentsTableTableFilterComposer
    extends Composer<_$AppDatabase, $AttachmentsTableTable> {
  $$AttachmentsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uti => $composableBuilder(
    column: $table.uti,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isOutgoing => $composableBuilder(
    column: $table.isOutgoing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get transferName => $composableBuilder(
    column: $table.transferName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get webUrl => $composableBuilder(
    column: $table.webUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasLivePhoto => $composableBuilder(
    column: $table.hasLivePhoto,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDownloaded => $composableBuilder(
    column: $table.isDownloaded,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exifJson => $composableBuilder(
    column: $table.exifJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stickerPlacementJson => $composableBuilder(
    column: $table.stickerPlacementJson,
    builder: (column) => ColumnFilters(column),
  );

  $$MessagesTableTableFilterComposer get messageId {
    final $$MessagesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableFilterComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableTableOrderingComposer
    extends Composer<_$AppDatabase, $AttachmentsTableTable> {
  $$AttachmentsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uti => $composableBuilder(
    column: $table.uti,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isOutgoing => $composableBuilder(
    column: $table.isOutgoing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get transferName => $composableBuilder(
    column: $table.transferName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get webUrl => $composableBuilder(
    column: $table.webUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasLivePhoto => $composableBuilder(
    column: $table.hasLivePhoto,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDownloaded => $composableBuilder(
    column: $table.isDownloaded,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exifJson => $composableBuilder(
    column: $table.exifJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stickerPlacementJson => $composableBuilder(
    column: $table.stickerPlacementJson,
    builder: (column) => ColumnOrderings(column),
  );

  $$MessagesTableTableOrderingComposer get messageId {
    final $$MessagesTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableOrderingComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $AttachmentsTableTable> {
  $$AttachmentsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get originalRowid => $composableBuilder(
    column: $table.originalRowid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<String> get uti =>
      $composableBuilder(column: $table.uti, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<bool> get isOutgoing => $composableBuilder(
    column: $table.isOutgoing,
    builder: (column) => column,
  );

  GeneratedColumn<String> get transferName => $composableBuilder(
    column: $table.transferName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get height =>
      $composableBuilder(column: $table.height, builder: (column) => column);

  GeneratedColumn<int> get width =>
      $composableBuilder(column: $table.width, builder: (column) => column);

  GeneratedColumn<String> get webUrl =>
      $composableBuilder(column: $table.webUrl, builder: (column) => column);

  GeneratedColumn<bool> get hasLivePhoto => $composableBuilder(
    column: $table.hasLivePhoto,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDownloaded => $composableBuilder(
    column: $table.isDownloaded,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get exifJson =>
      $composableBuilder(column: $table.exifJson, builder: (column) => column);

  GeneratedColumn<String> get stickerPlacementJson => $composableBuilder(
    column: $table.stickerPlacementJson,
    builder: (column) => column,
  );

  $$MessagesTableTableAnnotationComposer get messageId {
    final $$MessagesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.messageId,
      referencedTable: $db.messagesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.messagesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AttachmentsTableTable,
          AttachmentRow,
          $$AttachmentsTableTableFilterComposer,
          $$AttachmentsTableTableOrderingComposer,
          $$AttachmentsTableTableAnnotationComposer,
          $$AttachmentsTableTableCreateCompanionBuilder,
          $$AttachmentsTableTableUpdateCompanionBuilder,
          (AttachmentRow, $$AttachmentsTableTableReferences),
          AttachmentRow,
          PrefetchHooks Function({bool messageId})
        > {
  $$AttachmentsTableTableTableManager(
    _$AppDatabase db,
    $AttachmentsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AttachmentsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AttachmentsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AttachmentsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                Value<String?> guid = const Value.absent(),
                Value<int?> messageId = const Value.absent(),
                Value<String?> uti = const Value.absent(),
                Value<String?> mimeType = const Value.absent(),
                Value<bool?> isOutgoing = const Value.absent(),
                Value<String?> transferName = const Value.absent(),
                Value<int?> totalBytes = const Value.absent(),
                Value<int?> height = const Value.absent(),
                Value<int?> width = const Value.absent(),
                Value<String?> webUrl = const Value.absent(),
                Value<bool> hasLivePhoto = const Value.absent(),
                Value<bool> isDownloaded = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
                Value<String?> exifJson = const Value.absent(),
                Value<String?> stickerPlacementJson = const Value.absent(),
              }) => AttachmentsTableCompanion(
                id: id,
                originalRowid: originalRowid,
                guid: guid,
                messageId: messageId,
                uti: uti,
                mimeType: mimeType,
                isOutgoing: isOutgoing,
                transferName: transferName,
                totalBytes: totalBytes,
                height: height,
                width: width,
                webUrl: webUrl,
                hasLivePhoto: hasLivePhoto,
                isDownloaded: isDownloaded,
                metadataJson: metadataJson,
                exifJson: exifJson,
                stickerPlacementJson: stickerPlacementJson,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> originalRowid = const Value.absent(),
                Value<String?> guid = const Value.absent(),
                Value<int?> messageId = const Value.absent(),
                Value<String?> uti = const Value.absent(),
                Value<String?> mimeType = const Value.absent(),
                Value<bool?> isOutgoing = const Value.absent(),
                Value<String?> transferName = const Value.absent(),
                Value<int?> totalBytes = const Value.absent(),
                Value<int?> height = const Value.absent(),
                Value<int?> width = const Value.absent(),
                Value<String?> webUrl = const Value.absent(),
                Value<bool> hasLivePhoto = const Value.absent(),
                Value<bool> isDownloaded = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
                Value<String?> exifJson = const Value.absent(),
                Value<String?> stickerPlacementJson = const Value.absent(),
              }) => AttachmentsTableCompanion.insert(
                id: id,
                originalRowid: originalRowid,
                guid: guid,
                messageId: messageId,
                uti: uti,
                mimeType: mimeType,
                isOutgoing: isOutgoing,
                transferName: transferName,
                totalBytes: totalBytes,
                height: height,
                width: width,
                webUrl: webUrl,
                hasLivePhoto: hasLivePhoto,
                isDownloaded: isDownloaded,
                metadataJson: metadataJson,
                exifJson: exifJson,
                stickerPlacementJson: stickerPlacementJson,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AttachmentsTableTable, AttachmentRow>(table),
                  $$AttachmentsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({messageId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (messageId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.messageId,
                                referencedTable:
                                    $$AttachmentsTableTableReferences
                                        ._messageIdTable(db),
                                referencedColumn:
                                    $$AttachmentsTableTableReferences
                                        ._messageIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AttachmentsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AttachmentsTableTable,
      AttachmentRow,
      $$AttachmentsTableTableFilterComposer,
      $$AttachmentsTableTableOrderingComposer,
      $$AttachmentsTableTableAnnotationComposer,
      $$AttachmentsTableTableCreateCompanionBuilder,
      $$AttachmentsTableTableUpdateCompanionBuilder,
      (AttachmentRow, $$AttachmentsTableTableReferences),
      AttachmentRow,
      PrefetchHooks Function({bool messageId})
    >;
typedef $$ContactsV2TableTableCreateCompanionBuilder =
    ContactsV2TableCompanion Function({
      Value<int> id,
      required String nativeContactId,
      required String displayName,
      Value<String?> avatarPath,
      Value<String> addressesJson,
      Value<bool> isNative,
      Value<String?> nickname,
      Value<String?> firstName,
      Value<String?> lastName,
      Value<String?> middleName,
      Value<String?> namePrefix,
      Value<String?> nameSuffix,
      Value<String?> company,
      Value<String?> phoneNumbersJson,
      Value<String?> emailAddressesJson,
    });
typedef $$ContactsV2TableTableUpdateCompanionBuilder =
    ContactsV2TableCompanion Function({
      Value<int> id,
      Value<String> nativeContactId,
      Value<String> displayName,
      Value<String?> avatarPath,
      Value<String> addressesJson,
      Value<bool> isNative,
      Value<String?> nickname,
      Value<String?> firstName,
      Value<String?> lastName,
      Value<String?> middleName,
      Value<String?> namePrefix,
      Value<String?> nameSuffix,
      Value<String?> company,
      Value<String?> phoneNumbersJson,
      Value<String?> emailAddressesJson,
    });

final class $$ContactsV2TableTableReferences
    extends BaseReferences<_$AppDatabase, $ContactsV2TableTable, ContactV2Row> {
  $$ContactsV2TableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<$ContactHandlesTableTable, List<ContactHandleRow>>
  _contactHandlesTableRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.contactHandlesTable,
        aliasName: 'contacts_v2__id__contact_handles__contact_id',
      );

  $$ContactHandlesTableTableProcessedTableManager get contactHandlesTableRefs {
    final manager = $$ContactHandlesTableTableTableManager(
      $_db,
      $_db.contactHandlesTable,
    ).filter((f) => f.contactId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _contactHandlesTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ContactsV2TableTableFilterComposer
    extends Composer<_$AppDatabase, $ContactsV2TableTable> {
  $$ContactsV2TableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nativeContactId => $composableBuilder(
    column: $table.nativeContactId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get avatarPath => $composableBuilder(
    column: $table.avatarPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get addressesJson => $composableBuilder(
    column: $table.addressesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isNative => $composableBuilder(
    column: $table.isNative,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get firstName => $composableBuilder(
    column: $table.firstName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastName => $composableBuilder(
    column: $table.lastName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get middleName => $composableBuilder(
    column: $table.middleName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get namePrefix => $composableBuilder(
    column: $table.namePrefix,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameSuffix => $composableBuilder(
    column: $table.nameSuffix,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get company => $composableBuilder(
    column: $table.company,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phoneNumbersJson => $composableBuilder(
    column: $table.phoneNumbersJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get emailAddressesJson => $composableBuilder(
    column: $table.emailAddressesJson,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> contactHandlesTableRefs(
    Expression<bool> Function($$ContactHandlesTableTableFilterComposer f) f,
  ) {
    final $$ContactHandlesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.contactHandlesTable,
      getReferencedColumn: (t) => t.contactId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ContactHandlesTableTableFilterComposer(
            $db: $db,
            $table: $db.contactHandlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ContactsV2TableTableOrderingComposer
    extends Composer<_$AppDatabase, $ContactsV2TableTable> {
  $$ContactsV2TableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nativeContactId => $composableBuilder(
    column: $table.nativeContactId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get avatarPath => $composableBuilder(
    column: $table.avatarPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get addressesJson => $composableBuilder(
    column: $table.addressesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isNative => $composableBuilder(
    column: $table.isNative,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get firstName => $composableBuilder(
    column: $table.firstName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastName => $composableBuilder(
    column: $table.lastName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get middleName => $composableBuilder(
    column: $table.middleName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get namePrefix => $composableBuilder(
    column: $table.namePrefix,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameSuffix => $composableBuilder(
    column: $table.nameSuffix,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get company => $composableBuilder(
    column: $table.company,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phoneNumbersJson => $composableBuilder(
    column: $table.phoneNumbersJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get emailAddressesJson => $composableBuilder(
    column: $table.emailAddressesJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ContactsV2TableTableAnnotationComposer
    extends Composer<_$AppDatabase, $ContactsV2TableTable> {
  $$ContactsV2TableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get nativeContactId => $composableBuilder(
    column: $table.nativeContactId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get avatarPath => $composableBuilder(
    column: $table.avatarPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get addressesJson => $composableBuilder(
    column: $table.addressesJson,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isNative =>
      $composableBuilder(column: $table.isNative, builder: (column) => column);

  GeneratedColumn<String> get nickname =>
      $composableBuilder(column: $table.nickname, builder: (column) => column);

  GeneratedColumn<String> get firstName =>
      $composableBuilder(column: $table.firstName, builder: (column) => column);

  GeneratedColumn<String> get lastName =>
      $composableBuilder(column: $table.lastName, builder: (column) => column);

  GeneratedColumn<String> get middleName => $composableBuilder(
    column: $table.middleName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get namePrefix => $composableBuilder(
    column: $table.namePrefix,
    builder: (column) => column,
  );

  GeneratedColumn<String> get nameSuffix => $composableBuilder(
    column: $table.nameSuffix,
    builder: (column) => column,
  );

  GeneratedColumn<String> get company =>
      $composableBuilder(column: $table.company, builder: (column) => column);

  GeneratedColumn<String> get phoneNumbersJson => $composableBuilder(
    column: $table.phoneNumbersJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get emailAddressesJson => $composableBuilder(
    column: $table.emailAddressesJson,
    builder: (column) => column,
  );

  Expression<T> contactHandlesTableRefs<T extends Object>(
    Expression<T> Function($$ContactHandlesTableTableAnnotationComposer a) f,
  ) {
    final $$ContactHandlesTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.contactHandlesTable,
          getReferencedColumn: (t) => t.contactId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ContactHandlesTableTableAnnotationComposer(
                $db: $db,
                $table: $db.contactHandlesTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ContactsV2TableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ContactsV2TableTable,
          ContactV2Row,
          $$ContactsV2TableTableFilterComposer,
          $$ContactsV2TableTableOrderingComposer,
          $$ContactsV2TableTableAnnotationComposer,
          $$ContactsV2TableTableCreateCompanionBuilder,
          $$ContactsV2TableTableUpdateCompanionBuilder,
          (ContactV2Row, $$ContactsV2TableTableReferences),
          ContactV2Row,
          PrefetchHooks Function({bool contactHandlesTableRefs})
        > {
  $$ContactsV2TableTableTableManager(
    _$AppDatabase db,
    $ContactsV2TableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ContactsV2TableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ContactsV2TableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ContactsV2TableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> nativeContactId = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String?> avatarPath = const Value.absent(),
                Value<String> addressesJson = const Value.absent(),
                Value<bool> isNative = const Value.absent(),
                Value<String?> nickname = const Value.absent(),
                Value<String?> firstName = const Value.absent(),
                Value<String?> lastName = const Value.absent(),
                Value<String?> middleName = const Value.absent(),
                Value<String?> namePrefix = const Value.absent(),
                Value<String?> nameSuffix = const Value.absent(),
                Value<String?> company = const Value.absent(),
                Value<String?> phoneNumbersJson = const Value.absent(),
                Value<String?> emailAddressesJson = const Value.absent(),
              }) => ContactsV2TableCompanion(
                id: id,
                nativeContactId: nativeContactId,
                displayName: displayName,
                avatarPath: avatarPath,
                addressesJson: addressesJson,
                isNative: isNative,
                nickname: nickname,
                firstName: firstName,
                lastName: lastName,
                middleName: middleName,
                namePrefix: namePrefix,
                nameSuffix: nameSuffix,
                company: company,
                phoneNumbersJson: phoneNumbersJson,
                emailAddressesJson: emailAddressesJson,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String nativeContactId,
                required String displayName,
                Value<String?> avatarPath = const Value.absent(),
                Value<String> addressesJson = const Value.absent(),
                Value<bool> isNative = const Value.absent(),
                Value<String?> nickname = const Value.absent(),
                Value<String?> firstName = const Value.absent(),
                Value<String?> lastName = const Value.absent(),
                Value<String?> middleName = const Value.absent(),
                Value<String?> namePrefix = const Value.absent(),
                Value<String?> nameSuffix = const Value.absent(),
                Value<String?> company = const Value.absent(),
                Value<String?> phoneNumbersJson = const Value.absent(),
                Value<String?> emailAddressesJson = const Value.absent(),
              }) => ContactsV2TableCompanion.insert(
                id: id,
                nativeContactId: nativeContactId,
                displayName: displayName,
                avatarPath: avatarPath,
                addressesJson: addressesJson,
                isNative: isNative,
                nickname: nickname,
                firstName: firstName,
                lastName: lastName,
                middleName: middleName,
                namePrefix: namePrefix,
                nameSuffix: nameSuffix,
                company: company,
                phoneNumbersJson: phoneNumbersJson,
                emailAddressesJson: emailAddressesJson,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ContactsV2TableTable, ContactV2Row>(table),
                  $$ContactsV2TableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({contactHandlesTableRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (contactHandlesTableRefs) db.contactHandlesTable,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (contactHandlesTableRefs)
                    await $_getPrefetchedDataByColumns<
                      ContactV2Row,
                      $ContactsV2TableTable,
                      ContactHandleRow,
                      $ContactHandlesTableTable
                    >(
                      currentTable: table,
                      referencedTable: $$ContactsV2TableTableReferences
                          ._contactHandlesTableRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$ContactsV2TableTableReferences(
                            db,
                            table,
                            p0,
                          ).contactHandlesTableRefs,
                      currentColumn: 'id',
                      referencedColumn: 'contact_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$ContactsV2TableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ContactsV2TableTable,
      ContactV2Row,
      $$ContactsV2TableTableFilterComposer,
      $$ContactsV2TableTableOrderingComposer,
      $$ContactsV2TableTableAnnotationComposer,
      $$ContactsV2TableTableCreateCompanionBuilder,
      $$ContactsV2TableTableUpdateCompanionBuilder,
      (ContactV2Row, $$ContactsV2TableTableReferences),
      ContactV2Row,
      PrefetchHooks Function({bool contactHandlesTableRefs})
    >;
typedef $$CustomGroupsTableTableCreateCompanionBuilder =
    CustomGroupsTableCompanion Function({
      Value<int> id,
      required String name,
      Value<int> sortOrder,
      Value<bool> showUnreadBadge,
    });
typedef $$CustomGroupsTableTableUpdateCompanionBuilder =
    CustomGroupsTableCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<int> sortOrder,
      Value<bool> showUnreadBadge,
    });

final class $$CustomGroupsTableTableReferences
    extends
        BaseReferences<_$AppDatabase, $CustomGroupsTableTable, CustomGroupRow> {
  $$CustomGroupsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<
    $CustomGroupChatsTableTable,
    List<CustomGroupChatRow>
  >
  _customGroupChatsTableRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.customGroupChatsTable,
        aliasName: 'custom_groups__id__custom_group_chats__group_id',
      );

  $$CustomGroupChatsTableTableProcessedTableManager
  get customGroupChatsTableRefs {
    final manager = $$CustomGroupChatsTableTableTableManager(
      $_db,
      $_db.customGroupChatsTable,
    ).filter((f) => f.groupId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _customGroupChatsTableRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$CustomGroupsTableTableFilterComposer
    extends Composer<_$AppDatabase, $CustomGroupsTableTable> {
  $$CustomGroupsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get showUnreadBadge => $composableBuilder(
    column: $table.showUnreadBadge,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> customGroupChatsTableRefs(
    Expression<bool> Function($$CustomGroupChatsTableTableFilterComposer f) f,
  ) {
    final $$CustomGroupChatsTableTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.customGroupChatsTable,
          getReferencedColumn: (t) => t.groupId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CustomGroupChatsTableTableFilterComposer(
                $db: $db,
                $table: $db.customGroupChatsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$CustomGroupsTableTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomGroupsTableTable> {
  $$CustomGroupsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get showUnreadBadge => $composableBuilder(
    column: $table.showUnreadBadge,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CustomGroupsTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomGroupsTableTable> {
  $$CustomGroupsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<bool> get showUnreadBadge => $composableBuilder(
    column: $table.showUnreadBadge,
    builder: (column) => column,
  );

  Expression<T> customGroupChatsTableRefs<T extends Object>(
    Expression<T> Function($$CustomGroupChatsTableTableAnnotationComposer a) f,
  ) {
    final $$CustomGroupChatsTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.customGroupChatsTable,
          getReferencedColumn: (t) => t.groupId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CustomGroupChatsTableTableAnnotationComposer(
                $db: $db,
                $table: $db.customGroupChatsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$CustomGroupsTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomGroupsTableTable,
          CustomGroupRow,
          $$CustomGroupsTableTableFilterComposer,
          $$CustomGroupsTableTableOrderingComposer,
          $$CustomGroupsTableTableAnnotationComposer,
          $$CustomGroupsTableTableCreateCompanionBuilder,
          $$CustomGroupsTableTableUpdateCompanionBuilder,
          (CustomGroupRow, $$CustomGroupsTableTableReferences),
          CustomGroupRow,
          PrefetchHooks Function({bool customGroupChatsTableRefs})
        > {
  $$CustomGroupsTableTableTableManager(
    _$AppDatabase db,
    $CustomGroupsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomGroupsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomGroupsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomGroupsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<bool> showUnreadBadge = const Value.absent(),
              }) => CustomGroupsTableCompanion(
                id: id,
                name: name,
                sortOrder: sortOrder,
                showUnreadBadge: showUnreadBadge,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<int> sortOrder = const Value.absent(),
                Value<bool> showUnreadBadge = const Value.absent(),
              }) => CustomGroupsTableCompanion.insert(
                id: id,
                name: name,
                sortOrder: sortOrder,
                showUnreadBadge: showUnreadBadge,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomGroupsTableTable, CustomGroupRow>(table),
                  $$CustomGroupsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({customGroupChatsTableRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (customGroupChatsTableRefs) db.customGroupChatsTable,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (customGroupChatsTableRefs)
                    await $_getPrefetchedDataByColumns<
                      CustomGroupRow,
                      $CustomGroupsTableTable,
                      CustomGroupChatRow,
                      $CustomGroupChatsTableTable
                    >(
                      currentTable: table,
                      referencedTable: $$CustomGroupsTableTableReferences
                          ._customGroupChatsTableRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$CustomGroupsTableTableReferences(
                            db,
                            table,
                            p0,
                          ).customGroupChatsTableRefs,
                      currentColumn: 'id',
                      referencedColumn: 'group_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$CustomGroupsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomGroupsTableTable,
      CustomGroupRow,
      $$CustomGroupsTableTableFilterComposer,
      $$CustomGroupsTableTableOrderingComposer,
      $$CustomGroupsTableTableAnnotationComposer,
      $$CustomGroupsTableTableCreateCompanionBuilder,
      $$CustomGroupsTableTableUpdateCompanionBuilder,
      (CustomGroupRow, $$CustomGroupsTableTableReferences),
      CustomGroupRow,
      PrefetchHooks Function({bool customGroupChatsTableRefs})
    >;
typedef $$ThemesTableTableCreateCompanionBuilder =
    ThemesTableCompanion Function({
      Value<int> id,
      required String name,
      Value<bool> gradientBg,
      Value<String?> googleFont,
      required String themeDataJson,
    });
typedef $$ThemesTableTableUpdateCompanionBuilder =
    ThemesTableCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<bool> gradientBg,
      Value<String?> googleFont,
      Value<String> themeDataJson,
    });

class $$ThemesTableTableFilterComposer
    extends Composer<_$AppDatabase, $ThemesTableTable> {
  $$ThemesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get gradientBg => $composableBuilder(
    column: $table.gradientBg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get googleFont => $composableBuilder(
    column: $table.googleFont,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get themeDataJson => $composableBuilder(
    column: $table.themeDataJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ThemesTableTableOrderingComposer
    extends Composer<_$AppDatabase, $ThemesTableTable> {
  $$ThemesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get gradientBg => $composableBuilder(
    column: $table.gradientBg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get googleFont => $composableBuilder(
    column: $table.googleFont,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get themeDataJson => $composableBuilder(
    column: $table.themeDataJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ThemesTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $ThemesTableTable> {
  $$ThemesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<bool> get gradientBg => $composableBuilder(
    column: $table.gradientBg,
    builder: (column) => column,
  );

  GeneratedColumn<String> get googleFont => $composableBuilder(
    column: $table.googleFont,
    builder: (column) => column,
  );

  GeneratedColumn<String> get themeDataJson => $composableBuilder(
    column: $table.themeDataJson,
    builder: (column) => column,
  );
}

class $$ThemesTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ThemesTableTable,
          ThemeRow,
          $$ThemesTableTableFilterComposer,
          $$ThemesTableTableOrderingComposer,
          $$ThemesTableTableAnnotationComposer,
          $$ThemesTableTableCreateCompanionBuilder,
          $$ThemesTableTableUpdateCompanionBuilder,
          (
            ThemeRow,
            BaseReferences<_$AppDatabase, $ThemesTableTable, ThemeRow>,
          ),
          ThemeRow,
          PrefetchHooks Function()
        > {
  $$ThemesTableTableTableManager(_$AppDatabase db, $ThemesTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ThemesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ThemesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ThemesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<bool> gradientBg = const Value.absent(),
                Value<String?> googleFont = const Value.absent(),
                Value<String> themeDataJson = const Value.absent(),
              }) => ThemesTableCompanion(
                id: id,
                name: name,
                gradientBg: gradientBg,
                googleFont: googleFont,
                themeDataJson: themeDataJson,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<bool> gradientBg = const Value.absent(),
                Value<String?> googleFont = const Value.absent(),
                required String themeDataJson,
              }) => ThemesTableCompanion.insert(
                id: id,
                name: name,
                gradientBg: gradientBg,
                googleFont: googleFont,
                themeDataJson: themeDataJson,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ThemesTableTable, ThemeRow>(table),
                  BaseReferences<_$AppDatabase, $ThemesTableTable, ThemeRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ThemesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ThemesTableTable,
      ThemeRow,
      $$ThemesTableTableFilterComposer,
      $$ThemesTableTableOrderingComposer,
      $$ThemesTableTableAnnotationComposer,
      $$ThemesTableTableCreateCompanionBuilder,
      $$ThemesTableTableUpdateCompanionBuilder,
      (ThemeRow, BaseReferences<_$AppDatabase, $ThemesTableTable, ThemeRow>),
      ThemeRow,
      PrefetchHooks Function()
    >;
typedef $$FcmDataTableTableCreateCompanionBuilder =
    FcmDataTableCompanion Function({
      Value<int> id,
      Value<String?> projectId,
      Value<String?> storageBucket,
      Value<String?> apiKey,
      Value<String?> firebaseUrl,
      Value<String?> clientId,
      Value<String?> applicationId,
    });
typedef $$FcmDataTableTableUpdateCompanionBuilder =
    FcmDataTableCompanion Function({
      Value<int> id,
      Value<String?> projectId,
      Value<String?> storageBucket,
      Value<String?> apiKey,
      Value<String?> firebaseUrl,
      Value<String?> clientId,
      Value<String?> applicationId,
    });

class $$FcmDataTableTableFilterComposer
    extends Composer<_$AppDatabase, $FcmDataTableTable> {
  $$FcmDataTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get storageBucket => $composableBuilder(
    column: $table.storageBucket,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get apiKey => $composableBuilder(
    column: $table.apiKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get firebaseUrl => $composableBuilder(
    column: $table.firebaseUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get applicationId => $composableBuilder(
    column: $table.applicationId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FcmDataTableTableOrderingComposer
    extends Composer<_$AppDatabase, $FcmDataTableTable> {
  $$FcmDataTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get storageBucket => $composableBuilder(
    column: $table.storageBucket,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get apiKey => $composableBuilder(
    column: $table.apiKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get firebaseUrl => $composableBuilder(
    column: $table.firebaseUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get applicationId => $composableBuilder(
    column: $table.applicationId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FcmDataTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $FcmDataTableTable> {
  $$FcmDataTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get projectId =>
      $composableBuilder(column: $table.projectId, builder: (column) => column);

  GeneratedColumn<String> get storageBucket => $composableBuilder(
    column: $table.storageBucket,
    builder: (column) => column,
  );

  GeneratedColumn<String> get apiKey =>
      $composableBuilder(column: $table.apiKey, builder: (column) => column);

  GeneratedColumn<String> get firebaseUrl => $composableBuilder(
    column: $table.firebaseUrl,
    builder: (column) => column,
  );

  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get applicationId => $composableBuilder(
    column: $table.applicationId,
    builder: (column) => column,
  );
}

class $$FcmDataTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FcmDataTableTable,
          FcmDataRow,
          $$FcmDataTableTableFilterComposer,
          $$FcmDataTableTableOrderingComposer,
          $$FcmDataTableTableAnnotationComposer,
          $$FcmDataTableTableCreateCompanionBuilder,
          $$FcmDataTableTableUpdateCompanionBuilder,
          (
            FcmDataRow,
            BaseReferences<_$AppDatabase, $FcmDataTableTable, FcmDataRow>,
          ),
          FcmDataRow,
          PrefetchHooks Function()
        > {
  $$FcmDataTableTableTableManager(_$AppDatabase db, $FcmDataTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FcmDataTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FcmDataTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FcmDataTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> projectId = const Value.absent(),
                Value<String?> storageBucket = const Value.absent(),
                Value<String?> apiKey = const Value.absent(),
                Value<String?> firebaseUrl = const Value.absent(),
                Value<String?> clientId = const Value.absent(),
                Value<String?> applicationId = const Value.absent(),
              }) => FcmDataTableCompanion(
                id: id,
                projectId: projectId,
                storageBucket: storageBucket,
                apiKey: apiKey,
                firebaseUrl: firebaseUrl,
                clientId: clientId,
                applicationId: applicationId,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> projectId = const Value.absent(),
                Value<String?> storageBucket = const Value.absent(),
                Value<String?> apiKey = const Value.absent(),
                Value<String?> firebaseUrl = const Value.absent(),
                Value<String?> clientId = const Value.absent(),
                Value<String?> applicationId = const Value.absent(),
              }) => FcmDataTableCompanion.insert(
                id: id,
                projectId: projectId,
                storageBucket: storageBucket,
                apiKey: apiKey,
                firebaseUrl: firebaseUrl,
                clientId: clientId,
                applicationId: applicationId,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FcmDataTableTable, FcmDataRow>(table),
                  BaseReferences<_$AppDatabase, $FcmDataTableTable, FcmDataRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FcmDataTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FcmDataTableTable,
      FcmDataRow,
      $$FcmDataTableTableFilterComposer,
      $$FcmDataTableTableOrderingComposer,
      $$FcmDataTableTableAnnotationComposer,
      $$FcmDataTableTableCreateCompanionBuilder,
      $$FcmDataTableTableUpdateCompanionBuilder,
      (
        FcmDataRow,
        BaseReferences<_$AppDatabase, $FcmDataTableTable, FcmDataRow>,
      ),
      FcmDataRow,
      PrefetchHooks Function()
    >;
typedef $$ChatHandlesTableTableCreateCompanionBuilder =
    ChatHandlesTableCompanion Function({
      required int chatId,
      required int handleId,
      Value<int> sortOrder,
      Value<int> rowid,
    });
typedef $$ChatHandlesTableTableUpdateCompanionBuilder =
    ChatHandlesTableCompanion Function({
      Value<int> chatId,
      Value<int> handleId,
      Value<int> sortOrder,
      Value<int> rowid,
    });

final class $$ChatHandlesTableTableReferences
    extends
        BaseReferences<_$AppDatabase, $ChatHandlesTableTable, ChatHandleRow> {
  $$ChatHandlesTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $HandlesTableTable _handleIdTable(_$AppDatabase db) =>
      db.handlesTable.createAlias('chat_handles__handle_id__handles__id');

  $$HandlesTableTableProcessedTableManager get handleId {
    final $_column = $_itemColumn<int>('handle_id')!;

    final manager = $$HandlesTableTableTableManager(
      $_db,
      $_db.handlesTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_handleIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ChatHandlesTableTableFilterComposer
    extends Composer<_$AppDatabase, $ChatHandlesTableTable> {
  $$ChatHandlesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  $$HandlesTableTableFilterComposer get handleId {
    final $$HandlesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableFilterComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChatHandlesTableTableOrderingComposer
    extends Composer<_$AppDatabase, $ChatHandlesTableTable> {
  $$ChatHandlesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  $$HandlesTableTableOrderingComposer get handleId {
    final $$HandlesTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableOrderingComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChatHandlesTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $ChatHandlesTableTable> {
  $$ChatHandlesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get chatId =>
      $composableBuilder(column: $table.chatId, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  $$HandlesTableTableAnnotationComposer get handleId {
    final $$HandlesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChatHandlesTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ChatHandlesTableTable,
          ChatHandleRow,
          $$ChatHandlesTableTableFilterComposer,
          $$ChatHandlesTableTableOrderingComposer,
          $$ChatHandlesTableTableAnnotationComposer,
          $$ChatHandlesTableTableCreateCompanionBuilder,
          $$ChatHandlesTableTableUpdateCompanionBuilder,
          (ChatHandleRow, $$ChatHandlesTableTableReferences),
          ChatHandleRow,
          PrefetchHooks Function({bool handleId})
        > {
  $$ChatHandlesTableTableTableManager(
    _$AppDatabase db,
    $ChatHandlesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatHandlesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatHandlesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatHandlesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> chatId = const Value.absent(),
                Value<int> handleId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatHandlesTableCompanion(
                chatId: chatId,
                handleId: handleId,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int chatId,
                required int handleId,
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatHandlesTableCompanion.insert(
                chatId: chatId,
                handleId: handleId,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChatHandlesTableTable, ChatHandleRow>(table),
                  $$ChatHandlesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({handleId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (handleId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.handleId,
                                referencedTable:
                                    $$ChatHandlesTableTableReferences
                                        ._handleIdTable(db),
                                referencedColumn:
                                    $$ChatHandlesTableTableReferences
                                        ._handleIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ChatHandlesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ChatHandlesTableTable,
      ChatHandleRow,
      $$ChatHandlesTableTableFilterComposer,
      $$ChatHandlesTableTableOrderingComposer,
      $$ChatHandlesTableTableAnnotationComposer,
      $$ChatHandlesTableTableCreateCompanionBuilder,
      $$ChatHandlesTableTableUpdateCompanionBuilder,
      (ChatHandleRow, $$ChatHandlesTableTableReferences),
      ChatHandleRow,
      PrefetchHooks Function({bool handleId})
    >;
typedef $$ContactHandlesTableTableCreateCompanionBuilder =
    ContactHandlesTableCompanion Function({
      required int contactId,
      required int handleId,
      Value<int> rowid,
    });
typedef $$ContactHandlesTableTableUpdateCompanionBuilder =
    ContactHandlesTableCompanion Function({
      Value<int> contactId,
      Value<int> handleId,
      Value<int> rowid,
    });

final class $$ContactHandlesTableTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $ContactHandlesTableTable,
          ContactHandleRow
        > {
  $$ContactHandlesTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ContactsV2TableTable _contactIdTable(_$AppDatabase db) => db
      .contactsV2Table
      .createAlias('contact_handles__contact_id__contacts_v2__id');

  $$ContactsV2TableTableProcessedTableManager get contactId {
    final $_column = $_itemColumn<int>('contact_id')!;

    final manager = $$ContactsV2TableTableTableManager(
      $_db,
      $_db.contactsV2Table,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_contactIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $HandlesTableTable _handleIdTable(_$AppDatabase db) =>
      db.handlesTable.createAlias('contact_handles__handle_id__handles__id');

  $$HandlesTableTableProcessedTableManager get handleId {
    final $_column = $_itemColumn<int>('handle_id')!;

    final manager = $$HandlesTableTableTableManager(
      $_db,
      $_db.handlesTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_handleIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ContactHandlesTableTableFilterComposer
    extends Composer<_$AppDatabase, $ContactHandlesTableTable> {
  $$ContactHandlesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ContactsV2TableTableFilterComposer get contactId {
    final $$ContactsV2TableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.contactId,
      referencedTable: $db.contactsV2Table,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ContactsV2TableTableFilterComposer(
            $db: $db,
            $table: $db.contactsV2Table,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$HandlesTableTableFilterComposer get handleId {
    final $$HandlesTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableFilterComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ContactHandlesTableTableOrderingComposer
    extends Composer<_$AppDatabase, $ContactHandlesTableTable> {
  $$ContactHandlesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ContactsV2TableTableOrderingComposer get contactId {
    final $$ContactsV2TableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.contactId,
      referencedTable: $db.contactsV2Table,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ContactsV2TableTableOrderingComposer(
            $db: $db,
            $table: $db.contactsV2Table,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$HandlesTableTableOrderingComposer get handleId {
    final $$HandlesTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableOrderingComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ContactHandlesTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $ContactHandlesTableTable> {
  $$ContactHandlesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ContactsV2TableTableAnnotationComposer get contactId {
    final $$ContactsV2TableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.contactId,
      referencedTable: $db.contactsV2Table,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ContactsV2TableTableAnnotationComposer(
            $db: $db,
            $table: $db.contactsV2Table,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$HandlesTableTableAnnotationComposer get handleId {
    final $$HandlesTableTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handleId,
      referencedTable: $db.handlesTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HandlesTableTableAnnotationComposer(
            $db: $db,
            $table: $db.handlesTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ContactHandlesTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ContactHandlesTableTable,
          ContactHandleRow,
          $$ContactHandlesTableTableFilterComposer,
          $$ContactHandlesTableTableOrderingComposer,
          $$ContactHandlesTableTableAnnotationComposer,
          $$ContactHandlesTableTableCreateCompanionBuilder,
          $$ContactHandlesTableTableUpdateCompanionBuilder,
          (ContactHandleRow, $$ContactHandlesTableTableReferences),
          ContactHandleRow,
          PrefetchHooks Function({bool contactId, bool handleId})
        > {
  $$ContactHandlesTableTableTableManager(
    _$AppDatabase db,
    $ContactHandlesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ContactHandlesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ContactHandlesTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ContactHandlesTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> contactId = const Value.absent(),
                Value<int> handleId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ContactHandlesTableCompanion(
                contactId: contactId,
                handleId: handleId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int contactId,
                required int handleId,
                Value<int> rowid = const Value.absent(),
              }) => ContactHandlesTableCompanion.insert(
                contactId: contactId,
                handleId: handleId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ContactHandlesTableTable, ContactHandleRow>(
                    table,
                  ),
                  $$ContactHandlesTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({contactId = false, handleId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (contactId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.contactId,
                                referencedTable:
                                    $$ContactHandlesTableTableReferences
                                        ._contactIdTable(db),
                                referencedColumn:
                                    $$ContactHandlesTableTableReferences
                                        ._contactIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (handleId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.handleId,
                                referencedTable:
                                    $$ContactHandlesTableTableReferences
                                        ._handleIdTable(db),
                                referencedColumn:
                                    $$ContactHandlesTableTableReferences
                                        ._handleIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ContactHandlesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ContactHandlesTableTable,
      ContactHandleRow,
      $$ContactHandlesTableTableFilterComposer,
      $$ContactHandlesTableTableOrderingComposer,
      $$ContactHandlesTableTableAnnotationComposer,
      $$ContactHandlesTableTableCreateCompanionBuilder,
      $$ContactHandlesTableTableUpdateCompanionBuilder,
      (ContactHandleRow, $$ContactHandlesTableTableReferences),
      ContactHandleRow,
      PrefetchHooks Function({bool contactId, bool handleId})
    >;
typedef $$CustomGroupChatsTableTableCreateCompanionBuilder =
    CustomGroupChatsTableCompanion Function({
      required int groupId,
      required int chatId,
      Value<int> rowid,
    });
typedef $$CustomGroupChatsTableTableUpdateCompanionBuilder =
    CustomGroupChatsTableCompanion Function({
      Value<int> groupId,
      Value<int> chatId,
      Value<int> rowid,
    });

final class $$CustomGroupChatsTableTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CustomGroupChatsTableTable,
          CustomGroupChatRow
        > {
  $$CustomGroupChatsTableTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $CustomGroupsTableTable _groupIdTable(_$AppDatabase db) => db
      .customGroupsTable
      .createAlias('custom_group_chats__group_id__custom_groups__id');

  $$CustomGroupsTableTableProcessedTableManager get groupId {
    final $_column = $_itemColumn<int>('group_id')!;

    final manager = $$CustomGroupsTableTableTableManager(
      $_db,
      $_db.customGroupsTable,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_groupIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CustomGroupChatsTableTableFilterComposer
    extends Composer<_$AppDatabase, $CustomGroupChatsTableTable> {
  $$CustomGroupChatsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnFilters(column),
  );

  $$CustomGroupsTableTableFilterComposer get groupId {
    final $$CustomGroupsTableTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.groupId,
      referencedTable: $db.customGroupsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomGroupsTableTableFilterComposer(
            $db: $db,
            $table: $db.customGroupsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CustomGroupChatsTableTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomGroupChatsTableTable> {
  $$CustomGroupChatsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnOrderings(column),
  );

  $$CustomGroupsTableTableOrderingComposer get groupId {
    final $$CustomGroupsTableTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.groupId,
      referencedTable: $db.customGroupsTable,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomGroupsTableTableOrderingComposer(
            $db: $db,
            $table: $db.customGroupsTable,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CustomGroupChatsTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomGroupChatsTableTable> {
  $$CustomGroupChatsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get chatId =>
      $composableBuilder(column: $table.chatId, builder: (column) => column);

  $$CustomGroupsTableTableAnnotationComposer get groupId {
    final $$CustomGroupsTableTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.groupId,
          referencedTable: $db.customGroupsTable,
          getReferencedColumn: (t) => t.id,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CustomGroupsTableTableAnnotationComposer(
                $db: $db,
                $table: $db.customGroupsTable,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }
}

class $$CustomGroupChatsTableTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomGroupChatsTableTable,
          CustomGroupChatRow,
          $$CustomGroupChatsTableTableFilterComposer,
          $$CustomGroupChatsTableTableOrderingComposer,
          $$CustomGroupChatsTableTableAnnotationComposer,
          $$CustomGroupChatsTableTableCreateCompanionBuilder,
          $$CustomGroupChatsTableTableUpdateCompanionBuilder,
          (CustomGroupChatRow, $$CustomGroupChatsTableTableReferences),
          CustomGroupChatRow,
          PrefetchHooks Function({bool groupId})
        > {
  $$CustomGroupChatsTableTableTableManager(
    _$AppDatabase db,
    $CustomGroupChatsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomGroupChatsTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$CustomGroupChatsTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$CustomGroupChatsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> groupId = const Value.absent(),
                Value<int> chatId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomGroupChatsTableCompanion(
                groupId: groupId,
                chatId: chatId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int groupId,
                required int chatId,
                Value<int> rowid = const Value.absent(),
              }) => CustomGroupChatsTableCompanion.insert(
                groupId: groupId,
                chatId: chatId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomGroupChatsTableTable, CustomGroupChatRow>(
                    table,
                  ),
                  $$CustomGroupChatsTableTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({groupId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (groupId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.groupId,
                                referencedTable:
                                    $$CustomGroupChatsTableTableReferences
                                        ._groupIdTable(db),
                                referencedColumn:
                                    $$CustomGroupChatsTableTableReferences
                                        ._groupIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$CustomGroupChatsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomGroupChatsTableTable,
      CustomGroupChatRow,
      $$CustomGroupChatsTableTableFilterComposer,
      $$CustomGroupChatsTableTableOrderingComposer,
      $$CustomGroupChatsTableTableAnnotationComposer,
      $$CustomGroupChatsTableTableCreateCompanionBuilder,
      $$CustomGroupChatsTableTableUpdateCompanionBuilder,
      (CustomGroupChatRow, $$CustomGroupChatsTableTableReferences),
      CustomGroupChatRow,
      PrefetchHooks Function({bool groupId})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ChatsTableTableTableManager get chatsTable =>
      $$ChatsTableTableTableManager(_db, _db.chatsTable);
  $$HandlesTableTableTableManager get handlesTable =>
      $$HandlesTableTableTableManager(_db, _db.handlesTable);
  $$MessagesTableTableTableManager get messagesTable =>
      $$MessagesTableTableTableManager(_db, _db.messagesTable);
  $$AttachmentsTableTableTableManager get attachmentsTable =>
      $$AttachmentsTableTableTableManager(_db, _db.attachmentsTable);
  $$ContactsV2TableTableTableManager get contactsV2Table =>
      $$ContactsV2TableTableTableManager(_db, _db.contactsV2Table);
  $$CustomGroupsTableTableTableManager get customGroupsTable =>
      $$CustomGroupsTableTableTableManager(_db, _db.customGroupsTable);
  $$ThemesTableTableTableManager get themesTable =>
      $$ThemesTableTableTableManager(_db, _db.themesTable);
  $$FcmDataTableTableTableManager get fcmDataTable =>
      $$FcmDataTableTableTableManager(_db, _db.fcmDataTable);
  $$ChatHandlesTableTableTableManager get chatHandlesTable =>
      $$ChatHandlesTableTableTableManager(_db, _db.chatHandlesTable);
  $$ContactHandlesTableTableTableManager get contactHandlesTable =>
      $$ContactHandlesTableTableTableManager(_db, _db.contactHandlesTable);
  $$CustomGroupChatsTableTableTableManager get customGroupChatsTable =>
      $$CustomGroupChatsTableTableTableManager(_db, _db.customGroupChatsTable);
}
