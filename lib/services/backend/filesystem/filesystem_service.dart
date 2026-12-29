import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/method_channel_service.dart';
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:characters/characters.dart';
import 'package:crypto/crypto.dart';
import 'package:collection/collection.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:io/io.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:slugify/slugify.dart';
import 'package:universal_io/io.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
FilesystemService get FilesystemSvc => GetIt.I<FilesystemService>();

class FilesystemService {
  /// The root of Android's shared external storage.
  static const String androidExternalStoragePath = '/storage/emulated/0/';

  /// The default Android downloads directory path.
  static const String androidDownloadsPath = '/storage/emulated/0/Download/';

  late Directory appDocDir;

  /// Where attachments, photos and other files go: [appDocDir], except in a snap. Every update copies [appDocDir] to a
  /// new folder there, so files go in the snap's common folder instead.
  String get _filesPath => isSnap ? Platform.environment['SNAP_USER_COMMON']! : appDocDir.path;

  late final PackageInfo packageInfo;
  late Directory _sysTemp;
  AndroidDeviceInfo? androidInfo;
  late final Uint8List unplayableVideoIcon;
  final RxBool fontExistsOnDisk = false.obs;

  /// The platform downloads directory. On Android returns [androidDownloadsPath];
  /// on desktop resolves via path_provider.
  Future<String> get downloadsDirectory async {
    if (!Capabilities.hasDownloadFolder) throw "Cannot get downloads directory on this platform!";

    String filePath = androidDownloadsPath;
    if (Capabilities.isDesktopOs) {
      filePath = (await getDownloadsDirectory())!.path;
    }

    return filePath;
  }

  /// The OS-managed system temporary directory (cached at init time).
  Directory get sysTemp => _sysTemp;
  String get sysTempPath => _sysTemp.path;

  /// The app-scoped temporary directory inside [appDocDir].
  String get appTempPath => join(appDocDir.path, 'temp');
  Directory get appTemp => Directory(appTempPath);

  // ---------------------------------------------------------------------------
  // Named app-doc sub-directory paths
  // ---------------------------------------------------------------------------

  String get attachmentsPath => join(_filesPath, 'attachments');
  String get avatarsPath => join(_filesPath, 'avatars');
  String get messagesPath => join(_filesPath, 'messages');
  String get fontPath => join(_filesPath, 'font');
  String get soundsPath => join(_filesPath, 'sounds');
  String get logsPath => join(appDocDir.path, 'logs');
  String get contactAvatarsPath => join(_filesPath, 'contact_avatars');
  String get customBackgroundsPath => join(_filesPath, 'custom_backgrounds');
  String get urlPreviewsPath => join(_filesPath, 'url_previews');

  /// Mirrors of the server Mac's libraries; see `RemoteLibraryCache`
  String get stickerLibraryPath => join(_filesPath, 'stickers');
  String get genmojiLibraryPath => join(_filesPath, 'genmoji');

  /// Returns the path for a cached URL preview image identified by its content
  /// hash. Accepts hashes written by older versions too, since the filename is
  /// whatever was persisted on the message.
  String urlPreviewImagePath(String hash) {
    final safe = basename(hash).replaceAll('..', '');
    return join(urlPreviewsPath, safe.isEmpty ? 'unknown' : safe);
  }

