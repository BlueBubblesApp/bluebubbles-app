import 'package:bluebubbles/helpers/types/extensions/collection_extensions.dart';
import 'package:bluebubbles/helpers/types/helpers/string_helpers.dart';
import 'package:bluebubbles/utils/string_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StringHelpers', () {
    test('sanitizeString strips U+FFFC object replacement characters and handles null', () {
      expect(sanitizeString(null), '');
      expect(sanitizeString('hello${objectReplacementChar}world'), 'helloworld');
      expect(isNullOrEmptyString(null), isTrue);
      expect(isNullOrEmptyString(objectReplacementChar), isTrue);
      expect(isNullOrEmptyString('a'), isFalse);
    });

    test('randomString produces alphanumeric strings of exact requested length', () {
      final s = randomString(24);
      expect(s.length, 24);
      expect(RegExp(r'^[A-Za-z0-9]{24}$').hasMatch(s), isTrue);
      expect(randomString(0), '');
    });

    test('sanitizeFileName and hasReservedFileNameChars handle cross-platform illegal chars', () {
      expect(hasReservedFileNameChars('photo.jpg'), isFalse);
      expect(hasReservedFileNameChars('bad:name.jpg'), isTrue);
      expect(hasReservedFileNameChars('a/b\\c*d?e"f<g>h|i'), isTrue);

      expect(sanitizeFileName('normal_file-1.png'), 'normal_file-1.png');
      expect(sanitizeFileName('a:b/c\\d*e?f"g<h>i|j'), 'a_b_c_d_e_f_g_h_i_j');
      expect(sanitizeFileName('trailing...   '), 'trailing');
      expect(sanitizeFileName('...'), '_');
      expect(sanitizeFileName('line\x00break\x1F'), 'line_break_');
    });

    test('sanitizeForMlKit preserves valid surrogate pairs, repairs lone surrogates, drops bidi/control, and bounds length', () {
      // Valid emoji (surrogate pair) + newline preserved; C0 control, bidi override, BOM dropped
      final input = 'Hi\n\u{1F600}\x00\u202E\uFEFFworld';
      expect(sanitizeForMlKit(input), 'Hi\n\u{1F600}world');

      // Lone high surrogate and lone low surrogate replaced with U+FFFD
      final loneHigh = String.fromCharCodes([0xD83D, 0x0041]);
      expect(sanitizeForMlKit(loneHigh), '\uFFFDA');
      final loneLow = String.fromCharCodes([0xDC00, 0x0042]);
      expect(sanitizeForMlKit(loneLow), '\uFFFDB');

      // Bounded to 500 code points
      final longInput = 'a' * 750;
      expect(sanitizeForMlKit(longInput).length, 500);
    });

    test('parseLinks extracts URLs from message text', () {
      final matches = parseLinks('Check https://bluebubbles.app and http://example.com/test?a=1!');
      expect(matches.length, 2);
      expect(matches[0].group(0), contains('https://bluebubbles.app'));
      expect(matches[1].group(0), contains('http://example.com/test?a=1'));
    });
  });

  group('StringUtils', () {
    test('cleansePhoneNumber keeps only digits and plus signs', () {
      expect(cleansePhoneNumber('+1 (555) 123-4567'), '+15551234567');
      expect(cleansePhoneNumber('555.867.5309 ext 4'), '55586753094');
      expect(cleansePhoneNumber('abc'), '');
    });
  });

  group('ListChunkExtension', () {
    test('chunked splits lists cleanly into bounded chunks and validates positive size', () {
      expect(<int>[].chunked(3).toList(), isEmpty);
      expect([1, 2, 3, 4, 5].chunked(2).toList(), [
        [1, 2],
        [3, 4],
        [5],
      ]);
      expect([1, 2, 3].chunked(10).toList(), [
        [1, 2, 3],
      ]);
      expect(() => [1, 2].chunked(0).toList(), throwsRangeError);
      expect(() => [1, 2].chunked(-1).toList(), throwsRangeError);
    });
  });
}
