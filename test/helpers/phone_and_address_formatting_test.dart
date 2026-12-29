import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/utils/string_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatPhoneNumber - local US/CA numbers', () {
    test('formats 7-digit US local numbers nationally without adding a bogus +1 prefix', () {
      expect(formatPhoneNumber('555-1234', countryCode: 'US'), '555-1234');
      expect(formatPhoneNumber('5551234', countryCode: 'US'), '555-1234');
    });

    test('formats 10-digit and 11-digit US/CA numbers consistently', () {
      expect(formatPhoneNumber('5551234567', countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber('(555) 123-4567', countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber('555.123.4567', countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber('15551234567', countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber('+15551234567', countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber('+1 (415) 555-2671', countryCode: 'US'), '+1 415-555-2671');
      expect(formatPhoneNumber('416-555-0199', countryCode: 'CA'), '+1 416-555-0199');
    });

    test('formats US toll-free numbers', () {
      expect(formatPhoneNumber('1-800-555-0199', countryCode: 'US'), '+1 800-555-0199');
      expect(formatPhoneNumber('+18885550123', countryCode: 'US'), '+1 888-555-0123');
      expect(formatPhoneNumber('877-555-0100', countryCode: 'US'), '+1 877-555-0100');
    });

    test('preserves phone extensions cleanly', () {
      expect(formatPhoneNumber('+1 555-123-4567 ext. 89', countryCode: 'US'), '+1 555-123-4567 ext. 89');
      expect(formatPhoneNumber('555-123-4567 x12', countryCode: 'US'), '+1 555-123-4567 ext. 12');
      expect(formatPhoneNumber('+15551234567;ext=100', countryCode: 'US'), '+1 555-123-4567 ext. 100');
    });

    test('handles lowercase ISO country codes without corrupting or throwing (macOS chat.db compatibility)', () {
      // Previously lowercase "us" parsed 5551234567 as Brazil (+55 51234567), and "gb"/"de" threw StateError
      expect(formatPhoneNumber('5551234567', countryCode: 'us'), '+1 555-123-4567');
      expect(formatPhoneNumber('07911 123456', countryCode: 'gb'), '+44 7911 123456');
      expect(formatPhoneNumber('030 123456', countryCode: 'de'), '+49 30 123456');
      expect(formatPhoneNumber('06 12 34 56 78', countryCode: 'fr'), '+33 6 12 34 56 78');
    });

    test('formats non-US local numbers accurately when countryCode is specified', () {
      expect(formatPhoneNumber('07911 123456', countryCode: 'GB'), '+44 7911 123456');
      expect(formatPhoneNumber('020 7946 0958', countryCode: 'GB'), '+44 20 7946 0958');
      expect(formatPhoneNumber('030 123456', countryCode: 'DE'), '+49 30 123456');
      expect(formatPhoneNumber('06 12 34 56 78', countryCode: 'FR'), '+33 6 12 34 56 78');
      expect(formatPhoneNumber('0412 345 678', countryCode: 'AU'), '+61 412 345 678');
      expect(formatPhoneNumber('090-1234-5678', countryCode: 'JP'), '+81 90-1234-5678');
      expect(formatPhoneNumber('9876543210', countryCode: 'IN'), '+91 98765 43210');
      expect(formatPhoneNumber('(11) 98765-4321', countryCode: 'BR'), '+55 11 98765-4321');
    });
  });

  group('formatPhoneNumber - international E.164 & dial-prefix numbers', () {
    test('formats E.164 numbers from diverse countries regardless of default countryCode', () {
      final cases = <String, String>{
        '+447911123456': '+44 7911 123456',
        '+442079460958': '+44 20 7946 0958',
        '+4930123456': '+49 30 123456',
        '+4915123456789': '+49 1512 3456789',
        '+33612345678': '+33 6 12 34 56 78',
        '+61412345678': '+61 412 345 678',
        '+819012345678': '+81 90-1234-5678',
        '+919876543210': '+91 98765 43210',
        '+5511987654321': '+55 11 98765-4321',
        '+525512345678': '+52 55 1234 5678',
        '+6591234567': '+65 9123 4567',
        '+972501234567': '+972 50-123-4567',
      };

      for (final entry in cases.entries) {
        expect(
          formatPhoneNumber(entry.key, countryCode: 'US'),
          entry.value,
          reason: 'Expected ${entry.key} to format as ${entry.value}',
        );
      }
    });

    test('formats 00-prefixed and 011-prefixed international dialing numbers', () {
      expect(formatPhoneNumber('00447911123456', countryCode: 'GB'), '+44 7911 123456');
      expect(formatPhoneNumber('00447911123456', countryCode: 'US'), '+44 7911 123456');
      expect(formatPhoneNumber('00 49 30 123456', countryCode: 'US'), '+49 30 123456');
      expect(formatPhoneNumber('011447911123456', countryCode: 'US'), '+44 7911 123456');
    });

    test('trims surrounding whitespace before formatting E.164 numbers', () {
      expect(formatPhoneNumber('  +447911123456  ', countryCode: 'US'), '+44 7911 123456');
    });
  });

  group('formatPhoneNumber - business, short codes, alphanumeric senders, emails & malformed inputs', () {
    test('preserves Apple Business Chat (urn:biz:*) identifiers untouched', () {
      const biz = 'urn:biz:12345678-1234-1234-1234-1234567890ab';
      expect(formatPhoneNumber(biz), biz);
      expect(formatPhoneNumber('  $biz  '), biz);
      expect(formatPhoneNumber(biz.toUpperCase()), biz.toUpperCase());
    });

    test('preserves SMS short codes without slapping a country code prefix on them', () {
      for (final code in ['22000', '729725', '888222', '40404', '32789']) {
        expect(formatPhoneNumber(code, countryCode: 'US'), code, reason: 'Short code $code must not be mangled');
        expect(formatPhoneNumber(code, countryCode: 'GB'), code, reason: 'Short code $code must not be mangled');
      }
    });

    test('preserves emergency and carrier service codes verbatim', () {
      for (final code in ['911', '311', '611']) {
        expect(formatPhoneNumber(code, countryCode: 'US'), code);
      }
      expect(formatPhoneNumber('999', countryCode: 'GB'), '999');
      expect(formatPhoneNumber('112', countryCode: 'DE'), '112');
    });

    test('preserves alphanumeric SMS sender IDs including ones containing digits', () {
      for (final sender in [
        'APPLE',
        'VERIFY',
        'FedEx',
        'AMEX',
        '360Bank',
        'AUTH24',
        'SMS1234',
        'Info247',
        'VM-HDFCBK',
        '2FA-CODE',
      ]) {
        expect(
          formatPhoneNumber(sender, countryCode: 'US'),
          sender,
          reason: 'Alphanumeric sender "$sender" must not be converted to vanity digits or stripped',
        );
      }
    });

    test('preserves email addresses including + tags, subdomains, uppercase, Unicode, and trimmed whitespace', () {
      final emails = [
        'alice@example.com',
        'alice+tag@sub.example.com',
        'ALICE@EXAMPLE.COM',
        'user@localhost',
        'josé@example.com',
      ];
      for (final email in emails) {
        expect(formatPhoneNumber(email), email);
      }
      expect(formatPhoneNumber('  alice+news@sub.domain.org  '), 'alice+news@sub.domain.org');
    });

    test('handles null, empty, whitespace, emoji, punctuation, malformed strings, and non-string items safely', () {
      expect(formatPhoneNumber(null), 'Unknown');
      expect(formatPhoneNumber(''), '');
      expect(formatPhoneNumber('   '), '');
      expect(formatPhoneNumber('---'), '---');
      expect(formatPhoneNumber('()'), '()');
      expect(formatPhoneNumber('🎉'), '🎉');
      expect(formatPhoneNumber('+1'), '+1');
      expect(formatPhoneNumber('00'), '00');
      expect(formatPhoneNumber('00123'), '00123');
      expect(formatPhoneNumber('+1 555-1234'), '+1 555-1234');
      expect(formatPhoneNumber(12345), '12345');
    });

    test('accepts Handle objects and uses handle.country with fallback when empty', () {
      expect(formatPhoneNumber(Handle(address: '07911 123456', country: 'GB')), '+44 7911 123456');
      expect(formatPhoneNumber(Handle(address: '07911 123456', country: 'gb')), '+44 7911 123456');
      expect(formatPhoneNumber(Handle(address: '5551234567', country: ''), countryCode: 'US'), '+1 555-123-4567');
      expect(formatPhoneNumber(Handle(address: '22000', country: 'US')), '22000');
      expect(formatPhoneNumber(Handle(address: 'urn:biz:abc-123')), 'urn:biz:abc-123');
    });
  });

  group('Handle.displayName, formattedAddress & async updateFormattedAddress', () {
    test('updateFormattedAddress formats local & international numbers using handle.country', () async {
      final gbHandle = Handle(address: '07911 123456', country: 'gb');
      await gbHandle.updateFormattedAddress();
      expect(gbHandle.formattedAddress, '+44 7911 123456');
      expect(gbHandle.displayName, '+44 7911 123456');

      final jpHandle = Handle(address: '090-1234-5678', country: 'JP');
      await jpHandle.updateFormattedAddress();
      expect(jpHandle.formattedAddress, '+81 90-1234-5678');

      final us7Digit = Handle(address: '555-1234', country: 'US');
      await us7Digit.updateFormattedAddress();
      expect(us7Digit.formattedAddress, '555-1234');
      expect(us7Digit.displayName, '555-1234');

      final dial00 = Handle(address: '00447911123456', country: 'US');
      await dial00.updateFormattedAddress();
      expect(dial00.formattedAddress, '+44 7911 123456');
    });

    test('updateFormattedAddress preserves short codes, emergency codes, alphanumeric senders, emails & urn:biz', () async {
      for (final addr in [
        '22000',
        '729725',
        '911',
        'APPLE',
        '360Bank',
        'AUTH24',
        'alice+tag@sub.example.com',
        'urn:biz:12345678-1234-1234-1234-1234567890ab',
      ]) {
        final h = Handle(address: addr, country: 'US');
        await h.updateFormattedAddress();
        expect(h.formattedAddress, addr);
      }

      // Business chat still displays "Business" with null initials even after formattedAddress is populated
      final biz = Handle(address: 'urn:biz:12345678-1234-1234-1234-1234567890ab');
      await biz.updateFormattedAddress();
      expect(biz.displayName, 'Business');
      expect(biz.reactionDisplayName, 'Business');
      expect(biz.initials, isNull);
    });

    test('updateFormattedAddress is a no-op when formattedAddress is already populated', () async {
      final h = Handle(address: '+15551234567', formattedAddress: '(555) 123-4567');
      await h.updateFormattedAddress();
      expect(h.formattedAddress, '(555) 123-4567');
    });

    test('on-demand Handle.displayName formats when formattedAddress is null and trims emails', () {
      expect(Handle(address: '+447911123456').displayName, '+44 7911 123456');
      expect(Handle(address: '030 123456', country: 'de').displayName, '+49 30 123456');
      expect(Handle(address: '22000', country: 'US').displayName, '22000');
      expect(Handle(address: 'FedEx', country: 'US').displayName, 'FedEx');
      expect(Handle(address: '  alice@example.com  ').displayName, 'alice@example.com');
    });
  });

  group('cleansePhoneNumber & contact helper utilities', () {
    test('cleansePhoneNumber strips formatting while retaining digits and plus signs', () {
      expect(cleansePhoneNumber('+1 (415) 555-2671'), '+14155552671');
      expect(cleansePhoneNumber('555.123.4567'), '5551234567');
      expect(cleansePhoneNumber('  +44 20 7946 0958  '), '+442079460958');
      expect(cleansePhoneNumber('APPLE'), '');
      expect(cleansePhoneNumber(''), '');
    });

    test('getUniqueNumbers deduplicates by numeric digits while keeping first formatting', () {
      expect(
        getUniqueNumbers(['+1 (415) 555-2671', '14155552671', '1-415-555-2671', '415-555-0000']),
        ['+1 (415) 555-2671', '415-555-0000'],
      );
    });

    test('getUniqueEmails deduplicates case-insensitively and ignores outer whitespace', () {
      expect(
        getUniqueEmails(['Alice@Example.com', '  alice@example.com ', 'ALICE@EXAMPLE.COM', 'bob@example.com']),
        ['Alice@Example.com', 'bob@example.com'],
      );
    });

    test('getDisplayName falls back across null, empty, and whitespace-only displayName', () {
      expect(getDisplayName('Custom Name', 'Jane', 'Doe'), 'Custom Name');
      expect(getDisplayName('', 'Jane', 'Doe'), 'Jane Doe');
      expect(getDisplayName('   ', 'Jane', 'Doe'), 'Jane Doe');
      expect(getDisplayName(null, 'Jane', null), 'Jane');
      expect(getDisplayName(null, null, 'Doe'), 'Doe');
      expect(getDisplayName(null, '  Jane ', ' Doe  '), 'Jane Doe');
      expect(getDisplayName(null, null, null), '');
    });
  });
}
