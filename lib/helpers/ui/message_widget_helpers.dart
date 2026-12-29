import 'dart:async';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/sticker_tapback_image.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_mlkit_entity_extraction/google_mlkit_entity_extraction.dart';
import 'package:maps_launcher/maps_launcher.dart';
import 'package:bluebubbles/models/models.dart' show TextEntityMatch;
import 'package:bluebubbles/helpers/ui/message_run_spans.dart';
import 'package:url_launcher/url_launcher.dart';

final _messageUrlRegex = RegExp(
  r'((https?://)|(www\.))[-a-zA-Z0-9@:%._+~#=]{1,256}\.[a-zA-Z0-9()]{1,6}([-a-zA-Z0-9/()@:%_.~#?&=*\[\]]*)\b',
);

/// The links found in each part, for the text they were found in, so the URL scan runs once per text however many
/// styles the part's spans are built in.
final _messageLinks = Expando<(String, List<TextEntityMatch>)>('messageLinks');

List<TextEntityMatch> _detectMessageLinks(MessagePart part) {
  final text = part.text ?? '';
  final cached = _messageLinks[part];
  if (cached != null && cached.$1 == text) return cached.$2;
  final links = List<TextEntityMatch>.unmodifiable(
    _messageUrlRegex.allMatches(text).map((match) => TextEntityMatch('link', match.start, match.end, null)),
  );
  _messageLinks[part] = (text, links);
  return links;
}

/// The text style a part's spans are drawn in: the bubble text style, in [colorOverride] or the default text colour
/// for the side, three times larger for big emoji.
TextStyle messageTextStyle(BuildContext context, Message message, {Color? colorOverride}) =>
    (context.theme.extensions[BubbleText] as BubbleText).bubbleText.apply(
      color:
          colorOverride ??
          BubbleFill.defaultTextColor(context, isFromMe: message.isFromMe!, iMessage: message.chat?.isIMessage ?? true),
      fontSizeFactor: message.isBigEmoji ? 3 : 1,
    );

List<InlineSpan> buildMessageSpans(
  BuildContext context,
  MessagePart part,
  Message message, {
  Color? colorOverride,
  bool hideBodyText = false,
}) => _renderMessageSpans(
  part,
  style: messageTextStyle(context, message, colorOverride: colorOverride),
  entities: _detectMessageLinks(part),
  hideBodyText: hideBodyText,
);

Future<List<InlineSpan>> buildEnrichedMessageSpans(
  BuildContext context,
  MessagePart part,
  Message message, {
  Color? colorOverride,
  bool hideBodyText = false,
}) => _enrichedMessageSpans(
  part,
  message,
  style: messageTextStyle(context, message, colorOverride: colorOverride),
  hideBodyText: hideBodyText,
);

typedef _SpanKey = (TextStyle, bool, bool, bool, String?, String?, Object, int);

/// Spans per part, for the inputs they were built from, like native Messages keeps a chat item's transcript text
/// once it's loaded (`-[CKChatItem transcriptText]`). Kept on the part, so every widget showing it (the bubble, its
/// popup clone, a quoted preview in another colour) shares them, and they go when the part is rebuilt.
final _messageSpans = Expando<Map<_SpanKey, Rx<List<InlineSpan>>>>('messageSpans');

/// [part]'s spans in this style, to read in an `Obx`: the pattern-matched ones at once, replaced by the enriched ones
/// (addresses, dates, tracking numbers, …) when entity extraction finishes. Cached: built, with extraction started, on
/// first use, and a rebuild with the same inputs gets the same observable back.
Rx<List<InlineSpan>> messageSpansFor(
  BuildContext context,
  MessagePart part,
  Message message, {
  Color? colorOverride,
  bool hideBodyText = false,
}) {
  final style = messageTextStyle(context, message, colorOverride: colorOverride);
  final extract = _usesEntityExtraction(part, hideBodyText: hideBodyText);
  final key = (
    style,
    hideBodyText,
    part.shouldRedact,
    extract,
    part.text,
    part.subject,
    part.runs,
    part.attachments.length,
  );
  final cache = _messageSpans[part] ??= {};
  final cached = cache[key];
  if (cached != null) return cached;
  // A part shows in a handful of styles at most; anything older than that is from a previous theme or setting
  if (cache.length >= 4) cache.clear();

  // Replaced whole when the enriched spans arrive, so an Rx of the list rather than an RxList
  final spans = Rx<List<InlineSpan>>(
    _renderMessageSpans(part, style: style, entities: _detectMessageLinks(part), hideBodyText: hideBodyText),
  );
  // Without extraction the pattern-matched spans are final
  if (extract) {
    unawaited(
      _enrichedMessageSpans(part, message, style: style, hideBodyText: hideBodyText).then(
        (enriched) => spans.value = enriched,
        onError: (Object e, StackTrace s) => Logger.warn('Failed to enrich message spans', error: e, trace: s),
      ),
    );
  }
  cache[key] = spans;
  return spans;
}

