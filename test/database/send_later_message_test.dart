import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/helpers/date_helpers.dart';
import 'package:bluebubbles/helpers/ui/message_effect_helpers.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:flutter_test/flutter_test.dart';

const _guid = 'TEST-GUID-1';
final _now = DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch);
final _due = _now.add(const Duration(days: 1));

/// A made-up server copy. A null [type] leaves the schedule keys out, as the server does once a message is sent.
Message _copy({
  String guid = _guid,
  int? type = 2,
  int? state = 2,
  DateTime? date,
  DateTime? deleted,
  DateTime? delivered,
  String text = 'hello',
}) => Message.fromMap({
  'guid': guid,
  'text': text,
  'isFromMe': true,
  'isSent': true,
  'handleId': 0,
  'dateCreated': (date ?? _due).millisecondsSinceEpoch,
  if (delivered != null) 'dateDelivered': delivered.millisecondsSinceEpoch,
  if (type != null) 'scheduleType': type,
  if (type != null) 'scheduleState': state,
  if (deleted != null) 'dateDeleted': deleted.millisecondsSinceEpoch,
});

Message _sent({DateTime? date, DateTime? delivered, String text = 'hello'}) =>
    _copy(type: null, date: date ?? _now, delivered: delivered, text: text);

/// What storing [incoming] over [stored] leaves, for the live path, which skips a stale copy and otherwise takes it.
Message _live(Message stored, Message incoming) {
  if (stored.scheduleUpdateFrom(incoming) == ScheduleUpdate.apply) stored.takeScheduleFrom(incoming);
  return stored;
}

void main() {
  group('pending', () {
    test('is type 2, state 1 to 3 and not deleted', () {
      for (final state in [1, 2, 3]) {
        expect(_copy(state: state).isPendingSendLater, isTrue, reason: 'state $state');
      }
      expect(_copy(state: 4).isPendingSendLater, isFalse);
      expect(_copy(state: 4).isRefusedSendLater, isTrue);
      expect(_copy(deleted: _now).isPendingSendLater, isFalse);
      expect(_copy(type: 1).isSendLater, isFalse);
      expect(_sent().isSendLater, isFalse);
    });

    test('shows no receipt, though the server calls it sent', () {
      expect(_copy(delivered: _now).indicatorToShow, MessageStatusIndicator.NONE);
      expect(_sent(delivered: _now).indicatorToShow, MessageStatusIndicator.DELIVERED);
    });

    test('survives a round trip through a map', () {
      final copy = Message.fromMap(_copy(state: 3).toMap());
      expect((copy.scheduleType, copy.scheduleState), (2, 3));
    });

    test('does not play its screen effect', () {
      final message = _copy()..expressiveSendStyleId = effectMap['balloons'];
      expect(newestScreenEffectMessage([message]), isNull);
      message.scheduleType = null;
      expect(newestScreenEffectMessage([message]), message);
    });
  });

  for (final (name, apply) in <(String, Message Function(Message, Message))>[
    ('live update', _live),
    ('sync merge', Message.merge),
    ('open chat merge', (stored, incoming) => Message.mergeOnto(incoming, stored)),
  ]) {
    group(name, () {
      test('canceled: is deleted though it still says pending', () {
        final result = apply(_copy(), _copy(deleted: _now));
        expect(result.dateDeleted, _now);
        expect(result.isPendingSendLater, isFalse);
      });

      test('sent early: becomes ordinary with the earlier, real send time', () {
        final result = apply(_copy(), _sent());
        expect(result.isSendLater, isFalse);
        expect(result.scheduleState, isNull);
        expect(result.dateCreated, _now);
      });

      test('moves earlier and later', () {
        final earlier = _due.subtract(const Duration(hours: 3));
        final later = _due.add(const Duration(hours: 3));
        expect(apply(_copy(), _copy(date: earlier)).dateCreated, earlier);
        expect(apply(_copy(), _copy(date: later)).dateCreated, later);
      });

      test('takes new text, which comes without an edit date', () {
        expect(apply(_copy(), _copy(text: 'changed')).text, 'changed');
      });

      test('a late pending copy changes neither a sent nor a canceled message', () {
        final sent = apply(_sent(), _copy());
        expect(sent.isSendLater, isFalse);
        expect(sent.dateCreated, _now);
        final canceled = apply(_copy(deleted: _now), _copy());
        expect(canceled.dateDeleted, _now);
      });

      test('a late cancel does not delete a message that was sent', () {
        expect(apply(_sent(), _copy(deleted: _now)).dateDeleted, isNull);
      });

      test('one stored by an app version without these fields becomes pending', () {
        expect(apply(_copy(type: null), _copy()).isPendingSendLater, isTrue);
      });

      test('refused: is no longer pending', () {
        expect(apply(_copy(state: 3), _copy(state: 4)).isRefusedSendLater, isTrue);
      });
    });
  }

  group('ordinary messages', () {
    final earlier = _now.subtract(const Duration(minutes: 5));

    test('are left to the existing rules', () {
      expect(_sent().scheduleUpdateFrom(_sent(date: earlier)), ScheduleUpdate.none);
    });

    test('never move to an earlier date', () {
      expect(Message.merge(_sent(), _sent(date: earlier)).dateCreated, _now);
      expect(Message.mergeOnto(_sent(date: earlier), _sent()).dateCreated, _now);
    });

    test('keep their text without an edit date', () {
      expect(Message.merge(_sent(), _sent(text: 'changed')).text, 'hello');
    });
  });

  group('scheduledDay', () {
    final wednesday = DateTime(2026, 1, 14, 12);

    test('is null today, a weekday within the week, a date beyond it', () {
      expect(scheduledDay(DateTime(2026, 1, 14, 23, 59), now: wednesday), isNull);
      expect(scheduledDay(DateTime(2026, 1, 15, 0, 1), now: wednesday), 'Thu');
      expect(scheduledDay(DateTime(2026, 1, 20, 9), now: wednesday, weekday: 'EEEE'), 'Tuesday');
      expect(scheduledDay(DateTime(2026, 1, 21, 9), now: wednesday), 'Jan 21');
      expect(scheduledDay(DateTime(2027, 1, 1, 9), now: wednesday), 'Jan 1, 2027');
      expect(scheduledDay(DateTime(2026, 1, 13, 9), now: wednesday), 'Jan 13');
    });
  });
}
