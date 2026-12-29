import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:flutter/painting.dart';
import 'package:get_it/get_it.dart';

import 'attachment_source.dart';

export 'attachment_source.dart';
export 'cached_asset_image_provider.dart';
export 'media_store_native.dart' if (dart.library.js_interop) 'media_store_web.dart';

/// Typed namespaces for small binary assets persisted via [MediaStore].
enum MediaCacheNamespace {
  contactAvatars('contact_avatars'),
  chatAvatars('chat_avatars'),
  contactCards('contact_cards'),
  urlPreviews('url_previews'),
  stickers('stickers'),
  fonts('fonts');

  const MediaCacheNamespace(this.key);
  final String key;

  /// Resolves a [MediaCacheNamespace] from its persisted string [key], or
  /// returns `null` if [key] does not match any known namespace.
  static MediaCacheNamespace? fromKey(String key) {
    for (final value in values) {
      if (value.key == key) return value;
    }
    return null;
  }
}

/// Shorthand accessor for the registered [MediaStore] singleton.
// ignore: non_constant_identifier_names
MediaStore get MediaStoreSvc => GetIt.I<MediaStore>();

/// Cross-platform media resolution, small-asset caching, and file download
/// abstraction.
///
/// - On native platforms (`NativeMediaStore`), attachments resolve to local
///   files on disk (or in-memory bytes / remote URLs as fallback), small assets
///   are persisted under the app documents directory, and downloads are written
///   to the platform Downloads folder.
/// - On Web (`WebMediaStore`), attachments resolve to in-memory bytes or
///   authenticated server download streams, small assets use the browser Cache
///   API with a bounded in-memory LRU fallback, and downloads trigger a browser
///   file download.
abstract class MediaStore {
  /// Resolves the best available [AttachmentSource] for [attachment].
  ///
  /// When [preferConverted] is true on native platforms, converted variants
  /// (such as `.jpg`/`.png` conversions of HEIC/TIFF images) are preferred over
  /// the original file. When [previewQuality] is provided, a matching on-disk
  /// preview image (`.preview.q<quality>.jpg`) is checked first.
  ///
  /// [serverApiRoot] (e.g. `https://example.com/api/v1`) and [authGuid] are
  /// used when constructing a [RemoteStreamAttachmentSource] fallback.
  AttachmentSource? resolveAttachmentSource(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  });

  /// Resolves a Flutter [ImageProvider] (`FileImage`, `MemoryImage`, or
  /// `NetworkImage`) corresponding to [resolveAttachmentSource].
  ImageProvider? resolveImageProvider(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  });

  /// Resolves a Flutter [ImageProvider] from in-memory [bytes], a native
  /// [localPath], or a fallback [attachment] without requiring widgets to
  /// branch on `Capabilities.hasLocalFileSystem` or construct `FileImage`.
  ImageProvider? imageProviderFor({
    Uint8List? bytes,
    String? localPath,
    Attachment? attachment,
    bool preferConverted = false,
  });

  /// Reads raw file bytes from [bytes] when already in memory, or from
  /// [localPath] on platforms with local filesystem access.
  Future<Uint8List?> readFileBytes({Uint8List? bytes, String? localPath});

  /// Reads a small cached binary asset (avatar, URL preview, sticker, font)
  /// from [namespace] under [key], or returns `null` if not cached.
  Future<Uint8List?> readCachedAsset(MediaCacheNamespace namespace, String key);

  /// Writes [bytes] into the small-asset cache under [namespace] and [key].
  Future<void> writeCachedAsset(MediaCacheNamespace namespace, String key, Uint8List bytes);

  /// Returns `true` if a cached asset exists for [namespace] and [key].
  Future<bool> hasCachedAsset(MediaCacheNamespace namespace, String key);

  /// Deletes a single cached asset for [namespace] and [key] if present.
  Future<void> deleteCachedAsset(MediaCacheNamespace namespace, String key);

  /// Clears all cached assets belonging to [namespace].
  Future<void> clearNamespace(MediaCacheNamespace namespace);

  /// Current bytes held in any in-memory fallback cache (primarily on Web), or `null` if none.
  int? get memoryCacheBytes => null;

  /// Current entry count held in any in-memory fallback cache, or `null` if none.
  int? get memoryCacheEntryCount => null;

  /// Clears only the in-memory fallback cache without deleting persistent storage.
  Future<void> clearMemoryCache() async {}

  /// Saves or triggers a download of a file named [fileName] from one of
  /// [bytes], [sourceLocalPath], or [remoteUrl].
  ///
  /// Returns the saved file path (or download filename on Web / Android
  /// MediaStore), or `null` if no usable source was provided or saving failed.
  Future<String?> saveOrDownloadFile({
    required String fileName,
    Uint8List? bytes,
    String? sourceLocalPath,
    Uri? remoteUrl,
    String? mimeType,
  });

  /// Builds an authenticated server attachment download [Uri] matching
  /// `AttachmentApi.download` (`$apiRoot/attachment/$guid/download?guid=...`).
  ///
  /// Falls back to [fallbackWebUrl] (e.g. `attachment.webUrl`) when
  /// [serverApiRoot] or [attachmentGuid] is missing. Returns `null` if no valid
  /// HTTP(S) URI can be constructed.
  static Uri? buildAttachmentDownloadUri({
    required String? serverApiRoot,
    required String? attachmentGuid,
    String? authGuid,
    String? fallbackWebUrl,
    bool original = false,
  }) {
    final trimmedRoot = serverApiRoot?.trim().replaceFirst(RegExp(r'/+$'), '');
    final trimmedGuid = attachmentGuid?.trim();

    Uri? baseUri;
    if (trimmedRoot != null && trimmedRoot.isNotEmpty && trimmedGuid != null && trimmedGuid.isNotEmpty) {
      baseUri = Uri.tryParse('$trimmedRoot/attachment/$trimmedGuid/download');
    } else if (fallbackWebUrl != null && fallbackWebUrl.trim().isNotEmpty) {
      baseUri = Uri.tryParse(fallbackWebUrl.trim());
    }

    if (baseUri == null || !baseUri.hasScheme || baseUri.host.isEmpty) {
      return null;
    }

    final queryParams = Map<String, String>.from(baseUri.queryParameters);
    if (authGuid != null && authGuid.isNotEmpty && !queryParams.containsKey('guid')) {
      queryParams['guid'] = authGuid;
    }
    if (original) {
      queryParams['original'] = 'true';
    }

    return queryParams.isEmpty ? baseUri : baseUri.replace(queryParameters: queryParams);
  }

  /// Encodes [segment] into a deterministic, collision-free, cross-platform
  /// safe path/cache key segment that cannot contain path separators or
  /// traversal sequences (`..`).
  static String sanitizeCacheSegment(String segment) {
    if (segment.isEmpty) return '_';
    final buffer = StringBuffer();
    for (var i = 0; i < segment.length; i++) {
      final code = segment.codeUnitAt(i);
      final isAlphaNum =
          (code >= 0x30 && code <= 0x39) || // 0-9
          (code >= 0x41 && code <= 0x5A) || // A-Z
          (code >= 0x61 && code <= 0x7A); // a-z
      final isSafePunct = code == 0x2D || code == 0x5F; // - or _
      final isSafeDot = code == 0x2E && i > 0 && segment.codeUnitAt(i - 1) != 0x2E;
      if (isAlphaNum || isSafePunct || isSafeDot) {
        buffer.writeCharCode(code);
      } else {
        buffer.write('%');
        buffer.write(code.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return buffer.toString();
  }
}
