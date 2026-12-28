import 'package:bluebubbles/helpers/network/metadata/models/metadata_fetch_result.dart';
import 'package:bluebubbles/helpers/network/metadata/network/metadata_http_client.dart';
import 'package:bluebubbles/helpers/network/metadata/util/metadata_urls.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_io/io.dart';

/// Downloads and validates URL-preview videos into the shared preview cache.
///
/// Apple's rich-link payload can carry a `videoMetadata` URL alongside the
/// poster image. The media_kit player is never pointed at that URL directly:
/// downloading through [MetadataHttpClient] keeps [UrlSafetyGuard] vetting every
/// redirect hop, enforces a size cap and content-type check, and lets the video
/// be reused from disk.
class PreviewVideoDownloader {
  PreviewVideoDownloader(this._client);

  final MetadataHttpClient _client;

  /// In-flight downloads keyed by URL, shared by the real bubble and its popup
  /// clone.
  final Map<String, Future<String?>> _inFlight = {};

  /// URLs that failed for a reason a retry cannot change, and when that verdict
  /// expires.
  final Map<String, DateTime> _permanentFailures = {};

  /// A body this small cannot be a real preview clip.
  static const int minBytes = 256;

  /// How long a permanent failure is remembered.
  static const Duration failureTtl = Duration(hours: 1);

  static const int _maxFailureEntries = 256;

  /// Downloads [videoUrl], returning the local cached path or null when the
  /// URL is not a playable video, is too large, or the fetch failed.
  Future<String?> download(String videoUrl) {
    if (kIsWeb) return Future.value();

    if (_isKnownBad(videoUrl)) {
      Logger.debug('Skipping preview video $videoUrl; a previous attempt failed permanently', tag: 'PreviewVideo');
      return Future.value();
    }

    final pending = _inFlight[videoUrl];
    if (pending != null) return pending;

    final future = _download(videoUrl);
    _inFlight[videoUrl] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[videoUrl], future)) _inFlight.remove(videoUrl);
    });
  }

  Future<String?> _download(String videoUrl) async {
    final cachedPath = FilesystemSvc.urlPreviewVideoPath(videoUrl);
    if (await File(cachedPath).exists()) return cachedPath;

    final uri = MetadataUrls.parse(videoUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return _reject(videoUrl, 'not a valid http(s) URL');
    }

    try {
      final resource = await _client.fetch(
        uri,
        maxBytes: MetadataHttpClient.maxPreviewVideoBytes,
        accept: const {FetchedContentKind.video},
      );

      if (resource.truncated) {
        return _reject(videoUrl, 'exceeded the ${MetadataHttpClient.maxPreviewVideoBytes ~/ (1024 * 1024)}MB size cap');
      }

      final mime = resource.contentType?.split(';').first.trim().toLowerCase();
      if (mime == null || !mime.startsWith('video/')) {
        return _reject(videoUrl, 'content type ${mime ?? "unknown"} is not a video');
      }

      if (resource.bytes.length < minBytes) {
        return _reject(videoUrl, 'body of ${resource.bytes.length}B is too small to be a video');
      }

      Logger.debug('Caching preview video $videoUrl (${resource.bytes.length} bytes, $mime)', tag: 'PreviewVideo');
      return await FilesystemSvc.saveUrlPreviewVideo(videoUrl, resource.bytes);
    } on MetadataFetchException catch (ex) {
      final retryable = MetadataFetchResult.failure(ex.status, httpStatusCode: ex.httpStatusCode).isRetryable;
      if (retryable) {
        Logger.debug('Preview video $videoUrl failed (${ex.status.name}, retryable)', tag: 'PreviewVideo');
        return null;
      }
      return _reject(videoUrl, '${ex.status.name}${ex.httpStatusCode != null ? ' (HTTP ${ex.httpStatusCode})' : ''}');
    } catch (ex, stack) {
      Logger.warn('Unexpected error downloading preview video $videoUrl', error: ex, trace: stack, tag: 'PreviewVideo');
      return null;
    }
  }

  String? _reject(String videoUrl, String reason) {
    Logger.debug('Discarding preview video $videoUrl: $reason', tag: 'PreviewVideo');

    if (_permanentFailures.length >= _maxFailureEntries) {
      _permanentFailures.removeWhere((_, expiry) => DateTime.now().isAfter(expiry));
      if (_permanentFailures.length >= _maxFailureEntries) {
        final oldest = _permanentFailures.entries.reduce((a, b) => a.value.isBefore(b.value) ? a : b);
        _permanentFailures.remove(oldest.key);
      }
    }

    _permanentFailures[videoUrl] = DateTime.now().add(failureTtl);
    return null;
  }

  bool _isKnownBad(String videoUrl) {
    final expiry = _permanentFailures[videoUrl];
    if (expiry == null) return false;
    if (DateTime.now().isAfter(expiry)) {
      _permanentFailures.remove(videoUrl);
      return false;
    }
    return true;
  }

  /// Forgets all remembered failures.
  void clearFailures() => _permanentFailures.clear();

  /// Drops failed verdicts and cached files for [videoUrls], used by Refresh
  /// Preview.
  Future<void> invalidate(Iterable<String> videoUrls) async {
    for (final url in videoUrls) {
      _permanentFailures.remove(url);
      await FilesystemSvc.deleteUrlPreviewVideo(url);
    }
  }
}
