import 'package:bluebubbles/models/models.dart';
import 'package:bluebubbles/services/backend_ui_interop/event_dispatcher.dart';
import 'package:bluebubbles/services/isolates/global_isolate_types.dart';
import 'package:bluebubbles/services/isolates/isolate_event.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;

void main() {
  group('EventDispatcher', () {
    test('broadcasts emitted events to multiple listeners and closes cleanly', () async {
      final dispatcher = EventDispatcher();
      final seenA = <DispatchedEvent>[];
      final seenB = <DispatchedEvent>[];

      final subA = dispatcher.stream.listen(seenA.add);
      final subB = dispatcher.stream.listen(seenB.add);

      dispatcher.emit('chat-updated', {'guid': 'chat-1'});
      dispatcher.emit('sync-complete');
      await Future<void>.delayed(Duration.zero);

      expect(seenA.length, 2);
      expect(seenB.length, 2);
      expect(seenA[0].type, 'chat-updated');
      expect(seenA[0].data, {'guid': 'chat-1'});
      expect(seenA[1].type, 'sync-complete');
      expect(seenA[1].data, isNull);

      await subA.cancel();
      await subB.cancel();
      dispatcher.close();
    });
  });

  group('IsolateRequest / IsolateResponse / IsolateEventMessage', () {
    test('IsolateRequest round-trips uuid, type, and optional data', () {
      final req = IsolateRequest<Map<String, dynamic>>(
        uuid: 'req-1',
        type: IsolateRequestType.bulkSyncData,
        data: {'count': 5},
      );
      final map = req.toMap();
      final decoded = IsolateRequest<Map<String, dynamic>>.fromMap(map);
      expect(decoded.uuid, 'req-1');
      expect(decoded.type, IsolateRequestType.bulkSyncData);
      expect(decoded.data, {'count': 5});

      final noData = IsolateRequest<void>(uuid: 'req-2', type: IsolateRequestType.getLogs);
      expect(noData.toMap().containsKey('data'), isFalse);
    });

    test('IsolateResponse success and error factories round-trip cleanly', () {
      final ok = IsolateResponse<int>.success(uuid: 'u1', message: 'done', data: 42);
      final decodedOk = IsolateResponse<int>.fromMap(ok.toMap());
      expect(decodedOk.ok, isTrue);
      expect(decodedOk.data, 42);
      expect(decodedOk.message, 'done');
      expect(decodedOk.error, isNull);

      final err = IsolateResponse<int>.error(uuid: 'u2', error: 'timeout', message: 'retrying');
      final decodedErr = IsolateResponse<int>.fromMap(err.toMap());
      expect(decodedErr.ok, isFalse);
      expect(decodedErr.error, 'timeout');
      expect(decodedErr.message, 'retrying');
      expect(decodedErr.data, isNull);
    });

    test('IsolateEventMessage round-trips all IsolateEvent values and throws on unknown event', () {
      for (final ev in IsolateEvent.values) {
        final msg = IsolateEventMessage<Map<String, dynamic>>(type: ev, data: {'k': ev.name});
        final decoded = IsolateEventMessage<Map<String, dynamic>>.fromMap(msg.toMap());
        expect(decoded.type, ev);
        expect(decoded.data, {'k': ev.name});
      }

      expect(
        () => IsolateEventMessage.fromMap({'event': 'not_a_real_event'}),
        throwsException,
      );
    });
  });
}
