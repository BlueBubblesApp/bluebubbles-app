import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/extensions/entity_extensions.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    setCapabilitiesForTesting(null);
  });

  group('DatabaseStorageEngine', () {
    test('parses persisted keys exactly and exposes display metadata', () {
      expect(DatabaseStorageEngine.fromKey('drift'), DatabaseStorageEngine.drift);
      expect(DatabaseStorageEngine.fromKey('objectbox'), DatabaseStorageEngine.objectbox);
      expect(DatabaseStorageEngine.fromKey('DRIFT'), isNull);
      expect(DatabaseStorageEngine.fromKey(null), isNull);
      expect(DatabaseStorageEngine.fromKey('postgres'), isNull);
      expect(DatabaseStorageEngine.drift.key, 'drift');
      expect(DatabaseStorageEngine.objectbox.shortName, 'ObjectBox');
    });
  });

  group('AttachmentRuntimeExtensions on Web (no local filesystem)', () {
    test('baseDirectory, directory, path, existsOnDisk, and pkPass never touch FilesystemSvc on Web', () async {
      setCapabilitiesForTesting(PlatformCapabilities.web());

      final att = Attachment(guid: 'att-web-1', transferName: 'image.heic', mimeType: 'image/heic');

      expect(AttachmentRuntimeExtensions.baseDirectory, 'attachments');
      expect(att.directory, 'attachments/att-web-1');
      expect(att.path, 'attachments/att-web-1/image.heic');
      expect(att.convertedPath, 'attachments/att-web-1/image.heic.jpg');
      expect(att.previewPathForQuality(75), 'attachments/att-web-1/image.heic.preview.q75.jpg');
      expect(att.existsOnDisk, isFalse);
      expect(await att.existsOnDiskAsync, isFalse);
      expect(att.pkPass, isNull);
      expect(att.isPkPass, isFalse);
    });
  });
}
