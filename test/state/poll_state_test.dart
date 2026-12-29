import 'package:bluebubbles/app/state/poll_state.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/types/constants.dart' show PayloadType;
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/models/poll.dart';
import 'package:flutter_test/flutter_test.dart';

Message _pollStateMessage({
  required String guid,
  String? associatedGuid,
  String? associatedType,
  required List<Map<String, String>> options,
  required DateTime dateCreated,
}) {
  return Message(
    guid: guid,
    balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
    associatedMessageGuid: associatedGuid,
    associatedMessageType: associatedType,
    dateCreated: dateCreated,
    payloadData: PayloadData(
      type: PayloadType.app,
      appData: [
        iMessageAppData(
          appName: 'Polls',
          url: PollPayload.encode({
            'version': 1,
            'item': {
              'orderedPollOptions': [
                for (final o in options) {'optionIdentifier': o['id'], 'text': o['text']},
              ],
            },
          }),
        ),
      ],
    ),
  );
}

Message _pollVoteMessage({
  required String guid,
  required String targetGuid,
  required List<String> selectedOptionIds,
  required DateTime dateCreated,
  bool isFromMe = true,
  int? handleId,
}) {
  return Message(
    guid: guid,
    isFromMe: isFromMe,
    handleId: handleId,
    balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
    associatedMessageGuid: targetGuid,
    associatedMessageType: AppSessionTypes.POLL_VOTE,
    dateCreated: dateCreated,
    payloadData: PollPayload.votePayload(selectedOptionIds),
  );
}

void main() {
  group('PollState', () {
    final t1 = DateTime.utc(2025, 4, 1, 12, 0);
    final t2 = DateTime.utc(2025, 4, 1, 12, 1);
    final t3 = DateTime.utc(2025, 4, 1, 12, 2);

    test('assembles poll options, tallies votes, swaps temp vote GUIDs, and removes cancelled votes', () {
      final state = PollState('poll-root');
      expect(state.poll.value, isNull);
      expect(state.hasState('poll-root'), isFalse);

      final root = _pollStateMessage(
        guid: 'poll-root',
        options: [
          {'id': 'opt-1', 'text': 'Pizza'},
          {'id': 'opt-2', 'text': 'Tacos'},
        ],
        dateCreated: t1,
      );
      state.updateMessagesInternal([root]);

      expect(state.hasState('poll-root'), isTrue);
      expect(state.poll.value, isNotNull);
      expect(state.poll.value!.options.map((o) => o.text), ['Pizza', 'Tacos']);
      expect(state.poll.value!.votesFor('opt-1'), isEmpty);

      // Optimistic temp vote from me
      final tempVote = _pollVoteMessage(
        guid: 'temp-vote-1',
        targetGuid: 'poll-root',
        selectedOptionIds: ['opt-1'],
        dateCreated: t2,
        isFromMe: true,
      );
      state.updateMessagesInternal([tempVote]);
      expect(state.poll.value!.votesFor('opt-1').length, 1);
      expect(state.poll.value!.mySelection, {'opt-1'});

      // Server confirms real vote GUID replacing temp-vote-1 with updated selection
      final realVote = _pollVoteMessage(
        guid: 'vote-real-1',
        targetGuid: 'poll-root',
        selectedOptionIds: ['opt-2'],
        dateCreated: t3,
        isFromMe: true,
      );
      state.updateMessagesInternal([realVote], replacing: 'temp-vote-1');
      expect(state.poll.value!.votesFor('opt-1'), isEmpty);
      expect(state.poll.value!.votesFor('opt-2').length, 1);
      expect(state.poll.value!.voterCount, 1);

      // Removing the vote clears the tally
      state.removeMessageInternal('vote-real-1');
      expect(state.poll.value!.votesFor('opt-2'), isEmpty);
      expect(state.poll.value!.voterCount, 0);
    });

    test('fromDatabase skips temp GUIDs and preserves fresher in-memory updates', () {
      final state = PollState('poll-root');
      final liveRoot = _pollStateMessage(
        guid: 'poll-root',
        options: [
          {'id': 'opt-1', 'text': 'Live Option'},
        ],
        dateCreated: t2,
      );
      state.updateMessagesInternal([liveRoot]);

      // DB load arrives with a temp vote (must be skipped) and an older copy of poll-root
      final staleDbRoot = _pollStateMessage(
        guid: 'poll-root',
        options: [
          {'id': 'opt-1', 'text': 'Stale DB Option'},
        ],
        dateCreated: t1,
      );
      final staleTempVote = _pollVoteMessage(
        guid: 'temp-db-vote',
        targetGuid: 'poll-root',
        selectedOptionIds: ['opt-1'],
        dateCreated: t1,
      );
      state.updateMessagesInternal([staleDbRoot, staleTempVote], fromDatabase: true);

      expect(state.poll.value!.options.single.text, 'Live Option');
      expect(state.poll.value!.votesFor('opt-1'), isEmpty);
    });
  });
}
