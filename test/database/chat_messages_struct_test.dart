import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatMessages struct', () {
    final t1 = DateTime.utc(2025, 2, 1, 10, 0, 0);
    final t2 = DateTime.utc(2025, 2, 1, 10, 1, 0);
    final t3 = DateTime.utc(2025, 2, 1, 10, 2, 0);

    test('separates regular messages from reactions and indexes attachments', () {
      final struct = ChatMessages();
      expect(struct.isEmpty, isTrue);

      final att = Attachment(guid: 'att-1', transferName: 'photo.jpg');
      final msg = Message(guid: 'm1', text: 'Hello', dateCreated: t1, attachments: [att]);
      final reaction = Message(
        guid: 'r1',
        associatedMessageGuid: 'm1',
        associatedMessageType: 'love',
        dateCreated: t2,
      );

      struct.addMessages([msg, reaction]);

      expect(struct.isNotEmpty, isTrue);
      expect(struct.messages.map((m) => m.guid), ['m1']);
      expect(struct.reactions.map((m) => m.guid), ['r1']);
      expect(struct.getMessage('m1'), same(msg));
      expect(struct.getMessage('r1'), same(reaction));
      expect(struct.getAttachment('att-1'), same(att));

      struct.removeAttachments(['att-1']);
      expect(struct.getAttachment('att-1'), isNull);
    });

    test('tracks thread originators, multi-part threads, and getPreviousReply ordering', () {
      final struct = ChatMessages();
      final originator = Message(guid: 'orig', text: 'Root', dateCreated: t1);
      final reply1 = Message(
        guid: 'rep1',
        text: 'First reply',
        threadOriginatorGuid: 'orig',
        threadOriginatorPart: '0:0:4',
        dateCreated: t2,
      );
      final reply2 = Message(
        guid: 'rep2',
        text: 'Second reply',
        threadOriginatorGuid: 'orig',
        threadOriginatorPart: '0:0:4',
        dateCreated: t3,
      );
      final tempReply = Message(
        guid: 'temp-123',
        text: 'Sending reply',
        threadOriginatorGuid: 'orig',
        threadOriginatorPart: '0:0:4',
        dateCreated: t3.add(const Duration(seconds: 10)),
      );

      // Add replies before originator to verify back-linking when originator arrives later.
      struct.addMessages([reply1, reply2, tempReply, originator]);

      expect(struct.getThreadOriginator('orig'), same(originator));
      final thread = struct.threads('orig', 0);
      expect(thread.map((m) => m.guid).toSet(), {'orig', 'rep1', 'rep2'});
      expect(struct.threads('orig', 0, returnOriginator: false).map((m) => m.guid).toSet(), {'rep1', 'rep2'});

      expect(struct.getPreviousReply('orig', 0, reply1), same(originator));
      expect(struct.getPreviousReply('orig', 0, reply2), same(reply1));
      expect(struct.getPreviousReply('orig', 0, tempReply), same(reply2));
    });

    test('removeMessage removes from messages, reactions, and threads; flush clears all', () {
      final struct = ChatMessages();
      final orig = Message(guid: 'orig', text: 'Root', dateCreated: t1);
      final rep = Message(guid: 'rep', text: 'Reply', threadOriginatorGuid: 'orig', dateCreated: t2);
      final react = Message(guid: 'react', associatedMessageGuid: 'orig', associatedMessageType: 'like', dateCreated: t3);

      struct.addMessages([orig, rep, react]);
      struct.removeMessage('rep');
      expect(struct.getMessage('rep'), isNull);
      expect(struct.threads('orig', 0, returnOriginator: false), isEmpty);

      struct.removeMessage('react');
      expect(struct.getMessage('react'), isNull);

      struct.flush();
      expect(struct.isEmpty, isTrue);
      expect(struct.reactions, isEmpty);
      expect(struct.attachments, isEmpty);
    });
  });
}
