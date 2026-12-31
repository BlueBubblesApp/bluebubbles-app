import 'dart:async';

import 'package:bluebubbles/helpers/ui/facetime_helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:get_it/get_it.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide Response;

// ignore: non_constant_identifier_names
ActionHandler MessageHandlerSvc =
    Get.isRegistered<ActionHandler>() ? Get.find<ActionHandler>() : Get.put(ActionHandler());

class ActionHandler extends GetxService {
  /// Tracks in-flight real GUIDs (from our own `new-message` events) that
  /// arrived without a `tempGuid`.  When a subsequent `updated-message` event
  /// comes in with the same real GUID, it is removed here so the delayed
  /// `new-message` processing is skipped (the updated-message will handle it).
  final Set<String> outOfOrderTempGuids = {};

  Future<Chat> handleNewOrUpdatedChat(Chat partialData) async {
    final chat = await ChatsSvc.fetchChat(partialData.guid) ?? partialData;

    // Push the updated chat into reactive state so the UI refreshes without
    // requiring an app restart.
    ChatsSvc.updateChat(chat);
    return chat;
  }

  Future<void> handleFaceTimeStatusChange(Map<String, dynamic> data) async {
    if (data["status_id"] == null) return;
    final int statusId = data["status_id"] as int;
    if (statusId == 4) {
      await handleIncomingFaceTimeCall(data);
    } else if (statusId == 6 && data["uuid"] != null) {
      hideFaceTimeOverlay(data["uuid"]!);
    }
  }

  Future<void> handleIncomingFaceTimeCall(Map<String, dynamic> data) async {
    Logger.info("Handling incoming FaceTime call");
    final callUuid = data["uuid"];
    String? address = data["handle"]?["address"];
    String caller = data["address"] ?? "Unknown Number";
    bool isAudio = data["is_audio"];
    Uint8List? chatIcon;

    if (address != null) {
      ContactV2? contact = await ContactsSvcV2.getContact(address);
      if (contact?.avatarPath != null) {
        chatIcon = await ContactsSvcV2.getContactAvatar(contact!.nativeContactId);
      }
      caller = contact?.displayName ?? caller;
    }

    if (!LifecycleSvc.isAlive) {
      if (kIsDesktop) {
        await showFaceTimeOverlay(callUuid, caller, chatIcon, isAudio);
      }
      await NotificationsSvc.createIncomingFaceTimeNotification(callUuid, caller, chatIcon, isAudio);
    } else {
      await showFaceTimeOverlay(callUuid, caller, chatIcon, isAudio);
    }
  }

  Future<void> handleIncomingFaceTimeCallLegacy(Map<String, dynamic> data) async {
    Logger.info("Handling incoming FaceTime call (legacy)");
    String? address = data["caller"];
    String? caller = address;
    Uint8List? chatIcon;

    if (address != null) {
      ContactV2? contact = await ContactsSvcV2.getContact(address);
      if (contact?.avatarPath != null) {
        chatIcon = await ContactsSvcV2.getContactAvatar(contact!.nativeContactId);
      }
      caller = contact?.displayName ?? caller;
      await NotificationsSvc.createIncomingFaceTimeNotification(null, caller!, chatIcon, false);
    }
  }

