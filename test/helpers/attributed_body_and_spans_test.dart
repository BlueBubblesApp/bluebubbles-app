import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/ui/attributed_body_helpers.dart';
import 'package:bluebubbles/helpers/ui/message_run_spans.dart';
import 'package:bluebubbles/models/text_entity_match.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Attributes _styleAttrs({
  bool bold = false,
  bool italic = false,
  bool underline = false,
  bool strikethrough = false,
  int? textEffect,
  int? messagePart,
  String? attachmentGuid,
  String? mention,
  String? audioTranscript,
  bool emojiImage = false,
  Map<String, dynamic> extra = const {},
}) {
  return Attributes(
    messagePart: messagePart,
    attachmentGuid: attachmentGuid,
    mention: mention,
    audioTranscript: audioTranscript,
    emojiImage: emojiImage,
    rawAttributes: {
      ...extra,
      if (bold) '__kIMTextBoldAttributeName': 1,
      if (italic) '__kIMTextItalicAttributeName': 1,
      if (underline) '__kIMTextUnderlineAttributeName': 1,
      if (strikethrough) '__kIMTextStrikethroughAttributeName': 1,
      '__kIMTextEffectAttributeName': ?textEffect,
    },
  );
}

void _disposeRecognizers(List<InlineSpan> spans) {
  final disposed = <GestureRecognizer>{};
  for (final span in spans) {
    if (span is TextSpan && span.recognizer != null && disposed.add(span.recognizer!)) {
      span.recognizer!.dispose();
    }
  }
}

