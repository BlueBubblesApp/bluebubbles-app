import 'package:bluebubbles/database/models.dart' hide Entity;
import 'package:bluebubbles/helpers/types/helpers/string_helpers.dart';
import 'package:flutter/foundation.dart';

class ReactionTypes {
  // ignore: non_constant_identifier_names
  static const String LOVE = "love";
  // ignore: non_constant_identifier_names
  static const String LIKE = "like";
  // ignore: non_constant_identifier_names
  static const String DISLIKE = "dislike";
  // ignore: non_constant_identifier_names
  static const String LAUGH = "laugh";
  // ignore: non_constant_identifier_names
  static const String EMPHASIZE = "emphasize";
  // ignore: non_constant_identifier_names
  static const String QUESTION = "question";

  static List<String> toList() {
    return [
      LOVE,
      LIKE,
      DISLIKE,
      LAUGH,
      EMPHASIZE,
      QUESTION,
    ];
  }

  static final Map<String, String> reactionToVerb = {
    LOVE: "loved",
    LIKE: "liked",
    DISLIKE: "disliked",
    LAUGH: "laughed at",
    EMPHASIZE: "emphasized",
    QUESTION: "questioned",
    "-$LOVE": "removed a heart from",
    "-$LIKE": "removed a like from",
    "-$DISLIKE": "removed a dislike from",
    "-$LAUGH": "removed a laugh from",
    "-$EMPHASIZE": "removed an exclamation from",
    "-$QUESTION": "removed a question mark from",
  };

  static final Map<String, String> reactionToEmoji = {
    LOVE: "❤️",
    LIKE: "👍",
    DISLIKE: "👎",
    LAUGH: "😂",
    EMPHASIZE: "❗",
    QUESTION: "❓",
  };

  static final Map<String, String> emojiToReaction = {
    "❤️": LOVE,
    "👍": LIKE,
    "👎": DISLIKE,
    "😂": LAUGH,
    "❗": EMPHASIZE,
    "❓": QUESTION,
  };

  // Servers send these as IMCore's raw type ids, with the emoji in associatedMessageEmoji
  // ignore: non_constant_identifier_names
  static const String EMOJI = "2006";
  // ignore: non_constant_identifier_names
  static const String REMOVED_EMOJI = "3006";

  // The sticker is the tapback message's attachment
  // ignore: non_constant_identifier_names
  static const String STICKER = "2007";
  // ignore: non_constant_identifier_names
  static const String REMOVED_STICKER = "3007";

  static bool isEmojiTapback(String? type) => type == EMOJI || type == REMOVED_EMOJI;

  /// What `/message/react` takes for [type]: emoji tapbacks are `emoji` / `-emoji` with the emoji sent beside it.
  static String wireReaction(String type) => !isEmojiTapback(type) ? type : (type == EMOJI ? "emoji" : "-emoji");

  static bool isStickerTapback(String? type) => type == STICKER || type == REMOVED_STICKER;

  // A sticker placed on a bubble rather than sent as a tapback
  // ignore: non_constant_identifier_names
  static const String PLACED_STICKER = "sticker";

  /// Sent with the sticker image as its attachment, through `message/sticker`
  static bool sendsSticker(String? type) => isStickerTapback(type) || type == PLACED_STICKER;

  /// The tapback a removal takes back ("-love" is "love"), for drawing a failed one in its place
  static String? addedType(String? type) => switch (type) {
        REMOVED_EMOJI => EMOJI,
        REMOVED_STICKER => STICKER,
        final t? when t.startsWith("-") => t.substring(1),
        _ => type,
      };

  static bool isRemoval(String? type) =>
      type != null && (type.startsWith("-") || type == REMOVED_EMOJI || type == REMOVED_STICKER);

  static bool isTapbackType(String? type) =>
      isEmojiTapback(type) || isStickerTapback(type) || toList().contains(type?.replaceAll("-", ""));

  /// Whether [message] is a tapback we can draw. Emoji tapbacks synced before the client stored the emoji stay hidden
  /// until the backfill fills it in. Pick each sender's latest with [isTapbackType] first, so a hidden one still
  /// replaces their earlier tapback.
  static bool isTapback(Message message) {
    final type = message.associatedMessageType;
    if (isEmojiTapback(type)) return message.associatedMessageEmoji?.isNotEmpty ?? false;
    return isTapbackType(type);
  }

  static String emojiFor(Message message) =>
      message.associatedMessageEmoji ?? reactionToEmoji[addedType(message.associatedMessageType)] ?? "X";

