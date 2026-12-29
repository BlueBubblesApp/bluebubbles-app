import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/helpers/network/metadata/models/metadata_fetch_result.dart';
import 'package:bluebubbles/helpers/network/metadata/models/metadata_source.dart';
import 'package:bluebubbles/helpers/network/metadata/models/url_metadata.dart';
import 'package:bluebubbles/helpers/network/metadata/network/html_body_decoder.dart';
import 'package:bluebubbles/helpers/network/metadata/network/metadata_http_client.dart';
import 'package:bluebubbles/helpers/network/metadata/network/oembed_resolver.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/metadata_parse_context.dart';
import 'package:bluebubbles/helpers/network/metadata/sites/amazon_site_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/sites/apple_maps_site_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/sites/reddit_site_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/sites/youtube_site_parser.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:html/parser.dart' as html_parser;

class _RecordedFetch {
  _RecordedFetch({required this.uri, required this.maxBytes, required this.accept});

  final Uri uri;
  final int maxBytes;
  final Set<FetchedContentKind>? accept;
}

class _FakeMetadataHttpClient extends MetadataHttpClient {
  _FakeMetadataHttpClient(this._handler);

  Future<FetchedResource> Function(Uri uri, int maxBytes, Set<FetchedContentKind>? accept) _handler;
  final List<_RecordedFetch> calls = [];

  set handler(Future<FetchedResource> Function(Uri uri, int maxBytes, Set<FetchedContentKind>? accept) next) {
    _handler = next;
  }

  @override
  Future<FetchedResource> fetch(Uri uri, {required int maxBytes, Set<FetchedContentKind>? accept}) {
    calls.add(_RecordedFetch(uri: uri, maxBytes: maxBytes, accept: accept));
    return _handler(uri, maxBytes, accept);
  }
}

MetadataParseContext _ctx(String html, String requestUrl, {String? finalUrl}) {
  final req = Uri.parse(requestUrl);
  final fin = Uri.parse(finalUrl ?? requestUrl);
  return MetadataParseContext(document: html_parser.parse(html), requestUri: req, finalUri: fin);
}

