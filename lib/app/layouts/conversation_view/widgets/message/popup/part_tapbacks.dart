import 'dart:async';

import 'package:bluebubbles/app/components/subscription_required.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/emoji_tapback_picker.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/library_sticker.dart';
import 'package:bluebubbles/services/backend/settings/actions/shared_preferences_messaging_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:universal_io/io.dart';

/// The tapbacks on one part of a message, which of them is yours, and sending or taking back one. Shared by the popup
/// and the hover bar.
///
/// An item is what either of them offers: a [ReactionTypes] value, an emoji, a recent sticker's key
/// ([SharedPreferencesMessagingActions.stickerTapbackKey]), or [ownStickerItem].
class PartTapbacks {
  PartTapbacks({required this.state, required this.part, required this.chat, required this.send});

  /// Your sticker tapback, whether or not it's from the library.
  static const ownStickerItem = 'own-sticker';

  final MessageState state;
  final int part;
  final Chat chat;

  /// `MessagePopupHolderState.sendTapback`
  final Function([String? type, int? part, String? emoji]) send;

  /// One from each person.
  List<Message> all = const [];

  /// Yours: a [ReactionTypes] value, its emoji when it's an emoji tapback, and its message when it's a sticker.
  String? type;
  String? emoji;
  Message? sticker;

  /// The library sticker [sticker] is, when it's one sent from here.
  String? stickerIdentifier;
  String? _matchedGuid;

  /// Done once [stickerIdentifier] is settled, or null when it already is.
  Future<void>? matching;

  /// Matches found before, by attachment, as finding one reads and compares files.
  static final Map<String, String> _matches = {};

  /// Your tapback as an item.
  String? get own => switch (type) {
    ReactionTypes.EMOJI => emoji,
    ReactionTypes.STICKER => ownStickerItem,
    _ => type,
  };

  bool isOwn(String item) =>
      item == own ||
      (stickerIdentifier != null && item == SharedPreferencesMessagingActions.stickerTapbackKey(stickerIdentifier!));

  /// Reads the message's current tapbacks. [onStickerMatched] is called later if [stickerIdentifier] is found.
  void load({required VoidCallback onStickerMatched}) {
    all = getUniqueReactionMessages(state.tapbacksForPartId(part));
    final mine = all.firstWhereOrNull((e) => e.isFromMe!);
    // A removal is only listed when it failed, standing in for the tapback it was taking back: that one is still
    // yours, so choosing it again retries the removal
    type = ReactionTypes.addedType(mine?.associatedMessageType);
    emoji = mine?.associatedMessageEmoji;
    if (type != ReactionTypes.STICKER) {
      sticker = null;
    } else if (mine!.associatedMessageType == ReactionTypes.STICKER) {
      sticker = mine;
    } else {
      final inMemory = _findRemovedStickerTapback(mine, state.message.associatedMessages);
      sticker = inMemory ?? mine;
      if (inMemory == null && mine.associatedMessageGuid != null) {
        unawaited(
          MessageRepo.findByAssociatedGuid(mine.associatedMessageGuid!).then((all) {
            final found = _findRemovedStickerTapback(mine, all);
            if (found != null && sticker?.guid == mine.guid) {
              sticker = found;
              _matchedGuid = found.guid;
              stickerIdentifier = _matches[found.attachments.firstOrNull?.guid];
              matching = stickerIdentifier != null
                  ? null
                  : _matchSticker(onStickerMatched).whenComplete(() => matching = null);
              onStickerMatched();
            }
          }),
        );
      }
    }
    if (sticker?.guid == _matchedGuid) return;
    _matchedGuid = sticker?.guid;
    stickerIdentifier = _matches[sticker?.attachments.firstOrNull?.guid];
    matching = sticker == null || stickerIdentifier != null
        ? null
        : _matchSticker(onStickerMatched).whenComplete(() => matching = null);
  }

