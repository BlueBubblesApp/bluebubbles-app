import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

/// Catches up on Send Later messages that were changed, sent or canceled while this device wasn't listening.
///
/// The server doesn't repeat those events, and an incremental sync can't find a canceled message, whose row is gone,
/// or always one that only changed its schedule. So after a sync, each message stored as pending is looked up by GUID.
class SendLaterReconciler {
  static const String _tag = 'SendLaterReconciler';
  static const String _withQuery = 'attachments,attributedBody,messageSummaryInfo,payloadData';

  static bool _running = false;

  /// Looks up every pending message and applies what the server has, through the same path as a live update.
  static Future<void> run() async {
    if (kIsWeb || _running || !GetIt.I.isRegistered<IncomingMessageHandler>()) return;
    _running = true;
    try {
      for (final stored in _pendingMessages()) {
        final chat = stored.chat.target;
        if (chat == null) continue;
        final update = await lookUp(
          stored,
          chat,
          fetch: (guid) => HttpSvc.message.fetchOne(guid, withQuery: _withQuery),
        );
        if (update != null) await IncomingMsgHandler.handle(update);
      }
    } catch (e, s) {
      Logger.warn('Failed to check pending Send Later messages', error: e, trace: s, tag: _tag);
    } finally {
      _running = false;
    }
  }

  static List<Message> _pendingMessages() {
    final query = Database.messages
        .query(Message_.scheduleType.equals(Message.sendLaterType) & Message_.dateDeleted.isNull())
        .build();
    final messages = query.find();
    query.close();
    return messages.where((m) => m.isPendingSendLater).toList();
  }

  /// The update [stored] needs according to the server: its copy of the message, or a cancellation when it says there
  /// is no such message. Null when nothing changed, and when it couldn't be asked: a network error, a timeout or any
  /// other status says nothing about the message.
  @visibleForTesting
  static Future<IncomingPayload?> lookUp(
    Message stored,
    Chat chat, {
    required Future<Response> Function(String guid) fetch,
  }) async {
    final Message copy;
    var attachments = const <Attachment>[];
    try {
      final response = await fetch(stored.guid!);
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      if (data is! Map || data['guid'] != stored.guid) return null;
      copy = Message.fromMap(data.cast<String, dynamic>());
      if (copy.error > 0) copy.errorMessage = serverErrorMessage(copy.error);
      attachments = ((data['attachments'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
          .toList();
      if (_sameSchedule(stored, copy)) return null;
    } catch (e) {
      final refusal = ServerRefusal.from(e);
      // Only the server's own 404 counts. One without its message comes from something in front of it, such as a tunnel
      // that's down.
      if (refusal.statusCode != 404 || refusal.message == null) {
        Logger.info(
          'Could not check a pending Send Later message, leaving it (status ${refusal.statusCode})',
          tag: _tag,
        );
        return null;
      }
      return IncomingPayload(
        type: MessageEventType.updatedMessage,
        source: MessageSource.apiResponse,
        chat: chat,
        // As the server announces a cancel: the message as last known, with the date it was deleted
        message: Message.fromMap(stored.toMap())..dateDeleted = DateTime.now(),
      );
    }
    return IncomingPayload(
      type: MessageEventType.updatedMessage,
      source: MessageSource.apiResponse,
      chat: chat,
      message: copy,
      attachments: attachments,
    );
  }

  static bool _sameSchedule(Message stored, Message copy) =>
      copy.scheduleType == stored.scheduleType &&
      copy.scheduleState == stored.scheduleState &&
      copy.dateCreated?.millisecondsSinceEpoch == stored.dateCreated?.millisecondsSinceEpoch &&
      copy.text == stored.text;
}
