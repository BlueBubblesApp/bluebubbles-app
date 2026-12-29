import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FTS5 query sanitization and tokenization', () {
    test('tokenizeSearchQuery splits whitespace and strips quotes and NUL bytes', () {
      expect(tokenizeSearchQuery('  hello   "world"\u0000  '), ['hello', 'world']);
      expect(tokenizeSearchQuery('   '), isEmpty);
      expect(tokenizeSearchQuery('""'), isEmpty);
    });

    test('sanitizeFts5Query wraps tokens as safe prefix matches and neutralizes FTS operators', () {
      expect(sanitizeFts5Query('hello world'), '"hello"* "world"*');
      expect(sanitizeFts5Query('NOT OR AND NEAR:title'), '"NOT"* "OR"* "AND"* "NEAR:title"*');
      expect(sanitizeFts5Query('café naïve 日本語'), '"café"* "naïve"* "日本語"*');
    });

    test('sanitizeFts5Query returns empty string for punctuation-only tokens so LIKE fallback triggers', () {
      expect(sanitizeFts5Query('???'), '');
      expect(sanitizeFts5Query('hello ???'), '');
      expect(sanitizeFts5Query('...'), '');
      expect(sanitizeFts5Query('   '), '');
    });
  });

  group('escapeSqlLike', () {
    test('escapes backslashes, percent signs, and underscores', () {
      expect(escapeSqlLike(r'100%_done\now'), r'100\%\_done\\now');
      expect(escapeSqlLike('plain'), 'plain');
      expect(escapeSqlLike(''), '');
    });
  });
}
