import 'dart:convert';

import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/types/helpers/string_helpers.dart';
import 'package:bluebubbles/services/ui/attachments_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

Attachment _att(String guid, {String? mimeType = 'image/jpeg', String? transferName}) =>
    Attachment(guid: guid, mimeType: mimeType, transferName: transferName);

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
  });

  tearDown(() {
    setCapabilitiesForTesting(null);
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('MessagePart', () {
    test('constructor creates mutable default lists and defensively copies runs', () {
      final inputRuns = [Run(range: [0, 5])];
      final part = MessagePart(part: 0, text: 'hello', runs: inputRuns);

      // Default attachments and edits are mutable lists, not unmodifiable const []
      part.attachments.add(_att('a1'));
      part.edits.add(MessagePart(part: 0, text: 'old'));
      expect(part.attachments, hasLength(1));
      expect(part.edits, hasLength(1));
      expect(part.isEdited, isTrue);

      // Mutating caller's runs list does not leak into part.runs
      inputRuns.clear();
      expect(part.runs, hasLength(1));
    });

    test('hasInlineAttachments requires both attachments and U+FFFC placeholder in text', () {
      final genmoji = MessagePart(
        part: 0,
        text: 'Hello $objectReplacementChar world',
        attachments: [_att('gm-1', mimeType: 'image/png')],
      );
      expect(genmoji.hasInlineAttachments, isTrue);

      // Attachment without U+FFFC
      expect(
        MessagePart(part: 0, text: 'Hello world', attachments: [_att('a1')]).hasInlineAttachments,
        isFalse,
      );
      // U+FFFC without attachment
      expect(
        MessagePart(part: 0, text: 'Hello $objectReplacementChar').hasInlineAttachments,
        isFalse,
      );
      // Attachment with null text
      expect(
        MessagePart(part: 0, attachments: [_att('a1')]).hasInlineAttachments,
        isFalse,
      );
    });

    test('canEditAsPlainText blocks Genmoji, text styles, and text effects but allows mentions', () {
      // Plain text -> editable
      expect(MessagePart(part: 0, text: 'Just text').canEditAsPlainText, isTrue);

      // Mention-only run -> editable
      final mentionPart = MessagePart(
        part: 0,
        text: 'Hey Alice',
        runs: [
          Run(range: [4, 5], attributes: Attributes(mention: '+15550001111')),
        ],
      );
      expect(mentionPart.canEditAsPlainText, isTrue);

      // Inline Genmoji -> not editable as plain text
      final genmojiPart = MessagePart(
        part: 0,
        text: 'Look $objectReplacementChar',
        attachments: [_att('gm-1', mimeType: 'image/png')],
      );
      expect(genmojiPart.canEditAsPlainText, isFalse);

      // Each formatting style blocks plain-text edit
      for (final styleKey in [
        '__kIMTextBoldAttributeName',
        '__kIMTextItalicAttributeName',
        '__kIMTextUnderlineAttributeName',
        '__kIMTextStrikethroughAttributeName',
      ]) {
        final styled = MessagePart(
          part: 0,
          text: 'Styled',
          runs: [
            Run(range: [0, 6], attributes: Attributes(rawAttributes: {styleKey: 1})),
          ],
        );
        expect(styled.canEditAsPlainText, isFalse, reason: '$styleKey should block plain-text edit');
      }

      // Text effect blocks plain-text edit
      final effected = MessagePart(
        part: 0,
        text: 'Boom',
        runs: [
          Run(range: [0, 4], attributes: Attributes(rawAttributes: {'__kIMTextEffectAttributeName': 12})),
        ],
      );
      expect(effected.canEditAsPlainText, isFalse);
    });

    test('displaySubject and displayText redact stably and preserve nulls', () {
      final part = MessagePart(
        part: 0,
        subject: 'Meeting Notes',
        text: 'Meet at noon tomorrow',
        shouldRedact: false,
      );
      expect(part.displaySubject, 'Meeting Notes');
      expect(part.displayText, 'Meet at noon tomorrow');

      part.shouldRedact = true;
      final redactedSubject = part.displaySubject;
      final redactedText = part.displayText;
      expect(redactedSubject, isNotNull);
      expect(redactedText, isNotNull);
      expect(redactedSubject!.split(' '), hasLength(2));
      expect(redactedText!.split(' '), hasLength(4));
      // Repeated reads return the same cached fake strings
      expect(part.displaySubject, redactedSubject);
      expect(part.displayText, redactedText);

      // Turning redaction off restores original strings
      part.shouldRedact = false;
      expect(part.displaySubject, 'Meeting Notes');
      expect(part.displayText, 'Meet at noon tomorrow');

      // Null fields stay null even when redacted
      final emptyPart = MessagePart(part: 1, shouldRedact: true);
      expect(emptyPart.displaySubject, isNull);
      expect(emptyPart.displayText, isNull);
    });

    test('fullText combines non-empty subject and text and strips U+FFFC', () {
      expect(
        MessagePart(part: 0, subject: 'Subj', text: 'Body').fullText,
        'Subj\nBody',
      );
      expect(
        MessagePart(part: 0, subject: '', text: 'Hello${objectReplacementChar}World').fullText,
        'HelloWorld',
      );
      expect(
        MessagePart(part: 0, subject: 'Only Subject', text: null).fullText,
        'Only Subject',
      );
      expect(
        MessagePart(part: 0, subject: null, text: objectReplacementChar).fullText,
        '',
      );
    });

    test('url extracts first link across spaces and newlines and returns null otherwise', () {
      expect(
        MessagePart(part: 0, text: 'Check this out\nhttps://bluebubbles.app/docs and https://example.com').url,
        'https://bluebubbles.app/docs',
      );
      expect(MessagePart(part: 0, text: 'Visit www.example.com today').url, 'www.example.com');
      expect(MessagePart(part: 0, text: 'No links here at all').url, isNull);
      expect(MessagePart(part: 0, text: null).url, isNull);
    });

    test('isMediaOnlyPart and isMediaCollection enforce media and inline attachment rules', () {
      final imgVideoWithSubject = MessagePart(
        part: 0,
        subject: 'Vacation',
        attachments: [_att('a1', mimeType: 'image/jpeg'), _att('a2', mimeType: 'video/mp4')],
      );
      expect(imgVideoWithSubject.isMediaOnlyPart, isTrue, reason: 'subject is allowed on media-only part');
      expect(imgVideoWithSubject.isMediaCollection, isTrue);

      // Text prevents isMediaOnlyPart, but non-inline multi-image still qualifies for isMediaCollection
      final multiWithText = MessagePart(
        part: 1,
        text: 'Caption',
        attachments: [_att('a1', mimeType: 'image/png'), _att('a2', mimeType: 'image/png')],
      );
      expect(multiWithText.isMediaOnlyPart, isFalse);
      expect(multiWithText.isMediaCollection, isTrue);

      // Multiple inline Genmoji (with U+FFFC) are NOT a media collection
      final inlineGenmojis = MessagePart(
        part: 2,
        text: '$objectReplacementChar and $objectReplacementChar',
        attachments: [_att('g1', mimeType: 'image/png'), _att('g2', mimeType: 'image/png')],
      );
      expect(inlineGenmojis.hasInlineAttachments, isTrue);
      expect(inlineGenmojis.isMediaCollection, isFalse);

      // Non-media attachment (audio/pdf) disqualifies both
      final mixedAudio = MessagePart(
        part: 3,
        attachments: [_att('a1', mimeType: 'image/jpeg'), _att('a2', mimeType: 'audio/mpeg')],
      );
      expect(mixedAudio.isMediaOnlyPart, isFalse);
      expect(mixedAudio.isMediaCollection, isFalse);

      // Single image is media-only, not a collection
      final singleImg = MessagePart(part: 4, attachments: [_att('a1', mimeType: 'image/heic')]);
      expect(singleImg.isMediaOnlyPart, isTrue);
      expect(singleImg.isMediaCollection, isFalse);

      // Non-pkpass attachment on web capability
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(singleImg.isPkPass, isFalse);
    });

    test('coversPartId, coveredPartIds, partIdForAttachment, and collapseMediaCollections edge cases', () {
      // Empty list
      expect(MessagePart.collapseMediaCollections([]), isEmpty);

      // Single non-collapsed part
      final plain = MessagePart(part: 7, text: 'hi');
      expect(plain.coversPartId(7), isTrue);
      expect(plain.coversPartId(8), isFalse);
      expect(plain.coveredPartIds, [7]);
      expect(plain.partIdForAttachment(0), 7);

      // Subject-bearing media part + video part collapse together; inline Genmoji acts as barrier
      final imgWithSubject = MessagePart(part: 0, subject: 'Trip', attachments: [_att('i1', mimeType: 'image/jpeg')]);
      final video = MessagePart(part: 1, attachments: [_att('v1', mimeType: 'video/mp4')]);
      final genmoji = MessagePart(
        part: 2,
        text: 'wow $objectReplacementChar',
        attachments: [_att('g1', mimeType: 'image/png')],
      );
      final trailingImg = MessagePart(part: 3, attachments: [_att('i2', mimeType: 'image/png')]);

      final collapsed = MessagePart.collapseMediaCollections([imgWithSubject, video, genmoji, trailingImg]);
      expect(collapsed, hasLength(3));

      final collection = collapsed[0];
      expect(collection.part, 0);
      expect(collection.attachmentPartIndices, [0, 1]);
      expect(collection.coveredPartIds, [0, 1]);
      expect(collection.coversPartId(0), isTrue);
      expect(collection.coversPartId(1), isTrue);
      expect(collection.coversPartId(2), isFalse);
      expect(collection.partIdForAttachment(0), 0);
      expect(collection.partIdForAttachment(1), 1);
      expect(identical(collection.itemPartFor(0), imgWithSubject), isTrue);
      expect(identical(collection.itemPartFor(1), video), isTrue);

      expect(identical(collapsed[1], genmoji), isTrue);
      expect(identical(collapsed[2], trailingImg), isTrue);
    });
  });

  group('PayloadData, UrlPreviewData, MediaMetadata & iMessageAppData', () {
    test('PayloadData URL round-trips through toJson/fromJson preserving fractional MediaMetadata sizes', () {
      final original = PayloadData(
        type: PayloadType.url,
        urlData: [
          UrlPreviewData(
            title: 'BlueBubbles',
            summary: 'iMessage everywhere',
            siteName: 'bluebubbles.app',
            itemType: 'website',
            url: 'https://bluebubbles.app',
            originalUrl: 'https://bluebubbles.app/',
            imageMetadata: MediaMetadata(size: const Size(800, 600), url: 'https://bluebubbles.app/og.png'),
            videoMetadata: MediaMetadata(size: const Size(1280.5, 720.25), url: 'https://bluebubbles.app/demo.mp4'),
            iconMetadata: MediaMetadata(size: const Size(32, 32), url: 'https://bluebubbles.app/favicon.ico'),
          ),
        ],
      );

      final roundTripped = PayloadData.fromJson(original.toJson());
      expect(roundTripped.type, PayloadType.url);
      expect(roundTripped.urlData, hasLength(1));
      final url = roundTripped.urlData!.single;
      expect(url.title, 'BlueBubbles');
      expect(url.summary, 'iMessage everywhere');
      expect(url.siteName, 'bluebubbles.app');
      expect(url.itemType, 'website');
      expect(url.url, 'https://bluebubbles.app');
      expect(url.originalUrl, 'https://bluebubbles.app/');
      expect(url.imageMetadata?.size, const Size(800, 600));
      expect(url.imageMetadata?.url, 'https://bluebubbles.app/og.png');
      expect(url.videoMetadata?.size, const Size(1280.5, 720.25));
      expect(url.iconMetadata?.size, const Size(32, 32));
    });

    test('PayloadData app round-trips through toJson/fromJson and evaluates hasAppSession', () {
      final iconBase64 = base64Encode([0x89, 0x50, 0x4E, 0x47]);
      final original = PayloadData(
        type: PayloadType.app,
        appData: [
          iMessageAppData(
            appName: 'GamePigeon',
            ldText: '8 Ball',
            url: 'data:test',
            sessionId: '12345678-1234-1234-1234-123456789ABC',
            appIcon: iconBase64,
            userInfo: UserInfo(
              caption: 'Your turn',
              subcaption: '8 Ball',
              secondarySubcaption: 'Pool',
              tertiarySubcaption: 'Round 1',
              imageTitle: 'Board',
              imageSubtitle: 'Live',
            ),
          ),
        ],
      );

      expect(original.hasAppSession, isTrue);

      final roundTripped = PayloadData.fromJson(original.toJson());
      expect(roundTripped.type, PayloadType.app);
      expect(roundTripped.hasAppSession, isTrue);
      final app = roundTripped.appData!.single;
      expect(app.appName, 'GamePigeon');
      expect(app.ldText, '8 Ball');
      expect(app.url, 'data:test');
      expect(app.sessionId, '12345678-1234-1234-1234-123456789ABC');
      expect(app.appIcon, iconBase64);
      expect(app.userInfo?.caption, 'Your turn');
      expect(app.userInfo?.subcaption, '8 Ball');
      expect(app.userInfo?.secondarySubcaption, 'Pool');
      expect(app.userInfo?.tertiarySubcaption, 'Round 1');
      expect(app.userInfo?.imageTitle, 'Board');
      expect(app.userInfo?.imageSubtitle, 'Live');

      // hasAppSession edge cases
      PayloadData? nullPayload;
      expect(nullPayload.hasAppSession, isFalse);
      expect(PayloadData(type: PayloadType.app, appData: []).hasAppSession, isFalse);
      expect(PayloadData(type: PayloadType.app, appData: [iMessageAppData(appName: 'Polls')]).hasAppSession, isFalse);
      expect(PayloadData(type: PayloadType.url, urlData: [UrlPreviewData(title: 'x')]).hasAppSession, isFalse);
    });

    test('UrlPreviewData falls back to Apple Music specialization fields when top-level fields are missing', () {
      final music = UrlPreviewData.fromJson({
        'specialization': {
          'name': 'Bohemian Rhapsody',
          'album': 'A Night at the Opera',
          'artwork': {'NS.relative': 'https://music.apple.com/art.jpg'},
        },
        'URL': {'NS.relative': 'https://music.apple.com/song/1'},
      });

      expect(music.title, 'Bohemian Rhapsody');
      expect(music.summary, 'A Night at the Opera');
      expect(music.imageMetadata?.size, const Size.square(1));
      expect(music.imageMetadata?.url, 'https://music.apple.com/art.jpg');

      // Explicit top-level fields win over specialization
      final override = UrlPreviewData.fromJson({
        'title': 'Explicit Title',
        'summary': 'Explicit Summary',
        'imageMetadata': {'size': '200,100', 'URL': {'NS.relative': 'https://example.com/img.png'}},
        'specialization': {
          'name': 'Fallback Name',
          'album': 'Fallback Album',
          'artwork': {'NS.relative': 'https://example.com/fallback.png'},
        },
      });
      expect(override.title, 'Explicit Title');
      expect(override.summary, 'Explicit Summary');
      expect(override.imageMetadata?.size, const Size(200, 100));
      expect(override.imageMetadata?.url, 'https://example.com/img.png');
    });

    test('MediaMetadata parses NSStringFromSize, CSV, Map, Size, and degrades safely on malformed inputs', () {
      // Apple NSStringFromSize format with braces and spaces
      expect(MediaMetadata.fromJson({'size': '{1024, 768}'}).size, const Size(1024, 768));
      expect(MediaMetadata.fromJson({'size': '{1024.5, 768.25}'}).size, const Size(1024.5, 768.25));

      // Map format (int and double)
      expect(MediaMetadata.fromJson({'size': {'width': 640, 'height': 480}}).size, const Size(640, 480));
      expect(MediaMetadata.fromJson({'size': {'width': 640.5, 'height': 480.25}}).size, const Size(640.5, 480.25));

      // Direct Size instance
      expect(MediaMetadata.fromJson({'size': const Size(320, 240)}).size, const Size(320, 240));

      // Null, legacy broken "Instance of 'Size'", and malformed inputs -> Size.zero without throwing
      expect(MediaMetadata.fromJson({'size': null}).size, Size.zero);
      expect(MediaMetadata.fromJson({'size': "Instance of 'Size'"}).size, Size.zero);
      expect(MediaMetadata.fromJson({'size': 'not-a-size'}).size, Size.zero);
      expect(MediaMetadata.fromJson({'size': 'abc,def'}).size, Size.zero);
      expect(MediaMetadata.fromJson({'size': {'width': 'bad', 'height': null}}).size, Size.zero);
      expect(MediaMetadata.fromJson({'size': 12345}).size, Size.zero);

      // toJson with null size defaults to "0,0"
      expect(MediaMetadata(size: null, url: 'https://x.com/a.png').toJson(), {
        'size': '0,0',
        'URL': {'NS.relative': 'https://x.com/a.png'},
      });
    });

    test('iMessageAppData parses NSUUID sessionId and appIcon from base64, byte lists, and Node Buffers', () {
      const uuidBytes = [
        0x01, 0x23, 0x45, 0x67,
        0x89, 0xAB, 0xCD, 0xEF,
        0xFE, 0xDC, 0xBA, 0x98,
        0x76, 0x54, 0x32, 0x10,
      ];
      const expectedUuid = '01234567-89AB-CDEF-FEDC-BA9876543210';
      final iconBytes = [10, 20, 30, 40];
      final expectedIcon = base64Encode(iconBytes);

      // Archived NSUUID with raw byte list + raw byte list icon
      final fromList = iMessageAppData.fromJson({
        'sessionIdentifier': {'NS.uuidbytes': uuidBytes},
        'ai': iconBytes,
      });
      expect(fromList.sessionId, expectedUuid);
      expect(fromList.appIcon, expectedIcon);

      // Archived NSUUID with Node Buffer map + Node Buffer icon
      final fromBuffer = iMessageAppData.fromJson({
        'sessionIdentifier': {
          'NS.uuidbytes': {'type': 'Buffer', 'data': uuidBytes},
        },
        'ai': {'type': 'Buffer', 'data': iconBytes},
      });
      expect(fromBuffer.sessionId, expectedUuid);
      expect(fromBuffer.appIcon, expectedIcon);

      // Archived NSUUID with base64 string + base64 icon
      final fromBase64 = iMessageAppData.fromJson({
        'sessionIdentifier': {'NS.uuidbytes': base64Encode(uuidBytes)},
        'ai': expectedIcon,
      });
      expect(fromBase64.sessionId, expectedUuid);
      expect(fromBase64.appIcon, expectedIcon);

      // Empty string, wrong byte length, corrupt base64, mixed list -> null
      expect(iMessageAppData.fromJson({'sessionIdentifier': ''}).sessionId, isNull);
      expect(
        iMessageAppData.fromJson({'sessionIdentifier': {'NS.uuidbytes': [1, 2, 3]}}).sessionId,
        isNull,
      );
      expect(
        iMessageAppData.fromJson({'sessionIdentifier': {'NS.uuidbytes': '%%%bad%%%'}}).sessionId,
        isNull,
      );
      expect(iMessageAppData.fromJson({'ai': <int>[]}).appIcon, isNull);
      expect(iMessageAppData.fromJson({'ai': '%%%bad%%%'}).appIcon, isNull);
      expect(iMessageAppData.fromJson({'ai': [1, 'not-an-int']}).appIcon, isNull);
    });

    test('PayloadData.fromJson decodes NSKeyedArchiver bplist lists for both app and url payloads', () {
      // bplist for iMessage App payload (objects[1] contains NS.keys)
      final appBplist = [
        {
          r'$archiver': 'NSKeyedArchiver',
          r'$objects': [
            r'$null',
            {
              'NS.keys': [
                {'UID': 2},
                {'UID': 3},
                {'UID': 4},
              ],
              'NS.objects': [
                {'UID': 5},
                {'UID': 6},
                {'UID': 7},
              ],
            },
            'an',
            'ldtext',
            'userInfo',
            'Polls',
            'Lunch?',
            {
              'NS.keys': [
                {'UID': 8},
              ],
              'NS.objects': [
                {'UID': 9},
              ],
            },
            'caption',
            'Vote now',
          ],
        },
      ];
      final appPayload = PayloadData.fromJson(appBplist);
      expect(appPayload.type, PayloadType.app);
      expect(appPayload.appData, hasLength(1));
      expect(appPayload.appData!.single.appName, 'Polls');
      expect(appPayload.appData!.single.ldText, 'Lunch?');
      expect(appPayload.appData!.single.userInfo?.caption, 'Vote now');

      // bplist for URL preview payload (objects[1] does not contain NS.keys; root at objects[2])
      final urlBplist = [
        {
          r'$archiver': 'NSKeyedArchiver',
          r'$objects': [
            r'$null',
            'root-placeholder',
            {
              'title': {'UID': 3},
              'summary': {'UID': 4},
              'siteName': {'UID': 5},
              'URL': {'UID': 6},
              'imageMetadata': {'UID': 7},
            },
            'Dart Lang',
            'Client-optimized language',
            'dart.dev',
            {'NS.relative': 'https://dart.dev'},
            {'size': '{400, 300}', 'URL': {'NS.relative': 'https://dart.dev/logo.png'}},
          ],
        },
      ];
      final urlPayload = PayloadData.fromJson(urlBplist);
      expect(urlPayload.type, PayloadType.url);
      expect(urlPayload.urlData, hasLength(1));
      expect(urlPayload.urlData!.single.title, 'Dart Lang');
      expect(urlPayload.urlData!.single.summary, 'Client-optimized language');
      expect(urlPayload.urlData!.single.siteName, 'dart.dev');
      expect(urlPayload.urlData!.single.url, 'https://dart.dev');
      expect(urlPayload.urlData!.single.imageMetadata?.size, const Size(400, 300));
    });

    test('replaceDollar strips single leading \$ from map keys only, preserving values', () {
      final result = replaceDollar({
        r'$objects': [r'$null', r'$value'],
        r'$$double': r'$kept',
        'nested': {r'$key': r'$val'},
      });
      expect(result, {
        'objects': [r'$null', r'$value'],
        r'$double': r'$kept',
        'nested': {'key': r'$val'},
      });
    });

    test('extractUIDs resolves nested NSKeyedArchiver sub-archives and preserves sibling keys on NS.keys maps', () {
      final outerObjects = [
        r'$null',
        {
          'sibling': 'preserved',
          'NS.keys': [
            {'UID': 2},
          ],
          'NS.objects': [
            {'UID': 3},
          ],
        },
        'nestedArchive',
        {
          'archiver': 'NSKeyedArchiver',
          'objects': [
            r'$null',
            {
              'NS.keys': [
                {'UID': 2},
              ],
              'NS.objects': [
                {'UID': 3},
              ],
            },
            'innerKey',
            'innerValue',
          ],
        },
      ];

      final extracted = extractUIDs(Map<String, dynamic>.from(outerObjects[1] as Map), outerObjects);
      expect(extracted, {
        'sibling': 'preserved',
        'nestedArchive': {'innerKey': 'innerValue'},
      });
    });
  });

  group('AppleLocation & Apple location vCard helpers', () {
    test('AppleLocation stores positive, negative, zero, and null coordinates', () {
      final sf = AppleLocation(latitude: 37.7749, longitude: -122.4194);
      expect(sf.latitude, 37.7749);
      expect(sf.longitude, -122.4194);

      final origin = AppleLocation(latitude: 0.0, longitude: 0.0);
      expect(origin.latitude, 0.0);
      expect(origin.longitude, 0.0);

      final unknown = AppleLocation(latitude: null, longitude: null);
      expect(unknown.latitude, isNull);
      expect(unknown.longitude, isNull);
    });

    test('AttachmentsService createAppleLocation and parseAppleLocationUrl round-trip vCard URLs', () {
      final svc = AttachmentsService();
      final vcf = svc.createAppleLocation(37.7749, -122.4194);
      expect(vcf, contains('BEGIN:VCARD'));
      expect(vcf, contains('END:VCARD'));

      final parsedUrl = svc.parseAppleLocationUrl(vcf);
      expect(parsedUrl, 'https://maps.apple.com/?ll=37.7749\\,-122.4194&q=37.7749\\,-122.4194');

      expect(svc.parseAppleLocationUrl('BEGIN:VCARD\nFN:Coffee Shop\nEND:VCARD'), isNull);
      expect(svc.parseAppleLocationUrl(''), isNull);
    });
  });
}