  static Message? _findRemovedStickerTapback(Message removal, Iterable<Message> candidates) {
    final matching = candidates.where((m) {
      if (m.associatedMessageType != ReactionTypes.STICKER) return false;
      if ((m.isFromMe ?? false) != (removal.isFromMe ?? false)) return false;
      if (removal.isFromMe != true && removal.handleId != null && m.handleId != removal.handleId) return false;
      if ((m.associatedMessagePart ?? 0) != (removal.associatedMessagePart ?? 0)) return false;
      if (removal.dateCreated != null && m.dateCreated != null && m.dateCreated!.isAfter(removal.dateCreated!)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => (b.dateCreated ?? DateTime(0)).compareTo(a.dateCreated ?? DateTime(0)));
    return matching.firstOrNull;
  }

  Future<void> _matchSticker(VoidCallback onMatched) async {
    final guid = _matchedGuid;
    final attachment = sticker?.attachments.firstOrNull;
    if (attachment == null || !Capabilities.hasLocalFileSystem || !SettingsSvc.serverDetails.supportsStickerTapbacks) {
      return;
    }
    await StickerLibrarySvc.load();
    final identifier = await StickerLibrarySvc.identifierOfImage(File(attachment.path));
    if (identifier == null) return;
    if (attachment.guid case final attachmentGuid?) _matches[attachmentGuid] = identifier;
    if (guid != _matchedGuid) return;
    stickerIdentifier = identifier;
    onMatched();
  }

  static bool isStickerKey(String item) => item.startsWith(SharedPreferencesMessagingActions.stickerTapbackPrefix);

  /// The library sticker [item] names, or null for anything else, or a sticker no longer in the library.
  static LibrarySticker? recentSticker(String item) {
    if (!isStickerKey(item) || !SettingsSvc.serverDetails.supportsStickerTapbacks || SubscriptionSvc.locked) {
      return null;
    }
    return StickerLibrarySvc.byIdentifier(
      item.substring(SharedPreferencesMessagingActions.stickerTapbackPrefix.length),
    );
  }

  /// Sends [item], or takes it back when it's already yours, as Messages does. [close] closes what it was picked from.
  Future<void> toggle(String item, {required BuildContext context, required VoidCallback close}) async {
    if (item == ownStickerItem || (isStickerKey(item) && isOwn(item))) return _removeSticker(context, close);
    if (recentSticker(item) case final sticker?) return sendSticker(sticker, close: close);
    HapticFeedback.lightImpact();
    final removing = isOwn(item);
    if (ReactionTypes.toList().contains(item)) {
      send(removing ? "-$item" : item, part);
    } else {
      if (!removing) unawaited(PrefsSvc.messaging.addRecentTapbackEmoji(item, chatGuid: chat.guid));
      send(removing ? ReactionTypes.REMOVED_EMOJI : ReactionTypes.EMOJI, part, item);
    }
    close();
  }

  /// Opens the emoji and sticker picker, then sends what's picked. [close] closes what it was opened from.
  Future<void> pick(BuildContext context, {required VoidCallback close}) async {
    final picked = await showEmojiTapbackPicker(context, stickers: SettingsSvc.serverDetails.supportsStickerTapbacks);
    if (!context.mounted) return;
    switch (picked) {
      case EmojiTapbackPick(:final emoji):
        await toggle(emoji, context: context, close: close);
      case StickerTapbackPick(:final sticker):
        await sendSticker(sticker, close: close);
      case null:
        break;
    }
  }

  /// Reacts with [sticker], replacing your current tapback, and shows it while sending like any tapback.
  Future<void> sendSticker(LibrarySticker sticker, {required VoidCallback close}) async {
    HapticFeedback.lightImpact();
    close();
    unawaited(
      PrefsSvc.messaging.addRecentTapbackEmoji(
        SharedPreferencesMessagingActions.stickerTapbackKey(sticker.identifier),
        chatGuid: chat.guid,
      ),
    );
    // Only getting the image can fail here: once queued, a failed send shows on the tapback like any other
    final Uint8List bytes;
    try {
      bytes = await StickerLibrarySvc.imageForSending(sticker);
    } catch (e, s) {
      Logger.error("Failed to get a sticker to send", error: e, trace: s, tag: "PartTapbacks");
      showSnackbar("Error", "Couldn't get the sticker", type: SnackbarType.error);
      return;
    }
    await OutgoingMsgHandler.queueStickerTapback(
      chat: chat,
      selected: state.message,
      part: part,
      bytes: bytes,
      fileName: "sticker.${sticker.fileExtension}",
    );
  }

  /// Takes back your sticker tapback, shown while sending like any tapback. The removal is sent as a sticker too, so
  /// it needs the image: the attachment's file, or its download when that isn't on disk.
  Future<void> _removeSticker(BuildContext context, VoidCallback close) async {
    final attachment = sticker?.attachments.firstOrNull;
    if (attachment == null) return;
    if (SubscriptionSvc.locked) {
      return showSubscriptionRequired(
        context,
        feature: ProFeature.stickers,
        onUnlocked: () => context.mounted ? _removeSticker(context, close) : null,
      );
    }
    HapticFeedback.lightImpact();
    close();
    final Uint8List bytes;
    try {
      final file = Capabilities.hasLocalFileSystem ? File(attachment.path) : null;
      bytes = file != null && await file.exists()
          ? await file.readAsBytes()
          : Uint8List.fromList((await HttpSvc.attachment.download(attachment.guid!)).data as List<int>);
    } catch (e, s) {
      Logger.error("Failed to get the sticker to remove", error: e, trace: s, tag: "PartTapbacks");
      showSnackbar("Error", "Couldn't remove the sticker", type: SnackbarType.error);
      return;
    }
    await OutgoingMsgHandler.queueStickerTapback(
      chat: chat,
      selected: state.message,
      part: part,
      bytes: bytes,
      fileName: attachment.transferName ?? "sticker.png",
      remove: true,
    );
  }
}
