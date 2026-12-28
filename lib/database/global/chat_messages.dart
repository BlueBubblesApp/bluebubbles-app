import 'package:bluebubbles/database/models.dart';

class ChatMessages {
  final Map<String, Message> _messages = {};
  final Map<String, Message> _reactions = {};
  final Map<String, Attachment> _attachments = {};
  final Map<String, Map<String, Message>> _threads = {};
  final Map<String, Map<String, Message>> _edits = {};

  bool get isEmpty => _messages.isEmpty;
  bool get isNotEmpty => _messages.isNotEmpty;
  List<Message> get messages => _messages.values.toList();
  List<Message> get reactions => _reactions.values.toList();
  List<Attachment> get attachments => _attachments.values.toList();
  List<Message> threads(String originatorGuid, int originatorPart, {bool returnOriginator = true}) =>
      threadsForParts(originatorGuid, [originatorPart], returnOriginator: returnOriginator);

  /// Returns replies whose [Message.normalizedThreadPart] matches any value in
  /// [originatorParts], plus the originator when [returnOriginator] is true.
  List<Message> threadsForParts(String originatorGuid, Iterable<int> originatorParts, {bool returnOriginator = true}) {
    final partIds = originatorParts.toSet();
    return _threads[originatorGuid]?.values
            .where(
              (e) =>
                  (partIds.contains(e.normalizedThreadPart) && e.guid != originatorGuid) ||
                  (returnOriginator ? e.guid == originatorGuid : false),
            )
            .toList() ??
        [];
  }

  void addMessages(List<Message> __messages) {
    for (Message m in __messages) {
      if (m.isReaction) {
        // add reactions
        _reactions[m.guid!] = m;
      } else {
        // add regular texts
        _messages[m.guid!] = m;
      }
      if (m.threadOriginatorGuid != null && !m.guid!.startsWith("temp") && !m.isReaction) {
        // add threaded messages
        _threads[m.threadOriginatorGuid!] ??= {};
        _threads[m.threadOriginatorGuid]![m.guid!] = m;
      }
      if (_threads.keys.contains(m.guid)) {
        // add thread 'originator'
        _threads[m.guid]![m.guid!] = m;
      }
      _attachments.addEntries(m.attachments.where((e) => e.guid != null).map((e) => MapEntry(e.guid!, e)));
    }
  }

  void removeMessage(String guid) {
    _messages.remove(guid);
    _reactions.remove(guid);
    final result = _threads.remove(guid);
    if (result == null) {
      for (Map element in _threads.values) {
        element.remove(guid);
      }
    }
    final result2 = _edits.remove(guid);
    if (result2 == null) {
      for (Map element in _edits.values) {
        element.remove(guid);
      }
    }
  }

  void removeAttachments(Iterable<String> guids) {
    for (String s in guids) {
      _attachments.remove(s);
    }
  }

  void addThreadOriginator(Message m) {
    _threads[m.guid!] ??= {};
    _threads[m.guid]![m.guid!] = m;
  }

  Message? getMessage(String guid) {
    return _messages[guid] ?? _reactions[guid];
  }

  Attachment? getAttachment(String guid) {
    return _attachments[guid];
  }

  // It isn't guaranteed that the thread originator will be in the regular
  // messages list, in case it is much older than the currently loaded messages.
  // Prefer to use this method to find originator.
  Message? getThreadOriginator(String guid) {
    final fromOriginatorList = _threads[guid]?[guid];
    if (fromOriginatorList == null) {
      final message = getMessage(guid);
      if (message != null) addThreadOriginator(message);
      return message;
    } else {
      return fromOriginatorList;
    }
  }

  /// The message before [message] in its thread (the originator for the first reply), or null if there's none.
  /// [message] doesn't have to be in the thread: one still sending (temp GUID) isn't added until it's confirmed.
  Message? getPreviousReply(String threadGuid, int threadPart, Message message) {
    Message? previous;
    for (final m in threads(threadGuid, threadPart)) {
      if (m.guid == message.guid || Message.sort(m, message, descending: false) >= 0) continue;
      if (previous == null || Message.sort(m, previous, descending: false) > 0) previous = m;
    }
    return previous;
  }

  void flush() {
    _messages.clear();
    _reactions.clear();
    _attachments.clear();
    _threads.clear();
    _edits.clear();
  }
}
