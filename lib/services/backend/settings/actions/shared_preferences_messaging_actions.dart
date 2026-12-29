import 'dart:convert';

import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/backend/settings/shared_preferences_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';

class ReplyToMessageState {
  final String messageGuid;
  final int messagePart;

  const ReplyToMessageState({required this.messageGuid, required this.messagePart});
}

class RecentReplyState {
  final String messageGuid;
  final String text;

  const RecentReplyState({required this.messageGuid, required this.text});
}

class SharedPreferencesMessagingActions {
  static const String _lastOpenedChatKey = 'lastOpenedChat';
  static const String _recentReplyKey = 'recent-reply';
  static const String _replyToMessagePrefix = 'replyToMessage';
  static const String _replyToMessagePartPrefix = 'replyToMessagePart';
  static const String _tapbackEmojiUsageKey = 'tapback-emoji-usage';
  static const int _tapbackEmojiLimit = 28;
  // Enough for a chat's own favorites and the six named tapbacks; kept short since there's one list per chat
  static const int _chatTapbackEmojiLimit = 14;
  static const String _seenSharedPhotoPrefix = 'seen-shared-photo';

  final SharedPreferencesService service;

  SharedPreferencesMessagingActions(this.service);

  /// A sticker in the recent tapbacks, counted alongside the emoji: no emoji starts with this
  static const String stickerTapbackPrefix = 'sticker:';

  static String stickerTapbackKey(String stickerIdentifier) => '$stickerTapbackPrefix$stickerIdentifier';

  /// Tapback emoji (and stickers, as [stickerTapbackKey]s) used in [chatGuid], then everywhere else, each most used
  /// first and ties most recent first.
  List<String> getRecentTapbackEmojis({required String chatGuid}) => {
        ...getChatTapbacks(chatGuid: chatGuid).whereNot(ReactionTypes.toList().contains),
        ..._tapbackEmojiUsage(_tapbackEmojiUsageKey).map((u) => u.emoji),
      }.toList();

  /// Every tapback used in [chatGuid], in the same order: emoji, stickers and the named ones ([ReactionTypes]).
  List<String> getChatTapbacks({required String chatGuid}) =>
      _tapbackEmojiUsage(_chatTapbackEmojiKey(chatGuid)).map((u) => u.emoji).toList();

  /// Counts a use of [emoji] in [chatGuid] and overall. A full list keeps [emoji] and drops the least used, longest
  /// unused of the others.
  Future<void> addRecentTapbackEmoji(String emoji, {required String chatGuid}) =>
      _tapbackEmojiQueue = _tapbackEmojiQueue
          .then((_) async {
            await _countTapbackEmoji(_tapbackEmojiUsageKey, emoji, _tapbackEmojiLimit);
            await _countTapbackEmoji(_chatTapbackEmojiKey(chatGuid), emoji, _chatTapbackEmojiLimit);
            // Caught so one failed write doesn't fail every count queued after it
          })
          .catchError((Object e, StackTrace s) {
            Logger.warn("Couldn't count tapback emoji $emoji", error: e, trace: s, tag: "TapbackEmoji");
          });

  /// Counts a use of a named tapback ([ReactionTypes]) in [chatGuid]. Not overall: every list of those shows all six.
  Future<void> addNamedTapback(String type, {required String chatGuid}) => _tapbackEmojiQueue = _tapbackEmojiQueue
      .then((_) => _countTapbackEmoji(_chatTapbackEmojiKey(chatGuid), type, _chatTapbackEmojiLimit))
      .catchError((Object e, StackTrace s) {
        Logger.warn("Couldn't count tapback $type", error: e, trace: s, tag: "TapbackEmoji");
      });

  // Each count reads, changes and rewrites a list, so overlapping ones would lose a use. The queue is per engine; the
  // reads go to the platform so a list another engine (a bubble) rewrote isn't overwritten with this one's stale copy.
  static Future<void> _tapbackEmojiQueue = Future.value();

  /// Drops sticker tapbacks whose sticker isn't in [stickerIdentifiers] from every recent tapback list.
  Future<void> pruneStickerTapbacks(Set<String> stickerIdentifiers) => _tapbackEmojiQueue = _tapbackEmojiQueue
      .then((_) async {
        final keys = (await service.platform.getKeys())
            .where((k) => k == _tapbackEmojiUsageKey || k.startsWith('$_tapbackEmojiUsageKey:'))
            .toList();
        for (final key in keys) {
          final raw = await service.platform.getString(key);
          // Most lists hold no sticker at all: skip decoding those
          if (!(raw?.contains(stickerTapbackPrefix) ?? false)) continue;
          final usage = _decodeTapbackEmojiUsage(raw);
          final kept = usage
              .where(
                (u) =>
                    !u.emoji.startsWith(stickerTapbackPrefix) ||
                    stickerIdentifiers.contains(u.emoji.substring(stickerTapbackPrefix.length)),
              )
              .toList();
          if (kept.length != usage.length) await service.i.setString(key, _encodeTapbackEmojiUsage(kept));
        }
      })
      .catchError((Object e, StackTrace s) {
        Logger.warn("Couldn't prune sticker tapbacks", error: e, trace: s, tag: "TapbackEmoji");
      });

  /// Forgets what's kept for deleted chat [chatGuid] here: its tapback emoji and being the chat to reopen. Its saved
  /// reply lives in the GlobalIsolate's prefs, so it's cleared through PrefsInterface.
  Future<void> clearChat(String chatGuid) async {
    await service.i.remove(_chatTapbackEmojiKey(chatGuid));
    if (getLastOpenedChat() == chatGuid) await clearLastOpenedChat();
  }

