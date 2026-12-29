import 'dart:async';

import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/run_text_effects.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/conversation_text_field_local_controller.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/formatting_bar.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/text_effect_picker.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/handlers/emoji_autocomplete_handler.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/handlers/mention_autocomplete_handler.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/helpers/text_field_match_helper.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/ui/html_runs.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:unicode_emojis/unicode_emojis.dart';

const String _boldAttr = '__kIMTextBoldAttributeName';
const String _italicAttr = '__kIMTextItalicAttributeName';
const String _underlineAttr = '__kIMTextUnderlineAttributeName';
const String _strikeAttr = '__kIMTextStrikethroughAttributeName';
const String _effectAttr = '__kIMTextEffectAttributeName';
const String _mentionAttr = '__kIMMentionConfirmedMention';

Run _run(int start, int length, Map<String, dynamic> attrs) =>
    Run(range: [start, length], attributes: Attributes(rawAttributes: attrs));

Mentionable _mentionable({
  required String address,
  String? contactName,
}) {
  final handle = Handle(
    address: address,
    contacts: contactName == null ? null : [ContactV2(nativeContactId: address, displayName: contactName)],
  );
  return Mentionable(handle: handle);
}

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

void main() {
  late SettingsService settingsSvc;
  late FilesystemService filesystemSvc;

  setUp(() {
    setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.spellcheck.value = false;
    settingsSvc.settings.replaceEmoticonsWithEmoji.value = false;
    if (!GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    }
    filesystemSvc = FilesystemService();
    filesystemSvc.fontExistsOnDisk.value = false;
    if (!GetIt.I.isRegistered<FilesystemService>()) {
      GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);
    }
    if (!GetIt.I.isRegistered<HandleService>()) {
      GetIt.I.registerSingleton<HandleService>(HandleService());
    }
    MentionTextEditingController.richClipboard = null;
  });

  tearDown(() {
    MentionTextEditingController.richClipboard = null;
    setCapabilitiesForTesting(null);
    Get.reset();
    if (GetIt.I.isRegistered<HandleService>()) {
      GetIt.I.unregister<HandleService>();
    }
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

  group('Mentionable', () {
    test('uses first name when a contact exists, and full address when no contact exists', () {
      final withContact = _mentionable(address: '+15551234567', contactName: 'Alice Marie Smith');
      expect(withContact.displayName, 'Alice');
      expect(withContact.toString(), 'Alice');

      final withoutContact = _mentionable(address: '+15551234567');
      // Must not split formatted phone number at spaces into just "+1"
      expect(withoutContact.displayName, isNot('+1'));
      expect(withoutContact.displayName, contains('555'));
    });

    test('equality and hashCode are keyed by address', () {
      final a = _mentionable(address: 'alice@example.com', contactName: 'Alice A');
      final b = _mentionable(address: 'alice@example.com', contactName: 'Alice B');
      final c = _mentionable(address: 'bob@example.com', contactName: 'Alice A');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('MentionTextEditingController — shiftRuns, cutOut & UTF-16 safety', () {
    test('shifts runs after insertion, preserves runs before, and disambiguates prefix via anchor', () {
      final runs = [
        _run(0, 3, {_mentionAttr: 'sam@example.com'}),
      ];
      // Typing "S" before "Sam" with anchor=0 must shift the mention forward rather than editing inside it
      final shifted = MentionTextEditingController.shiftRuns('Sam', 'SSam', runs, anchor: 0);
      expect(shifted.length, 1);
      expect(shifted.single.range, [1, 3]);
      expect(shifted.single.attributes!.mention, 'sam@example.com');

      // Typing after the last run returns the exact same list reference (draft key identity invariant)
      final after = MentionTextEditingController.shiftRuns('Sam', 'Sam!', runs, anchor: 3);
      expect(identical(after, runs), isTrue);
    });

    test('editing inside a mention strips mention attribute while retaining other attributes', () {
      final mentionOnly = [_run(0, 5, {_mentionAttr: 'alice@example.com'})];
      final edited = MentionTextEditingController.shiftRuns('Alice', 'Alxice', mentionOnly, anchor: 2);
      expect(edited, isEmpty);

      final mentionWithBold = [
        _run(0, 5, {_mentionAttr: 'alice@example.com', _boldAttr: 1}),
      ];
      final editedStyled = MentionTextEditingController.shiftRuns('Alice', 'Alxice', mentionWithBold, anchor: 2);
      expect(editedStyled.length, 1);
      expect(editedStyled.single.range, [0, 6]);
      expect(editedStyled.single.attributes!.mention, isNull);
      expect(editedStyled.single.attributes!.isBold, isTrue);
    });

    test('typing inside a text effect splits the effect run around inserted text, while deletion keeps it whole', () {
      final effectRun = [_run(0, 5, {_effectAttr: 1})];
      // Insertion at cursor inside effect splits into two effect runs around the typed char
      final split = MentionTextEditingController.shiftRuns('Hello', 'HeXllo', effectRun, anchor: 2);
      expect(split.length, 2);
      expect(split[0].range, [0, 2]);
      expect(split[0].attributes!.textEffect, 1);
      expect(split[1].range, [3, 3]);
      expect(split[1].attributes!.textEffect, 1);

      // Effect + style run: inserted middle keeps only style, ends keep effect+style
      final combined = [_run(0, 5, {_effectAttr: 2, _boldAttr: 1})];
      final splitCombined = MentionTextEditingController.shiftRuns('Hello', 'HeXllo', combined, anchor: 2);
      expect(splitCombined.length, 3);
      expect(splitCombined[0].range, [0, 2]);
      expect(splitCombined[0].attributes!.textEffect, 2);
      expect(splitCombined[1].range, [2, 1]);
      expect(splitCombined[1].attributes!.textEffect, isNull);
      expect(splitCombined[1].attributes!.isBold, isTrue);
      expect(splitCombined[2].range, [3, 3]);
      expect(splitCombined[2].attributes!.textEffect, 2);

      // Deletion inside an effect keeps the run whole
      final deleted = MentionTextEditingController.shiftRuns('Hello', 'Helo', effectRun, anchor: 2);
      expect(deleted.length, 1);
      expect(deleted.single.range, [0, 4]);
      expect(deleted.single.attributes!.textEffect, 1);
    });

    test('handles UTF-16 surrogate pairs and ZWJ emoji sequences accurately during insert and delete', () {
      const grin = '😀'; // 2 UTF-16 code units
      const family = '👨‍👩‍👧‍👦'; // 11 UTF-16 code units
      expect(grin.length, 2);
      expect(family.length, 11);

      // Initial: "😀 bold" -> bold is at [3, 4]
      final boldAfterEmoji = [_run(3, 4, {_boldAttr: 1})];

      // Insert ZWJ emoji at start -> shifts bold run by +11 code units to [14, 4]
      final afterInsert = MentionTextEditingController.shiftRuns(
        '$grin bold',
        '$family$grin bold',
        boldAfterEmoji,
        anchor: 0,
      );
      expect(afterInsert.single.range, [3 + family.length, 4]);

      // Delete the leading surrogate-pair emoji -> shifts bold run by -2 code units to [1, 4]
      final afterDelete = MentionTextEditingController.shiftRuns(
        '$grin bold',
        ' bold',
        boldAfterEmoji,
        anchor: 0,
      );
      expect(afterDelete.single.range, [1, 4]);

      // Backspace across an emoji inside a bold run trims exactly 2 UTF-16 units
      final boldWithEmoji = [_run(0, 2 + grin.length + 2, {_boldAttr: 1})]; // "hi😀ok"
      final afterMidDelete = MentionTextEditingController.shiftRuns(
        'hi${grin}ok',
        'hiok',
        boldWithEmoji,
        anchor: 2,
      );
      expect(afterMidDelete.single.range, [0, 4]);
    });

    test('cutOut splits spanning runs and removes fully covered runs', () {
      final runs = [
        _run(0, 10, {_boldAttr: 1}),
        _run(12, 3, {_italicAttr: 1}),
      ];
      final cut = MentionTextEditingController.cutOut(runs, 3, 7);
      expect(cut.length, 3);
      expect(cut[0].range, [0, 3]);
      expect(cut[1].range, [7, 3]);
      expect(cut[2].range, [12, 3]);

      // Completely covering a run removes it
      final fullyCut = MentionTextEditingController.cutOut(runs, 10, 16);
      expect(fullyCut.length, 1);
      expect(fullyCut.single.range, [0, 10]);
    });
  });

  group('MentionTextEditingController — formatting styles, effects & continuation', () {
    test('collapsed cursor toggles activeStyles for subsequent typing and splits existing styled runs when toggled off', () {
      final controller = MentionTextEditingController(text: 'Hello');
      addTearDown(controller.dispose);

      controller.selection = const TextSelection.collapsed(offset: 5);
      expect(controller.hasActiveFormatting, isFalse);
      expect(controller.selectionHas(_boldAttr, 1), isFalse);

      // Toggle bold on collapsed cursor
      controller.toggleStyle(_boldAttr);
      expect(controller.activeStyles, contains(_boldAttr));
      expect(controller.hasActiveFormatting, isTrue);
      expect(controller.selectionHas(_boldAttr, 1), isTrue);

      // Setting an effect on a collapsed cursor is ignored
      controller.setEffect(1);
      expect(controller.selectionEffect, isNull);
      expect(controller.runs, isEmpty);

      // Typing " world" while bold is active styles the new text
      controller.value = const TextEditingValue(
        text: 'Hello world',
        selection: TextSelection.collapsed(offset: 11),
      );
      expect(controller.runs.length, 1);
      expect(controller.runs.single.range, [5, 6]);
      expect(controller.runs.single.attributes!.isBold, isTrue);

      // Toggling bold off and typing inside the bold run splits it cleanly
      controller.toggleStyle(_boldAttr);
      expect(controller.activeStyles, isEmpty);
      controller.selection = const TextSelection.collapsed(offset: 8); // "Hello wo|rld"
      controller.value = const TextEditingValue(
        text: 'Hello woXrld',
        selection: TextSelection.collapsed(offset: 9),
      );
      expect(controller.runs.length, 2);
      expect(controller.runs[0].range, [5, 3]); // " wo"
      expect(controller.runs[1].range, [9, 3]); // "rld"
    });

    test('selection restyling toggles on/off, merges adjacent identical runs, and never merges adjacent mentions', () {
      final controller = MentionTextEditingController(text: 'abcdef');
      addTearDown(controller.dispose);

      // Bold [0, 3) then [3, 6) -> must merge into a single [0, 6) run
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      controller.toggleStyle(_boldAttr);
      expect(controller.runs.single.range, [0, 3]);

      controller.selection = const TextSelection(baseOffset: 3, extentOffset: 6);
      controller.toggleStyle(_boldAttr);
      expect(controller.runs.length, 1);
      expect(controller.runs.single.range, [0, 6]);
      expect(controller.selectionHas(_boldAttr, 1), isTrue);

      // Selecting all and toggling bold removes it completely
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
      controller.toggleStyle(_boldAttr);
      expect(controller.runs, isEmpty);
      expect(controller.selectionHas(_boldAttr, 1), isFalse);

      // Adjacent mentions with the same address must NEVER merge in restyle
      final adjacentMentions = [
        _run(0, 3, {_mentionAttr: 'alice@example.com'}),
        _run(3, 3, {_mentionAttr: 'alice@example.com'}),
      ];
      final restyled = MentionTextEditingController.restyle(adjacentMentions, 6, 0, 6, _boldAttr, 1);
      expect(restyled.length, 2);
      expect(restyled[0].range, [0, 3]);
      expect(restyled[1].range, [3, 3]);
      expect(restyled[0].attributes!.isBold, isFalse);
      expect(restyled[1].attributes!.isBold, isFalse);
    });

    test('effects and styles are mutually exclusive: effect clears styles on range, style clears touched effects whole', () {
      final controller = MentionTextEditingController(text: 'hello world');
      addTearDown(controller.dispose);

      // Bold "hello world"
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 11);
      controller.toggleStyle(_boldAttr);
      expect(controller.runs.single.attributes!.isBold, isTrue);

      // Apply effect 1 ("big") to "hello" [0, 5) -> clears bold on [0, 5), leaves bold on [5, 11)
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      controller.setEffect(1);
      expect(controller.selectionEffect, 1);
      expect(controller.runs.length, 2);
      expect(controller.runs[0].range, [0, 5]);
      expect(controller.runs[0].attributes!.textEffect, 1);
      expect(controller.runs[0].attributes!.isBold, isFalse);
      expect(controller.runs[1].range, [5, 6]);
      expect(controller.runs[1].attributes!.isBold, isTrue);

      // Applying italic to just [2, 4) inside the [0, 5) effect clears the ENTIRE [0, 5) effect!
      controller.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
      controller.toggleStyle(_italicAttr);
      expect(controller.runs.any((r) => r.attributes?.textEffect != null), isFalse);
      final italicRun = controller.runs.firstWhere((r) => r.attributes!.isItalic);
      expect(italicRun.range, [2, 2]);
    });

    test('allowFormatting gate blocks edits and sendableRuns keeps only mentions', () {
      var allowed = true;
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');
      final controller = MentionTextEditingController(text: 'hi Alice bold', mentionables: [alice])
        ..formattingAllowed = () => allowed;
      addTearDown(controller.dispose);

      controller.setTextAndRuns('hi Alice bold', [
        _run(3, 5, {_mentionAttr: 'alice@example.com'}),
        _run(9, 4, {_boldAttr: 1}),
      ]);

      expect(controller.sendableRuns.length, 2);

      // Disallow formatting (e.g., Private API disabled or SMS chat)
      allowed = false;
      expect(controller.allowFormatting, isFalse);

      // Toggle style & setEffect are no-ops
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
      controller.toggleStyle(_italicAttr);
      controller.setEffect(1);
      expect(controller.runs.length, 2);

      // sendableRuns strips bold and retains only the mention
      final sendable = controller.sendableRuns;
      expect(sendable.length, 1);
      expect(sendable.single.range, [3, 5]);
      expect(sendable.single.attributes!.mention, 'alice@example.com');
      expect(sendable.single.attributes!.isBold, isFalse);
    });

    test('clear() empties text, runs, and activeStyles', () {
      final controller = MentionTextEditingController(text: 'styled');
      addTearDown(controller.dispose);

      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
      controller.toggleStyle(_boldAttr);
      expect(controller.runs, isNotEmpty);
      expect(controller.activeStyles, isNotEmpty);

      controller.clear();
      expect(controller.text, isEmpty);
      expect(controller.runs, isEmpty);
      expect(controller.activeStyles, isEmpty);
      expect(controller.hasActiveFormatting, isFalse);
    });

    test('attributedRuns covers entire string with contiguous messagePart 0 runs', () {
      expect(MentionTextEditingController.attributedRuns('plain', const []), isEmpty);

      final runs = [
        _run(3, 4, {_boldAttr: 1}),
        _run(10, 2, {_italicAttr: 1}),
      ];
      final full = MentionTextEditingController.attributedRuns('hi bold a it!', runs);
      expect(full.length, 5);
      expect(full.map((r) => r.range).toList(), [
        [0, 3],
        [3, 4],
        [7, 3],
        [10, 2],
        [12, 1],
      ]);
      expect(full.every((r) => r.attributes?.messagePart == 0), isTrue);
      expect(full[1].attributes!.isBold, isTrue);
      expect(full[3].attributes!.isItalic, isTrue);
    });
  });

  group('MentionTextEditingController — mentions lifecycle & legacy draft parsing', () {
    test('addMention replaces @query, adds trailing space only when needed, and cuts overlapping style runs', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');
      final controller = MentionTextEditingController(text: 'Hey @al', mentionables: [alice]);
      addTearDown(controller.dispose);

      // Invalid cursor returns false
      controller.selection = const TextSelection.collapsed(offset: -1);
      expect(controller.addMention(alice), isFalse);

      // Cursor after space returns false (start == cursor)
      controller.selection = const TextSelection.collapsed(offset: 4);
      expect(controller.addMention(alice), isFalse);

      // Cursor at end of "@al" inserts "Alice " and positions cursor after space
      controller.selection = const TextSelection.collapsed(offset: 7);
      expect(controller.addMention(alice), isTrue);
      expect(controller.text, 'Hey Alice ');
      expect(controller.selection, const TextSelection.collapsed(offset: 10));
      expect(controller.mentionRuns.length, 1);
      expect(controller.mentionRuns.single.range, [4, 5]);
      expect(controller.mentionableFor(controller.mentionRuns.single), alice);

      // When a space already follows the token, do not insert a duplicate space
      controller.setTextAndRuns('Hey @al there', [_run(0, 13, {_boldAttr: 1})]);
      controller.selection = const TextSelection.collapsed(offset: 7);
      expect(controller.addMention(alice), isTrue);
      expect(controller.text, 'Hey Alice there');
      expect(controller.selection, const TextSelection.collapsed(offset: 9));
      // Runs must remain sorted and non-overlapping
      for (var i = 0; i + 1 < controller.runs.length; i++) {
        expect(controller.runs[i].range[0] + controller.runs[i].range[1], lessThanOrEqualTo(controller.runs[i + 1].range[0]));
      }
      final mention = controller.mentionRuns.single;
      expect(mention.range, [4, 5]);
    });

    test('removeMention and renameMention preserve surrounding runs and shift offsets', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');
      final controller = MentionTextEditingController(mentionables: [alice]);
      addTearDown(controller.dispose);

      controller.setTextAndRuns('Hi Alice bold', [
        _run(3, 5, {_mentionAttr: 'alice@example.com'}),
        _run(9, 4, {_boldAttr: 1}),
      ]);

      // Rename mention to a longer name -> shifts trailing bold run right
      controller.renameMention(controller.mentionRuns.single, 'Alexander');
      expect(controller.text, 'Hi Alexander bold');
      expect(controller.mentionRuns.single.range, [3, 9]);
      final boldRun = controller.runs.firstWhere((r) => r.attributes!.isBold);
      expect(boldRun.range, [13, 4]);

      // Remove mention leaves plain text and preserves trailing bold run
      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.removeMention(controller.mentionRuns.single);
      expect(controller.text, 'Hi Alexander bold');
      expect(controller.mentionRuns, isEmpty);
      expect(controller.runs.single.range, [13, 4]);
      expect(notifications, 1);
    });

    test('setTextAndRuns filters out-of-bounds runs and sorts unsorted runs; copyFrom duplicates state', () {
      final src = MentionTextEditingController();
      final dst = MentionTextEditingController();
      addTearDown(src.dispose);
      addTearDown(dst.dispose);

      src.setTextAndRuns('Hello world', [
        _run(6, 5, {_italicAttr: 1}),
        _run(0, 5, {_boldAttr: 1}),
        _run(-1, 2, {_underlineAttr: 1}), // out-of-bounds negative start
        _run(8, 10, {_strikeAttr: 1}), // out-of-bounds end
      ]);

      expect(src.runs.length, 2);
      expect(src.runs[0].range, [0, 5]);
      expect(src.runs[1].range, [6, 5]);
      expect(src.selection, const TextSelection.collapsed(offset: 11));

      dst.copyFrom(src);
      expect(dst.text, 'Hello world');
      expect(dst.runs.map((r) => r.range).toList(), [
        [0, 5],
        [6, 5],
      ]);
    });

    test('parseLegacyDraft converts U+FFFC index escapes with emojis and ignores out-of-range indices', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');
      final bob = _mentionable(address: 'bob@example.com', contactName: 'Bob Jones');
      const sep = objectReplacementChar;

      final (text, runs) = MentionTextEditingController.parseLegacyDraft(
        '👋 ${sep}0$sep and ${sep}1$sep plus ${sep}99$sep!',
        [alice, bob],
      );

      expect(text, '👋 Alice and Bob plus !');
      expect(runs.length, 2);
      // '👋 ' is 3 UTF-16 code units (2 + 1)
      expect(runs[0].range, [3, 5]);
      expect(runs[0].attributes!.mention, 'alice@example.com');
      expect(text.substring(runs[0].range[0], runs[0].range[0] + runs[0].range[1]), 'Alice');
      expect(runs[1].range, [13, 3]);
      expect(runs[1].attributes!.mention, 'bob@example.com');
      expect(text.substring(runs[1].range[0], runs[1].range[0] + runs[1].range[1]), 'Bob');
    });
  });

  group('MentionTextEditingController — rich clipboard copy/paste & HTML runs', () {
    test('copiedRuns drops partial mentions while preserving whole mentions and styles', () {
      final runs = [
        _run(0, 5, {_mentionAttr: 'alice@example.com'}),
        _run(6, 4, {_boldAttr: 1}),
      ];

      // Partial slice over mention ("lic" + "e bold"): mention stripped, bold shifted relative to start=1
      final partial = MentionTextEditingController.copiedRuns(runs, 1, 10);
      expect(partial.length, 1);
      expect(partial.single.range, [5, 4]);
      expect(partial.single.attributes!.isBold, isTrue);

      // Full slice covering the entire mention preserves mention attribute
      final whole = MentionTextEditingController.copiedRuns(runs, 0, 10);
      expect(whole.length, 2);
      expect(whole[0].range, [0, 5]);
      expect(whole[0].attributes!.mention, 'alice@example.com');
      expect(whole[1].range, [6, 4]);
      expect(whole[1].attributes!.isBold, isTrue);
    });

    test('rememberPartCopy offsets runs by subject and skips parts with inline attachments', () {
      final withSubject = MessagePart(
        part: 0,
        subject: 'Subj',
        text: 'hello bold',
        runs: [_run(6, 4, {_boldAttr: 1})],
      );
      // fullText is "Subj\nhello bold", so "bold" is at [11, 15)
      MentionTextEditingController.rememberPartCopy(withSubject, start: 5, end: 15);
      final clip = MentionTextEditingController.richClipboard;
      expect(clip, isNotNull);
      expect(clip!.text, 'hello bold');
      expect(clip.runs.single.range, [6, 4]);
      expect(clip.runs.single.attributes!.isBold, isTrue);

      // Part containing U+FFFC inline attachment is skipped and leaves previous clipboard untouched
      final withInline = MessagePart(
        part: 0,
        text: 'hi ${objectReplacementChar}there',
        runs: [_run(0, 2, {_italicAttr: 1})],
      );
      MentionTextEditingController.rememberPartCopy(withInline);
      expect(MentionTextEditingController.richClipboard!.text, 'hello bold');
    });

    test('pasteText restores internal rich clipboard (filtering unknown mentions), supports plain paste, and applies HTML runs', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice');
      final bob = _mentionable(address: 'bob@example.com', contactName: 'Bob');

      // Source composer copies "Alice bold Bob"
      final src = MentionTextEditingController(mentionables: [alice, bob]);
      addTearDown(src.dispose);
      src.setTextAndRuns('Alice bold Bob', [
        _run(0, 5, {_mentionAttr: 'alice@example.com'}),
        _run(6, 4, {_boldAttr: 1}),
        _run(11, 3, {_mentionAttr: 'bob@example.com'}),
      ]);
      src.selection = const TextSelection(baseOffset: 0, extentOffset: 14);
      src.rememberSelection();

      // Target composer only has Alice (not Bob) -> Alice mention survives, Bob mention is dropped
      final dst = MentionTextEditingController(text: 'Say: ', mentionables: [alice]);
      addTearDown(dst.dispose);
      dst.selection = const TextSelection.collapsed(offset: 5);
      dst.pasteText('Alice bold Bob');
      expect(dst.text, 'Say: Alice bold Bob');
      expect(dst.selection, const TextSelection.collapsed(offset: 19));
      expect(dst.mentionRuns.length, 1);
      expect(dst.mentionRuns.single.attributes!.mention, 'alice@example.com');
      expect(dst.mentionRuns.single.range, [5, 5]);
      expect(dst.runs.firstWhere((r) => r.attributes!.isBold).range, [11, 4]);

      // Plain paste (Ctrl+Shift+V) inside a bold run drops formatting rather than inheriting it
      dst.setTextAndRuns('AABB', [_run(0, 4, {_boldAttr: 1})]);
      dst.selection = const TextSelection.collapsed(offset: 2);
      dst.pasteText('Alice bold Bob', plain: true);
      expect(dst.text, 'AAAlice bold BobBB');
      expect(dst.runs.length, 2);
      expect(dst.runs[0].range, [0, 2]);
      expect(dst.runs[1].range, [16, 2]);

      // Pasting with external HTML runs applies bold/italic/underline/strikethrough
      final parsed = htmlRuns(
        '<!--StartFragment--><b style="font-weight:normal">plain <strong>bold</strong> '
        '<span style="font-style:italic;text-decoration:underline line-through">fancy 😀</span></b><!--EndFragment-->',
        'plain bold fancy 😀',
      );
      dst.setTextAndRuns('', const []);
      dst.selection = const TextSelection.collapsed(offset: 0);
      dst.pasteText('plain bold fancy 😀', htmlRuns: parsed);
      expect(dst.runs.length, 2);
      expect(dst.runs[0].range, [6, 4]);
      expect(dst.runs[0].attributes!.isBold, isTrue);
      expect(dst.runs[1].range, [11, 8]); // "fancy 😀" = 6 + 2 = 8 UTF-16 units
      expect(dst.runs[1].attributes!.isItalic, isTrue);
      expect(dst.runs[1].attributes!.isUnderlined, isTrue);
      expect(dst.runs[1].attributes!.isStrikethrough, isTrue);
    });
  });

  group('SpellCheckTextEditingController — emoji shortcodes, emoticons & spans', () {
    test('replaces :shortcode: with emoji and shifts subsequent runs in MentionTextEditingController', () {
      final controller = MentionTextEditingController(text: 'hi :smile bold');
      addTearDown(controller.dispose);

      // Bold on "bold" [10, 4]
      controller.setTextAndRuns('hi :smile bold', [_run(10, 4, {_boldAttr: 1})]);
      // User types closing ":" at offset 9 -> "hi :smile: bold" -> shortcode replaced by 😄 (length 2)
      controller.selection = const TextSelection.collapsed(offset: 9);
      controller.value = const TextEditingValue(
        text: 'hi :smile: bold',
        selection: TextSelection.collapsed(offset: 10),
      );

      expect(controller.text, 'hi 😄 bold');
      expect(controller.selection, const TextSelection.collapsed(offset: 5));
      // Bold run must have shifted from [10, 4] (+1 for ':', -5 for ':smile:' -> '😄') to [6, 4] covering "bold"
      expect(controller.runs.single.range, [6, 4]);
      expect(
        controller.text.substring(
          controller.runs.single.range[0],
          controller.runs.single.range[0] + controller.runs.single.range[1],
        ),
        'bold',
      );
    });

    test('emoticon replacement only runs when replaceEmoticonsWithEmoji setting is enabled', () {
      final controller = SpellCheckTextEditingController();
      addTearDown(controller.dispose);

      settingsSvc.settings.replaceEmoticonsWithEmoji.value = false;
      controller.value = const TextEditingValue(
        text: 'hi :) ',
        selection: TextSelection.collapsed(offset: 6),
      );
      expect(controller.text, 'hi :) ');

      settingsSvc.settings.replaceEmoticonsWithEmoji.value = true;
      controller.value = const TextEditingValue(
        text: 'yo :) ',
        selection: TextSelection.collapsed(offset: 6),
      );
      expect(controller.text, isNot(contains(':)')));
    });

    test('buildAppleEmojiTextSpans respects fontExistsOnDisk flag', () {
      final controller = SpellCheckTextEditingController();
      addTearDown(controller.dispose);

      filesystemSvc.fontExistsOnDisk.value = false;
      final plainSpans = controller.buildAppleEmojiTextSpans(text: 'hi 😀!', style: const TextStyle(fontSize: 14));
      expect(plainSpans.length, 1);
      expect((plainSpans.single as TextSpan).text, 'hi 😀!');

      filesystemSvc.fontExistsOnDisk.value = true;
      final splitSpans = controller.buildAppleEmojiTextSpans(text: 'hi 😀!', style: const TextStyle(fontSize: 14));
      expect(splitSpans.length, 3);
      expect((splitSpans[0] as TextSpan).text, 'hi ');
      expect((splitSpans[1] as TextSpan).text, '😀');
      expect((splitSpans[1] as TextSpan).style?.fontFamily, 'Apple Color Emoji');
      expect((splitSpans[2] as TextSpan).text, '!');
    });
  });

  group('TextFieldMatchHelper, Autocomplete Handlers & LocalController', () {
    Chat makeChat({required bool isGroup}) => Chat(
          guid: isGroup ? 'iMessage;+;group123' : 'iMessage;-;+15551234567',
          style: isGroup ? 43 : 45,
          participants: [
            Handle(
              address: 'alice@example.com',
              contacts: [ContactV2(nativeContactId: '1', displayName: 'Alice Smith')],
            ),
            Handle(
              address: 'bob@example.com',
              contacts: [ContactV2(nativeContactId: '2', displayName: 'Bob Jones')],
            ),
          ],
        );

    test('processEmojiMatches suggests partial :shortcode before cursor and clears on closed or missing colon', () {
      final cvc = ConversationViewController(makeChat(isGroup: false));
      addTearDown(() {
        cvc.textController.dispose();
        cvc.subjectTextController.dispose();
        cvc.focusNode.dispose();
        cvc.subjectFocusNode.dispose();
        cvc.emojiScrollController.dispose();
        cvc.scrollController.dispose();
      });

      cvc.textController.value = const TextEditingValue(
        text: 'hello :smi',
        selection: TextSelection.collapsed(offset: 10),
      );
      TextFieldMatchHelper.processEmojiMatches(cvc, cvc.textController, false);
      expect(cvc.emojiMatches, isNotEmpty);
      expect(cvc.emojiMatches.any((e) => e.shortName.contains('smi')), isTrue);

      // Text without colon clears matches
      cvc.textController.value = const TextEditingValue(
        text: 'hello world',
        selection: TextSelection.collapsed(offset: 11),
      );
      TextFieldMatchHelper.processEmojiMatches(cvc, cvc.textController, false);
      expect(cvc.emojiMatches, isEmpty);
    });

    test('processMentionMatches matches @query, suppresses in subject, and offers bare-name only in group chats outside existing mentions', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');

      final groupCvc = ConversationViewController(makeChat(isGroup: true));
      groupCvc.textController.mentionables = groupCvc.mentionables;

      final dmCvc = ConversationViewController(makeChat(isGroup: false));
      dmCvc.textController.mentionables = dmCvc.mentionables;

      addTearDown(() {
        for (final c in [groupCvc, dmCvc]) {
          c.textController.dispose();
          c.subjectTextController.dispose();
          c.focusNode.dispose();
          c.subjectFocusNode.dispose();
          c.emojiScrollController.dispose();
          c.scrollController.dispose();
        }
      });

      // "@" lists all mentionables
      groupCvc.textController.value = const TextEditingValue(
        text: 'hi @',
        selection: TextSelection.collapsed(offset: 4),
      );
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches.length, 2);

      // Subject line suppresses mentions
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, true);
      expect(groupCvc.mentionMatches, isEmpty);

      // Bare 3+ letter name triggers suggestion in group chat...
      groupCvc.textController.value = const TextEditingValue(
        text: 'hey Ali',
        selection: TextSelection.collapsed(offset: 7),
      );
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches, [alice]);

      // ...but NOT in a 1:1 DM chat
      dmCvc.textController.value = const TextEditingValue(
        text: 'hey Ali',
        selection: TextSelection.collapsed(offset: 7),
      );
      TextFieldMatchHelper.processMentionMatches(dmCvc, dmCvc.textController, false);
      expect(dmCvc.mentionMatches, isEmpty);

      // ...and NOT when cursor is at the end of an already-confirmed mention
      groupCvc.textController.setTextAndRuns('hey Alice', [_run(4, 5, {_mentionAttr: 'alice@example.com'})]);
      groupCvc.textController.selection = const TextSelection.collapsed(offset: 9);
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches, isEmpty);
    });

    test('MentionAutocompleteHandler handles Escape, Tab insertion, and lets Enter pass through on bare-name suggestions', () {
      final alice = _mentionable(address: 'alice@example.com', contactName: 'Alice Smith');
      final bob = _mentionable(address: 'bob@example.com', contactName: 'Bob Jones');
      final cvc = ConversationViewController(makeChat(isGroup: true));
      cvc.textController.mentionables = cvc.mentionables;
      addTearDown(() {
        cvc.textController.dispose();
        cvc.subjectTextController.dispose();
        cvc.focusNode.dispose();
        cvc.subjectFocusNode.dispose();
        cvc.emojiScrollController.dispose();
        cvc.scrollController.dispose();
      });

      final handler = MentionAutocompleteHandler(controller: cvc, textField: cvc.textController);

      // Bare name suggestion ("Ali" without "@"): Enter must NOT hijack send (returns false)
      cvc.textController.value = const TextEditingValue(
        text: 'hey Ali',
        selection: TextSelection.collapsed(offset: 7),
      );
      cvc.mentionMatches.value = [alice];
      cvc.mentionSelectedIndex.value = 0;

      final enterHandled = handler.handleKeyEvent(
        logicalKey: LogicalKeyboardKey.enter,
        isEscapeKey: false,
        isTabOrEnter: true,
        isDownArrow: false,
        isUpArrow: false,
        maxShown: 5,
        upMovementIndex: 1,
        downMovementIndex: 3,
      );
      expect(enterHandled, isFalse);

      // Tab inserts the bare-name mention and clears matches
      final tabHandled = handler.handleKeyEvent(
        logicalKey: LogicalKeyboardKey.tab,
        isEscapeKey: false,
        isTabOrEnter: true,
        isDownArrow: false,
        isUpArrow: false,
        maxShown: 5,
        upMovementIndex: 1,
        downMovementIndex: 3,
      );
      expect(tabHandled, isTrue);
      expect(cvc.textController.text, 'hey Alice ');
      expect(cvc.mentionMatches, isEmpty);

      // Escape clears active matches
      cvc.mentionMatches.value = [alice, bob];
      final escHandled = handler.handleKeyEvent(
        logicalKey: LogicalKeyboardKey.escape,
        isEscapeKey: true,
        isTabOrEnter: false,
        isDownArrow: false,
        isUpArrow: false,
        maxShown: 5,
        upMovementIndex: 1,
        downMovementIndex: 3,
      );
      expect(escHandled, isTrue);
      expect(cvc.mentionMatches, isEmpty);
    });

    test('EmojiAutocompleteHandler inserts selected emoji on Tab and clears on Escape', () {
      final cvc = ConversationViewController(makeChat(isGroup: false));
      addTearDown(() {
        cvc.textController.dispose();
        cvc.subjectTextController.dispose();
        cvc.focusNode.dispose();
        cvc.subjectFocusNode.dispose();
        cvc.emojiScrollController.dispose();
        cvc.scrollController.dispose();
      });

      final handler = EmojiAutocompleteHandler(controller: cvc, textField: cvc.textController);
      final grin = UnicodeEmojis.allEmojis.firstWhere((e) => e.emoji == '😀');

      cvc.textController.value = const TextEditingValue(
        text: 'yo :gri',
        selection: TextSelection.collapsed(offset: 7),
      );
      cvc.emojiMatches.value = [grin];
      cvc.emojiSelectedIndex.value = 0;

      final handled = handler.handleKeyEvent(
        logicalKey: LogicalKeyboardKey.tab,
        isEscapeKey: false,
        isTabOrEnter: true,
        isDownArrow: false,
        isUpArrow: false,
        maxShown: 5,
        upMovementIndex: 1,
        downMovementIndex: 3,
      );
      expect(handled, isTrue);
      expect(cvc.textController.text, 'yo 😀 ');
      expect(cvc.textController.selection, const TextSelection.collapsed(offset: 6));
      expect(cvc.emojiMatches, isEmpty);

      // Escape clears matches
      cvc.emojiMatches.value = [grin];
      expect(
        handler.handleKeyEvent(
          logicalKey: LogicalKeyboardKey.escape,
          isEscapeKey: true,
          isTabOrEnter: false,
          isDownArrow: false,
          isUpArrow: false,
          maxShown: 5,
          upMovementIndex: 1,
          downMovementIndex: 3,
        ),
        isTrue,
      );
      expect(cvc.emojiMatches, isEmpty);
    });

    test('ConversationTextFieldLocalController cancels active debounce timers on close', () {
      final local = ConversationTextFieldLocalController();
      var fired = false;
      local.debounceTyping = Timer(const Duration(seconds: 30), () => fired = true);
      local.debounceDraftSave = Timer(const Duration(seconds: 30), () => fired = true);

      local.onClose();
      expect(local.debounceTyping!.isActive, isFalse);
      expect(local.debounceDraftSave!.isActive, isFalse);
      expect(fired, isFalse);
    });
  });

  group('Widget tests — MentionTextEditingController.buildTextSpan & FormattingBar', () {
    testWidgets('buildTextSpan styles bold/italic/underline/strike, inverts selected mention color, and hides supported effect text', (tester) async {
      final theme = _testTheme();
      final controller = MentionTextEditingController();
      addTearDown(controller.dispose);

      // Text: "Alice bold big"
      //        01234 6789 11..14
      controller.setTextAndRuns('Alice bold big', [
        _run(0, 5, {_mentionAttr: 'alice@example.com'}),
        _run(6, 4, {_boldAttr: 1, _italicAttr: 1, _underlineAttr: 1, _strikeAttr: 1}),
        _run(11, 3, {_effectAttr: 5}), // supported effect ('big') -> transparent in field (drawn by overlay)
      ]);
      // Select middle of mention: "lic" [1, 4)
      controller.selection = const TextSelection(baseOffset: 1, extentOffset: 4);

      late TextSpan built;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                built = controller.buildTextSpan(
                  context: context,
                  style: const TextStyle(fontSize: 16, color: Colors.black),
                  withComposing: false,
                );
                return TextField(controller: controller);
              },
            ),
          ),
        ),
      );

      final leaves = <TextSpan>[];
      void collect(InlineSpan span) {
        if (span is TextSpan) {
          if (span.text != null && span.text!.isNotEmpty) leaves.add(span);
          span.children?.forEach(collect);
        }
      }
      collect(built);

      // Mention is split into 3 pieces: "A" (primary), "lic" (onPrimary), "e" (primary)
      final pieceA = leaves.firstWhere((s) => s.text == 'A');
      final pieceLic = leaves.firstWhere((s) => s.text == 'lic');
      final pieceE = leaves.firstWhere((s) => s.text == 'e');
      expect(pieceA.style?.color, theme.colorScheme.primary);
      expect(pieceA.style?.fontWeight, FontWeight.bold);
      expect(pieceLic.style?.color, theme.colorScheme.onPrimary);
      expect(pieceE.style?.color, theme.colorScheme.primary);

      // Styled run "bold" has bold, italic, and combined underline+lineThrough
      final boldLeaf = leaves.firstWhere((s) => s.text == 'bold');
      expect(boldLeaf.style?.fontWeight, FontWeight.bold);
      expect(boldLeaf.style?.fontStyle, FontStyle.italic);
      expect(
        boldLeaf.style?.decoration,
        TextDecoration.combine([TextDecoration.underline, TextDecoration.lineThrough]),
      );

      // Supported text effect "big" (id=5) renders transparent in TextField span
      expect(RunTextEffects.supports(5), isTrue);
      final effectLeaf = leaves.firstWhere((s) => s.text == 'big');
      expect(effectLeaf.style?.color, Colors.transparent);
    });

    testWidgets('FormattingBar toggles visibility, applies B/I/U/S styles on tap, and displays selected effect label', (tester) async {
      final chat = Chat(guid: 'iMessage;-;+15551234567', style: 45);
      final cvc = ConversationViewController(chat);
      final focusNode = FocusNode();
      final controller = MentionTextEditingController(text: 'Hello world', focusNode: focusNode)
        ..formattingAllowed = () => true;
      addTearDown(() {
        controller.dispose();
        focusNode.dispose();
        cvc.textController.dispose();
        cvc.subjectTextController.dispose();
        cvc.focusNode.dispose();
        cvc.subjectFocusNode.dispose();
        cvc.emojiScrollController.dispose();
        cvc.scrollController.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(),
          home: Scaffold(
            body: Column(
              children: [
                FormattingBar(controller: controller, focusNode: focusNode, conversation: cvc),
                TextField(controller: controller, focusNode: focusNode),
              ],
            ),
          ),
        ),
      );

      // Collapsed cursor with no active formatting -> bar is hidden
      expect(find.text('B'), findsNothing);
      expect(find.text('Effects'), findsNothing);

      // Selecting text reveals B, I, U, S, and Effects buttons
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      await tester.pump();

      expect(find.text('B'), findsOneWidget);
      expect(find.text('I'), findsOneWidget);
      expect(find.text('U'), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
      expect(find.text('Effects'), findsOneWidget);

      // Tapping B applies bold to [0, 5)
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(controller.runs.single.range, [0, 5]);
      expect(controller.runs.single.attributes!.isBold, isTrue);

      // Applying effect 5 ('big') updates the Effects button label to 'Big'
      controller.setEffect(5);
      await tester.pump();
      expect(find.text('Big'), findsOneWidget);

      // Collapsing cursor hides the Effects button while keeping style buttons visible (hasActiveFormatting == true)
      controller.selection = const TextSelection.collapsed(offset: 5);
      await tester.pump();
      expect(find.text('B'), findsOneWidget);
      expect(find.text('Big'), findsNothing);
      expect(find.text('Effects'), findsNothing);

      // Disallowing formatting hides the entire bar immediately
      controller.formattingAllowed = () => false;
      controller.toggleStyle(_italicAttr); // no-op
      // Trigger rebuild via selection move
      controller.selection = const TextSelection.collapsed(offset: 2);
      await tester.pump();
      expect(find.text('B'), findsNothing);
    });

    testWidgets('TextFormattingPanel and TextEffectGrid toggle styles and effects and dispose animation cleanly', (tester) async {
      final controller = MentionTextEditingController(text: 'Animate me')..formattingAllowed = () => true;
      addTearDown(controller.dispose);

      // Collapsed selection: effect tiles are disabled
      controller.selection = const TextSelection.collapsed(offset: 4);

      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: TextFormattingPanel(controller: controller, height: 320),
            ),
          ),
        ),
      );
      await tester.pump();

      final bigTile = find.text('Big', findRichText: true);
      expect(bigTile, findsOneWidget);

      // Tapping an effect tile while collapsed does nothing
      await tester.tap(bigTile);
      await tester.pump();
      expect(controller.runs, isEmpty);

      // Selecting text enables effect tiles; tapping "Big" applies effect 5, tapping again removes it
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
      await tester.pump();

      await tester.tap(bigTile);
      await tester.pump();
      expect(controller.selectionEffect, 5);
      expect(controller.runs.single.range, [0, 7]);

      await tester.tap(bigTile);
      await tester.pump();
      expect(controller.selectionEffect, isNull);
      expect(controller.runs, isEmpty);

      // Unmount cleanly without leaking Ticker / AnimationController
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
