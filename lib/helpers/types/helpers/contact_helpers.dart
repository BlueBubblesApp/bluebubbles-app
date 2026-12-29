import 'package:bluebubbles/database/models.dart';
import 'package:dlibphonenumber/dlibphonenumber.dart';
import 'package:get/get.dart';

final RegExp _unicodeLetter = RegExp(r'\p{L}', unicode: true);
final RegExp _extensionSuffix = RegExp(r'(?:;ext=|\s*(?:ext\.?|extension|x)\s*)\d+$', caseSensitive: false);

String formatPhoneNumber(dynamic item, {String? countryCode}) {
  String cc = (countryCode != null && countryCode.trim().isNotEmpty)
      ? countryCode.trim().toUpperCase()
      : (Get.deviceLocale?.countryCode?.trim().toUpperCase() ?? "US");
  if (cc.isEmpty) cc = "US";
  String? address;

  // Set the address/country accordingly
  if (item is String?) {
    address = item;
  } else if (item is Handle?) {
    address = item?.address;
    final handleCountry = item?.country?.trim();
    if (handleCountry != null && handleCountry.isNotEmpty) {
      cc = handleCountry.toUpperCase();
    }
  } else {
    return item.toString();
  }

  if (address == null) return "Unknown";
  final trimmed = address.trim();

  // If we don't have a valid address, or it's an email or business chat, return it untouched
  if (trimmed.isEmpty || trimmed.contains('@') || trimmed.toLowerCase().contains("urn:biz")) {
    return trimmed;
  }

  // Alphanumeric SMS sender IDs (e.g. APPLE, VERIFY, FedEx, 360Bank, AUTH24) must not be
  // converted into vanity keypad digits or stripped down to trailing numbers.
  if (_unicodeLetter.hasMatch(trimmed.replaceFirst(_extensionSuffix, ''))) {
    return trimmed;
  }

  final util = PhoneNumberUtil.instance;

  String? tryFormat(String input, String? defaultRegion, {required bool allowLocalOnly}) {
    try {
      final parsed = util.parse(input, defaultRegion);
      final reason = util.isPossibleNumberWithReason(parsed);
      if (reason == ValidationResult.isPossible) {
        return util.format(parsed, PhoneNumberFormat.international);
      }
      if (allowLocalOnly && reason == ValidationResult.isPossibleLocalOnly) {
        return util.format(parsed, PhoneNumberFormat.national);
      }
    } catch (_) {}
    return null;
  }

  final hasPlus = trimmed.startsWith("+");
  final direct = tryFormat(trimmed, hasPlus ? null : cc, allowLocalOnly: !hasPlus);
  if (direct != null) return direct;

  // Support 00-prefixed international dialing (e.g. 00447911123456) even when the
  // device/handle region uses a different IDD prefix (such as US 011).
  if (trimmed.startsWith("00")) {
    final intl = tryFormat("+${trimmed.substring(2).trimLeft()}", null, allowLocalOnly: false);
    if (intl != null) return intl;
  }

  return trimmed;
}

List<String> getUniqueNumbers(Iterable<String> numbers) {
  List<String> phones = [];
  for (String phone in numbers) {
    bool exists = false;
    for (String current in phones) {
      if (phone.numericOnly() == current.numericOnly()) {
        exists = true;
        break;
      }
    }

    if (!exists) {
      phones.add(phone);
    }
  }

  return phones;
}

List<String> getUniqueEmails(Iterable<String> list) {
  List<String> emails = [];
  for (String email in list) {
    final normalized = email.trim().toLowerCase();
    bool exists = false;
    for (String current in emails) {
      if (normalized == current.trim().toLowerCase()) {
        exists = true;
        break;
      }
    }

    if (!exists) {
      emails.add(email);
    }
  }

  return emails;
}

String getDisplayName(String? displayName, String? firstName, String? lastName) {
  final trimmedDisplay = displayName?.trim();
  if (trimmedDisplay != null && trimmedDisplay.isNotEmpty) return trimmedDisplay;
  return [firstName?.trim(), lastName?.trim()].where((e) => e != null && e.isNotEmpty).join(" ");
}

/// The fewest digits a number may have left once a guessed country code is dropped from it. Carrier short codes have
/// 3–6 digits, and without this floor two unrelated ones match whenever their last digits agree once 1–3 "country code"
/// digits are stripped from both sides (32789 and 73889 both become "89").
const int minPhoneNumberDigitsWithoutCountryCode = 7;

/// The same for a number with a leading "+", which short codes don't normally have. Some countries have 6-digit
/// national numbers (e.g. Greenland and the Faroe Islands). The few places with even shorter ones are left out.
const int minInternationalNumberDigitsWithoutCountryCode = 6;

/// Normalized forms of [phone] that the contact sync treats as the same number, so a contact saved as "1234567890"
/// matches a handle "+11234567890" and the other way round, for any country code length (1–3 digits).
///
/// Two numbers are the same when their variant sets share an element. Variants without a country code are only made
/// when at least [minPhoneNumberDigitsWithoutCountryCode] digits remain
/// ([minInternationalNumberDigitsWithoutCountryCode] with a leading "+"), so two short codes only match when they're
/// the same (with or without a leading "+").
Set<String> phoneNumberVariants(String phone) {
  final variants = <String>{};
  final normalized = ContactV2.normalizePhoneNumber(phone);
  if (normalized.isEmpty) return variants;

  // Always include the base normalized version, and the same digits with and without a leading +
  variants.add(normalized);
  final isInternational = normalized.startsWith('+');
  final digits = isInternational ? normalized.substring(1) : normalized;
  variants.add(digits);
  variants.add('+$digits');

  // Try removing 1-3 leading digits as a possible country code (e.g. +1, +44, +852)
  final minDigits =
      isInternational ? minInternationalNumberDigitsWithoutCountryCode : minPhoneNumberDigitsWithoutCountryCode;
  for (int i = 1; i <= 3; i++) {
    final withoutCountryCode = digits.length > i ? digits.substring(i) : '';
    if (withoutCountryCode.length < minDigits) break;
    variants.add(withoutCountryCode);
  }

  return variants;
}
