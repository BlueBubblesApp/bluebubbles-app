import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:bluebubbles/services/backend/sync/message_sync_deduplicator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessageSyncDeduplicator', () {
    test('suppresses identical snapshots per (chatGuid, guid) and allows changed snapshots or different chats', () {
      final dedup = MessageSyncDeduplicator();
      final payload = {
        'guid': 'm1',
        'text': 'hello',
        'nested': {'delivered': false},
      };

      expect(dedup.shouldSync('chat-1', payload), isTrue);
      // Same payload in same chat is suppressed
      expect(
        dedup.shouldSync('chat-1', {
          'guid': 'm1',
          'text': 'hello',
          'nested': {'delivered': false},
        }),
        isFalse,
      );
      // Same payload in a different chat is NOT suppressed
      expect(dedup.shouldSync('chat-2', payload), isTrue);

      // Mutating caller map in place must NOT corrupt stored snapshot
      (payload['nested'] as Map<String, dynamic>)['delivered'] = true;
      expect(
        dedup.shouldSync('chat-1', {
          'guid': 'm1',
          'text': 'hello',
          'nested': {'delivered': false},
        }),
        isFalse,
      );
      // Actual changed snapshot passes through and updates baseline
      expect(dedup.shouldSync('chat-1', payload), isTrue);
      expect(dedup.shouldSync('chat-1', payload), isFalse);

      // Messages without a guid always sync
      expect(dedup.shouldSync('chat-1', {'text': 'no guid'}), isTrue);
      expect(dedup.shouldSync('chat-1', {'text': 'no guid'}), isTrue);

      // clear() resets deduplication state
      dedup.clear();
      expect(dedup.shouldSync('chat-1', payload), isTrue);
    });
  });

  group('AttachmentQueryDescriptor', () {
    test('round-trips AND/OR descriptors and conditions cleanly via toMap/fromMap', () {
      final descriptor = AttachmentQueryDescriptor(
        logic: AttachmentQueryLogic.or,
        conditions: [
          AttachmentQueryCondition(
            field: AttachmentQueryField.mimeType,
            operator: AttachmentQueryOperator.startsWith,
            value: 'image/',
          ),
          AttachmentQueryCondition(
            field: AttachmentQueryField.totalBytes,
            operator: AttachmentQueryOperator.between,
            value: [1024, 1048576],
          ),
          AttachmentQueryCondition(
            field: AttachmentQueryField.hasLivePhoto,
            operator: AttachmentQueryOperator.equals,
            value: true,
          ),
        ],
      );

      final roundTripped = AttachmentQueryDescriptor.fromMap(descriptor.toMap());
      expect(roundTripped.logic, AttachmentQueryLogic.or);
      expect(roundTripped.conditions.length, 3);
      expect(roundTripped.conditions[0].field, AttachmentQueryField.mimeType);
      expect(roundTripped.conditions[0].operator, AttachmentQueryOperator.startsWith);
      expect(roundTripped.conditions[0].value, 'image/');
      expect(roundTripped.conditions[1].value, [1024, 1048576]);
      expect(roundTripped.conditions[2].value, isTrue);

      // Unknown logic defaults safely to AND
      final fallback = AttachmentQueryDescriptor.fromMap({'conditions': const [], 'logic': 'xor'});
      expect(fallback.logic, AttachmentQueryLogic.and);
      expect(fallback.conditions, isEmpty);
    });
  });
}
