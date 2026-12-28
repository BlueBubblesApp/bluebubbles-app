import 'dart:js_interop';
import 'dart:typed_data';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:flutter/painting.dart';
import 'package:web/web.dart' as web;

import 'media_store.dart';

/// Web implementation of [MediaStore].
///
/// Has zero `dart:io` or `universal_html` dependencies. Uses in-memory bytes
/// and authenticated remote download URIs for attachment resolution, the
/// browser Cache API (with a bounded in-memory LRU fallback for insecure or
/// private browsing contexts) for small-asset caching, and `HTMLAnchorElement`
/// + `Blob` object URLs for browser file downloads.
class WebMediaStore extends MediaStore {
  WebMediaStore({
    this.defaultServerApiRoot,
    this.defaultAuthGuid,
    this.maxMemoryCacheEntries = 256,
    this.maxMemoryCacheBytes = 32 * 1024 * 1024,
  });

  final String? Function()? defaultServerApiRoot;
  final String? Function()? defaultAuthGuid;
  final int maxMemoryCacheEntries;
  final int maxMemoryCacheBytes;

  /// Bounded in-memory LRU fallback cache keyed by `<namespace>/<key>`.
  final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};
  int _memoryCacheBytes = 0;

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

    final uri = MediaStore.buildAttachmentDownloadUri(
      serverApiRoot: serverApiRoot ?? defaultServerApiRoot?.call(),
      attachmentGuid: attachment.guid,
      authGuid: authGuid ?? defaultAuthGuid?.call(),
      fallbackWebUrl: attachment.webUrl,
    );
    if (uri != null) {
      return RemoteStreamAttachmentSource(uri, mimeType: attachment.mimeType, fileName: attachment.transferName);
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
      MemoryBytesAttachmentSource(:final bytes) => MemoryImage(bytes),
      RemoteStreamAttachmentSource(:final url, :final headers) => NetworkImage(
        url.toString(),
        headers: headers.isEmpty ? null : headers,
      ),
      LocalFileAttachmentSource() || null => null,
    };
  }

  String _cacheName(String namespace) => 'bluebubbles-${MediaStore.sanitizeCacheSegment(namespace)}';

  String _cacheRequestUrl(String namespace, String key) {
    final safeNamespace = MediaStore.sanitizeCacheSegment(namespace);
    final safeKey = MediaStore.sanitizeCacheSegment(key);
    return 'https://bluebubbles.local/cache/$safeNamespace/$safeKey';
  }

  String _memoryKey(String namespace, String key) =>
      '${MediaStore.sanitizeCacheSegment(namespace)}/${MediaStore.sanitizeCacheSegment(key)}';

  Uint8List? _readMemory(String namespace, String key) {
    final fullKey = _memoryKey(namespace, key);
    final value = _memoryCache.remove(fullKey);
    if (value != null) {
      _memoryCache[fullKey] = value;
    }
    return value;
  }

  void _writeMemory(String namespace, String key, Uint8List bytes) {
    if (bytes.lengthInBytes > maxMemoryCacheBytes) return;
    final fullKey = _memoryKey(namespace, key);
    final existing = _memoryCache.remove(fullKey);
    if (existing != null) {
      _memoryCacheBytes -= existing.lengthInBytes;
    }
    _memoryCache[fullKey] = bytes;
    _memoryCacheBytes += bytes.lengthInBytes;

    while ((_memoryCache.length > maxMemoryCacheEntries || _memoryCacheBytes > maxMemoryCacheBytes) &&
        _memoryCache.isNotEmpty) {
      final oldestKey = _memoryCache.keys.first;
      final removed = _memoryCache.remove(oldestKey);
      if (removed != null) {
        _memoryCacheBytes -= removed.lengthInBytes;
      }
    }
  }

  void _deleteMemory(String namespace, String key) {
    final removed = _memoryCache.remove(_memoryKey(namespace, key));
    if (removed != null) {
      _memoryCacheBytes -= removed.lengthInBytes;
    }
  }

  void _clearMemoryNamespace(String namespace) {
    final prefix = '${MediaStore.sanitizeCacheSegment(namespace)}/';
    final keysToRemove = _memoryCache.keys.where((k) => k.startsWith(prefix)).toList();
    for (final key in keysToRemove) {
      final removed = _memoryCache.remove(key);
      if (removed != null) {
        _memoryCacheBytes -= removed.lengthInBytes;
      }
    }
  }

  Future<web.Cache?> _openCache(String namespace) async {
    try {
      return await web.window.caches.open(_cacheName(namespace)).toDart;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> readCachedAsset(String namespace, String key) async {
    final cache = await _openCache(namespace);
    if (cache != null) {
      try {
        final response = await cache.match(_cacheRequestUrl(namespace, key).toJS).toDart;
        if (response != null) {
          final buffer = await response.arrayBuffer().toDart;
          return buffer.toDart.asUint8List();
        }
      } catch (_) {
        // Fall through to bounded in-memory LRU cache.
      }
    }
    return _readMemory(namespace, key);
  }

  @override
  Future<void> writeCachedAsset(String namespace, String key, Uint8List bytes) async {
    final cache = await _openCache(namespace);
    if (cache != null) {
      try {
        final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream'));
        final response = web.Response(blob);
        await cache.put(_cacheRequestUrl(namespace, key).toJS, response).toDart;
        return;
      } catch (_) {
        // Fall back to bounded in-memory LRU cache when Cache API rejects writes (e.g. quota/private mode).
      }
    }
    _writeMemory(namespace, key, bytes);
  }

  @override
  Future<bool> hasCachedAsset(String namespace, String key) async {
    final cache = await _openCache(namespace);
    if (cache != null) {
      try {
        final response = await cache.match(_cacheRequestUrl(namespace, key).toJS).toDart;
        if (response != null) return true;
      } catch (_) {
        // Fall through to memory fallback check.
      }
    }
    return _memoryCache.containsKey(_memoryKey(namespace, key));
  }

  @override
  Future<void> deleteCachedAsset(String namespace, String key) async {
    final cache = await _openCache(namespace);
    if (cache != null) {
      try {
        await cache.delete(_cacheRequestUrl(namespace, key).toJS).toDart;
      } catch (_) {
        // Ignore Cache API errors and still clean up memory fallback.
      }
    }
    _deleteMemory(namespace, key);
  }

  @override
  Future<void> clearNamespace(String namespace) async {
    try {
      await web.window.caches.delete(_cacheName(namespace)).toDart;
    } catch (_) {
      // Ignore Cache API errors and still clear memory fallback.
    }
    _clearMemoryNamespace(namespace);
  }

  @override
  Future<String?> saveOrDownloadFile({
    required String fileName,
    Uint8List? bytes,
    String? sourceLocalPath,
    Uri? remoteUrl,
    String? mimeType,
  }) async {
    String? href;
    String? objectUrlToRevoke;

    if (bytes != null) {
      final blob = web.Blob(
        <JSAny>[bytes.toJS].toJS,
        web.BlobPropertyBag(type: mimeType ?? 'application/octet-stream'),
      );
      objectUrlToRevoke = web.URL.createObjectURL(blob);
      href = objectUrlToRevoke;
    } else if (remoteUrl != null) {
      href = remoteUrl.toString();
    } else {
      return null;
    }

    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = href;
    anchor.download = fileName;
    anchor.rel = 'noopener';
    anchor.style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();

    if (objectUrlToRevoke != null) {
      final url = objectUrlToRevoke;
      Future<void>.delayed(const Duration(seconds: 1), () {
        web.URL.revokeObjectURL(url);
      });
    }

    return fileName;
  }
}

/// Creates the platform-appropriate [MediaStore] for Web targets.
MediaStore createPlatformMediaStore({String? Function()? defaultServerApiRoot, String? Function()? defaultAuthGuid}) =>
    WebMediaStore(defaultServerApiRoot: defaultServerApiRoot, defaultAuthGuid: defaultAuthGuid);
