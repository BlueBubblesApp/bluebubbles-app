import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/attachment_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';

Future<List<Attachment>> syncAttachments(List<Attachment> attachments) async {
  AttachmentActions.moveRekeyedFiles(await AttachmentActions.adoptRekeyedGuids(attachments));
  final inputAttachmentGuids = attachments.map((element) => element.guid).nonNulls.toList();
  if (inputAttachmentGuids.isEmpty) return attachments;

  final existingAttachments = await AttachmentRepo.findByGuids(inputAttachmentGuids);
  final existingByGuid = {for (final a in existingAttachments) a.guid: a};

  final toUpsert = <Attachment>[];
  for (final attachment in attachments) {
    final existing = existingByGuid[attachment.guid];
    if (existing != null) {
      toUpsert.add(Attachment.merge(attachment, existing));
    } else {
      toUpsert.add(attachment);
    }
  }

  await AttachmentRepo.bulkUpsertAttachments(toUpsert);

  final syncedAttachments = await AttachmentRepo.findByGuids(inputAttachmentGuids);
  for (var i = 0; i < attachments.length; i++) {
    final synced = syncedAttachments.firstWhereOrNull((e) => e.guid == attachments[i].guid);
    if (synced == null) continue;
    attachments[i] = Attachment.merge(attachments[i], synced);
  }

  return attachments;
}

Future<List<Message>> syncMessages(Chat c, List<Message> messages) async {
  final inputMessageGuids = messages.map((element) => element.guid).nonNulls.toList();
  if (inputMessageGuids.isEmpty) return messages;

  final existingMessages = await MessageRepo.findByGuids(inputMessageGuids);
  final existingByGuid = {for (final m in existingMessages) m.guid: m};

  final toUpsert = <Message>[];
  for (final message in messages) {
    final existing = existingByGuid[message.guid];
    final merged = existing != null ? Message.mergeOnto(message, existing) : message;
    merged.chat = c;
    merged.chatId = c.id;
    toUpsert.add(merged);
  }

  int tries = 0;
  bool success = false;
  dynamic lastError;
  StackTrace? stackTrace;
  while (tries < 3) {
    try {
      await MessageRepo.bulkUpsertMessages(toUpsert);
      final syncedMessages = await MessageRepo.findByGuids(inputMessageGuids);
      for (var i = 0; i < messages.length; i++) {
        final synced = syncedMessages.firstWhereOrNull((e) => e.guid == messages[i].guid);
        if (synced == null) continue;
        messages[i] = Message.mergeOnto(messages[i], synced);
        messages[i].chat = c;
        messages[i].chatId = c.id;
      }
      success = true;
      break;
    } catch (ex, stack) {
      lastError = ex;
      stackTrace = stack;
      tries += 1;
      Logger.warn("Failed to match messages to chats, retrying... (Attempt $tries)", error: ex, trace: stackTrace);
    }
  }

  if (!success) {
    Logger.error(
      "Failed to match messages to chats after 3 attempts, skipping...",
      error: lastError,
      trace: stackTrace,
    );
  } else {
    Logger.debug("Successfully matched messages to chats after ${tries + 1} attempts!");
  }

  return messages;
}