void main() {
  tearDown(() => setCapabilitiesForTesting(null));

  group('getAudioTranscriptsFromAttributedBody', () {
    test('returns empty map for empty list or bodies without transcripts', () {
      expect(getAudioTranscriptsFromAttributedBody([]), isEmpty);

      final bodyWithoutTranscript = AttributedBody(
        string: 'hello',
        runs: [
          Run(range: [0, 5]),
          Run(range: [0, 5], attributes: Attributes(messagePart: 0)),
        ],
      );
      expect(getAudioTranscriptsFromAttributedBody([bodyWithoutTranscript]), isEmpty);
    });

    test('maps transcripts by messagePart and defaults null messagePart to 0', () {
      final bodies = [
        AttributedBody(
          string: '\uFFFC',
          runs: [
            Run(range: [0, 1], attributes: Attributes(audioTranscript: 'first voice note')),
            Run(range: [0, 1], attributes: Attributes(messagePart: 2, audioTranscript: 'part two')),
          ],
        ),
        AttributedBody(
          string: '\uFFFC',
          runs: [
            Run(range: [0, 1], attributes: Attributes(messagePart: 1, audioTranscript: 'part one')),
          ],
        ),
      ];

      expect(getAudioTranscriptsFromAttributedBody(bodies), {
        0: 'first voice note',
        1: 'part one',
        2: 'part two',
      });
    });

    test('later transcript for same messagePart overwrites earlier value', () {
      final bodies = [
        AttributedBody(
          string: '\uFFFC',
          runs: [
            Run(range: [0, 1], attributes: Attributes(messagePart: 0, audioTranscript: 'initial')),
            Run(range: [0, 1], attributes: Attributes(messagePart: 0, audioTranscript: 'updated')),
          ],
        ),
      ];

      expect(getAudioTranscriptsFromAttributedBody(bodies), {0: 'updated'});
    });
  });

  group('AttributedBody, Run & Attributes', () {
    test('Attributes exposes formatting flags, styleNames, and all textEffectNames', () {
      final allStyled = _styleAttrs(bold: true, italic: true, underline: true, strikethrough: true, textEffect: 12);
      expect(allStyled.isBold, isTrue);
      expect(allStyled.isItalic, isTrue);
      expect(allStyled.isUnderlined, isTrue);
      expect(allStyled.isStrikethrough, isTrue);
      expect(allStyled.styleNames, ['bold', 'italic', 'underline', 'strikethrough']);
      expect(allStyled.textEffect, 12);
      expect(allStyled.textEffectName, 'explode');

      for (final entry in Attributes.textEffectNames.entries) {
        final attrs = _styleAttrs(textEffect: entry.key);
        expect(attrs.textEffectName, entry.value);
      }

      // Unknown effect code maps to null
      expect(_styleAttrs(textEffect: 999).textEffectName, isNull);

      // Non-1 values (0, bool true, string "1") must not trigger formatting flags
      final falsyAttrs = Attributes(
        rawAttributes: {
          '__kIMTextBoldAttributeName': 0,
          '__kIMTextItalicAttributeName': true,
          '__kIMTextUnderlineAttributeName': '1',
          '__kIMTextStrikethroughAttributeName': null,
        },
      );
      expect(falsyAttrs.isBold, isFalse);
      expect(falsyAttrs.isItalic, isFalse);
      expect(falsyAttrs.isUnderlined, isFalse);
      expect(falsyAttrs.isStrikethrough, isFalse);
      expect(falsyAttrs.styleNames, isEmpty);
    });

    test('fromMap/toMap round-trip preserves unknown raw attributes and handles missing fields', () {
      final original = AttributedBody(
        string: 'Hey @Alice!',
        runs: [
          Run(
            range: [4, 6],
            attributes: _styleAttrs(
              bold: true,
              mention: '+15551234567',
              messagePart: 0,
              extra: {'__kIMCustomFutureKey': {'nested': 42}},
            ),
          ),
          Run(range: [0, 4]),
        ],
      );

      final roundTripped = AttributedBody.fromMap(original.toMap());
      expect(roundTripped.string, 'Hey @Alice!');
      expect(roundTripped.runs.length, 2);
      expect(roundTripped.runs[0].range, [4, 6]);
      expect(roundTripped.runs[0].hasMention, isTrue);
      expect(roundTripped.runs[0].attributes!.mention, '+15551234567');
      expect(roundTripped.runs[0].attributes!.isBold, isTrue);
      expect(roundTripped.runs[0].attributes!.rawAttributes['__kIMCustomFutureKey'], {'nested': 42});
      expect(roundTripped.runs[1].attributes, isNull);

      // Minimal / missing JSON keys
      final empty = AttributedBody.fromMap({});
      expect(empty.string, '');
      expect(empty.runs, isEmpty);

      final bareRun = Run.fromMap({});
      expect(bareRun.range, isEmpty);
      expect(bareRun.attributes, isNull);
    });

    test('Run.isEmojiImage requires both attachmentGuid and emojiImage flag', () {
      final emojiWithoutGuid = Run(range: [0, 1], attributes: Attributes(emojiImage: true));
      expect(emojiWithoutGuid.isAttachment, isFalse);
      expect(emojiWithoutGuid.isEmojiImage, isFalse);

      final regularAttachment = Run(range: [0, 1], attributes: Attributes(attachmentGuid: 'att-1'));
      expect(regularAttachment.isAttachment, isTrue);
      expect(regularAttachment.isEmojiImage, isFalse);

      final genmoji = Run(range: [0, 1], attributes: Attributes(attachmentGuid: 'gen-1', emojiImage: true));
      expect(genmoji.isAttachment, isTrue);
      expect(genmoji.isEmojiImage, isTrue);
    });

    test('AttributedBody.inlineRuns includes Genmoji in parts with text and excludes standalone Genmoji', () {
      final body = AttributedBody(
        string: 'Hi \uFFFC!\uFFFC\uFFFC',
        runs: [
          // Part 0: text + inline Genmoji + regular attachment
          Run(range: [0, 3], attributes: Attributes(messagePart: 0)),
          Run(range: [3, 1], attributes: Attributes(messagePart: 0, attachmentGuid: 'inline-genmoji', emojiImage: true)),
          Run(range: [4, 1], attributes: Attributes(messagePart: 0)),
          Run(range: [5, 1], attributes: Attributes(messagePart: 0, attachmentGuid: 'regular-photo')),
          // Part 1: standalone Genmoji with no text run in part 1 -> must NOT be inline
          Run(
            range: [6, 1],
            attributes: Attributes(messagePart: 1, attachmentGuid: 'standalone-genmoji', emojiImage: true),
          ),
        ],
      );

      final inlineGuids = body.inlineRuns.map((r) => r.attributes?.attachmentGuid).toList();
      expect(inlineGuids, ['inline-genmoji']);
    });
  });

  group('buildMessageRunSpans', () {
    const baseStyle = TextStyle(fontSize: 15, color: Color(0xFF000000));

    test('returns empty list for empty text and single plain span when no runs/entities exist', () {
      expect(buildMessageRunSpans(text: '', runs: [], style: baseStyle), isEmpty);

      final spans = buildMessageRunSpans(text: 'Hello world', runs: [], style: baseStyle);
      expect(spans.length, 1);
      final span = spans.single as TextSpan;
      expect(span.text, 'Hello world');
      expect(span.style?.fontSize, 15);
      expect(span.style?.fontWeight, isNull);
      expect(span.style?.fontStyle, isNull);
      expect(span.style?.decoration, isNull);
      expect(span.recognizer, isNull);
    });

    test('splits overlapping bold, italic, underline, and strikethrough runs at exact boundaries', () {
      // Indices: "0123456789ABCDEF" (length 16)
      // Bold:          [0, 10)  -> "0123456789"
      // Italic+Under:  [4, 12)  -> "456789AB"
      // Strikethrough: [8, 14)  -> "89ABCD"
      const text = '0123456789ABCDEF';
      final runs = [
        Run(range: [0, 10], attributes: _styleAttrs(bold: true)),
        Run(range: [4, 8], attributes: _styleAttrs(italic: true, underline: true)),
        Run(range: [8, 6], attributes: _styleAttrs(strikethrough: true)),
      ];

      final spans = buildMessageRunSpans(text: text, runs: runs, style: baseStyle).cast<TextSpan>();
      expect(spans.map((s) => s.text).toList(), ['0123', '4567', '89', 'AB', 'CD', 'EF']);

      // [0, 4): bold only
      expect(spans[0].style!.fontWeight, FontWeight.bold);
      expect(spans[0].style!.fontStyle, isNull);
      expect(spans[0].style!.decoration, isNull);

      // [4, 8): bold + italic + underline
      expect(spans[1].style!.fontWeight, FontWeight.bold);
      expect(spans[1].style!.fontStyle, FontStyle.italic);
      expect(spans[1].style!.decoration, TextDecoration.underline);

      // [8, 10): bold + italic + underline + strikethrough
      expect(spans[2].style!.fontWeight, FontWeight.bold);
      expect(spans[2].style!.fontStyle, FontStyle.italic);
      expect(
        spans[2].style!.decoration,
        TextDecoration.combine([TextDecoration.underline, TextDecoration.lineThrough]),
      );

      // [10, 12): italic + underline + strikethrough (no bold)
      expect(spans[3].style!.fontWeight, isNull);
      expect(spans[3].style!.fontStyle, FontStyle.italic);
      expect(
        spans[3].style!.decoration,
        TextDecoration.combine([TextDecoration.underline, TextDecoration.lineThrough]),
      );

      // [12, 14): strikethrough only
      expect(spans[4].style!.fontWeight, isNull);
      expect(spans[4].style!.fontStyle, isNull);
      expect(spans[4].style!.decoration, TextDecoration.lineThrough);

      // [14, 16): plain
      expect(spans[5].style!.fontWeight, isNull);
      expect(spans[5].style!.fontStyle, isNull);
      expect(spans[5].style!.decoration, isNull);
    });

    test('preserves base style weight/decoration when runs add other decorations', () {
      const styledBase = TextStyle(fontWeight: FontWeight.w500, decoration: TextDecoration.overline);
      final spans = buildMessageRunSpans(
        text: 'hello',
        runs: [Run(range: [0, 5], attributes: _styleAttrs(strikethrough: true))],
        style: styledBase,
      ).cast<TextSpan>();

      expect(spans.single.style!.fontWeight, FontWeight.w500);
      expect(
        spans.single.style!.decoration,
        TextDecoration.combine([TextDecoration.overline, TextDecoration.lineThrough]),
      );
    });

    test('safely ignores malformed and out-of-bounds runs and entities', () {
      const text = 'Hello';
      final runs = [
        Run(range: [], attributes: _styleAttrs(bold: true)),
        Run(range: [0], attributes: _styleAttrs(bold: true)),
        Run(range: [0, 2, 3], attributes: _styleAttrs(bold: true)),
        Run(range: [-1, 3], attributes: _styleAttrs(bold: true)),
        Run(range: [2, 0], attributes: _styleAttrs(bold: true)),
        Run(range: [2, -2], attributes: _styleAttrs(bold: true)),
        Run(range: [3, 5], attributes: _styleAttrs(bold: true)), // end = 8 > 5
        Run(range: [1, 3], attributes: _styleAttrs(italic: true)), // valid: "ell"
      ];
      const entities = [
        TextEntityMatch('url', -1, 3, null),
        TextEntityMatch('url', 3, 3, null),
        TextEntityMatch('url', 4, 2, null),
        TextEntityMatch('url', 0, 10, null),
      ];

      final spans = buildMessageRunSpans(text: text, runs: runs, entities: entities, style: baseStyle).cast<TextSpan>();
      expect(spans.map((s) => s.text).toList(), ['H', 'ell', 'o']);
      expect(spans[0].style!.fontStyle, isNull);
      expect(spans[1].style!.fontStyle, FontStyle.italic);
      expect(spans[1].style!.fontWeight, isNull);
      expect(spans[2].style!.fontStyle, isNull);
    });

    test('handles UTF-16 surrogate pairs and ZWJ emoji offsets accurately', () {
      // "Hi 😀 family 👨‍👩‍👧‍👦 end"
      // "Hi " = 3, "😀" = 2 (indices 3..5), " " = 1 (5..6), "family" = 6 (6..12),
      // " " = 1 (12..13), "👨‍👩‍👧‍👦" = 11 UTF-16 code units (13..24), " end" = 4 (24..28)
      const family = '👨‍👩‍👧‍👦';
      const text = 'Hi 😀 family $family end';
      final emojiStart = text.indexOf('😀');
      final familyStart = text.indexOf(family);

      final spans = buildMessageRunSpans(
        text: text,
        runs: [
          Run(range: [emojiStart, '😀'.length], attributes: _styleAttrs(bold: true)),
          Run(range: [familyStart, family.length], attributes: _styleAttrs(underline: true)),
        ],
        style: baseStyle,
      ).cast<TextSpan>();

      expect(spans.map((s) => s.text).join(), text);
      expect(spans.firstWhere((s) => s.text == '😀').style!.fontWeight, FontWeight.bold);
      expect(spans.firstWhere((s) => s.text == family).style!.decoration, TextDecoration.underline);
    });

    test('mentions take priority over overlapping entities and are bold without underline', () {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      const text = 'Ping @alice.com now';
      // Range [5, 15) = "@alice.com"
      final tapped = <(TextEntityMatch, String)>[];
      final spans = buildMessageRunSpans(
        text: text,
        runs: [
          Run(range: [5, 10], attributes: _styleAttrs(mention: '+15550001111')),
        ],
        entities: const [TextEntityMatch('url', 6, 15, ['alice.com'])],
        style: baseStyle,
        onTap: (entity, segment) => tapped.add((entity, segment)),
      ).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      // Segments split at 0, 5, 6, 15, 19
      expect(spans.map((s) => s.text).toList(), ['Ping ', '@', 'alice.com', ' now']);

      // Both "@" and "alice.com" are covered by the mention -> bold, NO underline, same mention recognizer
      for (final seg in [spans[1], spans[2]]) {
        expect(seg.style!.fontWeight, FontWeight.bold);
        expect(seg.style!.decoration, isNull);
        expect(seg.recognizer, isA<TapGestureRecognizer>());
      }
      expect(identical(spans[1].recognizer, spans[2].recognizer), isTrue);

      (spans[2].recognizer as TapGestureRecognizer).onTap!();
      expect(tapped.length, 1);
      expect(tapped.single.$1.type, 'mention');
      expect(tapped.single.$1.metadata, ['+15550001111']);
      expect(tapped.single.$2, '@alice.com');
    });

    test('mentions are non-tappable on desktop and web while URL entities remain tappable', () {
      const text = '@Bob visit https://example.com';
      final urlStart = text.indexOf('https://example.com');
      const urlEnd = text.length;

      for (final caps in [PlatformCapabilities.macOS(), PlatformCapabilities.web()]) {
        setCapabilitiesForTesting(caps);
        final tapped = <(TextEntityMatch, String)>[];
        final spans = buildMessageRunSpans(
          text: text,
          runs: [Run(range: [0, 4], attributes: _styleAttrs(mention: 'bob@icloud.com'))],
          entities: [TextEntityMatch('url', urlStart, urlEnd, null)],
          style: baseStyle,
          onTap: (e, s) => tapped.add((e, s)),
        ).cast<TextSpan>();
        addTearDown(() => _disposeRecognizers(spans));

        // Mention still styled bold, but has no recognizer on desktop/web
        expect(spans[0].text, '@Bob');
        expect(spans[0].style!.fontWeight, FontWeight.bold);
        expect(spans[0].recognizer, isNull);

        // Link is underlined and tappable
        final linkSpan = spans.last;
        expect(linkSpan.text, 'https://example.com');
        expect(linkSpan.style!.decoration, TextDecoration.underline);
        expect(linkSpan.style!.fontWeight, isNull);
        expect(linkSpan.recognizer, isA<TapGestureRecognizer>());

        (linkSpan.recognizer as TapGestureRecognizer).onTap!();
        expect(tapped.single.$1.type, 'url');
        expect(tapped.single.$2, 'https://example.com');
      }
    });

    test('shares a single TapGestureRecognizer across styled sub-segments of one entity', () {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      const text = 'Visit https://bluebubbles.app today';
      final urlStart = text.indexOf('https://');
      final urlEnd = urlStart + 'https://bluebubbles.app'.length;
      final tapped = <String>[];

      final spans = buildMessageRunSpans(
        text: text,
        runs: [
          // Bold the first half of the URL
          Run(range: [urlStart, 8], attributes: _styleAttrs(bold: true)),
        ],
        entities: [TextEntityMatch('url', urlStart, urlEnd, null)],
        style: baseStyle,
        onTap: (_, matched) => tapped.add(matched),
      ).cast<TextSpan>();
      addTearDown(() => _disposeRecognizers(spans));

      final firstHalf = spans.firstWhere((s) => s.text == 'https://');
      final secondHalf = spans.firstWhere((s) => s.text == 'bluebubbles.app');
      expect(firstHalf.style!.fontWeight, FontWeight.bold);
      expect(firstHalf.style!.decoration, TextDecoration.underline);
      expect(secondHalf.style!.fontWeight, isNull);
      expect(secondHalf.style!.decoration, TextDecoration.underline);
      expect(identical(firstHalf.recognizer, secondHalf.recognizer), isTrue);

      (secondHalf.recognizer as TapGestureRecognizer).onTap!();
      expect(tapped, ['https://bluebubbles.app']);
    });

    test('creates no recognizers when onTap is null and delegates segments to custom buildText', () {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      const text = 'Go https://a.co';
      final captured = <(String, TextStyle, TapGestureRecognizer?)>[];

      final spans = buildMessageRunSpans(
        text: text,
        runs: [],
        entities: const [TextEntityMatch('url', 3, 15, null)],
        style: baseStyle,
        onTap: null,
        buildText: (segment, segStyle, recognizer) {
          captured.add((segment, segStyle, recognizer));
          return [TextSpan(text: '[$segment]', style: segStyle, recognizer: recognizer)];
        },
      ).cast<TextSpan>();

      expect(captured.length, 2);
      expect(captured[0].$1, 'Go ');
      expect(captured[0].$3, isNull);
      expect(captured[1].$1, 'https://a.co');
      expect(captured[1].$2.decoration, TextDecoration.underline);
      expect(captured[1].$3, isNull);
      expect(spans.map((s) => s.text).toList(), ['[Go ]', '[https://a.co]']);
    });
  });
}
