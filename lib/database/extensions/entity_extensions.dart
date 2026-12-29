import 'package:bluebubbles/database/entities/entities.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:passkit/passkit.dart';
import 'package:universal_io/io.dart';

/// Transitional filesystem / PassKit extensions on [Attachment].
/// Kept outside `lib/database/entities/` so domain DTOs stay 100% pure Dart.
/// Phase 5 will migrate widgets onto `MediaStore` / `AttachmentSource`.
final Expando<PkPass> _pkPassCache = Expando<PkPass>('pkPassCache');
final Expando<bool> _pkPassParsedCache = Expando<bool>('pkPassParsedCache');

extension AttachmentRuntimeExtensions on Attachment {
  static String get baseDirectory => Capabilities.hasLocalFileSystem ? FilesystemSvc.attachmentsPath : 'attachments';

  String get directory => Capabilities.hasLocalFileSystem ? "${FilesystemSvc.attachmentsPath}/$guid" : "attachments/$guid";

  String get path {
    if (!Capabilities.hasLocalFileSystem) return "$directory/$transferName";
    if (Capabilities.isWindows) {
      return "$directory/${"$transferName".replaceAll(RegExp(r'[<>:"/|?*]'), "_")}";
    }
    if (Capabilities.isLinux || Capabilities.isMacOS) {
      return "$directory/${"$transferName".replaceAll(RegExp(r'/'), "_")}";
    }
    return "$directory/$transferName";
  }

  String get convertedPath => "$path.$convertedExtension";

  String get legacyConvertedPath => "$path.png";

  String previewPathForQuality(int quality) => "$path.preview.q$quality.jpg";

  bool get existsOnDisk => Capabilities.hasLocalFileSystem && File(path).existsSync();

  Future<bool> get existsOnDiskAsync async => Capabilities.hasLocalFileSystem && await File(path).exists();

  PkPass? get pkPass {
    if (!Capabilities.hasLocalFileSystem) return null;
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
    if (!Capabilities.hasLocalFileSystem || guid == null) return null;
    final dir = "${FilesystemSvc.messagesPath}/$guid";
    return dir;
  }

  /// Whether [incoming], another copy of this message, should replace it. The dates [isNewerThan] compares aren't
  /// enough:
  /// - A Send Later message is moved, canceled or sent without any date getting later, so its schedule decides alone.
  /// - An equally recent copy can have fields this one lacks (a push copy saved first).
  /// - An iMessage app turn becomes type 3 when a newer turn replaces it. A stale copy that would take a replaced turn
  ///   back to type 2 doesn't count.
  bool shouldTake(Message incoming) {
    final scheduleUpdate = scheduleUpdateFrom(incoming);
    if (scheduleUpdate != ScheduleUpdate.none) return scheduleUpdate == ScheduleUpdate.apply;
    if (incoming.isNewerThan(this) || (!isNewerThan(incoming) && incoming.fillsGapsIn(this))) return true;
    final type = AppSessionTypes.mergedType(balloonBundleId, associatedMessageType, incoming.associatedMessageType);
    return type != associatedMessageType ||
        (type == incoming.associatedMessageType && incoming.associatedMessageGuid != associatedMessageGuid);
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
    switch (parsedMuteType) {
      case ChatMuteType.mute:
        return true;
      case ChatMuteType.muteIndividuals:
        final individuals = muteArgs?.split(",") ?? const [];
        return individuals.contains(message?.handle?.address);
      case ChatMuteType.temporaryMute:
        final time = DateTime.tryParse(muteArgs ?? "");
        return time != null && DateTime.now().toLocal().isBefore(time);
      case ChatMuteType.textDetection:
        final keywords = muteArgs?.split(",").map((e) => e.trim()).toList() ?? const [];
        final text = message?.fullText ?? "";
        for (final keyword in keywords) {
          if (keyword.isNotEmpty && text.toLowerCase().contains(keyword.toLowerCase())) {
            return false;
          }
        }
        return true;
      case null:
        return false;
    }
  }
}
