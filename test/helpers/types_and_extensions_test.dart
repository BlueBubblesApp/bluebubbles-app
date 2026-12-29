import 'dart:convert';

import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/types/classes/chat_service_type.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/types/extensions/extensions.dart';
import 'package:bluebubbles/helpers/types/helpers/image_type_helpers.dart';
import 'package:bluebubbles/helpers/types/helpers/misc_helpers.dart';
import 'package:bluebubbles/helpers/types/helpers/string_helpers.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

Uint8List _heifBytes(String brand) {
  final header = <int>[
    0x00, 0x00, 0x00, 0x18, // box size
    ...ascii.encode('ftyp'),
    ...ascii.encode(brand),
    0x00, 0x00, 0x00, 0x00,
  ];
  return Uint8List.fromList(header);
}

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    if (!GetIt.I.isRegistered<SettingsService>()) {
      final svc = SettingsService()..settings = Settings();
      svc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(svc);
    }
  });

  tearDown(() async {
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('ChatServiceType', () {
    test('fromGuid parses iMessage, SMS, RCS, case variations, and group/DM separators', () {
      expect(ChatServiceType.fromGuid('iMessage;-;+12345678901'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid('iMessage;+;chat123456'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid('SMS;-;+12345678901'), ChatServiceType.sms);
      expect(ChatServiceType.fromGuid('SMS;+;chat123456'), ChatServiceType.sms);
      expect(ChatServiceType.fromGuid('RCS;-;+12345678901'), ChatServiceType.rcs);
      expect(ChatServiceType.fromGuid('RCS;+;chat999'), ChatServiceType.rcs);

      // Case insensitivity
      expect(ChatServiceType.fromGuid('sms;-;+15551234567'), ChatServiceType.sms);
      expect(ChatServiceType.fromGuid('rcs;+;chat1'), ChatServiceType.rcs);
      expect(ChatServiceType.fromGuid('IMESSAGE;-;alice@icloud.com'), ChatServiceType.iMessage);

      // "any", unknown prefixes, bare group GUIDs, and empty string default to iMessage
      expect(ChatServiceType.fromGuid('any;-;+12345678901'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid('any;+;chat000'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid('Signal;-;+12345678901'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid('chat1a2b3c4d5e'), ChatServiceType.iMessage);
      expect(ChatServiceType.fromGuid(''), ChatServiceType.iMessage);
    });

    test('metadata getters (label, method, isVisible, isIMessageService) match service contracts', () {
      expect(ChatServiceType.iMessage.label, 'iMessage');
      expect(ChatServiceType.iMessage.method, 'iMessage');
      expect(ChatServiceType.iMessage.isVisible, isTrue);
      expect(ChatServiceType.iMessage.isIMessageService, isTrue);

      expect(ChatServiceType.sms.label, 'SMS');
      expect(ChatServiceType.sms.method, 'SMS');
      expect(ChatServiceType.sms.isVisible, isTrue);
      expect(ChatServiceType.sms.isIMessageService, isFalse);

      expect(ChatServiceType.rcs.label, 'RCS');
      expect(ChatServiceType.rcs.method, 'RCS');
      expect(ChatServiceType.rcs.isVisible, isFalse);
      expect(ChatServiceType.rcs.isIMessageService, isFalse);
    });
  });

  group('ImageTypeHelpers', () {
    test('detects JPEG and PNG by exact magic bytes and rejects truncated headers', () {
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      expect(imageTypeOf(jpeg), (mimeType: 'image/jpeg', uti: 'public.jpeg', extension: 'jpg'));
      expect(isHeif(jpeg), isFalse);

      // Exact minimum 3 bytes for JPEG
      expect(imageTypeOf(Uint8List.fromList([0xFF, 0xD8, 0xFF]))?.mimeType, 'image/jpeg');
      // Truncated 2-byte JPEG
      expect(imageTypeOf(Uint8List.fromList([0xFF, 0xD8])), isNull);

      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]);
      expect(imageTypeOf(png), (mimeType: 'image/png', uti: 'public.png', extension: 'png'));
      expect(isHeif(png), isFalse);

      // Truncated 7-byte PNG
      expect(imageTypeOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A])), isNull);
    });

    test('detects all 6 HEIF brands and rejects non-HEIF ftyp boxes and truncated buffers', () {
      for (final brand in ['heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1']) {
        final bytes = _heifBytes(brand);
        expect(
          imageTypeOf(bytes),
          (mimeType: 'image/heic', uti: 'public.heic', extension: 'heic'),
          reason: 'Expected HEIC detection for brand $brand',
        );
        expect(isHeif(bytes), isTrue, reason: 'Expected isHeif=true for brand $brand');
      }

      // Non-HEIF ISO BMFF brands (MP4, QuickTime, AVIF) must not be misidentified as HEIC
      for (final brand in ['isom', 'mp42', 'qt  ', 'avif']) {
        final bytes = _heifBytes(brand);
        expect(imageTypeOf(bytes), isNull);
        expect(isHeif(bytes), isFalse);
      }

      // Truncated 11-byte ftyp buffer
      final truncatedHeic = Uint8List.fromList([0, 0, 0, 12, ...ascii.encode('ftyp'), ...ascii.encode('hei')]);
      expect(imageTypeOf(truncatedHeic), isNull);
      expect(isHeif(truncatedHeic), isFalse);
    });

    test('returns null for GIF, WebP, TIFF, ICO, and empty/short buffers', () {
      final gif = Uint8List.fromList(ascii.encode('GIF89a\x01\x00\x01\x00'));
      final webp = Uint8List.fromList([...ascii.encode('RIFF'), 0, 0, 0, 0, ...ascii.encode('WEBP')]);
      final tiffLe = Uint8List.fromList([0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00]);
      final tiffBe = Uint8List.fromList([0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08]);
      final ico = Uint8List.fromList([0x00, 0x00, 0x01, 0x00, 0x01, 0x00]);

      for (final buf in [gif, webp, tiffLe, tiffBe, ico, Uint8List(0), Uint8List.fromList([0xFF])]) {
        expect(imageTypeOf(buf), isNull);
        expect(isHeif(buf), isFalse);
      }
    });
  });

  group('misc_helpers', () {
    test('isNullOrEmpty handles null, whitespace strings, collections, and non-empty values', () {
      expect(isNullOrEmpty(null), isTrue);
      expect(isNullOrEmpty(''), isTrue);
      expect(isNullOrEmpty('   \t\n  '), isTrue);
      expect(isNullOrEmpty(<int>[]), isTrue);
      expect(isNullOrEmpty(<String, dynamic>{}), isTrue);

      expect(isNullOrEmpty('a'), isFalse);
      expect(isNullOrEmpty('  a  '), isFalse);
      expect(isNullOrEmpty([1]), isFalse);
      expect(isNullOrEmpty({'k': 'v'}), isFalse);
      expect(isNullOrEmpty(0), isFalse);
    });

    test('isNullOrZero distinguishes null/0/0.0 from non-zero numbers and strings', () {
      expect(isNullOrZero(null), isTrue);
      expect(isNullOrZero(0), isTrue);
      expect(isNullOrZero(0.0), isTrue);
      expect(isNullOrZero(-0.0), isTrue);

      expect(isNullOrZero(1), isFalse);
      expect(isNullOrZero(-1), isFalse);
      expect(isNullOrZero(0.001), isFalse);
      expect(isNullOrZero('0'), isFalse);
    });

    test('mergeTopLevelDicts preserves d1 keys on collision (including explicit nulls) and handles null inputs', () {
      expect(mergeTopLevelDicts(null, null), isEmpty);
      expect(mergeTopLevelDicts(null, {'a': 1}), {'a': 1});
      expect(mergeTopLevelDicts({'a': 1}, null), {'a': 1});

      final d1 = <String, dynamic>{'keep': 'from-d1', 'explicitNull': null};
      final d2 = <String, dynamic>{'keep': 'from-d2', 'explicitNull': 'override', 'added': 42};
      final merged = mergeTopLevelDicts(d1, d2);
      expect(merged, {'keep': 'from-d1', 'explicitNull': null, 'added': 42});
    });

    test('intersperse handles empty, single-item, and multi-item iterables', () {
      expect(intersperse(',', <String>[]).toList(), isEmpty);
      expect(intersperse(',', ['only']).toList(), ['only']);
      expect(intersperse(',', ['a', 'b', 'c']).toList(), ['a', ',', 'b', ',', 'c']);
    });

    test('prettyDuration formats sub-hour as m:ss and hour+ as h:mm:ss with zero-padding', () {
      expect(prettyDuration(Duration.zero), '0:00');
      expect(prettyDuration(const Duration(seconds: 5)), '0:05');
      expect(prettyDuration(const Duration(seconds: 59)), '0:59');
      expect(prettyDuration(const Duration(minutes: 1, seconds: 5)), '1:05');
      expect(prettyDuration(const Duration(minutes: 59, seconds: 59)), '59:59');
      expect(prettyDuration(const Duration(hours: 1)), '1:00:00');
      expect(prettyDuration(const Duration(hours: 2, minutes: 3, seconds: 4)), '2:03:04');
      expect(prettyDuration(const Duration(hours: 12, minutes: 34, seconds: 56)), '12:34:56');
    });
  });

  group('extensions.dart — core extensions', () {
    test('EnterKeyHelper matches enter and numpadEnter only', () {
      expect(LogicalKeyboardKey.enter.isEnter, isTrue);
      expect(LogicalKeyboardKey.numpadEnter.isEnter, isTrue);
      expect(LogicalKeyboardKey.space.isEnter, isFalse);
      expect(LogicalKeyboardKey.escape.isEnter, isFalse);
    });

    test('DateHelpers isToday, isYesterday, and isWithin handle boundaries and missing timerange', () {
      final now = DateTime.now();
      expect(now.isToday(), isTrue);
      expect(now.isYesterday(), isFalse);

      final yesterday = now.subtract(const Duration(days: 1));
      expect(yesterday.isYesterday(), isTrue);
      expect(yesterday.isToday(), isFalse);

      final tomorrow = now.add(const Duration(days: 1));
      expect(tomorrow.isToday(), isFalse);
      expect(tomorrow.isYesterday(), isFalse);

      final lastYearSameDay = DateTime(now.year - 1, now.month, now.day, 12);
      expect(lastYearSameDay.isToday(), isFalse);

      final base = DateTime(2026, 6, 15, 12, 0, 0);
      // Symmetric (works for both past and future diffs) and strict < comparison
      expect(base.isWithin(base.add(const Duration(milliseconds: 499)), ms: 500), isTrue);
      expect(base.isWithin(base.subtract(const Duration(milliseconds: 499)), ms: 500), isTrue);
      expect(base.isWithin(base.add(const Duration(milliseconds: 500)), ms: 500), isFalse);

      expect(base.isWithin(base.add(const Duration(seconds: 9)), seconds: 10), isTrue);
      expect(base.isWithin(base.add(const Duration(seconds: 10)), seconds: 10), isFalse);

      expect(base.isWithin(base.subtract(const Duration(minutes: 4)), minutes: 5), isTrue);
      expect(base.isWithin(base.subtract(const Duration(minutes: 5)), minutes: 5), isFalse);

      expect(base.isWithin(base.add(const Duration(hours: 2)), hours: 3), isTrue);
      expect(base.isWithin(base.add(const Duration(hours: 3)), hours: 3), isFalse);

      expect(base.isWithin(base.add(const Duration(days: 6)), days: 7), isTrue);
      expect(base.isWithin(base.add(const Duration(days: 7)), days: 7), isFalse);

      expect(() => base.isWithin(base), throwsException);
    });

    test('MessageErrorExtension and ClientMessageErrorExtension map unique non-overlapping codes', () {
      final serverCodes = MessageError.values.map((e) => e.code).toSet();
      final clientCodes = ClientMessageError.values.map((e) => e.code).toSet();

      expect(serverCodes.length, MessageError.values.length);
      expect(clientCodes.length, ClientMessageError.values.length);
      expect(serverCodes.intersection(clientCodes), isEmpty);

      for (final err in ClientMessageError.values) {
        expect(ClientMessageErrorExtension.fromCode(err.code), err);
        expect(err.friendlyTitle, isNotEmpty);
      }
      expect(ClientMessageErrorExtension.fromCode(0), isNull);
      expect(ClientMessageErrorExtension.fromCode(attachmentUploadFailedError), isNull);
      expect(ClientMessageErrorExtension.fromCode(99999), isNull);
    });

    test('serverErrorMessage and isMessageFailure handle code 34 and incoming code 35 special case', () {
      expect(knownServerErrorMessage(attachmentUploadFailedError), contains('too large'));
      expect(serverErrorMessage(attachmentUploadFailedError), contains('too large'));
      expect(knownServerErrorMessage(999), isNull);
      expect(serverErrorMessage(999), 'iMessage Error');

      // Error 0 is never a failure
      expect(isMessageFailure(0, isFromMe: true), isFalse);
      expect(isMessageFailure(0, isFromMe: false), isFalse);

      // Error 35 on incoming message is NOT a failure, but on outgoing message IS a failure
      expect(isMessageFailure(incomingAttachmentsNotDownloadedError, isFromMe: false), isFalse);
      expect(isMessageFailure(incomingAttachmentsNotDownloadedError, isFromMe: null), isFalse);
      expect(isMessageFailure(incomingAttachmentsNotDownloadedError, isFromMe: true), isTrue);

      // Other error codes are failures regardless of direction
      expect(isMessageFailure(attachmentUploadFailedError, isFromMe: false), isTrue);
      expect(isMessageFailure(attachmentUploadFailedError, isFromMe: true), isTrue);

      expect(Message(guid: 'm1', error: incomingAttachmentsNotDownloadedError, isFromMe: false).isFailed, isFalse);
      expect(Message(guid: 'm2', error: incomingAttachmentsNotDownloadedError, isFromMe: true).isFailed, isTrue);
      expect(Message(guid: 'm3', error: attachmentUploadFailedError, isFromMe: false).isFailed, isTrue);
    });

    test('EffectHelper classifies bubble vs screen effects and deliberately excludes echo from isScreen', () {
      const bubbleEffects = {
        MessageEffect.slam,
        MessageEffect.loud,
        MessageEffect.gentle,
        MessageEffect.invisibleInk,
      };
      const screenEffects = {
        MessageEffect.spotlight,
        MessageEffect.balloons,
        MessageEffect.confetti,
        MessageEffect.love,
        MessageEffect.lasers,
        MessageEffect.fireworks,
        MessageEffect.celebration,
      };

      for (final effect in MessageEffect.values) {
        expect(effect.isBubble, bubbleEffects.contains(effect), reason: '$effect isBubble');
        expect(effect.isScreen, screenEffects.contains(effect), reason: '$effect isScreen');
      }
      expect(MessageEffect.echo.isBubble, isFalse);
      expect(MessageEffect.echo.isScreen, isFalse);
      expect(MessageEffect.none.isBubble, isFalse);
      expect(MessageEffect.none.isScreen, isFalse);
    });

    test('Rx.setIfChanged and RxList.setIfChanged fire listeners only when state actually changes', () {
      final rxInt = 1.obs;
      int intEvents = 0;
      final subInt = rxInt.listen((_) => intEvents++);
      addTearDown(subInt.cancel);

      expect(rxInt.setIfChanged(1), isFalse);
      expect(intEvents, 0);

      expect(rxInt.setIfChanged(2), isTrue);
      expect(rxInt.value, 2);
      expect(intEvents, 1);

      expect(rxInt.setIfChanged(2), isFalse);
      expect(intEvents, 1);

      expect(rxInt.setIfChanged(1), isTrue);
      expect(intEvents, 2);

      final rxList = <String>['a', 'b'].obs;
      int listEvents = 0;
      final subList = rxList.listen((_) => listEvents++);
      addTearDown(subList.cancel);

      // Equal list does NOT fire listener
      rxList.setIfChanged(['a', 'b']);
      expect(listEvents, 0);

      // Different order DOES fire listener
      rxList.setIfChanged(['b', 'a']);
      expect(listEvents, 1);
      expect(rxList.toList(), ['b', 'a']);

      // Equal again does NOT fire
      rxList.setIfChanged(['b', 'a']);
      expect(listEvents, 1);

      // Empty list fires once, repeated empty does not
      rxList.setIfChanged([]);
      rxList.setIfChanged([]);
      expect(listEvents, 2);
    });

    test('InvisibleCharacters.withoutInvisibleFormatting strips bidi overrides, normalizes exotic spaces, and preserves ZWJ/ZWNJ', () {
      // Bidi spoof: RLO + LRO + directional isolates + LRM/RLM + ALM
      const spoofed = '\u202Egpj.exe\u202C\u200E\u200F\u061C\u2066hi\u2069';
      expect(spoofed.withoutInvisibleFormatting, 'gpj.exehi');

      // Exotic spaces normalize to plain ASCII space so trim() collapses them to empty
      const exoticOnly = '\u00A0\u2000\u2005\u200B\u202F\u205F\u3000\uFEFF';
      expect(exoticOnly.withoutInvisibleFormatting.trim(), isEmpty);
      expect('Hello\u00A0World\u200B!'.withoutInvisibleFormatting, 'Hello World !');

      // ZWJ (U+200D) in multi-person emoji and ZWNJ (U+200C) in Persian/Arabic must stay intact
      const familyEmoji = '👨\u200D👩\u200D👧\u200D👦';
      const zwnjWord = 'می\u200Cخواهم';
      expect(familyEmoji.withoutInvisibleFormatting, familyEmoji);
      expect(zwnjWord.withoutInvisibleFormatting, zwnjWord);
    });

    test('HostMatching checks exact domain and subdomain labels without suffix spoofing', () {
      expect(Uri.parse('https://youtube.com/watch?v=1').hostMatches('youtube.com'), isTrue);
      expect(Uri.parse('https://WWW.YouTube.COM/watch?v=1').hostMatches('youtube.com'), isTrue);
      expect(Uri.parse('https://m.music.youtube.com').hostMatches('youtube.com'), isTrue);

      // Must reject spoofed suffix domains
      expect(Uri.parse('https://notyoutube.com/watch?v=1').hostMatches('youtube.com'), isFalse);
      expect(Uri.parse('https://youtube.com.evil.org').hostMatches('youtube.com'), isFalse);

      final amazonUk = Uri.parse('https://smile.amazon.co.uk/dp/B001');
      expect(amazonUk.hostMatchesAny(['amazon.com', 'amazon.co.uk', 'amazon.de']), isTrue);
      expect(amazonUk.hostMatchesAny(['amazon.com', 'amazon.de']), isFalse);
    });

    test('numeric and string formatting helpers handle boundaries cleanly', () {
      // NonZero
      expect((null as int?).nonZero, isNull);
      expect(0.nonZero, isNull);
      expect(42.nonZero, 42);
      expect((-3).nonZero, -3);

      // FormatStatCount
      expect(0.formatStatCount(), '0');
      expect(999.formatStatCount(), '999');
      expect(1000.formatStatCount(), '1k');
      expect(1500.formatStatCount(), '1.5k');
      expect(10500.formatStatCount(), '10.5k');
      expect(1000000.formatStatCount(), '1M');
      expect(1200000.formatStatCount(), '1.2M');
      expect(2560000.formatStatCount(), '2.6M');

      // StringAlpha.firstAlpha
      expect((null as String?).firstAlpha, isNull);
      expect(''.firstAlpha, isNull);
      expect('12345!@#🔥'.firstAlpha, isNull);
      expect('  123abc'.firstAlpha, 'A');
      expect('Zebra'.firstAlpha, 'Z');
      expect('ébc'.firstAlpha, 'B');

      // FriendlySize (uses 1024000 bytes per MB)
      expect(512000.0.getFriendlySize(), '512.00 KB');
      expect(1024000.0.getFriendlySize(), '1.00 MB');
      expect(1024000.0.getFriendlySize(decimals: 0, withSuffix: false), '1');
      expect((1024000.0 * 2048).getFriendlySize(decimals: 1), '2.0 GB');

      // ShortenString, FirstWord, TitleCase, LastChars, UrlParsing
      expect('hello'.shorten(5), 'hello');
      expect('hello world'.shorten(5), 'hello...');
      expect('Alice Smith'.firstWord, 'Alice');
      expect('SingleWord'.firstWord, 'SingleWord');
      expect(''.toTitleCase(), '');
      expect('hELLo  wORld'.toTitleCase(), 'Hello  World');
      expect('abcdef'.lastChars(3), 'def');
      expect('Check https://bluebubbles.app now'.hasUrl, isTrue);
      expect('Just plain text'.hasUrl, isFalse);

      // TextBubbleColumn.conditionalReverse
      final widgets = [const SizedBox(key: ValueKey('a')), const SizedBox(key: ValueKey('b'))];
      expect(widgets.conditionalReverse(true).map((w) => w.key).toList(), [const ValueKey('a'), const ValueKey('b')]);
      expect(widgets.conditionalReverse(false).map((w) => w.key).toList(), [const ValueKey('b'), const ValueKey('a')]);

      // PlatformSpecificCapitalize
      SettingsSvc.settings.skin.value = Skins.iOS;
      expect('settings'.psCapitalize, 'SETTINGS');
      SettingsSvc.settings.skin.value = Skins.Material;
      expect('settings'.psCapitalize, 'settings');
    });

    test('withoutInlineAttachments strips U+FFFC placeholders cleanly and falls back to Genmoji', () {
      expect(withoutInlineAttachments('Hello $objectReplacementChar world'), 'Hello world');
      expect(withoutInlineAttachments('Hi$objectReplacementChar${objectReplacementChar}there'), 'Hi there');
      expect(withoutInlineAttachments(objectReplacementChar), 'Genmoji');
      expect(withoutInlineAttachments(' $objectReplacementChar $objectReplacementChar '), 'Genmoji');
    });
  });

  group('MessageNotificationExtension', () {
    test('separates inline Genmoji attachments from regular attachments and formats inline text', () {
      final genmoji = Attachment(guid: 'gen-1', mimeType: 'image/heic');
      final photo = Attachment(guid: 'img-1', mimeType: 'image/jpeg');

      final genmojiOnlyMsg = Message(
        guid: 'm-genmoji',
        isFromMe: true,
        text: 'Nice $objectReplacementChar!',
        attributedBody: [
          AttributedBody(
            string: 'Nice $objectReplacementChar!',
            runs: [
              Run(range: [0, 5], attributes: Attributes(messagePart: 0)),
              Run(range: [5, 1], attributes: Attributes(messagePart: 0, attachmentGuid: 'gen-1', emojiImage: true)),
              Run(range: [6, 1], attributes: Attributes(messagePart: 0)),
            ],
          ),
        ],
        attachments: [genmoji],
      );

      expect(genmojiOnlyMsg.inlineAttachmentGuids, {'gen-1'});
      expect(genmojiOnlyMsg.inlineAttachments.map((a) => a?.guid).toList(), ['gen-1']);
      expect(genmojiOnlyMsg.nonInlineAttachments.map((a) => a.guid).toList(), ['gen-1']);
      expect(genmojiOnlyMsg.inlineAttachmentText(), 'Nice !');
      expect(genmojiOnlyMsg.inlineAttachmentText(keepPlaceholders: true), 'Nice $objectReplacementChar!');
      expect(genmojiOnlyMsg.getNotificationText(withSender: true), 'You: Nice !');
      expect(
        genmojiOnlyMsg.getNotificationText(withSender: true, keepInlineAttachments: true),
        'You: Nice $objectReplacementChar!',
      );

      // Mixed message (Genmoji + regular photo) is NOT inline-only, and nonInlineAttachments excludes the Genmoji
      final mixedMsg = Message(
        guid: 'm-mixed',
        isFromMe: true,
        text: 'Look $objectReplacementChar$objectReplacementChar',
        attributedBody: [
          AttributedBody(
            string: 'Look $objectReplacementChar$objectReplacementChar',
            runs: [
              Run(range: [0, 5], attributes: Attributes(messagePart: 0)),
              Run(range: [5, 1], attributes: Attributes(messagePart: 0, attachmentGuid: 'gen-1', emojiImage: true)),
              Run(range: [6, 1], attributes: Attributes(messagePart: 1, attachmentGuid: 'img-1')),
            ],
          ),
        ],
        attachments: [genmoji, photo],
      );

      expect(mixedMsg.inlineAttachments, isEmpty);
      expect(mixedMsg.nonInlineAttachments.map((a) => a.guid).toList(), ['img-1']);
      expect(mixedMsg.getNotificationText(), '1 Photo');
    });

    test('getNotificationText formats invisible ink, unsent/empty, website URLs, attachments, and reactions', () {
      final invisibleInk = Message(
        guid: 'm-ink',
        isFromMe: true,
        text: 'secret',
        expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.invisibleink',
      );
      expect(invisibleInk.getNotificationText(), 'Message sent with Invisible Ink');

      final unsent = Message(guid: 'm-unsent', isFromMe: true, dateEdited: DateTime(2026));
      expect(unsent.getNotificationText(withSender: true), 'You: Unsent message');

      final empty = Message(guid: 'm-empty', isFromMe: true);
      expect(empty.getNotificationText(), 'Empty message');

      final linkMsg = Message(
        guid: 'm-link',
        isFromMe: true,
        text: 'https://www.example.com/article',
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [UrlPreviewData(title: 'Great Article', url: 'https://www.example.com/article')],
        ),
      );
      expect(linkMsg.getNotificationText(), 'Website: Great Article (example.com)');

      final multiAttachments = Message(
        guid: 'm-att',
        isFromMe: true,
        hasAttachments: true,
        attachments: [
          Attachment(guid: 'a1', mimeType: 'image/jpeg'),
          Attachment(guid: 'a2', mimeType: 'image/png'),
          Attachment(guid: 'a3', mimeType: 'video/mp4'),
        ],
      );
      expect(multiAttachments.getNotificationText(), '2 Photos & 1 Video');

      // Fallback when hasAttachments=true but attachment rows are not loaded yet
      final unloadedAttachment = Message(guid: 'm-unloaded-att', isFromMe: true, hasAttachments: true);
      expect(unloadedAttachment.getNotificationText(withSender: true), 'You: Attachment');

      // Reaction with explicit associatedTarget
      final target = Message(guid: 'target-1', text: 'Dinner tonight?');
      final reaction = Message(
        guid: 'react-1',
        isFromMe: true,
        associatedMessageGuid: 'target-1',
        associatedMessageType: 'love',
      );
      expect(reaction.getNotificationText(associatedTarget: target), 'You loved “Dinner tonight?”');

      // Reaction without associatedTarget falls back to lowercased Apple text
      final orphanReaction = Message(
        guid: 'react-2',
        isFromMe: true,
        associatedMessageGuid: 'missing-guid',
        associatedMessageType: 'like',
        text: 'Liked “Hello”',
      );
      expect(orphanReaction.getNotificationText(), 'You liked “Hello”');
    });
  });
}
