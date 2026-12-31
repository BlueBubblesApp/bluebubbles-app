import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/outgoing_message_handler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SentContent', () {
    test('matches text ignoring whitespace and attachment placeholder characters', () {
      final sent = SentContent(text: 'Hello   world\n');
      expect(sent.matches(Message(text: 'Hello world', dateCreated: DateTime.now()), const []), isTrue);
      expect(sent.matches(Message(text: 'Hello\uFFFCworld', dateCreated: DateTime.now()), const []), isTrue);
      expect(sent.matches(Message(text: 'Goodbye world', dateCreated: DateTime.now()), const []), isFalse);
    });

    test('matches multi-attachment sends whose filenames share a stem', () {
      final sent = SentContent(files: ['image.png', 'image.jpg']);
      final row = Message(text: '\uFFFC\uFFFC', dateCreated: DateTime.now());
      final attachments = [
        Attachment(transferName: 'image.heic'),
        Attachment(transferName: 'IMAGE.jpeg'),
      ];

      expect(sent.matches(row, attachments), isTrue);
      // Wrong multiplicity must not match
      expect(sent.matches(row, [Attachment(transferName: 'image.heic')]), isFalse);
      expect(
        sent.matches(row, [
          Attachment(transferName: 'image.heic'),
          Attachment(transferName: 'other.jpg'),
        ]),
        isFalse,
      );
    });

    test('after a failed answer, only matches rows that carry an error', () {
      final sent = SentContent(text: 'hello')..failedAt = DateTime.now();
      expect(sent.matches(Message(text: 'hello', error: 0, dateCreated: DateTime.now()), const []), isFalse);
      expect(sent.matches(Message(text: 'hello', error: 22, dateCreated: DateTime.now()), const []), isTrue);
    });
  });
}
