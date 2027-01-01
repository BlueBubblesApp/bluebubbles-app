import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Message error precedence', () {
    final created = DateTime.utc(2026, 12, 31, 15, 0, 0);

    test('a stale error=0 echo does not replace a stored failed message even when it fills a gap', () {
      final storedFailed = Message(
        guid: 'REAL-1',
        text: 'hello',
        isFromMe: true,
        dateCreated: created,
        error: 22,
      );
      final staleEcho = Message(
        guid: 'REAL-1',
        text: 'hello',
        isFromMe: true,
        dateCreated: created,
        error: 0,
        country: 'US',
      );

      expect(staleEcho.isNewerThan(storedFailed), isFalse);
      expect(storedFailed.isNewerThan(staleEcho), isTrue);
      expect(storedFailed.shouldTake(staleEcho), isFalse);
    });

    test('an errored update replaces a stored error=0 undelivered message with the same dateCreated', () {
      final storedUndelivered = Message(
        guid: 'REAL-2',
        text: 'hello',
        isFromMe: true,
        dateCreated: created,
        error: 0,
      );
      final failedUpdate = Message(
        guid: 'REAL-2',
        text: 'hello',
        isFromMe: true,
        dateCreated: created,
        error: 22,
      );

      expect(failedUpdate.isNewerThan(storedUndelivered), isTrue);
      expect(storedUndelivered.shouldTake(failedUpdate), isTrue);
    });
  });
}
