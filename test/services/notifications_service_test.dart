import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/poll.dart';
import 'package:bluebubbles/services/backend/notifications/desktop_notification.dart';
import 'package:bluebubbles/services/backend/notifications/toast_button_images.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' hide Message;
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:universal_io/io.dart';

class _WindowsXmlCall {
  final int id;
  final String xml;
  final bool suppressPopup;
  final tz.TZDateTime? scheduledDate;

  _WindowsXmlCall({
    required this.id,
    required this.xml,
    this.suppressPopup = false,
    this.scheduledDate,
  });
}

class _LinuxShowCall {
  final int id;
  final String? title;
  final String? body;
  final String? payload;
  final NotificationDetails? details;

  _LinuxShowCall({
    required this.id,
    this.title,
    this.body,
    this.payload,
    this.details,
  });
}

class _FakeWindowsPlugin extends Fake implements FlutterLocalNotificationsWindows {
  final List<_WindowsXmlCall> shownXml = [];
  final List<_WindowsXmlCall> scheduledXml = [];
  List<PendingNotificationRequest> pending = [];
  bool throwOnSchedule = false;

  @override
  Future<void> showRawXml({
    required int id,
    required String xml,
    Map<String, String> bindings = const <String, String>{},
    bool suppressPopup = false,
  }) async {
    shownXml.add(_WindowsXmlCall(id: id, xml: xml, suppressPopup: suppressPopup));
  }

  @override
  Future<void> zonedScheduleRawXml({
    required int id,
    required tz.TZDateTime scheduledDate,
    required String xml,
  }) async {
    if (throwOnSchedule) throw StateError('schedule failed');
    scheduledXml.add(_WindowsXmlCall(id: id, xml: xml, scheduledDate: scheduledDate));
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async => pending;
}

class _FakeLocalNotificationsPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  _FakeLocalNotificationsPlugin({this.windowsImpl});

  final _FakeWindowsPlugin? windowsImpl;
  final List<_LinuxShowCall> linuxShows = [];
  final List<int> cancelledIds = [];
  bool cancelAllCalled = false;
  List<ActiveNotification> activeNotifications = [];
  bool throwOnShow = false;

  @override
  T? resolvePlatformSpecificImplementation<T extends FlutterLocalNotificationsPlatform>() {
    if (T == FlutterLocalNotificationsWindows && windowsImpl != null) {
      return windowsImpl as T;
    }
    return null;
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    if (throwOnShow) throw StateError('show failed');
    linuxShows.add(_LinuxShowCall(id: id, title: title, body: body, payload: payload, details: notificationDetails));
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelledIds.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalled = true;
  }

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async => activeNotifications;
}

class _ControllableLifecycleService extends LifecycleService {
  bool aliveOverride = true;

  @override
  bool get isAlive => aliveOverride;
}

