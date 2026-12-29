import 'dart:math';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/models/models.dart' show PollOption, PollPayload;
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:faker/faker.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

extension EnterKeyHelper on LogicalKeyboardKey {
  bool get isEnter => this == LogicalKeyboardKey.enter || this == LogicalKeyboardKey.numpadEnter;
}

extension DateHelpers on DateTime {
  bool isToday() {
    final now = DateTime.now();
    return now.day == day && now.month == month && now.year == year;
  }

  bool isYesterday() {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    return yesterday.day == day && yesterday.month == month && yesterday.year == year;
  }

  bool isWithin(DateTime other, {int? ms, int? seconds, int? minutes, int? hours, int? days}) {
    Duration diff = difference(other);
    if (ms != null) {
      return diff.inMilliseconds.abs() < ms;
    } else if (seconds != null) {
      return diff.inSeconds.abs() < seconds;
    } else if (minutes != null) {
      return diff.inMinutes.abs() < minutes;
    } else if (hours != null) {
      return diff.inHours.abs() < hours;
    } else if (days != null) {
      return diff.inDays.abs() < days;
    } else {
      throw Exception("No timerange specified!");
    }
  }
}

extension MessageErrorExtension on MessageError {
  static const codes = {
    MessageError.NO_ERROR: 0,
    MessageError.TIMEOUT: 4,
    MessageError.NO_CONNECTION: 1000,
    MessageError.BAD_REQUEST: 1001,
    MessageError.SERVER_ERROR: 1002,
  };

  int get code => codes[this]!;
}

extension ClientMessageErrorExtension on ClientMessageError {
  static const codes = {
    ClientMessageError.clientError: 10001,
    ClientMessageError.badGateway: 10002,
    ClientMessageError.gatewayTimeout: 10003,
    ClientMessageError.connectionRefused: 10004,
    ClientMessageError.notFound: 10005,
    ClientMessageError.editFailed: 10006,
    ClientMessageError.unsendFailed: 10007,
    ClientMessageError.userCanceled: 10008,
  };

  static const friendlyTitles = {
    ClientMessageError.clientError: "Client Error",
    ClientMessageError.badGateway: "Bad Gateway",
    ClientMessageError.gatewayTimeout: "Gateway Timeout",
    ClientMessageError.connectionRefused: "Connection Refused",
    ClientMessageError.notFound: "Not Found",
    ClientMessageError.editFailed: "Edit Failed",
    ClientMessageError.unsendFailed: "Unsend Failed",
    ClientMessageError.userCanceled: "Manually Canceled",
  };

  int get code => codes[this]!;
  String get friendlyTitle => friendlyTitles[this]!;

  /// Returns the [ClientMessageError] whose code matches [code], or null if
  /// the code belongs to a server-side error.
  static ClientMessageError? fromCode(int code) {
    for (final entry in codes.entries) {
      if (entry.value == code) return entry.key;
    }
    return null;
  }
}

/// The iMessage error code Messages on macOS writes on a sent message whose attachment it couldn't upload. Seen for a
/// file Messages on the Mac itself called too large (119.5 MB), and reported elsewhere for files Messages couldn't
/// read, so it means the upload failed, with size the likely cause. Apple doesn't document the code.
const int attachmentUploadFailedError = 34;

/// A user-facing explanation for an iMessage error code we know the meaning of, or null for the rest. Apple doesn't
/// document these codes: each meaning here comes from Mac logs and tests.
String? knownServerErrorMessage(int code) {
  switch (code) {
    case attachmentUploadFailedError:
      return "Your Mac couldn't upload the attachment to iMessage. The file may be too large to send over iMessage.";
    default:
      return null;
  }
}

/// Returns a user-facing error message for an incoming server error code: [knownServerErrorMessage] when there is
/// one, "iMessage Error" otherwise.
String serverErrorMessage(int code) => knownServerErrorMessage(code) ?? "iMessage Error";

/// The iMessage error code Messages on macOS writes on an incoming message whose attachments didn't download
/// automatically when it arrived. It stays on the row after they download, and it's specific to that Mac (another
/// Mac on the same account can record 0 for the same message), so it doesn't mean the message failed. Apple
/// doesn't document the code: the meaning comes from observed rows.
const int incomingAttachmentsNotDownloadedError = 35;

