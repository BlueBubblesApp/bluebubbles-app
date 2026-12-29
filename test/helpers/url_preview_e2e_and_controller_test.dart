import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/url_preview_controller.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:universal_io/io.dart';

/// Deterministic in-memory [HttpClientAdapter] for [MetadataHttpClient].
/// Zero sockets, zero DNS (when paired with public IP literals or web caps).
typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeMetadataHttpAdapter implements HttpClientAdapter {
  _FakeMetadataHttpAdapter(this._handler);

  _MockHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_MockHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeVSync implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

Dio _buildMockDio(_FakeMetadataHttpAdapter adapter) {
  final dio = Dio(
    BaseOptions(
      followRedirects: false,
      validateStatus: (_) => true,
      headers: const {'User-Agent': MetadataHttpClient.userAgent},
    ),
  );
  dio.httpClientAdapter = adapter;
  return dio;
}

ResponseBody _htmlBody(
  String html, {
  int statusCode = 200,
  String contentType = 'text/html; charset=utf-8',
  Map<String, List<String>>? extraHeaders,
}) {
  return ResponseBody.fromString(
    html,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...?extraHeaders,
    },
  );
}

ResponseBody _redirectBody(String location, {int statusCode = 302}) {
  return ResponseBody.fromString(
    '',
    statusCode,
    headers: {
      'location': [location],
    },
  );
}

ResponseBody _jsonBody(Map<String, dynamic> data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

ResponseBody _bytesBody(
  Uint8List bytes, {
  int statusCode = 200,
  String contentType = 'image/png',
  int? declaredContentLength,
}) {
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      if (declaredContentLength != null) Headers.contentLengthHeader: ['$declaredContentLength'],
    },
  );
}

