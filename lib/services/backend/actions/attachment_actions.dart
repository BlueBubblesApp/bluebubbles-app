import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_io/io.dart';

/// A file or directory to move once the transaction that renamed its attachment has committed
typedef RekeyedFileMove = ({String from, String to});

class AttachmentActions {
  /// Renames rows still saved under an attachment's [Attachment.originalGuid] to the guid the server now serves, so
  /// the guid lookups that follow find them. Call before matching incoming attachments by guid. A row saved under
  /// both guids is the same attachment twice, so the old one is removed.
  ///
  /// Returns the files to move to the new guids: pass them to [moveRekeyedFiles] after the transaction commits, so a
  /// rollback can't leave a file where its row doesn't point.
  static Future<List<RekeyedFileMove>> adoptRekeyedGuids(Iterable<Attachment> incoming) async {
    final renamed = {
      for (final a in incoming)
        if (a.guid != null && a.originalGuid != null && a.originalGuid != a.guid) a.originalGuid!: a.guid!,
    };
    if (renamed.isEmpty) return const [];

    final stale = await AttachmentRepo.findByGuids(renamed.keys.toList());
    if (stale.isEmpty) return const [];

    final targetGuids = stale.map((r) => renamed[r.guid]!).toSet().toList();
    final existingTargets = {
      for (final a in await AttachmentRepo.findByGuids(targetGuids))
        if (a.guid != null) a.guid!: a,
    };

    final moves = <RekeyedFileMove>[];
    for (final row in stale) {
      final oldGuid = row.guid;
      if (oldGuid == null) continue;
      final newGuid = renamed[oldGuid]!;
      final current = existingTargets[newGuid];
      if (current != null) {
        if (!kIsWeb && !File(current.path).existsSync()) {
          moves.add((from: row.path, to: current.path));
        }
        continue;
      }
      final from = row.directory;
      final renamedRow = row.copyWith(guid: newGuid);
      moves.add((from: from, to: renamedRow.directory));
    }

    await AttachmentRepo.adoptRekeyedGuids(renamed);
    return moves;
  }

  /// Moves the files [adoptRekeyedGuids] renamed the rows of. Nothing is overwritten, and a file that can't move
  /// downloads again under its new guid.
  static void moveRekeyedFiles(List<RekeyedFileMove> moves) {
    if (kIsWeb || moves.isEmpty) return;
    for (final move in moves) {
      try {
        final type = FileSystemEntity.typeSync(move.from);
        final taken = FileSystemEntity.typeSync(move.to) != FileSystemEntityType.notFound;
        if (type == FileSystemEntityType.notFound || taken) continue;
        if (type == FileSystemEntityType.directory) {
          Directory(move.from).renameSync(move.to);
        } else {
          File(move.to).parent.createSync(recursive: true);
          File(move.from).renameSync(move.to);
        }
      } catch (e) {
        Logger.warn("Couldn't move ${move.from} to ${move.to}", error: e, tag: "AttachmentActions");
      }
    }
  }

  static Future<Attachment?> findOne(String guid) {
    return AttachmentRepo.findByGuid(guid);
  }

  static Future<int> saveAttachmentAsync(dynamic data) async {
    final attachmentData = data['attachmentData'] as Map<String, dynamic>;
    final messageData = data['messageData'] as Map<String, dynamic>?;

    final attachment = Attachment.fromMap(attachmentData);
    final moves = await adoptRekeyedGuids([attachment]);

    if (messageData != null) {
      final message = Message.fromMap(messageData);
      if (message.id != null) {
        attachment.messageId = message.id;
      }
    }

    final saved = await AttachmentRepo.upsertAttachment(attachment);
    moveRekeyedFiles(moves);
    return saved.id!;
  }

  static Future<void> bulkSaveAttachmentsAsync(dynamic data) async {
    final mapData = data['mapData'] as Map<Map<String, dynamic>, List<Map<String, dynamic>>>;

    final attachments = <Attachment>[];
    for (final entry in mapData.entries) {
      final message = Message.fromMap(entry.key);
      for (final raw in entry.value) {
        final attachment = Attachment.fromMap(raw);
        if (attachment.messageId == null && message.id != null) {
          attachment.messageId = message.id;
        }
        attachments.add(attachment);
      }
    }

    if (attachments.isEmpty) return;

    final moves = await adoptRekeyedGuids(attachments);
    await AttachmentRepo.bulkUpsertAttachments(attachments);
    moveRekeyedFiles(moves);
  }

  static Future<int> replaceAttachmentAsync(dynamic data) async {
    final oldGuid = data['oldGuid'] as String;
    final newAttachmentData = data['newAttachmentData'] as Map<String, dynamic>;
    final newAttachment = Attachment.fromMap(newAttachmentData);

    final replaced = await AttachmentRepo.replaceAttachment(oldGuid, newAttachment);
    if (replaced == null) {
      throw Exception("Old GUID ($oldGuid) does not exist!");
    }
    return replaced.id!;
  }

  static Future<int?> findOneAttachmentAsync(dynamic data) async {
    final guid = data['guid'] as String;
    final result = await AttachmentRepo.findByGuid(guid);
    return result?.id;
  }

  static Future<List<int>> findAttachmentsAsync(dynamic data) async {
    final queryDescriptorMap = data['queryDescriptor'] as Map<String, dynamic>?;
    final descriptor = queryDescriptorMap != null ? AttachmentQueryDescriptor.fromMap(queryDescriptorMap) : null;

    final query = AppDb.select(AppDb.attachmentsTable);
    if (descriptor != null) {
      final expr = descriptor.buildExpression(AppDb.attachmentsTable);
      if (expr != null) {
        query.where((_) => expr);
      }
    }

    final rows = await query.get();
    return rows.map((r) => r.id).toList();
  }

  static Future<void> deleteAttachmentAsync(dynamic data) async {
    final guid = data['guid'] as String;
    await AttachmentRepo.deleteByGuid(guid);
  }
}
