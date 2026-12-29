import 'dart:typed_data';

import 'package:bluebubbles/models/handle_lookup_key.dart';
import 'package:bluebubbles/models/location_attachment_data.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServerDetails', () {
    test('versionCodeFor computes v1 feature levels accurately', () {
      expect(ServerDetails.versionCodeFor('0.2.0'), 42);
      expect(ServerDetails.versionCodeFor('1.0.0'), 100);
      expect(ServerDetails.versionCodeFor('1.6.0'), 226);
      expect(ServerDetails.versionCodeFor('1.9.0'), 289);
    });

    test('fromServerInfo & toMap/fromMap preserve fields and gate v1 vs v2 capabilities', () {
      final v1 = ServerDetails.fromServerInfo({
        'os_version': '14.5.1',
        'server_version': '1.9.7',
        'private_api': true,
        'detected_icloud': 'user@icloud.com',
        'proxy_service': 'Cloudflare',
      });

      expect(v1.isV2Server, isFalse);
      expect(v1.macOSVersion, 14);
      expect(v1.macOSMinorVersion, 5);
      expect(v1.macOSVersionString, '14.5');
      expect(v1.isMinSonoma, isTrue);
      expect(v1.isMinSequoia, isFalse);
      expect(v1.supportsRowIdSync, isTrue);
      expect(v1.supportsNameSharing, isTrue);
      expect(v1.supportsLinkScan, isFalse);
      expect(v1.supportsPolls, isFalse);
      expect(v1.supportsEmojiTapbacks, isFalse);

      final v2 = ServerDetails.fromServerInfo({
        'os_version': '26.1',
        'server_version': '2.0.0',
        'server_build_version': '2.0.0-beta.3',
        'api_versions': [1, 2],
        'private_api': true,
      });

      expect(v2.isV2Server, isTrue);
      expect(v2.isMinTahoe, isTrue);
      expect(v2.supportsPolls, isTrue);
      expect(v2.supportsEmojiTapbacks, isTrue);
      expect(v2.supportsStickerTapbacks, isTrue);
      expect(v2.supportsTextFormatting, isTrue);
      expect(v2.supportsGenmoji, isTrue);
      expect(v2.supportsLinkScan, isTrue);
      expect(v2.supportsCreateGroupChat, isTrue);

      final roundTripped = ServerDetails.fromMap(v2.toMap());
      expect(roundTripped.isV2Server, isTrue);
      expect(roundTripped.serverBuildVersion, '2.0.0-beta.3');
      expect(roundTripped.macOSVersion, 26);
    });

    test('ServerDetails.empty disables version-gated features', () {
      const empty = ServerDetails.empty();
      expect(empty.isV2Server, isFalse);
      expect(empty.minimumWebSupportedVersion, isFalse);
      expect(empty.supportsPolls, isFalse);
    });
  });

  group('Lightweight value models', () {
    test('HandleLookupKey and LocationAttachmentData store fields faithfully', () {
      const key = HandleLookupKey('+15550001111', 'iMessage');
      expect(key.address, '+15550001111');
      expect(key.service, 'iMessage');

      final loc = LocationAttachmentData(
        guid: 'loc-1',
        fileName: 'pin.loc.vcf',
        bytes: Uint8List.fromList([1, 2, 3]),
        title: 'Coffee Shop',
      );
      expect(loc.guid, 'loc-1');
      expect(loc.bytes.length, 3);
      expect(loc.mapImageUrl, isNull);
    });
  });
}
