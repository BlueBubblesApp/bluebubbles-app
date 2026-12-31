import 'dart:async';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/services/backend/outgoing_message_handler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group("The header's send estimate", () {
    late OutgoingMessageHandler handler;
    late Chat chat;
    late List<double> estimates;

    setUp(() {
      OutgoingMessageHandler.longSendAfter = const Duration(milliseconds: 50);
      handler = OutgoingMessageHandler();
      chat = Chat(guid: 'iMessage;-;+15550001111');
      estimates = [];
      chat.sendProgress.listen(estimates.add);
    });

    tearDown(() => OutgoingMessageHandler.longSendAfter = const Duration(seconds: 5));

    Future<void> wait(int milliseconds) => Future<void>.delayed(Duration(milliseconds: milliseconds));

    test('a send still going after longSendAfter raises it, and its answer ends it', () async {
      final race = Completer<void>();
      handler.registerSendProgressTracker('temp-text', chat, race);
      expect(estimates, isEmpty);
      await wait(150);
      expect(estimates, [0.9]);

      handler.completeSendProgressIfExists('temp-text', Origin.outgoingMessageHandler);
      expect(race.isCompleted, isTrue);
      await wait(700);
      expect(estimates, [0.9, 1, 0]);
    });

    test('a send that uploads attachments raises none, however long it runs', () async {
      final race = Completer<void>();
      handler.registerSendProgressTracker('temp-upload', chat, race, estimated: false);
      await wait(150);
      expect(estimates, isEmpty);

      handler.completeSendProgressIfExists('temp-upload', Origin.outgoingMessageHandler);
      expect(race.isCompleted, isTrue);
      await wait(700);
      expect(estimates, isEmpty);
    });

    test("an upload's answer leaves another send's estimate showing", () async {
      handler.registerSendProgressTracker('temp-text', chat, Completer<void>());
      handler.registerSendProgressTracker('temp-upload', chat, Completer<void>(), estimated: false);
      await wait(150);
      expect(estimates, [0.9]);

      handler.completeSendProgressIfExists('temp-upload', Origin.outgoingMessageHandler);
      await wait(700);
      expect(estimates, [0.9]);

      handler.completeSendProgressIfExists('temp-text', Origin.outgoingMessageHandler);
      await wait(700);
      expect(estimates, [0.9, 1, 0]);
    });

    test('a send answered before longSendAfter raises none', () async {
      handler.registerSendProgressTracker('temp-quick', chat, Completer<void>());
      handler.completeSendProgressIfExists('temp-quick', Origin.outgoingMessageHandler);
      await wait(150);
      expect(estimates, isEmpty);
    });
  });
}
