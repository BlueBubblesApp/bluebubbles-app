import 'package:bluebubbles/database/entities/entities.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:passkit/passkit.dart';
import 'package:universal_io/io.dart';

/// Transitional filesystem / PassKit extensions on [Attachment].
/// Kept outside `lib/database/entities/` so domain DTOs stay 100% pure Dart.
/// Phase 5 will migrate widgets onto `MediaStore` / `AttachmentSource`.
final Expando<PkPass> _pkPassCache = Expando<PkPass>('pkPassCache');
final Expando<bool> _pkPassParsedCache = Expando<bool>('pkPassParsedCache');

extension AttachmentRuntimeExtensions on Attachment {
  static String get baseDirectory => FilesystemSvc.attachmentsPath;

  String get directory => "${FilesystemSvc.attachmentsPath}/$guid";

  String get path {
    if (kIsWeb) return "$directory/$transferName";
    switch (Platform.operatingSystem) {
      case "windows":
        return "$directory/${"$transferName".replaceAll(RegExp(r'[<>:"/|?*]'), "_")}";
      case "linux":
      case "macos":
        return "$directory/${"$transferName".replaceAll(RegExp(r'/'), "_")}";
      default:
        return "$directory/$transferName";
    }
  }

  String get convertedPath => "$path.$convertedExtension";

  String get legacyConvertedPath => "$path.png";

  String previewPathForQuality(int quality) => "$path.preview.q$quality.jpg";

  bool get existsOnDisk => !kIsWeb && File(path).existsSync();

  Future<bool> get existsOnDiskAsync async => !kIsWeb && await File(path).exists();

  PkPass? get pkPass {
    if (kIsWeb) return null;
    if (_pkPassParsedCache[this] == true) return _pkPassCache[this];
    if (!path.endsWith(".pkpass")) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    _pkPassParsedCache[this] = true;
    try {
      final parsed = PkPass.fromBytes(
        file.readAsBytesSync(),
        skipSignatureVerification: true,
        skipChecksumVerification: true,
      );
      _pkPassCache[this] = parsed;
      return parsed;
    } catch (_) {
      _pkPassCache[this] = null;
      return null;
    }
  }

  bool get isPkPass => pkPass != null;
}

/// Pure runtime helpers on [Message] that depend on app services rather than persistence.
extension MessageRuntimeExtensions on Message {
  /// Returns the hydrated sender [Handle] (previously fell back to synchronous ObjectBox lookup).
  Handle? getHandle() => handle;

  /// Directory where interactive app media payloads are cached locally.
  String? get interactiveMediaPath {
    if (kIsWeb || guid == null) return null;
    final dir = "${FilesystemSvc.messagesPath}/$guid";
    return dir;
  }
}

/// Pure runtime helpers on [Chat] that inspect app settings.
extension ChatRuntimeExtensions on Chat {
  /// Returns true when notifications for [message] should be suppressed according to this chat's mute settings.
  bool shouldMuteNotification(Message? message) {
    if (SettingsSvc.settings.globalTextDetection.value.isNotEmpty) {
      final keywords = SettingsSvc.settings.globalTextDetection.value.split(",").map((e) => e.trim()).toList();
      final text = message?.fullText ?? "";
      for (final keyword in keywords) {
        if (keyword.isNotEmpty && text.toLowerCase().contains(keyword.toLowerCase())) {
          return false;
        }
      }
      return true;
    }
    if (muteType == "mute") return true;
    if (muteType == "mute_individuals") {
      final individuals = muteArgs?.split(",") ?? const [];
      return individuals.contains(message?.handle?.address);
    }
    if (muteType == "temporary_mute") {
      final time = DateTime.tryParse(muteArgs ?? "");
      if (time != null && DateTime.now().toLocal().isBefore(time)) {
        return true;
      }
    }
    if (muteType == "text_detection") {
      final keywords = muteArgs?.split(",").map((e) => e.trim()).toList() ?? const [];
      final text = message?.fullText ?? "";
      for (final keyword in keywords) {
        if (keyword.isNotEmpty && text.toLowerCase().contains(keyword.toLowerCase())) {
          return false;
        }
      }
      return true;
    }
    return false;
  }
}