  Future<void> handleEvent(String event, Map<String, dynamic> data, String source, {bool useQueue = true}) async {
    Logger.info("Received $event from $source");
    switch (event) {
      case "new-message":
        if (!isNullOrEmpty(data)) {
          final payload = ServerPayload.fromJson(data);
          final message = Message.fromMap(payload.data);
          if (message.error > 0) message.errorMessage = serverErrorMessage(message.error);
          final attachments = ((payload.data['attachments'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
              .toList();
          String? tempGuid = payload.data['tempGuid'];
          if (message.isFromMe! && tempGuid == null) {
            // The server didn't say which send this row belongs to. If it's one of this device's, it becomes that
            // send's message in place.
            final chatGuid = (payload.data['chats'] as List?)?.firstOrNull?['guid'] as String?;
            final sending = GetIt.I.isRegistered<OutgoingMessageHandler>() && chatGuid != null;
            tempGuid = sending ? OutgoingMsgHandler.claimSend(chatGuid, message, attachments) : null;
            if (tempGuid == null) {
              // Not recognised. Wait briefly for the paired event that carries the tempGuid (which removes this
              // entry), and for this device's sends to the chat that the server hasn't answered yet: until an answer
              // says which message a send became, its row would go in as a second message beside it.
              MessageHandlerSvc.outOfOrderTempGuids.add(message.guid!);
              final sendsAnswered = sending ? OutgoingMsgHandler.sendsAnswered(chatGuid) : Future<void>.value();
              await Future.wait([Future.delayed(const Duration(milliseconds: 500)), sendsAnswered]);
              if (!MessageHandlerSvc.outOfOrderTempGuids.remove(message.guid!)) return;
            }
          } else if (message.isFromMe!) {
            MessageHandlerSvc.outOfOrderTempGuids.remove(message.guid!);
          }

          await IncomingMsgHandler.handle(
            IncomingPayload(
              type: MessageEventType.newMessage,
              source: MessageSource.socket,
              chat: Chat.fromMap(payload.data['chats'].first.cast<String, dynamic>()),
              message: message,
              attachments: attachments,
              tempGuid: tempGuid,
            ),
            front: !useQueue,
          );
        }
        return;
      // A failed row. Only a refused Send Later message is taken from it: a failed send is already marked by the
      // send itself.
      case "message-send-error":
      case "updated-message":
        if (!isNullOrEmpty(data)) {
          final payload = ServerPayload.fromJson(data);
          final updatedMessage = Message.fromMap(payload.data);
          if (event == "message-send-error" && !updatedMessage.isSendLater) return;
          if (updatedMessage.error > 0) updatedMessage.errorMessage = serverErrorMessage(updatedMessage.error);
          if (updatedMessage.isFromMe == true && payload.data['tempGuid'] != null && updatedMessage.guid != null) {
            MessageHandlerSvc.outOfOrderTempGuids.remove(updatedMessage.guid!);
          }
          await IncomingMsgHandler.handle(
              IncomingPayload(
                type: MessageEventType.updatedMessage,
                source: MessageSource.socket,
                chat: Chat.fromMap(payload.data['chats'].first.cast<String, dynamic>()),
                message: updatedMessage,
                attachments: ((payload.data['attachments'] as List?) ?? const [])
                    .whereType<Map>()
                    .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
                    .toList(),
                tempGuid: payload.data['tempGuid'],
              ),
              front: !useQueue);
        }
        return;
      case "group-name-change":
      case "participant-removed":
      case "participant-added":
      case "participant-left":
        try {
          MessageHandlerSvc.handleNewOrUpdatedChat(Chat.fromMap(data['chats'].first.cast<String, dynamic>()));
        } catch (e, s) {
          Logger.warn("Failed to handle chat participant change event", error: e, trace: s, tag: 'ActionHandler');
        }
        return;
      case "chat-read-status-changed":
        Chat? chat = Chat.findOne(guid: data["chatGuid"]);
        final int? readBefore = (data["lastReadMessageTimestamp"] as num?)?.toInt();
        if (chat != null && data["read"] == true && await chat.clearNotificationsForPartialRead(readBefore)) return;
        if (chat != null && (data["read"] == true || data["read"] == false)) {
          // Route through ChatsService so the ChatState the conversation list
          // renders from is updated too. Writing only to the DB row leaves the
          // unread dot stale until the state is rebuilt (open chat / restart).
          // Forced so a chat already marked read locally (e.g. by a reply from another device) still clears.
          await ChatsSvc.setChatHasUnread(chat, !data["read"]!,
              force: data["read"] == true, privateMark: false, readBefore: readBefore);
        }
        return;
      case "typing-indicator":
        final chat = ChatsSvc.findChatByGuid(data["guid"]);
        if (chat != null) {
          final controller = cvc(chat);
          // Gated: the typing indicator row sits between the message list and
          // the text field, so toggling it mid-send moves the target
          // SendAnimation is flying toward. Runs inline when no send is in
          // flight, which is the overwhelmingly common case.
          controller.messageListGate.run(() => controller.showTypingIndicator.value = data["display"]);
        }
        return;
      case "incoming-facetime":
        Logger.info("Received legacy incoming FaceTime call");
        await handleIncomingFaceTimeCallLegacy(data);
        return;
      case "ft-call-status-changed":
        Logger.info("Received FaceTime call status change");
        await handleFaceTimeStatusChange(data);
        return;
      case "imessage-aliases-removed":
        Logger.info("Alias(es) removed ${data["aliases"]}");
        await NotificationsSvc.createAliasesRemovedNotification((data["aliases"] as List).cast<String>());
        return;
      default:
        return;
    }
  }
}