void main() {
  group('YouTubeSiteParser', () {
    const parser = YouTubeSiteParser();

    test('matches YouTube hosts and rejects lookalikes', () {
      for (final url in [
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://m.youtube.com/shorts/dQw4w9WgXcQ',
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ',
        'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ',
      ]) {
        expect(parser.matches(Uri.parse(url)), isTrue, reason: url);
      }

      for (final url in [
        'https://notyoutube.com/watch?v=dQw4w9WgXcQ',
        'https://youtube.com.evil.com/watch?v=dQw4w9WgXcQ',
        'https://youtu.be.evil.com/dQw4w9WgXcQ',
        'https://vimeo.com/123456',
      ]) {
        expect(parser.matches(Uri.parse(url)), isFalse, reason: url);
      }
    });

    test('videoId extracts 11-char IDs across watch, youtu.be, shorts, live, embed, /v and rejects malformed IDs', () {
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ')), 'dQw4w9WgXcQ');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://youtu.be/abc_DEF-012?si=track')), 'abc_DEF-012');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://m.youtube.com/shorts/dQw4w9WgXcQ')), 'dQw4w9WgXcQ');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/SHORTS/dQw4w9WgXcQ')), 'dQw4w9WgXcQ');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/live/dQw4w9WgXcQ')), 'dQw4w9WgXcQ');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ')), 'dQw4w9WgXcQ');
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/v/dQw4w9WgXcQ')), 'dQw4w9WgXcQ');

      // Invalid lengths, illegal chars, missing segment, non-YouTube host
      expect(YouTubeSiteParser.videoId(Uri.parse('https://youtu.be/short')), isNull);
      expect(YouTubeSiteParser.videoId(Uri.parse('https://youtu.be/tooLong12345')), isNull);
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/watch?v=bad!char123')), isNull);
      expect(YouTubeSiteParser.videoId(Uri.parse('https://www.youtube.com/@channel')), isNull);
      expect(YouTubeSiteParser.videoId(Uri.parse('https://youtu.be/')), isNull);
      expect(YouTubeSiteParser.videoId(Uri.parse('https://example.com/watch?v=dQw4w9WgXcQ')), isNull);
    });

    test('prepare canonicalizes video URLs preserving timestamp and strips noise/mobile host on non-video URLs', () {
      // Short link with tracking & start timestamp
      final fromShort = parser.prepare(Uri.parse('https://youtu.be/dQw4w9WgXcQ?si=abc123&t=42s#frag'));
      expect(fromShort.toString(), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s');

      // Embed link with `start` param mapped to `t`
      final fromEmbed = parser.prepare(
        Uri.parse('https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?start=90&feature=oembed'),
      );
      expect(fromEmbed.toString(), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=90');

      // Shorts link with tracking params dropped
      final fromShorts = parser.prepare(
        Uri.parse('https://m.youtube.com/shorts/dQw4w9WgXcQ?si=xyz&pp=1&utm_source=share'),
      );
      expect(fromShorts.toString(), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');

      // Non-video mobile URL -> rewritten to www.youtube.com, strips noise params, keeps search_query
      final searchUrl = parser.prepare(
        Uri.parse('https://m.youtube.com/results?search_query=flutter&si=abc&pp=xyz&utm_campaign=c1#top'),
      );
      expect(searchUrl.host, 'www.youtube.com');
      expect(searchUrl.path, '/results');
      expect(searchUrl.queryParameters, {'search_query': 'flutter'});
      expect(searchUrl.fragment, isEmpty);
    });

    test('refine fills missing siteName/thumbnail from requestUri or finalUri without overwriting existing fields', () {
      final ctx = _ctx('<html></html>', 'https://youtu.be/dQw4w9WgXcQ');
      final refined = parser.refine(const UrlMetadata(title: 'Video Title'), ctx);
      expect(refined.title, 'Video Title');
      expect(refined.siteName, 'YouTube');
      expect(refined.imageUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(refined.sources, contains(MetadataSource.siteParser));

      // Preserves already-extracted imageUrl & siteName
      const existing = UrlMetadata(
        title: 'Custom',
        siteName: 'YouTube Music',
        imageUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        sources: {MetadataSource.openGraph},
      );
      final preserved = parser.refine(existing, ctx);
      expect(preserved.siteName, 'YouTube Music');
      expect(preserved.imageUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg');
      expect(preserved.sources, {MetadataSource.openGraph, MetadataSource.siteParser});

      // Falls back to finalUri when requestUri has no video ID (e.g. redirect)
      final redirectCtx = _ctx(
        '<html></html>',
        'https://www.youtube.com/redirect',
        finalUrl: 'https://www.youtube.com/watch?v=abc_DEF-012',
      );
      final fromFinal = parser.refine(UrlMetadata.empty, redirectCtx);
      expect(fromFinal.imageUrl, 'https://i.ytimg.com/vi/abc_DEF-012/hqdefault.jpg');
    });

    test('fallback supplies 480x360 thumbnail metadata for videos and returns null for non-video links', () {
      final fb = parser.fallback(Uri.parse('https://youtu.be/dQw4w9WgXcQ'));
      expect(fb, isNotNull);
      expect(fb!.siteName, 'YouTube');
      expect(fb.imageUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(fb.imageWidth, 480);
      expect(fb.imageHeight, 360);
      expect(fb.title, isNull);
      expect(fb.description, isNull);
      expect(fb.sources, {MetadataSource.siteParser});

      expect(parser.fallback(Uri.parse('https://www.youtube.com/@FlutterDev')), isNull);
    });
  });

  group('RedditSiteParser', () {
    const parser = RedditSiteParser();

    test('matches reddit.com subdomains, redd.it, redditmedia.com and rejects lookalikes', () {
      for (final url in [
        'https://www.reddit.com/r/FlutterDev/comments/abc123/post/',
        'https://old.reddit.com/r/dart',
        'https://m.reddit.com/r/dart',
        'https://sh.reddit.com/r/dart',
        'https://redd.it/abc123',
        'https://www.redditmedia.com/r/dart',
      ]) {
        expect(parser.matches(Uri.parse(url)), isTrue, reason: url);
      }
      expect(parser.matches(Uri.parse('https://notreddit.com/r/dart')), isFalse);
      expect(parser.matches(Uri.parse('https://reddit.com.evil.com/r/dart')), isFalse);
    });

    test('prepare rewrites alternate reddit hosts to www.reddit.com and strips Reddit share/branch tracking params', () {
      for (final altHost in [
        'm.reddit.com',
        'i.reddit.com',
        'amp.reddit.com',
        'old.reddit.com',
        'np.reddit.com',
        'new.reddit.com',
        'sh.reddit.com',
      ]) {
        final prepared = parser.prepare(
          Uri.parse(
            'https://$altHost/r/FlutterDev/comments/xyz/title/?share_id=1&context=3&correlation_id=abc'
            '&ref=share&ref_source=link&rdt=55555&\$deep_link=true&_branch_match_id=99&utm_source=app'
            '&sort=top#comment',
          ),
        );
        expect(prepared.host, 'www.reddit.com', reason: altHost);
        expect(prepared.path, '/r/FlutterDev/comments/xyz/title/');
        expect(prepared.queryParameters, {'sort': 'top'}, reason: altHost);
        expect(prepared.fragment, isEmpty);
      }

      // redd.it short links keep their host while stripping tracking params
      final short = parser.prepare(Uri.parse('https://redd.it/abc123?utm_medium=ios&share_id=7'));
      expect(short.host, 'redd.it');
      expect(short.queryParameters, isEmpty);
    });

    test('refine fills siteName with Reddit only when missing and records siteParser source', () {
      final ctx = _ctx('<html></html>', 'https://www.reddit.com/r/FlutterDev/');
      final filled = parser.refine(const UrlMetadata(title: 'r/FlutterDev'), ctx);
      expect(filled.siteName, 'Reddit');
      expect(filled.sources, {MetadataSource.siteParser});

      final kept = parser.refine(const UrlMetadata(siteName: 'Old Reddit'), ctx);
      expect(kept.siteName, 'Old Reddit');
    });
  });

  group('AmazonSiteParser', () {
    const parser = AmazonSiteParser();

    test('matches global Amazon storefronts and short-link domains while rejecting lookalikes', () {
      for (final url in [
        'https://www.amazon.com/dp/B09G9FPHY6',
        'https://amazon.co.uk/gp/product/B09G9FPHY6',
        'https://www.amazon.co.jp/dp/B09G9FPHY6',
        'https://www.amazon.de/dp/B09G9FPHY6',
        'https://a.co/d/abc1234',
        'https://amzn.to/3xyzABC',
        'https://amzn.eu/d/abc',
        'https://amzn.asia/d/abc',
      ]) {
        expect(parser.matches(Uri.parse(url)), isTrue, reason: url);
      }
      expect(parser.matches(Uri.parse('https://amazon.com.evil.com/dp/B09G9FPHY6')), isFalse);
      expect(parser.matches(Uri.parse('https://myamazon.com/dp/B09G9FPHY6')), isFalse);
    });

    test('prepare collapses /dp/<ASIN>, /gp/product/<ASIN>, /product/<ASIN> to canonical /dp/<UPPER_ASIN> and strips search noise', () {
      // SEO-padded path with mixed-case ASIN, affiliate tags, and fragment
      final dp = parser.prepare(
        Uri.parse(
          'https://www.amazon.com/Sony-WH-1000XM5-Headphones/dp/b09xs7jwhh/ref=sr_1_1?tag=aff-20&qid=123&sr=8-1#customerReviews',
        ),
      );
      expect(dp.toString(), 'https://www.amazon.com/dp/B09XS7JWHH');

      // /gp/product/<ASIN> on regional storefront preserves host
      final gpProduct = parser.prepare(
        Uri.parse('https://www.amazon.co.uk/gp/product/B08N5WRWNW?psc=1&th=1&pd_rd_w=abc'),
      );
      expect(gpProduct.toString(), 'https://www.amazon.co.uk/dp/B08N5WRWNW');

      // /product/<ASIN>
      final product = parser.prepare(Uri.parse('https://www.amazon.de/product/B07FZ8S74R?ref_=nav'));
      expect(product.toString(), 'https://www.amazon.de/dp/B07FZ8S74R');

      // Non-product search URL (no valid 10-char ASIN) strips Amazon noise params but keeps search query `k`
      final search = parser.prepare(
        Uri.parse('https://www.amazon.com/s?k=mechanical+keyboard&crid=XYZ&sprefix=mech&ref=nb_sb_noss&utm_source=x'),
      );
      expect(search.path, '/s');
      expect(search.queryParameters, {'k': 'mechanical keyboard'});

      // Short link a.co without ASIN stays intact (minus tracking) and preserves encoded path
      final short = parser.prepare(Uri.parse('https://a.co/d/abc123?utm_source=ios#top'));
      expect(short.toString(), 'https://a.co/d/abc123');
      expect(short.hasQuery, isFalse);
      expect(short.hasFragment, isFalse);
    });

    test('refine extracts productTitle fallback chain, prioritizes high-res hero image, and rejects data URIs & beacons', () {
      const html = '''
<html><body>
  <span id="productTitle">  Sony WH-1000XM5 Wireless Headphones  </span>
  <img id="landingImage"
       src="data:image/gif;base64,R0lGODlhAQABAAAAACw="
       data-a-hires="https://m.media-amazon.com/images/I/med.jpg"
       data-old-hires="https://m.media-amazon.com/images/I/hires.jpg" />
</body></html>
''';
      final ctx = _ctx(html, 'https://www.amazon.com/dp/B09XS7JWHH');
      final refined = parser.refine(UrlMetadata.empty, ctx);

      expect(refined.title, 'Sony WH-1000XM5 Wireless Headphones');
      expect(refined.imageUrl, 'https://m.media-amazon.com/images/I/hires.jpg');
      expect(refined.siteName, 'Amazon');
      expect(refined.sources, {MetadataSource.siteParser});

      // Replaces a beacon imageUrl in base (and clears stale beacon dimensions) when DOM has a real hero image
      final withBeacon = parser.refine(
        const UrlMetadata(
          title: 'Existing Title',
          imageUrl: 'https://fls-na.amazon.com/1/batch/1/OP/renderTimingPixel.png',
          imageWidth: 1,
          imageHeight: 1,
        ),
        ctx,
      );
      expect(withBeacon.title, 'Existing Title');
      expect(withBeacon.imageUrl, 'https://m.media-amazon.com/images/I/hires.jpg');
      expect(withBeacon.imageWidth, isNull);
      expect(withBeacon.imageHeight, isNull);

      // Clears a beacon imageUrl completely when DOM has no hero image
      final clearedBeacon = parser.refine(
        const UrlMetadata(
          title: 'Widget',
          imageUrl: 'https://fls-na.amazon.com/1/batch/1/OP/renderTimingPixel.png',
          imageWidth: 1,
          imageHeight: 1,
        ),
        _ctx('<html><body><span id="productTitle">Widget</span></body></html>', 'https://www.amazon.com/dp/B09XS7JWHH'),
      );
      expect(clearedBeacon.imageUrl, isNull);
      expect(clearedBeacon.imageWidth, isNull);
      expect(clearedBeacon.imageHeight, isNull);

      // Falls back across secondary IDs (#btAsinTitle, #imgBlkFront) and skips beacon/data: attributes
      const fallbackHtml = '''
<html><body>
  <span id="productTitle">   </span>
  <h1 id="btAsinTitle">Paperback Book Title</h1>
  <img id="landingImage" src="https://fls-na.amazon.com/1x1.gif" />
  <img id="imgBlkFront" data-old-hires="data:image/png;base64,AAA" src="https://m.media-amazon.com/images/I/book.jpg" />
</body></html>
''';
      final fb = parser.refine(UrlMetadata.empty, _ctx(fallbackHtml, 'https://www.amazon.com/dp/0123456789'));
      expect(fb.title, 'Paperback Book Title');
      expect(fb.imageUrl, 'https://m.media-amazon.com/images/I/book.jpg');

      // Preserves legitimate non-beacon base.imageUrl
      final keepGood = parser.refine(
        const UrlMetadata(imageUrl: 'https://m.media-amazon.com/images/I/og-hero.jpg'),
        ctx,
      );
      expect(keepGood.imageUrl, 'https://m.media-amazon.com/images/I/og-hero.jpg');
    });
  });

  group('AppleMapsSiteParser', () {
    const parser = AppleMapsSiteParser();

    test('matches maps.apple.com URLs (including ll/q/address/place shapes) and rejects other hosts', () {
      for (final url in [
        'https://maps.apple.com/?ll=37.3349,-122.0090&q=Apple+Park',
        'https://maps.apple.com/?address=1+Apple+Park+Way,+Cupertino,+CA',
        'https://maps.apple.com/place?auid=123456',
      ]) {
        expect(parser.matches(Uri.parse(url)), isTrue, reason: url);
      }
      expect(parser.matches(Uri.parse('https://apple.com/maps')), isFalse);
      expect(parser.matches(Uri.parse('https://maps.google.com/?q=37.33,-122.00')), isFalse);
      expect(parser.matches(Uri.parse('https://maps.apple.com.evil.com/?ll=0,0')), isFalse);
    });

    test('refine strips trailing Apple Maps suffix from <title> and extracts canonical place link from .sc-platter-cell', () {
      const html = '''
<html>
<head>
  <title>Blue Bottle Coffee - Ferry Building - Apple Maps</title>
</head>
<body>
  <div class="sc-platter-cell">
    <span>Open</span>
    <a href="/place?ll=37.7955,-122.3937&amp;q=Blue+Bottle+Coffee">Open in Maps</a>
  </div>
</body>
</html>
''';
      final ctx = _ctx(html, 'https://maps.apple.com/?ll=37.7955,-122.3937&q=37.7955,-122.3937');
      final refined = parser.refine(
        const UrlMetadata(title: 'Generic OG Title', canonicalUrl: 'https://maps.apple.com/old'),
        ctx,
      );

      // Uses lastIndexOf(' - ') so internal dashes in the place name are preserved
      expect(refined.title, 'Blue Bottle Coffee - Ferry Building');
      expect(refined.siteName, 'Apple Maps');
      expect(refined.canonicalUrl, 'https://maps.apple.com/place?ll=37.7955,-122.3937&q=Blue+Bottle+Coffee');
      expect(refined.sources, {MetadataSource.siteParser});
    });

    test('refine handles titles without suffix, skips unsafe hrefs, and falls back to base fields when DOM lacks them', () {
      const html = '''
<html>
<head><title>Central Park</title></head>
<body>
  <div class="sc-platter-cell">
    <a href="javascript:void(0)">Ignore me</a>
  </div>
</body>
</html>
''';
      final ctx = _ctx(html, 'https://maps.apple.com/?q=Central+Park');
      final refined = parser.refine(
        const UrlMetadata(canonicalUrl: 'https://maps.apple.com/?q=Central+Park', siteName: 'Maps'),
        ctx,
      );
      expect(refined.title, 'Central Park');
      expect(refined.siteName, 'Maps');
      expect(refined.canonicalUrl, 'https://maps.apple.com/?q=Central+Park');

      // Empty document falls back to base.title and defaults siteName
      final emptyRefined = parser.refine(
        const UrlMetadata(title: 'Fallback Title'),
        _ctx('<html><head><title>   </title></head></html>', 'https://maps.apple.com/'),
      );
      expect(emptyRefined.title, 'Fallback Title');
      expect(emptyRefined.siteName, 'Apple Maps');
    });
  });

  group('HtmlBodyDecoder', () {
    test('handles empty input and decodes UTF-8 by default', () {
      expect(HtmlBodyDecoder.decode(Uint8List(0)), '');

      const sample = '<html><head><title>Café — 日本語 🚀</title></head></html>';
      final bytes = Uint8List.fromList(utf8.encode(sample));
      expect(HtmlBodyDecoder.decode(bytes), sample);
    });

    test('honors Content-Type header charset (including quoted & mixed-case) over <meta charset>', () {
      // Bytes for Windows-1252: 0x80 (€), 0x93 (“), 0x94 (”), 0x97 (—), 0xE9 (é)
      final cp1252Bytes = Uint8List.fromList([
        ...ascii.encode('<meta charset="utf-8"><p>'),
        0x80, // €
        0x20,
        0x93, // “
        0x48, // H
        0x69, // i
        0x94, // ”
        0x20,
        0x97, // —
        0x20,
        0x63, // c
        0x61, // a
        0x66, // f
        0xE9, // é
        ...ascii.encode('</p>'),
      ]);

      // Content-Type wins over contradicting <meta charset="utf-8">
      final decoded = HtmlBodyDecoder.decode(cp1252Bytes, contentType: 'text/html; CHARSET="ISO-8859-1"');
      expect(decoded, '<meta charset="utf-8"><p>€ “Hi” — café</p>');

      // Reverse: Content-Type UTF-8 overrides <meta charset="windows-1252">
      final utf8Bytes = Uint8List.fromList(utf8.encode('<meta charset="windows-1252"><p>café</p>'));
      expect(
        HtmlBodyDecoder.decode(utf8Bytes, contentType: 'text/html; charset=utf-8'),
        '<meta charset="windows-1252"><p>café</p>',
      );
    });

    test('sniffs <meta charset> and <meta http-equiv="Content-Type"> within 2048-byte window and decodes CP1252 aliases', () {
      for (final alias in [
        'iso-8859-1',
        'iso8859-1',
        'latin1',
        'latin-1',
        'l1',
        'windows-1252',
        'cp1252',
        'cp-1252',
        'ansi',
      ]) {
        final bytes = Uint8List.fromList([
          ...ascii.encode('<meta charset="$alias">'),
          0x91, // ‘
          0x92, // ’
          0x96, // –
          0x85, // …
          0x99, // ™
        ]);
        expect(HtmlBodyDecoder.decode(bytes), '<meta charset="$alias">‘’–…™', reason: alias);
      }

      // http-equiv form
      final httpEquivBytes = Uint8List.fromList([
        ...ascii.encode('<meta http-equiv="Content-Type" content="text/html; charset=windows-1252">'),
        0x80, // €
      ]);
      expect(
        HtmlBodyDecoder.decode(httpEquivBytes),
        '<meta http-equiv="Content-Type" content="text/html; charset=windows-1252">€',
      );
    });

    test('stops sniffing <meta charset> past 2048 bytes and safely decodes unknown charsets / malformed UTF-8', () {
      final padding = ' ' * 2100;
      final lateMetaBytes = Uint8List.fromList([
        ...ascii.encode('<!--$padding--><meta charset="windows-1252">'),
        0xE9, // invalid standalone UTF-8 byte; would be 'é' if meta had been sniffed
      ]);

      final decoded = HtmlBodyDecoder.decode(lateMetaBytes);
      expect(decoded, contains('\uFFFD'));
      expect(decoded, isNot(contains('é')));

      // Unknown charset (e.g. shift_jis) never throws and preserves ASCII markup
      final unknownCharsetBytes = Uint8List.fromList([
        ...ascii.encode('<title>Hello</title>'),
        0x82,
        0xA0,
      ]);
      final fallback = HtmlBodyDecoder.decode(unknownCharsetBytes, contentType: 'text/html; charset=shift_jis');
      expect(fallback, startsWith('<title>Hello</title>'));
      expect(fallback, contains('\uFFFD'));
    });
  });

  group('OEmbedResolver & OEmbedProvider', () {
    late _FakeMetadataHttpClient fakeClient;
    late OEmbedResolver resolver;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      fakeClient = _FakeMetadataHttpClient((uri, maxBytes, accept) async {
        return FetchedResource(
          bytes: Uint8List.fromList(utf8.encode('{}')),
          statusCode: 200,
          finalUri: uri,
          contentType: 'application/json',
          kind: FetchedContentKind.json,
          truncated: false,
        );
      });
      resolver = OEmbedResolver(fakeClient);
    });

    tearDown(() {
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('OEmbedProvider.knownProviders matches supported hosts & subdomains and rejects lookalikes', () {
      bool matchesAny(String raw) => OEmbedResolver.knownProviders.any((p) => p.matches(Uri.parse(raw)));

      for (final url in [
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ',
        'https://vimeo.com/123456',
        'https://soundcloud.com/artist/track',
        'https://open.spotify.com/track/abc',
        'https://flic.kr/p/abc',
        'https://www.tiktok.com/@u/video/1',
        'https://www.reddit.com/r/flutter/comments/1/x',
        'https://giphy.com/gifs/abc',
        'https://dai.ly/x123',
      ]) {
        expect(matchesAny(url), isTrue, reason: url);
      }

      expect(matchesAny('https://example.com/post'), isFalse);
      expect(matchesAny('https://notyoutube.com/watch?v=abc'), isFalse);
      expect(matchesAny('https://vimeo.com.evil.com/123'), isFalse);
    });

    test('discovers <link rel="alternate" type="application/json+oembed"> ahead of knownProviders and parses all fields', () async {
      const html = '''
<html>
<head>
  <link rel="alternate" type="text/xml+oembed" href="/oembed.xml">
  <link rel="stylesheet" type="application/json+oembed" href="/wrong-rel.json">
  <link rel="alternate nofollow" type="application/json+oembed" href="/custom/oembed?id=42">
</head>
</html>
''';
      fakeClient.handler = (uri, maxBytes, accept) async {
        return FetchedResource(
          bytes: Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'title': '  Custom Embed Title  ',
                'author_name': 'Jane Doe',
                'thumbnail_url': 'https://cdn.example.com/thumb.jpg',
                'thumbnail_width': 640.4,
                'thumbnail_height': '360',
                'provider_name': 'CustomSite',
                'web_page': 'https://example.com/canonical/42',
                'author_url': 'https://example.com/author/jane',
              }),
            ),
          ),
          statusCode: 200,
          finalUri: uri,
          contentType: 'application/json',
          kind: FetchedContentKind.json,
          truncated: false,
        );
      };

      final pageUri = Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      final ctx = _ctx(html, pageUri.toString());
      final result = await resolver.resolve(pageUri, context: ctx);

      // Page discovery link took precedence over YouTube knownProvider
      expect(fakeClient.calls.single.uri.toString(), 'https://www.youtube.com/custom/oembed?id=42');
      expect(fakeClient.calls.single.maxBytes, MetadataHttpClient.maxJsonBytes);
      expect(fakeClient.calls.single.accept, {FetchedContentKind.json, FetchedContentKind.html});

      expect(result, isNotNull);
      expect(result!.title, 'Custom Embed Title');
      expect(result.description, 'Jane Doe');
      expect(result.imageUrl, 'https://cdn.example.com/thumb.jpg');
      expect(result.imageWidth, 640);
      expect(result.imageHeight, 360);
      expect(result.siteName, 'CustomSite');
      expect(result.canonicalUrl, 'https://example.com/canonical/42');
      expect(result.sources, {MetadataSource.oEmbed});
    });

    test('falls back to knownProviders with url/format params, provider siteName fallback, and author_url canonical fallback', () async {
      fakeClient.handler = (uri, maxBytes, accept) async {
        return FetchedResource(
          bytes: Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'title': 'Vimeo Reel',
                'author_name': 'Director',
                'author_url': 'https://vimeo.com/director',
              }),
            ),
          ),
          statusCode: 200,
          finalUri: uri,
          contentType: 'application/json',
          kind: FetchedContentKind.json,
          truncated: false,
        );
      };

      final pageUri = Uri.parse('https://vimeo.com/987654');
      final result = await resolver.resolve(pageUri);

      expect(fakeClient.calls.single.uri.toString(), 'https://vimeo.com/api/oembed.json?url=https%3A%2F%2Fvimeo.com%2F987654&format=json');
      expect(result, isNotNull);
      expect(result!.title, 'Vimeo Reel');
      expect(result.siteName, 'Vimeo'); // fallback from OEmbedProvider.name
      expect(result.canonicalUrl, 'https://vimeo.com/director'); // fallback when web_page absent
    });

    test('returns null without fetching for unknown hosts, and degrades cleanly on non-Map JSON, invalid JSON, or fetch error', () async {
      // Unknown host with no discovery tag -> no HTTP call
      final unknown = await resolver.resolve(Uri.parse('https://example.com/article'));
      expect(unknown, isNull);
      expect(fakeClient.calls, isEmpty);

      // JSON array instead of object -> null
      fakeClient.handler = (uri, maxBytes, accept) async => FetchedResource(
            bytes: Uint8List.fromList(utf8.encode('[1, 2, 3]')),
            statusCode: 200,
            finalUri: uri,
            contentType: 'application/json',
            kind: FetchedContentKind.json,
            truncated: false,
          );
      expect(await resolver.resolve(Uri.parse('https://vimeo.com/1')), isNull);

      // Malformed JSON -> null (does not throw)
      fakeClient.handler = (uri, maxBytes, accept) async => FetchedResource(
            bytes: Uint8List.fromList(utf8.encode('{broken json')),
            statusCode: 200,
            finalUri: uri,
            contentType: 'application/json',
            kind: FetchedContentKind.json,
            truncated: false,
          );
      expect(await resolver.resolve(Uri.parse('https://vimeo.com/2')), isNull);

      // Fetch throws MetadataFetchException -> null (does not throw)
      fakeClient.handler = (uri, maxBytes, accept) async {
        throw MetadataFetchException(MetadataFetchStatus.timeout);
      };
      expect(await resolver.resolve(Uri.parse('https://vimeo.com/3')), isNull);
    });
  });

  group('UrlMetadata', () {
    test('state getters (isEmpty, hasCoreFields, hasDisplayableContent, displayUrl, imageAspectRatio) enforce invariants', () {
      expect(UrlMetadata.empty.isEmpty, isTrue);
      expect(UrlMetadata.empty.isNotEmpty, isFalse);
      expect(UrlMetadata.empty.hasCoreFields, isFalse);
      expect(UrlMetadata.empty.hasDisplayableContent, isFalse);

      // Host-only metadata (siteName + iconUrl) is non-empty but NOT displayable content
      const hostOnly = UrlMetadata(siteName: 'Example', iconUrl: 'https://example.com/favicon.ico');
      expect(hostOnly.isNotEmpty, isTrue);
      expect(hostOnly.hasDisplayableContent, isFalse);
      expect(hostOnly.hasCoreFields, isFalse);

      // Core fields all present
      const full = UrlMetadata(
        title: 'Title',
        description: 'Desc',
        imageUrl: 'https://example.com/img.jpg',
        imageWidth: 1200,
        imageHeight: 600,
        requestUrl: 'https://t.co/short',
        canonicalUrl: 'https://example.com/canon',
        finalUrl: 'https://example.com/final',
      );
      expect(full.hasCoreFields, isTrue);
      expect(full.hasDisplayableContent, isTrue);
      expect(full.displayUrl, 'https://t.co/short');
      expect(full.imageAspectRatio, 2.0);

      // displayUrl fallback order: requestUrl > canonicalUrl > finalUrl
      expect(
        const UrlMetadata(canonicalUrl: 'https://a.com', finalUrl: 'https://b.com').displayUrl,
        'https://a.com',
      );
      expect(const UrlMetadata(finalUrl: 'https://b.com').displayUrl, 'https://b.com');

      // imageAspectRatio rejects tiny placeholder dimensions (< 8px) and extreme aspect ratios (< 0.05 or > 20)
      expect(const UrlMetadata(imageWidth: 1, imageHeight: 1).imageAspectRatio, isNull);
      expect(const UrlMetadata(imageWidth: 7, imageHeight: 100).imageAspectRatio, isNull);
      expect(const UrlMetadata(imageWidth: 1000, imageHeight: 10).imageAspectRatio, isNull); // ratio 100 > 20
      expect(const UrlMetadata(imageWidth: 10, imageHeight: 1000).imageAspectRatio, isNull); // ratio 0.01 < 0.05
      expect(const UrlMetadata(imageWidth: 8, imageHeight: 8).imageAspectRatio, 1.0);
    });

    test('fillMissingFrom preserves existing fields, merges sources, and keeps image dimensions paired with their imageUrl', () {
      // Base already has imageUrl WITHOUT dimensions -> must NOT adopt other's dimensions
      const baseWithImage = UrlMetadata(
        title: 'OG Title',
        imageUrl: 'https://example.com/og.png',
        sources: {MetadataSource.openGraph},
      );
      const secondary = UrlMetadata(
        title: 'Twitter Title',
        description: 'Twitter Desc',
        imageUrl: 'https://example.com/tw.png',
        imageWidth: 800,
        imageHeight: 400,
        canonicalUrl: 'https://example.com/canon',
        themeColor: '#123456',
        sources: {MetadataSource.twitterCard},
      );

      final merged1 = baseWithImage.fillMissingFrom(secondary);
      expect(merged1.title, 'OG Title');
      expect(merged1.description, 'Twitter Desc');
      expect(merged1.imageUrl, 'https://example.com/og.png');
      expect(merged1.imageWidth, isNull);
      expect(merged1.imageHeight, isNull);
      expect(merged1.canonicalUrl, 'https://example.com/canon');
      expect(merged1.themeColor, '#123456');
      expect(merged1.sources, {MetadataSource.openGraph, MetadataSource.twitterCard});

      // Base lacks imageUrl -> adopts BOTH imageUrl and dimensions from other
      const baseNoImage = UrlMetadata(title: 'OG Title', sources: {MetadataSource.openGraph});
      final merged2 = baseNoImage.fillMissingFrom(secondary);
      expect(merged2.imageUrl, 'https://example.com/tw.png');
      expect(merged2.imageWidth, 800);
      expect(merged2.imageHeight, 400);

      // Short-circuits on null or empty other
      expect(identical(baseNoImage.fillMissingFrom(null), baseNoImage), isTrue);
      expect(identical(baseNoImage.fillMissingFrom(UrlMetadata.empty), baseNoImage), isTrue);

      // Does NOT short-circuit when other only supplies canonicalUrl or themeColor
      final mergedTheme = baseNoImage.fillMissingFrom(const UrlMetadata(themeColor: '#fff'));
      expect(mergedTheme.themeColor, '#fff');
    });

    test('normalized cleans text, deduplicates title==siteName & description==title, resolves URLs, and filters bogus pixels', () {
      final baseUri = Uri.parse('https://example.com/blog/2026/post.html');

      // Title identical to siteName (case-insensitive) is cleared; relative URLs resolved; bad pixels cleared
      final raw = const UrlMetadata(
        title: '  Example   News  ',
        siteName: 'example news',
        description: '  Hello &amp;amp; world  ',
        imageUrl: '../img/hero.png',
        imageWidth: 0,
        imageHeight: 25000,
        iconUrl: 'javascript:alert(1)',
        canonicalUrl: '/canonical-post',
        themeColor: '  #1a1a1a  ',
      ).normalized(baseUri);

      expect(raw.siteName, 'example news');
      expect(raw.title, isNull); // redundant with siteName
      expect(raw.description, 'Hello &amp; world'); // single unescape pass on already-unescaped string
      expect(raw.imageUrl, 'https://example.com/blog/img/hero.png');
      expect(raw.imageWidth, isNull); // <= 0 rejected
      expect(raw.imageHeight, isNull); // > 20000 rejected
      expect(raw.iconUrl, isNull); // javascript: rejected
      expect(raw.canonicalUrl, 'https://example.com/canonical-post');
      expect(raw.themeColor, '#1a1a1a');

      // Description matching title verbatim is cleared; placeholder values dropped
      final dupDesc = const UrlMetadata(
        title: 'Breaking Story',
        description: '  Breaking   Story  ',
        siteName: 'null',
        imageWidth: 1200,
        imageHeight: 630,
      ).normalized(baseUri);
      expect(dupDesc.title, 'Breaking Story');
      expect(dupDesc.description, isNull);
      expect(dupDesc.siteName, isNull);
      expect(dupDesc.imageWidth, 1200);
      expect(dupDesc.imageHeight, 630);
    });

    test('toJson / fromJson round-trip preserves all fields, writes legacy aliases, and tolerates legacy/coerced/malformed inputs', () {
      const original = UrlMetadata(
        title: 'Article Title',
        description: 'Summary text',
        imageUrl: 'https://cdn.example.com/img.png',
        imageWidth: 1200,
        imageHeight: 630,
        iconUrl: 'https://example.com/favicon.ico',
        siteName: 'Example',
        canonicalUrl: 'https://example.com/article',
        themeColor: '#000000',
        requestUrl: 'https://example.com/a?x=1',
        finalUrl: 'https://example.com/article',
        sources: {MetadataSource.openGraph, MetadataSource.siteParser},
        fetchedAt: 1700000000000,
      );

      final json = original.toJson();
      expect(json.keys.toSet(), UrlMetadata.jsonKeys);
      expect(json['image'], original.imageUrl);
      expect(json['url'], original.requestUrl);

      final roundTripped = UrlMetadata.fromJson(json);
      expect(roundTripped.title, original.title);
      expect(roundTripped.description, original.description);
      expect(roundTripped.imageUrl, original.imageUrl);
      expect(roundTripped.imageWidth, original.imageWidth);
      expect(roundTripped.imageHeight, original.imageHeight);
      expect(roundTripped.iconUrl, original.iconUrl);
      expect(roundTripped.siteName, original.siteName);
      expect(roundTripped.canonicalUrl, original.canonicalUrl);
      expect(roundTripped.themeColor, original.themeColor);
      expect(roundTripped.requestUrl, original.requestUrl);
      expect(roundTripped.finalUrl, original.finalUrl);
      expect(roundTripped.sources, original.sources);
      expect(roundTripped.fetchedAt, original.fetchedAt);

      // Legacy-only payload + string/double int coercion + unknown source names + blank strings
      final legacy = UrlMetadata.fromJson({
        'title': '   ',
        'description': 12345, // wrong type -> null
        'image': 'https://legacy.example.com/old.jpg',
        'url': 'https://legacy.example.com/page',
        'imageWidth': '640',
        'imageHeight': 480.6,
        'fetchedAt': '1700000001000',
        'metadataSources': ['openGraph', 'unknownFutureSource', 42],
      });
      expect(legacy.title, isNull);
      expect(legacy.description, isNull);
      expect(legacy.imageUrl, 'https://legacy.example.com/old.jpg');
      expect(legacy.requestUrl, 'https://legacy.example.com/page');
      expect(legacy.imageWidth, 640);
      expect(legacy.imageHeight, 481);
      expect(legacy.fetchedAt, 1700000001000);
      expect(legacy.sources, {MetadataSource.openGraph});
    });
  });
}
