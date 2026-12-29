import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/chat_event/chat_event.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/poll_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_indicators.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_reactions.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_properties.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_sender.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/select_checkbox.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/reaction_details.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/reaction.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/reaction_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_error_helper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/delivered_indicator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/timestamp_separator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/reply_holder.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/state/poll_state.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show MessageReplyContext, PollPayload, ServerDetails;
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:defer_pointer/defer_pointer.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

class _TestSettingsService extends SettingsService {
  final Rx<ServerDetails> testServerDetails = const ServerDetails.empty().obs;

  @override
  ServerDetails get serverDetails => testServerDetails.value;

  @override
  ServerDetails getServerDetails() => testServerDetails.value;
}

const ServerDetails _tahoeV2Server = ServerDetails(
  macOSVersion: 26,
  macOSMinorVersion: 0,
  serverVersion: '2.0.0',
  serverVersionCode: 200,
  apiVersions: [1, 2],
);

ThemeData _testTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
  );
  return base.copyWith(
    extensions: [
      const BubbleText(bubbleText: TextStyle(fontSize: 15)),
      BubbleColors(
        iMessageBubbleColor: base.colorScheme.primary,
        oniMessageBubbleColor: base.colorScheme.onPrimary,
        receivedBubbleColor: base.colorScheme.surfaceContainerHighest,
        onReceivedBubbleColor: base.colorScheme.onSurface,
      ),
    ],
  );
}

Message _pollStateMessage({
  required String guid,
  String? associatedGuid,
  String? associatedType,
  required List<Map<String, String>> options,
  required DateTime dateCreated,
  bool isFromMe = false,
  String? ldText,
}) {
  return Message(
    guid: guid,
    isFromMe: isFromMe,
    balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
    associatedMessageGuid: associatedGuid,
    associatedMessageType: associatedType,
    dateCreated: dateCreated,
    payloadData: PayloadData(
      type: PayloadType.app,
      appData: [
        iMessageAppData(
          appName: 'Polls',
          ldText: ldText,
          url: options.isEmpty
              ? null
              : PollPayload.encode({
                  'version': 1,
                  'item': {
                    'orderedPollOptions': [
                      for (final o in options) {'optionIdentifier': o['id'], 'text': o['text']},
                    ],
                  },
                }),
        ),
      ],
    ),
  );
}

Message _pollVoteMessage({
  required String guid,
  required String targetGuid,
  required List<String> selectedOptionIds,
  required DateTime dateCreated,
  bool isFromMe = true,
  int? handleId,
  Handle? handle,
}) {
  return Message(
    guid: guid,
    isFromMe: isFromMe,
    handleId: handleId,
    handle: handle,
    balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
    associatedMessageGuid: targetGuid,
    associatedMessageType: AppSessionTypes.POLL_VOTE,
    dateCreated: dateCreated,
    payloadData: PollPayload.votePayload(selectedOptionIds),
  );
}

void _disposeCvc(ConversationViewController cvc) {
  cvc.textController.dispose();
  cvc.subjectTextController.dispose();
  cvc.focusNode.dispose();
  cvc.subjectFocusNode.dispose();
  cvc.emojiScrollController.dispose();
  cvc.scrollController.dispose();
}

Widget _wrapApp(Widget child, {MessageState? messageState, ChatState? chatState}) {
  Widget current = child;
  if (messageState != null) {
    current = MessageStateScope(messageState: messageState, child: current);
  }
  if (chatState != null) {
    current = ChatStateScope(chatState: chatState, child: current);
  }
  return GetMaterialApp(
    theme: _testTheme(),
    home: Scaffold(body: current),
  );
}

