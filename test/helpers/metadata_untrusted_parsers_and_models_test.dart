import 'dart:convert';

import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/body_image_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/icon_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/json_ld_parser.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/meta_tag_index.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/metadata_document_pipeline.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/metadata_parse_context.dart';
import 'package:bluebubbles/helpers/network/metadata/parsing/microdata_parser.dart';
import 'package:bluebubbles/models/models.dart' show ServerDetails;
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:html/parser.dart' as html_parser;

MetadataParseContext _ctx(String html, {String url = 'https://example.com/news/post.html', String? requestUrl}) {
  final finalUri = Uri.parse(url);
  final reqUri = requestUrl == null ? finalUri : Uri.parse(requestUrl);
  return MetadataParseContext(document: html_parser.parse(html), requestUri: reqUri, finalUri: finalUri);
}

class _TestSettingsService extends SettingsService {
  final Rx<ServerDetails> testServerDetails = const ServerDetails.empty().obs;

  @override
  ServerDetails get serverDetails => testServerDetails.value;

  @override
  ServerDetails getServerDetails() => testServerDetails.value;
}

class _TestSubscriptionService extends SubscriptionService {
  bool pro = false;

  @override
  bool get hasPro => !debugDisabled.value && pro;
}

class _TestChatsService extends ChatsService {
  _TestChatsService(this.testChats);

  final List<Chat> testChats;

  @override
  List<Chat> get allChats => testChats;
}

const ServerDetails _v2Server = ServerDetails(
  macOSVersion: 15,
  macOSMinorVersion: 0,
  serverVersion: '2.0.0',
  serverVersionCode: 200,
  apiVersions: [1, 2],
);

const ServerDetails _v1Server = ServerDetails(
  macOSVersion: 14,
  macOSMinorVersion: 0,
  serverVersion: '1.9.7',
  serverVersionCode: 197,
  apiVersions: [1],
);

const MethodChannel _openPigeonChannel = MethodChannel('com.bluebubbles.messaging/openpigeon');
const MethodChannel _flutterToastChannel = MethodChannel('PonnamKarthik/fluttertoast');

