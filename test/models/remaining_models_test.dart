import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/models/app_update_info.dart';
import 'package:bluebubbles/models/facetime.dart';
import 'package:bluebubbles/models/genmoji.dart';
import 'package:bluebubbles/models/handle_audit_result.dart';
import 'package:bluebubbles/models/library_sticker.dart';
import 'package:bluebubbles/models/shared_name_and_photo.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github/github.dart' hide Source;

void main() {
  group('AppUpdateInfo & AppUpdateChannelInfo', () {
    test('fromMap parses full update dict including Android APK metadata', () {
      final release = Release(tagName: 'v2.1.6+96', name: 'v2.1.6');
      final info = AppUpdateInfo.fromMap({
        'available': true,
        'latestRelease': release,
        'isDesktopRelease': false,
        'parsedVersion': <String, String>{'version': '2.1.6', 'code': '96', 'build': '2.1.6+96'},
        'apkDownloadUrl': 'https://example.com/bluebubbles.apk',
        'apkAssetName': 'bluebubbles-v2.1.6.apk',
        'apkSizeBytes': 42_000_000,
      });

      expect(info.available, isTrue);
      expect(identical(info.latestRelease, release), isTrue);
      expect(info.isDesktopRelease, isFalse);
      expect(info.version, '2.1.6');
      expect(info.code, '96');
      expect(info.buildNumber, '2.1.6+96');
      expect(info.apkDownloadUrl, 'https://example.com/bluebubbles.apk');
      expect(info.apkAssetName, 'bluebubbles-v2.1.6.apk');
      expect(info.apkSizeBytes, 42_000_000);
      expect(info.channelSuffix, '');
    });

    test('fromMap handles absent release and nullable APK fields', () {
      final info = AppUpdateInfo.fromMap({
        'available': false,
        'latestRelease': null,
        'isDesktopRelease': true,
        'parsedVersion': <String, String>{'version': '2.1.6', 'code': '96', 'build': '96'},
      });

      expect(info.available, isFalse);
      expect(info.latestRelease, isNull);
      expect(info.apkDownloadUrl, isNull);
      expect(info.apkAssetName, isNull);
      expect(info.apkSizeBytes, isNull);
      expect(info.channelSuffix, '');
    });

    test('channelSuffix detects beta tags case-insensitively and ignores stable tags', () {
      for (final tag in ['v2.0.0+86-b.9', 'v1.13.2+66-desktop-beta.1', 'v2.2.0-BETA', 'v2.2.0-B.1']) {
        final info = AppUpdateInfo(
          available: true,
          latestRelease: Release(tagName: tag),
          isDesktopRelease: false,
          version: '2.0.0',
          code: '86',
          buildNumber: '86',
        );
        expect(info.channelSuffix, ' (Beta)', reason: 'expected beta suffix for $tag');
      }

      for (final tag in ['v2.1.6+96', 'v2.1.6-desktop', 'v2.1.6-rc.1', 'v2.1.6-blueberry', '']) {
        final info = AppUpdateInfo(
          available: true,
          latestRelease: Release(tagName: tag),
          isDesktopRelease: false,
          version: '2.1.6',
          code: '96',
          buildNumber: '96',
        );
        expect(info.channelSuffix, '', reason: 'expected empty suffix for $tag');
      }
    });

    test('AppUpdateChannelInfo.matches gates stable vs beta tracks accurately', () {
      // Stable channel only accepts non-prerelease, non-beta tags
      expect(AppUpdateChannel.stable.matches('v2.1.6+96', isPrerelease: false), isTrue);
      expect(AppUpdateChannel.stable.matches('v2.1.6+96', isPrerelease: true), isFalse);
      expect(AppUpdateChannel.stable.matches('v2.1.6+96-beta.1', isPrerelease: false), isFalse);

      // Beta channel accepts stable releases AND beta prereleases, but skips unrelated prereleases
      expect(AppUpdateChannel.beta.matches('v2.1.6+96', isPrerelease: false), isTrue);
      expect(AppUpdateChannel.beta.matches('v2.1.6+96-b.3', isPrerelease: true), isTrue);
      expect(AppUpdateChannel.beta.matches('v2.1.6+96-alpha.1', isPrerelease: true), isFalse);
    });
  });

  group('Genmoji models', () {
    test('GenmojiSupport.fromMap parses full fields and applies safe defaults', () {
      final supported = GenmojiSupport.fromMap({
        'available': true,
        'reason': 'available',
        'detail': null,
        'maximum_description_length': 250.0,
      });
      expect(supported.available, isTrue);
      expect(supported.reason, 'available');
      expect(supported.detail, isNull);
      expect(supported.maximumDescriptionLength, 250);

      final unavailable = GenmojiSupport.fromMap({
        'available': false,
        'reason': 'apple_intelligence_unavailable',
        'detail': 'Enable Apple Intelligence on your Mac.',
      });
      expect(unavailable.available, isFalse);
      expect(unavailable.reason, 'apple_intelligence_unavailable');
      expect(unavailable.detail, 'Enable Apple Intelligence on your Mac.');
      expect(unavailable.maximumDescriptionLength, GenmojiSupport.defaultMaximumDescriptionLength);

      // Missing / non-bool values never accidentally evaluate as available
      final empty = GenmojiSupport.fromMap({'available': 'true'});
      expect(empty.available, isFalse);
      expect(empty.reason, 'undetermined');
      expect(empty.maximumDescriptionLength, 500);
    });

    test('GenmojiImage.fromMap decodes base64 PNG and coerces dimensions', () {
      final rawBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final img = GenmojiImage.fromMap({
        'data': base64Encode(rawBytes),
        'file_path': '/tmp/genmoji.png',
        'identifier': 'gm-123',
        'width': 320.0,
        'height': 320,
      });
      expect(img.png, rawBytes);
      expect(img.filePath, '/tmp/genmoji.png');
      expect(img.identifier, 'gm-123');
      expect(img.width, 320);
      expect(img.height, 320);

      // Missing dimensions default to 0
      final minimal = GenmojiImage.fromMap({'data': base64Encode([1, 2, 3])});
      expect(minimal.width, 0);
      expect(minimal.height, 0);
      expect(minimal.filePath, isNull);
      expect(minimal.identifier, isNull);

      // Malformed base64 throws FormatException
      expect(() => GenmojiImage.fromMap({'data': '%%%not-base64%%%'}), throwsFormatException);
    });

    test('GenmojiLibraryEntry round-trips toMap/fromMap and computes largestSize', () {
      final created = DateTime.fromMillisecondsSinceEpoch(1735689600000);
      final lastUsed = DateTime.fromMillisecondsSinceEpoch(1735776000000);
      final entry = GenmojiLibraryEntry.fromMap({
        'identifier': 'gm-abc',
        'description': 'a smiling avocado',
        'language': 'en',
        'created_at': created.millisecondsSinceEpoch.toDouble(),
        'last_used_at': lastUsed.millisecondsSinceEpoch,
        'sizes': [96, 320.0, 160],
      });

      expect(entry.identifier, 'gm-abc');
      expect(entry.description, 'a smiling avocado');
      expect(entry.language, 'en');
      expect(entry.createdAt, created);
      expect(entry.lastUsedAt, lastUsed);
      expect(entry.sizes, [96, 320, 160]);
      expect(entry.largestSize, 320, reason: 'must find max regardless of ordering');

      final roundTripped = GenmojiLibraryEntry.fromMap(entry.toMap());
      expect(roundTripped.identifier, entry.identifier);
      expect(roundTripped.description, entry.description);
      expect(roundTripped.language, entry.language);
      expect(roundTripped.createdAt, entry.createdAt);
      expect(roundTripped.lastUsedAt, entry.lastUsedAt);
      expect(roundTripped.sizes, entry.sizes);
    });

    test('GenmojiLibraryEntry handles missing optional fields and invalid date types', () {
      final entry = GenmojiLibraryEntry.fromMap({
        'identifier': 'gm-min',
        'created_at': 'not-a-timestamp',
        'last_used_at': null,
      });

      expect(entry.description, '');
      expect(entry.language, isNull);
      expect(entry.createdAt, isNull);
      expect(entry.lastUsedAt, isNull);
      expect(entry.sizes, isEmpty);
      expect(entry.largestSize, isNull);
    });

    test('GenmojiException.toString returns user-facing message and retains metadata', () {
      const ex = GenmojiException('Image Playground unavailable', reason: 'needs_app', statusCode: 503);
      expect(ex.toString(), 'Image Playground unavailable');
      expect(ex.reason, 'needs_app');
      expect(ex.statusCode, 503);
    });
  });

  group('LibrarySticker', () {
    test('fromMap selects preferred representation and computes longestSide', () {
      final sticker = LibrarySticker.fromMap({
        'identifier': 'stk-1',
        'shelf': 'saved',
        'name': 'Cat',
        'accessibility_name': 'Orange tabby cat',
        'representations': [
          'not-a-map',
          {'mime_type': 'image/jpeg', 'is_preferred': false, 'width': 100, 'height': 100},
          {'mime_type': 'image/heic', 'is_preferred': true, 'width': 480, 'height': 640},
        ],
      });

      expect(sticker.identifier, 'stk-1');
      expect(sticker.isSaved, isTrue);
      expect(sticker.label, 'Orange tabby cat');
      expect(sticker.mimeType, 'image/heic');
      expect(sticker.fileExtension, 'heic');
      expect(sticker.longestSide, 640.0);
    });

    test('fromMap falls back to first representation, partial dimensions, and fallbackPixels', () {
      // No is_preferred -> uses first valid map, only width provided
      final onlyWidth = LibrarySticker.fromMap({
        'identifier': 'stk-w',
        'name': 'Badge',
        'representations': [
          {'mime_type': 'image/jpeg', 'width': 512},
        ],
      });
      expect(onlyWidth.shelf, 'recent');
      expect(onlyWidth.isSaved, isFalse);
      expect(onlyWidth.label, 'Badge');
      expect(onlyWidth.fileExtension, 'jpg');
      expect(onlyWidth.longestSide, 512.0);

      // Only height provided
      final onlyHeight = LibrarySticker.fromMap({
        'identifier': 'stk-h',
        'representations': [
          {'mime_type': 'image/webp', 'height': 420.5},
        ],
      });
      expect(onlyHeight.label, isNull);
      expect(onlyHeight.fileExtension, 'webp');
      expect(onlyHeight.longestSide, 420.5);

      // Zero, negative, or missing dimensions -> fallbackPixels (300)
      for (final reps in [
        <dynamic>[],
        [
          {'width': 0, 'height': 0},
        ],
        [
          {'width': -50, 'height': -20},
        ],
        [
          {'width': '400', 'height': null},
        ],
      ]) {
        final s = LibrarySticker.fromMap({'identifier': 'stk-fb', 'representations': reps});
        expect(s.longestSide, LibrarySticker.fallbackPixels);
        expect(s.mimeType, 'image/png');
        expect(s.fileExtension, 'png');
      }
    });

    test('fileExtension maps jpeg to jpg, strips image/ prefix, and defaults non-image to png', () {
      expect(const LibrarySticker(identifier: '1', shelf: 'saved', mimeType: 'image/jpeg', longestSide: 100).fileExtension, 'jpg');
      expect(const LibrarySticker(identifier: '1', shelf: 'saved', mimeType: 'image/png', longestSide: 100).fileExtension, 'png');
      expect(const LibrarySticker(identifier: '1', shelf: 'saved', mimeType: 'image/heic', longestSide: 100).fileExtension, 'heic');
      expect(const LibrarySticker(identifier: '1', shelf: 'saved', mimeType: 'application/octet-stream', longestSide: 100).fileExtension, 'png');
      expect(const LibrarySticker(identifier: '1', shelf: 'saved', mimeType: '', longestSide: 100).fileExtension, 'png');
    });

    test('tryFromMap rejects malformed inputs without throwing and parses valid maps', () {
      expect(LibrarySticker.tryFromMap(null), isNull);
      expect(LibrarySticker.tryFromMap('string'), isNull);
      expect(LibrarySticker.tryFromMap(42), isNull);
      expect(LibrarySticker.tryFromMap({'shelf': 'saved'}), isNull);
      expect(LibrarySticker.tryFromMap({'identifier': 123}), isNull);
      // Valid identifier, corrupt field type -> caught internally
      expect(LibrarySticker.tryFromMap({'identifier': 'stk-bad', 'shelf': 999}), isNull);

      final parsed = LibrarySticker.tryFromMap({'identifier': 'stk-ok', 'shelf': 'saved'});
      expect(parsed, isNotNull);
      expect(parsed!.identifier, 'stk-ok');
      expect(parsed.isSaved, isTrue);
    });

    test('toMap round-trips cleanly through fromMap', () {
      const original = LibrarySticker(
        identifier: 'stk-rt',
        shelf: 'saved',
        name: 'Dog',
        accessibilityName: 'Corgi puppy',
        mimeType: 'image/heic',
        longestSide: 450.0,
      );
      final restored = LibrarySticker.fromMap(original.toMap());
      expect(restored.identifier, original.identifier);
      expect(restored.shelf, original.shelf);
      expect(restored.name, original.name);
      expect(restored.accessibilityName, original.accessibilityName);
      expect(restored.mimeType, original.mimeType);
      expect(restored.longestSide, original.longestSide);
    });
  });

  group('SharedNameAndPhoto', () {
    test('selects native contact over non-native contact and resolves label chain', () {
      final serverContact = ContactV2(
        displayName: 'Server Alice',
        nativeContactId: 'server-1',
        isNative: false,
      );
      final nativeContact = ContactV2(
        displayName: 'Device Alice',
        nativeContactId: 'native-1',
        isNative: true,
      );
      final handle = Handle(
        address: 'alice@example.com',
        contacts: [serverContact, nativeContact],
      );

      final shared = SharedNameAndPhoto(handle, 'Suggested Alice', null);
      expect(shared.contact, same(nativeContact));
      expect(shared.isNewContact, isFalse);
      expect(shared.photoHash, isNull);
      expect(shared.label, 'Device Alice');
    });

    test('marks handle with only non-native contact as new contact and falls back to shared name then handle', () {
      final serverOnly = Handle(
        address: 'bob@example.com',
        contacts: [ContactV2(displayName: 'Server Bob', nativeContactId: 's-1', isNative: false)],
      );

      final withSuggestion = SharedNameAndPhoto(serverOnly, 'Bob S.', null);
      expect(withSuggestion.contact, isNull);
      expect(withSuggestion.isNewContact, isTrue);
      expect(withSuggestion.label, 'Bob S.');

      final withoutSuggestion = SharedNameAndPhoto(serverOnly, null, null);
      expect(withoutSuggestion.isNewContact, isTrue);
      expect(withoutSuggestion.label, 'Server Bob');

      final bareHandle = Handle(address: 'carol@example.com');
      final bareShared = SharedNameAndPhoto(bareHandle, null, null);
      expect(bareShared.isNewContact, isTrue);
      expect(bareShared.label, 'carol@example.com');
    });

    test('computes deterministic MD5 photoHash from avatar bytes', () {
      final handle = Handle(address: 'dave@example.com');
      final bytesA = Uint8List.fromList([1, 2, 3, 4, 5]);
      final bytesB = Uint8List.fromList([1, 2, 3, 4, 6]);

      final a1 = SharedNameAndPhoto(handle, 'Dave', bytesA);
      final a2 = SharedNameAndPhoto(handle, 'Dave', Uint8List.fromList([1, 2, 3, 4, 5]));
      final b = SharedNameAndPhoto(handle, 'Dave', bytesB);

      expect(a1.photoHash, md5.convert(bytesA).toString());
      expect(a1.photoHash, a2.photoHash);
      expect(a1.photoHash, isNot(b.photoHash));
    });
  });

  group('FaceTimeCall & FaceTimeException', () {
    test('FaceTimeCall.fromMap parses full payload and defaults isVideo to true', () {
      final full = FaceTimeCall.fromMap({
        'call_uuid': 'call-123',
        'status': 'ringing',
        'is_video': false,
        'address': '+15551234567',
        'group_uuid': 'grp-456',
      });
      expect(full.callUuid, 'call-123');
      expect(full.status, 'ringing');
      expect(full.isVideo, isFalse);
      expect(full.address, '+15551234567');
      expect(full.groupUuid, 'grp-456');

      final minimal = FaceTimeCall.fromMap({'call_uuid': 'call-789'});
      expect(minimal.callUuid, 'call-789');
      expect(minimal.isVideo, isTrue);
      expect(minimal.status, isNull);
      expect(minimal.address, isNull);
      expect(minimal.groupUuid, isNull);

      expect(() => FaceTimeCall.fromMap({}), throwsA(isA<TypeError>()));
    });

    test('FaceTimeException formats message and preserves ringing call context', () {
      const call = FaceTimeCall(callUuid: 'ring-1', status: 'ringing');
      const ex = FaceTimeException('Could not generate link', statusCode: 500, call: call);
      expect(ex.toString(), 'Could not generate link');
      expect(ex.statusCode, 500);
      expect(ex.call, same(call));
    });
  });

  group('HandleAuditResult', () {
    test('starts pending with null relinkedMessageCount and tracks remediation lifecycle', () {
      final result = HandleAuditResult(
        handleId: 42,
        address: '+15550001111',
        service: 'iMessage',
        displayLabel: '(555) 000-1111',
        hasContact: false,
        country: 'us',
      );
      expect(result.status, HandleAuditStatus.pending);
      expect(result.relinkedMessageCount, isNull);

      result.status = HandleAuditStatus.remediating;
      expect(result.status, HandleAuditStatus.remediating);

      result.status = HandleAuditStatus.repaired;
      result.relinkedMessageCount = 17;
      expect(result.status, HandleAuditStatus.repaired);
      expect(result.relinkedMessageCount, 17);
    });
  });
}
