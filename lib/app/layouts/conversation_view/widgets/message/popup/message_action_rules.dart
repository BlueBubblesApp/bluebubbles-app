import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';

/// Whether the server and its Private API can do [action] at all.
bool canEverDo(DetailsMenuAction action) => switch (action) {
  DetailsMenuAction.Reply => SettingsSvc.settings.enablePrivateAPI.value && SettingsSvc.serverDetails.isMinBigSur,
  DetailsMenuAction.Edit || DetailsMenuAction.UndoSend =>
    SettingsSvc.settings.enablePrivateAPI.value &&
        SettingsSvc.serverDetails.isMinVentura &&
        SettingsSvc.serverDetails.supportsEditAndUnsend,
  _ => true,
};

/// When a message offers an action, for the popup and the desktop hover bar.
extension MessageActionRules on MessageState {
  // Send Later messages aren't sent yet, whatever the server says: there's nothing to reply or react to
  bool get _isSent => !isSending.value && !hasError.value && !_isSendLater;

  bool get _isSendLater => scheduleType.value == Message.sendLaterType;

  bool canTapback(Chat chat) =>
      SettingsSvc.settings.enablePrivateAPI.value &&
      _isSent &&
      SettingsSvc.serverDetails.isMinSierra &&
      chat.isIMessage;

  bool canReply(Chat chat) => canEverDo(DetailsMenuAction.Reply) && _isSent && chat.isIMessage;

  bool get canForward => !LifecycleSvc.isBubble && !message.isInteractive;

  bool canCopyText(MessagePart part) => !isNullOrEmptyString(part.fullText);

  /// Whether [part] has an attachment on this device to save. A Genmoji part is a text bubble, so it doesn't count.
  bool canSave(MessagePart part) =>
      _isSent && !part.hasInlineAttachments && part.attachments.any((e) => AttachmentsSvc.hasLocalFile(e));

  /// Whether [part] is one of your texts that can be edited, though it may be too old by now ([isRecentEnoughToEdit]).
  bool isEditable(Chat chat, MessagePart part) =>
      isUnsendable(chat, part) && (part.text?.isNotEmpty ?? false) && part.canEditAsPlainText;

  bool get isRecentEnoughToEdit => _isWithin(minutes: 15);

  /// Whether this is a sent iMessage of yours that can be unsent, though it may be too old by now
  /// ([isRecentEnoughToUnsend]).
  bool isUnsendable(Chat chat, [MessagePart? part]) =>
      canEverDo(DetailsMenuAction.UndoSend) &&
      chat.isIMessage &&
      (message.isFromMe ?? false) &&
      _isSent &&
      !(part?.isUnsent ?? false);

  bool get isRecentEnoughToUnsend => _isWithin(minutes: 2);

  bool _isWithin({required int minutes}) =>
      message.dateCreated?.toUtc().isWithin(DateTime.now().toUtc(), minutes: minutes) ?? false;
}
