import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';

/// Persistence contract for [Attachment] records.
abstract interface class AttachmentRepository {
  /// Looks up an attachment by primary key [id].
  Future<Attachment?> findById(int id);

  /// Looks up an attachment by unique [guid].
  Future<Attachment?> findByGuid(String guid);

  /// Batch-fetches attachments matching any guid in [guids].
  Future<List<Attachment>> findByGuids(List<String> guids);

  /// Returns attachments matching [descriptor] (or all attachments when [descriptor] is null or empty).
  Future<List<Attachment>> findByDescriptor(AttachmentQueryDescriptor? descriptor);

  /// Returns primary keys of attachments matching [descriptor] (or all IDs when [descriptor] is null or empty).
  Future<List<int>> findIdsByDescriptor(AttachmentQueryDescriptor? descriptor);

  /// Returns all attachments belonging to [messageId], ordered by `id ASC`.
  Future<List<Attachment>> findByMessageId(int messageId);

  /// Batch-fetches attachments for [messageIds], grouped by `messageId` and ordered by `id ASC`.
  Future<Map<int, List<Attachment>>> findByMessageIds(List<int> messageIds);

  /// Returns attachments belonging to non-deleted messages in [chatId], optionally filtered by
  /// [mimeTypePrefix] (e.g. `'image/'`, `'video/'`), ordered newest message first, with parent [Attachment.message] hydrated.
  Future<List<Attachment>> findForChat(int chatId, {String? mimeTypePrefix, int? limit, int? offset});

  /// Inserts or updates [attachment] (matched by `guid`, or `id` when `guid` is null) and returns
  /// the saved [Attachment] with its assigned `id`.
  Future<Attachment> upsertAttachment(Attachment attachment);

  /// Upserts [attachments] inside a single transaction, preserving existing `messageId` links when omitted
  /// on incoming updates and assigning each attachment's persisted `id`.
  Future<List<Attachment>> bulkUpsertAttachments(List<Attachment> attachments);

  /// Replaces the persisted attachment row with [oldGuid] (e.g. a `temp-...` guid) in-place with [replacement].
  Future<Attachment?> replaceAttachment(String oldGuid, Attachment replacement);

  /// Renames persisted attachment rows still stored under an old guid in [oldToNewGuid] to their new guid.
  Future<Map<String, String>> adoptRekeyedGuids(Map<String, String> oldToNewGuid);

  /// Marks the attachment identified by [guid] as downloaded or not downloaded.
  Future<void> markDownloaded(String guid, bool isDownloaded);

  /// Permanently deletes the attachment identified by [guid].
  Future<void> deleteByGuid(String guid);

  /// Permanently deletes all attachments with primary keys in [ids].
  Future<void> deleteByIds(List<int> ids);
}
