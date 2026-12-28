import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractFirstUrl', () {
    test('returns null when there is no URL', () {
      expect(extractFirstUrl(null), isNull);
      expect(extractFirstUrl(''), isNull);
      expect(extractFirstUrl('just some text'), isNull);
      expect(extractFirstUrl('https://'), isNull);
      expect(extractFirstUrl('ftp://example.com/file'), isNull);
    });

    test('finds a URL embedded in text and trims trailing punctuation', () {
      expect(extractFirstUrl('Check this out: https://example.com/article.'), 'https://example.com/article');
      expect(extractFirstUrl('See https://example.com/a,b;c!?'), 'https://example.com/a,b;c');
    });

    test('keeps balanced brackets and drops unmatched closing ones', () {
      expect(
        extractFirstUrl('Read https://en.wikipedia.org/wiki/Example_(disambiguation).'),
        'https://en.wikipedia.org/wiki/Example_(disambiguation)',
      );
      expect(extractFirstUrl('(https://example.com/foo)'), 'https://example.com/foo');
    });

    test('normalizes www URLs to https', () {
      expect(extractFirstUrl('Visit www.example.com/path now'), 'https://www.example.com/path');
    });

    test('finds the first URL across newlines and multiple links', () {
      expect(extractFirstUrl('first\nhttps://one.example/a\nsecond https://two.example/b'), 'https://one.example/a');
    });

    test('extractUrls returns every distinct URL in order', () {
      expect(
        extractUrls('https://one.example/a and https://two.example/b and https://one.example/a'),
        ['https://one.example/a', 'https://two.example/b'],
      );
      expect(extractUrls('no links here'), isEmpty);
    });
  });

  group('isBareUrlText', () {
    test('is true for a message that is only a URL', () {
      expect(isBareUrlText('https://example.com'), isTrue);
      expect(isBareUrlText('  https://example.com/path.  '), isTrue);
      expect(isBareUrlText('(www.example.com)'), isTrue);
    });

    test('is false when the URL shares the message with other content', () {
      expect(isBareUrlText('Check https://example.com'), isFalse);
      expect(isBareUrlText('https://example.com is great'), isFalse);
      expect(isBareUrlText('https://one.example https://two.example'), isFalse);
      expect(isBareUrlText('hello'), isFalse);
      expect(isBareUrlText(null), isFalse);
    });
  });

  group('message URL getters', () {
    test('MessagePart uses the shared extractor', () {
      final part = MessagePart(text: 'Look at www.example.com/thing!', part: 0);
      expect(part.url, 'https://www.example.com/thing');
      expect(part.isBareUrl, isFalse);

      final bare = MessagePart(text: 'https://example.com', part: 0);
      expect(bare.url, 'https://example.com');
      expect(bare.isBareUrl, isTrue);
    });

    test('Message uses the shared extractor', () {
      final message = Message.fromMap({'guid': 'url-test', 'text': 'Check (https://example.com/thing).'});
      expect(message.url, 'https://example.com/thing');
      expect(message.hasTextUrl, isTrue);
      expect(message.isBareUrlMessage, isFalse);

      final bare = Message.fromMap({'guid': 'bare-url-test', 'text': 'www.example.com'});
      expect(bare.url, 'https://www.example.com');
      expect(bare.isBareUrlMessage, isTrue);
    });
  });
}