bool _usesEntityExtraction(MessagePart part, {required bool hideBodyText}) =>
    !hideBodyText &&
    !part.shouldRedact &&
    !isNullOrEmpty(part.text) &&
    Capabilities.isMobileOs &&
    SettingsSvc.settings.smartReply.value;

Future<List<InlineSpan>> _enrichedMessageSpans(
  MessagePart part,
  Message message, {
  required TextStyle style,
  required bool hideBodyText,
}) async {
  if (hideBodyText || part.shouldRedact || isNullOrEmpty(part.text)) {
    return _renderMessageSpans(part, style: style, hideBodyText: hideBodyText);
  }
  final linkIndexMatches = <TextEntityMatch>[];
  if (_usesEntityExtraction(part, hideBodyText: hideBodyText)) {
    final controller = cvc(message.chat ?? ChatsSvc.activeChat!.chat);
    if (controller.mlKitParsedText["${message.guid!}-${part.part}"] == null) {
      try {
        controller.mlKitParsedText["${message.guid!}-${part.part}"] = await EntityExtractor(
          language: EntityExtractorLanguage.english,
        ).annotateText(sanitizeForMlKit(part.text!));
      } catch (ex, stack) {
        Logger.warn('Failed to extract entities using mlkit!', error: ex, trace: stack);
      }
    }
    final entities = controller.mlKitParsedText["${message.guid!}-${part.part}"] ?? [];
    List<EntityAnnotation> normalizedEntities = [];
    if (entities.isNotEmpty) {
      // detect the longest amount of the message text as possible
      entities.sort((a, b) => (b.end - b.start).compareTo(a.end - a.start));
      for (int i = 0; i < entities.length; i++) {
        if (i == 0 || entities[i].start > normalizedEntities.last.end) {
          normalizedEntities.add(entities[i]);
        }
      }
    }
    for (EntityAnnotation element in normalizedEntities) {
      if (element.entities.first is AddressEntity) {
        linkIndexMatches.add(TextEntityMatch("map", element.start, element.end, null));
      } else if (element.entities.first is PhoneEntity) {
        linkIndexMatches.add(TextEntityMatch("phone", element.start, element.end, null));
      } else if (element.entities.first is EmailEntity) {
        linkIndexMatches.add(TextEntityMatch("email", element.start, element.end, null));
      } else if (element.entities.first is UrlEntity) {
        linkIndexMatches.add(TextEntityMatch("link", element.start, element.end, null));
      } else if (element.entities.first is DateTimeEntity) {
        final ent = (element.entities.first as DateTimeEntity);
        if (part.text?.substring(element.start, element.end).toLowerCase() == "now") {
          continue;
        }
        linkIndexMatches.add(TextEntityMatch("date", element.start, element.end, [ent.timestamp]));
      } else if (element.entities.first is TrackingNumberEntity) {
        final ent = (element.entities.first as TrackingNumberEntity);
        linkIndexMatches.add(TextEntityMatch("tracking", element.start, element.end, [ent.carrier, ent.number]));
      } else if (element.entities.first is FlightNumberEntity) {
        final ent = (element.entities.first as FlightNumberEntity);
        linkIndexMatches.add(
          TextEntityMatch("flight", element.start, element.end, [ent.airlineCode, ent.flightNumber]),
        );
      }
    }
  } else {
    linkIndexMatches.addAll(_detectMessageLinks(part));
  }
  // ML Kit's guesses are only linked when the text really looks like what it says, as before
  final text = part.text!;
  linkIndexMatches.removeWhere((e) {
    if (const {'map', 'date', 'tracking', 'flight'}.contains(e.type)) return false;
    final matched = text.substring(e.start, e.end);
    return !_messageUrlRegex.hasMatch(matched) && !matched.isPhoneNumber && !matched.isEmail;
  });
  return _renderMessageSpans(part, style: style, entities: linkIndexMatches, hideBodyText: hideBodyText);
}

List<InlineSpan> _renderMessageSpans(
  MessagePart part, {
  required TextStyle style,
  List<TextEntityMatch> entities = const [],
  bool hideBodyText = false,
}) {
  final textStyle = style;
  final spans = <InlineSpan>[];
  if (!isNullOrEmpty(part.subject)) {
    final subjectStyle = textStyle.fontWeight != null
        ? textStyle.apply(fontWeightDelta: 2)
        : textStyle.copyWith(fontWeight: FontWeight.bold);
    spans.addAll(
      MessageHelper.buildEmojiText(
        '${part.displaySubject}${!hideBodyText ? "\n" : ""}',
        subjectStyle,
      ),
    );
  }
  if (!hideBodyText && !isNullOrEmpty(part.displayText)) {
    spans.addAll(
      buildMessageRunSpans(
        text: part.displayText!,
        runs: part.shouldRedact ? [] : part.runs,
        entities: part.shouldRedact ? [] : entities,
        style: textStyle,
        onTap: _onMessageEntityTap,
        buildText: (text, style, recognizer) => MessageHelper.buildEmojiText(text, style, recognizer: recognizer),
      ),
    );
  }
  return _withInlineAttachments(spans, part, textStyle);
}