  /// With [inlineSticker], a sticker tapback names its sticker with a U+FFFC, for a preview that draws it there
  /// (`Message.previewInlineAttachments`).
  static String? verbFor(Message message, {bool inlineSticker = false}) {
    final type = message.associatedMessageType;
    if (isStickerTapback(type)) {
      final sticker = inlineSticker ? objectReplacementChar : "a sticker";
      return type == STICKER ? "reacted ${inlineSticker ? sticker : "with $sticker"} to" : "removed $sticker from";
    }
    if (!isEmojiTapback(type)) return reactionToVerb[type];
    // Synced before the server sent the emoji; the backfill fills it in
    final emoji = message.associatedMessageEmoji;
    if (emoji == null) return type == EMOJI ? "reacted to" : "removed a reaction from";
    return type == EMOJI ? "reacted $emoji to" : "removed $emoji from";
  }

  /// Every associated message type that's a reaction to another message: the tapbacks and their removals by name,
  /// IMCore's raw ids for those (tapbacks 2000-2007, removals 3000-3007, including emoji and sticker tapbacks), the
  /// legacy sticker and poll votes, which have no bubble of their own and were kept with the reactions before app turns
  /// were told apart. Other types, like the iMessage app session links ([AppSessionTypes.UPDATE] and
  /// [AppSessionTypes.SUPERSEDED]), are messages in their own right.
  static final List<String> associatedTypes = [
    ...toList(),
    ...toList().map((e) => "-$e"),
    for (int i = 0; i <= 7; i++) ...["${2000 + i}", "${3000 + i}"],
    "sticker",
    "1000",
    ...AppSessionTypes.pollVoteTypes,
  ];

  static bool isReactionType(String? type) => associatedTypes.contains(type);
}

/// How iMessage apps link the messages of one session (a game, a poll) through the associated message columns.
/// Every turn after the first is [UPDATE], pointing at the session's first message; Messages rewrites a turn a newer
/// one replaced to [SUPERSEDED], the first turn pointing at itself.
class AppSessionTypes {
  // ignore: non_constant_identifier_names
  static const String UPDATE = "2";
  // ignore: non_constant_identifier_names
  static const String SUPERSEDED = "3";

  /// One participant's vote on a poll, pointing at the poll's latest state. What this app sends.
  // ignore: non_constant_identifier_names
  static const String POLL_VOTE = "4000";

  /// Every type a vote arrives as. A 4001 is a vote a newer one replaced: when a voter votes again, Messages rewrites
  /// their previous [POLL_VOTE] to 4001 in place, payload and date unchanged, as it rewrites a replaced poll state to
  /// [SUPERSEDED]. A newer vote from the same voter always follows one, so counting it changes nothing: the voter's
  /// newest vote stands.
  static const List<String> pollVoteTypes = [POLL_VOTE, "4001"];

  /// In the balloon bundle id of every iMessage app message, and of no built-in balloon
  static const String extensionBalloonPlugin = "MSMessageExtensionBalloonPlugin";

  /// Matched on the suffix: the team id in the middle belongs to the developer and can change. OpenPigeon's
  /// `balloonBundleId` is built from it.
  static const String gamePigeonSuffix = ":com.gamerdelights.gamepigeon.ext";

  static bool isAppBalloon(String? balloonBundleId) => balloonBundleId?.contains(extensionBalloonPlugin) ?? false;

  static bool isGamePigeon(String? balloonBundleId) => balloonBundleId?.endsWith(gamePigeonSuffix) ?? false;

  /// Apple's built-in Polls extension (macOS 26 / iOS 26), whose team id slot is `0000000000`
  static const String _pollsSuffix = ":com.apple.messages.Polls";

  /// The balloon bundle id Messages writes on every message of a poll: its states and its votes
  static const String pollsBalloonBundleId =
      "com.apple.messages.MSMessageExtensionBalloonPlugin:0000000000$_pollsSuffix";

  static bool isPolls(String? balloonBundleId) => balloonBundleId?.endsWith(_pollsSuffix) ?? false;

  /// A poll as created or re-sent with a new choice (one of its states), rather than a vote on it
  static bool isPoll(Message message) =>
      isPolls(message.balloonBundleId) && !pollVoteTypes.contains(message.associatedMessageType);

  /// One participant's vote on a poll: their whole selection, replacing any vote of theirs before
  static bool isPollVote(Message message) =>
      pollVoteTypes.contains(message.associatedMessageType) && isPolls(message.balloonBundleId);

