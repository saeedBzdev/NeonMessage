import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/otp.dart';

/// Same cases as android/app/src/test/.../OtpExtractorTest.kt — the Kotlin
/// port behind the "Copy code" notification action must agree.
const cases = <String, String?>{
  'Your verification code is 482913': '482913',
  'کد تایید شما: ۵۸۲۱۴۷': '582147',
  'رمز یکبار مصرف: 7391 مهلت ۲ دقیقه': '7391',
  'Use 123456 as your Instagram code': '123456',
  'Hi, call me at 09121234567': null,
  'Your code: 4821. Amount 250000 Rial': '4821',
  'Payment 1,250,000 rial. Code 9934': '9934',
  'Free shipping on order 12345': null,
  'G-582913 is your Google verification code': '582913',
  'Код подтверждения: 3317': '3317',
  'Ihr Bestätigungscode lautet 662211': '662211',
  'Your OTP is 123456789': null,
  'رمز التحقق الخاص بك هو ٤٥٦٧': '4567',
  'Doğrulama kodunuz: 778899': '778899',
  'Votre code de connexion : 5521': '5521',
  'Meeting at 2030 tomorrow, see you': null,
  'Your PIN 8812 for card ending +1234': '8812',
};

void main() {
  test('extracts one-time codes like the Kotlin port', () {
    cases.forEach((body, expected) {
      expect(extractOtp(body), expected, reason: body);
    });
  });

  test('latinizes Persian and Arabic digits', () {
    expect(latinizeDigits('۱۲۳٤٥٦'), '123456');
  });

  test('empty and keyword-only messages have no code', () {
    expect(extractOtp(''), isNull);
    expect(extractOtp('Your code will arrive soon'), isNull);
  });
}
