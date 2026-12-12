package com.saeedbz.neonmessage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Same cases as test/otp_test.dart (the Dart original). */
class OtpExtractorTest {
    private val cases = linkedMapOf(
        "Your verification code is 482913" to "482913",
        "کد تایید شما: ۵۸۲۱۴۷" to "582147",
        "رمز یکبار مصرف: 7391 مهلت ۲ دقیقه" to "7391",
        "Use 123456 as your Instagram code" to "123456",
        "Hi, call me at 09121234567" to null,
        "Your code: 4821. Amount 250000 Rial" to "4821",
        "Payment 1,250,000 rial. Code 9934" to "9934",
        "Free shipping on order 12345" to null,
        "G-582913 is your Google verification code" to "582913",
        "Код подтверждения: 3317" to "3317",
        "Ihr Bestätigungscode lautet 662211" to "662211",
        "Your OTP is 123456789" to null,
        "رمز التحقق الخاص بك هو ٤٥٦٧" to "4567",
        "Doğrulama kodunuz: 778899" to "778899",
        "Votre code de connexion : 5521" to "5521",
        "Meeting at 2030 tomorrow, see you" to null,
        "Your PIN 8812 for card ending +1234" to "8812",
    )

    @Test fun matchesDartCases() {
        for ((body, expected) in cases) assertEquals(body, expected, OtpExtractor.extract(body))
    }

    @Test fun emptyAndNull() {
        assertNull(OtpExtractor.extract(null))
        assertNull(OtpExtractor.extract(""))
        assertNull(OtpExtractor.extract("Your code will arrive soon"))
    }

    @Test fun latinizesDigits() {
        assertEquals("123456", OtpExtractor.latinizeDigits("۱۲۳٤٥٦"))
    }
}
