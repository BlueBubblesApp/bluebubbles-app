import 'package:bluebubbles/helpers/types/helpers/verification_code_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('finds the code', () {
    final Map<String, String> cases = {
      '482913 is your verification code.': '482913',
      'Your Chase code is 48291375. Never share it.': '48291375',
      'G-482913 is your Google verification code.': '482913',
      'Your code: 482-913': '482913',
      'Use 4829 1357 to sign in': '48291357',
      'Your PIN is 0042': '0042',
      'Amazon OTP: 773311. Do not share.': '773311',
      '[Venmo] 123456 is your code': '123456',
      'Code 9876.': '9876',
      'Your one-time code is\n551204': '551204',
      '29897863 is your Facebook password reset code': '29897863',
      'SMS passcodes (will expire in 1 minute): 1691686': '1691686',
      'DO NOT SHARE this Banc of California code:11983. Enter it online.': '11983',
      'Omar, 8322 is your Venmo phone verification code.': '8322',
      'Searchbug code: 806086': '806086',
      '7769': '7769',
      ' 482-913 ': '482913',
    };
    cases.forEach((text, code) => test(text, () => expect(extractVerificationCode(text), code)));
  });

  test('prefers the run after a code keyword', () {
    expect(extractVerificationCode('Order 2026 update: your login code is 551204'), '551204');
  });

  test('falls back to the first candidate', () {
    expect(extractVerificationCode('Your codes are 1234 then 5678'), '1234');
  });

  group('ignores numbers that are not codes', () {
    for (final String text in [
      'Call me at 555-1234',
      'Call (805) 555-1234',
      'Call 805-555-1234',
      'Call +18055551234',
      'It was \$1234.50',
      'Up 1234%',
      'See you at 12:30',
      'Due 12/2026',
      'Card ending 1234-5678-9012-3456',
      'Account 123456789012',
      'Order #123456 shipped',
      'abc12345',
      '123',
      'ok see you soon',
      'Pi is 3.14159',
      'Paid 1,234,567',
      'Hey you available at about 1130 to chat?',
      '6231 Deerbrook Rd  Oak Park  CA 91377',
      "It's open enrollment for 2027 health insurance.",
      'Can u put wait times high at 7810 please',
      '7816, 8232, 7870',
      'It’s 7550 but 18% tip',
    ]) {
      test(text, () => expect(extractVerificationCode(text), isNull));
    }
  });
}
