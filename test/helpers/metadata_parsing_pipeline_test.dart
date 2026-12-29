import 'dart:async';

import 'package:bluebubbles/helpers/network/metadata/cache/metadata_memory_cache.dart';
import 'package:bluebubbles/helpers/network/metadata/models/metadata_fetch_result.dart';
import 'package:bluebubbles/helpers/network/metadata/models/url_metadata.dart';
import 'package:bluebubbles/helpers/network/metadata/network/fetch_concurrency_limiter.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/html_structure_guard.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/metadata_document_pipeline.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/metadata_parse_context.dart';
import 'package:bluebubbles/helpers/network/metadata/sites/site_parser_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

void main() {
  group('MetadataDocumentPipeline (OG > Twitter > JSON-LD > HTML > Microdata + Icon/Body fallback)', () {
    test('prefers Open Graph over Twitter/HTML and resolves relative image/icon URLs against <base href>', () {
      const html = '''
<!doctype html>
<html>
<head>
  <base href="https://cdn.example.com/assets/">
  <title>Fallback HTML Title</title>
  <meta property="og:title" content="OG Title &amp; More">
  <meta property="og:description" content="OG Description">
  <meta property="og:image" content="hero.png">
  <meta name="twitter:title" content="Twitter Title">
  <link rel="icon" href="/favicon.ico">
</head>
<body></body>
</html>
''';
      final uri = Uri.parse('https://example.com/post');
      final ctx = MetadataParseContext(document: html_parser.parse(html), requestUri: uri, finalUri: uri);
      final meta = MetadataDocumentPipeline.run(ctx);

      expect(meta.title, 'OG Title & More');
      expect(meta.description, 'OG Description');
      expect(meta.imageUrl, 'https://cdn.example.com/assets/hero.png');
      expect(meta.iconUrl, 'https://cdn.example.com/favicon.ico');
    });

    test('falls back through Twitter Card, JSON-LD, and HTML meta when earlier tags are missing', () {
      const html = '''
<html>
<head>
  <title>Page Title</title>
  <meta name="description" content="HTML Desc">
  <meta name="twitter:image" content="https://example.com/tw.jpg">
  <script type="application/ld+json">
    {"@context":"https://schema.org","@type":"Article","headline":"JSON-LD Headline"}
  </script>
</head>
<body></body>
</html>
''';
      final uri = Uri.parse('https://example.com/a');
      final ctx = MetadataParseContext(document: html_parser.parse(html), requestUri: uri, finalUri: uri);
      final meta = MetadataDocumentPipeline.run(ctx);

      expect(meta.title, 'JSON-LD Headline');
      expect(meta.description, 'HTML Desc');
      expect(meta.imageUrl, 'https://example.com/tw.jpg');
    });

    test('recovers cleanly from malformed JSON-LD and falls back to HTML meta', () {
      const html = '''
<html>
<head>
  <title>Clean Title</title>
  <meta name="description" content="Clean Desc">
  <script type="application/ld+json">{ invalid json !!!</script>
</head>
<body></body>
</html>
''';
      final uri = Uri.parse('https://example.com/broken-ld');
      final ctx = MetadataParseContext(document: html_parser.parse(html), requestUri: uri, finalUri: uri);
      final meta = MetadataDocumentPipeline.run(ctx);

      expect(meta.title, 'Clean Title');
      expect(meta.description, 'Clean Desc');
    });
  });

  group('HtmlStructureGuard', () {
    test('accepts normal HTML with void elements & script raw-text `<`, rejects deeply nested pathological HTML', () {
      final manyImgs = '<div>${'<img><br><meta>' * 500}</div>';
      expect(HtmlStructureGuard.isSafe(manyImgs), isTrue);

      const scriptWithAngles = '<html><body><script>if (a < b && b < c) { for (i=0;i<10;i++){} }</script></body></html>';
      expect(HtmlStructureGuard.isSafe(scriptWithAngles), isTrue);
      expect(HtmlStructureGuard.maxNestingDepth(scriptWithAngles), 2);

      final pathological = '${'<div>' * 300}boom${'</div>' * 300}';
      expect(HtmlStructureGuard.isSafe(pathological), isFalse);
      expect(HtmlStructureGuard.maxNestingDepth(pathological), greaterThan(HtmlStructureGuard.maxDepth));
    });
  });

  group('MetadataMemoryCache', () {
    test('deduplicates concurrent in-flight requests, caches successes, evicts LRU over maxEntries, skips disabledByUser', () async {
      final cache = MetadataMemoryCache(maxEntries: 2);
      var calls = 0;
      final gate = Completer<void>();

      Future<MetadataFetchResult> slowTask() async {
        calls++;
        await gate.future;
        return const MetadataFetchResult.success(UrlMetadata(title: 'Hello'));
      }

      final f1 = cache.runOnce('k1', slowTask);
      final f2 = cache.runOnce('k1', slowTask);
      gate.complete();
      final r1 = await f1;
      final r2 = await f2;

      expect(calls, 1);
      expect(r1.metadata?.title, 'Hello');
      expect(r2.metadata?.title, 'Hello');

      // Cached hit doesn't re-invoke task
      await cache.runOnce('k1', slowTask);
      expect(calls, 1);

      // disabledByUser is never cached
      var disabledCalls = 0;
      await cache.runOnce('k-disabled', () async {
        disabledCalls++;
        return const MetadataFetchResult.failure(MetadataFetchStatus.disabledByUser);
      });
      await cache.runOnce('k-disabled', () async {
        disabledCalls++;
        return const MetadataFetchResult.failure(MetadataFetchStatus.disabledByUser);
      });
      expect(disabledCalls, 2);

      // Eviction past maxEntries (2)
      await cache.runOnce('k2', () async => const MetadataFetchResult.success(UrlMetadata(title: 'Two')));
      await cache.runOnce('k3', () async => const MetadataFetchResult.success(UrlMetadata(title: 'Three')));
      var k1Refetched = false;
      await cache.runOnce('k1', () async {
        k1Refetched = true;
        return const MetadataFetchResult.success(UrlMetadata(title: 'One-Again'));
      });
      expect(k1Refetched, isTrue);
    });
  });

  group('FetchConcurrencyLimiter', () {
    test('caps concurrent active tasks and drains waiters in FIFO order even on error', () async {
      final limiter = FetchConcurrencyLimiter(2);
      var peak = 0;
      final order = <int>[];
      final gates = [Completer<void>(), Completer<void>()];

      final f0 = limiter.run(() async {
        peak = limiter.active > peak ? limiter.active : peak;
        order.add(0);
        await gates[0].future;
        throw StateError('boom');
      });
      final f1 = limiter.run(() async {
        peak = limiter.active > peak ? limiter.active : peak;
        order.add(1);
        await gates[1].future;
        return 1;
      });
      final f2 = limiter.run(() async {
        peak = limiter.active > peak ? limiter.active : peak;
        order.add(2);
        return 2;
      });
      final f3 = limiter.run(() async {
        peak = limiter.active > peak ? limiter.active : peak;
        order.add(3);
        return 3;
      });

      await Future<void>.delayed(Duration.zero);
      expect(limiter.active, 2);
      expect(limiter.queued, 2);

      gates[0].complete();
      gates[1].complete();

      await expectLater(f0, throwsStateError);
      expect(await Future.wait([f1, f2, f3]), [1, 2, 3]);
      expect(peak, 2);
      expect(order, [0, 1, 2, 3]);
      expect(limiter.active, 0);
      expect(limiter.queued, 0);
    });
  });

  group('SiteParserRegistry', () {
    test('routes YouTube, Reddit, Amazon, and Apple Maps URLs to dedicated parsers and returns null for generic URLs', () {
      expect(SiteParserRegistry.forUrl(Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ')), isNotNull);
      expect(SiteParserRegistry.forUrl(Uri.parse('https://youtu.be/dQw4w9WgXcQ')), isNotNull);
      expect(SiteParserRegistry.forUrl(Uri.parse('https://www.reddit.com/r/flutterdev/comments/abc/title')), isNotNull);
      expect(SiteParserRegistry.forUrl(Uri.parse('https://www.amazon.com/dp/B09G9FPHY6')), isNotNull);
      expect(SiteParserRegistry.forUrl(Uri.parse('https://maps.apple.com/?ll=37.33,-122.03')), isNotNull);
      expect(SiteParserRegistry.forUrl(Uri.parse('https://example.com/article')), isNull);
    });
  });
}
