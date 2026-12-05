import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/models/models.dart' show Poll, PollMessage;
import 'package:get/get.dart';

/// A poll's reactive state across every state it was re-sent in: its choices and each participant's vote, as [poll].
///
/// Owned by `MessagesService` (`getOrCreatePollState`), which loads the poll's saved messages once when it's created
/// and then applies each message of it the message flows bring (socket, push, sync, and votes being sent). A
/// message's payload is read as it's applied ([PollMessage.read]), so widgets only read [poll].
class PollState {
  PollState(this.rootGuid);

  /// The poll's first message, which every message of it links to
  final String rootGuid;

  /// The poll as it stands. Null until a state of it is applied.
  final Rxn<Poll> poll = Rxn<Poll>();

  /// One copy of each message of the poll, by GUID
  final Map<String, PollMessage> _messages = {};

  /// Whether [guid] is a state of this poll, which a vote can name
  bool hasState(String guid) => _messages[guid]?.isState ?? false;

  /// Applies [messages] of this poll: new ones, or later copies of ones it has. A copy that came without its payload
  /// keeps what the earlier copy's said. [replacing] is the temp GUID a sent vote had before its real one.
  ///
  /// [fromDatabase] is the load when this state is created: what's already here came later through the message flows,
  /// so a saved copy only fills in a payload it came without, and a vote still sending (a temp GUID) comes only from
  /// the flow that sends it.
  void updateMessagesInternal(Iterable<Message> messages, {String? replacing, bool fromDatabase = false}) {
    var changed = replacing != null && _messages.remove(replacing) != null;
    for (final message in messages) {
      final guid = message.guid;
      if (guid == null || (fromDatabase && guid.startsWith("temp"))) continue;
      final read = PollMessage.read(message);
      final existing = _messages[guid];
      _messages[guid] = existing == null
          ? read
          : fromDatabase
          ? read.updatedBy(existing)
          : existing.updatedBy(read);
      changed = true;
    }
    if (changed) _refresh();
  }

  /// Drops the message [guid] (a deleted message, or a vote that failed and was taken away)
  void removeMessageInternal(String guid) {
    if (_messages.remove(guid) != null) _refresh();
  }

  void _refresh() => poll.value = Poll.assemble(_messages.values);
}
