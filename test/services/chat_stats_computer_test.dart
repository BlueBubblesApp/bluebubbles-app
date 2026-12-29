import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_computer.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatStatsComputer', () {
    test('mergeWalk emits timestamps in chronological order breaking ties by lowest participantId (me first)', () {
      final events = <(int, int)>[];
      mergeWalk(
        {
          10: [100, 300],
          kMeParticipantId: [100, 200, 400],
        },
        (ms, id) => events.add((ms, id)),
      );
      expect(events, [
        (100, kMeParticipantId),
        (100, 10),
        (200, kMeParticipantId),
        (300, 10),
        (400, kMeParticipantId),
      ]);
    });

    test('computeOverview computes totals, leaderboard, averages, longest streak, and handles empty chat', () {
      final empty = computeOverview(byParticipant: const {}, attachments: 0, unattributedCount: 0);
      expect(empty.total, 0);
      expect(empty.longestStreak, 0);
      expect(empty.averagePerDay, 0);

      final d1 = DateTime(2025, 1, 1, 10, 0).millisecondsSinceEpoch;
      final d2 = DateTime(2025, 1, 2, 11, 0).millisecondsSinceEpoch;
      final d3 = DateTime(2025, 1, 3, 12, 0).millisecondsSinceEpoch;
      final d6 = DateTime(2025, 1, 6, 15, 0).millisecondsSinceEpoch;

      final overview = computeOverview(
        byParticipant: {
          kMeParticipantId: [d1, d2, d6],
          10: [d2, d3],
        },
        attachments: 4,
        unattributedCount: 1,
      );

      expect(overview.total, 5);
      expect(overview.sent, 3);
      expect(overview.received, 2);
      expect(overview.attachments, 4);
      expect(overview.longestStreak, 3); // Jan 1, 2, 3
      expect(overview.leaderboard.first.participantId, kMeParticipantId);
      expect(overview.leaderboard.first.count, 3);
      expect(overview.averagePerDay, closeTo(5 / 6, 0.001));
    });

    test('computeActivity builds hourly/weekday buckets, nightOwlRatio, gap-filled daily series, and rebuckets', () {
      final d1 = DateTime(2025, 2, 3, 1, 0).millisecondsSinceEpoch; // Mon 01:00 (night owl)
      final d2 = DateTime(2025, 2, 3, 14, 0).millisecondsSinceEpoch; // Mon 14:00
      final d3 = DateTime(2025, 2, 3, 14, 30).millisecondsSinceEpoch; // Mon 14:30
      final d4 = DateTime(2025, 2, 6, 14, 0).millisecondsSinceEpoch; // Thu 14:00 (2 silent days between)

      final activity = computeActivity(
        byParticipant: {
          kMeParticipantId: [d1, d2, d3, d4],
        },
      );

      expect(activity.peakHour, 14);
      expect(activity.byHour[14], 3);
      expect(activity.nightOwlRatio, closeTo(0.25, 0.001));
      expect(activity.busiestDayCount, 3);
      expect(activity.dailySeries.length, 4); // Mon, Tue (0), Wed (0), Thu

      final weekly = rebucket(activity.dailySeries, StatsBucketSize.week);
      expect(weekly.length, 1);
      expect(weekly.first.byParticipant[kMeParticipantId], 4);

      final monthly = rebucket(activity.dailySeries, StatsBucketSize.month);
      expect(monthly.length, 1);
    });

    test('computeEngagement computes response times, sessions, double-texts, and suppresses left-on-read in groups', () {
      final base = DateTime(2025, 3, 1, 10, 0).millisecondsSinceEpoch;
      const min = 60 * 1000;
      // Alternating turns within one session (enough samples for kMinResponseSamples = 5)
      final me = <int>[];
      final other = <int>[];
      var cursor = base;
      for (var i = 0; i < kMinResponseSamples + 2; i++) {
        me.add(cursor);
        cursor += 2 * min; // other replies in 2 min
        other.add(cursor);
        cursor += 4 * min; // me replies in 4 min
      }
      // Two consecutive messages from me separated by > kDoubleTextGapMillis
      me.add(cursor);
      me.add(cursor + kDoubleTextGapMillis + 60000);

      final dm = computeEngagement(
        byParticipant: {kMeParticipantId: me, 42: other},
        readMillis: const [],
        isGroup: false,
      );
      expect(dm.sessionsStarted[kMeParticipantId], 1);
      expect(dm.doubleTexts[kMeParticipantId], 1);
      expect(dm.responseTimes[42]!.medianMillis, 2 * min);
      expect(dm.responseTimes[kMeParticipantId]!.medianMillis, 4 * min);

      final group = computeEngagement(
        byParticipant: {kMeParticipantId: me, 42: other},
        readMillis: me,
        isGroup: true,
      );
      expect(group.readReceiptCoverage, isNull);
      expect(group.leftOnReadCount, isNull);
    });

    test('computeContent and computeReactionMatrix count words (minus stopwords), emojis, net reactions, and mimes', () {
      final content = computeContent(
        myTexts: ['Coffee espresso coffee 🔥🔥', 'Espresso time!'],
        theirTexts: ['Coffee with friends 🔥'],
        lengthsByParticipant: {
          kMeParticipantId: List.filled(kMinLengthSamples, 20),
          10: List.filled(kMinLengthSamples, 50),
        },
        reactions: const [
          (type: 'love', participantId: kMeParticipantId),
          (type: 'love', participantId: kMeParticipantId),
          (type: '-love', participantId: kMeParticipantId),
          (type: 'like', participantId: 10),
          (type: 'laugh', participantId: 20),
        ],
        attachmentMimeTypes: const ['image/jpeg', 'image/png', 'video/mp4'],
        expressiveSendStyleIds: const ['com.apple.messages.effect.CKConfettiEffect'],
        editedCount: 1,
        unsentCount: 0,
        editedCountMine: 1,
        editedCountTheirs: 0,
        unsentCountMine: 0,
        unsentCountTheirs: 0,
        sentCountMine: 2,
        receivedCountTheirs: 1,
        audioSent: 0,
        audioReceived: 0,
        audioPlayedRatio: null,
        textCoverage: 1.0,
        windowed: false,
        comparisonParticipantId: 10,
      );

      expect(content.topWords.first.word, 'coffee');
      expect(content.topWords.first.count, 3);
      expect(content.topEmoji.first.emoji, '🔥');
      expect(content.topEmoji.first.total, 3);
      expect(content.reactionsGivenByType['love'], 1); // 2 added - 1 removed
      expect(content.reactionsReceivedByType['like'], 1);
      expect(content.reactionsReceivedByType['laugh'], 0); // filtered out by comparisonParticipantId=10
      expect(content.reactionsTakenBack, 1);
      expect(content.attachmentMimeCounts, {'image': 2, 'video': 1});
      expect(content.messageLengthLeaderboard.first.participantId, 10);

      final matrix = computeReactionMatrix(
        reactionRows: const [
          ReactionMatrixRow(reactorId: kMeParticipantId, targetGuid: 'm-10', type: 'love'),
          ReactionMatrixRow(reactorId: kMeParticipantId, targetGuid: 'm-10', type: '-love'), // skipped
          ReactionMatrixRow(reactorId: 10, targetGuid: 'm-me', type: 'like'),
          ReactionMatrixRow(reactorId: 10, targetGuid: 'missing', type: 'like'), // dropped
        ],
        guidToSender: const {'m-10': 10, 'm-me': kMeParticipantId},
        participantIds: const [kMeParticipantId, 10],
        windowMonths: 6,
      );
      expect(matrix.matrix[0][1], 1); // me -> 10
      expect(matrix.matrix[1][0], 1); // 10 -> me
    });
  });
}
