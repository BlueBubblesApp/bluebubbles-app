import 'dart:ui' as ui;

import 'package:bluebubbles/services/media/media_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// [ImageProvider] that decodes small binary images (contact/chat avatars, etc.)
/// stored in [MediaStore] under [namespace] and [key] (Browser Cache API / LRU
/// on Web, or app-documents cache on native).
class CachedAssetImageProvider extends ImageProvider<CachedAssetImageProvider> {
  static const String uriSchemePrefix = 'media://';

  final MediaCacheNamespace namespace;
  final String key;
  final double scale;

  const CachedAssetImageProvider(this.namespace, this.key, {this.scale = 1.0});

  /// Formats a [namespace] and [key] into a persisted `media://<namespace>/<key>` URI.
  static String formatUri(MediaCacheNamespace namespace, String key) => '$uriSchemePrefix${namespace.key}/$key';

  /// Parses a `media://<namespace>/<key>` URI, or returns `null` if [path] is not one
  /// or its namespace is unrecognized.
  static ({MediaCacheNamespace namespace, String key})? parseUri(String path) {
    if (!path.startsWith(uriSchemePrefix)) return null;
    final rest = path.substring(uriSchemePrefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0 || slash >= rest.length - 1) return null;
    final namespace = MediaCacheNamespace.fromKey(rest.substring(0, slash));
    if (namespace == null) return null;
    return (namespace: namespace, key: rest.substring(slash + 1));
  }

  /// Evicts both the unresized and avatar-sized [ResizeImage] variants of this
  /// cached asset from Flutter's [PaintingBinding.instance.imageCache].
  static void evictFromCache(MediaCacheNamespace namespace, String key) {
    try {
      final imageCache = PaintingBinding.instance.imageCache;
      final provider = CachedAssetImageProvider(namespace, key);
      imageCache.evict(provider, includeLive: true);
      imageCache.evict(
        ResizeImage(provider, width: 256, height: 256, policy: ResizeImagePolicy.fit),
        includeLive: true,
      );
    } catch (_) {
      // PaintingBinding may be uninitialized in headless/isolate or pure-Dart test contexts.
    }
  }

  @override
  Future<CachedAssetImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<CachedAssetImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(CachedAssetImageProvider key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: 'CachedAssetImageProvider(${key.namespace.key}/${key.key})',
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<CachedAssetImageProvider>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(CachedAssetImageProvider key, ImageDecoderCallback decode) async {
    final bytes = await MediaStoreSvc.readCachedAsset(key.namespace, key.key);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Cached asset ${key.namespace.key}/${key.key} is missing or empty');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CachedAssetImageProvider &&
        other.namespace == namespace &&
        other.key == key &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(namespace, key, scale);
}
