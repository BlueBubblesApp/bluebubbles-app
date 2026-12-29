import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReactionTypes', () {
    test('classifies classic, emoji, and sticker tapbacks and their removals', () {
      expect(ReactionTypes.isTapbackType('love'), isTrue);
      expect(ReactionTypes.isTapbackType('-love'), isTrue);
      expect(ReactionTypes.isTapbackType(ReactionTypes.EMOJI), isTrue);
      expect(ReactionTypes.isTapbackType(ReactionTypes.REMOVED_EMOJI), isTrue);
      expect(ReactionTypes.isTapbackType(ReactionTypes.STICKER), isTrue);
      expect(ReactionTypes.isTapbackType(ReactionTypes.REMOVED_STICKER), isTrue);
      expect(ReactionTypes.isTapbackType('unknown'), isFalse);

      expect(ReactionTypes.isRemoval('-like'), isTrue);
      expect(ReactionTypes.isRemoval(ReactionTypes.REMOVED_EMOJI), isTrue);
      expect(ReactionTypes.isRemoval(ReactionTypes.REMOVED_STICKER), isTrue);
      expect(ReactionTypes.isRemoval('like'), isFalse);

      expect(ReactionTypes.addedType('-love'), 'love');
      expect(ReactionTypes.addedType(ReactionTypes.REMOVED_EMOJI), ReactionTypes.EMOJI);
      expect(ReactionTypes.addedType(ReactionTypes.REMOVED_STICKER), ReactionTypes.STICKER);

      expect(ReactionTypes.wireReaction(ReactionTypes.EMOJI), 'emoji');
      expect(ReactionTypes.wireReaction(ReactionTypes.REMOVED_EMOJI), '-emoji');
      expect(ReactionTypes.wireReaction('love'), 'love');

      expect(ReactionTypes.sendsSticker(ReactionTypes.STICKER), isTrue);
      expect(ReactionTypes.sendsSticker(ReactionTypes.PLACED_STICKER), isTrue);
      expect(ReactionTypes.sendsSticker('love'), isFalse);
    });

    test('isTapback hides emoji tapbacks missing associatedMessageEmoji and verbFor/emojiFor format cleanly', () {
      final emojiNoText = Message(guid: 'r1', associatedMessageType: ReactionTypes.EMOJI);
      final emojiWithText = Message(guid: 'r2', associatedMessageType: ReactionTypes.EMOJI, associatedMessageEmoji: '🔥');
      final stickerAdded = Message(guid: 'r3', associatedMessageType: ReactionTypes.STICKER);
      final loveRemoved = Message(guid: 'r4', associatedMessageType: '-love');

      expect(ReactionTypes.isTapback(emojiNoText), isFalse);
      expect(ReactionTypes.isTapback(emojiWithText), isTrue);
      expect(ReactionTypes.emojiFor(emojiWithText), '🔥');
      expect(ReactionTypes.emojiFor(loveRemoved), '❤️');

      expect(ReactionTypes.verbFor(emojiNoText), 'reacted to');
      expect(ReactionTypes.verbFor(emojiWithText), 'reacted 🔥 to');
      expect(ReactionTypes.verbFor(stickerAdded), 'reacted with a sticker to');
      expect(ReactionTypes.verbFor(stickerAdded, inlineSticker: true), 'reacted \uFFFC to');
      expect(ReactionTypes.verbFor(loveRemoved), 'removed a heart from');
    });

    test('getUniqueReactionMessages keeps latest tapback per sender, hides successful removals, retains failed removals', () {
      final t1 = DateTime.utc(2025, 1, 1, 12, 0);
      final t2 = DateTime.utc(2025, 1, 1, 12, 1);
      final t3 = DateTime.utc(2025, 1, 1, 12, 2);

      final messages = [
        // Me: loved at t1, then switched to laugh at t2
        Message(guid: 'me-1', isFromMe: true, associatedMessageType: 'love', dateCreated: t1),
        Message(guid: 'me-2', isFromMe: true, associatedMessageType: 'laugh', dateCreated: t2),
        // Duplicate GUID should be deduplicated
        Message(guid: 'me-2', isFromMe: true, associatedMessageType: 'laugh', dateCreated: t2),
        // Handle 10: liked at t1, removed cleanly at t2 -> should not appear
        Message(guid: 'h10-1', isFromMe: false, handleId: 10, associatedMessageType: 'like', dateCreated: t1),
        Message(guid: 'h10-2', isFromMe: false, handleId: 10, associatedMessageType: '-like', dateCreated: t2),
        // Handle 20: failed removal at t3 -> should remain visible for retry
        Message(guid: 'h20-1', isFromMe: false, handleId: 20, associatedMessageType: 'love', dateCreated: t1),
        Message(guid: 'h20-2', isFromMe: false, handleId: 20, associatedMessageType: '-love', dateCreated: t3, error: 1001),
      ];

      final unique = getUniqueReactionMessages(messages);
      expect(unique.map((m) => m.guid).toList(), ['h20-2', 'me-2']);
    });
  });

  group('AppSessionTypes', () {
    const pollBundle = AppSessionTypes.pollsBalloonBundleId;
    const gpBundleA = 'com.apple.messages.MSMessageExtensionBalloonPlugin:AAA${AppSessionTypes.gamePigeonSuffix}';
    const gpBundleB = 'com.apple.messages.MSMessageExtensionBalloonPlugin:BBB${AppSessionTypes.gamePigeonSuffix}';

    test('identifies polls, poll votes, GamePigeon balloons, and pollRootGuid', () {
      final rootPoll = Message(guid: 'poll-root', balloonBundleId: pollBundle);
      final updatedPoll = Message(
        guid: 'poll-v2',
        balloonBundleId: pollBundle,
        associatedMessageType: AppSessionTypes.UPDATE,
        associatedMessageGuid: 'poll-root',
      );
      final vote = Message(
        guid: 'vote-1',
        balloonBundleId: pollBundle,
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        associatedMessageGuid: 'poll-v2',
      );
      final game = Message(guid: 'gp-1', balloonBundleId: gpBundleA);

      expect(AppSessionTypes.isPoll(rootPoll), isTrue);
      expect(AppSessionTypes.isPoll(updatedPoll), isTrue);
      expect(AppSessionTypes.isPoll(vote), isFalse);
      expect(AppSessionTypes.isPollVote(vote), isTrue);
      expect(AppSessionTypes.pollRootGuid(rootPoll), 'poll-root');
      expect(AppSessionTypes.pollRootGuid(updatedPoll), 'poll-root');
      expect(AppSessionTypes.isGame(game), isTrue);
      expect(AppSessionTypes.isAppBalloon(game.balloonBundleId), isTrue);
    });

    test('replacesEarlierTurns, isReplacedBy, and mergedType enforce monotonic session turn superseding', () {
      final t1 = DateTime.utc(2025, 1, 1, 12, 0);
      final t2 = DateTime.utc(2025, 1, 1, 12, 1);

      final firstTurn = Message(guid: 'gp-root', balloonBundleId: gpBundleA, dateCreated: t1);
      final tapbackOnFirst = Message(
        guid: 'tap-1',
        balloonBundleId: gpBundleA,
        associatedMessageGuid: 'gp-root',
        associatedMessageType: 'love',
        dateCreated: t1,
      );
      final secondTurn = Message(
        guid: 'gp-turn2',
        balloonBundleId: gpBundleB, // Different team ID prefix, still GamePigeon
        associatedMessageGuid: 'gp-root',
        associatedMessageType: AppSessionTypes.UPDATE,
        dateCreated: t2,
      );

      expect(AppSessionTypes.replacesEarlierTurns(secondTurn), isTrue);
      expect(AppSessionTypes.isReplacedBy(firstTurn, secondTurn), isTrue);
      expect(AppSessionTypes.isReplacedBy(tapbackOnFirst, secondTurn), isFalse);
      expect(AppSessionTypes.isReplacedBy(secondTurn, secondTurn), isFalse);

      // SUPERSEDED never downgrades back to UPDATE or null
      expect(
        AppSessionTypes.mergedType(pollBundle, AppSessionTypes.SUPERSEDED, AppSessionTypes.UPDATE),
        AppSessionTypes.SUPERSEDED,
      );
      expect(
        AppSessionTypes.mergedType(pollBundle, AppSessionTypes.SUPERSEDED, null),
        AppSessionTypes.SUPERSEDED,
      );
      expect(
        AppSessionTypes.mergedType(pollBundle, AppSessionTypes.UPDATE, AppSessionTypes.SUPERSEDED),
        AppSessionTypes.SUPERSEDED,
      );
    });
  });
}
