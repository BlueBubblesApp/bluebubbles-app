import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/services/backend/actions/attachment_actions.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_io/io.dart';

class AttachmentInterface {
  static Future<Attachment> saveAttachmentAsync({
    required Map<String, dynamic> attachmentData,
    Map<String, dynamic>? messageData,
    bool hydrateMessage = true,
  }) async {
    final attachment = Attachment.fromMap(attachmentData);
    final moves = await AttachmentActions.adoptRekeyedGuids([attachment]);

    if (messageData != null) {
      final message = Message.fromMap(messageData);
      if (message.id != null) {
        attachment.messageId = message.id;
      }
    }

    final saved = await AttachmentRepo.upsertAttachment(attachment);
    AttachmentActions.moveRekeyedFiles(moves);

    if (hydrateMessage && saved.messageId != null && saved.message == null) {
      saved.message = await MessageRepo.findById(saved.messageId!);
    }

    return saved;
  }

  static Future<void> bulkSaveAttachmentsAsync({
    required Map<Map<String, dynamic>, List<Map<String, dynamic>>> mapData,
  }) {
    return AttachmentActions.bulkSaveAttachmentsAsync({'mapData': mapData});
  }

  static Future<Attachment> replaceAttachmentAsync({
    required String oldGuid,
    required Map<String, dynamic> newAttachmentData,
    bool hydrateMessage = true,
  }) async {
    final newAttachment = Attachment.fromMap(newAttachmentData);
    final replaced = await AttachmentRepo.replaceAttachment(oldGuid, newAttachment);
    if (replaced == null) {
      throw Exception('Old GUID ($oldGuid) does not exist!');
    }

    if (hydrateMessage && replaced.messageId != null && replaced.message == null) {
      replaced.message = await MessageRepo.findById(replaced.messageId!);
    }

    return replaced;
  }

  /// Replaces a temp attachment with the server-confirmed [newAttachment] in Drift
  /// and renames its on-disk directory (and inner file if `transferName` changed).
  static Future<Attachment> replaceAttachmentWithDiskRename(String oldGuid, Attachment newAttachment) async {
    final existing = await AttachmentRepo.findByGuid(oldGuid);
    if (existing == null) {
      throw Exception('Old GUID ($oldGuid) does not exist!');
    }

    final updated = await AttachmentRepo.replaceAttachment(oldGuid, newAttachment);
    if (updated == null) {
      throw Exception('Old GUID ($oldGuid) does not exist!');
    }

    if (!kIsWeb && newAttachment.guid != null && oldGuid != newAttachment.guid) {
      final oldDir = Directory('${FilesystemSvc.attachmentsPath}/$oldGuid');
      if (oldDir.existsSync()) {
        final newDirPath = '${FilesystemSvc.attachmentsPath}/${newAttachment.guid}';
        if (!Directory(newDirPath).existsSync()) {
          await oldDir.rename(newDirPath);
        }
        if (newAttachment.transferName != null) {
          final expectedPath = newAttachment.path;
          if (!File(expectedPath).existsSync()) {
            final files = Directory(newDirPath).listSync().whereType<File>().toList();
            if (files.isNotEmpty) {
              await files.first.rename(expectedPath);
            }
          }
        }
      }
    }

    newAttachment.id = updated.id;
    newAttachment.width = updated.width;
    newAttachment.height = updated.height;
    newAttachment.metadata = updated.metadata;
    newAttachment.exif = updated.exif;
    newAttachment.isDownloaded = updated.isDownloaded;
    return newAttachment;
  }

  static Future<Attachment?> findOneAttachmentAsync({required String guid, bool hydrateMessage = true}) async {
    final attachment = await AttachmentRepo.findByGuid(guid);
    if (attachment == null) return null;

    if (hydrateMessage && attachment.messageId != null && attachment.message == null) {
      attachment.message = await MessageRepo.findById(attachment.messageId!);
    }

    return attachment;
  }

  static Future<List<Attachment>> findAttachmentsAsync({
    AttachmentQueryDescriptor? queryDescriptor,
    bool hydrateMessage = true,
  }) async {
    final query = AppDb.select(AppDb.attachmentsTable);
    if (queryDescriptor != null) {
      final expr = queryDescriptor.buildExpression(AppDb.attachmentsTable);
      if (expr != null) {
        query.where((_) => expr);
      }
    }

    final rows = await query.get();
    final attachments = [for (final row in rows) attachmentFromRow(row)];

    if (hydrateMessage && attachments.isNotEmpty) {
      final messageIds = <int>{for (final a in attachments) ?a.messageId}.toList();
      if (messageIds.isNotEmpty) {
        final messages = await MessageRepo.findManyByIds(messageIds);
        final byId = {
          for (final m in messages)
            if (m.id != null) m.id!: m,
        };
        for (final a in attachments) {
          if (a.messageId != null) {
            a.message = byId[a.messageId!];
          }
        }
      }
    }

    return attachments;
  }

  static Future<void> deleteAttachmentAsync({required String guid}) {
    return AttachmentRepo.deleteByGuid(guid);
  }
}
