import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/sticker_tapback_image.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/database/global/server_payload.dart' as server_payload;
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/ui/message_run_spans.dart';
import 'package:bluebubbles/models/text_entity_match.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/crypto_utils.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

ThemeData _testTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
  );
  return base.copyWith(
    extensions: [
      const BubbleText(bubbleText: TextStyle(fontSize: 15, fontWeight: FontWeight.normal)),
      BubbleColors(
        iMessageBubbleColor: Colors.blue,
        oniMessageBubbleColor: Colors.white,
        receivedBubbleColor: Colors.grey.shade200,
        onReceivedBubbleColor: Colors.black87,
      ),
    ],
  );
}

Future<BuildContext> _pumpContext(WidgetTester tester, {ThemeData? theme}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? _testTheme(),
      home: Builder(
        builder: (context) {
          captured = context;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return captured;
}

Attributes _attrs({
  bool bold = false,
  bool italic = false,
  bool underline = false,
  bool strikethrough = false,
  String? mention,
}) {
  return Attributes(
    mention: mention,
    rawAttributes: {
      if (bold) '__kIMTextBoldAttributeName': 1,
      if (italic) '__kIMTextItalicAttributeName': 1,
      if (underline) '__kIMTextUnderlineAttributeName': 1,
      if (strikethrough) '__kIMTextStrikethroughAttributeName': 1,
    },
  );
}

void _disposeRecognizers(Iterable<InlineSpan> spans) {
  final disposed = <GestureRecognizer>{};
  for (final span in spans) {
    if (span is TextSpan && span.recognizer != null && disposed.add(span.recognizer!)) {
      span.recognizer!.dispose();
    }
  }
}

String _joinTextSpans(Iterable<InlineSpan> spans) => spans.whereType<TextSpan>().map((s) => s.text ?? '').join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settingsSvc;
  late FilesystemService filesystemSvc;

  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService();
    filesystemSvc.fontExistsOnDisk.value = false;
    if (GetIt.I.isRegistered<FilesystemService>()) {
      GetIt.I.unregister<FilesystemService>();
    }
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);
  });

  tearDown(() {
    setCapabilitiesForTesting(null);
    if (GetIt.I.isRegistered<FilesystemService>()) {
      GetIt.I.unregister<FilesystemService>();
    }
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('messageTextStyle', () {
    testWidgets('uses theme default bubble text color, supports colorOverride, and triples big emoji size', (
      tester,
    ) async {
      final context = await _pumpContext(tester);

      final received = Message(guid: 'm1', text: 'Hello', isFromMe: false);
      final receivedStyle = messageTextStyle(context, received);
      expect(receivedStyle.fontSize, 15);
      expect(receivedStyle.color, BubbleFill.defaultTextColor(context, isFromMe: false, iMessage: true));

      final sentIMessage = Message(
        guid: 'm2',
        text: 'Hello',
        isFromMe: true,
        chat: Chat(guid: 'iMessage;-;+15551234567'),
      );
      final sentStyle = messageTextStyle(context, sentIMessage);
      expect(sentStyle.fontSize, 15);
      expect(sentStyle.color, BubbleFill.defaultTextColor(context, isFromMe: true, iMessage: true));

      final overridden = messageTextStyle(context, sentIMessage, colorOverride: Colors.amber);
      expect(overridden.color, Colors.amber);

      final bigEmoji = Message(guid: 'm3', text: '🔥🎉', isFromMe: false);
      expect(bigEmoji.isBigEmoji, isTrue);
      expect(messageTextStyle(context, bigEmoji).fontSize, 45);
    });
  });

  group('buildMessageSpans — URLs, formatting, mentions, subject, and redaction', () {
    testWidgets('renders plain text, empty parts, subject + body, and hideBodyText', (tester) async {
      final context = await _pumpContext(tester);
      final msg = Message(guid: 'm-plain', text: 'Hello world', isFromMe: false);

      // Plain text
      final plainSpans = buildMessageSpans(context, MessagePart(part: 0, text: 'Hello world'), msg);
      expect(plainSpans, hasLength(1));
      final only = plainSpans.single as TextSpan;
      expect(only.text, 'Hello world');
      expect(only.recognizer, isNull);
      expect(only.style?.decoration, isNull);

      // Empty part
      expect(buildMessageSpans(context, MessagePart(part: 0), msg), isEmpty);
      expect(buildMessageSpans(context, MessagePart(part: 0, text: ''), msg), isEmpty);

      // Subject + body
      final subjectAndBody = buildMessageSpans(
        context,
        MessagePart(part: 0, subject: 'Notice', text: 'Body text'),
        msg,
      ).cast<TextSpan>();
      expect(subjectAndBody.map((s) => s.text).toList(), ['Notice\n', 'Body text']);
      expect(subjectAndBody[0].style?.fontWeight, FontWeight.w600);
      expect(subjectAndBody[1].style?.fontWeight, FontWeight.normal);

      // hideBodyText keeps subject without trailing newline and omits body
      final subjectOnly = buildMessageSpans(
        context,
        MessagePart(part: 0, subject: 'Notice', text: 'Hidden body'),
        msg,
        hideBodyText: true,
      ).cast<TextSpan>();
      expect(subjectOnly.map((s) => s.text).toList(), ['Notice']);
    });

    testWidgets('detects http/https/www URLs, excludes trailing punctuation, and leaves bare domains/phones/emails plain', (
      tester,
    ) async {
      final context = await _pumpContext(tester);
      const text =
          'See https://example.com/a?x=1&y=2, http://sub.test.org/path!, and (www.bluebubbles.app/docs). '
          'Bare example.org, +15551234567, user@example.com stay plain.';
      final part = MessagePart(part: 0, text: text);
      final msg = Message(guid: 'm-urls', text: text, isFromMe: false);

      final spans = buildMessageSpans(context, part, msg).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      expect(_joinTextSpans(spans), text);

      final linked = spans.where((s) => s.recognizer != null).toList();
      expect(linked.map((s) => s.text).toList(), [
        'https://example.com/a?x=1&y=2',
        'http://sub.test.org/path',
        'www.bluebubbles.app/docs',
      ]);
      for (final link in linked) {
        expect(link.style?.decoration, TextDecoration.underline);
        expect(link.recognizer, isA<TapGestureRecognizer>());
      }

      // Trailing punctuation and non-prefixed tokens are not linked
      final unlinkedText = spans.where((s) => s.recognizer == null).map((s) => s.text).join();
      expect(unlinkedText, contains(', '));
      expect(unlinkedText, contains('!, '));
      expect(unlinkedText, contains('). '));
      expect(unlinkedText, contains('example.org'));
      expect(unlinkedText, contains('+15551234567'));
      expect(unlinkedText, contains('user@example.com'));
    });

    testWidgets('applies AttributedBody bold/italic/underline/strikethrough runs and mention priority over URLs', (
      tester,
    ) async {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      final context = await _pumpContext(tester);
      const text = 'Hey @www.alice.com check https://bb.app/test now';
      final mentionStart = text.indexOf('@www.alice.com');
      final urlStart = text.indexOf('https://bb.app/test');

      final part = MessagePart(
        part: 0,
        text: text,
        runs: [
          Run(range: [mentionStart, '@www.alice.com'.length], attributes: _attrs(mention: '+15550001111')),
          Run(range: [0, 3], attributes: _attrs(bold: true, italic: true)),
          Run(range: [urlStart, 8], attributes: _attrs(strikethrough: true)),
        ],
      );
      final msg = Message(guid: 'm-runs', text: text, isFromMe: false);

      final spans = buildMessageSpans(context, part, msg).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      expect(_joinTextSpans(spans), text);

      // "Hey" is bold + italic, no recognizer
      final hey = spans.first;
      expect(hey.text, 'Hey');
      expect(hey.style?.fontWeight, FontWeight.bold);
      expect(hey.style?.fontStyle, FontStyle.italic);
      expect(hey.recognizer, isNull);

      // Mention overlapping www.alice.com takes priority: bold, NO underline, tappable on Android
      final mentionSpans = spans.where((s) => s.text == '@' || s.text == 'www.alice.com').toList();
      expect(mentionSpans, hasLength(2));
      for (final seg in mentionSpans) {
        expect(seg.style?.fontWeight, FontWeight.bold);
        expect(seg.style?.decoration, isNull);
        expect(seg.recognizer, isA<TapGestureRecognizer>());
      }
      expect(identical(mentionSpans[0].recognizer, mentionSpans[1].recognizer), isTrue);

      // URL split by strikethrough run shares one recognizer and combines underline + lineThrough
      final urlHead = spans.firstWhere((s) => s.text == 'https://');
      final urlTail = spans.firstWhere((s) => s.text == 'bb.app/test');
      expect(
        urlHead.style?.decoration,
        TextDecoration.combine([TextDecoration.underline, TextDecoration.lineThrough]),
      );
      expect(urlTail.style?.decoration, TextDecoration.underline);
      expect(identical(urlHead.recognizer, urlTail.recognizer), isTrue);
    });

    testWidgets('redacted mode replaces subject/text and strips all formatting runs and link recognizers', (
      tester,
    ) async {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      final context = await _pumpContext(tester);
      const rawText = 'Secret https://private.example.com @Alice';
      final part = MessagePart(
        part: 0,
        subject: 'Top Secret',
        text: rawText,
        runs: [
          Run(range: [0, 6], attributes: _attrs(bold: true)),
          Run(range: [rawText.indexOf('@Alice'), 6], attributes: _attrs(mention: 'alice@icloud.com')),
        ],
        shouldRedact: true,
      );
      final msg = Message(guid: 'm-redact', text: rawText, isFromMe: false);

      final spans = buildMessageSpans(context, part, msg).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      final rendered = _joinTextSpans(spans);
      expect(rendered, '${part.displaySubject}\n${part.displayText}');
      expect(rendered, isNot(contains('Secret')));
      expect(rendered, isNot(contains('private.example.com')));
      expect(spans.every((s) => s.recognizer == null), isTrue);
      // Body spans should not carry source bold/underline formatting
      final bodySpans = spans.skip(1).toList();
      expect(bodySpans.every((s) => s.style?.fontWeight == FontWeight.normal && s.style?.decoration == null), isTrue);
    });
  });

  group('buildMessageSpans & buildMessageRunSpans — tricky Unicode and boundary safety', () {
    testWidgets('handles surrogate-pair emoji, ZWJ families, flags, skin tones, CJK, RTL, and combining marks safely', (
      tester,
    ) async {
      final context = await _pumpContext(tester);
      const family = '👨‍👩‍👧‍👦';
      const flag = '🇺🇸';
      const wave = '👋🏽';
      const cjk = '日本語テスト';
      const arabic = 'مرحبا بالعالم';
      const hebrew = 'שלום עולם';
      const combining = 'cafe\u0301 na\u0308ive';
      const text = '$family $flag $wave $cjk $arabic $hebrew $combining https://example.com/u';

      final msg = Message(guid: 'm-unicode', text: text, isFromMe: false);

      for (final emojiFont in [false, true]) {
        filesystemSvc.fontExistsOnDisk.value = emojiFont;
        final part = MessagePart(
          part: 0,
          text: text,
          runs: [
            Run(range: [text.indexOf(family), family.length], attributes: _attrs(bold: true)),
            Run(range: [text.indexOf(flag), flag.length], attributes: _attrs(italic: true)),
            Run(range: [text.indexOf(wave), wave.length], attributes: _attrs(underline: true)),
            Run(range: [text.indexOf(cjk), cjk.length], attributes: _attrs(strikethrough: true)),
            Run(range: [text.indexOf(arabic), arabic.length], attributes: _attrs(bold: true)),
            Run(range: [text.indexOf(hebrew), hebrew.length], attributes: _attrs(italic: true)),
            Run(range: [text.indexOf(combining), combining.length], attributes: _attrs(underline: true)),
          ],
        );

        final spans = buildMessageSpans(context, part, msg).cast<TextSpan>();
        addTearDown(() => _disposeRecognizers(spans));

        expect(_joinTextSpans(spans), text, reason: 'emojiFont=$emojiFont');
        final linkSpan = spans.firstWhere((s) => s.text == 'https://example.com/u');
        expect(linkSpan.recognizer, isA<TapGestureRecognizer>());
        expect(linkSpan.style?.decoration, TextDecoration.underline);
      }
    });

    test('never throws RangeError on out-of-bounds, overlapping, or mid-surrogate UTF-16 runs', () {
      const text = 'Hi 👨‍👩‍👧‍👦 🇺🇸 مرحبا 日本語 cafe\u0301';
      const baseStyle = TextStyle(fontSize: 15);

      final pathologicalRuns = [
        Run(range: [], attributes: _attrs(bold: true)),
        Run(range: [-5, 10], attributes: _attrs(bold: true)),
        Run(range: [0, 0], attributes: _attrs(italic: true)),
        Run(range: [3, -1], attributes: _attrs(underline: true)),
        Run(range: [0, text.length + 50], attributes: _attrs(strikethrough: true)),
        Run(range: [text.length, 1], attributes: _attrs(bold: true)),
        // Mid-surrogate boundary (splits first surrogate pair of 👨‍👩‍👧‍👦 at UTF-16 index 3..4)
        Run(range: [3, 1], attributes: _attrs(bold: true)),
        // Overlapping valid range across emoji + spaces + flag
        Run(range: [0, 18], attributes: _attrs(italic: true)),
      ];

      final spans = buildMessageRunSpans(
        text: text,
        runs: pathologicalRuns,
        entities: const [
          TextEntityMatch('link', -1, 5, null),
          TextEntityMatch('link', 0, text.length + 10, null),
          TextEntityMatch('link', 10, 5, null),
        ],
        style: baseStyle,
      );

      expect(_joinTextSpans(spans), text);
    });

    testWidgets('handles regex metacharacters around URLs without errors', (tester) async {
      final context = await _pumpContext(tester);
      const text = r'Regex (foo)+[bar]?.*^$ and https://example.com/(a)+[b]?end';
      final part = MessagePart(part: 0, text: text);
      final msg = Message(guid: 'm-meta', text: text, isFromMe: false);

      final spans = buildMessageSpans(context, part, msg).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      expect(_joinTextSpans(spans), text);
      expect(spans.any((s) => s.recognizer != null && (s.text?.startsWith('https://example.com') ?? false)), isTrue);
    });
  });

  group('withInlineAttachments', () {
    const baseStyle = TextStyle(fontSize: 16);

    test('passes through non-TextSpan spans and TextSpans without U+FFFC unchanged', () {
      const existingWidget = WidgetSpan(child: SizedBox(width: 10));
      const plainSpan = TextSpan(text: 'No placeholders here', style: baseStyle);

      final result = withInlineAttachments([existingWidget, plainSpan], const [], baseStyle);
      expect(result, hasLength(2));
      expect(identical(result[0], existingWidget), isTrue);
      expect(identical(result[1], plainSpan), isTrue);
    });

    test('replaces leading, middle, trailing, consecutive, and sole U+FFFC placeholders while preserving style and recognizer', () {
      final recognizer = TapGestureRecognizer();
      addTearDown(recognizer.dispose);
      const styled = TextStyle(fontSize: 20, fontWeight: FontWeight.bold);
      final a1 = Attachment(guid: 'gen-1', mimeType: 'image/png');
      final a2 = Attachment(guid: 'gen-2', mimeType: 'image/png');
      final a3 = Attachment(guid: 'gen-3', mimeType: 'image/png');

      final input = [
        TextSpan(
          text: '${objectReplacementChar}hi$objectReplacementChar$objectReplacementChar!$objectReplacementChar',
          style: styled,
          recognizer: recognizer,
        ),
      ];

      final out = withInlineAttachments(input, [a1, a2, a3], baseStyle);
      // Expected sequence: [Widget(a1), Text("hi"), Widget(a2), Widget(a3), Text("!"), Widget(null)]
      expect(out, hasLength(6));
      expect(out[0], isA<WidgetSpan>());
      expect(out[1], isA<TextSpan>());
      expect(out[2], isA<WidgetSpan>());
      expect(out[3], isA<WidgetSpan>());
      expect(out[4], isA<TextSpan>());
      expect(out[5], isA<WidgetSpan>());

      final hiSpan = out[1] as TextSpan;
      final bangSpan = out[4] as TextSpan;
      expect(hiSpan.text, 'hi');
      expect(hiSpan.style, styled);
      expect(identical(hiSpan.recognizer, recognizer), isTrue);
      expect(bangSpan.text, '!');
      expect(identical(bangSpan.recognizer, recognizer), isTrue);

      // Size uses (style.fontSize ?? 14) * 1.25 = 16 * 1.25 = 20.0
      final firstBox = (out[0] as WidgetSpan).child as SizedBox;
      expect(firstBox.width, 20.0);
      expect(firstBox.height, 20.0);
      expect((firstBox.child as StickerTapbackImage).attachment, same(a1));

      // Exhausted attachments iterable -> empty SizedBox.square(child: null)
      final exhaustedBox = (out[5] as WidgetSpan).child as SizedBox;
      expect(exhaustedBox.width, 20.0);
      expect(exhaustedBox.child, isNull);
    });

    test('uses default 14pt size when style.fontSize is null and applies leadingPlaceholder only to first U+FFFC', () {
      final a1 = Attachment(guid: 's1', mimeType: 'image/png');
      final a2 = Attachment(guid: 's2', mimeType: 'image/png');

      final out = withInlineAttachments(
        [
          const TextSpan(text: 'Reacted $objectReplacementChar'),
          const TextSpan(text: ' and $objectReplacementChar'),
        ],
        [a1, a2],
        const TextStyle(),
        leadingPlaceholder: 'a sticker',
      );

      final widgetSpans = out.whereType<WidgetSpan>().toList();
      expect(widgetSpans, hasLength(2));

      // First U+FFFC gets StickerTapbackImage directly with leadingPlaceholder and size 14 * 1.25 = 17.5
      final firstWidget = widgetSpans[0].child;
      expect(firstWidget, isA<StickerTapbackImage>());
      final firstImg = firstWidget as StickerTapbackImage;
      expect(firstImg.attachment, same(a1));
      expect(firstImg.size, 17.5);
      expect((firstImg.placeholder as Text).data, 'a sticker');

      // Second U+FFFC gets plain SizedBox.square without leadingPlaceholder
      final secondWidget = widgetSpans[1].child;
      expect(secondWidget, isA<SizedBox>());
      final secondBox = secondWidget as SizedBox;
      expect(secondBox.width, 17.5);
      expect((secondBox.child as StickerTapbackImage).placeholder, isNull);
    });

    testWidgets('buildMessageSpans swaps inline attachments only when part.hasInlineAttachments is true', (
      tester,
    ) async {
      final context = await _pumpContext(tester);
      final genmoji = Attachment(guid: 'gm-1', mimeType: 'image/png');
      final msg = Message(guid: 'm-gm', text: 'Cool $objectReplacementChar!', isFromMe: false);

      final withAtt = buildMessageSpans(
        context,
        MessagePart(part: 0, text: 'Cool $objectReplacementChar!', attachments: [genmoji]),
        msg,
      );
      expect(withAtt.whereType<WidgetSpan>(), hasLength(1));
      expect(_joinTextSpans(withAtt), 'Cool !');

      final withoutAtt = buildMessageSpans(
        context,
        MessagePart(part: 0, text: 'Cool $objectReplacementChar!'),
        msg,
      );
      expect(withoutAtt.whereType<WidgetSpan>(), isEmpty);
      expect(_joinTextSpans(withoutAtt), 'Cool $objectReplacementChar!');
    });
  });

  group('buildEnrichedMessageSpans, messageSpansFor caching, and resolveMediaCollectionLayout', () {
    testWidgets('buildEnrichedMessageSpans falls back to regex link detection when ML Kit extraction is inactive', (
      tester,
    ) async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      final context = await _pumpContext(tester);
      const text = 'Visit https://bluebubbles.app now';
      final part = MessagePart(part: 0, text: text);
      final msg = Message(guid: 'm-enrich', text: text, isFromMe: false);

      final spans = await buildEnrichedMessageSpans(context, part, msg);
      addTearDown(() => _disposeRecognizers(spans));

      final linked = spans.whereType<TextSpan>().where((s) => s.recognizer != null).toList();
      expect(linked.map((s) => s.text).toList(), ['https://bluebubbles.app']);

      // Redacted or hideBodyText short-circuits without links
      final redactedPart = MessagePart(part: 1, text: text, shouldRedact: true);
      final redactedSpans = await buildEnrichedMessageSpans(context, redactedPart, msg);
      expect(redactedSpans.whereType<TextSpan>().every((s) => s.recognizer == null), isTrue);

      final hiddenSpans = await buildEnrichedMessageSpans(context, part, msg, hideBodyText: true);
      expect(hiddenSpans, isEmpty);
    });

    testWidgets('messageSpansFor caches identical keys, isolates changed inputs, and evicts after 4 styles', (
      tester,
    ) async {
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      final context = await _pumpContext(tester);
      final part = MessagePart(part: 0, text: 'Cache me https://example.com');
      final msg = Message(guid: 'm-cache', text: part.text, isFromMe: false);

      final rx1 = messageSpansFor(context, part, msg, colorOverride: Colors.red);
      final rx1Again = messageSpansFor(context, part, msg, colorOverride: Colors.red);
      expect(identical(rx1, rx1Again), isTrue);

      // Different colorOverride produces a different Rx
      final rx2 = messageSpansFor(context, part, msg, colorOverride: Colors.green);
      expect(identical(rx1, rx2), isFalse);

      // Fill cache to 4 entries, then 5th entry triggers eviction of earlier keys
      messageSpansFor(context, part, msg, colorOverride: Colors.blue);
      messageSpansFor(context, part, msg, colorOverride: Colors.purple);
      messageSpansFor(context, part, msg, colorOverride: Colors.orange);

      final rx1AfterEvict = messageSpansFor(context, part, msg, colorOverride: Colors.red);
      expect(identical(rx1, rx1AfterEvict), isFalse);

      addTearDown(() {
        _disposeRecognizers(rx1.value);
        _disposeRecognizers(rx2.value);
        _disposeRecognizers(rx1AfterEvict.value);
      });
    });

    test('resolveMediaCollectionLayout respects explicit overrides and skin defaults', () {
      settingsSvc.settings.skin.value = Skins.iOS;
      settingsSvc.settings.mediaCollectionLayoutSmall.value = MediaCollectionLayout.skinDefault;
      settingsSvc.settings.mediaCollectionLayoutLarge.value = MediaCollectionLayout.skinDefault;

      expect(resolveMediaCollectionLayout(2), MediaCollectionLayout.collage);
      expect(resolveMediaCollectionLayout(MediaCollectionLayout.smallMaxCount), MediaCollectionLayout.collage);
      expect(resolveMediaCollectionLayout(MediaCollectionLayout.smallMaxCount + 1), MediaCollectionLayout.stack);

      // Non-iOS skins default to grid for both small and large collections
      settingsSvc.settings.skin.value = Skins.Material;
      expect(resolveMediaCollectionLayout(2), MediaCollectionLayout.grid);
      expect(resolveMediaCollectionLayout(10), MediaCollectionLayout.grid);

      settingsSvc.settings.skin.value = Skins.Samsung;
      expect(resolveMediaCollectionLayout(2), MediaCollectionLayout.grid);
      expect(resolveMediaCollectionLayout(10), MediaCollectionLayout.grid);

      // Explicit setting overrides skin default regardless of skin
      settingsSvc.settings.mediaCollectionLayoutSmall.value = MediaCollectionLayout.stack;
      settingsSvc.settings.mediaCollectionLayoutLarge.value = MediaCollectionLayout.collage;
      expect(resolveMediaCollectionLayout(2), MediaCollectionLayout.stack);
      expect(resolveMediaCollectionLayout(10), MediaCollectionLayout.collage);
    });
  });

  group('ServerPayload (event payload parser)', () {
    // Note: lib/utils/parsers/event_payload/api_payload_parser.dart is completely commented out in source.
    // ServerPayload in lib/database/global/server_payload.dart is the active event payload container.

    test('fromJson parses legacy and v2 map payloads, all PayloadTypes, and unknown fallbacks', () {
      for (final type in server_payload.PayloadType.values) {
        final payload = server_payload.ServerPayload.fromJson({
          'type': type.name,
          'subtype': 'sub-${type.name}',
          'encrypted': false,
          'partial': true,
          'encoding': 'JSON_OBJECT',
          'data': {'guid': 'id-${type.name}'},
        });
        expect(payload.isLegacy, isTrue);
        expect(payload.type, type);
        expect(payload.subtype, 'sub-${type.name}');
        expect(payload.isPartial, isTrue);
        expect(payload.isEncrypted, isFalse);
        expect(payload.encoding, server_payload.PayloadEncoding.JSON_OBJECT);
        expect(payload.isDict, isTrue);
        expect(payload.isList, isFalse);
        expect(payload.isString, isFalse);
        expect(payload.data, {'guid': 'id-${type.name}'});
      }

      // Unknown type/encoding/encryptionType fall back to defaults
      final unknown = server_payload.ServerPayload.fromJson({
        'type': 'FUTURE_EVENT',
        'encoding': 'CBOR',
        'encryptionType': 'UNKNOWN',
        'data': {'k': 1},
      });
      expect(unknown.type, server_payload.PayloadType.OTHER);
      expect(unknown.encoding, server_payload.PayloadEncoding.JSON_OBJECT);
      expect(unknown.encryptionType, server_payload.EncryptionType.AES_PB);
    });

    test('fromJson decodes JSON_STRING data and falls back to top-level map when data key is absent', () {
      final jsonStringPayload = server_payload.ServerPayload.fromJson({
        'type': 'UPDATED_MESSAGE',
        'encoding': 'JSON_STRING',
        'data': '{"guid":"m-42","nested":{"chat":"c-1"}}',
      });
      expect(jsonStringPayload.data['guid'], 'm-42');
      expect((jsonStringPayload.data['nested'] as Map)['chat'], 'c-1');
      // Direct constructor decodes JSON_STRING and promotes encoding to JSON_OBJECT
      final directJsonString = server_payload.ServerPayload(
        originalJson: {'data': '{"guid":"m-43"}'},
        data: '{"guid":"m-43"}',
        isLegacy: false,
        type: server_payload.PayloadType.UPDATED_MESSAGE,
        isEncrypted: false,
        isPartial: false,
        encoding: server_payload.PayloadEncoding.JSON_STRING,
        encryptionType: server_payload.EncryptionType.AES_PB,
      );
      expect(directJsonString.encoding, server_payload.PayloadEncoding.JSON_OBJECT);
      expect(directJsonString.data['guid'], 'm-43');

      // Non-legacy (no "type" key) without "data" key falls back to original map itself
      final flatPayload = server_payload.ServerPayload.fromJson({
        'guid': 'raw-1',
        'text': 'hello',
      });
      expect(flatPayload.isLegacy, isFalse);
      expect(flatPayload.type, server_payload.PayloadType.OTHER);
      expect(flatPayload.isDict, isTrue);
      expect(flatPayload.data['guid'], 'raw-1');
    });

    test('constructor evaluates isList/isString/isDict for legacy vs non-legacy shapes and decrypts AES_PB payloads', () {
      // Non-legacy list data
      final listPayload = server_payload.ServerPayload(
        originalJson: {'data': ['g1', 'g2']},
        data: ['g1', 'g2'],
        isLegacy: false,
        type: server_payload.PayloadType.MESSAGE,
        isEncrypted: false,
        isPartial: false,
        encoding: server_payload.PayloadEncoding.JSON_OBJECT,
        encryptionType: server_payload.EncryptionType.AES_PB,
      );
      expect(listPayload.isList, isTrue);
      expect(listPayload.isDict, isFalse);
      expect(listPayload.isString, isFalse);

      // Non-legacy BASE64 string data is not JSON-decoded
      final base64Payload = server_payload.ServerPayload(
        originalJson: {'data': 'aGVsbG8='},
        data: 'aGVsbG8=',
        isLegacy: false,
        type: server_payload.PayloadType.ATTACHMENT,
        isEncrypted: false,
        isPartial: false,
        encoding: server_payload.PayloadEncoding.BASE64,
        encryptionType: server_payload.EncryptionType.AES_PB,
      );
      expect(base64Payload.isString, isTrue);
      expect(base64Payload.data, 'aGVsbG8=');
      expect(base64Payload.encoding, server_payload.PayloadEncoding.BASE64);

      // Legacy inspects originalJson rather than data
      final legacyList = server_payload.ServerPayload(
        originalJson: [1, 2, 3],
        data: {'ignored': true},
        isLegacy: true,
        type: server_payload.PayloadType.CHAT,
        isEncrypted: false,
        isPartial: false,
        encoding: server_payload.PayloadEncoding.JSON_OBJECT,
        encryptionType: server_payload.EncryptionType.AES_PB,
      );
      expect(legacyList.isList, isTrue);
      expect(legacyList.isDict, isFalse);

      // Encrypted AES_PB JSON string decrypts using SettingsSvc.settings.guidAuthKey and parses JSON
      settingsSvc.settings.guidAuthKey.value = 'test-passphrase-123';
      final ciphertext = encryptAESCryptoJS('{"guid":"secret-msg","ok":true}', 'test-passphrase-123');
      final encryptedPayload = server_payload.ServerPayload(
        originalJson: {'encrypted': true, 'data': ciphertext},
        data: ciphertext,
        isLegacy: false,
        type: server_payload.PayloadType.NEW_MESAGE,
        isEncrypted: true,
        isPartial: false,
        encoding: server_payload.PayloadEncoding.JSON_STRING,
        encryptionType: server_payload.EncryptionType.AES_PB,
      );
      expect(encryptedPayload.encoding, server_payload.PayloadEncoding.JSON_OBJECT);
      expect(encryptedPayload.isDict, isTrue);
      expect(encryptedPayload.data, {'guid': 'secret-msg', 'ok': true});
    });
  });
}
