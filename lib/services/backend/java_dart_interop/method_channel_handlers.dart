import 'dart:async';
import 'dart:convert';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/backend/settings_helpers.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

import 'method_channel_constants.dart';

abstract class MethodChannelServiceDelegate {
  bool get headless;
  bool get shouldIgnoreMessage;
  bool get isRunning;
  set isRunning(bool value);
  Uint8List? get previousArt;
  set previousArt(Uint8List? value);
}

class MethodChannelHandlers {
  MethodChannelHandlers(this.service) {
    _handlers = {
      MethodChannelInboundMethods.newServerUrl: _handleNewServerUrl,
      MethodChannelInboundMethods.newMessage: _handleNewMessage,
      MethodChannelInboundMethods.updatedMessage: _handleUpdatedMessage,
      MethodChannelInboundMethods.messageSendError: _handleUpdatedMessage,
      MethodChannelInboundMethods.groupNameChange: _handleGroupUpdate,
      MethodChannelInboundMethods.participantRemoved: _handleGroupUpdate,
      MethodChannelInboundMethods.participantAdded: _handleGroupUpdate,
      MethodChannelInboundMethods.participantLeft: _handleGroupUpdate,
      MethodChannelInboundMethods.groupIconChanged: _handleGroupIconChanged,
      MethodChannelInboundMethods.scheduledMessageError: _handleScheduledMessageError,
      MethodChannelInboundMethods.replyChat: _handleReplyChat,
      MethodChannelInboundMethods.markChatRead: _handleMarkChatRead,
      MethodChannelInboundMethods.chatReadStatusChanged: _handleChatReadStatusChanged,
      MethodChannelInboundMethods.mediaColors: _handleMediaColors,
      MethodChannelInboundMethods.incomingFacetime: _handleIncomingFacetime,
      MethodChannelInboundMethods.ftCallStatusChanged: _handleFtCallStatusChanged,
      MethodChannelInboundMethods.answerFacetime: _handleAnswerFacetime,
      MethodChannelInboundMethods.iMessageAliasesRemoved: _handleAliasesRemoved,
      MethodChannelInboundMethods.socketEvent: _handleSocketEvent,
      MethodChannelInboundMethods.unifiedpushSettings: _handleUnifiedPushSettings,
    };
  }

  final MethodChannelServiceDelegate service;
  late final Map<String, Future<bool> Function(MethodCall, Map<String, dynamic>?)> _handlers;

  Future<bool> handle(MethodCall call, Map<String, dynamic>? arguments) {
    final handler = _handlers[call.method];
    if (handler == null) return _ok();
    return handler(call, arguments);
  }

  static Future<bool> _ok() => Future.value(true);
  static Future<bool> _retry() => Future.value(false);

  /// ntfy cuts UnifiedPush messages off at 4096 bytes, so for a message with a long attachment list
  /// UnifiedPushReceiver can forward only its GUID, with no `data`. Returns that GUID, or null for a whole push.
  static String? _cutOffGuid(Map<String, dynamic>? arguments) {
    final guid = arguments?['guid'];
    return arguments?['data'] == null && guid is String ? guid : null;
  }

  Future<bool> _handleNewServerUrl(MethodCall _, Map<String, dynamic>? arguments) async {
    if (arguments == null) return _retry();
    await Database.waitForInit();

    final String address = arguments['server_url'];
    final bool updated = await saveNewServerUrl(address, restartSocket: false);
    if (updated && !service.headless) {
      SocketSvc.restartSocket();
    }
    return _ok();
  }

