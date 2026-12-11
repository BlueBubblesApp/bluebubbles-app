/// Finds a one-time / verification code in a message, so a notification can offer a "Copy" button for it.
///
/// A code is a standalone run of 4–8 digits (`482913`), optionally after a letter prefix (`G-482913`), or two
/// equal groups of 3 or 4 digits split by one space or dash (`482-913`, `4829 1357`), copied without the separator.
/// Digits that belong to a bigger number are not codes: phone numbers (`555-1234`), prices (`$1234.50`),
/// times (`12:30`), dates (`12/2026`), long account numbers.
///
/// The text must also say it is a code: a word like "code", "OTP", "PIN", "passcode" or "verification" (then the
/// first candidate after that word wins, else the first candidate), or be nothing but the code (a forwarded code).
/// Without that, store numbers, years, times and street numbers in ordinary texts would all get a button.
library;

final RegExp _codePattern = RegExp(r'(?<!\d)(\d{3}[ -]\d{3}|\d{4}[ -]\d{4}|\d{4,8})(?!\d)');
final RegExp _keyword = RegExp(
  r'\b(codes?|otp|pin|passcodes?|verification|verify|log[ -]?in|sign[ -]?in|2fa|mfa|one[ -]time)\b',
  caseSensitive: false,
);

/// The code to copy from [text], digits only, or null when there isn't one.
String? extractVerificationCode(String message) {
  final String text = message.trim();
  final List<RegExpMatch> candidates = _codePattern.allMatches(text).where((m) => _standalone(text, m)).toList();
  if (candidates.isEmpty) return null;

  final RegExpMatch? keyword = _keyword.firstMatch(text);
  final RegExpMatch? chosen = keyword == null
      ? candidates.where((m) => m.start == 0 && m.end == text.length).firstOrNull
      : candidates.where((m) => m.start >= keyword.end).firstOrNull ?? candidates.first;
  return chosen?.group(0)!.replaceAll(RegExp(r'[ -]'), '');
}

/// Whether [m] stands alone rather than being part of a larger number, price, time, date, decimal or phone number.
bool _standalone(String text, RegExpMatch m) {
  final String before = m.start > 0 ? text[m.start - 1] : '';
  final String before2 = m.start > 1 ? text[m.start - 2] : '';
  final String after = m.end < text.length ? text[m.end] : '';
  final String after2 = m.end + 1 < text.length ? text[m.end + 1] : '';

  bool isDigit(String c) => c.isNotEmpty && c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;
  const String joiners = '-.,:/';

  // A joiner between this run and other digits makes it one piece of a bigger number: 555-1234, 1,234, 12:30, 3.14
  if (joiners.contains(before) && before.isNotEmpty && isDigit(before2)) return false;
  if (joiners.contains(after) && after.isNotEmpty && isDigit(after2)) return false;
  // Letters or symbols glued to it: abc1234, 1234abc, $1234, 1234%, #1234 (an order number), +1234
  if (RegExp(r'[A-Za-z0-9$€£¥#+@_%]').hasMatch(after)) return false;
  if (RegExp(r'[0-9$€£¥#+@_]').hasMatch(before)) return false;
  // A letter right before is only fine as a dash-separated prefix (G-123456), handled above by the dash
  if (RegExp(r'[A-Za-z]').hasMatch(before)) return false;
  // "(805) 555 1234"-style phone numbers: a parenthesised area code just before
  if (RegExp(r'\(\d{3}\)\s?$').hasMatch(text.substring(0, m.start))) return false;
  return true;
}
