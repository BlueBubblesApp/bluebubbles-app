import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
    }
    if (!GetIt.I.isRegistered<HandleService>()) {
      GetIt.I.registerSingleton<HandleService>(HandleService());
    }
    SettingsSvc.settings.redactedMode.value = false;
    SettingsSvc.settings.hideAttachments.value = false;
  });

  tearDown(() {
    if (GetIt.I.isRegistered<HandleService>()) {
      GetIt.I.unregister<HandleService>();
    }
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
  });

  group('MessageState', () {
    final t1 = DateTime.utc(2025, 5, 1, 12, 0);
    final t2 = DateTime.utc(2025, 5, 1, 12, 1);

    test('builds parts, tracks leading/trailing/subject predicates, and updates GUID/error derived flags', () {
      final msg = Message(
        guid: 'temp-msg-1',
        text: 'Hello world',
        subject: 'Greeting',
        isFromMe: true,
        dateCreated: t1,
      );
      final state = MessageState(msg);
      state.onInit();

      expect(state.isSending.value, isTrue);
      expect(state.isSent.value, isFalse);
      expect(state.hasError.value, isFalse);
      expect(state.parts.length, 1);
      expect(state.displayParts.length, 1);
      expect(state.isLeadingMessagePart(state.displayParts.first), isTrue);
      expect(state.isTrailingMessagePart(state.displayParts.first), isTrue);
      expect(state.hasSubjectAbove(state.displayParts.first), isTrue);
      expect(state.senderDisplayName, 'You');

      // Error stops isSending and sets hasError
      state.updateErrorInternal(1001);
      expect(state.hasError.value, isTrue);
      expect(state.isSending.value, isFalse);

      // Clearing error and swapping to real GUID marks message sent
      state.updateErrorInternal(0);
      state.updateGuidInternal('real-msg-1');
      expect(state.isSent.value, isTrue);
      expect(state.isSending.value, isFalse);
      expect(state.hasError.value, isFalse);

      state.onClose();
    });

    test('manages associated reactions (add, replace temp, remove) and tapbacksForBubble / hasVisibleTapbacks', () {
      final msg = Message(guid: 'm1', text: 'Check this out', isFromMe: true, dateCreated: t1);
      final state = MessageState(msg);
      state.onInit();
      final part = state.displayParts.first;

      // Add temp reaction
      state.addAssociatedMessageInternal(
        Message(
          id: 1,
          guid: 'temp-react-1',
          isFromMe: true,
          associatedMessageGuid: 'm1',
          associatedMessageType: 'love',
          associatedMessagePart: 0,
          dateCreated: t1,
        ),
      );
      expect(state.hasReactions.value, isTrue);
      expect(state.tapbacksForBubble(part).length, 1);
      expect(state.hasVisibleTapbacks(part), isTrue);

      // Replace temp reaction with real GUID
      state.addAssociatedMessageInternal(
        Message(
          id: 1,
          guid: 'real-react-1',
          isFromMe: true,
          associatedMessageGuid: 'm1',
          associatedMessageType: 'love',
          associatedMessagePart: 0,
          dateCreated: t2,
        ),
        tempGuid: 'temp-react-1',
      );
      expect(state.associatedMessages.length, 1);
      expect(state.associatedMessages.first.guid, 'real-react-1');

      // Remove reaction
      state.removeAssociatedMessageInternal(state.associatedMessages.first);
      expect(state.associatedMessages, isEmpty);
      expect(state.hasReactions.value, isFalse);
      expect(state.hasVisibleTapbacks(part), isFalse);

      state.onClose();
    });

    test('promotes temp AttachmentState to real GUID on updateFromMessage and evicts stale temp states', () {
      final tempAtt = Attachment(guid: 'temp-att-1', transferName: 'photo.jpg', mimeType: 'image/jpeg');
      final msg = Message(guid: 'temp-m1', isFromMe: true, attachments: [tempAtt], hasAttachments: true, dateCreated: t1);
      final state = MessageState(msg);
      final originalAttState = state.getAttachmentState('temp-att-1');
      expect(originalAttState, isNotNull);

      // Register promotion temp-att-1 -> real-att-1
      state.registerGuidPromotion('temp-att-1', 'real-att-1');
      state.updateFromMessage(
        Message(
          guid: 'real-m1',
          isFromMe: true,
          hasAttachments: true,
          dateCreated: t1,
          attachments: [
            Attachment(guid: 'real-att-1', transferName: 'photo.jpg', mimeType: 'image/jpeg', isDownloaded: true),
          ],
        ),
      );

      expect(state.getAttachmentState('temp-att-1'), isNull);
      expect(identical(state.getAttachmentState('real-att-1'), originalAttState), isTrue);
      expect(originalAttState!.guid.value, 'real-att-1');

      state.onClose();
    });

    test('triggers screen vs bubble effects and invokes onEffectPlayed callback at most once', () {
      final played = <String>[];
      final screenMsg = Message(
        guid: 'm-screen',
        text: 'Congrats!',
        isFromMe: true,
        expressiveSendStyleId: effectMap['confetti'],
        dateCreated: t1,
      );
      final screenState = MessageState(screenMsg, onEffectPlayed: played.add)..onInit();
      screenState.triggerEffect();
      expect(screenState.playScreenEffect.value, 1);
      expect(screenState.playEffectPart.value, isNull);

      screenState.markEffectPlayed();
      screenState.markEffectPlayed(); // idempotent
      expect(played, ['m-screen']);
      expect(screenState.hasEffectPlayed.value, isTrue);
      screenState.onClose();

      final bubbleMsg = Message(
        guid: 'm-bubble',
        text: 'BOOM',
        isFromMe: true,
        expressiveSendStyleId: effectMap['slam'],
        dateCreated: t1,
      );
      final bubbleState = MessageState(bubbleMsg)..onInit();
      bubbleState.triggerEffect();
      expect(bubbleState.playEffectPart.value, 0);
      expect(bubbleState.playScreenEffect.value, 0);
      bubbleState.onClose();
    });
  });
}