  /// [clearChat] for every chat, deleted or not, found by key rather than by chat. Saved replies are cleared by
  /// [clearAllReplyToMessageStates], in the GlobalIsolate.
  Future<void> clearAllChats() async {
    await _removeKeysStartingWith(['$_tapbackEmojiUsageKey:']);
    await clearLastOpenedChat();
  }

  /// Every chat's saved reply. Run in the GlobalIsolate, whose prefs cache holds them (see PrefsInterface).
  Future<void> clearAllReplyToMessageStates() =>
      _removeKeysStartingWith(['${_replyToMessagePrefix}_', '${_replyToMessagePartPrefix}_']);

  Future<void> _removeKeysStartingWith(List<String> prefixes) async {
    final keys = service.i.keys.where((key) => prefixes.any(key.startsWith)).toList();
    for (final key in keys) {
      await service.i.remove(key);
    }
  }

  String _chatTapbackEmojiKey(String chatGuid) => '$_tapbackEmojiUsageKey:$chatGuid';

  Future<void> _countTapbackEmoji(String key, String emoji, int limit) async {
    final usage = _decodeTapbackEmojiUsage(await service.platform.getString(key));
    final index = usage.indexWhere((u) => u.emoji == emoji);
    final count = index == -1 ? 1 : usage.removeAt(index).count + 1;
    // The one just used always stays: ranked with the rest, a new emoji (one use) would be the first dropped from a
    // list that's full of emoji used more, so it could never get in
    final kept = [
      (emoji: emoji, count: count, lastUsed: DateTime.now().millisecondsSinceEpoch),
      ...usage.take(limit - 1),
    ];
    await service.i.setString(key, _encodeTapbackEmojiUsage(kept));
  }

  static String _encodeTapbackEmojiUsage(List<({String emoji, int count, int lastUsed})> usage) =>
      jsonEncode(usage.map((u) => {'e': u.emoji, 'n': u.count, 't': u.lastUsed}).toList());

  List<({String emoji, int count, int lastUsed})> _tapbackEmojiUsage(String key) =>
      _decodeTapbackEmojiUsage(service.i.getString(key));

  static List<({String emoji, int count, int lastUsed})> _decodeTapbackEmojiUsage(String? raw) {
    if (raw == null) return [];
    try {
      final usage = [
        for (final entry in (jsonDecode(raw) as List).cast<Map>())
          (emoji: entry['e'] as String, count: entry['n'] as int, lastUsed: entry['t'] as int),
      ];
      return _sortTapbackEmojiUsage(usage);
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  static List<({String emoji, int count, int lastUsed})> _sortTapbackEmojiUsage(
    List<({String emoji, int count, int lastUsed})> usage,
  ) {
    return usage..sort((a, b) => a.count != b.count ? b.count.compareTo(a.count) : b.lastUsed.compareTo(a.lastUsed));
  }

  String _replyMessageKey(String chatGuid) => '${_replyToMessagePrefix}_$chatGuid';

  String _replyMessagePartKey(String chatGuid) => '${_replyToMessagePartPrefix}_$chatGuid';

  /// Hash of the last photo [address] shared that the user updated their contact with or dismissed.
  String? getSeenSharedPhoto(String address) => service.i.getString('${_seenSharedPhotoPrefix}_$address');

  Future<void> setSeenSharedPhoto(String address, String hash) async {
    await service.i.setString('${_seenSharedPhotoPrefix}_$address', hash);
  }

  Future<void> clearSeenSharedPhoto(String address) async {
    await service.i.remove('${_seenSharedPhotoPrefix}_$address');
  }

  String? getLastOpenedChat() => service.i.getString(_lastOpenedChatKey);

  Future<void> setLastOpenedChat(String chatGuid) async {
    await service.i.setString(_lastOpenedChatKey, chatGuid);
  }

  Future<void> clearLastOpenedChat() async {
    await service.i.remove(_lastOpenedChatKey);
  }

  Future<void> saveReplyToMessageState({required String chatGuid, String? messageGuid, int? messagePart}) async {
    if (messageGuid != null && messagePart != null) {
      await service.i.setString(_replyMessageKey(chatGuid), messageGuid);
      await service.i.setInt(_replyMessagePartKey(chatGuid), messagePart);
      return;
    }

    await service.i.remove(_replyMessageKey(chatGuid));
    await service.i.remove(_replyMessagePartKey(chatGuid));
  }

  ReplyToMessageState? loadReplyToMessageState(String chatGuid) {
    final messageGuid = service.i.getString(_replyMessageKey(chatGuid));
    final messagePart = service.i.getInt(_replyMessagePartKey(chatGuid));

    if (messageGuid == null || messagePart == null) return null;
    return ReplyToMessageState(messageGuid: messageGuid, messagePart: messagePart);
  }

  RecentReplyState? getRecentReply() {
    final raw = service.i.getString(_recentReplyKey);
    if (raw == null || raw.isEmpty) return null;

    final divider = raw.indexOf('/');
    if (divider <= 0 || divider >= raw.length - 1) return null;

    return RecentReplyState(messageGuid: raw.substring(0, divider), text: raw.substring(divider + 1));
  }

  String? getRecentReplyRaw() => service.i.getString(_recentReplyKey);

  Future<void> setRecentReply({required String messageGuid, required String text}) async {
    await service.i.setString(_recentReplyKey, '$messageGuid/$text');
  }
}