void main() {
  late _TestSettingsService settingsSvc;
  late FilesystemService filesystemSvc;
  late HandleService handleSvc;
  late ThemesService themesSvc;
  late NavigatorService navSvc;
  late ChatsService chatsSvc;

  setUp(() {
    setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    settingsSvc = _TestSettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.skin.value = Skins.iOS;
    settingsSvc.settings.redactedMode.value = false;
    settingsSvc.settings.hideContactInfo.value = true;
    settingsSvc.settings.hideMessageContent.value = true;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.spellcheck.value = false;
    settingsSvc.settings.showDeliveryTimestamps.value = true;
    settingsSvc.settings.alwaysShowAvatars.value = false;
    settingsSvc.settings.hideNamesForReactions.value = false;
    settingsSvc.settings.userName.value = 'Me';
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService();
    filesystemSvc.fontExistsOnDisk.value = false;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    handleSvc = HandleService();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    themesSvc = ThemesService();
    GetIt.I.registerSingleton<ThemesService>(themesSvc);

    navSvc = NavigatorService();
    GetIt.I.registerSingleton<NavigatorService>(navSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);
  });

  tearDown(() {
    setCapabilitiesForTesting(null);
    Get.reset();
    for (final unregister in [
      () => GetIt.I.isRegistered<ChatsService>() ? GetIt.I.unregister<ChatsService>() : null,
      () => GetIt.I.isRegistered<NavigatorService>() ? GetIt.I.unregister<NavigatorService>() : null,
      () => GetIt.I.isRegistered<ThemesService>() ? GetIt.I.unregister<ThemesService>() : null,
      () => GetIt.I.isRegistered<HandleService>() ? GetIt.I.unregister<HandleService>() : null,
      () => GetIt.I.isRegistered<FilesystemService>() ? GetIt.I.unregister<FilesystemService>() : null,
      () => GetIt.I.isRegistered<SettingsService>() ? GetIt.I.unregister<SettingsService>() : null,
      () => GetIt.I.isRegistered<BaseLogger>() ? GetIt.I.unregister<BaseLogger>() : null,
    ]) {
      unregister();
    }
  });

  group('PollBubble', () {
    final t1 = DateTime.utc(2025, 6, 1, 12, 0);
    final t2 = DateTime.utc(2025, 6, 1, 12, 1);
    final t3 = DateTime.utc(2025, 6, 1, 12, 2);

    testWidgets('renders options, vote tallies, proportional bars, reactive updates, and redacted mode', (tester) async {
      settingsSvc.testServerDetails.value = _tahoeV2Server;
      final chat = Chat(guid: 'iMessage;+;poll-chat', style: 43);
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final pollRoot = _pollStateMessage(
        guid: 'poll-root-1',
        options: [
          {'id': 'opt-pizza', 'text': 'Pizza'},
          {'id': 'opt-tacos', 'text': 'Tacos'},
        ],
        dateCreated: t1,
      );
      final pollState = PollState('poll-root-1')..updateMessagesInternal([pollRoot]);
      svc.pollStates['poll-root-1'] = pollState;

      final ms = MessageState(pollRoot)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(_wrapApp(const PollBubble(), messageState: ms));
      await tester.pump();

      expect(find.text('Poll'), findsOneWidget);
      expect(find.text('Pizza'), findsOneWidget);
      expect(find.text('Tacos'), findsOneWidget);
      expect(find.text('Add Choice'), findsOneWidget);
      expect(find.textContaining('vote'), findsNothing);

      // Add a vote from me for Pizza -> shows "1 vote", "1", checkmark, and 100% bar width
      pollState.updateMessagesInternal([
        _pollVoteMessage(
          guid: 'vote-me',
          targetGuid: 'poll-root-1',
          selectedOptionIds: ['opt-pizza'],
          dateCreated: t2,
          isFromMe: true,
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('1 vote'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.checkmark), findsOneWidget);

      final bars = tester.widgetList<AnimatedFractionallySizedBox>(find.byType(AnimatedFractionallySizedBox)).toList();
      expect(bars.length, 2);
      expect(bars[0].widthFactor, closeTo(1.0, 0.001));
      expect(bars[1].widthFactor, closeTo(0.0, 0.001));

      // Add a second voter for Tacos -> "2 votes" and 50/50 split bars
      final bob = Handle(
        id: 42,
        address: 'bob@example.com',
        contacts: [ContactV2(nativeContactId: 'bob', displayName: 'Bob')],
      );
      pollState.updateMessagesInternal([
        _pollVoteMessage(
          guid: 'vote-bob',
          targetGuid: 'poll-root-1',
          selectedOptionIds: ['opt-tacos'],
          dateCreated: t3,
          isFromMe: false,
          handleId: 42,
          handle: bob,
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('2 votes'), findsOneWidget);
      final updatedBars = tester
          .widgetList<AnimatedFractionallySizedBox>(find.byType(AnimatedFractionallySizedBox))
          .toList();
      expect(updatedBars[0].widthFactor, closeTo(0.5, 0.001));
      expect(updatedBars[1].widthFactor, closeTo(0.5, 0.001));

      // Toggle redacted mode -> real option text is hidden and replaced by fakeText
      settingsSvc.settings.redactedMode.value = true;
      await tester.pump();
      expect(find.text('Pizza'), findsNothing);
      expect(find.text('Tacos'), findsNothing);
      expect(find.text(pollState.poll.value!.options.first.fakeText), findsOneWidget);
    });

    testWidgets('optimistically toggles pending selection on tap, cancels when reverted, and gates interactivity', (tester) async {
      settingsSvc.testServerDetails.value = _tahoeV2Server;
      final chat = Chat(guid: 'iMessage;+;poll-tap', style: 43);
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final pollRoot = _pollStateMessage(
        guid: 'poll-tap-root',
        options: [
          {'id': 'opt-1', 'text': 'Option A'},
          {'id': 'opt-2', 'text': 'Option B'},
        ],
        dateCreated: t1,
      );
      final pollState = PollState('poll-tap-root')..updateMessagesInternal([pollRoot]);
      svc.pollStates['poll-tap-root'] = pollState;

      final ms = MessageState(pollRoot)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(_wrapApp(const PollBubble(), messageState: ms));
      await tester.pump();

      // Tap Option A -> optimistically shows checkmark and "1 vote" immediately before 600ms debounce fires
      await tester.tap(find.text('Option A'));
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.checkmark), findsOneWidget);
      expect(find.text('1 vote'), findsOneWidget);

      // Tap Option A again within debounce window -> reverts optimistic selection back to empty
      await tester.tap(find.text('Option A'));
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.checkmark), findsNothing);
      expect(find.text('1 vote'), findsNothing);

      // Entering select mode disables interactivity (hides Add Choice & ignores taps)
      cvc.inSelectMode.value = true;
      await tester.pump();
      expect(find.text('Add Choice'), findsNothing);
      await tester.tap(find.text('Option A'));
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.checkmark), findsNothing);

      // Leaving select mode restores Add Choice; disabling Private API disables polls reactively
      cvc.inSelectMode.value = false;
      await tester.pump();
      expect(find.text('Add Choice'), findsOneWidget);

      settingsSvc.settings.enablePrivateAPI.value = false;
      await tester.pump();
      expect(find.text('Add Choice'), findsNothing);

      // Advance past the 600ms debounce timer (which is now a no-op since selection == poll.mySelection) and unmount cleanly
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('ReplyScope truncates to 3 options with "+N more" and hides voting controls; empty payload shows fallback', (tester) async {
      settingsSvc.testServerDetails.value = _tahoeV2Server;
      final chat = Chat(guid: 'iMessage;+;poll-reply', style: 43);
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final pollRoot = _pollStateMessage(
        guid: 'poll-5-opts',
        options: [
          {'id': 'o1', 'text': 'One'},
          {'id': 'o2', 'text': 'Two'},
          {'id': 'o3', 'text': 'Three'},
          {'id': 'o4', 'text': 'Four'},
          {'id': 'o5', 'text': 'Five'},
        ],
        dateCreated: t1,
      );
      svc.pollStates['poll-5-opts'] = PollState('poll-5-opts')..updateMessagesInternal([pollRoot]);

      final ms = MessageState(pollRoot)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(
        _wrapApp(
          const ReplyScope(child: PollBubble()),
          messageState: ms,
        ),
      );
      await tester.pump();

      expect(find.text('One'), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('Three'), findsOneWidget);
      expect(find.text('Four'), findsNothing);
      expect(find.text('Five'), findsNothing);
      expect(find.text('2 more'), findsOneWidget);
      expect(find.text('Add Choice'), findsNothing);

      // Clone scope also disables Add Choice even outside ReplyScope
      await tester.pumpWidget(
        _wrapApp(
          const MessageCloneScope(child: PollBubble()),
          messageState: ms,
        ),
      );
      await tester.pump();
      expect(find.text('Four'), findsOneWidget);
      expect(find.text('Add Choice'), findsNothing);

      // Poll without decoded options falls back to ldText or "Sent a poll" (and redacted hides ldText)
      final emptyPoll = _pollStateMessage(
        guid: 'poll-empty',
        options: const [],
        dateCreated: t1,
        ldText: 'Dinner poll',
      );
      svc.pollStates['poll-empty'] = PollState('poll-empty')..updateMessagesInternal([emptyPoll]);
      final emptyMs = MessageState(emptyPoll)
        ..cvController = cvc
        ..onInit();
      addTearDown(emptyMs.onClose);

      await tester.pumpWidget(_wrapApp(const PollBubble(), messageState: emptyMs));
      await tester.pump();
      expect(find.text('Dinner poll'), findsOneWidget);

      settingsSvc.settings.redactedMode.value = true;
      await tester.pump();
      expect(find.text('Sent a poll'), findsOneWidget);
    });
  });

  group('DeliveredIndicator & DeliveredIndicatorObserver', () {
    final t1 = DateTime.now().subtract(const Duration(minutes: 5));
    final futureTime = DateTime.now().add(const Duration(hours: 2));

    testWidgets('reacts to Delivered, Delivered Quietly, Read, Kept, Scheduled, and Refused Send Later states', (tester) async {
      final msg = Message(
        guid: 'msg-status-1',
        text: 'Hello',
        isFromMe: true,
        dateCreated: t1,
      );
      final ms = MessageState(msg)..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(
        _wrapApp(const DeliveredIndicator(forceShow: false), messageState: ms),
      );
      await tester.pump();
      expect(find.byType(RichText), findsNothing);

      // Delivered quietly
      ms.dateDelivered.value = t1;
      ms.wasDeliveredQuietly.value = true;
      ms.showDeliveredIndicator.value = true;
      await tester.pump();
      expect(find.textContaining('Delivered Quietly', findRichText: true), findsOneWidget);

      // Notifying recipient removes "Quietly"
      ms.didNotifyRecipient.value = true;
      await tester.pump();
      expect(find.textContaining('Delivered Quietly', findRichText: true), findsNothing);
      expect(find.textContaining('Delivered', findRichText: true), findsOneWidget);

      // Read supersedes Delivered
      ms.dateRead.value = t1;
      ms.showReadIndicator.value = true;
      await tester.pump();
      expect(find.textContaining('Read', findRichText: true), findsOneWidget);

      // Kept audio takes precedence over Read
      ms.audioWasKept.value = t1;
      await tester.pump();
      expect(find.textContaining('Kept', findRichText: true), findsOneWidget);

      // Pending Send Later supersedes all
      msg.dateCreated = futureTime;
      msg.scheduleType = Message.sendLaterType;
      msg.scheduleState = 1;
      ms.dateCreated.value = futureTime;
      ms.scheduleType.value = Message.sendLaterType;
      ms.scheduleState.value = 1;
      await tester.pump();
      expect(find.textContaining('Scheduled for', findRichText: true), findsOneWidget);

      // Refused Send Later shows "Not sent"
      msg.scheduleState = 4;
      ms.scheduleState.value = 4;
      await tester.pump();
      expect(find.textContaining('Not sent', findRichText: true), findsOneWidget);
    });

    testWidgets('Material Sending... indicator stays for 700ms debounce and cleans up timer on early dispose', (tester) async {
      settingsSvc.settings.skin.value = Skins.Material;
      final chat = Chat(guid: 'iMessage;-;+15551112222', style: 45);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final msg = Message(
        guid: 'temp-sending-1',
        text: 'Sending now',
        isFromMe: true,
        dateCreated: t1,
      );
      final ms = MessageState(msg)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);
      expect(ms.isSending.value, isTrue);

      await tester.pumpWidget(
        _wrapApp(const DeliveredIndicator(forceShow: false), messageState: ms),
      );
      await tester.pump();
      expect(find.textContaining('Sending...', findRichText: true), findsOneWidget);

      // Transition isSending -> false; label must linger during the 700ms grace window
      ms.updateGuidInternal('real-sent-1');
      expect(ms.isSending.value, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Sending...', findRichText: true), findsOneWidget);

      // Unmount mid-timer to confirm dispose() cancels the timer with zero pending timer errors
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('DeliveredIndicatorObserver toggles visibility reactively via cvController.toggleReceiptShown', (tester) async {
      final chat = Chat(guid: 'iMessage;-;+15559998888', style: 45);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final msg = Message(
        guid: 'msg-receipt-1',
        text: 'Hi',
        isFromMe: true,
        dateCreated: t1,
      );
      final ms = MessageState(msg)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(
        _wrapApp(DeliveredIndicatorObserver(cvController: cvc), messageState: ms),
      );
      await tester.pump();
      expect(find.textContaining('Sent', findRichText: true), findsNothing);

      cvc.toggleReceiptShown('msg-receipt-1');
      await tester.pump();
      expect(find.textContaining('Sent', findRichText: true), findsOneWidget);

      cvc.toggleReceiptShown('msg-receipt-1');
      await tester.pump();
      expect(find.textContaining('Sent', findRichText: true), findsNothing);
    });
  });

  group('MessageProperties', () {
    final t1 = DateTime.utc(2025, 6, 1, 12, 0);

    testWidgets('renders effect, reply count, and Edited pill; tapping Edited toggles showEdits and media collections skip replies', (tester) async {
      final chat = Chat(guid: 'iMessage;-;props-chat', style: 45);
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final orig = Message(
        guid: 'msg-props-1',
        text: 'Edited text',
        isFromMe: true,
        expressiveSendStyleId: effectMap['slam'],
        dateCreated: t1,
      );
      final reply1 = Message(
        guid: 'reply-1',
        text: 'Nice!',
        isFromMe: false,
        threadOriginatorGuid: 'msg-props-1',
        threadOriginatorPart: '0:0:11',
        dateCreated: t1.add(const Duration(minutes: 1)),
      );
      final reply2 = Message(
        guid: 'reply-2',
        text: 'Agreed',
        isFromMe: true,
        threadOriginatorGuid: 'msg-props-1',
        threadOriginatorPart: '0:0:11',
        dateCreated: t1.add(const Duration(minutes: 2)),
      );
      svc.struct.addMessages([orig, reply1, reply2]);

      final ms = MessageState(orig)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      final editedPart = MessagePart(
        part: 0,
        text: 'Edited text',
        edits: [MessagePart(part: 0, text: 'Original text')],
      );

      await tester.pumpWidget(
        _wrapApp(MessageProperties(part: editedPart), messageState: ms),
      );
      await tester.pump();

      expect(find.textContaining('↺ sent with slam', findRichText: true), findsOneWidget);
      expect(find.textContaining('2 replies', findRichText: true), findsOneWidget);
      expect(find.textContaining('Edited', findRichText: true), findsOneWidget);

      // Verify tapping the Edited TextSpan recognizer toggles ms.showEdits
      final richText = tester.widget<RichText>(find.byType(RichText).first);
      final spans = <TextSpan>[];
      richText.text.visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      final editedSpan = spans.firstWhere((s) => s.text == 'Edited');
      expect(ms.showEdits.value, isFalse);
      (editedSpan.recognizer as dynamic).onTap();
      expect(ms.showEdits.value, isTrue);

      final effectSpan = spans.firstWhere((s) => s.text == '↺ sent with slam');
      (effectSpan.recognizer as dynamic).onTap();
      expect(ms.playEffectPart.value, 0);

      // Media collection part must omit aggregate bubble-level reply count
      final collectionPart = MessagePart(
        part: 0,
        attachments: [
          Attachment(guid: 'a1', mimeType: 'image/jpeg'),
          Attachment(guid: 'a2', mimeType: 'image/jpeg'),
        ],
      );
      expect(collectionPart.isMediaCollection, isTrue);
      await tester.pumpWidget(
        _wrapApp(MessageProperties(part: collectionPart), messageState: ms),
      );
      await tester.pump();
      expect(find.textContaining('replies', findRichText: true), findsNothing);
    });
  });

  group('ChatEvent & TimestampSeparator & MessageSender & SelectCheckbox & ErrorIndicatorObserver', () {
    final t1 = DateTime(2025, 6, 15, 14, 0);

    testWidgets('ChatEvent renders unsent messages, group events, reactive sender rename, and custom wallpaper pill', (tester) async {
      final handle = Handle(
        id: 7,
        address: 'alice@example.com',
        contacts: [ContactV2(nativeContactId: '7', displayName: 'Alice')],
      );
      final chat = Chat(guid: 'iMessage;+;group-ev', style: 43, participants: [handle]);
      final chatState = ChatState(chat);
      addTearDown(chatState.dispose);

      final unsentFromMe = Message(guid: 'u-me', isFromMe: true, dateCreated: t1);
      final msMe = MessageState(unsentFromMe)..onInit();
      addTearDown(msMe.onClose);

      await tester.pumpWidget(
        _wrapApp(
          Row(children: [ChatEvent(part: MessagePart(part: 0, isUnsent: true))]),
          messageState: msMe,
          chatState: chatState,
        ),
      );
      await tester.pump();
      expect(find.textContaining('You unsent a message'), findsOneWidget);

      // Received unsent message reflects reactive HandleState displayName changes
      final unsentFromAlice = Message(guid: 'u-alice', isFromMe: false, handle: handle, dateCreated: t1);
      final msAlice = MessageState(unsentFromAlice)..onInit();
      addTearDown(msAlice.onClose);

      await tester.pumpWidget(
        _wrapApp(
          Row(children: [ChatEvent(part: MessagePart(part: 0, isUnsent: true))]),
          messageState: msAlice,
          chatState: chatState,
        ),
      );
      await tester.pump();
      expect(find.text('Alice unsent a message'), findsOneWidget);

      handleSvc.getOrCreateHandleState(handle).displayName.value = 'Alicia';
      await tester.pump();
      expect(find.text('Alicia unsent a message'), findsOneWidget);

      // Group rename event + custom wallpaper wraps in pill Container
      final renameEvent = Message(
        guid: 'ev-rename',
        isFromMe: false,
        handle: handle,
        itemType: 2,
        groupTitle: 'Weekend Trip',
        dateCreated: t1,
      );
      final msRename = MessageState(renameEvent)..onInit();
      addTearDown(msRename.onClose);

      chatState.customBackgroundPath.value = '/fake/wallpaper.jpg';
      await tester.pumpWidget(
        _wrapApp(
          Row(children: [ChatEvent(part: MessagePart(part: 0))]),
          messageState: msRename,
          chatState: chatState,
        ),
      );
      await tester.pump();
      expect(find.textContaining('Weekend Trip'), findsOneWidget);
      expect(find.byType(Container), findsOneWidget);
    });

    testWidgets('TimestampSeparator enforces 30-min threshold on iOS/Material and day-change on Samsung', (tester) async {
      final newer = Message(guid: 'ts-new', isFromMe: true, dateCreated: t1);
      final withinThreshold = Message(
        guid: 'ts-close',
        isFromMe: true,
        dateCreated: t1.subtract(const Duration(minutes: 20)),
      );
      final overThreshold = Message(
        guid: 'ts-far',
        isFromMe: true,
        dateCreated: t1.subtract(const Duration(minutes: 45)),
      );
      final ms = MessageState(newer)..onInit();
      addTearDown(ms.onClose);

      // iOS skin: <= 30 min -> empty
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(TimestampSeparator(olderMessage: withinThreshold), messageState: ms),
      );
      expect(find.byType(RichText), findsNothing);

      // iOS skin: > 30 min -> shows formatted separator
      await tester.pumpWidget(
        _wrapApp(TimestampSeparator(olderMessage: overThreshold), messageState: ms),
      );
      expect(find.byType(RichText), findsOneWidget);

      // Samsung skin: same day -> empty even when > 30 min apart
      settingsSvc.settings.skin.value = Skins.Samsung;
      await tester.pumpWidget(
        _wrapApp(TimestampSeparator(olderMessage: overThreshold), messageState: ms),
      );
      expect(find.byType(RichText), findsNothing);

      // Samsung skin: different day -> shows date separator
      final prevDay = Message(
        guid: 'ts-prev-day',
        isFromMe: true,
        dateCreated: t1.subtract(const Duration(days: 1)),
      );
      await tester.pumpWidget(
        _wrapApp(TimestampSeparator(olderMessage: prevDay), messageState: ms),
      );
      expect(find.byType(RichText), findsOneWidget);
    });

    testWidgets('MessageSender reacts to handle displayName and returns empty outside MessageStateScope', (tester) async {
      // Outside scope -> SizedBox.shrink
      await tester.pumpWidget(_wrapApp(const MessageSender(olderMessage: null)));
      expect(find.byType(Text), findsNothing);

      final handle = Handle(
        id: 11,
        address: 'charlie@example.com',
        contacts: [ContactV2(nativeContactId: '11', displayName: 'Charlie')],
      );
      final msg = Message(guid: 'sender-msg', isFromMe: false, handle: handle, dateCreated: t1);
      final ms = MessageState(msg)..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(_wrapApp(const MessageSender(olderMessage: null), messageState: ms));
      await tester.pump();
      expect(find.text('Charlie'), findsOneWidget);

      handleSvc.getOrCreateHandleState(handle).displayName.value = 'Charles';
      await tester.pump();
      expect(find.text('Charles'), findsOneWidget);
    });

    testWidgets('SelectCheckbox toggles visibility with inSelectMode and adds/removes message in cvController.selected', (tester) async {
      final chat = Chat(guid: 'iMessage;-;select-chat', style: 45);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final msg = Message(guid: 'sel-msg-1', text: 'Pick me', isFromMe: true, dateCreated: t1);
      final ms = MessageState(msg)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      // Material skin uses Checkbox
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(_wrapApp(SelectCheckbox(controller: cvc), messageState: ms));
      await tester.pump();
      expect(find.byType(Checkbox), findsNothing);

      cvc.inSelectMode.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(Checkbox), findsOneWidget);
      expect(cvc.isSelected('sel-msg-1'), isFalse);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(cvc.isSelected('sel-msg-1'), isTrue);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(cvc.isSelected('sel-msg-1'), isFalse);

      // iOS skin uses Cupertino check_mark InkWell
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byIcon(CupertinoIcons.check_mark), findsOneWidget);
      await tester.tap(find.byIcon(CupertinoIcons.check_mark));
      await tester.pump();
      expect(cvc.isSelected('sel-msg-1'), isTrue);
    });

    testWidgets('ErrorIndicatorObserver appears on error or refused Send Later and opens MessageErrorDialog', (tester) async {
      final chat = Chat(id: 1, guid: 'iMessage;-;err-chat', style: 45);
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      final msg = Message(guid: 'err-msg-1', text: 'Failed', isFromMe: true, dateCreated: t1);
      final ms = MessageState(msg)..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(
        _wrapApp(ErrorIndicatorObserver(chat: chat, service: svc), messageState: ms),
      );
      await tester.pump();
      expect(find.byType(IconButton), findsNothing);

      // Trigger Send Later refusal -> error icon appears; tapping opens dialog with no Retry button
      msg.scheduleType = Message.sendLaterType;
      msg.scheduleState = 4;
      ms.scheduleType.value = Message.sendLaterType;
      ms.scheduleState.value = 4;
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.exclamationmark_circle), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MessageErrorDialog), findsOneWidget);
      expect(find.textContaining('refused it'), findsOneWidget);
    });
  });

  group('Reactions — ReactionWidget, ReactionHolder, ReactionSpacing & ReactionDetails', () {
    final t1 = DateTime.utc(2025, 6, 1, 12, 0);

    testWidgets('ReactionWidget renders static emoji tapback outside scope and ignores unknown reaction types', (tester) async {
      final emojiReaction = Message(
        guid: 'react-emoji-1',
        isFromMe: true,
        associatedMessageGuid: 'parent-1',
        associatedMessageType: ReactionTypes.EMOJI,
        associatedMessageEmoji: '🔥',
        associatedMessagePart: 0,
        dateCreated: t1,
      );

      await tester.pumpWidget(
        _wrapApp(
          Center(
            child: ReactionWidget(
              reaction: emojiReaction,
              tailDirection: ReactionTailDirection.left,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('🔥'), findsOneWidget);
      expect(tester.getSize(find.byType(ReactionWidget)), const Size(35, 35));

      // Material skin renders 30x30 circular reaction chip
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          Center(
            child: ReactionWidget(reaction: emojiReaction),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('🔥'), findsOneWidget);
      expect(tester.getSize(find.byType(ReactionWidget)), const Size(30, 30));

      // Null or empty associatedMessageType safely collapses to SizedBox.shrink (Size.zero)
      final emptyType = Message(
        guid: 'react-empty',
        isFromMe: true,
        associatedMessageGuid: 'parent-1',
        associatedMessageType: null,
        dateCreated: t1,
      );
      await tester.pumpWidget(_wrapApp(Center(child: ReactionWidget(reaction: emptyType))));
      await tester.pump();
      expect(tester.getSize(find.byType(ReactionWidget)), Size.zero);
    });

    testWidgets('ReactionHolder deduplicates per sender and ReactionSpacing reacts to associatedMessages changes', (tester) async {
      final parent = Message(guid: 'parent-react', text: 'Look at this', isFromMe: true, dateCreated: t1);
      final ms = MessageState(parent)..onInit();
      addTearDown(ms.onClose);
      final part = ms.displayParts.first;

      await tester.pumpWidget(
        _wrapApp(
          DeferredPointerHandler(
            child: Column(
              children: [
                ReactionSpacing(part: part, minHeightWhenNoReactions: 4),
                SizedBox(
                  width: 100,
                  height: 60,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ReactionObserver(part: part, chatGuid: 'iMessage;-;react-chat'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          messageState: ms,
        ),
      );
      await tester.pump();

      // Initially no reactions -> ReactionSpacing uses minHeightWhenNoReactions = 4
      final initialBox = tester.widget<SizedBox>(
        find.descendant(of: find.byType(ReactionSpacing), matching: find.byType(SizedBox)),
      );
      expect(initialBox.height, 4);

      // Add an emoji tapback -> ReactionSpacing grows to 12.5 and ReactionHolder renders the emoji
      ms.addAssociatedMessageInternal(
        Message(
          id: 1,
          guid: 'r-1',
          isFromMe: true,
          associatedMessageGuid: 'parent-react',
          associatedMessageType: ReactionTypes.EMOJI,
          associatedMessageEmoji: '🎉',
          associatedMessagePart: 0,
          dateCreated: t1,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final expandedBox = tester.widget<SizedBox>(
        find.descendant(of: find.byType(ReactionSpacing), matching: find.byType(SizedBox)),
      );
      expect(expandedBox.height, 12.5);
      expect(find.text('🎉'), findsOneWidget);

      // Second newer reaction from the SAME sender replaces the earlier one in ReactionHolder
      ms.addAssociatedMessageInternal(
        Message(
          id: 2,
          guid: 'r-2',
          isFromMe: true,
          associatedMessageGuid: 'parent-react',
          associatedMessageType: ReactionTypes.EMOJI,
          associatedMessageEmoji: '🚀',
          associatedMessagePart: 0,
          dateCreated: t1.add(const Duration(seconds: 5)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('🚀'), findsOneWidget);
      expect(find.text('🎉'), findsNothing);

      // Unmount cleanly without AnimationController leak
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('ReactionDetails renders sender names and respects hideNamesForReactions toggle', (tester) async {
      final bob = Handle(
        id: 21,
        address: 'bob@example.com',
        contacts: [ContactV2(nativeContactId: '21', firstName: 'Bobby', displayName: 'Bobby Tables')],
      );
      final reactions = [
        Message(
          guid: 'rd-me',
          isFromMe: true,
          associatedMessageType: ReactionTypes.EMOJI,
          associatedMessageEmoji: '🔥',
          dateCreated: t1,
        ),
        Message(
          guid: 'rd-bob',
          isFromMe: false,
          handle: bob,
          handleId: 21,
          associatedMessageType: ReactionTypes.EMOJI,
          associatedMessageEmoji: '👏',
          dateCreated: t1,
        ),
      ];

      await tester.pumpWidget(_wrapApp(ReactionDetails(reactions: reactions)));
      await tester.pump();

      expect(find.text('Me'), findsOneWidget);
      expect(find.text('Bobby'), findsOneWidget);
      expect(find.text('🔥'), findsOneWidget);
      expect(find.text('👏'), findsOneWidget);

      // Fresh build with hideNamesForReactions enabled hides sender labels while keeping emoji glyphs
      settingsSvc.settings.hideNamesForReactions.value = true;
      await tester.pumpWidget(_wrapApp(ReactionDetails(key: const ValueKey('hidden'), reactions: reactions)));
      await tester.pump();
      expect(find.text('Me'), findsNothing);
      expect(find.text('Bobby'), findsNothing);
      expect(find.text('🔥'), findsOneWidget);
      expect(find.text('👏'), findsOneWidget);
    });
  });

  group('ReplyHolder', () {
    final t1 = DateTime(2025, 6, 15, 14, 30);

    testWidgets('displays reply preview & scheduled date, redacts reactively, and clears on close tap', (tester) async {
      final handle = Handle(
        id: 30,
        address: 'dana@example.com',
        contacts: [ContactV2(nativeContactId: '30', displayName: 'Dana Scully')],
      );
      final chat = Chat(guid: 'iMessage;-;reply-chat', style: 45, participants: [handle]);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      await tester.pumpWidget(_wrapApp(ReplyHolder(controller: cvc)));
      await tester.pump();

      // Hidden when neither replyToMessage nor scheduledDate is set
      expect(find.byType(IconButton), findsNothing);

      // Set reply target -> iOS shows "Replying to Dana Scully - Secret text"
      final target = Message(
        guid: 'reply-target-1',
        text: 'Secret text',
        isFromMe: false,
        handle: handle,
        dateCreated: t1,
      );
      cvc.replyToMessage = MessageReplyContext(target, 0);
      await tester.pump();

      expect(find.textContaining('Replying to', findRichText: true), findsOneWidget);
      expect(find.textContaining('Dana Scully', findRichText: true), findsOneWidget);
      expect(find.textContaining('Secret text', findRichText: true), findsOneWidget);

      // Enabling redacted mode hides real contact name and real message text reactively
      settingsSvc.settings.redactedMode.value = true;
      await tester.pump();
      expect(find.textContaining('Secret text', findRichText: true), findsNothing);

      // Tapping close button clears both replyToMessage and scheduledDate
      settingsSvc.settings.redactedMode.value = false;
      cvc.scheduledDate.value = DateTime(2025, 6, 16, 9, 0);
      await tester.pump();
      expect(find.textContaining('Scheduling for', findRichText: true), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(cvc.replyToMessage, isNull);
      expect(cvc.scheduledDate.value, isNull);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('ReplyBubble (Material skin) renders quoted sender/text, redacts reactively, and handles missing part', (tester) async {
      settingsSvc.settings.skin.value = Skins.Material;
      final handle = Handle(
        id: 31,
        address: 'fox@example.com',
        contacts: [ContactV2(nativeContactId: '31', displayName: 'Fox Mulder')],
      );
      final chat = Chat(guid: 'iMessage;-;reply-bubble-chat', style: 45, participants: [handle]);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final quoted = Message(
        guid: 'quoted-msg-1',
        text: 'The truth is out there',
        isFromMe: false,
        handle: handle,
        dateCreated: t1,
      );
      final ms = MessageState(quoted)
        ..cvController = cvc
        ..onInit();
      addTearDown(ms.onClose);

      await tester.pumpWidget(
        _wrapApp(
          ReplyBubble(part: 0, showAvatar: false, cvController: cvc),
          messageState: ms,
        ),
      );
      await tester.pump();

      expect(find.textContaining('Fox Mulder', findRichText: true), findsOneWidget);
      expect(find.textContaining('The truth is out there', findRichText: true), findsOneWidget);

      // Redacted mode updates preview in place
      settingsSvc.settings.redactedMode.value = true;
      await tester.pump();
      expect(find.textContaining('The truth is out there', findRichText: true), findsNothing);

      // Missing part index renders explicit fallback instead of substituting another part
      settingsSvc.settings.redactedMode.value = false;
      await tester.pumpWidget(
        _wrapApp(
          ReplyBubble(part: 99, showAvatar: false, cvController: cvc),
          messageState: ms,
        ),
      );
      await tester.pump();
      expect(find.textContaining('Failed to parse thread parts!', findRichText: true), findsOneWidget);
    });
  });
}