/// Whether [error] means the message failed, which drives the error icon, the error dialog, and turning off
/// reactions, reply and attachment downloads. Every non-zero code counts, except
/// [incomingAttachmentsNotDownloadedError] on an incoming message. Only that combination has been seen on a
/// message that arrived fine, so other codes on incoming messages still count as failures.
bool isMessageFailure(int error, {required bool? isFromMe}) =>
    error > 0 && !(isFromMe != true && error == incomingAttachmentsNotDownloadedError);

extension MessageFailureExtension on Message {
  /// See [isMessageFailure]. Use this instead of reading `error > 0` for anything the user sees.
  bool get isFailed => isMessageFailure(error, isFromMe: isFromMe);
}

extension EffectHelper on MessageEffect {
  bool get isBubble =>
      this == MessageEffect.slam ||
      this == MessageEffect.loud ||
      this == MessageEffect.gentle ||
      this == MessageEffect.invisibleInk;

  /// Effects that animate over the whole conversation rather than the bubble.
  ///
  /// [MessageEffect.echo] is deliberately excluded even though it is one of
  /// Apple's screen effects: it has no renderer here, and handing it to
  /// `ScreenEffectsWidget` would leave that widget holding a selection it never
  /// clears — blocking every effect that comes after it.
  bool get isScreen => this != MessageEffect.none && this != MessageEffect.echo && !isBubble;
}

/// Used when playing iMessage effects
extension WidgetLocation on GlobalKey {
  Rect? globalPaintBounds(BuildContext context) {
    double difference = context.width - NavigationSvc.width(context);
    final renderObject = currentContext?.findRenderObject();
    final translation = renderObject?.getTransformTo(null).getTranslation();
    if (translation != null && renderObject?.paintBounds != null) {
      final offset = Offset(translation.x, translation.y);
      final tempRect = renderObject!.paintBounds.shift(offset);
      return Rect.fromLTRB(tempRect.left - difference, tempRect.top, tempRect.right - difference, tempRect.bottom);
    } else {
      return null;
    }
  }
}

/// Used when rendering message widget
extension TextBubbleColumn on List<Widget> {
  List<Widget> conditionalReverse(bool isFromMe) {
    if (isFromMe) return this;
    return reversed.toList();
  }
}

extension NonZero on int? {
  int? get nonZero => (this ?? 0) == 0 ? null : this;
}

extension FormatStatCount on num {
  /// Formats a large integer count into a compact string (e.g. 10500 → "10.5k", 1200000 → "1.2M").
  String formatStatCount() {
    if (this >= 1000000) {
      final val = this / 1000000;
      final formatted = val.toStringAsFixed(1);
      return '${formatted.endsWith('.0') ? formatted.substring(0, formatted.length - 2) : formatted}M';
    } else if (this >= 1000) {
      final val = this / 1000;
      final formatted = val.toStringAsFixed(1);
      return '${formatted.endsWith('.0') ? formatted.substring(0, formatted.length - 2) : formatted}k';
    } else {
      return toInt().toString();
    }
  }
}

extension StringAlpha on String? {
  /// Returns the first ASCII alphabetical character from the string, uppercased,
  /// or null if the string is null / contains no alphabetical characters.
  String? get firstAlpha {
    if (this == null) return null;
    for (int i = 0; i < this!.length; i++) {
      final c = this!.codeUnitAt(i);
      if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
        return String.fromCharCode(c & ~0x20); // force uppercase
      }
    }
    return null;
  }
}

extension FriendlySize on double {
  String getFriendlySize({int decimals = 2, bool withSuffix = true}) {
    double size = this / 1024000.0;
    String postfix = "MB";

    if (size < 1) {
      size = size * 1024;
      postfix = "KB";
    } else if (size > 1024) {
      size = size / 1024;
      postfix = "GB";
    }

    return "${size.toStringAsFixed(decimals)}${withSuffix ? " $postfix" : ""}";
  }
}

extension ChatListHelpers on RxList<Chat> {
  /// Helper to return archived chats or all chats depending on the bool passed to it
  /// This helps reduce a vast amount of code in build methods so the widgets can
  /// update without StreamBuilders
  RxList<Chat> archivedHelper(bool archived) {
    if (archived) {
      return where((e) => e.isArchived ?? false).toList().obs;
    } else {
      return where((e) => !(e.isArchived ?? false)).toList().obs;
    }
  }

