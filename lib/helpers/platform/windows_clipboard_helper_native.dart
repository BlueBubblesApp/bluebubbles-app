import 'dart:io' show Platform;

import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:win32/win32.dart' show CloseClipboard, EmptyClipboard, OpenClipboard;

/// Empties the Windows clipboard before writing replacement formats.
/// Another app can hold the clipboard open briefly, so this retries a few times.
Future<void> emptyWindowsClipboard() async {
  if (!Platform.isWindows) return;
  for (int attempt = 0; attempt < 5; attempt++) {
    if (OpenClipboard(null).value) {
      EmptyClipboard();
      CloseClipboard();
      return;
    }
    await Future.delayed(const Duration(milliseconds: 5));
  }
  Logger.warn("Couldn't empty the clipboard, what was on it may stay next to the new files");
}
