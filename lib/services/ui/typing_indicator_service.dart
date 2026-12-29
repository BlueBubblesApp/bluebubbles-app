import 'package:bluebubbles/services/services.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
TypingIndicatorService get TypingIndicatorSvc => GetIt.I<TypingIndicatorService>();

class TypingIndicatorService extends GetxController {
  String? _activeTypingChatGuid;

  bool get isTyping => _activeTypingChatGuid != null;

  Future<void> startTyping(String chatGuid) async {
    _activeTypingChatGuid = chatGuid;
    await HttpSvc.chat.startTyping(chatGuid);
  }

  Future<void> stopTyping(String chatGuid) async {
    if (_activeTypingChatGuid == chatGuid) _activeTypingChatGuid = null;
    await HttpSvc.chat.stopTyping(chatGuid);
  }

  /// Stops the active typing indicator for any chat.
  /// Called by LifecycleService before the app backgrounds.
  Future<void> stopAllTyping() async {
    if (_activeTypingChatGuid == null) return;
    final guid = _activeTypingChatGuid!;
    _activeTypingChatGuid = null;
    await HttpSvc.chat.stopTyping(guid);
  }
}
