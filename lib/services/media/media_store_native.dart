import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import 'media_store.dart';

/// Native (Android, Desktop, VM) implementation of [MediaStore].
///
/// Resolves attachments against local files stored under
/// `FilesystemSvc.attachmentsPath` (or [baseDirOverride] in tests), stores
/// small cached assets on disk under `<baseDir>/media_cache/<namespace>/<key>`,
/// and saves downloaded files to the OS Downloads directory.
class NativeMediaStore extends MediaStore {
  NativeMediaStore({
    this.baseDirOverride,
    this.downloadsDirOverride,
    this.defaultServerApiRoot,
    this.defaultAuthGuid,
    this.defaultHeaders,
  });

  final String? baseDirOverride;
  final String? downloadsDirOverride;
  final String? Function()? defaultServerApiRoot;
  final String? Function()? defaultAuthGuid;
  final Map<String, String> Function()? defaultHeaders;

  Map<String, String> _resolveHeaders() => defaultHeaders?.call() ?? const {};

  String get _baseDir => baseDirOverride ?? FilesystemSvc.appDocDir.path;

  String get _attachmentsDir =>
      baseDirOverride != null ? p.join(baseDirOverride!, 'attachments') : FilesystemSvc.attachmentsPath;

  String get _cacheRootDir => p.join(_baseDir, 'media_cache');

  Future<String> _resolveDownloadsDir() async {
    if (downloadsDirOverride != null) return downloadsDirOverride!;
    if (baseDirOverride != null) return p.join(baseDirOverride!, 'downloads');
    return FilesystemSvc.downloadsDirectory;
  }

  String? _resolveBaseAttachmentPath(Attachment attachment) {
    final guid = attachment.guid;
    final transferName = attachment.transferName;
    if (guid == null || guid.isEmpty || transferName == null || transferName.isEmpty) {
      return null;
    }

    final safeName = switch (Platform.operatingSystem) {
      'windows' => transferName.replaceAll(RegExp(r'[<>:"/|?*]'), '_'),
      'linux' || 'macos' => transferName.replaceAll('/', '_'),
      _ => transferName,
    };
    return p.join(_attachmentsDir, guid, safeName);
  }

