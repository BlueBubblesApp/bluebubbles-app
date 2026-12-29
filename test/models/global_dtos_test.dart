import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/scheduled_message.dart';
import 'package:bluebubbles/database/global/server_payload.dart' hide PayloadType;
import 'package:bluebubbles/database/global/server_payload.dart' as server_payload show PayloadType;
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/types/constants.dart' show PayloadType;
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/models/poll.dart';
import 'package:bluebubbles/models/sticker_placement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessageSummaryInfo', () {
    test('parses retractedParts, editedParts, and list/map editedContent formats', () {
      final mapShape = MessageSummaryInfo.fromJson({
        'rp': [1],
        'editedParts': [0],
        'editedContent': {
          '0': [
            {
              'date': 1700000000.0,
              'text': {
                'values': [
                  {'string': 'old text'},
                ],
              },
            },
          ],
        },
        'originalTextRange': [0, 8],
      });

      expect(mapShape.retractedParts, [1]);
      expect(mapShape.editedParts, [0]);
      expect(mapShape.editedContent['0']?.first.text?.values.first.string, 'old text');
      expect(mapShape.originalTextRange['0'], [0, 8]);

      final roundTrip = MessageSummaryInfo.fromJson(mapShape.toJson());
      expect(roundTrip.retractedParts, [1]);
      expect(roundTrip.editedContent['0']?.first.date, 1700000000.0);
    });
  });

  group('ScheduledMessage', () {
    test('round-trips JSON cleanly with explicit send method', () {
      final json = {
        'id': 7,
        'type': 'send-message',
        'payload': {'chatGuid': 'iMessage;-;+15551234567', 'message': 'Happy Birthday!', 'method': 'private-api'},
        'scheduledFor': '2026-06-01T15:00:00.000Z',
        'schedule': {'type': 'once', 'interval': null, 'intervalType': null},
        'status': 'pending',
        'error': null,
        'sentAt': null,
        'created': '2026-05-01T10:00:00.000Z',
      };

      final msg = ScheduledMessage.fromJson(json);
      expect(msg.id, 7);
      expect(msg.payload.chatGuid, 'iMessage;-;+15551234567');
      expect(msg.payload.method, 'private-api');
      expect(msg.schedule.type, 'once');

      final serialized = msg.toJson();
      expect(serialized['id'], 7);
      expect(serialized['status'], 'pending');
    });
  });

  group('ServerPayload', () {
    test('parses unencrypted JSON string and map payloads', () {
      final payload = ServerPayload.fromJson({
        'type': 'NEW_MESAGE',
        'subtype': 'test',
        'encrypted': false,
        'partial': true,
        'encoding': 'JSON_STRING',
        'data': '{"guid":"msg-1","text":"hello"}',
      });

      expect(payload.isLegacy, isTrue);
      expect(payload.type, server_payload.PayloadType.NEW_MESAGE);
      expect(payload.isPartial, isTrue);
      expect(payload.isDict, isTrue);
      expect(payload.data['guid'], 'msg-1');
    });
  });

  group('StickerPlacement', () {
    test('parses valid finite numbers and rejects incomplete or non-finite input', () {
      final valid = StickerPlacement.tryParse({
        'xScalar': 0.25,
        'yScalar': '0.5',
        'scale': 1.2,
        'rotation': -0.3,
        'parentPreviewWidth': 240,
      });
      expect(valid, isNotNull);
      expect(StickerPlacement.tryParse(valid!.toMap()), equals(valid));

      expect(StickerPlacement.tryParse(null), isNull);
      expect(StickerPlacement.tryParse({'xScalar': 0.25}), isNull);
      expect(
        StickerPlacement.tryParse({
          'xScalar': double.nan,
          'yScalar': 0.5,
          'scale': 1.0,
          'rotation': 0.0,
          'parentPreviewWidth': 200,
        }),
        isNull,
      );
    });
  });

  group('Poll & PollPayload', () {
    Message makePollState(String guid, List<Map<String, String>> opts, DateTime created, {String? rootGuid}) {
      return Message(
        guid: guid,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        associatedMessageGuid: rootGuid,
        associatedMessageType: rootGuid != null ? AppSessionTypes.UPDATE : null,
        dateCreated: created,
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [
            iMessageAppData(
              appName: 'Polls',
              url: PollPayload.encode({
                'version': 1,
                'item': {
                  'orderedPollOptions': [
                    for (final o in opts) {'optionIdentifier': o['id'], 'text': o['text']},
                  ],
                },
              }),
            ),
          ],
        ),
      );
    }

    Message makeVote(String guid, String targetState, List<String> optionIds, DateTime created, {bool isFromMe = false, int handleId = 1}) {
      return Message(
        guid: guid,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        associatedMessageGuid: targetState,
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        isFromMe: isFromMe,
        handleId: isFromMe ? 0 : handleId,
        dateCreated: created,
        payloadData: PollPayload.votePayload(optionIds),
      );
    }

    test('assembles options from latest state and standing votes per participant', () {
      final t1 = DateTime.utc(2025, 3, 1, 10, 0);
      final t2 = DateTime.utc(2025, 3, 1, 10, 1);
      final t3 = DateTime.utc(2025, 3, 1, 10, 2);

      final s1 = makePollState('p1', [
        {'id': 'opt-a', 'text': 'Pizza'},
        {'id': 'opt-b', 'text': 'Tacos'},
      ], t1);
      final myVote1 = makeVote('v1', 'p1', ['opt-a'], t2, isFromMe: true);
      final myVote2 = makeVote('v2', 'p1', ['opt-b'], t3, isFromMe: true);
      final aliceVote = makeVote('v3', 'p1', ['opt-b'], t2, isFromMe: false, handleId: 9);

      final poll = Poll.assemble([
        PollMessage.read(s1),
        PollMessage.read(myVote1),
        PollMessage.read(myVote2),
        PollMessage.read(aliceVote),
      ]);

      expect(poll, isNotNull);
      expect(poll!.options.map((o) => o.text), ['Pizza', 'Tacos']);
      expect(poll.mySelection, {'opt-b'});
      expect(poll.voterCount, 2);
      expect(poll.votesFor('opt-b').length, 2);
      expect(poll.votesFor('opt-b').first.isFromMe, isTrue);
      expect(poll.votesFor('opt-a'), isEmpty);

      final optimistic = poll.withMySelection({'opt-a'});
      expect(optimistic.mySelection, {'opt-a'});
      expect(optimistic.votesFor('opt-a').length, 1);
    });

    test('decodes URL-safe base64 poll payload with query string and rejects invalid data URLs', () {
      final encoded = '${PollPayload.encode({'item': {'votes': []}})}?src=p&c=3';
      expect(PollPayload.decode(encoded), isA<Map>());
      expect(PollPayload.decode('https://example.com'), isNull);
      expect(PollPayload.decode('data:,%%%not-base64%%%'), isNull);
    });
  });
}