Future<dynamic> _simulatePlatformCall(String method, [dynamic arguments]) async {
  const codec = StandardMethodCodec();
  final byteData = codec.encodeMethodCall(MethodCall(method, arguments));
  ByteData? response;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
    _openPigeonChannel.name,
    byteData,
    (ByteData? reply) => response = reply,
  );
  if (response == null) return null;
  return codec.decodeEnvelope(response!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ---------------------------------------------------------------------------
  // Untrusted HTML metadata parsers
  // ---------------------------------------------------------------------------

  group('JsonLdParser', () {
    const parser = JsonLdParser();

    test('extracts @graph nodes, merges publisher name/logo, and ranks highest-scoring page type', () {
      const html = '''
<html><head>
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "BreadcrumbList",
        "name": "Ignored Breadcrumb"
      },
      {
        "@type": "Organization",
        "name": "Acme Daily",
        "logo": {"@type": "ImageObject", "url": "/brand/logo.png"}
      },
      {
        "@type": "WebPage",
        "name": "Generic Page",
        "description": "WebPage desc"
      },
      {
        "@type": ["NewsArticle", "CreativeWork"],
        "headline": "Breaking Story",
        "description": "Lead paragraph",
        "image": {"@type": "ImageObject", "contentUrl": "../img/story.jpg"},
        "url": "/news/breaking"
      }
    ]
  }
  </script>
</head><body></body></html>
''';
      final ctx = _ctx(html);
      final raw = parser.parse(ctx);

      expect(raw.sources, {MetadataSource.jsonLd});
      expect(raw.title, 'Breaking Story');
      expect(raw.description, 'Lead paragraph');
      expect(raw.imageUrl, '../img/story.jpg');
      expect(raw.siteName, 'Acme Daily');
      expect(raw.iconUrl, '/brand/logo.png');
      expect(raw.canonicalUrl, '/news/breaking');

      // Relative URLs resolve cleanly via UrlMetadata.normalized / pipeline
      final normalized = raw.normalized(ctx.baseUri);
      expect(normalized.imageUrl, 'https://example.com/img/story.jpg');
      expect(normalized.iconUrl, 'https://example.com/brand/logo.png');
      expect(normalized.canonicalUrl, 'https://example.com/news/breaking');
    });

    test('handles top-level arrays, multiple script blocks in head/body, and recovers from malformed blocks', () {
      const html = '''
<html>
<head>
  <script type="application/javascript">var notJsonLd = true;</script>
  <script type="application/ld+json">   </script>
  <script type="application/ld+json">{ broken json !!!</script>
  <script type="application/ld+json">"just a primitive string"</script>
  <script type="application/ld+json">[{"@type": "WebSite", "alternateName": "Shop Co"}]</script>
</head>
<body>
  <script type="application/ld+json">
    {
      "@type": "Product",
      "name": {"@value": "Super Widget", "@language": "en"},
      "abstract": ["  ", "Compact gadget"],
      "image": [null, "", {"@id": "https://cdn.example.com/widget.webp"}],
      "isPartOf": [{"name": "Fallback Site"}]
    }
  </script>
</body>
</html>
''';
      final meta = parser.parse(_ctx(html));
      expect(meta.title, 'Super Widget');
      expect(meta.description, 'Compact gadget');
      expect(meta.imageUrl, 'https://cdn.example.com/widget.webp');
      expect(meta.siteName, 'Shop Co');
    });

    test('handles mainEntity flattening, numeric/named-map values, ignored types, and deep/large guards', () {
      const nestedHtml = '''
<script type="application/ld+json">
{
  "@type": "WebPage",
  "mainEntity": {
    "@type": "Article",
    "alternativeHeadline": 2026,
    "description": {"@type": "Thing", "name": "Nested name desc"},
    "thumbnail": {"url": "https://example.com/thumb.png"},
    "publisher": [{"name": "Nested Pub", "logo": "https://example.com/pub.png"}],
    "@id": "https://example.com/canonical"
  }
}
</script>
''';
      final meta = parser.parse(_ctx(nestedHtml));
      expect(meta.title, '2026');
      expect(meta.description, 'Nested name desc');
      expect(meta.imageUrl, 'https://example.com/thumb.png');
      expect(meta.siteName, 'Nested Pub');
      expect(meta.iconUrl, 'https://example.com/pub.png');
      expect(meta.canonicalUrl, 'https://example.com/canonical');

      // Deep nesting (> depth 4) never throws or recurses infinitely
      const deepHtml = '''
<script type="application/ld+json">
{"@graph": [[[[[{"@type": "Article", "headline": "Too Deep"}]]]]]}
</script>
''';
      expect(parser.parse(_ctx(deepHtml)).isEmpty, isTrue);

      // Node count cap (60) bounds pathological arrays safely
      final hugeArray = jsonEncode(List.generate(100, (i) => {'@type': 'Person', 'name': 'Item $i'}));
      final capped = parser.parse(_ctx('<script type="application/ld+json">$hugeArray</script>'));
      expect(capped.title, 'Item 0');

      // Ignored-only blocks yield UrlMetadata.empty
      const ignoredOnly = '''
<script type="application/ld+json">
[
  {"@type": "BreadcrumbList", "name": "Home"},
  {"@type": ["Article", "WPHeader"], "headline": "Header Noise"},
  {"@type": "SearchAction", "name": "Search"}
]
</script>
''';
      expect(parser.parse(_ctx(ignoredOnly)).isEmpty, isTrue);
    });
  });

  group('BodyImageParser', () {
    const parser = BodyImageParser();

    test('prefers data-src/lazy attributes over data: placeholder src and falls back to srcset', () {
      const lazyHtml = '''
<body>
  <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" data-src="/media/hero.jpg" width="600" height="400">
</body>
''';
      final lazyMeta = parser.parse(_ctx(lazyHtml));
      expect(lazyMeta.imageUrl, '/media/hero.jpg');
      expect(lazyMeta.imageWidth, 600);
      expect(lazyMeta.imageHeight, 400);
      expect(lazyMeta.normalized(_ctx(lazyHtml).baseUri).imageUrl, 'https://example.com/media/hero.jpg');

      const srcsetHtml = '''
<body>
  <img src="data:image/png;base64,AAA" srcset="images/pic-1x.jpg 1x, images/pic-2x.jpg 2x">
</body>
''';
      final srcsetMeta = parser.parse(_ctx(srcsetHtml));
      expect(srcsetMeta.imageUrl, 'images/pic-1x.jpg');
      expect(srcsetMeta.normalized(_ctx(srcsetHtml).baseUri).imageUrl, 'https://example.com/news/images/pic-1x.jpg');

      const dataSrcsetHtml = '''
<body>
  <img data-srcset="https://cdn.example.com/lazy-set.webp 800w, https://cdn.example.com/lazy-2x.webp 1600w">
</body>
''';
      expect(parser.parse(_ctx(dataSrcsetHtml)).imageUrl, 'https://cdn.example.com/lazy-set.webp');
    });

    test('picks largest valid sized image, filters tiny/chrome/tracking/landmark images, and falls back to unsized', () {
      const html = '''
<body>
  <header><img src="https://example.com/big-banner.jpg" width="1200" height="600"></header>
  <nav><img src="https://example.com/nav-img.jpg" width="800" height="600"></nav>
  <div role="complementary"><img src="https://example.com/sidebar.jpg" width="900" height="700"></div>
  <div role="banner"><div><img src="https://example.com/nested-banner.jpg" width="1000" height="500"></div></div>
  <footer><img src="https://example.com/footer.jpg" width="500" height="500"></footer>
  <main>
    <img src="https://example.com/tracking-pixel.gif" width="400" height="400">
    <img src="https://example.com/brand-logo.png" width="500" height="500">
    <img src="https://example.com/user-avatar.jpg" width="300" height="300">
    <img src="https://example.com/ads/promo.jpg" width="900" height="900">
    <img src="https://example.com/tiny.png" width="119px" height="200px">
    <img src="https://example.com/unsized-early.jpg">
    <img src="https://example.com/medium.jpg" width="300px" height="200px">
    <img src="https://example.com/largest.jpg" width="800" height="600">
  </main>
</body>
''';
      final meta = parser.parse(_ctx(html));
      expect(meta.imageUrl, 'https://example.com/largest.jpg');
      expect(meta.imageWidth, 800);
      expect(meta.imageHeight, 600);

      // When only unsized non-chrome images exist, picks the first unsized one
      const unsizedOnly = '''
<body>
  <img src="https://example.com/1x1.gif">
  <img src="https://example.com/small.png" width="48" height="48">
  <img src="https://example.com/content-first.jpg">
  <img src="https://example.com/content-second.jpg">
</body>
''';
      final unsizedMeta = parser.parse(_ctx(unsizedOnly));
      expect(unsizedMeta.imageUrl, 'https://example.com/content-first.jpg');
      expect(unsizedMeta.imageWidth, isNull);
    });

    test('caps scanning at 40 body images and returns empty when no usable images exist', () {
      final fortyChromePlusOneGood =
          '<body>${List.filled(40, '<img src="https://example.com/spacer.gif">').join()}'
          '<img src="https://example.com/photo41.jpg" width="600" height="400"></body>';
      expect(parser.parse(_ctx(fortyChromePlusOneGood)).isEmpty, isTrue);

      expect(parser.parse(_ctx('<html><body><p>No images</p></body></html>')).isEmpty, isTrue);
    });
  });

  group('IconParser', () {
    const parser = IconParser();

    test('prioritizes usable sizes and rel order, skips SVG and data URIs, and breaks ties by larger size', () {
      const html = '''
<html><head>
  <link rel="icon" type="image/svg+xml" href="/icon.svg">
  <link rel="apple-touch-icon" href="/ignored.SVG">
  <link rel="apple-touch-icon" href="data:image/png;base64,AAA">
  <link rel="apple-touch-icon" sizes="16x16" href="/too-small-touch.png">
  <link rel="apple-touch-icon" sizes="1024x1024" href="/too-large-touch.png">
  <link rel="shortcut icon" sizes="32x32" href="/shortcut-32.png">
  <link rel="icon" sizes="16x16 64x64" href="/icon-64.png">
  <link rel="apple-touch-icon-precomposed" sizes="120x120" href="/touch-pre-120.png">
  <link rel="apple-touch-icon" sizes="152x152" href="/touch-152.png">
  <link rel="apple-touch-icon" sizes="180x180" href="/touch-180.png">
</head><body></body></html>
''';
      final ctx = _ctx(html);
      final meta = parser.parse(ctx);
      expect(meta.iconUrl, '/touch-180.png');
      expect(meta.normalized(ctx.baseUri).iconUrl, 'https://example.com/touch-180.png');

      // Usable icon (32..512 or unsized/any) beats out-of-range higher-priority rel
      const sizeBeatsRel = '''
<head>
  <link rel="apple-touch-icon" sizes="16x16" href="/tiny-touch.png">
  <link rel="icon" sizes="any" href="icons/any.png">
</head>
''';
      final ctx2 = _ctx(sizeBeatsRel);
      expect(parser.parse(ctx2).iconUrl, 'icons/any.png');
      expect(parser.parse(ctx2).normalized(ctx2.baseUri).iconUrl, 'https://example.com/news/icons/any.png');
    });

    test('falls back to /favicon.ico on base origin when no valid icon link is present', () {
      const noIconHtml = '<html><head><link rel="icon" href="/only.svg"></head><body></body></html>';
      final ctx = _ctx(noIconHtml, url: 'https://sub.example.com:8443/deep/path?a=1#frag');
      expect(parser.parse(ctx).iconUrl, 'https://sub.example.com:8443/favicon.ico');

      // Respects <base href>
      const withBase = '<html><head><base href="https://cdn.example.com/app/"></head><body></body></html>';
      expect(parser.parse(_ctx(withBase)).iconUrl, 'https://cdn.example.com/favicon.ico');
    });
  });

  group('MicrodataParser, MetaTagIndex & MetadataParseContext', () {
    test('MicrodataParser extracts itemprop values across content/src/href/data-src/text and guards oversized text', () {
      final html = '''
<article itemscope itemtype="https://schema.org/Article">
  <h1 itemprop="Headline">  Microdata Title  </h1>
  <div itemprop="description">${'x' * 1001}</div>
  <meta itemprop="description" content="Real meta description">
  <img itemprop="image" data-src="/pics/cover.png">
  <span itemprop="name">Secondary title ignored</span>
</article>
''';
      const parser = MicrodataParser();
      final meta = parser.parse(_ctx(html));
      expect(meta.sources, {MetadataSource.microdata});
      expect(meta.title, 'Microdata Title');
      expect(meta.description, 'Real meta description');
      expect(meta.imageUrl, '/pics/cover.png');

      // Fallback to href and thumbnailUrl
      const linkMicrodata = '''
<div>
  <a itemprop="thumbnailUrl" href="https://example.com/thumb.jpg">Thumb</a>
  <span itemprop="name">Named Item</span>
</div>
''';
      final linkMeta = parser.parse(_ctx(linkMicrodata));
      expect(linkMeta.title, 'Named Item');
      expect(linkMeta.imageUrl, 'https://example.com/thumb.jpg');
    });

    test('MetaTagIndex indexes property/name/itemprop case-insensitively, preserves duplicates, and skips blanks', () {
      const html = '''
<head>
  <meta property="OG:Title" content="   ">
  <meta name="og:title" content="First Real Title">
  <meta property="og:image" content="https://example.com/1.png">
  <meta property="OG:IMAGE" value="https://example.com/2.png">
  <meta itemprop="og:image:width" content="1200px">
  <meta name="bad-int" content="auto">
</head>
''';
      final index = MetaTagIndex.fromDocument(html_parser.parse(html));
      expect(index.isEmpty, isFalse);
      expect(index.first('og:title'), 'First Real Title');
      expect(index.first('OG:TITLE'), 'First Real Title');
      expect(index.firstOf(['missing', 'OG:TITLE']), 'First Real Title');
      expect(index.firstOf(['missing1', 'missing2']), isNull);
      expect(index.all('og:image'), ['https://example.com/1.png', 'https://example.com/2.png']);
      expect(() => index.all('og:image').add('x'), throwsUnsupportedError);
      expect(index.firstInt('og:image:width'), 1200);
      expect(index.firstInt('bad-int'), isNull);
      expect(index.firstInt('missing'), isNull);

      expect(MetaTagIndex.empty.isEmpty, isTrue);
      expect(MetaTagIndex.empty.first('og:title'), isNull);
    });

    test('MetadataParseContext resolves valid <base href> and ignores non-http or malformed base tags', () {
      final validBase = _ctx(
        '<head><base href="https://cdn.example.com/static/"></head>',
        url: 'https://example.com/post',
      );
      expect(validBase.baseUri.toString(), 'https://cdn.example.com/static/');

      final jsBase = _ctx(
        '<head><base href="javascript:alert(1)"></head>',
        url: 'https://example.com/post',
      );
      expect(jsBase.baseUri.toString(), 'https://example.com/post');

      // End-to-end pipeline uses Microdata + BodyImage + Icon fallback when OG/Twitter/JSON-LD are absent
      const fallbackHtml = '''
<html>
<head><base href="https://cdn.example.com/site/"></head>
<body>
  <div itemscope>
    <span itemprop="headline">Only Microdata</span>
    <span itemprop="description">Microdata summary</span>
  </div>
  <img data-src="hero.jpg" width="640" height="480">
</body>
</html>
''';
      final pipelineMeta = MetadataDocumentPipeline.run(_ctx(fallbackHtml));
      expect(pipelineMeta.title, 'Only Microdata');
      expect(pipelineMeta.description, 'Microdata summary');
      expect(pipelineMeta.imageUrl, 'https://cdn.example.com/site/hero.jpg');
      expect(pipelineMeta.iconUrl, 'https://cdn.example.com/favicon.ico');
    });
  });

  // ---------------------------------------------------------------------------
  // FindMyDevice & FindMyFriend
  // ---------------------------------------------------------------------------

  group('FindMyDevice', () {
    test('fromJson parses full payload including nested Address, Location, SafeLocation, and int->double coercion', () {
      final json = <String, dynamic>{
        'deviceModel': 'iPhone16,1',
        'lowPowerMode': false,
        'passcodeLength': 6,
        'itemGroup': null,
        'id': 'dev-1',
        'batteryStatus': 'NotCharging',
        'audioChannels': ['left', 'right'],
        'lostModeCapable': true,
        'snd': null,
        'batteryLevel': 1, // int coerced to double
        'locationEnabled': true,
        'isConsideredAccessory': true,
        'address': {
          'subAdministrativeArea': 'Santa Clara',
          'label': 'Home',
          'streetAddress': '1 Apple Park Way',
          'countryCode': 'US',
          'stateCode': 'CA',
          'administrativeArea': 'California',
          'streetName': 'Apple Park Way',
          'formattedAddressLines': ['1 Apple Park Way', 'Cupertino, CA'],
          'mapItemFullAddress': '1 Apple Park Way, Cupertino, CA',
          'fullThroroughfare': '1 Apple Park Way',
          'areaOfInterest': ['Apple Park'],
          'locality': 'Cupertino',
          'country': 'United States',
        },
        'location': {
          'positionType': 'GPS',
          'verticalAccuracy': 5,
          'longitude': -122, // int coerced to double
          'floorLevel': 1,
          'isInaccurate': false,
          'isOld': false,
          'horizontalAccuracy': 10, // int coerced to double
          'latitude': 37.3349,
          'timeStamp': 1700000000000,
          'altitude': 20,
          'locationFinished': true,
        },
        'modelDisplayName': 'iPhone 15 Pro',
        'deviceColor': 'Natural Titanium',
        'activationLocked': true,
        'rm2State': 2,
        'locFoundEnabled': false,
        'nwd': false,
        'deviceStatus': '200',
        'remoteWipe': null,
        'fmlyShare': false,
        'thisDevice': true,
        'lostDevice': null,
        'lostModeEnabled': false,
        'deviceDisplayName': 'iPhone',
        'safeLocations': [
          {
            'type': 1,
            'approvalState': 2,
            'name': 'Office',
            'identifier': 'safe-1',
            'location': {
              'positionType': 'Wifi',
              'verticalAccuracy': 3,
              'longitude': -122.01,
              'floorLevel': 0,
              'isInaccurate': false,
              'isOld': false,
              'horizontalAccuracy': 15.5,
              'latitude': 37.33,
              'timeStamp': 1700000000000,
              'altitude': 12,
              'locationFinished': true,
            },
            'address': {
              'label': null,
              'mapItemFullAddress': '100 Main St',
              'formattedAddressLines': ['100 Main St'],
              'areaOfInterest': [],
            },
          },
        ],
        'name': 'Zach iPhone',
        'canWipeAfterLock': true,
        'isMac': false,
        'rawDeviceModel': 'iPhone16,1',
        'baUUID': 'BA-UUID-1',
        'trackingInfo': null,
        'features': {'SND': true, 'LST': false},
        'deviceDiscoveryId': 'disc-1',
        'prsId': 'prs-1',
        'scd': false,
        'locationCapable': true,
        'remoteLock': null,
        'wipeInProgress': false,
        'darkWake': false,
        'deviceWithYou': true,
        'maxMsgChar': 160,
        'deviceClass': 'iPhone',
        'crowdSourcedLocation': null,
        'role': {'name': 'Keys', 'emoji': '🔑'},
        'lostModeMetadata': {'ownerNumber': '+15551234567'},
      };

      final device = FindMyDevice.fromJson(json);
      expect(device.id, 'dev-1');
      expect(device.name, 'Zach iPhone');
      expect(device.batteryLevel, 1.0);
      expect(device.isConsideredAccessory, isTrue);
      expect(device.baUuid, 'BA-UUID-1');
      expect(device.features, {'SND': true, 'LST': false});
      expect(device.role, {'name': 'Keys', 'emoji': '🔑'});
      expect(device.lostModeMetadata, {'ownerNumber': '+15551234567'});

      expect(device.address?.uniqueValue, 'Home');
      expect(device.location?.longitude, -122.0);
      expect(device.location?.horizontalAccuracy, 10.0);
      expect(device.location?.latitude, 37.3349);

      expect(device.safeLocations, hasLength(1));
      final safe = device.safeLocations.single;
      expect(safe.identifier, 'safe-1');
      expect(safe.address.uniqueValue, '100 Main St');
      expect(SafeLocation.fromJson(safe.toJson()).identifier, 'safe-1');
    });

    test('handles empty JSON defaults and toJson/fromJson round-trip without safeLocations', () {
      final minimal = FindMyDevice.fromJson({});
      expect(minimal.id, isNull);
      expect(minimal.batteryLevel, isNull);
      expect(minimal.address, isNull);
      expect(minimal.location, isNull);
      expect(minimal.isConsideredAccessory, isFalse);
      expect(minimal.audioChannels, isEmpty);
      expect(minimal.safeLocations, isEmpty);

      final roundTripped = FindMyDevice.fromJson(minimal.toJson());
      expect(roundTripped.isConsideredAccessory, isFalse);
      expect(roundTripped.batteryLevel, isNull);

      // Address & Location round-trip individually with null fields
      final loc = Location.fromJson({'latitude': 40, 'longitude': -74});
      final locRt = Location.fromJson(loc.toJson());
      expect(locRt.latitude, 40.0);
      expect(locRt.longitude, -74.0);
      expect(locRt.altitude, isNull);

      final addr = Address.fromJson({'label': 'Work', 'mapItemFullAddress': '200 Park Ave'});
      final addrRt = Address.fromJson(addr.toJson());
      expect(addrRt.uniqueValue, 'Work');
      expect(addrRt.formattedAddressLines, isEmpty);
    });
  });

  group('FindMyFriend', () {
    tearDown(() {
      if (GetIt.I.isRegistered<ChatsService>()) {
        GetIt.I.unregister<ChatsService>();
      }
    });

    test('parses coordinates, LocationStatus values, timestamps, missing fields, and stableId', () {
      final live = FindMyFriend.fromJson({
        'coordinates': [37, -122.4194],
        'long_address': 'San Francisco, CA, USA',
        'short_address': 'San Francisco, CA',
        'title': 'Alice',
        'subtitle': 'Now',
        'handle': '+15551234567',
        'last_updated': 1700000000000,
        'status': 'live',
        'is_locating_in_progress': true,
      });

      expect(live.latitude, 37.0);
      expect(live.longitude, -122.4194);
      expect(live.handleAddress, '+15551234567');
      expect(live.stableId, '+15551234567');
      expect(live.status, LocationStatus.live);
      expect(live.lastUpdated, DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(live.locatingInProgress, isTrue);

      for (final status in LocationStatus.values) {
        final f = FindMyFriend.fromJson({'status': status.name});
        expect(f.status, status);
      }

      // Null coordinates, zero timestamp, unknown status, title fallback for handleAddress
      final sparse = FindMyFriend.fromJson({
        'coordinates': null,
        'title': 'bob@icloud.com',
        'last_updated': 0,
        'status': 'unknown_status',
      });
      expect(sparse.latitude, isNull);
      expect(sparse.longitude, isNull);
      expect(sparse.handleAddress, 'bob@icloud.com');
      expect(sparse.stableId, 'bob@icloud.com');
      expect(sparse.lastUpdated, isNull);
      expect(sparse.status, isNull);
      expect(sparse.locatingInProgress, isFalse);

      // toJson emits expected structure
      final serialized = live.toJson();
      expect(serialized['coordinates'], [37.0, -122.4194]);
      expect(serialized['status'], 'live');
      expect(serialized['locating_in_progress'], isTrue);
      expect(serialized['last_updated'], isA<String>());
      expect(sparse.toJson()['last_updated'], isNull);
    });

    test('resolves cached handle from ChatsService preferring iMessage uniqueAddressAndService over SMS fallback', () {
      final smsHandle = Handle(address: '+15550009999', service: 'SMS');
      final imsgHandle = Handle(address: '+15550009999', service: 'iMessage');
      final smsOnlyHandle = Handle(address: '+15558887777', service: 'SMS');

      final chatsSvc = _TestChatsService([
        Chat(guid: 'SMS;-;+15550009999', participants: [smsHandle]),
        Chat(guid: 'iMessage;-;+15550009999', participants: [imsgHandle]),
        Chat(guid: 'SMS;-;+15558887777', participants: [smsOnlyHandle]),
      ]);
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);

      // Prefers iMessage handle even though SMS chat came first
      final friendImsg = FindMyFriend.fromJson({'handle': '+15550009999'});
      expect(friendImsg.handle, same(imsgHandle));
      expect(friendImsg.stableId, '+15550009999/iMessage');

      // Falls back to plain address match when no iMessage handle exists
      final friendSms = FindMyFriend.fromJson({'handle': '+15558887777'});
      expect(friendSms.handle, same(smsOnlyHandle));
      expect(friendSms.stableId, '+15558887777/SMS');

      // Explicit handle parameter bypasses cache lookup
      final explicit = Handle(address: 'custom@icloud.com', service: 'iMessage');
      final friendExplicit = FindMyFriend.fromJson({'handle': '+15550009999'}, handle: explicit);
      expect(friendExplicit.handle, same(explicit));
    });
  });

  // ---------------------------------------------------------------------------
  // OpenPigeon
  // ---------------------------------------------------------------------------

  group('OpenPigeon', () {
    late _TestSettingsService settingsSvc;
    late _TestSubscriptionService subscriptionSvc;
    late LifecycleService lifecycleSvc;
    late EventDispatcher eventDispatcher;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      settingsSvc = _TestSettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      settingsSvc.testServerDetails.value = _v2Server;
      settingsSvc.settings.serverPrivateAPI.value = true;
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      subscriptionSvc = _TestSubscriptionService()..pro = true;
      if (GetIt.I.isRegistered<SubscriptionService>()) GetIt.I.unregister<SubscriptionService>();
      GetIt.I.registerSingleton<SubscriptionService>(subscriptionSvc);

      lifecycleSvc = LifecycleService()..isBubble = false;
      if (GetIt.I.isRegistered<LifecycleService>()) GetIt.I.unregister<LifecycleService>();
      GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc);

      eventDispatcher = EventDispatcher();
      if (GetIt.I.isRegistered<EventDispatcher>()) GetIt.I.unregister<EventDispatcher>();
      GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

      OpenPigeon.installed.value = false;
      OpenPigeon.failedViews.clear();
      setCapabilitiesForTesting(PlatformCapabilities.android());
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _openPigeonChannel,
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _flutterToastChannel,
        null,
      );
      OpenPigeon.installed.value = false;
      OpenPigeon.failedViews.clear();
      setCapabilitiesForTesting(null);
      if (GetIt.I.isRegistered<EventDispatcher>()) GetIt.I.unregister<EventDispatcher>();
      if (GetIt.I.isRegistered<LifecycleService>()) GetIt.I.unregister<LifecycleService>();
      if (GetIt.I.isRegistered<SubscriptionService>()) GetIt.I.unregister<SubscriptionService>();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
    });

    test('computes offered, supported, licensed, and canDraw across platform, server, bubble, license, and install states', () {
      expect(OpenPigeon.packageName, 'com.openbubbles.openpigeon');
      expect(OpenPigeon.balloonBundleId, contains(AppSessionTypes.gamePigeonSuffix));

      // Android + v2 + privateAPI + !bubble + Pro + !installed
      expect(OpenPigeon.licensed, isTrue);
      expect(OpenPigeon.offered, isTrue);
      expect(OpenPigeon.supported, isTrue);
      expect(OpenPigeon.canDraw, isFalse);

      // Installed enables canDraw
      OpenPigeon.installed.value = true;
      expect(OpenPigeon.canDraw, isTrue);

      // Bubble disables offered & supported, but canDraw remains true
      lifecycleSvc.isBubble = true;
      expect(OpenPigeon.offered, isFalse);
      expect(OpenPigeon.supported, isFalse);
      expect(OpenPigeon.canDraw, isTrue);
      lifecycleSvc.isBubble = false;

      // Without Pro license: offered stays true (shown locked), supported & canDraw become false
      subscriptionSvc.pro = false;
      expect(OpenPigeon.licensed, isFalse);
      expect(OpenPigeon.offered, isTrue);
      expect(OpenPigeon.supported, isFalse);
      expect(OpenPigeon.canDraw, isFalse);
      subscriptionSvc.pro = true;

      // Without Private API: offered & supported false, canDraw stays true
      settingsSvc.settings.serverPrivateAPI.value = false;
      expect(OpenPigeon.offered, isFalse);
      expect(OpenPigeon.supported, isFalse);
      expect(OpenPigeon.canDraw, isTrue);
      settingsSvc.settings.serverPrivateAPI.value = true;

      // v1 server disables everything
      settingsSvc.testServerDetails.value = _v1Server;
      expect(OpenPigeon.offered, isFalse);
      expect(OpenPigeon.supported, isFalse);
      expect(OpenPigeon.canDraw, isFalse);
      settingsSvc.testServerDetails.value = _v2Server;

      // Non-Android platform disables everything
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      expect(OpenPigeon.offered, isFalse);
      expect(OpenPigeon.supported, isFalse);
      expect(OpenPigeon.canDraw, isFalse);
    });

    test('userCount counts 2 for DMs and handles.length + 1 for group chats', () {
      final dm = Chat(guid: 'iMessage;-;+15551234567', participants: [Handle(address: '+15551234567')]);
      expect(dm.isGroup, isFalse);
      expect(OpenPigeon.userCount(dm), 2);

      final group = Chat(
        guid: 'iMessage;+;chat12345',
        participants: [
          Handle(address: '+15550001111'),
          Handle(address: '+15550002222'),
          Handle(address: '+15550003333'),
        ],
      );
      expect(group.isGroup, isTrue);
      expect(OpenPigeon.userCount(group), 4);
    });

    test('gameImage decodes valid base64 bytes and returns null for missing, empty, non-string, or invalid input', () {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final decoded = OpenPigeon.gameImage({'imageBase64': base64Encode(pngBytes)});
      expect(decoded, pngBytes);

      expect(OpenPigeon.gameImage({}), isNull);
      expect(OpenPigeon.gameImage({'imageBase64': ''}), isNull);
      expect(OpenPigeon.gameImage({'imageBase64': 12345}), isNull);
      expect(OpenPigeon.gameImage({'imageBase64': '%%%not-valid-base64%%%'}), isNull);
    });

    test('gameMessage builds Message with GamePigeon bundle id preservation, PayloadData, and empty-string normalization', () {
      final pngB64 = base64Encode([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      const customGpBundle = 'com.apple.messages.MSMessageExtensionBalloonPlugin:ABC123${AppSessionTypes.gamePigeonSuffix}';

      final msg = OpenPigeon.gameMessage({
        'balloonBundleId': customGpBundle,
        'url': 'data:game-turn',
        'session': 'sess-uuid-1',
        'ldText': '8 Ball',
        'caption': 'Your turn',
        'imageBase64': pngB64,
      });

      expect(msg.isFromMe, isTrue);
      expect(msg.handleId, 0);
      expect(msg.text, '');
      expect(msg.balloonBundleId, customGpBundle);
      expect(msg.hasAttachments, isTrue);
      expect(msg.payloadData?.type, PayloadType.app);
      final app = msg.payloadData!.appData!.single;
      expect(app.appName, 'GamePigeon');
      expect(app.url, 'data:game-turn');
      expect(app.sessionId, 'sess-uuid-1');
      expect(app.ldText, '8 Ball');
      expect(app.userInfo?.caption, 'Your turn');

      // Non-GamePigeon bundle id falls back to OpenPigeon.balloonBundleId, empty strings become null
      final fallbackMsg = OpenPigeon.gameMessage({
        'balloonBundleId': 'com.apple.messages.Polls',
        'url': 'data:new-game',
        'session': '',
        'ldText': '',
        'caption': '',
      });
      expect(fallbackMsg.balloonBundleId, OpenPigeon.balloonBundleId);
      expect(fallbackMsg.hasAttachments, isFalse);
      final fallbackApp = fallbackMsg.payloadData!.appData!.single;
      expect(fallbackApp.sessionId, isNull);
      expect(fallbackApp.ldText, isNull);
      expect(fallbackApp.userInfo?.caption, isNull);
    });

    test('payloadFor returns local Madrid map with lowercased sessionId and returns null off Android/v2', () async {
      final msg = Message(
        guid: 'gp-local-1',
        balloonBundleId: OpenPigeon.balloonBundleId,
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [
            iMessageAppData(
              appName: 'GamePigeon',
              url: 'data:board-state',
              sessionId: '12345678-ABCD-EF01-2345-6789ABCDEF01',
              ldText: 'Cup Pong',
              userInfo: UserInfo(caption: ''),
            ),
          ],
        ),
      );

      final payload = await OpenPigeon.payloadFor(msg);
      expect(payload, {
        'messageGuid': 'gp-local-1',
        'balloonBundleId': OpenPigeon.balloonBundleId,
        'url': 'data:board-state',
        'session': '12345678-abcd-ef01-2345-6789abcdef01',
        'ldText': 'Cup Pong',
        'caption': null,
      });

      // Empty url yields null even with sessionId present
      final emptyUrlMsg = Message(
        guid: 'gp-empty-url',
        balloonBundleId: OpenPigeon.balloonBundleId,
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [iMessageAppData(url: '', sessionId: 'ABC')],
        ),
      );
      expect(await OpenPigeon.payloadFor(emptyUrlMsg), isNull);

      // Off v2 returns null immediately
      settingsSvc.testServerDetails.value = _v1Server;
      expect(await OpenPigeon.payloadFor(msg), isNull);
    });

    test('refresh, open, snapshot (cache + failure retry), and sendGame validation work cleanly with mocked channel', () async {
      final calls = <MethodCall>[];
      final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
      var snapshotAttempt = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _flutterToastChannel,
        (_) async => true,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _openPigeonChannel,
        (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'installed':
              return true;
            case 'open':
              return null;
            case 'snapshot':
              snapshotAttempt++;
              if (snapshotAttempt == 1) {
                throw PlatformException(code: 'RENDER_FAIL', message: 'not ready');
              }
              return fakePng;
            default:
              return null;
          }
        },
      );

      // refresh updates installed flag on Android
      await OpenPigeon.refresh();
      expect(OpenPigeon.installed.value, isTrue);

      // open forwards payload + chatGuid + userCount
      final chat = Chat(guid: 'iMessage;-;+15551234567', participants: [Handle(address: '+15551234567')]);
      final opened = await OpenPigeon.open({'url': 'data:x', 'session': 'sess-1'}, chat);
      expect(opened, isTrue);
      final openCall = calls.lastWhere((c) => c.method == 'open');
      expect((openCall.arguments as Map)['chatGuid'], chat.guid);
      expect((openCall.arguments as Map)['userCount'], 2);

      // snapshot retries after PlatformException, then caches successful PNG bytes
      final gameMsg = Message(
        guid: 'gp-snap-unique-1',
        balloonBundleId: OpenPigeon.balloonBundleId,
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [iMessageAppData(url: 'data:snap', sessionId: 'SESS-SNAP')],
        ),
      );
      expect(await OpenPigeon.snapshot(gameMsg, chat, 260, 400), isNull);
      expect(snapshotAttempt, 1);

      final secondTry = await OpenPigeon.snapshot(gameMsg, chat, 260, 400);
      expect(secondTry, fakePng);
      expect(snapshotAttempt, 2);

      // Third call hits LRU cache without invoking platform channel again
      final cachedTry = await OpenPigeon.snapshot(gameMsg, chat, 260, 400);
      expect(cachedTry, fakePng);
      expect(snapshotAttempt, 2);

      // sendGame rejects unsupported image magic bytes without queueing
      final badImageB64 = base64Encode([0x00, 0x01, 0x02, 0x03, 0x04]);
      expect(await OpenPigeon.sendGame(chat, {'url': 'data:bad', 'imageBase64': badImageB64}), isFalse);

      // sendGame rejects when not on v2
      settingsSvc.testServerDetails.value = _v1Server;
      expect(await OpenPigeon.sendGame(chat, {'url': 'data:v1'}), isFalse);

      // Drain unawaited showToast error handlers before tearDown unregisters BaseLogger
      await Future<void>.delayed(Duration.zero);
    });

    test('init channel handler routes view-failed and onKeyboardMessage/clearKeyboardMessage safely', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _openPigeonChannel,
        (MethodCall call) async => call.method == 'installed' ? true : null,
      );
      await OpenPigeon.init();

      // view-failed adds integer view IDs and ignores non-int values
      expect(await _simulatePlatformCall('view-failed', {'id': 42}), isTrue);
      expect(await _simulatePlatformCall('view-failed', {'id': 'not-an-int'}), isTrue);
      expect(OpenPigeon.failedViews, {42});

      // Unknown method returns false
      expect(await _simulatePlatformCall('unknown-method', {}), isFalse);

      // Missing/invalid payload fields rejected
      expect(await _simulatePlatformCall('send', {'chatGuid': 'c1', 'url': ''}), isFalse);
      expect(await _simulatePlatformCall('send', {'url': 'data:ok'}), isFalse);

      // Keyboard callback matching, replacement protection, and clearing
      final receivedA = <Map<String, dynamic>>[];
      final receivedB = <Map<String, dynamic>>[];
      void cbA(Map<String, dynamic> game) => receivedA.add(game);
      void cbB(Map<String, dynamic> game) => receivedB.add(game);

      OpenPigeon.onKeyboardMessage('chat-A', cbA);

      // Mismatched chatGuid is ignored
      expect(
        await _simulatePlatformCall('send', {'chatGuid': 'chat-OTHER', 'url': 'data:1', 'fromKeyboard': true}),
        isFalse,
      );
      expect(receivedA, isEmpty);

      // Matching chatGuid delivers to callback
      expect(
        await _simulatePlatformCall('send', {'chatGuid': 'chat-A', 'url': 'data:1', 'fromKeyboard': true}),
        isTrue,
      );
      expect(receivedA, hasLength(1));
      expect(receivedA.single['url'], 'data:1');

      // Newer picker replaces callback; clearing the older callback does NOT clear the newer one
      OpenPigeon.onKeyboardMessage('chat-B', cbB);
      OpenPigeon.clearKeyboardMessage(cbA);
      expect(
        await _simulatePlatformCall('send', {'chatGuid': 'chat-B', 'url': 'data:2', 'fromKeyboard': true}),
        isTrue,
      );
      expect(receivedB, hasLength(1));

      // Clearing the active callback stops further delivery
      OpenPigeon.clearKeyboardMessage(cbB);
      expect(
        await _simulatePlatformCall('send', {'chatGuid': 'chat-B', 'url': 'data:3', 'fromKeyboard': true}),
        isFalse,
      );
      expect(receivedB, hasLength(1));
    });
  });
}