/// Builds a PNG header + IHDR chunk with exact [width] x [height] padded to
/// [totalBytes] so `image_size_getter` parses dimensions deterministically.
Uint8List _makePngBytes({required int width, required int height, int totalBytes = 256, int fillSeed = 0x2A}) {
  final size = totalBytes < 45 ? 45 : totalBytes;
  final data = Uint8List(size);
  // PNG magic signature
  data.setAll(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  // IHDR length = 13
  data.setAll(8, const [0x00, 0x00, 0x00, 0x0D]);
  // 'IHDR'
  data.setAll(12, const [0x49, 0x48, 0x44, 0x52]);
  final view = ByteData.sublistView(data);
  view.setUint32(16, width, Endian.big);
  view.setUint32(20, height, Endian.big);
  // Bit depth 8, color type 2 (RGB), compression 0, filter 0, interlace 0
  data[24] = 8;
  data[25] = 2;
  // Deterministic payload filler so distinct images produce distinct SHA-256 hashes
  final iendStart = size - 12;
  for (var i = 33; i < iendStart; i++) {
    data[i] = (fillSeed + i) & 0xFF;
  }
  // Valid PNG IEND trailer chunk (required by image_size_getter's PNG decoder)
  data.setAll(iendStart, const [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]);
  return data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // 1. UrlMetadataFetcher end-to-end orchestration
  // ===========================================================================
  group('UrlMetadataFetcher end-to-end pipeline', () {
    late _FakeMetadataHttpAdapter adapter;
    late MetadataHttpClient client;
    late UrlMetadataFetcher fetcher;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      // Use macOS capabilities by default; tests using IP literals bypass DNS completely.
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      adapter = _FakeMetadataHttpAdapter((_) async => _htmlBody('', statusCode: 404));
      client = MetadataHttpClient(dio: _buildMockDio(adapter), maxRedirects: 4);
      fetcher = UrlMetadataFetcher(client: client, cache: MetadataMemoryCache());
    });

    tearDown(() {
      fetcher.dispose();
      setCapabilitiesForTesting(null);
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('fetches HTML, strips tracking params, decodes charset, parses OG, and strips site suffix from title', () async {
      adapter.handler = (options) async {
        // Tracking params & fragment must already be stripped before HTTP request
        expect(options.uri.toString(), 'https://93.184.216.34/article?id=42');
        final latin1Html = latin1.encode('''
<!doctype html>
<html>
<head>
  <meta charset="iso-8859-1">
  <meta property="og:title" content="Caf\u00e9 Guide - Daily News">
  <meta property="og:description" content="Best espresso spots in town">
  <meta property="og:site_name" content="Daily News">
  <meta property="og:image" content="/images/hero.png">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <link rel="icon" href="/favicon.png">
</head>
<body></body>
</html>
''');
        return ResponseBody.fromBytes(
          latin1Html,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=iso-8859-1'],
          },
        );
      };

      final result = await fetcher.fetch(
        'https://93.184.216.34/article?id=42&utm_source=twitter&fbclid=abc123#comments',
      );

      expect(result.isSuccess, isTrue);
      expect(result.httpStatusCode, 200);
      final meta = result.metadata!;
      expect(meta.title, 'Caf\u00e9 Guide'); // " - Daily News" suffix stripped
      expect(meta.description, 'Best espresso spots in town');
      expect(meta.siteName, 'Daily News');
      expect(meta.imageUrl, 'https://93.184.216.34/images/hero.png');
      expect(meta.imageWidth, 1200);
      expect(meta.imageHeight, 630);
      expect(meta.iconUrl, 'https://93.184.216.34/favicon.png');
      expect(meta.requestUrl, 'https://93.184.216.34/article?id=42&utm_source=twitter&fbclid=abc123#comments');
      expect(meta.finalUrl, 'https://93.184.216.34/article?id=42');
      expect(meta.fetchedAt, isNotNull);
    });

    test('follows multi-hop redirects (including relative Location) and records finalUrl', () async {
      adapter.handler = (options) async {
        final path = options.uri.path;
        if (path == '/short') return _redirectBody('https://198.51.100.5/hop1', statusCode: 301);
        if (path == '/hop1') return _redirectBody('/final/story', statusCode: 302);
        if (path == '/final/story') {
          return _htmlBody('''
<html><head>
  <meta property="og:title" content="Final Story">
  <meta property="og:image" content="banner.jpg">
</head><body></body></html>
''');
        }
        return _htmlBody('', statusCode: 404);
      };

      final result = await fetcher.fetch('https://93.184.216.34/short');

      expect(result.isSuccess, isTrue);
      expect(adapter.requests.length, 3);
      expect(result.metadata!.title, 'Final Story');
      expect(result.metadata!.requestUrl, 'https://93.184.216.34/short');
      expect(result.metadata!.finalUrl, 'https://198.51.100.5/final/story');
      expect(result.metadata!.imageUrl, 'https://198.51.100.5/final/banner.jpg');
    });

    test('re-validates SSRF on every redirect hop (blocks loopback, RFC1918, cloud metadata, IPv6 loopback)', () async {
      final blockedTargets = [
        'http://127.0.0.1/secret',
        'http://169.254.169.254/latest/meta-data/iam/',
        'http://192.168.1.1/router-admin',
        'http://10.0.0.5/internal',
        'http://[::1]/local',
        'http://0177.0.0.1/octal-loopback',
      ];

      for (var i = 0; i < blockedTargets.length; i++) {
        final target = blockedTargets[i];
        adapter.requests.clear();
        adapter.handler = (options) async {
          if (options.uri.host == '93.184.216.34') {
            return _redirectBody(target, statusCode: 302);
          }
          fail('SSRF guard failed to block redirect to $target');
        };

        final result = await fetcher.fetch('https://93.184.216.34/redir-$i');
        expect(result.isSuccess, isFalse, reason: target);
        expect(result.status, MetadataFetchStatus.blockedHost, reason: target);
        expect(result.isRetryable, isFalse, reason: target);
        expect(adapter.requests.length, 1, reason: 'Only initial public hop may be requested for $target');
      }
    });

    test('rejects non-http redirect schemes, redirect loops, and exceeding maxRedirects', () async {
      // Non-http Location header -> httpError
      adapter.handler = (_) async => _redirectBody('javascript:alert(1)', statusCode: 302);
      final jsRedir = await fetcher.fetch('https://93.184.216.34/js-redir');
      expect(jsRedir.status, MetadataFetchStatus.httpError);
      expect(jsRedir.httpStatusCode, 302);

      // Loop: A -> B -> A
      adapter.requests.clear();
      adapter.handler = (options) async {
        if (options.uri.path == '/loop-a') return _redirectBody('/loop-b', statusCode: 302);
        return _redirectBody('/loop-a', statusCode: 302);
      };
      final loop = await fetcher.fetch('https://93.184.216.34/loop-a');
      expect(loop.status, MetadataFetchStatus.tooManyRedirects);

      // Exceeding maxRedirects (4)
      var hopNum = 0;
      adapter.handler = (_) async => _redirectBody('/chain-${++hopNum}', statusCode: 302);
      final tooMany = await fetcher.fetch('https://93.184.216.34/chain-0');
      expect(tooMany.status, MetadataFetchStatus.tooManyRedirects);
    });

    test('handles direct image URLs, mislabelled HTML sniffing, unsupported binary content, and deep-DOM DoS', () async {
      // Direct image
      adapter.handler = (_) async => _bytesBody(_makePngBytes(width: 200, height: 100), contentType: 'image/png');
      final imgResult = await fetcher.fetch('https://93.184.216.34/photo.png');
      expect(imgResult.isSuccess, isTrue);
      expect(imgResult.metadata!.imageUrl, 'https://93.184.216.34/photo.png');
      expect(imgResult.metadata!.sources, contains(MetadataSource.directImage));

      // Mislabelled HTML (octet-stream starting with UTF-8 BOM + whitespace + '<')
      adapter.handler = (_) async => ResponseBody.fromBytes(
        [0xEF, 0xBB, 0xBF, ...utf8.encode('  <!doctype html><html><head><title>Sniffed Page</title></head></html>')],
        200,
        headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
        },
      );
      final sniffed = await fetcher.fetch('https://93.184.216.34/mislabelled');
      expect(sniffed.isSuccess, isTrue);
      expect(sniffed.metadata!.title, 'Sniffed Page');

      // Real PDF binary rejected as unsupportedContent
      adapter.handler = (_) async => ResponseBody.fromString(
        '%PDF-1.7 binary content',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/pdf'],
        },
      );
      final pdf = await fetcher.fetch('https://93.184.216.34/doc.pdf');
      expect(pdf.isSuccess, isFalse);
      expect(pdf.status, MetadataFetchStatus.unsupportedContent);

      // Pathological nesting blocked before html_parser.parse
      final hostile = '${'<div>' * 300}dos${'</div>' * 300}';
      adapter.handler = (_) async => _htmlBody(hostile);
      final dos = await fetcher.fetch('https://93.184.216.34/hostile');
      expect(dos.isSuccess, isFalse);
      expect(dos.status, MetadataFetchStatus.unsupportedContent);
      expect(dos.metadata?.siteName, '93.184.216.34');

      // Empty HTML body
      adapter.handler = (_) async => _htmlBody('   \n\t  ');
      final empty = await fetcher.fetch('https://93.184.216.34/empty');
      expect(empty.isSuccess, isFalse);
      expect(empty.status, MetadataFetchStatus.empty);
    });

    test('consults oEmbed discovery tag only when title or image is missing, and guards oEmbed SSRF', () async {
      // Case 1: Page missing title & image, declares oEmbed link -> triggers second fetch
      adapter.handler = (options) async {
        if (options.uri.path == '/video') {
          return _htmlBody('''
<html><head>
  <link rel="alternate" type="application/json+oembed" href="/api/oembed.json">
</head><body></body></html>
''');
        }
        if (options.uri.path == '/api/oembed.json') {
          return _jsonBody({
            'title': 'Demo Talk',
            'author_name': 'Jane Dev',
            'thumbnail_url': 'https://93.184.216.34/thumb.jpg',
            'thumbnail_width': 640,
            'thumbnail_height': 360,
            'provider_name': 'VideoHub',
          });
        }
        return _htmlBody('', statusCode: 404);
      };

      final oembedResult = await fetcher.fetch('https://93.184.216.34/video');
      expect(oembedResult.isSuccess, isTrue);
      expect(adapter.requests.length, 2);
      expect(oembedResult.metadata!.title, 'Demo Talk');
      expect(oembedResult.metadata!.description, 'Jane Dev');
      expect(oembedResult.metadata!.imageUrl, 'https://93.184.216.34/thumb.jpg');
      expect(oembedResult.metadata!.imageWidth, 640);
      expect(oembedResult.metadata!.imageHeight, 360);
      expect(oembedResult.metadata!.siteName, 'VideoHub');
      expect(oembedResult.metadata!.sources, contains(MetadataSource.oEmbed));

      // Case 2: Page already has title AND image -> oEmbed is NOT fetched
      adapter.requests.clear();
      adapter.handler = (_) async => _htmlBody('''
<html><head>
  <meta property="og:title" content="Complete">
  <meta property="og:image" content="https://93.184.216.34/complete.jpg">
  <link rel="alternate" type="application/json+oembed" href="/api/oembed.json">
</head><body></body></html>
''');
      final complete = await fetcher.fetch('https://93.184.216.34/complete');
      expect(complete.isSuccess, isTrue);
      expect(adapter.requests.length, 1);

      // Case 3: oEmbed discovery pointing at loopback is blocked without failing page metadata
      adapter.requests.clear();
      adapter.handler = (options) async {
        if (options.uri.host == '127.0.0.1') fail('SSRF: oEmbed endpoint on loopback must not be requested');
        return _htmlBody('''
<html><head>
  <title>Safe Title Only</title>
  <link rel="alternate" type="application/json+oembed" href="http://127.0.0.1/oembed">
</head><body></body></html>
''');
      };
      final safePage = await fetcher.fetch('https://93.184.216.34/safe-with-bad-oembed');
      expect(safePage.isSuccess, isTrue);
      expect(safePage.metadata!.title, 'Safe Title Only');
      expect(adapter.requests.length, 1);
    });

    test('dispatches known site parsers (YouTube) + known oEmbed provider and attaches fallback on 403', () async {
      // Web capabilities skip real DNS lookup while keeping synchronous UrlSafetyGuard active
      setCapabilitiesForTesting(PlatformCapabilities.web());

      adapter.handler = (options) async {
        if (options.uri.host == 'www.youtube.com' && options.uri.path == '/watch') {
          return _htmlBody('<html><head></head><body></body></html>');
        }
        if (options.uri.host == 'www.youtube.com' && options.uri.path == '/oembed') {
          return _jsonBody({
            'title': 'Never Gonna Give You Up',
            'author_name': 'Rick Astley',
            'thumbnail_url': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
            'provider_name': 'YouTube',
          });
        }
        return _htmlBody('', statusCode: 404);
      };

      final yt = await fetcher.fetch('https://youtu.be/dQw4w9WgXcQ?si=tracking');
      expect(yt.isSuccess, isTrue);
      expect(yt.metadata!.title, 'Never Gonna Give You Up');
      expect(yt.metadata!.siteName, 'YouTube');
      expect(yt.metadata!.imageUrl, contains('dQw4w9WgXcQ'));

      // NOTE: REAL BUG in UrlMetadataFetcher + YouTubeSiteParser when YouTube serves a minimal
      // shell `<title>YouTube</title>` without og:site_name: HtmlMetaParser sets title='YouTube',
      // oEmbed fetches the real video title + siteName='YouTube', fillMissingFrom keeps title='YouTube',
      // and then site.refine().normalized() strips title==siteName -> title becomes null!
      adapter.handler = (options) async {
        if (options.uri.host == 'www.youtube.com' && options.uri.path == '/watch') {
          return _htmlBody('<html><head><title>YouTube</title></head><body></body></html>');
        }
        if (options.uri.host == 'www.youtube.com' && options.uri.path == '/oembed') {
          return _jsonBody({
            'title': 'Real Video Title',
            'author_name': 'Creator',
            'thumbnail_url': 'https://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg',
            'provider_name': 'YouTube',
          });
        }
        return _htmlBody('', statusCode: 404);
      };
      final ytShell = await fetcher.fetch('https://youtu.be/abcDEF12345');
      expect(ytShell.isSuccess, isTrue);
      expect(ytShell.metadata!.title, 'Real Video Title');
      expect(ytShell.metadata!.siteName, 'YouTube');

      // Bot-blocked 403 on YouTube still attaches site parser fallback
      adapter.requests.clear();
      adapter.handler = (_) async => _htmlBody('Forbidden', statusCode: 403);
      final blocked = await fetcher.fetch('https://www.youtube.com/watch?v=9bZkp7q19f0');
      expect(blocked.isSuccess, isFalse);
      expect(blocked.status, MetadataFetchStatus.httpError);
      expect(blocked.httpStatusCode, 403);
      expect(blocked.isRetryable, isFalse);
      expect(blocked.metadata?.siteName, 'YouTube');
    });

    test('deduplicates concurrent requests, caches hits, invalidates cleanly, and classifies retryable vs permanent errors', () async {
      final gate = Completer<void>();
      var fetchCount = 0;

      adapter.handler = (_) async {
        fetchCount++;
        await gate.future;
        return _htmlBody('<html><head><meta property="og:title" content="Single Flight $fetchCount"></head></html>');
      };

      // Two equivalent URLs (different query order & fragment) share one in-flight request
      final f1 = fetcher.fetch('https://93.184.216.34/shared?b=2&a=1#one');
      final f2 = fetcher.fetch('HTTPS://93.184.216.34:443/shared?a=1&b=2#two');
      gate.complete();

      final results = await Future.wait([f1, f2]);
      expect(fetchCount, 1);
      expect(results[0].metadata!.title, 'Single Flight 1');
      expect(results[1].metadata!.title, 'Single Flight 1');

      // Subsequent fetch hits memory cache (still 1 HTTP call)
      final cached = await fetcher.fetch('https://93.184.216.34/shared?a=1&b=2');
      expect(fetchCount, 1);
      expect(cached.metadata!.title, 'Single Flight 1');

      // Invalidate forces a fresh fetch
      fetcher.invalidate('https://93.184.216.34/shared?a=1&b=2');
      final refreshed = await fetcher.fetch('https://93.184.216.34/shared?a=1&b=2');
      expect(fetchCount, 2);
      expect(refreshed.metadata!.title, 'Single Flight 2');

      // Retryable vs permanent error classification
      adapter.handler = (_) async => _htmlBody('Service Unavailable', statusCode: 503);
      final err503 = await fetcher.fetch('https://93.184.216.34/err503');
      expect(err503.status, MetadataFetchStatus.httpError);
      expect(err503.isRetryable, isTrue);
      expect(err503.shouldMarkAttempted, isFalse);

      adapter.handler = (_) async => throw DioException(
        requestOptions: RequestOptions(path: '/timeout'),
        type: DioExceptionType.receiveTimeout,
      );
      final timeout = await fetcher.fetch('https://93.184.216.34/timeout');
      expect(timeout.status, MetadataFetchStatus.timeout);
      expect(timeout.isRetryable, isTrue);

      adapter.handler = (_) async => _htmlBody('Not Found', statusCode: 404);
      final err404 = await fetcher.fetch('https://93.184.216.34/missing');
      expect(err404.status, MetadataFetchStatus.httpError);
      expect(err404.isRetryable, isFalse);
      expect(err404.shouldMarkAttempted, isTrue);

      // Negative cache suppresses immediate re-fetch of 404
      final requestsBefore = adapter.requests.length;
      final err404Again = await fetcher.fetch('https://93.184.216.34/missing');
      expect(err404Again.status, MetadataFetchStatus.httpError);
      expect(adapter.requests.length, requestsBefore);

      // Invalid URL never touches network
      final invalid = await fetcher.fetch('   ');
      expect(invalid.status, MetadataFetchStatus.invalidUrl);
      expect(adapter.requests.length, requestsBefore);
    });
  });

  // ===========================================================================
  // 2. MessageMetadataStore persistence, slots, TTL, corrupt JSON resilience
  // ===========================================================================
  group('MessageMetadataStore', () {
    setUp(() async {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        final s = SettingsService()..settings = Settings();
        s.initCompleted.complete();
        GetIt.I.registerSingleton<SettingsService>(s);
      }
      await Database.init(testOverride: AppDatabase.inMemory());
    });

    tearDown(() async {
      await Database.close();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
    });

    test('writes, reads, persists to Drift DB, and clears stale keys on overwrite', () async {
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'meta-msg-1', text: 'https://example.com', isFromMe: true, dateCreated: DateTime.utc(2025, 1, 1)),
      );
      expect(MessageMetadataStore.shouldFetch(msg), isTrue);
      expect(MessageMetadataStore.hasAttempted(msg), isFalse);
      expect(MessageMetadataStore.read(msg), isNull);

      MessageMetadataStore.write(
        msg,
        const UrlMetadata(
          title: 'Initial Title',
          description: 'Initial Desc',
          imageUrl: 'https://example.com/img.png',
          imageWidth: 800,
          imageHeight: 600,
          iconUrl: 'https://example.com/icon.png',
          siteName: 'Example',
          requestUrl: 'https://example.com',
          sources: {MetadataSource.openGraph},
        ),
        imageHash: 'sha256-img-1',
        iconHash: 'sha256-icon-1',
      );

      // Wait a microtask/event-loop turn for unawaited MessageRepo.upsertMessage
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final reloaded = await MessageRepo.findByGuid('meta-msg-1');
      expect(reloaded, isNotNull);

      final readBack = MessageMetadataStore.read(reloaded!);
      expect(readBack, isNotNull);
      expect(readBack!.title, 'Initial Title');
      expect(readBack.description, 'Initial Desc');
      expect(readBack.imageUrl, 'https://example.com/img.png');
      expect(readBack.imageWidth, 800);
      expect(readBack.sources, {MetadataSource.openGraph});
      expect(MessageMetadataStore.imageHash(reloaded, MetadataCacheSlot.urlPreview), 'sha256-img-1');
      expect(MessageMetadataStore.iconHash(reloaded, MetadataCacheSlot.urlPreview), 'sha256-icon-1');
      expect(MessageMetadataStore.shouldFetch(reloaded), isFalse);
      expect(MessageMetadataStore.hasAttempted(reloaded), isTrue);
      // Legacy back-compat keys written
      expect(reloaded.metadata!['image'], 'https://example.com/img.png');
      expect(reloaded.metadata!['previewImageFetched'], isTrue);

      // Overwriting with fewer fields clears stale description/image keys
      MessageMetadataStore.write(
        reloaded,
        const UrlMetadata(title: 'Refreshed Only Title', siteName: 'Example'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final updated = MessageMetadataStore.read(reloaded)!;
      expect(updated.title, 'Refreshed Only Title');
      expect(updated.description, isNull);
      expect(updated.imageUrl, isNull);
      expect(reloaded.metadata!.containsKey('description'), isFalse);
    });

    test('isolates urlPreview and photoSlideshow slots and preserves unrelated keys', () {
      final msg = Message(
        guid: 'slot-msg',
        metadata: {'serverKey': 'preserve-me'},
      );

      MessageMetadataStore.write(
        msg,
        const UrlMetadata(title: 'Card Title', siteName: 'Photos'),
        slot: MetadataCacheSlot.urlPreview,
        imageHash: 'url-img-hash',
        iconHash: 'url-icon-hash',
      );
      MessageMetadataStore.write(
        msg,
        const UrlMetadata(title: 'Ignored for slideshow'),
        slot: MetadataCacheSlot.photoSlideshow,
        imageHash: 'photo-thumb-hash',
        iconHash: 'ignored-icon-hash',
      );

      expect(MessageMetadataStore.read(msg, slot: MetadataCacheSlot.urlPreview)?.title, 'Card Title');
      expect(MessageMetadataStore.read(msg, slot: MetadataCacheSlot.photoSlideshow), isNull);
      expect(MessageMetadataStore.imageHash(msg, MetadataCacheSlot.urlPreview), 'url-img-hash');
      expect(MessageMetadataStore.imageHash(msg, MetadataCacheSlot.photoSlideshow), 'photo-thumb-hash');
      expect(MessageMetadataStore.iconHash(msg, MetadataCacheSlot.photoSlideshow), isNull);

      // Clearing urlPreview leaves photoSlideshow and serverKey intact
      MessageMetadataStore.clear(msg, slot: MetadataCacheSlot.urlPreview);
      expect(MessageMetadataStore.read(msg, slot: MetadataCacheSlot.urlPreview), isNull);
      expect(MessageMetadataStore.imageHash(msg, MetadataCacheSlot.urlPreview), isNull);
      expect(MessageMetadataStore.hasAttempted(msg, slot: MetadataCacheSlot.urlPreview), isFalse);
      expect(MessageMetadataStore.imageHash(msg, MetadataCacheSlot.photoSlideshow), 'photo-thumb-hash');
      expect(MessageMetadataStore.hasAttempted(msg, slot: MetadataCacheSlot.photoSlideshow), isTrue);
      expect(msg.metadata!['serverKey'], 'preserve-me');
    });

    test('enforces 24h retry TTL, treats legacy boolean-only rows as expired, and handles clock skew & corrupt types', () {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Legacy row carrying only boolean flag -> must retry
      final legacy = Message(guid: 'legacy', metadata: {'previewImageFetched': true});
      expect(MessageMetadataStore.shouldFetch(legacy), isTrue);
      expect(MessageMetadataStore.hasAttempted(legacy), isFalse);

      // Recent attempt (1 hour ago) -> suppressed
      final recent = Message(
        guid: 'recent',
        metadata: {'previewFetchedAt': now - const Duration(hours: 1).inMilliseconds},
      );
      expect(MessageMetadataStore.shouldFetch(recent), isFalse);
      expect(MessageMetadataStore.hasAttempted(recent), isTrue);

      // Expired attempt (25 hours ago) -> shouldFetch true, hasAttempted still true
      final expired = Message(
        guid: 'expired',
        metadata: {'previewFetchedAt': now - const Duration(hours: 25).inMilliseconds},
      );
      expect(MessageMetadataStore.shouldFetch(expired), isTrue);
      expect(MessageMetadataStore.hasAttempted(expired), isTrue);

      // Future timestamp (clock skew) -> age < 0 -> shouldFetch true
      final futureSkew = Message(
        guid: 'skew',
        metadata: {'previewFetchedAt': now + const Duration(hours: 2).inMilliseconds},
      );
      expect(MessageMetadataStore.shouldFetch(futureSkew), isTrue);

      // String/double timestamps parse cleanly
      final stringTs = Message(guid: 'str-ts', metadata: {'previewFetchedAt': '$now'});
      expect(MessageMetadataStore.shouldFetch(stringTs), isFalse);

      // Corrupt/wrong-type JSON values do not throw
      final corrupt = Message(
        guid: 'corrupt',
        metadata: {
          'title': 12345,
          'description': ['not', 'a', 'string'],
          'imageWidth': 'nan',
          'metadataSources': {'not': 'a list'},
          'previewImageMd5': '',
          'previewIconMd5': 999,
          'previewFetchedAt': {'corrupt': true},
        },
      );
      expect(MessageMetadataStore.read(corrupt), isNull);
      expect(MessageMetadataStore.imageHash(corrupt, MetadataCacheSlot.urlPreview), isNull);
      expect(MessageMetadataStore.iconHash(corrupt, MetadataCacheSlot.urlPreview), isNull);
      expect(MessageMetadataStore.shouldFetch(corrupt), isTrue);

      // Legacy metadata_fetch keys (`image`, `url`) read transparently
      final legacyPayload = Message(
        guid: 'legacy-meta',
        metadata: {'title': 'Old Preview', 'image': 'https://legacy.example/img.jpg', 'url': 'https://legacy.example/'},
      );
      final parsedLegacy = MessageMetadataStore.read(legacyPayload)!;
      expect(parsedLegacy.title, 'Old Preview');
      expect(parsedLegacy.imageUrl, 'https://legacy.example/img.jpg');
      expect(parsedLegacy.requestUrl, 'https://legacy.example/');
    });
  });

  // ===========================================================================
  // 3. PreviewImageDownloader & MetadataHelper caching / policy
  // ===========================================================================
  group('PreviewImageDownloader & MetadataHelper', () {
    late Directory tempDir;
    late _FakeMetadataHttpAdapter adapter;
    late UrlMetadataFetcher fetcher;
    late SettingsService settingsSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_url_preview_test_');
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      await Database.init(testOverride: AppDatabase.inMemory());

      adapter = _FakeMetadataHttpAdapter((_) async => _htmlBody('', statusCode: 404));
      final client = MetadataHttpClient(dio: _buildMockDio(adapter), maxRedirects: 4);
      fetcher = UrlMetadataFetcher(client: client, cache: MetadataMemoryCache());
      MetadataHelper.fetcher = fetcher;
    });

    tearDown(() async {
      await Database.close();
      setCapabilitiesForTesting(null);
      if (GetIt.I.isRegistered<FilesystemService>()) GetIt.I.unregister<FilesystemService>();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('downloads, validates dimensions & size, writes SHA-256 file, and deduplicates concurrent downloads', () async {
      final png = _makePngBytes(width: 320, height: 180, totalBytes: 512, fillSeed: 7);
      final gate = Completer<void>();
      var hits = 0;

      adapter.handler = (_) async {
        hits++;
        await gate.future;
        return _bytesBody(png, contentType: 'image/png');
      };

      final d1 = fetcher.images.download('https://93.184.216.34/hero.png');
      final d2 = fetcher.images.download('https://93.184.216.34/hero.png');
      gate.complete();

      final results = await Future.wait([d1, d2]);
      expect(hits, 1);
      final img = results[0]!;
      expect(results[1]!.hash, img.hash);
      expect(img.fromDisk, isFalse);
      expect(img.width, 320);
      expect(img.height, 180);
      expect(await File(img.path).exists(), isTrue);
      expect(await File(img.path).readAsBytes(), png);
    });

    test('rejects unsupported MIME types, non-image responses, tracking pixels, tiny/empty bodies, and caches permanent failures', () async {
      // Unsupported MIME (SVG)
      adapter.handler = (_) async => _bytesBody(Uint8List.fromList(utf8.encode('<svg>${'a' * 200}</svg>')), contentType: 'image/svg+xml');
      expect(await fetcher.images.download('https://93.184.216.34/logo.svg'), isNull);

      // Permanent failure negative-cache suppresses second request
      final reqsAfterSvg = adapter.requests.length;
      expect(await fetcher.images.download('https://93.184.216.34/logo.svg'), isNull);
      expect(adapter.requests.length, reqsAfterSvg);

      // clearFailures() lifts the negative cache
      fetcher.images.clearFailures();
      adapter.handler = (_) async => _bytesBody(_makePngBytes(width: 64, height: 64), contentType: 'image/png');
      expect(await fetcher.images.download('https://93.184.216.34/logo.svg'), isNotNull);

      // HEIC / AVIF rejected
      adapter.handler = (_) async => _bytesBody(_makePngBytes(width: 64, height: 64), contentType: 'image/avif');
      expect(await fetcher.images.download('https://93.184.216.34/photo.avif'), isNull);

      // text/html SPA fallback rejected
      adapter.handler = (_) async => _htmlBody('<html><body>SPA</body></html>');
      expect(await fetcher.images.download('https://93.184.216.34/favicon.ico'), isNull);

      // 1x1 tracking pixel (< minDimension 16) rejected
      adapter.handler = (_) async => _bytesBody(_makePngBytes(width: 1, height: 1, totalBytes: 256), contentType: 'image/png');
      expect(await fetcher.images.download('https://93.184.216.34/pixel.png'), isNull);

      // Body smaller than minBytes (128) rejected
      adapter.handler = (_) async => _bytesBody(Uint8List(64), contentType: 'image/png');
      expect(await fetcher.images.download('https://93.184.216.34/tiny.png'), isNull);

      // Empty body rejected
      adapter.handler = (_) async => _bytesBody(Uint8List(0), contentType: 'image/png');
      expect(await fetcher.images.download('https://93.184.216.34/empty.png'), isNull);
    });

    test('enforces max image byte cap (declared Content-Length and streamed truncation) and SSRF on image redirects', () async {
      // Declared Content-Length > 8MB rejected before reading stream
      adapter.handler = (_) async => _bytesBody(
        _makePngBytes(width: 100, height: 100),
        contentType: 'image/png',
        declaredContentLength: MetadataHttpClient.maxImageBytes + 1,
      );
      expect(await fetcher.images.download('https://93.184.216.34/huge-header.png'), isNull);

      // Streamed truncation: use a custom client with small stream cap? MetadataHttpClient.maxImageBytes is 8MB;
      // stream 9 chunks of 1MB each to trigger truncation cleanly in memory (~10ms).
      final oneMb = Uint8List(1024 * 1024);
      adapter.handler = (_) async => ResponseBody(
        Stream<Uint8List>.fromIterable(List.filled(9, oneMb)),
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
      expect(await fetcher.images.download('https://93.184.216.34/huge-stream.png'), isNull);

      // Redirect to cloud metadata IP blocked by SSRF check
      adapter.requests.clear();
      adapter.handler = (options) async {
        if (options.uri.host == '93.184.216.34') {
          return _redirectBody('http://169.254.169.254/latest/meta-data/', statusCode: 302);
        }
        fail('Image redirect SSRF was not blocked');
      };
      expect(await fetcher.images.download('https://93.184.216.34/ssrf-img.png'), isNull);
      expect(adapter.requests.length, 1);
    });

    test('retries transient 503 image failures without poisoning permanent negative cache', () async {
      var attempt = 0;
      adapter.handler = (_) async {
        attempt++;
        if (attempt == 1) return _htmlBody('Unavailable', statusCode: 503);
        return _bytesBody(_makePngBytes(width: 120, height: 120), contentType: 'image/png');
      };

      expect(await fetcher.images.download('https://93.184.216.34/flaky.png'), isNull);
      final retry = await fetcher.images.download('https://93.184.216.34/flaky.png');
      expect(retry, isNotNull);
      expect(attempt, 2);
    });

    test('MetadataHelper.resolveCachedImage reuses disk hits, enforces LinkPreviewPolicy, and persists hashes', () async {
      final png = _makePngBytes(width: 200, height: 150, totalBytes: 300, fillSeed: 99);
      adapter.handler = (_) async => _bytesBody(png, contentType: 'image/png');

      // Policy: contactsOnly -> unknown sender blocked, saved contact allowed, isFromMe allowed
      settingsSvc.settings.linkPreviewPolicy.value = LinkPreviewPolicy.contactsOnly;

      final strangerMsg = Message(
        guid: 'stranger-1',
        text: 'https://93.184.216.34/a',
        isFromMe: false,
        handle: Handle(address: '+15550001111'), // no contacts
      );
      expect(await MetadataHelper.shouldAutoFetch(strangerMsg), isFalse);
      expect(await MetadataHelper.resolveCachedImage(strangerMsg, 'https://93.184.216.34/img.png'), isNull);
      expect(adapter.requests, isEmpty);

      // Saved contact allowed
      final friendHandle = Handle(address: '+15550002222')
        ..contacts = [ContactV2(displayName: 'Alice', nativeContactId: 'c1')];
      final friendMsg = Message(guid: 'friend-1', text: 'https://93.184.216.34/a', isFromMe: false, handle: friendHandle);
      expect(await MetadataHelper.shouldAutoFetch(friendMsg), isTrue);

      final downloaded = await MetadataHelper.resolveCachedImage(friendMsg, 'https://93.184.216.34/img.png');
      expect(downloaded, isNotNull);
      expect(downloaded!.fromDisk, isFalse);
      expect(MessageMetadataStore.imageHash(friendMsg, MetadataCacheSlot.urlPreview), downloaded.hash);
      expect(adapter.requests.length, 1);

      // Even if policy switches to LinkPreviewPolicy.never, an existing disk hit is STILL served with 0 network calls!
      settingsSvc.settings.linkPreviewPolicy.value = LinkPreviewPolicy.never;
      final diskHit = await MetadataHelper.resolveCachedImage(friendMsg, 'https://93.184.216.34/img.png');
      expect(diskHit, isNotNull);
      expect(diskHit!.fromDisk, isTrue);
      expect(diskHit.hash, downloaded.hash);
      expect(adapter.requests.length, 1);

      // Policy: never blocks fetchForMessage unless manual: true
      final blockedRes = await MetadataHelper.fetchForMessage(friendMsg);
      expect(blockedRes.status, MetadataFetchStatus.disabledByUser);

      // Web capability disables PreviewImageDownloader.download & resolveCachedImage
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(await fetcher.images.download('https://93.184.216.34/web.png'), isNull);
      expect(await MetadataHelper.resolveCachedImage(friendMsg, 'https://93.184.216.34/img.png', bypassGate: true), isNull);
    });
  });

  // ===========================================================================
  // 4. UrlPreviewController layout, precedence, reactive states & disposal
  // ===========================================================================
  group('UrlPreviewController', () {
    late Directory tempDir;
    late _FakeMetadataHttpAdapter adapter;
    late UrlMetadataFetcher fetcher;
    late SettingsService settingsSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_url_ctrl_test_');
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.linkPreviewPolicy.value = LinkPreviewPolicy.always;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);

      final handleSvc = HandleService();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      await Database.init(testOverride: AppDatabase.inMemory());

      adapter = _FakeMetadataHttpAdapter((_) async => _htmlBody('', statusCode: 404));
      final client = MetadataHttpClient(dio: _buildMockDio(adapter), maxRedirects: 4);
      fetcher = UrlMetadataFetcher(client: client, cache: MetadataMemoryCache());
      MetadataHelper.fetcher = fetcher;
    });

    tearDown(() async {
      await Database.close();
      setCapabilitiesForTesting(null);
      if (GetIt.I.isRegistered<HandleService>()) GetIt.I.unregister<HandleService>();
      if (GetIt.I.isRegistered<FilesystemService>()) GetIt.I.unregister<FilesystemService>();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('resolves UrlPreviewLayout across bare, compact (title/summary/icon), hero, and inReply constraints', () {
      final ctrl = UrlPreviewController(data: UrlPreviewData(url: 'https://93.184.216.34/page'), file: null, vsync: _FakeVSync());
      addTearDown(ctrl.dispose);

      // Nothing loaded -> bare
      expect(ctrl.layout, UrlPreviewLayout.bare);

      // Favicon alone promotes bare -> compact (so the downloaded icon is not discarded)
      ctrl.iconImagePath.value = '/tmp/icon';
      expect(ctrl.layout, UrlPreviewLayout.compact);
      ctrl.iconImagePath.value = null;
      expect(ctrl.layout, UrlPreviewLayout.bare);

      // Summary alone promotes bare -> compact
      ctrl.fetchedMetadata.value = const UrlMetadata(description: 'Only summary');
      expect(ctrl.layout, UrlPreviewLayout.compact);

      // Preview image promotes to hero
      ctrl.previewImagePath.value = '/tmp/hero';
      expect(ctrl.layout, UrlPreviewLayout.hero);

      // Inside a reply bubble, hero is forbidden -> stays compact
      final replyCtrl = UrlPreviewController(
        data: UrlPreviewData(title: 'Reply Link', url: 'https://93.184.216.34/page'),
        file: null,
        vsync: _FakeVSync(),
      );
      addTearDown(replyCtrl.dispose);
      replyCtrl.attach(messageState: null, inReply: true);
      replyCtrl.previewImagePath.value = '/tmp/hero';
      expect(replyCtrl.layout, UrlPreviewLayout.compact);

      // Plugin payload artwork (bytes on PlatformFile) promotes to hero when previewImagePath is null
      final payloadCtrl = UrlPreviewController(data: UrlPreviewData(url: 'https://music.apple.com/song'), file: null, vsync: _FakeVSync());
      addTearDown(payloadCtrl.dispose);
      payloadCtrl.content.value = PlatformFile(name: 'art.jpg', size: 10, bytes: Uint8List(10));
      expect(payloadCtrl.hasPayloadArtwork, isTrue);
      expect(payloadCtrl.showsAppleImage, isTrue);
      expect(payloadCtrl.layout, UrlPreviewLayout.hero);
    });

    test('enforces Apple payloadData > fetchedMetadata > siteText > messageText precedence and anti-spoofing siteText', () {
      // Payload title/summary win over fetchedMetadata
      final withPayload = UrlPreviewController(
        data: UrlPreviewData(title: 'Apple Title', summary: 'Apple Summary', url: 'https://chat.whatsapp.com/invite'),
        file: null,
        vsync: _FakeVSync(),
      );
      addTearDown(withPayload.dispose);
      withPayload.fetchedMetadata.value = const UrlMetadata(
        title: 'Fetched Title',
        description: 'Fetched Summary',
        siteName: 'Spoofed Bank',
      );
      expect(withPayload.titleFor('raw text'), 'Apple Title');
      expect(withPayload.summary, 'Apple Summary');
      // Site text derived from URL host via SiteDisplayNames, NEVER from attacker-controlled og:site_name
      expect(withPayload.siteText, 'WhatsApp');
      expect(withPayload.showsSiteLine('raw text'), isTrue);

      // Without payload title, falls back to fetchedMetadata.title, then siteText, then messageText
      final noPayload = UrlPreviewController(
        data: UrlPreviewData(url: 'https://93.184.216.34/phish'),
        file: null,
        vsync: _FakeVSync(),
      );
      addTearDown(noPayload.dispose);
      // No metadata yet -> titleFor falls back to siteText, so showsSiteLine is false (no duplicate line)
      expect(noPayload.titleFor('https://93.184.216.34/phish'), '93.184.216.34');
      expect(noPayload.showsSiteLine('https://93.184.216.34/phish'), isFalse);

      // Attacker sets og:site_name="Apple" and og:title="Sign in" -> siteText MUST remain the real host
      noPayload.fetchedMetadata.value = const UrlMetadata(title: 'Sign in', siteName: 'Apple');
      expect(noPayload.titleFor('msg'), 'Sign in');
      expect(noPayload.siteText, '93.184.216.34');
      expect(noPayload.showsSiteLine('msg'), isTrue);

      // NOTE: Known bug in UrlPreviewController.webImageUrl (url_preview_controller.dart:172):
      // webImageUrl reads `data.imageMetadata?.url` instead of `effectiveData.imageMetadata?.url`,
      // so on Web, a location preview whose image is populated on `dataOverride` returns null for
      // `webImageUrl` even though `webIconUrl` (line 183) reads `effectiveData.iconMetadata?.url`.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final locCtrl = UrlPreviewController(
        data: UrlPreviewData(title: 'Location'),
        file: PlatformFile(name: 'loc.vcf', size: 1, bytes: Uint8List(1)),
        vsync: _FakeVSync(),
      );
      addTearDown(locCtrl.dispose);
      locCtrl.dataOverride.value = UrlPreviewData(
        title: 'Coffee Shop',
        imageMetadata: MediaMetadata(url: 'https://93.184.216.34/map.png'),
        iconMetadata: MediaMetadata(url: 'https://93.184.216.34/map-icon.png'),
      );
      expect(locCtrl.webIconUrl, 'https://93.184.216.34/map-icon.png');
      expect(locCtrl.webImageUrl, 'https://93.184.216.34/map.png');
    });

    test('runs full load lifecycle, caches on disk for subsequent controllers, and supports manual tap-to-load & refresh rollback', () async {
      final heroPng = _makePngBytes(width: 400, height: 220, totalBytes: 400, fillSeed: 11);
      final iconPng = _makePngBytes(width: 32, height: 32, totalBytes: 200, fillSeed: 22);

      adapter.handler = (options) async {
        if (options.uri.path == '/story') {
          return _htmlBody('''
<html><head>
  <meta property="og:title" content="Great Article">
  <meta property="og:description" content="Worth reading">
  <meta property="og:image" content="/hero.png">
  <link rel="icon" href="/icon.png">
</head></html>
''');
        }
        if (options.uri.path == '/hero.png') return _bytesBody(heroPng, contentType: 'image/png');
        if (options.uri.path == '/icon.png') return _bytesBody(iconPng, contentType: 'image/png');
        return _htmlBody('', statusCode: 404);
      };

      // 1. Policy gates unknown sender -> needsManualLoad = true, 0 network requests
      settingsSvc.settings.linkPreviewPolicy.value = LinkPreviewPolicy.contactsOnly;
      final msg = await MessageRepo.upsertMessage(
        Message(
          guid: 'ctrl-msg-1',
          text: 'https://93.184.216.34/story',
          isFromMe: false,
          dateCreated: DateTime.utc(2025, 2, 1),
          handle: Handle(address: '+15553334444'),
        ),
      );
      final state = MessageState(msg);
      final ctrl = UrlPreviewController(
        data: UrlPreviewData(url: 'https://93.184.216.34/story'),
        file: null,
        vsync: _FakeVSync(),
      );
      addTearDown(ctrl.dispose);

      ctrl.attach(messageState: state, inReply: false);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(ctrl.loading.value, isFalse);
      expect(ctrl.needsManualLoad.value, isTrue);
      expect(ctrl.layout, UrlPreviewLayout.bare);
      expect(adapter.requests, isEmpty);

      // 2. Manual tap bypasses policy -> fetches metadata + hero + icon -> layout becomes hero
      await ctrl.loadManually();
      expect(ctrl.manualLoadRunning.value, isFalse);
      expect(ctrl.needsManualLoad.value, isFalse);
      expect(ctrl.fetchedMetadata.value?.title, 'Great Article');
      expect(ctrl.previewImagePath.value, isNotNull);
      expect(ctrl.iconImagePath.value, isNotNull);
      expect(ctrl.previewImageFromDisk.value, isFalse);
      expect(ctrl.layout, UrlPreviewLayout.hero);

      // 3. A second controller mounted on the same message restores purely from store + disk (0 new HTTP requests!)
      final requestsBeforeSecond = adapter.requests.length;
      final ctrl2 = UrlPreviewController(
        data: UrlPreviewData(url: 'https://93.184.216.34/story'),
        file: null,
        vsync: _FakeVSync(),
      );
      addTearDown(ctrl2.dispose);
      ctrl2.attach(messageState: state, inReply: false, isClone: true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(adapter.requests.length, requestsBeforeSecond);
      expect(ctrl2.fetchedMetadata.value?.title, 'Great Article');
      expect(ctrl2.previewImagePath.value, ctrl.previewImagePath.value);
      expect(ctrl2.previewImageFromDisk.value, isTrue);
      expect(ctrl2.iconImageFromDisk.value, isTrue);
      expect(ctrl2.layout, UrlPreviewLayout.hero);

      // 4. Refresh failure rolls back to the previously loaded hero preview:
      MetadataHelper.invalidate('https://93.184.216.34/story');
      MetadataHelper.invalidateForMessage(msg);
      MessageMetadataStore.clear(msg);
      adapter.handler = (_) async => _htmlBody('Down', statusCode: 503);

      state.previewRefreshKey.value++;
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(ctrl.refreshRunning.value, isFalse);
      expect(ctrl.fetchedMetadata.value?.title, 'Great Article');
      expect(ctrl.previewImagePath.value, isNotNull);
      expect(ctrl.layout, UrlPreviewLayout.hero);
    });

    test('handles disposal mid-flight safely without throwing when async fetch completes', () async {
      final gate = Completer<void>();
      adapter.handler = (_) async {
        await gate.future;
        return _htmlBody('<html><head><meta property="og:title" content="Late Response"></head></html>');
      };

      final msg = Message(guid: 'dispose-msg', text: 'https://93.184.216.34/slow', isFromMe: true);
      final state = MessageState(msg);
      final ctrl = UrlPreviewController(
        data: UrlPreviewData(url: 'https://93.184.216.34/slow'),
        file: null,
        vsync: _FakeVSync(),
      );

      ctrl.attach(messageState: state, inReply: false);
      // Give load() time to reach the suspended HTTP call
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(ctrl.loading.value, isTrue);

      // Dispose while HTTP fetch is still in flight
      ctrl.dispose();

      // Completing the HTTP response must not throw or animate a disposed AnimationController
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Calling load() after dispose is a safe no-op
      await ctrl.load();
    });
  });
}
