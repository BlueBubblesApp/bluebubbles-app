import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/ui/chat/chats_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:universal_io/io.dart';

/// Records whether the server would be told, instead of writing to the database.
class _RecordingChat extends Chat {
  _RecordingChat() : super(guid: 'test-chat');

  final List<bool> toldServer = [];

  @override
  Future<Chat> toggleHasUnreadAsync(bool hasUnread,
      {bool force = false, bool clearLocalNotifications = true, bool privateMark = true, int? readBefore}) async {
    if (force) toldServer.add(privateMark);
    return this;
  }
}

void main() {
  setUp(() {
    GetIt.I.registerSingleton(FilesystemService()..appDocDir = Directory.systemTemp);
    GetIt.I.registerSingleton(SettingsService()..settings = Settings());
  });
  tearDown(GetIt.I.reset);

  test("an open chat doesn't answer the server's read report with another read request", () async {
    final service = ChatsService()..headless = true;
    final chat = _RecordingChat();
    final state = ChatState(chat)..updateActiveAndAliveInternal(true);
    service.chatStates[chat.guid] = state;
    expect(service.isChatActive(chat.guid), isTrue);

    // The server's own report, as ActionHandler passes it on
    await service.setChatHasUnread(chat, false, force: true, privateMark: false);
    // Opening the chat, or a new message arriving in it, still tells the server
    await service.setChatHasUnread(chat, false, force: true);

    expect(chat.toldServer, [false, true]);
  });
}