  RxList<Chat> unknownSendersHelper(bool unknown) {
    if (!SettingsSvc.settings.filterUnknownSenders.value) return this;
    if (unknown) {
      return where((e) => !e.isGroup && e.handles.firstOrNull?.contacts.isEmpty != false).toList().obs;
    } else {
      return where((e) => e.isGroup || (!e.isGroup && e.handles.firstOrNull?.contacts.isNotEmpty == true)).toList().obs;
    }
  }
}

/// An [RxList] emits on every assignment, even of an equal list, so clearing a list with `value = []` on each keystroke
/// rebuilds its listeners each time. This only assigns when the items change.
extension RxListSetIfChanged<T> on RxList<T> {
  void setIfChanged(List<T> items) {
    if (!listEquals(this, items)) value = items;
  }
}

extension PlatformSpecificCapitalize on String {
  String get psCapitalize {
    if (SettingsSvc.settings.skin.value == Skins.iOS) {
      return toUpperCase();
    } else {
      return this;
    }
  }
}

extension LastChars on String {
  String lastChars(int n) => substring(length - n);
}

extension UrlParsing on String {
  bool get hasUrl => urlRegex.hasMatch(this);
}

/// Bidirectional formatting characters. A string carrying an RTL override
/// renders in a different order than it reads, which is a cheap way to disguise
/// what a title, filename or contact name actually says.
///
/// Deliberately excludes U+200C/U+200D (ZWNJ/ZWJ): those are real characters in
/// Arabic and Indic scripts, and ZWJ is what holds multi-person emoji sequences
/// together.
final RegExp _bidiControls = RegExp('[\u{061C}\u{200E}\u{200F}\u{202A}-\u{202E}\u{2066}-\u{2069}]');

/// Non-breaking and zero-width spaces, plus the byte-order mark.
final RegExp _exoticSpaces = RegExp('[\u{00A0}\u{2000}-\u{200B}\u{202F}\u{205F}\u{3000}\u{FEFF}]');

extension InvisibleCharacters on String {
  /// Strips bidi overrides and normalizes exotic spaces to plain ones.
  ///
  /// Normalizing the spaces *before* any whitespace collapse is what makes a
  /// string built entirely out of them correctly come out empty.
  String get withoutInvisibleFormatting => replaceAll(_bidiControls, '').replaceAll(_exoticSpaces, ' ');
}

extension HostMatching on Uri {
  /// True when this URI's host equals [domain] or is a subdomain of it.
  ///
  /// Compares label-wise rather than by bare `endsWith`, so `notyoutube.com`
  /// does not match `youtube.com`.
  bool hostMatches(String domain) {
    final lower = host.toLowerCase();
    final target = domain.toLowerCase();
    return lower == target || lower.endsWith('.$target');
  }

  /// True when [hostMatches] holds for any of [domains] — the per-country
  /// public suffixes a site uses (`amazon.co.uk`, `amazon.de`, ...).
  bool hostMatchesAny(Iterable<String> domains) => domains.any(hostMatches);
}

extension ShortenString on String {
  String shorten(int length) {
    if (this.length <= length) return this;
    return "${substring(0, length)}...";
  }
}

extension FirstWord on String {
  /// Returns the first whitespace-delimited word, or the full string if there is none.
  String get firstWord {
    final spaceIdx = indexOf(' ');
    return spaceIdx == -1 ? this : substring(0, spaceIdx);
  }
}