Uint8List _makeAvatarPng() {
  final image = img.Image(width: 16, height: 16);
  img.fill(image, color: img.ColorRgba8(70, 130, 180, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _waitUntil(bool Function() predicate, {Duration timeout = const Duration(seconds: 2)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void _resetNotificationsStatics() {
  NotificationsService.failedToast = null;
  NotificationsService.aliasesToast = null;
  NotificationsService.aliasesToastText = null;
  for (final t in NotificationsService.debounceTimers.values) {
    t.cancel();
  }
  NotificationsService.debounceTimers.clear();
  for (final t in NotificationsService.facetimeTimeouts.values) {
    t.cancel();
  }
  NotificationsService.facetimeTimeouts.clear();
  NotificationsService.facetimeNotifications.clear();
  NotificationsService.activeToasts.clear();
  NotificationsService.pendingMessages.clear();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.UTC);
  });

  late Directory tempDir;
  late SettingsService settingsSvc;
  late FilesystemService filesystemSvc;
  late ChatsService chatsSvc;
  late _ControllableLifecycleService lifecycleSvc;
  late NotificationsService notifSvc;
  late _FakeWindowsPlugin fakeWindowsPlugin;
  late _FakeLocalNotificationsPlugin fakePlugin;
  late List<MethodCall> bbChannelCalls;
  late List<MethodCall> flnpChannelCalls;
  late List<Map<String, dynamic>> mockActiveAndroidNotifs;

  const bbChannel = MethodChannel('com.bluebubbles.messaging');
  const flnpChannel = MethodChannel('dexterous.com/flutter/local_notifications');

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_notif_svc_test_');
    await GetIt.I.reset();
    Get.reset();
    _resetNotificationsStatics();
    setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isWindows: true));

    bbChannelCalls = [];
    flnpChannelCalls = [];
    mockActiveAndroidNotifs = [];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(bbChannel, (call) async {
      bbChannelCalls.add(call);
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(flnpChannel, (call) async {
      flnpChannelCalls.add(call);
      if (call.method == 'getActiveNotifications') {
        return mockActiveAndroidNotifs;
      }
      return null;
    });

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.desktopNotifications.value = true;
    settingsSvc.settings.hideTextPreviews.value = false;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.showReplyField.value = true;
    settingsSvc.settings.desktopNotificationSoundPath.value = null;
    settingsSvc.settings.notifyOnChatList.value = false;
    settingsSvc.settings.globalTextDetection.value = '';
    settingsSvc.settings.notificationReactionAction.value = true;
    settingsSvc.settings.notificationReactionActionType.value = ReactionTypes.LIKE;
    settingsSvc.settings.actionList.assignAll(['Mark Read', ReactionTypes.LOVE, ReactionTypes.LIKE]);
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    final handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    lifecycleSvc = _ControllableLifecycleService()..aliveOverride = true;
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc, signalsReady: true);
    GetIt.I.signalReady(lifecycleSvc);

    final methodChannelSvc = MethodChannelService();
    methodChannelSvc.channel = bbChannel;
    methodChannelSvc.actions = MethodChannelActions(methodChannelSvc);
    GetIt.I.registerSingleton<MethodChannelService>(methodChannelSvc, signalsReady: true);
    GetIt.I.signalReady(methodChannelSvc);

    GetIt.I.registerSingleton<OutgoingMessageHandler>(OutgoingMessageHandler());

    notifSvc = NotificationsService();
    GetIt.I.registerSingleton<NotificationsService>(notifSvc);

    fakeWindowsPlugin = _FakeWindowsPlugin();
    fakePlugin = _FakeLocalNotificationsPlugin(windowsImpl: fakeWindowsPlugin);
    DesktopNotifications.registerPlugin(fakePlugin);
    DesktopNotifications.registerMessageInteractionHandler(null);
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    _resetNotificationsStatics();
    await DesktopNotifications.cancelAll();
    DesktopNotifications.registerMessageInteractionHandler(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(bbChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(flnpChannel, null);
    setCapabilitiesForTesting(null);
    Get.reset();
    await Database.close();
    await GetIt.I.reset();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  // ── 1. Pre-ready Startup Queueing (MUST run before markReady flips static _ready=true) ──
  group('DesktopNotifications — Startup Queueing & markReady()', () {
    test('queues message interactions until markReady(), replays in order, and appends focusWindow=false open after action/reply', () {
      final dispatched = <DesktopMessageInteraction>[];
      DesktopNotifications.registerMessageInteractionHandler(dispatched.add);

      const data = DesktopMessageData(
        chatGuid: 'iMessage;-;+15550001111',
        messageGuid: 'msg-1',
        actions: ['mark-read', 'love'],
      );

      // Deliver a reply and a tapback action before markReady().
      DesktopNotifications.handleResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: data.actionPayload('reply'),
          data: const {'reply': 'On my way!'},
        ),
      );
      DesktopNotifications.handleResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: data.actionPayload('action:1'),
        ),
      );

      expect(dispatched, isEmpty);

      // First markReady() replays both in order + synthetic open with focusWindow=false.
      DesktopNotifications.markReady();
      expect(dispatched, hasLength(3));
      expect(dispatched[0].reply, 'On my way!');
      expect(dispatched[0].data.chatGuid, 'iMessage;-;+15550001111');
      expect(dispatched[1].action, 'love');
      expect(dispatched[2].action, isNull);
      expect(dispatched[2].reply, isNull);
      expect(dispatched[2].focusWindow, isFalse);

      // Subsequent markReady() is a safe no-op; new responses dispatch immediately.
      DesktopNotifications.markReady();
      expect(dispatched, hasLength(3));

      DesktopNotifications.handleResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotification,
          payload: data.payload,
        ),
      );
      expect(dispatched, hasLength(4));
      expect(dispatched.last.focusWindow, isTrue);
    });
  });

  // ── 2. Suppression Rules ──
  group('Notification Suppression Rules — Chat.shouldMuteNotification & tryCreateNewMessageNotification', () {
    test('Chat.shouldMuteNotification handles mute, muteIndividuals, temporaryMute, textDetection, and globalTextDetection', () {
      final alice = Handle(address: '+15551112222');
      final bob = Handle(address: '+15553334444');
      final msgFromAlice = Message(guid: 'm1', text: 'Need urgent help!', handle: alice, isFromMe: false);
      final msgFromBob = Message(guid: 'm2', text: 'Just saying hi', handle: bob, isFromMe: false);

      // Unmuted chat allows everything.
      final normalChat = Chat(guid: 'c-norm', chatIdentifier: 'norm');
      expect(normalChat.shouldMuteNotification(msgFromAlice), isFalse);

      // Permanent mute suppresses everything.
      final mutedChat = Chat(guid: 'c-mute', chatIdentifier: 'mute', muteType: 'mute');
      expect(mutedChat.shouldMuteNotification(msgFromAlice), isTrue);

      // Mute individuals suppresses only listed addresses.
      final muteIndiv = Chat(
        guid: 'c-indiv',
        chatIdentifier: 'indiv',
        muteType: 'mute_individuals',
        muteArgs: '+15551112222,+15559998888',
      );
      expect(muteIndiv.shouldMuteNotification(msgFromAlice), isTrue);
      expect(muteIndiv.shouldMuteNotification(msgFromBob), isFalse);

      // Temporary mute suppresses while future, allows when expired or malformed.
      final futureIso = DateTime.now().add(const Duration(hours: 1)).toIso8601String();
      final pastIso = DateTime.now().subtract(const Duration(hours: 1)).toIso8601String();
      expect(
        Chat(guid: 'c-tmp1', chatIdentifier: 't1', muteType: 'temporary_mute', muteArgs: futureIso)
            .shouldMuteNotification(msgFromAlice),
        isTrue,
      );
      expect(
        Chat(guid: 'c-tmp2', chatIdentifier: 't2', muteType: 'temporary_mute', muteArgs: pastIso)
            .shouldMuteNotification(msgFromAlice),
        isFalse,
      );
      expect(
        Chat(guid: 'c-tmp3', chatIdentifier: 't3', muteType: 'temporary_mute', muteArgs: 'not-a-date')
            .shouldMuteNotification(msgFromAlice),
        isFalse,
      );

      // Per-chat text detection is case-insensitive & trimmed.
      final textDetect = Chat(
        guid: 'c-td',
        chatIdentifier: 'td',
        muteType: 'text_detection',
        muteArgs: ' URGENT , emergency ',
      );
      expect(textDetect.shouldMuteNotification(msgFromAlice), isFalse);
      expect(textDetect.shouldMuteNotification(msgFromBob), isTrue);

      // Global text detection overrides even a muted chat when keyword matches,
      // and suppresses an unmuted chat when keyword does not match.
      settingsSvc.settings.globalTextDetection.value = 'urgent, fire';
      expect(mutedChat.shouldMuteNotification(msgFromAlice), isFalse);
      expect(normalChat.shouldMuteNotification(msgFromBob), isTrue);
    });

    test('tryCreateNewMessageNotification suppresses isFromMe, unresolved handle, isKeptAudio, dateRead, muted chat, and active chat', () async {
      // Use desktop capability with a pre-created avatar file to keep test ultra-fast.
      final avatarPath = p.join(tempDir.path, 'alice.png');
      File(avatarPath).writeAsBytesSync(_makeAvatarPng());
      final handle = await HandleRepo.upsertHandle(
        Handle(address: '+15550009999', contacts: [ContactV2(nativeContactId: 'c-alice', displayName: 'Alice', avatarPath: avatarPath)]),
      );
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15550009999', chatIdentifier: '+15550009999', handles: [handle]),
        syncHandles: true,
      );

      // 1. Self-sent -> suppressed.
      await notifSvc.tryCreateNewMessageNotification(
        Message(guid: 'm-self', text: 'me', isFromMe: true, handle: handle, dateCreated: DateTime.now()),
        chat,
      );
      expect(NotificationsService.pendingMessages, isEmpty);

      // 2. Missing handle & handleFk -> suppressed safely.
      await notifSvc.tryCreateNewMessageNotification(
        Message(guid: 'm-no-handle', text: 'ghost', isFromMe: false, dateCreated: DateTime.now()),
        chat,
      );
      expect(NotificationsService.pendingMessages, isEmpty);

      // 3. Kept audio message (itemType == 5 && subject != null) -> suppressed.
      await notifSvc.tryCreateNewMessageNotification(
        Message(
          guid: 'm-kept',
          itemType: 5,
          subject: 'Audio Message',
          isFromMe: false,
          handle: handle,
          dateCreated: DateTime.now(),
        ),
        chat,
      );
      expect(NotificationsService.pendingMessages, isEmpty);

      // 4. Already read on another device (dateRead != null) -> suppressed.
      await notifSvc.tryCreateNewMessageNotification(
        Message(
          guid: 'm-read',
          text: 'already read',
          isFromMe: false,
          handle: handle,
          dateCreated: DateTime.now(),
          dateRead: DateTime.now(),
        ),
        chat,
      );
      expect(NotificationsService.pendingMessages, isEmpty);

      // 5. Active/open chat while foregrounded -> suppressed.
      final chatState = chatsSvc.getOrCreateChatState(chat);
      chatState.updateActiveInternal(true);
      chatState.updateAliveInternal(true);
      await notifSvc.tryCreateNewMessageNotification(
        Message(guid: 'm-active', text: 'open chat', isFromMe: false, handle: handle, dateCreated: DateTime.now()),
        chat,
      );
      expect(NotificationsService.pendingMessages, isEmpty);

      // 6. Same active chat when window unfocused (!isAlive) -> ALLOWED! Also resolves handleFk from Drift DB!
      lifecycleSvc.aliveOverride = false;
      await notifSvc.tryCreateNewMessageNotification(
        Message(guid: 'm-bg', text: 'window unfocused', isFromMe: false, handleFk: handle.id, dateCreated: DateTime.now()),
        chat,
      );
      expect(NotificationsService.pendingMessages[chat.guid], hasLength(1));
      expect(NotificationsService.pendingMessages[chat.guid]!.first.text, 'window unfocused');
    });

    test('tryCreateNewMessageNotification mobile chat-list suppression respects notifyOnChatList and NavigationSvc.onChatList', () async {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      final handle = Handle(address: '+15551230000', defaultPhone: '+15551230000');
      final chat = Chat(id: 7, guid: 'iMessage;-;+15551230000', chatIdentifier: '+15551230000', handles: [handle]);
      final msg = Message(
        guid: 'm-mob-1',
        text: 'Hello mobile',
        isFromMe: false,
        handle: handle,
        dateCreated: DateTime.utc(2025, 6, 1, 12, 0),
      );

      // Active on chat list with notifyOnChatList=false -> suppressed.
      NavigationSvc.openSection.value = null;
      settingsSvc.settings.notifyOnChatList.value = false;
      await notifSvc.tryCreateNewMessageNotification(msg, chat);
      expect(bbChannelCalls, isEmpty);

      // Enabling notifyOnChatList=true -> delivers mobile notification via MethodChannel.
      settingsSvc.settings.notifyOnChatList.value = true;
      await notifSvc.tryCreateNewMessageNotification(msg, chat);
      expect(bbChannelCalls, hasLength(1));
      expect(bbChannelCalls.first.method, 'create-incoming-message-notification');
      final args = Map<String, dynamic>.from(bbChannelCalls.first.arguments as Map);
      expect(args['chat_guid'], chat.guid);
      expect(args['message_guid'], 'm-mob-1');
      expect(args['message_text'], 'Hello mobile');
      expect(args['show_reaction_action'], isTrue);
      expect(args['reaction_type'], ReactionTypes.LIKE);

      // With notifyOnChatList=false but user in Settings (onChatList == false) -> delivers notification.
      bbChannelCalls.clear();
      settingsSvc.settings.notifyOnChatList.value = false;
      NavigationSvc.openSection.value = AppSection.settings;
      await notifSvc.tryCreateNewMessageNotification(msg, chat);
      expect(bbChannelCalls, hasLength(1));
    });

    test('desktopNotifications=false toggle suppresses showDesktopNotif', () {
      settingsSvc.settings.desktopNotifications.value = false;
      final chat = Chat(guid: 'iMessage;-;+15557770000', chatIdentifier: '+15557770000');
      final msg = Message(guid: 'm-off', text: 'hi', isFromMe: false, dateCreated: DateTime.now());
      notifSvc.showDesktopNotif('hi', chat, 'Alice', 'Alice', msg, false, false);
      expect(NotificationsService.pendingMessages, isEmpty);
      expect(NotificationsService.debounceTimers, isEmpty);
    });
  });

  // ── 3. Content Formatting & Privacy ──
  group('Content Formatting & Privacy — getNotificationText, Redacted Mode, Reactions & Rich Previews', () {
    test('hideTextPreviews redacts notification body to "iMessage" on mobile and desktop', () async {
      settingsSvc.settings.hideTextPreviews.value = true;
      expect(notifSvc.hideContent, isTrue);

      final handle = Handle(address: '+15550001111');
      final chat = Chat(id: 3, guid: 'iMessage;-;+15550001111', chatIdentifier: '+15550001111', handles: [handle]);
      final msg = Message(
        guid: 'm-secret',
        text: 'Top secret OTP 987654',
        isFromMe: false,
        handle: handle,
        dateCreated: DateTime.utc(2025, 6, 1),
      );

      // Desktop path queues "iMessage" instead of secret text.
      await notifSvc.createNotification(chat, msg);
      await _waitUntil(() => NotificationsService.pendingMessages[chat.guid]?.isNotEmpty ?? false);
      expect(NotificationsService.pendingMessages[chat.guid]!.first.text, 'iMessage');

      // Mobile path sends "iMessage" over MethodChannel.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      await notifSvc.createNotification(chat, msg);
      expect(bbChannelCalls, hasLength(1));
      final args = Map<String, dynamic>.from(bbChannelCalls.first.arguments as Map);
      expect(args['message_text'], 'iMessage');

      // Null `isFromMe` is safely treated as false instead of throwing TypeError.
      final nullFromMeMsg = Message(guid: 'm-null-from-me', text: 'hi', isFromMe: null, handle: handle);
      await notifSvc.createNotification(chat, nullFromMeMsg);
    });

    test('getNotificationText handles redacted mode (hideMessageContent & hideContactInfo), edited/unsent, and Invisible Ink', () {
      final alice = Handle(
        address: '+15551110000',
        contacts: [ContactV2(nativeContactId: 'c-a1', displayName: 'Alice Smith', firstName: 'Alice', lastName: 'Smith')],
      );

      final plain = Message(guid: 'm1', text: 'Meet at five', isFromMe: false, handle: alice);
      expect(plain.getNotificationText(withSender: true), 'Alice Smith: Meet at five');
      expect(plain.getNotificationText(withSender: true, hideContactInfo: true), 'Someone: Meet at five');

      final redacted = plain.getNotificationText(hideMessageContent: true);
      expect(redacted, isNot('Meet at five'));
      expect(redacted.split(' '), hasLength(3));

      // Edited with new text displays updated text; unsent (empty text + dateEdited != null) shows "Unsent message".
      final edited = Message(guid: 'm2', text: 'Updated text', isFromMe: false, handle: alice, dateEdited: DateTime.now());
      expect(edited.getNotificationText(), 'Updated text');

      final unsent = Message(guid: 'm3', text: '', isFromMe: false, handle: alice, dateEdited: DateTime.now());
      expect(unsent.getNotificationText(), 'Unsent message');
      expect(unsent.getNotificationText(withSender: true), 'Alice Smith: Unsent message');

      final empty = Message(guid: 'm4', text: '', isFromMe: false, handle: alice);
      expect(empty.getNotificationText(), 'Empty message');

      // Invisible Ink.
      final ink = Message(
        guid: 'm5',
        text: 'Hidden message',
        isFromMe: false,
        handle: alice,
        expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.invisibleink',
      );
      expect(ink.getNotificationText(), 'Message sent with Invisible Ink');
    });

    test('getNotificationText formats classic tapbacks, removals, emoji tapbacks, sticker tapbacks, Genmoji, and missing-target fallback', () {
      final alice = Handle(
        address: '+15551110000',
        contacts: [ContactV2(nativeContactId: 'c-a1', displayName: 'Alice Smith', firstName: 'Alice', lastName: 'Smith')],
      );
      final targetText = Message(guid: 'm-target', text: 'See you tonight!', isFromMe: true);

      // Classic tapback & removal.
      final love = Message(
        guid: 'r1',
        associatedMessageGuid: 'm-target',
        associatedMessageType: ReactionTypes.LOVE,
        isFromMe: false,
        handle: alice,
      );
      expect(love.getNotificationText(associatedTarget: targetText), 'Alice loved “See you tonight!”');

      final removeLove = Message(
        guid: 'r2',
        associatedMessageGuid: 'm-target',
        associatedMessageType: '-${ReactionTypes.LOVE}',
        isFromMe: false,
        handle: alice,
      );
      expect(
        removeLove.getNotificationText(associatedTarget: targetText),
        'Alice removed a heart from “See you tonight!”',
      );

      // Emoji tapback & removal + null-emoji backfill fallback.
      final fire = Message(
        guid: 'r3',
        associatedMessageGuid: 'm-target',
        associatedMessageType: ReactionTypes.EMOJI,
        associatedMessageEmoji: '🔥',
        isFromMe: false,
        handle: alice,
      );
      expect(fire.getNotificationText(associatedTarget: targetText), 'Alice reacted 🔥 to “See you tonight!”');

      final removeFire = Message(
        guid: 'r4',
        associatedMessageGuid: 'm-target',
        associatedMessageType: ReactionTypes.REMOVED_EMOJI,
        associatedMessageEmoji: '🔥',
        isFromMe: true,
      );
      expect(removeFire.getNotificationText(associatedTarget: targetText), 'You removed 🔥 from “See you tonight!”');

      final pendingEmoji = Message(
        guid: 'r5',
        associatedMessageGuid: 'm-target',
        associatedMessageType: ReactionTypes.EMOJI,
        associatedMessageEmoji: null,
        isFromMe: false,
        handle: alice,
      );
      expect(pendingEmoji.getNotificationText(associatedTarget: targetText), 'Alice reacted to “See you tonight!”');

      // Sticker tapback.
      final stickerAtt = Attachment(guid: 'stk-att', mimeType: 'image/heic', transferName: 's.heic');
      final stickerTapback = Message(
        guid: 'r6',
        associatedMessageGuid: 'm-target',
        associatedMessageType: ReactionTypes.STICKER,
        isFromMe: false,
        handle: alice,
        attachments: [stickerAtt],
      );
      expect(
        stickerTapback.getNotificationText(associatedTarget: targetText),
        'Alice reacted with a sticker to “See you tonight!”',
      );
      expect(
        stickerTapback.getNotificationText(associatedTarget: targetText, keepInlineAttachments: true),
        'Alice reacted \uFFFC to “See you tonight!”',
      );

      // Reaction targeting Invisible Ink hides target text.
      final targetInk = Message(
        guid: 'm-ink',
        text: 'secret',
        expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.invisibleink',
      );
      expect(
        love.getNotificationText(associatedTarget: targetInk),
        'Alice loved a message with Invisible Ink',
      );

      // Reaction targeting specific part of multi-part attributedBody.
      final multiPartTarget = Message(
        guid: 'm-multipart',
        text: 'First partSecond part',
        isFromMe: true,
        attributedBody: [
          AttributedBody(
            string: 'First partSecond part',
            runs: [
              Run(range: [0, 10], attributes: Attributes(messagePart: 0)),
              Run(range: [10, 11], attributes: Attributes(messagePart: 1)),
            ],
          ),
        ],
      );
      final part1Reaction = Message(
        guid: 'r-part1',
        associatedMessageGuid: 'm-multipart',
        associatedMessageType: ReactionTypes.EMPHASIZE,
        associatedMessagePart: 1,
        isFromMe: false,
        handle: alice,
      );
      expect(part1Reaction.getNotificationText(associatedTarget: multiPartTarget), 'Alice emphasized “Second part”');

      // Missing target falls back to Apple's localized text with lowercased first character.
      final orphanReaction = Message(
        guid: 'r7',
        associatedMessageGuid: 'm-missing',
        associatedMessageType: ReactionTypes.LAUGH,
        text: 'Laughed at “something old”',
        isFromMe: false,
        handle: alice,
      );
      expect(orphanReaction.getNotificationText(), 'Alice laughed at “something old”');

      // Inline Genmoji message strips or keeps U+FFFC depending on keepInlineAttachments.
      final genmojiAtt = Attachment(guid: 'gen-1', mimeType: 'image/heic', transferName: 'genmoji.heic');
      final genmojiMsg = Message(
        guid: 'm-gen',
        text: 'Hi \uFFFC there',
        isFromMe: false,
        handle: alice,
        attachments: [genmojiAtt],
        attributedBody: [
          AttributedBody(
            string: 'Hi \uFFFC there',
            runs: [
              Run(range: [0, 3], attributes: Attributes(messagePart: 0)),
              Run(
                range: [3, 1],
                attributes: Attributes(
                  messagePart: 0,
                  attachmentGuid: 'gen-1',
                  emojiImage: true,
                ),
              ),
              Run(range: [4, 6], attributes: Attributes(messagePart: 0)),
            ],
          ),
        ],
      );
      expect(genmojiMsg.getNotificationText(keepInlineAttachments: true), 'Hi \uFFFC there');
      expect(genmojiMsg.getNotificationText(keepInlineAttachments: false), isNot(contains('\uFFFC')));
    });

    test('getNotificationText formats attachment-only previews, URL previews, Polls, Poll votes, and GamePigeon', () {
      final alice = Handle(address: '+15551110000', contacts: [ContactV2(nativeContactId: 'c-a2', displayName: 'Alice', firstName: 'Alice')]);

      Message attMsg(List<Attachment> atts, {String? associatedMessageType, String? associatedMessageGuid}) => Message(
            guid: 'm-att',
            isFromMe: false,
            handle: alice,
            hasAttachments: atts.isNotEmpty,
            attachments: atts,
            associatedMessageType: associatedMessageType,
            associatedMessageGuid: associatedMessageGuid,
          );

      expect(attMsg([Attachment(mimeType: 'image/jpeg', transferName: 'a.jpg')]).getNotificationText(), '1 Photo');
      expect(
        attMsg([
          Attachment(mimeType: 'image/jpeg', transferName: 'a.jpg'),
          Attachment(mimeType: 'image/png', transferName: 'b.png'),
        ]).getNotificationText(),
        '2 Photos',
      );
      expect(attMsg([Attachment(mimeType: 'video/mp4', transferName: 'v.mp4')]).getNotificationText(), '1 Video');
      expect(attMsg([Attachment(mimeType: 'audio/caf', transferName: 'a.caf')]).getNotificationText(), '1 Audio message');
      expect(attMsg([Attachment(mimeType: 'image/gif', transferName: 'g.gif')]).getNotificationText(), '1 GIF');
      expect(attMsg([Attachment(mimeType: 'text/x-vcard', transferName: 'c.vcf')]).getNotificationText(), '1 Contact card');
      expect(attMsg([Attachment(mimeType: 'text/x-vlocation', transferName: 'loc.vcf')]).getNotificationText(), '1 Location');
      expect(attMsg([Attachment(mimeType: 'application/pdf', transferName: 'f.pdf')]).getNotificationText(), '1 PDF');
      expect(
        attMsg([Attachment(mimeType: null, transferName: 'p.pluginPayloadAttachment')]).getNotificationText(),
        '1 Link',
      );
      expect(
        attMsg(
          [Attachment(mimeType: 'image/heic', transferName: 's.heic')],
          associatedMessageType: 'sticker',
          associatedMessageGuid: 'm-parent',
        ).getNotificationText(),
        '1 Sticker',
      );
      expect(
        attMsg([
          Attachment(mimeType: 'image/jpeg', transferName: 'a.jpg'),
          Attachment(mimeType: 'video/mp4', transferName: 'b.mp4'),
        ]).getNotificationText(),
        '1 Photo & 1 Video',
      );
      expect(
        attMsg([
          Attachment(mimeType: 'image/jpeg', transferName: 'a.jpg'),
          Attachment(mimeType: 'video/mp4', transferName: 'b.mp4'),
          Attachment(mimeType: 'application/pdf', transferName: 'c.pdf'),
        ]).getNotificationText(),
        '1 Photo, 1 Video, 1 PDF',
      );

      // Fallback when hasAttachments=true but attachments list is unloaded.
      expect(Message(guid: 'm-unloaded', isFromMe: false, hasAttachments: true).getNotificationText(), 'Attachment');

      // URL preview strips www. and appends domain.
      final urlMsg = Message(
        guid: 'm-url',
        text: 'https://www.example.com/post',
        isFromMe: false,
        handle: alice,
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [UrlPreviewData(title: 'Cool Article', url: 'https://www.example.com/post')],
        ),
      );
      expect(urlMsg.getNotificationText(), 'Website: Cool Article (example.com)');
      expect(urlMsg.getNotificationText(withSender: true), 'Alice: Website: Cool Article (example.com)');

      // GamePigeon uses ldText (e.g. "Anagrams").
      final gpMsg = Message(
        guid: 'm-gp',
        isFromMe: false,
        handle: alice,
        balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:TEAM1:com.gamerdelights.gamepigeon.ext',
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [iMessageAppData(appName: 'GamePigeon', ldText: 'Anagrams')],
        ),
      );
      expect(gpMsg.getNotificationText(), 'Anagrams');

      // Poll creation, vote, and removed vote.
      final pollUrl = PollPayload.encode({
        'version': 1,
        'item': {
          'orderedPollOptions': [
            {'optionIdentifier': 'opt-1', 'text': 'Pizza'},
            {'optionIdentifier': 'opt-2', 'text': 'Sushi'},
          ],
        },
      });
      final pollMsg = Message(
        guid: 'm-poll',
        isFromMe: false,
        handle: alice,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [iMessageAppData(appName: 'Polls', url: pollUrl)],
        ),
      );
      expect(pollMsg.getNotificationText(), 'Poll: Pizza, Sushi');

      final voteMsg = Message(
        guid: 'm-vote',
        isFromMe: false,
        handle: alice,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        associatedMessageGuid: 'm-poll',
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        payloadData: PollPayload.votePayload(['opt-2']),
      );
      expect(voteMsg.getNotificationText(associatedTarget: pollMsg), 'Alice voted for “Sushi”');

      final unvoteMsg = Message(
        guid: 'm-unvote',
        isFromMe: false,
        handle: alice,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        associatedMessageGuid: 'm-poll',
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        payloadData: PollPayload.votePayload(const []),
      );
      expect(unvoteMsg.getNotificationText(associatedTarget: pollMsg), 'Alice removed their vote in a poll');
    });
  });

  // ── 4. PendingToastItem Batching, Ordering, Overflow & Clearing ──
  group('PendingToastItem & Desktop Notification Batching', () {
    test('PendingToastItem.senderText formats with and without sender prefix', () {
      final dmItem = PendingToastItem(sender: null, text: 'Hello', isReaction: false, isGroupEvent: false);
      expect(dmItem.senderText, 'Hello');

      final groupItem = PendingToastItem(sender: 'Alice', text: 'Hello', isReaction: false, isGroupEvent: false);
      expect(groupItem.senderText, 'Alice: Hello');
    });

    test('debounces rapid messages, formats single-sender vs multi-sender group titles, and computes overflow attribution', () async {
      // Use Linux plugin path here so ToastButtonImages is not invoked during Windows action-image generation.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isLinux: true));
      final linuxPlugin = _FakeLocalNotificationsPlugin();
      DesktopNotifications.registerPlugin(linuxPlugin);

      final avatarFile = File(p.join(tempDir.path, 'avatar.png'))..writeAsBytesSync(_makeAvatarPng());
      final alice = Handle(address: '+15550001', contacts: [ContactV2(nativeContactId: 'c-g1', displayName: 'Alice Smith', avatarPath: avatarFile.path)]);
      final bob = Handle(address: '+15550002', contacts: [ContactV2(nativeContactId: 'c-g2', displayName: 'Bob Jones')]);
      final groupChat = Chat(
        guid: 'iMessage;+;chat123',
        chatIdentifier: 'chat123',
        displayName: 'Weekend Trip',
        style: 43,
        handles: [alice, bob],
      );

      final t0 = DateTime.utc(2025, 6, 1, 10, 0);
      // 1. Single sender in group -> title is "Weekend Trip: Alice", single message actions include Mark Read + tapbacks.
      notifSvc.showDesktopNotif(
        'Are we ready?',
        groupChat,
        'Weekend Trip',
        'Alice Smith',
        Message(guid: 'g1', text: 'Are we ready?', dateCreated: t0),
        false,
        false,
      );
      await _waitUntil(() => linuxPlugin.linuxShows.length == 1);
      expect(linuxPlugin.linuxShows.last.title, 'Weekend Trip: Alice');
      expect(linuxPlugin.linuxShows.last.body, 'Are we ready?');
      final singleActions = linuxPlugin.linuxShows.last.details!.linux!.actions;
      expect(singleActions.map((a) => a.label), equals(['Mark Read', '❤️', '👍']));

      // 2. Five more messages from Bob arrive rapidly -> debounced into ONE toast, multi-sender prefixes body,
      // overflow (>4 lines) shows "+2 earlier messages", and action collapses to "Mark 6 Messages Read".
      for (var i = 2; i <= 6; i++) {
        notifSvc.showDesktopNotif(
          'Line $i',
          groupChat,
          'Weekend Trip',
          'Bob Jones',
          Message(guid: 'g$i', text: 'Line $i', dateCreated: t0.add(Duration(seconds: i))),
          false,
          false,
        );
      }
      await _waitUntil(() => linuxPlugin.linuxShows.length == 2);
      expect(linuxPlugin.linuxShows.last.title, 'Weekend Trip');
      expect(linuxPlugin.linuxShows.last.body, 'Bob: Line 3\nBob: Line 4\nBob: Line 5\nBob: Line 6');
      final batchActions = linuxPlugin.linuxShows.last.details!.linux!.actions;
      expect(batchActions.map((a) => a.label), equals(['Mark 6 Messages Read']));
    });

    test('multipleMessages with showMarkRead=false still populates DesktopMessageData.actions (BUG-4)', () async {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isLinux: true));
      final linuxPlugin = _FakeLocalNotificationsPlugin();
      DesktopNotifications.registerPlugin(linuxPlugin);

      // Configure tapbacks WITHOUT "Mark Read".
      settingsSvc.settings.actionList.assignAll([ReactionTypes.LOVE, ReactionTypes.LIKE]);

      final avatarFile = File(p.join(tempDir.path, 'dm.png'))..writeAsBytesSync(_makeAvatarPng());
      final alice = Handle(address: '+15550003', contacts: [ContactV2(nativeContactId: 'c-d1', displayName: 'Alice', avatarPath: avatarFile.path)]);
      final dmChat = Chat(guid: 'iMessage;-;+15550003', chatIdentifier: '+15550003', handles: [alice]);

      notifSvc.showDesktopNotif('First', dmChat, 'Alice', 'Alice', Message(guid: 'd1', dateCreated: DateTime.now()), false, false);
      notifSvc.showDesktopNotif('Second', dmChat, 'Alice', 'Alice', Message(guid: 'd2', dateCreated: DateTime.now()), false, false);
      await _waitUntil(() => linuxPlugin.linuxShows.length == 1);

      // No button labels rendered, because multipleMessages && !showMarkRead -> actionLabels == [].
      expect(linuxPlugin.linuxShows.first.details!.linux!.actions, isEmpty);

      // toastActions is empty when multipleMessages && !showMarkRead.
      final decoded = DesktopMessageData.fromPayload(linuxPlugin.linuxShows.first.payload!);
      expect(decoded!.actions, isEmpty);
    });

    test('clearDesktopNotificationsForChat with readBefore preserves newer messages and clears when all are read', () async {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isLinux: true));
      final linuxPlugin = _FakeLocalNotificationsPlugin();
      DesktopNotifications.registerPlugin(linuxPlugin);

      final avatarFile = File(p.join(tempDir.path, 'a2.png'))..writeAsBytesSync(_makeAvatarPng());
      final alice = Handle(address: '+15550004', contacts: [ContactV2(nativeContactId: 'c-c1', displayName: 'Alice', avatarPath: avatarFile.path)]);
      final chat = Chat(guid: 'iMessage;-;+15550004', chatIdentifier: '+15550004', handles: [alice]);

      final t1 = DateTime.utc(2025, 6, 1, 10, 0);
      final t2 = DateTime.utc(2025, 6, 1, 10, 5);
      notifSvc.showDesktopNotif('Older', chat, 'Alice', 'Alice', Message(guid: 'c1', dateCreated: t1), false, false);
      notifSvc.showDesktopNotif('Newer', chat, 'Alice', 'Alice', Message(guid: 'c2', dateCreated: t2), false, false);
      await _waitUntil(() => linuxPlugin.linuxShows.length == 1);
      final toastId = NotificationsService.activeToasts[chat.guid];
      expect(toastId, isNotNull);

      // readBefore between t1 and t2 drops Older but keeps Newer and leaves toast active.
      await notifSvc.clearDesktopNotificationsForChat(chat.guid, readBefore: t1.millisecondsSinceEpoch);
      expect(NotificationsService.pendingMessages[chat.guid], hasLength(1));
      expect(NotificationsService.pendingMessages[chat.guid]!.single.text, 'Newer');
      expect(NotificationsService.activeToasts[chat.guid], toastId);

      // readBefore >= t2 clears everything and cancels the active toast.
      await notifSvc.clearDesktopNotificationsForChat(chat.guid, readBefore: t2.millisecondsSinceEpoch);
      expect(NotificationsService.pendingMessages.containsKey(chat.guid), isFalse);
      expect(NotificationsService.activeToasts.containsKey(chat.guid), isFalse);
      expect(linuxPlugin.cancelledIds, contains(toastId));
    });
  });

  // ── 5. Failed-to-send, Aliases Removed, FaceTime & Reminders ──
  group('NotificationsService — Failed-to-send, Aliases Removed, FaceTime & Reminders', () {
    test('createFailedToSend and clearFailedToSend work on desktop and mobile (regular & scheduled)', () async {
      final chat = Chat(id: 42, guid: 'iMessage;-;+15550005555', chatIdentifier: '+15550005555');

      // Desktop regular.
      await notifSvc.createFailedToSend(chat);
      expect(NotificationsService.failedToast, isNotNull);
      expect(fakeWindowsPlugin.shownXml, hasLength(1));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('Failed to send message'));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('Tap to see more details or retry'));

      // Desktop scheduled replaces previous text toast.
      final firstId = NotificationsService.failedToast!;
      await notifSvc.createFailedToSend(chat, scheduled: true);
      expect(fakePlugin.cancelledIds, contains(firstId));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('Failed to send scheduled message'));

      await notifSvc.clearFailedToSend(0);
      expect(NotificationsService.failedToast, isNull);

      // Mobile regular & scheduled use deterministic signed IDs on ERROR_CHANNEL.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
      await notifSvc.createFailedToSend(chat, scheduled: false);
      await notifSvc.createFailedToSend(chat, scheduled: true);
      final showCalls = flnpChannelCalls.where((c) => c.method == 'show').toList();
      expect(showCalls, hasLength(2));
      expect((showCalls[0].arguments as Map)['id'], 42 + 75000);
      expect((showCalls[0].arguments as Map)['payload'], chat.guid);
      expect((showCalls[1].arguments as Map)['id'], -(42 + 75000));
      expect((showCalls[1].arguments as Map)['payload'], '${chat.guid}-scheduled');

      await notifSvc.clearFailedToSend(42 + 75000);
      final cancelArgs = Map<String, dynamic>.from(
        flnpChannelCalls.where((c) => c.method == 'cancel').last.arguments as Map,
      );
      expect(cancelArgs['id'], 42 + 75000);
    });

    test('createAliasesRemovedNotification formats single/multi aliases and deduplicates on desktop and mobile', () async {
      // Desktop: single alias shown once, duplicate ignored, changed list replaces old toast.
      await notifSvc.createAliasesRemovedNotification(['me@icloud.com']);
      expect(fakeWindowsPlugin.shownXml, hasLength(1));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('me@icloud.com has been deregistered!'));

      await notifSvc.createAliasesRemovedNotification(['me@icloud.com']);
      expect(fakeWindowsPlugin.shownXml, hasLength(1)); // deduplicated

      final prevToastId = NotificationsService.aliasesToast!;
      await notifSvc.createAliasesRemovedNotification(['me@icloud.com', '+15551112222']);
      expect(fakePlugin.cancelledIds, contains(prevToastId));
      expect(fakeWindowsPlugin.shownXml, hasLength(2));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('The following aliases have been deregistered:'));

      // Mobile: skips showing when an identical active notification (-3) already exists.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
      mockActiveAndroidNotifs = [
        {'id': -3, 'body': 'me@icloud.com has been deregistered!'},
      ];
      await notifSvc.createAliasesRemovedNotification(['me@icloud.com']);
      expect(flnpChannelCalls.where((c) => c.method == 'show'), isEmpty);

      mockActiveAndroidNotifs = [];
      await notifSvc.createAliasesRemovedNotification(['me@icloud.com']);
      expect(flnpChannelCalls.where((c) => c.method == 'show'), hasLength(1));
    });

    test('createIncomingFaceTimeNotification and clearFaceTimeNotification manage desktop toasts/timers and mobile IDs', () async {
      final avatar = _makeAvatarPng();
      await notifSvc.showPersistentDesktopFaceTimeNotif('call-12345678', 'Alice', avatar, true);
      expect(NotificationsService.facetimeNotifications.containsKey('call-12345678'), isTrue);
      expect(NotificationsService.facetimeTimeouts['call-12345678']?.isActive, isTrue);
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('useButtonStyle="true"'));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('Incoming FaceTime Audio Call'));
      expect(fakeWindowsPlugin.shownXml.last.xml, contains('ms-winsoundevent:Notification.Looping.Call"'));

      final firstId = NotificationsService.facetimeNotifications['call-12345678']!;
      await notifSvc.clearFaceTimeNotification('call-12345678');
      expect(fakePlugin.cancelledIds, contains(firstId));
      expect(NotificationsService.facetimeNotifications, isEmpty);
      expect(NotificationsService.facetimeTimeouts, isEmpty);

      // Mobile numeric UUID derivation.
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      await notifSvc.createIncomingFaceTimeNotification('1234-5678-9012', 'Bob', avatar, false);
      expect(bbChannelCalls, hasLength(1));
      final args = Map<String, dynamic>.from(bbChannelCalls.first.arguments as Map);
      expect(args['notification_id'], 12345678);
      expect(args['body'], 'Answer FaceTime Video Call');

      // Digit-free hex UUID safely derives a deterministic positive notification ID without throwing.
      await notifSvc.createIncomingFaceTimeNotification('abcdefab-cdef', 'Bob', avatar, false);
      expect(bbChannelCalls, hasLength(2));
      final hexArgs = Map<String, dynamic>.from(bbChannelCalls.last.arguments as Map);
      expect(hexArgs['notification_id'], greaterThan(0));
      await notifSvc.clearFaceTimeNotification('abcdefab-cdef');
      expect((bbChannelCalls.last.arguments as Map)['notification_id'], hexArgs['notification_id']);
    });

    test('isReminderId checks exact [50000, 59998) bounds and createReminder schedules on Windows', () async {
      expect(NotificationsService.isReminderId(49999), isFalse);
      expect(NotificationsService.isReminderId(50000), isTrue);
      expect(NotificationsService.isReminderId(59997), isTrue);
      expect(NotificationsService.isReminderId(59998), isFalse);

      final scheduled = await notifSvc.createReminder(
        null,
        null,
        DateTime.utc(2026, 1, 1, 12, 0),
        chatTitle: 'Reminder: Mom',
        messageText: 'Call back',
      );
      expect(scheduled, isTrue);
      expect(fakeWindowsPlugin.scheduledXml, hasLength(1));
      final xml = fakeWindowsPlugin.scheduledXml.first.xml;
      expect(xml, contains('Reminder: Mom'));
      expect(xml, contains('Call back'));
      expect(xml, contains('activationType="system" arguments="dismiss"'));

      // Web has no local notifications -> returns false.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(
        await notifSvc.createReminder(null, null, DateTime.utc(2026, 1, 1), chatTitle: 'R', messageText: 'M'),
        isFalse,
      );
    });
  });

  // ── 6. DesktopNotifications & DesktopMessageData & ToastButtonImages ──
  group('DesktopNotifications, DesktopMessageData & ToastButtonImages', () {
    test('DesktopMessageData & DesktopMessageInteraction round-trip valid payloads and reject malformed ones', () {
      const data = DesktopMessageData(
        chatGuid: 'iMessage;-;+15559990000',
        messageGuid: 'msg-42',
        actions: ['mark-read', 'love', '🔥'],
      );
      final encoded = data.payload;
      expect(encoded, startsWith('dm:'));
      expect(encoded, isNot(contains('=')));

      final decoded = DesktopMessageData.fromPayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.chatGuid, data.chatGuid);
      expect(decoded.messageGuid, data.messageGuid);
      expect(decoded.actions, data.actions);

      // Malformed payloads return null safely.
      expect(DesktopMessageData.fromPayload('notdm:abc'), isNull);
      expect(DesktopMessageData.fromPayload('dm:!!!notbase64!!!'), isNull);
      expect(DesktopMessageData.fromJson({'v': 2, 'c': 'chat'}), isNull);
      expect(DesktopMessageData.fromJson({'v': 1, 'c': ''}), isNull);

      // Reply from input or Windows response.data['reply']; empty reply -> null.
      final replyViaInput = DesktopMessageInteraction.fromResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: data.actionPayload('reply'),
          input: 'Sounds good',
        ),
      );
      expect(replyViaInput?.reply, 'Sounds good');

      final replyViaData = DesktopMessageInteraction.fromResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: data.actionPayload('reply'),
          data: const {'reply': 'From Windows'},
        ),
      );
      expect(replyViaData?.reply, 'From Windows');

      expect(
        DesktopMessageInteraction.fromResponse(
          NotificationResponse(
            notificationResponseType: NotificationResponseType.selectedNotificationAction,
            actionId: data.actionPayload('reply'),
          ),
        ),
        isNull,
      );

      // Action bounds checking.
      final validAction = DesktopMessageInteraction.fromResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: data.actionPayload('action:2'),
        ),
      );
      expect(validAction?.action, '🔥');

      expect(
        DesktopMessageInteraction.fromResponse(
          NotificationResponse(
            notificationResponseType: NotificationResponseType.selectedNotificationAction,
            actionId: data.actionPayload('action:99'),
          ),
        ),
        isNull,
      );
      expect(
        DesktopMessageInteraction.fromResponse(
          NotificationResponse(
            notificationResponseType: NotificationResponseType.selectedNotificationAction,
            actionId: data.actionPayload('action:-1'),
          ),
        ),
        isNull,
      );
    });

    test('Windows XML escapes attribution, preserves newlines as &#10;, caps buttons, and survives invalid avatar paths', () async {
      final id = await DesktopNotifications.showMessage(
        group: 'chat-xml-1',
        avatarPath: 'C:\\bad:avatar|name*.png', // reserved Windows chars dropped gracefully
        title: 'Team Chat',
        body: 'Line 1\nLine 2',
        attributionText: '+2 earlier <msgs> & more',
        actionLabels: const ['A1', 'A2', 'A3', 'A4', 'A5', 'A6'],
        replyInput: true,
        silent: true,
      );
      expect(id, isNotNull);
      expect(fakeWindowsPlugin.shownXml, hasLength(1));

      final xml = fakeWindowsPlugin.shownXml.single.xml;
      expect(xml, contains('Line 1&#10;Line 2'));
      expect(xml, contains('<text placement="attribution">+2 earlier &lt;msgs&gt; &amp; more</text>'));
      // With replyInput=true, max Windows buttons is 5 total -> 1 Reply + 4 custom actions (A5/A6 dropped).
      expect(xml, contains('A4'));
      expect(xml, isNot(contains('A5')));
      expect(xml, isNot(contains('appLogoOverride'))); // invalid avatar URI dropped without crashing
    });

    test('groupBase is deterministic; cancelGroup and cancelStale sweep expected IDs only', () async {
      final baseA = DesktopNotifications.groupBase('chat-A');
      final baseB = DesktopNotifications.groupBase('chat-B');
      expect(baseA, DesktopNotifications.groupBase('chat-A'));
      expect((baseA - baseB).abs(), greaterThanOrEqualTo(DesktopNotifications.groupRange));

      // Post a live notification in chat-A so its callback is tracked.
      final liveId = await DesktopNotifications.showMessage(
        group: 'chat-A',
        title: 'A',
        body: 'Live',
        onOpen: () {},
      );
      expect(liveId, isNotNull);
      expect(DesktopNotifications.isLive(liveId!), isTrue);

      // Simulate OS Action Center holding: liveId, a stale toast in chat-A, a stale toast in chat-B,
      // a reminder ID (50123), and an unrelated stale toast (777).
      final staleInA = baseA + 50;
      final staleInB = baseB + 10;
      fakePlugin.activeNotifications = [
        ActiveNotification(id: liveId),
        ActiveNotification(id: staleInA),
        ActiveNotification(id: staleInB),
        const ActiveNotification(id: 50123),
        const ActiveNotification(id: 777),
      ];

      // cancelStale keeps liveId, chat-B (in keepGroups), and 50123 (keep predicate), cancelling staleInA & 777.
      await DesktopNotifications.cancelStale(
        keepGroups: const ['chat-B'],
        keep: NotificationsService.isReminderId,
      );
      expect(fakePlugin.cancelledIds, unorderedEquals([staleInA, 777]));

      // cancelGroup('chat-A') cancels both active OS ids and live callbacks in chat-A's range.
      fakePlugin.cancelledIds.clear();
      await DesktopNotifications.cancelGroup('chat-A');
      expect(fakePlugin.cancelledIds, containsAll([liveId, staleInA]));
      expect(DesktopNotifications.isLive(liveId), isFalse);
    });

    test('legacy dn:{id} callbacks route onOpen, onReply, and onAction cleanly', () async {
      var opened = false;
      String? replied;
      int? actionIdx;

      final id1 = await DesktopNotifications.showText(title: 'T', body: 'B', onOpen: () => opened = true);
      DesktopNotifications.handleResponse(
        NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: 'dn:$id1'),
      );
      expect(opened, isTrue);

      final id2 = await DesktopNotifications.showMessage(
        title: 'M',
        body: 'B',
        replyInput: true,
        onReply: (t) => replied = t,
      );
      DesktopNotifications.handleResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: 'dn:$id2:reply',
          data: const {'reply': 'Quick reply'},
        ),
      );
      expect(replied, 'Quick reply');

      final id3 = await DesktopNotifications.showFaceTime(
        caller: 'Mom',
        body: 'Incoming',
        onAnswer: () => actionIdx = 0,
        onDecline: () => actionIdx = 1,
      );
      DesktopNotifications.handleResponse(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: 'dn:$id3:1',
        ),
      );
      expect(actionIdx, 1);
    });

    test('ToastButtonImages.forAction renders & caches emoji PNG by code point and reuses cached files', () async {
      // Seed an old version directory to verify pruning runs cleanly.
      final oldDir = Directory(p.join(tempDir.path, 'toast_buttons', '1'))..createSync(recursive: true);
      File(p.join(oldDir.path, 'old.png')).writeAsBytesSync([1, 2, 3]);

      final emojiPath = await ToastButtonImages.forAction('🔥');
      expect(emojiPath, isNotNull);
      expect(emojiPath!, endsWith(p.join('toast_buttons', '3', 'emoji-1f525.png')));
      expect(File(emojiPath).existsSync(), isTrue);
      expect(File(emojiPath).readAsBytesSync().length, greaterThan(20));

      // Wait briefly for unawaited _pruneOldVersions to finish.
      await _waitUntil(() => !oldDir.existsSync());

      // Pre-seeded cached file is returned directly without redrawing.
      final cachedLove = File(p.join(tempDir.path, 'toast_buttons', '3', 'love.png'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);
      final lovePath = await ToastButtonImages.forAction('love');
      expect(lovePath, cachedLove.path);
      expect(cachedLove.readAsBytesSync(), equals([0x89, 0x50, 0x4E, 0x47]));
    });
  });
}