  Future<bool> _handleNewMessage(MethodCall _, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received new message from MethodChannel');

    if (!GetIt.I.isRegistered<IncomingMessageHandler>()) {
      Logger.warn('IncomingMessageHandler not registered yet, requesting method channel retry');
      return _retry();
    }

    try {
      Map<String, dynamic>? data = arguments;
      final cutOffGuid = _cutOffGuid(arguments);
      if (cutOffGuid != null) {
        // The push brought nothing to save, and a headless isolate has no catch-up sync, so without this one
        // request the notification is lost and the message waits for the app's next sync.
        Logger.info('Push for new message $cutOffGuid was cut off, fetching it from the server');
        final response = await HttpSvc.message.fetchOne(
          cutOffGuid,
          withQuery: 'chats,attachments,attributedBody,messageSummaryInfo,payloadData',
        );
        data = {'data': response.data['data']};
      }
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        await _handlePushedMessage(MessageEventType.newMessage, payload.data);
      }
    } catch (e, s) {
      debugPrint('Error processing new message: $e');
      debugPrint(s.toString());
      Logger.error('Error processing new message: $e', trace: s);
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleUpdatedMessage(MethodCall call, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received ${call.method} from MethodChannel');

    if (!GetIt.I.isRegistered<IncomingMessageHandler>()) {
      Logger.warn('IncomingMessageHandler not registered yet, requesting method channel retry');
      return _retry();
    }

    try {
      final cutOffGuid = _cutOffGuid(arguments);
      if (cutOffGuid != null) {
        // An update doesn't notify, so it can wait for the sync that fills in lost pushes
        Logger.info('Push for ${call.method} $cutOffGuid was cut off, asking for a catch-up sync');
        IncomingMsgHandler.requestCatchUp();
        return await _ok();
      }

      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        // As for the socket's: only a refused Send Later message is taken from a failure
        if (call.method == MethodChannelInboundMethods.messageSendError &&
            payload.data['scheduleType'] != Message.sendLaterType) {
          return await _ok();
        }
        await _handlePushedMessage(MessageEventType.updatedMessage, payload.data);
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  /// Hands a pushed message to [IncomingMsgHandler] as soon as it arrives, so its notification isn't held up.
  ///
  /// A push copy is lighter than the socket's (the server trims it to fit FCM's 4KB limit), and the handler has the
  /// socket's copy or a catch-up sync fill in the rest. Nothing is fetched per push: a burst of pushes must not turn
  /// into a burst of requests.
  Future<void> _handlePushedMessage(MessageEventType type, Map<String, dynamic> data) async {
    var chats = data['chats'];
    if (isNullOrEmpty(chats)) {
      // Update pushes carry no chats, so the stored message gives one
      final chat = Message.findOne(guid: data['guid'])?.chat.target;
      if (chat == null) {
        // Canceled before this device knew of it
        if (data['dateDeleted'] != null) return;
        // Its new-message was lost too. A catch-up sync brings the message back as it is now.
        Logger.info('No stored message for ${type.name} ${data['guid']}, asking for a catch-up sync');
        IncomingMsgHandler.requestCatchUp();
        return;
      }
      chats = [chat.toMap()];
    }

    await IncomingMsgHandler.handle(
      IncomingPayload(
        type: type,
        source: MessageSource.methodChannel,
        chat: Chat.fromMap((chats as List).first.cast<String, dynamic>()),
        message: Message.fromMap(data),
        attachments: ((data['attachments'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
            .toList(),
        tempGuid: data['tempGuid'],
      ),
    );
  }

  Future<bool> _handleGroupUpdate(MethodCall call, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received ${call.method} from MethodChannel');

    if (service.shouldIgnoreMessage) {
      Logger.debug('Ignoring FCM message while app is not alive, but keepAppAlive is enabled');
      return _ok();
    }

    try {
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        await MessageHandlerSvc.handleNewOrUpdatedChat(
            Chat.fromMap(payload.data['chats'].first.cast<String, dynamic>()));
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleGroupIconChanged(MethodCall _, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received group icon change from MethodChannel');

    if (service.shouldIgnoreMessage) {
      Logger.debug('Ignoring FCM message while app is not alive, but keepAppAlive is enabled');
      return _ok();
    }

    try {
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        final guid = payload.data['chats'].first['guid'];
        final chat = Chat.findOne(guid: guid);
        if (chat != null) {
          await Chat.getIcon(chat);
        }
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleScheduledMessageError(MethodCall _, Map<String, dynamic>? arguments) async {
    Logger.info('Received scheduled message error from FCM');
    if (!GetIt.I.isRegistered<NotificationsService>()) {
      Logger.warn('NotificationsService not registered yet, requesting method channel retry');
      return _retry();
    }

    try {
      await GetIt.I.isReady<NotificationsService>();
      if (arguments == null) return await _ok();
      final payload = ServerPayload.fromJson(arguments);
      final Chat? chat = Chat.findOne(guid: payload.data['payload']['chatGuid']);
      if (chat != null) {
        await NotificationsSvc.createFailedToSend(chat, scheduled: true);
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleReplyChat(MethodCall _, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received reply to message from Kotlin');
    final Map<String, dynamic>? data = arguments;
    if (data == null) return _ok();

    // Guards against the same reply being delivered twice (e.g. WorkManager
    // redelivering the event). This is a duplicate, not a failure — return _ok() so
    // the worker stops, rather than _retry() which would burn the retry budget
    // re-discovering the same duplicate.
    final recentReply = PrefsSvc.messaging.getRecentReply();
    final recentReplyGuid = recentReply?.messageGuid;
    final recentReplyText = recentReply?.text;
    if (recentReplyGuid == data['messageGuid'] && recentReplyText == data['text']) {
      Logger.info('Ignoring duplicate reply for message ${data['messageGuid']}');
      return _ok();
    }

    final Chat? chat = Chat.findOne(guid: data['chatGuid']);
    if (chat == null) return _retry();

    // Held so the temp GUID assigned during queueing can be used to check the
    // send outcome below.
    final replyMessage = Message(
      text: data['text'],
      dateCreated: DateTime.now(),
      hasAttachments: false,
      isFromMe: true,
      handleId: 0,
    );

    final Completer<void> completer = Completer();
    OutgoingMsgHandler.queue(
      OutgoingMessage(
        completer: completer,
        chat: chat,
        message: replyMessage,
        clearNotificationsIfFromMe: false,
      ),
    );

    await completer.future;

    // A failed send is finalized inside the handler — the message is persisted with
    // an error code — and the completer still completes *normally*, so waiting on it
    // says nothing about success. Re-read the queued message to find out. On success
    // the temp GUID is swapped for the real one and this lookup finds nothing.
    final tempGuid = replyMessage.guid;
    final sent = tempGuid == null ? null : Message.findOne(guid: tempGuid);
    if (sent != null && sent.error != 0) {
      Logger.error('Reply failed to send (error ${sent.error}); requesting retry');
      return _retry();
    }

    // Only now that the send has actually resolved is it safe to record this reply
    // as "recent". Writing it earlier meant a failed send poisoned its own retry:
    // the retry saw the cache entry, treated itself as a duplicate, and dropped the
    // message while reporting success.
    await PrefsSvc.messaging.setRecentReply(
      messageGuid: data['messageGuid'],
      text: data['text'],
    );
    Logger.info('Updated recent reply cache to ${PrefsSvc.messaging.getRecentReplyRaw()}');

    return _ok();
  }

  Future<bool> _handleMarkChatRead(MethodCall _, Map<String, dynamic>? arguments) async {
    if (!service.headless && LifecycleSvc.isAlive) return _ok();
    await Database.waitForInit();
    Logger.info('Received markAsRead from Kotlin');

    try {
      if (arguments != null) {
        final Chat? chat = Chat.findOne(guid: arguments['chatGuid']);
        if (chat != null) {
          await chat.toggleHasUnreadAsync(false, clearLocalNotifications: false);
          ChatsSvc.getChatState(chat.guid)?.updateHasUnreadInternal(false);
          return await _ok();
        }
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _retry();
  }

  Future<bool> _handleChatReadStatusChanged(MethodCall _, Map<String, dynamic>? arguments) async {
    if (!service.headless && LifecycleSvc.isAlive) return _ok();
    await Database.waitForInit();

    try {
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        final Chat? chat = Chat.findOne(guid: payload.data['chatGuid']);
        if (chat == null || (payload.data['read'] != true && payload.data['read'] != false)) {
          return await _retry();
        }

        final int? readBefore = (payload.data['lastReadMessageTimestamp'] as num?)?.toInt();
        Logger.info('Received chat status change from FCM (read: ${payload.data['read']}, readBefore: $readBefore)');
        if (payload.data['read'] == true && await chat.clearNotificationsForPartialRead(readBefore)) return await _ok();
        await chat.toggleHasUnreadAsync(!payload.data['read']!,
            force: payload.data['read'] == true, privateMark: false, readBefore: readBefore);
        return await _ok();
      }

      return await _retry();
    } catch (e, s) {
      return Future.error(e, s);
    }
  }

  Future<bool> _handleMediaColors(MethodCall call, Map<String, dynamic>? _) async {
    await Database.waitForInit();
    if (!SettingsSvc.settings.colorsFromMedia.value) return _ok();

    final Uint8List art = call.arguments['albumArt'];
    if (Get.context != null && (!service.isRunning || art != service.previousArt)) {
      ThemeSvc.updateMusicTheme(Get.context!, art);
      service.isRunning = false;
    }

    return _ok();
  }

  Future<bool> _handleIncomingFacetime(MethodCall _, Map<String, dynamic>? arguments) async {
    await Database.waitForInit();
    Logger.info('Received legacy incoming facetime from FCM');
    try {
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        await ActionHandler().handleIncomingFaceTimeCallLegacy(payload.data);
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleFtCallStatusChanged(MethodCall _, Map<String, dynamic>? arguments) async {
    if (!service.headless && LifecycleSvc.isAlive) return _ok();
    await Database.waitForInit();
    Logger.info('Received facetime call status change from FCM');

    try {
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        await ActionHandler().handleFaceTimeStatusChange(payload.data);
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleAnswerFacetime(MethodCall _, Map<String, dynamic>? arguments) async {
    Logger.info('Answering FaceTime call');
    if (arguments == null) return _ok();

    await IntentsSvc.answerFaceTime(arguments['callUuid']);
    return _ok();
  }

  Future<bool> _handleAliasesRemoved(MethodCall _, Map<String, dynamic>? arguments) async {
    if (!GetIt.I.isRegistered<NotificationsService>()) {
      Logger.warn('NotificationsService not registered yet, requesting method channel retry');
      return _retry();
    }
    try {
      await GetIt.I.isReady<NotificationsService>();
      final Map<String, dynamic>? data = arguments;
      if (!isNullOrEmpty(data)) {
        final payload = ServerPayload.fromJson(data!);
        Logger.info('Alias(es) removed ${payload.data['aliases']}');
        await NotificationsSvc.createAliasesRemovedNotification((payload.data['aliases'] as List).cast<String>());
      } else {
        Logger.warn('Aliases removed data empty or null');
      }
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleSocketEvent(MethodCall _, Map<String, dynamic>? arguments) async {
    if (arguments == null) return _ok();

    try {
      final Map<String, dynamic> jsonData = jsonDecode(arguments['data']);
      await MessageHandlerSvc.handleEvent(arguments['event'], jsonData, 'MethodChannel', useQueue: false);
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }

  Future<bool> _handleUnifiedPushSettings(MethodCall _, Map<String, dynamic>? arguments) async {
    if (arguments == null) return _retry();

    try {
      final String endpoint = arguments['endpoint'].toString();
      upr.update(endpoint);
    } catch (e, s) {
      return Future.error(e, s);
    }

    return _ok();
  }
}
