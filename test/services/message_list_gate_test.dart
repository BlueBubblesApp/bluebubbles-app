import 'package:bluebubbles/services/ui/chat/message_list_gate.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
  });

  tearDown(() {
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('MessageListGate', () {
    test('runs work inline when open, queues FIFO while held, and replays in order on release', () {
      final gate = MessageListGate();
      final log = <String>[];

      gate.run(() => log.add('inline-1'));
      expect(log, ['inline-1']);
      expect(gate.isHeld, isFalse);

      gate.hold();
      expect(gate.isHeld, isTrue);
      gate.run(() => log.add('queued-1'));
      gate.run(() => log.add('queued-2'));
      expect(gate.deferredCount, 2);
      expect(log, ['inline-1']);

      gate.release();
      expect(gate.isHeld, isFalse);
      expect(gate.deferredCount, 0);
      expect(log, ['inline-1', 'queued-1', 'queued-2']);
      gate.dispose();
    });

    test('executes re-entrant run() inline during drain and isolates throwing callbacks', () {
      final gate = MessageListGate();
      final log = <String>[];

      gate.hold();
      gate.run(() {
        log.add('first-start');
        gate.run(() => log.add('reentrant'));
        log.add('first-end');
      });
      gate.run(() => throw StateError('boom'));
      gate.run(() => log.add('after-error'));

      gate.release();
      expect(log, ['first-start', 'reentrant', 'first-end', 'after-error']);
      gate.dispose();
    });

    test('watchdog force-releases after maxHold and dispose replays queued items permanently', () async {
      final gate = MessageListGate(maxHold: const Duration(milliseconds: 30));
      final log = <String>[];

      gate.hold();
      gate.run(() => log.add('watchdog-item'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(gate.isHeld, isFalse);
      expect(log, ['watchdog-item']);

      // Hold again and dispose before release -> queued work must still flush
      gate.hold();
      gate.run(() => log.add('on-dispose'));
      gate.dispose();
      expect(log, ['watchdog-item', 'on-dispose']);

      // Post-dispose hold() is ignored and run() executes inline
      gate.hold();
      expect(gate.isHeld, isFalse);
      gate.run(() => log.add('post-dispose'));
      expect(log.last, 'post-dispose');
    });
  });
}
