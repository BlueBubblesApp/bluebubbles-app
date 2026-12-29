import 'package:bluebubbles/helpers/network/metadata/models/metadata_fetch_result.dart';
import 'package:bluebubbles/helpers/network/metadata/network/url_safety_guard.dart';
import 'package:bluebubbles/helpers/network/metadata/util/metadata_text.dart';
import 'package:bluebubbles/helpers/network/metadata/util/metadata_urls.dart';
import 'package:bluebubbles/helpers/network/metadata/util/site_display_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UrlSafetyGuard (SSRF protection)', () {
    test('allows public http/https URLs and rejects disallowed schemes', () {
      expect(UrlSafetyGuard.check(Uri.parse('https://example.com/article')), isNull);
      expect(UrlSafetyGuard.check(Uri.parse('http://8.8.8.8/test')), isNull);
      expect(UrlSafetyGuard.check(Uri.parse('file:///etc/passwd')), MetadataFetchStatus.unsupportedScheme);
      expect(UrlSafetyGuard.check(Uri.parse('javascript:alert(1)')), MetadataFetchStatus.unsupportedScheme);
      expect(UrlSafetyGuard.check(Uri.parse('mailto:user@example.com')), MetadataFetchStatus.unsupportedScheme);
    });

    test('blocks localhost, private suffixes, single-label LAN hosts, and RFC1918/link-local/CGNAT IPv4', () {
      for (final raw in [
        'http://localhost/admin',
        'http://sub.localhost/admin',
        'http://printer.local/',
        'http://intranet.internal/',
        'http://router/',
        'http://127.0.0.1/',
        'http://10.0.0.1/',
        'http://172.16.0.1/',
        'http://192.168.1.1/reboot',
        'http://169.254.169.254/latest/meta-data/', // Cloud metadata
        'http://100.64.0.1/', // CGNAT
        'http://0.0.0.0/',
      ]) {
        expect(UrlSafetyGuard.check(Uri.parse(raw)), MetadataFetchStatus.blockedHost, reason: raw);
      }
    });

    test('blocks obfuscated inet_aton IPv4 literals (short, octal, hex, packed decimal) and private IPv6', () {
      for (final raw in [
        'http://127.1/',
        'http://0177.0.0.1/',
        'http://0x7f.0.0.1/',
        'http://2130706433/', // 127.0.0.1 packed
        'http://[::1]/',
        'http://[fc00::1]/',
        'http://[fe80::1]/',
        'http://[::ffff:192.168.1.1]/',
      ]) {
        expect(UrlSafetyGuard.check(Uri.parse(raw)), MetadataFetchStatus.blockedHost, reason: raw);
      }

      expect(UrlSafetyGuard.parseLooseIpv4('127.1'), 0x7F000001);
      expect(UrlSafetyGuard.parseLooseIpv4('0177.0.0.1'), 0x7F000001);
      expect(UrlSafetyGuard.parseLooseIpv4('0x7f.0.0.1'), 0x7F000001);
      expect(UrlSafetyGuard.isPrivateV4Word(0x7F000001), isTrue);
      expect(UrlSafetyGuard.isPrivateV4Word(0x08080808), isFalse);
    });
  });

  group('MetadataUrls', () {
    test('parse preserves explicit schemes and defaults bare hosts to https', () {
      expect(MetadataUrls.parse('example.com/a')?.toString(), 'https://example.com/a');
      expect(MetadataUrls.parse('//cdn.example.com/img.png')?.toString(), 'https://cdn.example.com/img.png');
      expect(MetadataUrls.parse('mailto:a@b.com')?.scheme, 'mailto');
      expect(MetadataUrls.parse('   '), isNull);
    });

    test('resolve resolves relative paths safely and rejects non-http schemes and oversized URLs', () {
      final base = Uri.parse('https://example.com/news/2025/post.html');
      expect(MetadataUrls.resolve(base, '/img/hero.png')?.toString(), 'https://example.com/img/hero.png');
      expect(MetadataUrls.resolve(base, '../thumb.jpg')?.toString(), 'https://example.com/news/thumb.jpg');
      expect(MetadataUrls.resolve(base, 'javascript:void(0)'), isNull);
      expect(MetadataUrls.resolve(base, 'data:image/png;base64,AAA'), isNull);
      expect(MetadataUrls.resolveToString(base, '/${'a' * 2100}'), isNull);
    });

    test('stripTrackingParams removes utm/fbclid/fragments and cacheKey canonicalizes order and default ports', () {
      final uri = Uri.parse('https://Example.COM:443/path?utm_source=x&b=2&fbclid=abc&a=1#section');
      final stripped = MetadataUrls.stripTrackingParams(uri);
      expect(stripped.queryParameters, {'b': '2', 'a': '1'});
      expect(stripped.fragment, isEmpty);

      final k1 = MetadataUrls.cacheKey(Uri.parse('HTTPS://EXAMPLE.COM:443/path?b=2&a=1#frag'));
      final k2 = MetadataUrls.cacheKey(Uri.parse('https://example.com/path?a=1&b=2'));
      expect(k1, k2);
      expect(k1, 'https://example.com/path?a=1&b=2');
      expect(MetadataUrls.displayHost(Uri.parse('https://www.github.com/org')), 'github.com');
    });
  });

  group('MetadataText & SiteDisplayNames', () {
    test('MetadataText.clean unescapes double-encoded entities, rejects placeholders, and clamps on word boundaries', () {
      expect(MetadataText.clean('  Tom &amp; Jerry &#x2014; Classic  '), 'Tom & Jerry \u2014 Classic');
      expect(MetadataText.clean('null'), isNull);
      expect(MetadataText.clean('undefined'), isNull);
      expect(MetadataText.clean('{{title}}'), isNull);

      final longText = List.generate(30, (i) => 'word$i').join(' ');
      final clamped = MetadataText.clean(longText, maxLength: 40);
      expect(clamped, isNotNull);
      expect(clamped!.endsWith('\u2026'), isTrue);
      expect(clamped.length, lessThanOrEqualTo(41));

      expect(MetadataText.stripSiteSuffix('Great Post - GitHub', 'GitHub'), 'Great Post');
      expect(MetadataText.stripSiteSuffix('Great Post | YouTube', 'YouTube'), 'Great Post');
      expect(MetadataText.stripSiteSuffix('A - B', 'Other'), 'A - B');
    });

    test('SiteDisplayNames resolves exact/subdomain matches and resists phishing lookalikes', () {
      expect(SiteDisplayNames.forUrl('https://music.apple.com/us/album/123'), 'Apple Music');
      expect(SiteDisplayNames.forUrl('https://m.youtube.com/watch?v=abc'), 'YouTube');
      expect(SiteDisplayNames.forUrl('https://www.github.com/BlueBubblesApp'), 'GitHub');
      // Phishing lookalikes must NOT match Apple
      expect(SiteDisplayNames.resolve('evil-apple.com'), isNull);
      expect(SiteDisplayNames.resolve('apple.com.evil.com'), isNull);
      expect(SiteDisplayNames.forHost('apple.com.evil.com'), 'apple.com.evil.com');
    });
  });
}