  @override
  AttachmentSource? resolveAttachmentSource(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  }) {
    final bytes = attachment.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return MemoryBytesAttachmentSource(bytes, mimeType: attachment.mimeType, fileName: attachment.transferName);
    }

    final basePath = _resolveBaseAttachmentPath(attachment);
    if (basePath != null) {
      final candidates = <(String path, String? mimeType)>[];

      if (previewQuality != null) {
        candidates.add(('$basePath.preview.q$previewQuality.jpg', 'image/jpeg'));
      }

      final convertedExt = attachment.convertedExtension;
      final convertedMime = convertedExt == 'jpg' ? 'image/jpeg' : 'image/png';
      final convertedPath = '$basePath.$convertedExt';
      final legacyConvertedPath = '$basePath.png';

      if (preferConverted) {
        candidates.add((convertedPath, convertedMime));
        if (legacyConvertedPath != convertedPath) {
          candidates.add((legacyConvertedPath, 'image/png'));
        }
        candidates.add((basePath, attachment.mimeType));
      } else {
        candidates.add((basePath, attachment.mimeType));
        candidates.add((convertedPath, convertedMime));
        if (legacyConvertedPath != convertedPath) {
          candidates.add((legacyConvertedPath, 'image/png'));
        }
      }

      for (final (candidatePath, candidateMime) in candidates) {
        if (File(candidatePath).existsSync()) {
          return LocalFileAttachmentSource(
            candidatePath,
            mimeType: candidateMime ?? attachment.mimeType,
            fileName: attachment.transferName,
          );
        }
      }
    }

    final uri = MediaStore.buildAttachmentDownloadUri(
      serverApiRoot: serverApiRoot ?? defaultServerApiRoot?.call(),
      attachmentGuid: attachment.guid,
      authGuid: authGuid ?? defaultAuthGuid?.call(),
      fallbackWebUrl: attachment.webUrl,
    );
    if (uri != null) {
      return RemoteStreamAttachmentSource(
        uri,
        headers: _resolveHeaders(),
        mimeType: attachment.mimeType,
        fileName: attachment.transferName,
      );
    }

    return null;
  }

  @override
  ImageProvider? resolveImageProvider(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  }) {
    final source = resolveAttachmentSource(
      attachment,
      preferConverted: preferConverted,
      previewQuality: previewQuality,
      serverApiRoot: serverApiRoot,
      authGuid: authGuid,
    );
    return switch (source) {
      LocalFileAttachmentSource(:final filePath) => FileImage(File(filePath)),
      MemoryBytesAttachmentSource(:final bytes) => MemoryImage(bytes),
      RemoteStreamAttachmentSource(:final url, :final headers) => NetworkImage(
        url.toString(),
        headers: headers.isEmpty ? null : headers,
      ),
      null => null,
    };
  }

  @override
  ImageProvider? imageProviderFor({
    Uint8List? bytes,
    String? localPath,
    Attachment? attachment,
    bool preferConverted = false,
  }) {
    if (localPath != null && localPath.isNotEmpty) {
      return FileImage(File(localPath));
    }
    if (bytes != null && bytes.isNotEmpty) {
      return MemoryImage(bytes);
    }
    if (attachment != null) {
      return resolveImageProvider(attachment, preferConverted: preferConverted);
    }
    return null;
  }

  @override
  Future<Uint8List?> readFileBytes({Uint8List? bytes, String? localPath}) async {
    if (bytes != null) return bytes;
    if (localPath != null && localPath.isNotEmpty) {
      final file = File(localPath);
      if (await file.exists()) {
        return file.readAsBytes();
      }
    }
    return null;
  }

  Directory _namespaceDirectory(MediaCacheNamespace namespace) {
    return Directory(p.join(_cacheRootDir, MediaStore.sanitizeCacheSegment(namespace.key)));
  }

  File _cachedAssetFile(MediaCacheNamespace namespace, String key) {
    return File(p.join(_namespaceDirectory(namespace).path, MediaStore.sanitizeCacheSegment(key)));
  }

  @override
  Future<Uint8List?> readCachedAsset(MediaCacheNamespace namespace, String key) async {
    final file = _cachedAssetFile(namespace, key);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> writeCachedAsset(MediaCacheNamespace namespace, String key, Uint8List bytes) async {
    final file = _cachedAssetFile(namespace, key);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    CachedAssetImageProvider.evictFromCache(namespace, key);
  }

  @override
  Future<bool> hasCachedAsset(MediaCacheNamespace namespace, String key) async {
    return _cachedAssetFile(namespace, key).exists();
  }

  @override
  Future<void> deleteCachedAsset(MediaCacheNamespace namespace, String key) async {
    final file = _cachedAssetFile(namespace, key);
    if (await file.exists()) {
      await file.delete();
    }
    CachedAssetImageProvider.evictFromCache(namespace, key);
  }

  @override
  Future<void> clearNamespace(MediaCacheNamespace namespace) async {
    final dir = _namespaceDirectory(namespace);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  String _sanitizeDownloadFileName(String fileName) {
    final base = p.basename(fileName.trim());
    if (base.isEmpty || base == '.' || base == '..') {
      return 'download';
    }
    return base.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  }

  @override
  Future<String?> saveOrDownloadFile({
    required String fileName,
    Uint8List? bytes,
    String? sourceLocalPath,
    Uri? remoteUrl,
    String? mimeType,
  }) async {
    final safeName = _sanitizeDownloadFileName(fileName);
    final useAndroidMediaStore = baseDirOverride == null && downloadsDirOverride == null && Platform.isAndroid;

    if (bytes != null) {
      if (useAndroidMediaStore) {
        final tempDir = Directory(p.join(_baseDir, 'temp'));
        await tempDir.create(recursive: true);
        final tempFile = File(p.join(tempDir.path, safeName));
        await tempFile.writeAsBytes(bytes, flush: true);
        try {
          return await FilesystemSvc.saveToDownloads(tempFile, mimeType: mimeType ?? 'application/octet-stream');
        } finally {
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        }
      }

      final destDir = await _resolveDownloadsDir();
      await Directory(destDir).create(recursive: true);
      final destFile = File(p.join(destDir, safeName));
      await destFile.writeAsBytes(bytes, flush: true);
      return destFile.path;
    }

    if (sourceLocalPath != null) {
      final srcFile = File(sourceLocalPath);
      if (!await srcFile.exists()) return null;

      if (useAndroidMediaStore) {
        return FilesystemSvc.saveToDownloads(srcFile, mimeType: mimeType ?? 'application/octet-stream');
      }

      final destDir = await _resolveDownloadsDir();
      await Directory(destDir).create(recursive: true);
      final destPath = p.join(destDir, safeName);
      await srcFile.copy(destPath);
      return destPath;
    }

    if (remoteUrl != null) {
      final Uint8List? downloadedBytes;
      final client = HttpClient();
      try {
        final request = await client.getUrl(remoteUrl);
        _resolveHeaders().forEach(request.headers.set);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          downloadedBytes = null;
        } else {
          final builder = BytesBuilder(copy: false);
          await for (final chunk in response) {
            builder.add(chunk);
          }
          downloadedBytes = builder.takeBytes();
        }
      } finally {
        client.close();
      }
      if (downloadedBytes == null) return null;
      return saveOrDownloadFile(fileName: safeName, bytes: downloadedBytes, mimeType: mimeType);
    }

    return null;
  }
}

/// Creates the platform-appropriate [MediaStore] for native targets.
MediaStore createPlatformMediaStore({
  String? Function()? defaultServerApiRoot,
  String? Function()? defaultAuthGuid,
  Map<String, String> Function()? defaultHeaders,
}) => NativeMediaStore(
  defaultServerApiRoot: defaultServerApiRoot,
  defaultAuthGuid: defaultAuthGuid,
  defaultHeaders: defaultHeaders,
);
