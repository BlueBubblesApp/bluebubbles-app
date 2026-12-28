import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/message_actions.dart';
import 'package:bluebubbles/services/services.dart';

class MessageInterface {
  /// Every saved message of the poll first sent as [rootGuid]: its states and the votes on them, for
  /// `Poll.assemble`. See [MessageActions.loadPollThreadMessages].
  static Future<List<Message>> loadPollThread({required String rootGuid}) {
    return MessageActions.loadPollThreadMessages(rootGuid);
  }

  static Future<List<Message?>> getMessages() async {
    return await MessageActions.getMessages() ?? const [];
  }

  static Future<Message> replaceMessage({required String? oldGuid, required Map<String, dynamic> newMessageData}) {
    return MessageActions.replaceMessageEntity(oldGuid, Message.fromMap(newMessageData));
  }

  static Future<void> deleteMessage({required String guid}) {
    return MessageRepo.deleteByGuid(guid);
  }

  static Future<void> softDeleteMessage({required String guid}) {
    return MessageRepo.softDelete(guid, DateTime.now().toUtc());
  }

  static Future<Map<String, dynamic>> fetchAssociatedMessagesAsync({
    required String messageGuid,
    required int? messageId,
    String? threadOriginatorGuid,
  }) {
    return MessageActions.fetchAssociatedMessagesAsync({
      'messageGuid': messageGuid,
      'messageId': messageId,
      'threadOriginatorGuid': threadOriginatorGuid,
    });
  }

  static Future<Message?> saveMessageAsync({
    required Map<String, dynamic> messageData,
    Map<String, dynamic>? chatData,
    required bool updateIsBookmarked,
  }) {
    return MessageActions.saveMessageEntity(
      Message.fromMap(messageData),
      chat: chatData != null ? Chat.fromMap(chatData) : null,
      updateIsBookmarked: updateIsBookmarked,
    );
  }

  static Future<Message?> findOneAsync({String? guid, String? associatedMessageGuid}) {
    return MessageActions.findOneEntity(guid: guid, associatedMessageGuid: associatedMessageGuid);
  }

  static Future<List<Message>> findAsync({String? conditionJson}) async {
    final rows = await AppDb.select(AppDb.messagesTable).get();
    if (rows.isEmpty) return const [];
    return MessageRepo.findManyByIds(rows.map((r) => r.id).toList());
  }

  /// Re-links any message whose `handleId` matches [handleId] (the sender's
  /// server-side ROWID) to the local handle [localHandleId].
  static Future<int> relinkMessagesToHandle({required int handleId, required int localHandleId}) {
    return MessageActions.relinkMessagesToHandle({'handleId': handleId, 'localHandleId': localHandleId});
  }
}