  /// Caches a URL preview image, keyed by the SHA-256 of its bytes.
  ///
  /// Content addressing means identical images shared across messages occupy a
  /// single file. SHA-256 rather than MD5 because these bytes come from
  /// attacker-influenced markup: chosen-prefix MD5 collisions are practical, and
  /// the cache is shared across senders, so a collision would let one sender
  /// control what renders in another's preview.
  ///
  /// Nothing is evicted automatically. A link preview is part of how a message
  /// reads, so it persists like the message does — the user reclaims the space
  /// deliberately from the Storage Analyzer, the same way attachments (which
  /// are far larger) already work. Existing MD5-named files stay valid; they
  /// are simply content the messages referencing them still point at.
  Future<String> saveUrlPreviewImage(Uint8List bytes) async {
    if (!Capabilities.hasLocalFileSystem) throw 'saveUrlPreviewImage is not supported without a local filesystem';
    final hash = sha256.convert(bytes).toString();
    final dir = Directory(urlPreviewsPath);
    await dir.create(recursive: true);
    final file = File(join(urlPreviewsPath, hash));
    if (!file.existsSync()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return hash;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Strips non-alphanumeric characters from [guid] so it is safe for use as
  /// a filesystem path component (matches the pattern used by AvatarCrop, etc.).
  static String sanitizeGuid(String guid) => guid.characters.where((c) => c.isAlphabetOnly || c.isNumericOnly).join();

  /// Returns the canonical path where a chat's group avatar is stored.
  /// The file does not necessarily exist yet; callers must create it if needed.
  String chatAvatarPath(String chatGuid) {
    final sanitized = sanitizeGuid(chatGuid);
    return join(avatarsPath, sanitized.isEmpty ? 'unknown' : sanitized, 'avatar.jpg');
  }

  /// Resolves an existing custom background for a chat using the same folder
  /// layout as the background cropper.
  String? getExistingChatBackgroundPath(String chatGuid) {
    if (!Capabilities.hasLocalFileSystem) return null;

    final sanitizedGuid = sanitizeGuid(chatGuid);
    if (sanitizedGuid.isEmpty) return null;
    final directory = Directory(join(customBackgroundsPath, sanitizedGuid));
    if (!directory.existsSync()) return null;

    final candidates =
        directory.listSync().whereType<File>().where((file) => basename(file.path).startsWith('background')).toList()
          ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    return candidates.isEmpty ? null : candidates.first.path;
  }

  /// Async variant of [getExistingChatBackgroundPath] that avoids blocking the
  /// UI thread with synchronous directory scans when hydrating legacy disk-only
  /// chat backgrounds.
  Future<String?> getExistingChatBackgroundPathAsync(String chatGuid) async {
    if (!Capabilities.hasLocalFileSystem) return null;

    final sanitizedGuid = sanitizeGuid(chatGuid);
    if (sanitizedGuid.isEmpty) return null;
    final directory = Directory(join(customBackgroundsPath, sanitizedGuid));
    if (!await directory.exists()) return null;

    final entries = <(String, DateTime)>[];
    await for (final entity in directory.list()) {
      if (entity is File && basename(entity.path).startsWith('background')) {
        try {
          entries.add((entity.path, await entity.lastModified()));
        } catch (_) {}
      }
    }
    if (entries.isEmpty) return null;
    entries.sort((a, b) => b.$2.compareTo(a.$2));
    return entries.first.$1;
  }

  /// Strips the Android internal storage prefix from [path] for display.
  /// Returns [path] unchanged on non-Android platforms.
  String toDisplayPath(String path) {
    if (Capabilities.isAndroid) {
      return path.replaceAll(androidExternalStoragePath, '');
    }
    return path;
  }

  /// Moves files saved before they went in [_filesPath]. Never replaces one that's already there, which there can be
  /// after going back to an older revision or an interrupted move.
  Future<void> _moveSnapFiles() async {
    for (final path in [
      attachmentsPath,
      avatarsPath,
      messagesPath,
      fontPath,
      soundsPath,
      contactAvatarsPath,
      customBackgroundsPath,
      urlPreviewsPath,
      stickerLibraryPath,
      genmojiLibraryPath,
    ]) {
      final old = Directory(join(appDocDir.path, basename(path)));
      if (!old.existsSync()) continue;
      try {
        if (!Directory(path).existsSync()) {
          await old.rename(path);
          continue;
        }
        for (final child in old.listSync()) {
          final target = join(path, basename(child.path));
          if (FileSystemEntity.typeSync(target) == FileSystemEntityType.notFound) await child.rename(target);
        }
        await old.delete(recursive: true);
      } catch (e) {
        debugPrint("Failed to move ${old.path}: $e");
      }
    }
  }

  /// [path], saved before the move to [_filesPath], as it is now
  String movedSnapPath(String path) =>
      path.replaceFirst(RegExp(r'^.*/snap/[^/]+/x?\d+/\.local/share/[^/]+'), _filesPath);

  Future<void> init({bool headless = false}) async {
    if (Capabilities.hasLocalFileSystem) {
      //ignore: unnecessary_cast, we need this as a workaround
      appDocDir = (Capabilities.isDesktopOs
          ? await getApplicationSupportDirectory()
          : await getApplicationDocumentsDirectory());
      if (isMsix) {
        final String appDataRoot = joinAll(split(appDocDir.absolute.path).slice(0, 4));
        // Family name (Name_PublisherHash) from the install dir; hash varies per variant.
        final exeSegments = split(Platform.resolvedExecutable);
        final fullNameParts = exeSegments[exeSegments.indexOf('WindowsApps') + 1].split('_');
        final packageFamilyName = '${fullNameParts.first}_${fullNameParts.last}';
        final Directory msixLocation = Directory(
          join(
            appDataRoot,
            "Local",
            "Packages",
            packageFamilyName,
            "LocalCache",
            "Roaming",
            "BlueBubbles",
            "bluebubbles",
          ),
        );
        // Check if the non-msix directory exists
        final Directory nonMsixLocation = Directory(join(appDataRoot, "Roaming", "BlueBubbles", "bluebubbles"));
        if (!msixLocation.existsSync() && nonMsixLocation.existsSync()) {
          if (!headless) await StartupTasks.setSplashStatus("Copying data from previous version...");
          await copyPath(nonMsixLocation.path, msixLocation.path);
        }
        appDocDir = msixLocation;
      }
      if (isSnap && !headless) await _moveSnapFiles();
      if (!headless) {
        final file2 = await rootBundle.load("assets/images/unplayable-video.png");
        unplayableVideoIcon = file2.buffer.asUint8List();
      }
      _sysTemp = await getTemporaryDirectory();
    }
    packageInfo = await PackageInfo.fromPlatform();
    if (!headless && Capabilities.isAndroid) {
      androidInfo = await DeviceInfoPlugin().androidInfo;
    }
  }

  void checkFont() async {
    Uint8List? bytes;
    if (Capabilities.hasLocalFileSystem) {
      final file = File(join(fontPath, 'apple.ttf'));
      if (await file.exists()) {
        bytes = await file.readAsBytes();
      }
    } else {
      bytes = await MediaStoreSvc.readCachedAsset(MediaCacheNamespace.fonts, 'apple.ttf');
    }

    if (!isNullOrEmpty(bytes)) {
      fontExistsOnDisk.value = true;
      final fontLoader = FontLoader("Apple Color Emoji");
      final cachedFontBytes = ByteData.view(bytes!.buffer);
      fontLoader.addFont(Future<ByteData>.value(cachedFontBytes));
      await fontLoader.load();
    }
  }

  void deleteDB() {
    Database.reset();
    // Contacts are now managed by ContactServiceV2 and don't need manual clearing
  }

  /// Deletes all on-disk cache directories: attachments (originals/thumbnails/live-photo
  /// .mov), per-chat avatars, per-chat custom backgrounds, per-message balloon bundle
  /// directories, cached URL preview images, cached contact avatars, and the sticker and
  /// Genmoji library mirrors (whose in-memory copies `clearRemoteLibraryCaches` drops).
  Future<void> deleteCacheDirectories() async {
    if (GetIt.I.isRegistered<MediaStore>()) {
      for (final ns in const [
        MediaCacheNamespace.contactAvatars,
        MediaCacheNamespace.chatAvatars,
        MediaCacheNamespace.contactCards,
        MediaCacheNamespace.urlPreviews,
        MediaCacheNamespace.stickers,
      ]) {
        try {
          await MediaStoreSvc.clearNamespace(ns);
        } catch (_) {}
      }
    }
    if (!Capabilities.hasLocalFileSystem) return;
    final paths = [
      attachmentsPath,
      avatarsPath,
      customBackgroundsPath,
      messagesPath,
      urlPreviewsPath,
      contactAvatarsPath,
      stickerLibraryPath,
      genmojiLibraryPath,
    ];
    for (final path in paths) {
      final dir = Directory(path);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  String uriToFilename(String? uri, String? mimeType) {
    // Handle any unknown cases
    String? ext;
    if (mimeType != null && mimeType.contains('/')) {
      final parts = mimeType.split('/');
      if (parts.length > 1 && parts[1].isNotEmpty) {
        ext = parts[1];
      }
    }
    ext = (ext != null && ext.contains('+')) ? ext.split('+')[0] : ext;
    if (uri == null) return (ext != null) ? 'unknown.$ext' : 'unknown';

    // Get the filename
    String filename = uri;
    if (filename.contains('/')) {
      filename = filename.split('/').last;
    }

    // Get the extension (split on the last dot so multi-dot names like archive.tar.gz keep their stem)
    final dotIndex = filename.lastIndexOf('.');
    if (dotIndex > 0) {
      ext = filename.substring(dotIndex + 1);
      filename = filename.substring(0, dotIndex);
    }

    // Slugify the filename
    filename = slugify(filename, delimiter: '_');

    // Rebuild the filename
    return (ext != null && ext.isNotEmpty) ? '$filename.$ext' : filename;
  }

  Future<String> saveToDownloads(File file, {String mimeType = 'application/octet-stream'}) async {
    if (!Capabilities.hasDownloadFolder) throw "Cannot save file to downloads folder on this platform!";

    final String filename = basename(file.path);

    if (Capabilities.isDesktopOs) {
      // On desktop, path_provider resolves the real OS Downloads folder.
      final String downloadsDir = await downloadsDirectory;
      final String newPath = join(downloadsDir, filename);
      await file.copy(newPath);
      return newPath;
    } else {
      // On Android, use MediaStore.Downloads (API 29+) or direct file copy (older).
      try {
        await MethodChannelSvc.actions.saveFileToDownloads(filePath: file.path, fileName: filename, mimeType: mimeType);
        return filename;
      } catch (_) {
        // Fallback: direct file copy to the public Downloads directory.
        final String newPath = join(androidDownloadsPath, filename);
        await file.copy(newPath);
        return newPath;
      }
    }
  }
}