extension TitleCase on String {
  String toTitleCase() {
    if (isEmpty) return this;
    return split(
      ' ',
    ).map((word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}').join(' ');
  }
}

/// [text] without its Genmoji placeholders (U+FFFC), or "Genmoji" if nothing else is left.
String withoutInlineAttachments(String text) {
  // Each run of Genmoji takes the spaces beside it, so only the person's own spacing is left
  final words = text.replaceAll(RegExp(' ?(?: ?$objectReplacementChar)+ ?'), ' ').trim();
  return words.isEmpty ? "Genmoji" : words;
}

// Returns the attachments as a string representation for message preview/notification text.
String _getAttachmentText(List<Attachment?> attachments) {
  Map<String, int> counts = {};
  for (Attachment? attachment in attachments) {
    String? mime = attachment!.mimeType;
    String key;
    if (mime == null) {
      key = "Link";
    } else if (mime.contains("vcard")) {
      key = "Contact card";
    } else if (mime.contains("location")) {
      key = "Location";
    } else if (mime.contains("contact")) {
      key = "Contact";
    } else if (mime.contains("video")) {
      key = "Video";
    } else if (mime.contains("audio")) {
      key = "Audio message";
    } else if (mime.contains("image/gif")) {
      key = "GIF";
    } else if (mime.contains("image")) {
      key = "Photo";
    } else if (mime.contains("application/pdf")) {
      key = "PDF";
    } else {
      key = mime.split("/").first.capitalize ?? "File";
    }

    int current = counts.containsKey(key) ? counts[key]! : 0;
    counts[key] = current + 1;
    // a message can only ever have 1 link (but multiple "attachments", so we break out)
    if (key == "Link") break;
  }

  List<String> attachmentStr = [];
  counts.forEach((key, value) {
    attachmentStr.add("$value $key${value > 1 ? "s" : ""}");
  });
  return attachmentStr.join(attachmentStr.length == 2 ? " & " : ", ");
}

extension RandomListChoice<E> on List<E> {
  E randomChoice() => this[Random().nextInt(length)];
}

extension MessageNotificationExtension on Message {
  /// The guids of the Genmoji drawn inside their part's text.
  Set<String?> get inlineAttachmentGuids =>
      attributedBody.firstOrNull?.inlineRuns.map((r) => r.attributes!.attachmentGuid).toSet() ?? const {};

  /// The Genmoji drawn inside [part]'s text (every part's when null), one per U+FFFC placeholder in their order. One
  /// that isn't loaded is null, so the ones after it keep their places.
  List<Attachment?> inlineAttachmentsIn([int? part]) {
    final body = attributedBody.firstOrNull;
    if (body == null) return const [];
    final byGuid = {for (final a in attachments) a.guid: a};
    return body.inlineRuns
        .where((r) => part == null || r.attributes?.messagePart == part)
        .sorted((a, b) => a.range.first.compareTo(b.range.first))
        .map((r) => byGuid[r.attributes!.attachmentGuid])
        .toList();
  }

  /// [inlineAttachmentsIn] every part, or empty unless every attachment is one.
  List<Attachment?> get inlineAttachments {
    final body = attributedBody.firstOrNull;
    if (body == null || attachments.isEmpty) return const [];
    final guids = inlineAttachmentGuids;
    // Every U+FFFC in the text must be a Genmoji, or the placeholders wouldn't line up with them
    final onlyInline =
        attachments.every((a) => guids.contains(a.guid)) &&
        body.runs.where((r) => r.isAttachment).every((r) => guids.contains(r.attributes!.attachmentGuid));
    return onlyInline ? inlineAttachmentsIn() : const [];
  }

  /// The attachments a preview counts and shows: all but the Genmoji drawn inside the text, unless that's all of them.
  List<Attachment> get nonInlineAttachments {
    final guids = inlineAttachmentGuids;
    final rest = attachments.where((a) => !guids.contains(a.guid)).toList();
    return rest.isEmpty ? attachments.toList() : rest;
  }

  /// Resolves [targetGuid] from in-memory [MessagesService] instances without synchronous DB I/O.
  Message? _findMessageInMemory(String? targetGuid) {
    if (targetGuid == null) return null;
    final directChatGuid = chat?.guid;
    if (directChatGuid != null) {
      final found = maybeFindMessagesSvc(directChatGuid)?.struct.getMessage(targetGuid);
      if (found != null) return found;
    }
    if (!GetIt.I.isRegistered<ChatsService>()) return null;
    final activeGuid = ChatsSvc.activeChat?.chat.guid;
    if (activeGuid != null && activeGuid != directChatGuid) {
      final found = maybeFindMessagesSvc(activeGuid)?.struct.getMessage(targetGuid);
      if (found != null) return found;
    }
    for (final c in ChatsSvc.allChats) {
      if (c.guid == directChatGuid || c.guid == activeGuid) continue;
      final found = maybeFindMessagesSvc(c.guid)?.struct.getMessage(targetGuid);
      if (found != null) return found;
    }
    return null;
  }

