import 'package:bluebubbles/database/extensions/entity_extensions.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Message comparison & merge logic', () {
    final t1 = DateTime.utc(2025, 1, 1, 12, 0, 0);
    final t2 = DateTime.utc(2025, 1, 1, 12, 1, 0);
    final t3 = DateTime.utc(2025, 1, 1, 12, 2, 0);

    test('isNewerThan compares dateEdited, dateRead, dateDelivered, dateDeleted, and dateCreated', () {
      final base = Message(guid: 'm1', text: 'hi', dateCreated: t1);
      final delivered = Message(guid: 'm1', text: 'hi', dateCreated: t1, dateDelivered: t2);
      final read = Message(guid: 'm1', text: 'hi', dateCreated: t1, dateDelivered: t2, dateRead: t3);
      final edited = Message(guid: 'm1', text: 'hi!', dateCreated: t1, dateEdited: t3);

      expect(delivered.isNewerThan(base), isTrue);
      expect(base.isNewerThan(delivered), isFalse);
      expect(read.isNewerThan(delivered), isTrue);
      expect(edited.isNewerThan(base), isTrue);
    });

    test('shouldTake prefers fuller copy when timestamps are equal (push -> full copy)', () {
      final pushCopy = Message(guid: 'm1', text: 'hello', dateCreated: t1);
      final fullCopy = Message(
        guid: 'm1',
        text: 'hello',
        dateCreated: t1,
        attributedBody: [AttributedBody(string: 'hello', runs: const [])],
      );

      expect(fullCopy.fillsGapsIn(pushCopy), isTrue);
      expect(pushCopy.shouldTake(fullCopy), isTrue);
      expect(fullCopy.shouldTake(pushCopy), isFalse);
    });

    test('shouldTake does not downgrade superseded iMessage app turn back to update', () {
      const bundle = AppSessionTypes.pollsBalloonBundleId;
      final superseded = Message(
        guid: 'poll-1',
        balloonBundleId: bundle,
        associatedMessageGuid: 'poll-root',
        associatedMessageType: AppSessionTypes.SUPERSEDED,
        dateCreated: t1,
      );
      final staleUpdate = Message(
        guid: 'poll-1',
        balloonBundleId: bundle,
        associatedMessageGuid: 'poll-root',
        associatedMessageType: AppSessionTypes.UPDATE,
        dateCreated: t1,
      );

      expect(superseded.shouldTake(staleUpdate), isFalse);
      expect(staleUpdate.shouldTake(superseded), isTrue);
    });

    test('Message.merge preserves non-null fields and upgrades dates and sticky flags', () {
      final older = Message(
        id: 42,
        guid: 'm1',
        text: 'original',
        dateCreated: t1,
        isBookmarked: true,
        hasEffectPlayed: true,
        metadata: {'existing': 1},
      );
      final newer = Message(
        guid: 'm1',
        text: 'updated',
        dateCreated: t1,
        dateDelivered: t2,
        dateRead: t3,
        metadata: {'added': 2},
      );

      final merged = Message.merge(older, newer);
      expect(merged.id, 42);
      // Without a newer dateEdited, existing text is preserved.
      expect(merged.text, 'original');
      expect(merged.dateDelivered, t2);
      expect(merged.dateRead, t3);
      expect(merged.isBookmarked, isTrue);
      expect(merged.hasEffectPlayed, isTrue);
      expect(merged.metadata, containsPair('existing', 1));
      expect(merged.metadata, containsPair('added', 2));

      // With a newer dateEdited, the edited text snapshot replaces the old text.
      final edited = Message(guid: 'm1', text: 'edited text', dateCreated: t1, dateEdited: t3);
      final mergedEdit = Message.merge(merged, edited);
      expect(mergedEdit.text, 'edited text');
      expect(mergedEdit.dateEdited, t3);
    });

    test('Message classification getters identify reactions, group events, and Send Later', () {
      final tapback = Message(
        guid: 'r1',
        associatedMessageGuid: 'm1',
        associatedMessageType: 'love',
      );
      expect(tapback.isReaction, isTrue);
      expect(tapback.isGroupEvent, isFalse);

      final groupRename = Message(guid: 'g1', itemType: 2, groupTitle: 'Weekend Trip');
      expect(groupRename.isGroupEvent, isTrue);
      expect(groupRename.isParticipantEvent, isTrue);

      final locationShare = Message(guid: 'g-loc', itemType: 4, groupActionType: 0);
      expect(locationShare.isGroupEvent, isTrue);
      expect(locationShare.isParticipantEvent, isFalse);

      final memberAdded = Message(guid: 'g2', itemType: 1, groupActionType: 0);
      expect(memberAdded.isGroupEvent, isTrue);
      expect(memberAdded.isParticipantEvent, isTrue);

      final sendLater = Message(guid: 's1', scheduleType: Message.sendLaterType, scheduleState: 1);
      expect(sendLater.isSendLater, isTrue);
    });
  });

  group('Chat sorting and people deduplication', () {
    test('Chat.sort orders pinned chats by pinIndex ASC NULLS LAST, then latestMessageDate DESC', () {
      final t1 = DateTime.utc(2025, 1, 1);
      final t2 = DateTime.utc(2025, 1, 2);
      final t3 = DateTime.utc(2025, 1, 3);

      final pinned0 = Chat(guid: 'p0', isPinned: true, pinIndex: 0, latestMessageDate: t1);
      final pinned1 = Chat(guid: 'p1', isPinned: true, pinIndex: 1, latestMessageDate: t3);
      final pinnedNull = Chat(guid: 'pn', isPinned: true, pinIndex: null, latestMessageDate: t3);
      final newer = Chat(guid: 'u2', isPinned: false, latestMessageDate: t2);
      final older = Chat(guid: 'u1', isPinned: false, latestMessageDate: t1);

      final list = [older, pinnedNull, newer, pinned1, pinned0]..sort(Chat.sort);
      expect(list.map((c) => c.guid).toList(), ['p0', 'p1', 'pn', 'u2', 'u1']);
    });

    test('Chat.peopleIn deduplicates merged iMessage/SMS handles sharing the same address', () {
      final h1 = Handle(id: 1, address: '+15551112222', service: 'iMessage');
      final h2 = Handle(id: 2, address: '+15551112222', service: 'SMS');
      final h3 = Handle(id: 3, address: '+15553334444', service: 'iMessage');
      final h4 = Handle(id: 4, address: 'alice@example.com', service: 'iMessage');

      final people = Chat.peopleIn([h1, h2, h3, h4]);
      expect(people.length, 3);
      expect(people.map((h) => h.id), [1, 3, 4]);
    });
  });
}
