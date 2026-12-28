import 'dart:math';

import 'package:bluebubbles/helpers/helpers.dart';

const _chars = 'AaBbCcDdEeFfGgHhIiJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz1234567890';

String randomString(int length) =>
    String.fromCharCodes(Iterable.generate(length, (_) => _chars.codeUnitAt(Random().nextInt(_chars.length))));

/// U+FFFC OBJECT REPLACEMENT CHARACTER: where an attachment (a Genmoji, say) sits in a message's text.
const String objectReplacementChar = '\uFFFC';

String sanitizeString(String? input) {
  return input?.replaceAll(objectReplacementChar, '') ?? "";
}

/// Cap on the number of code points handed to on-device ML models (ML Kit smart
/// reply / entity extraction). These native models have crashed (SIGSEGV) on raw,
/// unbounded message text in the past, so we bound length and strip constructs
/// their tokenizers weren't validated against before crossing the platform channel.
const int _mlKitMaxTextLength = 500;

/// Sanitizes text before handing it to ML Kit's native smart reply / entity
/// extraction APIs. Strips control/bidi-override characters, repairs unpaired
/// UTF-16 surrogates (which can otherwise reach the native tokenizer as invalid
/// input), and truncates to a safe length. Not intended for display text.
String sanitizeForMlKit(String input) {
  final sanitized = sanitizeString(input);
  final buffer = StringBuffer();
  final units = sanitized.codeUnits;
  int written = 0;
  for (int i = 0; i < units.length && written < _mlKitMaxTextLength; i++) {
    final unit = units[i];

    // Surrogate pair handling: keep valid pairs together, replace lone halves.
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      final next = i + 1 < units.length ? units[i + 1] : 0;
      if (next >= 0xDC00 && next <= 0xDFFF) {
        buffer.writeCharCode(unit);
        buffer.writeCharCode(next);
        i++;
      } else {
        buffer.writeCharCode(0xFFFD);
      }
      written++;
      continue;
    }
    if (unit >= 0xDC00 && unit <= 0xDFFF) {
      buffer.writeCharCode(0xFFFD);
      written++;
      continue;
    }

    // Drop control chars (except newline) and bidi-override/format chars.
    final isC0Control = unit < 0x20 && unit != 0x0A;
    final isC1Control = unit >= 0x7F && unit <= 0x9F;
    final isBidiOverride = (unit >= 0x202A && unit <= 0x202E) || (unit >= 0x2066 && unit <= 0x2069);
    final isBom = unit == 0xFEFF;
    if (isC0Control || isC1Control || isBidiOverride || isBom) {
      continue;
    }

    buffer.writeCharCode(unit);
    written++;
  }
  return buffer.toString();
}

/// Characters that are illegal in a Windows file name. `/` is illegal on POSIX
/// too, and `:` is the dangerous one: Windows silently accepts it as an NTFS
/// alternate data stream separator, so the write succeeds and the bad path only
/// blows up later (e.g. `Uri.file(path, windows: true)` throws "Illegal
/// character in path").
final RegExp _reservedFileNameChars = RegExp(r'["*/:<>?\\|]');

/// Whether [name] contains a character that can't be used in a file name.
/// Pass a single path segment (a base name), not a full path — a Windows drive
/// letter's colon would otherwise register as reserved.
bool hasReservedFileNameChars(String name) => name.contains(_reservedFileNameChars);

/// Makes [input] safe to use as a file name on every platform by replacing
/// reserved and control characters with `_`. Trailing dots and spaces are also
/// stripped — Windows silently drops them, which would desync the stored path
/// from the file actually on disk.
String sanitizeFileName(String input) {
  final replaced = input
      .replaceAll(_reservedFileNameChars, '_')
      .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '');
  return replaced.isEmpty ? '_' : replaced;
}

bool isNullOrEmptyString(String? input) {
  return sanitizeString(input).isEmpty;
}

List<RegExpMatch> parseLinks(String text) {
  return urlRegex.allMatches(text).toList();
}

/// Link-like URLs inside message text, including context around them.
///
/// Unlike [urlRegex] (which is anchored to a space or the start and parsed for
/// the old macOS URL-split workaround), this finds URLs embedded in prose and
/// is used for link previews and link opening.
final RegExp _textUrlRegex = RegExp(
  r"""(?:(?:https?://)|(?:www\.))[^\s<>"'`]+""",
  caseSensitive: false,
);

const String _urlTrailingPunctuation = '.,;:!?';

/// Script punctuation and wrapping characters that may surround a bare link.
final RegExp _bareUrlWrapper = RegExp(r'''^[\s.,;:!?()\[\]{}"'`-]*$''');

/// Drops sentence punctuation and unmatched closing brackets from the end of a
/// matched URL without eating legitimate balanced pairs such as
/// `https://en.wikipedia.org/wiki/Foo_(bar)`.
String _trimUrlTail(String raw) {
  var value = raw;
  while (value.isNotEmpty) {
    final last = value[value.length - 1];
    if (_urlTrailingPunctuation.contains(last)) {
      value = value.substring(0, value.length - 1);
      continue;
    }
    if (last == ')' || last == ']' || last == '}') {
      final open = last == ')' ? '(' : (last == ']' ? '[' : '{');
      final opens = open.allMatches(value).length;
      final closes = last.allMatches(value).length;
      if (closes > opens) {
        value = value.substring(0, value.length - 1);
        continue;
      }
    }
    break;
  }
  return value;
}

Iterable<({String url, int start, int end})> _urlMatches(String? text) sync* {
  if (text == null || text.isEmpty) return;

  for (final match in _textUrlRegex.allMatches(text)) {
    final raw = match.group(0);
    if (raw == null) continue;
    final trimmed = _trimUrlTail(raw);
    if (trimmed.isEmpty) continue;

    final candidate = trimmed.toLowerCase().startsWith('www.') ? 'https://$trimmed' : trimmed;
    final uri = Uri.tryParse(candidate);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) continue;

    yield (url: candidate, start: match.start, end: match.start + trimmed.length);
  }
}

({String url, int start, int end})? _firstUrlMatch(String? text) {
  for (final match in _urlMatches(text)) {
    return match;
  }
  return null;
}

/// The first http(s) / `www.` URL in [text], normalized to an absolute URL and
/// stripped of trailing sentence punctuation. Returns null when there is none.
String? extractFirstUrl(String? text) => _firstUrlMatch(text)?.url;

/// Every distinct normalized URL in [text], in order of appearance.
List<String> extractUrls(String? text) {
  final seen = <String>{};
  final urls = <String>[];
  for (final match in _urlMatches(text)) {
    if (seen.add(match.url)) urls.add(match.url);
  }
  return urls;
}

/// Whether the visible content of [text] is just a single URL, allowing only
/// whitespace or sentence punctuation around it. Such a message is rendered as
/// a link preview card instead of showing the raw URL text as well.
bool isBareUrlText(String? text) {
  final match = _firstUrlMatch(text);
  if (match == null) return false;
  final before = text!.substring(0, match.start);
  final after = text.substring(match.end);
  return _bareUrlWrapper.hasMatch(before) && _bareUrlWrapper.hasMatch(after);
}