  /// The GUID a poll is known by, its first message, from any of its states. A re-sent state points at it as an
  /// [UPDATE] (or as [SUPERSEDED] once a newer one replaced it); the first message points at itself once replaced, or
  /// at nothing before.
  static String? pollRootGuid(Message state) {
    final type = state.associatedMessageType;
    if ((type == UPDATE || type == SUPERSEDED) && state.associatedMessageGuid != null) {
      return state.associatedMessageGuid;
    }
    return state.guid;
  }

  /// GamePigeon's App Store id, sent as a game balloon's app id
  static const int gamePigeonAppId = 1124197642;

  /// A GamePigeon game balloon: an invite or one of its turns
  static bool isGame(Message message) => isGamePigeon(message.balloonBundleId);

  /// A game turn a newer turn of the same session has replaced. Messages hides these when sent and shrinks them to
  /// the app's icon and the game when received. Messages links every turn to the session's first message as
  /// [UPDATE], then rewrites the replaced ones to [SUPERSEDED] (MessageActions.retireEarlierTurns does the same for
  /// turns sync brings in).
  static bool isEarlierTurn(Message message) =>
      (isGame(message) || isPoll(message)) && message.associatedMessageType == SUPERSEDED;

  /// Whether [turn] replaces the earlier turns of its session, which are then [isReplacedBy] it. GamePigeon and polls:
  /// a poll re-sent with a new choice replaces its earlier states (Messages rewrites the first to type 3 pointing at
  /// itself; votes name the newest state), and other apps are unmeasured.
  static bool replacesEarlierTurns(Message turn) =>
      (isGamePigeon(turn.balloonBundleId) || isPoll(turn)) &&
      turn.associatedMessageType == UPDATE &&
      turn.associatedMessageGuid != null &&
      turn.guid != null &&
      turn.dateCreated != null;

  /// Whether [earlier] is a turn of [turn]'s session that [turn] replaced: the session's first message or another
  /// [UPDATE] to it, from the same app and sent before. Never a reaction (a tapback or sticker on the first message
  /// points at it too) and never one already [SUPERSEDED].
  static bool isReplacedBy(Message earlier, Message turn) {
    final first = turn.associatedMessageGuid;
    if (earlier.guid == null || earlier.guid == turn.guid) return false;
    if (earlier.guid != first && earlier.associatedMessageGuid != first) return false;
    // A first message nobody replaced yet has no type, or type 0
    final type = earlier.associatedMessageType == "0" ? null : earlier.associatedMessageType;
    if (type != null && type != UPDATE) return false;
    if (earlier.guid != first && type != UPDATE) return false;
    final sameApp = earlier.balloonBundleId == turn.balloonBundleId ||
        (isGamePigeon(earlier.balloonBundleId) && isGamePigeon(turn.balloonBundleId));
    if (!sameApp) return false;
    return earlier.dateCreated != null && earlier.dateCreated!.isBefore(turn.dateCreated!);
  }

  /// The type to keep when a message typed [current] is replaced by one typed [incoming]. Messages never takes a
  /// replaced app turn back, so a [SUPERSEDED] turn stays one when a stale copy still says [UPDATE] (or nothing).
  static String? mergedType(String? balloonBundleId, String? current, String? incoming) {
    if (current == SUPERSEDED && isAppBalloon(balloonBundleId) && (incoming == null || incoming == UPDATE)) {
      return current;
    }
    return incoming ?? current;
  }
}

List<Message> getUniqueReactionMessages(List<Message> messages) {
  List<int> handleCache = [];
  List<Message> output = [];
  // Sort the messages, putting the latest at the top
  final ids = messages.map((e) => e.guid).toSet();
  messages.retainWhere((element) => ids.remove(element.guid));
  messages.sort(Message.sort);
  // Iterate over the messages and insert the latest reaction for each user
  for (Message msg in messages) {
    int cache = msg.isFromMe! ? 0 : msg.handleId ?? 0;
    if (!handleCache.contains(cache) && !kIsWeb) {
      handleCache.add(cache);
      // Only add the reaction if it's not a "negative", except a removal that failed: it stands in for the tapback it
      // was taking back, with its error to retry or dismiss (which brings that tapback back)
      final removal = ReactionTypes.isRemoval(msg.associatedMessageType);
      if ((!removal || msg.error > 0) && ReactionTypes.isTapback(msg)) {
        output.add(msg);
      }
    } else if (kIsWeb && !ReactionTypes.isRemoval(msg.associatedMessageType) && ReactionTypes.isTapback(msg)) {
      output.add(msg);
    }
  }

  return output;
}