Future<void> _onMessageEntityTap(TextEntityMatch entity, String text) async {
  final type = entity.type;
  final data = entity.metadata;
  if (type == 'mention') {
    if (!Capabilities.isMobileOs) return;
    final handle = ChatsSvc.activeChat?.chat.handles.firstWhereOrNull((e) => e.address == data?.firstOrNull);
    if (handle?.contacts.isNotEmpty == true && handle!.contacts.first.isNative) {
      try {
        await MethodChannelSvc.actions.viewContactForm(nativeContactId: handle.contacts.first.nativeContactId);
      } catch (_) {
        showSnackbar('Error', 'Failed to find contact on device!', type: SnackbarType.error);
      }
    } else if (handle != null) {
      await MethodChannelSvc.actions.openContactForm(address: handle.address, isEmail: handle.address.isEmail);
    }
    return;
  }
  if (type == "link") {
    String url = text;
    if (!url.startsWith("http://") && !url.startsWith("https://")) {
      url = "http://$url";
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } else if (type == "map") {
    await MapsLauncher.launchQuery(text);
  } else if (type == "phone") {
    await launchUrl(Uri(scheme: "tel", path: text));
  } else if (type == "email") {
    await launchUrl(Uri(scheme: "mailto", path: text));
  } else if (type == "date") {
    await MethodChannelSvc.actions.openCalendar(dateEpochMillis: data!.first as int);
  } else if (type == "tracking") {
    final TrackingCarrier c = data!.first;
    final String number = data.last;
    Clipboard.setData(ClipboardData(text: number));
    showCopiedToast("Tracking number copied to clipboard");
    await launchUrl(
      Uri.parse("https://www.google.com/search?q=${c.name} $number"),
      mode: LaunchMode.externalApplication,
    );
  } else if (type == "flight") {
    final String c = data!.first;
    final String number = data.last;
    await launchUrl(
      Uri.parse("https://www.google.com/search?q=flight $c$number"),
      mode: LaunchMode.externalApplication,
    );
  }
}

List<InlineSpan> _withInlineAttachments(List<InlineSpan> spans, MessagePart part, TextStyle style) =>
    part.hasInlineAttachments ? withInlineAttachments(spans, part.attachments, style) : spans;

/// Swaps each U+FFFC in [spans] for the next of [inline] (Genmoji), drawn at text height. [leadingPlaceholder] reads
/// in place of the first image until it's on disk: a preview's sticker tapback, which can still be downloading.
List<InlineSpan> withInlineAttachments(
  List<InlineSpan> spans,
  Iterable<Attachment?> inline,
  TextStyle style, {
  String? leadingPlaceholder,
}) {
  final attachments = inline.iterator;
  final size = (style.fontSize ?? 14) * 1.25;
  var first = true;
  return spans.expand<InlineSpan>((span) {
    if (span is! TextSpan || !(span.text?.contains(objectReplacementChar) ?? false)) return [span];
    final pieces = span.text!.split(objectReplacementChar);
    return [
      for (int i = 0; i < pieces.length; i++) ...[
        if (i > 0)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: () {
              final next = attachments.moveNext() ? attachments.current : null;
              final placeholder = first ? leadingPlaceholder : null;
              first = false;
              if (placeholder != null) {
                return StickerTapbackImage(
                  attachment: next,
                  size: size,
                  placeholder: Text(placeholder, style: span.style ?? style),
                );
              }
              return SizedBox.square(
                dimension: size,
                child: next == null ? null : StickerTapbackImage(attachment: next),
              );
            }(),
          ),
        if (pieces[i].isNotEmpty) TextSpan(text: pieces[i], style: span.style, recognizer: span.recognizer),
      ],
    ];
  }).toList();
}

/// Resolves the effective multi-attachment layout for a media gallery.
///
/// [MediaCollectionLayout.skinDefault] maps to the default skin-based choice (iOS: collage for small collections /
/// stack for large ones, split at [MediaCollectionLayout.smallMaxCount]; Material/Samsung: grid). Never returns
/// [MediaCollectionLayout.skinDefault].
MediaCollectionLayout resolveMediaCollectionLayout(int attachmentCount) {
  final small = MediaCollectionLayout.isSmall(attachmentCount);
  final setting = small
      ? SettingsSvc.settings.mediaCollectionLayoutSmall.value
      : SettingsSvc.settings.mediaCollectionLayoutLarge.value;
  if (setting != MediaCollectionLayout.skinDefault) return setting;

  if (!CurrentSkin.iOS) return MediaCollectionLayout.grid;
  return small ? MediaCollectionLayout.collage : MediaCollectionLayout.stack;
}