  /// Resolves the removed sticker tapback in-memory for a [ReactionTypes.REMOVED_STICKER] message.
  Message? _findRemovedStickerTapbackInMemory() {
    if (associatedMessageGuid == null) return null;
    Iterable<MessagesService> services() sync* {
      final seen = <String>{};
      final directGuid = chat?.guid;
      if (directGuid != null && seen.add(directGuid)) {
        final svc = maybeFindMessagesSvc(directGuid);
        if (svc != null) yield svc;
      }
      if (GetIt.I.isRegistered<ChatsService>()) {
        final activeGuid = ChatsSvc.activeChat?.chat.guid;
        if (activeGuid != null && seen.add(activeGuid)) {
          final svc = maybeFindMessagesSvc(activeGuid);
          if (svc != null) yield svc;
        }
        for (final c in ChatsSvc.allChats) {
          if (seen.add(c.guid)) {
            final svc = maybeFindMessagesSvc(c.guid);
            if (svc != null) yield svc;
          }
        }
      }
    }

    final targetPart = associatedMessagePart ?? 0;
    final candidates = <Message>[];
    for (final svc in services()) {
      for (final m in svc.struct.reactions) {
        if (m.associatedMessageType != ReactionTypes.STICKER) continue;
        if (m.associatedMessageGuid != associatedMessageGuid) continue;
        if ((m.associatedMessagePart ?? 0) != targetPart) continue;
        if ((m.isFromMe ?? false) != (isFromMe ?? false)) continue;
        if (!(isFromMe ?? false) && m.handleId != handleId) continue;
        if (dateCreated != null && m.dateCreated != null && m.dateCreated!.isAfter(dateCreated!)) continue;
        candidates.add(m);
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort(
      (a, b) => (b.dateCreated?.millisecondsSinceEpoch ?? 0).compareTo(a.dateCreated?.millisecondsSinceEpoch ?? 0),
    );
    return candidates.first;
  }

  /// The images a preview of this message draws in its text: its own Genmoji, or for a tapback the reacted part's,
  /// after a sticker tapback's sticker ("reacted U+FFFC to" comes before the reacted text).
  List<Attachment?> get previewInlineAttachments => previewInlineAttachmentsFor();

  /// Like [previewInlineAttachments], optionally accepting a pre-resolved [associatedTarget] message.
  List<Attachment?> previewInlineAttachmentsFor({Message? associatedTarget}) {
    final own = inlineAttachments;
    if (own.isNotEmpty || associatedMessageGuid == null) return own;
    final sticker = previewSticker;
    final reacted = associatedTarget ?? _findMessageInMemory(associatedMessageGuid);
    if (reacted == null) return [?sticker];
    return [
      ?sticker,
      ...(associatedMessagePart != null && reacted.attributedBody.isNotEmpty
          ? reacted.inlineAttachmentsIn(associatedMessagePart)
          : reacted.inlineAttachments),
    ];
  }

  /// A sticker tapback's sticker, which a preview draws in its text. A removal's is the removed tapback's when it came
  /// without one.
  Attachment? get previewSticker {
    if (!ReactionTypes.isStickerTapback(associatedMessageType)) return null;
    final own = attachments.firstOrNull;
    if (own != null || associatedMessageType != ReactionTypes.REMOVED_STICKER) return own;
    return _findRemovedStickerTapbackInMemory()?.attachments.firstOrNull;
  }

  /// The text of a message whose only attachments are Genmoji, keeping their U+FFFC when [keepPlaceholders].
  String? inlineAttachmentText({bool keepPlaceholders = false}) {
    if (inlineAttachments.isEmpty) return null;
    final body = attributedBody.first.string;
    final text = isNullOrEmpty(subject) ? body : "$subject\n$body";
    return keepPlaceholders ? text.trim() : withoutInlineAttachments(text);
  }

  /// A game by its title, like "Anagrams", rather than "GamePigeon"; a poll by its choices; any other app by its name
  String get _interactivePreviewText {
    if (AppSessionTypes.isPoll(this)) {
      final options = PollPayload.optionsOf(this)?.map((o) => o.text.withoutInvisibleFormatting.trim()).toList();
      return isNullOrEmpty(options) ? "Poll" : "Poll: ${options!.join(", ").shorten(80)}";
    }
    return (AppSessionTypes.isGame(this) ? payloadData?.appData?.firstOrNull?.ldText : null) ?? interactiveText;
  }

  /// A vote reads like a tapback: who voted, for which choices of the poll state it names.
  String _pollVoteText({required bool hideContactInfo, Message? associatedTarget}) {
    final voter = isFromMe! ? "You" : (hideContactInfo ? "Someone" : (handle?.reactionDisplayName ?? "Someone"));
    final selection = PollPayload.selectionOf(this);
    if (selection == null) return "$voter voted in a poll";
    if (selection.isEmpty) return "$voter removed ${isFromMe! ? "your" : "their"} vote in a poll";
    final state = associatedTarget ?? _findMessageInMemory(associatedMessageGuid);
    final options = state == null ? null : PollPayload.optionsOf(state);
    final chosen = [
      for (final o in options ?? const <PollOption>[])
        if (selection.contains(o.id)) "“${o.text.withoutInvisibleFormatting.trim().shorten(40)}”",
    ];
    if (chosen.isEmpty) return "$voter voted in a poll";
    return "$voter voted for ${chosen.join(", ")}";
  }

  /// [keepInlineAttachments] keeps a U+FFFC where each Genmoji goes, for a preview that draws them.
  String getNotificationText({
    bool withSender = false,
    bool hideContactInfo = false,
    bool hideMessageContent = false,
    bool keepInlineAttachments = false,
    Message? associatedTarget,
  }) {
    String compute() {
      if (isGroupEvent) return groupEventText;
      if (expressiveSendStyleId == "com.apple.MobileSMS.expressivesend.invisibleink") {
        return "Message sent with Invisible Ink";
      }

      final String sender = !withSender
          ? ""
          : isFromMe! || handle == null
          ? "You: "
          : (hideContactInfo ? "Someone: " : "${handle?.displayName ?? "Someone"}: ");

      // A vote is an app message too, but reads like a reaction
      if (AppSessionTypes.isPollVote(this)) {
        return _pollVoteText(hideContactInfo: hideContactInfo, associatedTarget: associatedTarget);
      }
      if (isInteractive) {
        return "$sender$_interactivePreviewText";
      }

      if (isNullOrEmpty(fullText) && !hasAttachments && !isReaction) {
        if (dateEdited != null) {
          return "${sender}Unsent message";
        }
        return "${sender}Empty message";
      }

      // Handle the case where it's just a link, and we can show the Website title instead of "1 Link"
      if (!isNullOrEmpty(payloadData?.urlData)) {
        // Get the title of the website
        final title = payloadData!.urlData?.firstOrNull?.title;
        if (!isNullOrEmpty(title)) {
          String text = "Website: ${title!.shorten(50)}";

          // If there is a URL, grab just the domain and show it in parentheses.
          if (!isNullOrEmpty(payloadData!.urlData?.firstOrNull?.url)) {
            final uri = Uri.tryParse(payloadData!.urlData!.first.url ?? "");
            if (uri != null) {
              final domain = uri.host.replaceFirst("www.", "");
              text += " ($domain)";
            }
          }

          return "$sender$text";
        }
      }

      // Genmoji sit inside the text, so the message reads as its text, not as attachments
      final inlineText = inlineAttachmentText(keepPlaceholders: keepInlineAttachments);
      if (inlineText != null) return "$sender$inlineText";

      // A sticker tapback's sticker is its attachment, but it reads as a reaction
      final stickerTapback = ReactionTypes.isStickerTapback(associatedMessageType);

      // If there are attachments, return the number of attachments
      if (!stickerTapback && attachments.isNotEmpty) {
        if (isSticker) return "${sender}1 Sticker";
        return "$sender${_getAttachmentText(nonInlineAttachments)}";
      } else if (!stickerTapback && hasAttachments) {
        // Fallback: message is marked as having attachments but they haven't loaded yet
        // (can happen with outgoing messages before the attachment links are fully persisted)
        return "${sender}Attachment";
      } else if (isReaction) {
        // It's a reaction message, get the sender
        String reactionSender = isFromMe!
            ? 'You'
            : (hideContactInfo ? "Someone" : (handle?.reactionDisplayName ?? "Someone"));
        // resolve the associated message object from the supplied target or in-memory cache
        Message? associatedMessage = associatedTarget ?? _findMessageInMemory(associatedMessageGuid);
        if (associatedMessage != null) {
          String? verb = ReactionTypes.verbFor(this, inlineSticker: keepInlineAttachments && previewSticker != null);
          // we need to check balloonBundleId first because for some reason
          // game pigeon messages have the text "�"
          if (associatedMessage.isInteractive) {
            return "$reactionSender $verb ${associatedMessage._interactivePreviewText}";
            // now we check if theres a subject or text and construct out message based off that
          } else if (associatedMessage.expressiveSendStyleId == "com.apple.MobileSMS.expressivesend.invisibleink") {
            return "$reactionSender $verb a message with Invisible Ink";
          } else {
            String? messageText;
            bool attachment = false;
            if (associatedMessagePart != null && associatedMessage.attributedBody.firstOrNull != null) {
              final attrBod = associatedMessage.attributedBody.first;
              // Only Genmoji keep their U+FFFC, so the placeholders line up with previewInlineAttachments
              final ranges = attrBod.runs
                  .where(
                    (e) => e.attributes?.messagePart == associatedMessagePart && (!e.isAttachment || e.isEmojiImage),
                  )
                  .map((e) => e.range)
                  .sorted((a, b) => a.first.compareTo(b.first));
              final attachmentGuids = attrBod.runs
                  .where(
                    (e) => e.attributes?.messagePart == associatedMessagePart && e.attributes?.attachmentGuid != null,
                  )
                  .map((e) => e.attributes?.attachmentGuid)
                  .toSet();
              // A Genmoji shares its part with text, and the part reads as that text
              final partHasText = attrBod.runs.any(
                (e) => e.attributes?.messagePart == associatedMessagePart && e.attributes?.attachmentGuid == null,
              );
              if (attachmentGuids.isNotEmpty && !partHasText) {
                attachment = true;
                messageText = _getAttachmentText(
                  associatedMessage.attachments.where((e) => attachmentGuids.contains(e.guid)).toList(),
                );
              } else if (ranges.isNotEmpty) {
                messageText = "";
                for (List range in ranges) {
                  final substring = attrBod.string.substring(range.first, range.first + range.last);
                  messageText = messageText! + substring;
                }
                if (attachmentGuids.isNotEmpty) {
                  messageText = keepInlineAttachments ? messageText!.trim() : withoutInlineAttachments(messageText!);
                }
              }
            }
            // fallback
            messageText ??= associatedMessage.inlineAttachmentText(keepPlaceholders: keepInlineAttachments);
            if (messageText == null) {
              if (associatedMessage.hasAttachments) {
                attachment = true;
                messageText = _getAttachmentText(associatedMessage.nonInlineAttachments);
              } else {
                messageText =
                    (associatedMessage.subject ?? "") +
                    (!isNullOrEmpty(associatedMessage.subject?.trim()) ? "\n" : "") +
                    (associatedMessage.text ?? "");
              }
            }
            return '$reactionSender $verb ${attachment ? "" : "“"}$messageText${attachment ? "" : "”"}';
          }
        }
        // if we can't fetch the associated message for some reason
        // (or none of the above conditions about it are true)
        // then we should fallback to unparsed reaction messages
        Logger.info("Couldn't fetch associated message for message: $guid");
        // Apple's text starts a sentence ("Loved “…”"); here it follows the sender's name
        final appleText = text ?? "";
        if (appleText.isEmpty) return reactionSender;
        return "$reactionSender ${appleText[0].toLowerCase()}${appleText.substring(1)}";
      } else {
        // It's all other message types
        return sender + fullText;
      }
    }

    final result = compute();
    if (hideMessageContent) {
      return faker.lorem.words(result.split(" ").length).join(" ");
    }
    return result;
  }
}

/// Convenience extension on GetX observables to avoid redundant rebuild
/// notifications when assigning an unchanged value.
extension RxSetIfChanged<T> on Rx<T> {
  /// Updates [value] only when [next] differs from the current [value].
  /// Returns `true` if the value changed.
  bool setIfChanged(T next) {
    if (value == next) return false;
    value = next;
    return true;
  }
}
