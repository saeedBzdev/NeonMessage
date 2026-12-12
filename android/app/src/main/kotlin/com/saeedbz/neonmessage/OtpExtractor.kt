package com.saeedbz.neonmessage

/**
 * One-time-code extraction for the "Copy code" notification action.
 * Kotlin port of lib/otp.dart (same keyword list, same rules, same unit
 * test cases in OtpExtractorTest / test/otp_test.dart). Keep both in sync.
 *
 *  - the message must mention a code (keyword at a word start);
 *  - a code is a run of 4–8 digits (Latin, Persian or Arabic-Indic), not
 *    glued to letters/digits or a leading '+', not an amount;
 *  - the run closest to a keyword wins.
 */
object OtpExtractor {
    val KEYWORDS = listOf(
        "code", "otp", "passcode", "password", "pin", "verification", "verify",
        "رمز", "کد", "كد", "كود", "رمز التحقق", "تایید", "تأیید",
        "kod", "şifre", "sifre", "код", "пароль", "kennwort", "bestätigung",
        "mot de passe", "کۆد", "وشەی"
    )

    private val CURRENCY = listOf(
        "ریال", "تومان", "rial", "toman", "usd", "eur", "$", "€", "%", "ر.س",
        "درهم", "دينار", "lira", "tl", "₺", "руб", "₽"
    )

    private val RUN = Regex("\\d{4,8}")
    private val LATIN_ALNUM = Regex("[0-9A-Za-z\\u00C0-\\u024F\\u0400-\\u04FF]")

    fun latinizeDigits(v: String): String {
        val sb = StringBuilder(v.length)
        for (ch in v) {
            sb.append(
                when (ch) {
                    in '۰'..'۹' -> '0' + (ch - '۰')
                    in '٠'..'٩' -> '0' + (ch - '٠')
                    else -> ch
                }
            )
        }
        return sb.toString()
    }

    private fun isAlnum(c: Char?) = c != null && LATIN_ALNUM.matches(c.toString())
    private fun isDigit(c: Char?) = c != null && c in '0'..'9'

    fun extract(body: String?): String? {
        if (body.isNullOrEmpty()) return null
        val text = latinizeDigits(body)
        // Char by char so indices match [text] ("İ".lowercase() grows).
        val lower = String(CharArray(text.length) { text[it].lowercaseChar() })
        val keywordPos = ArrayList<Int>()
        for (k in KEYWORDS) {
            var from = 0
            while (true) {
                val i = lower.indexOf(k, from)
                if (i < 0) break
                if (i == 0 || !Character.isLetter(lower[i - 1])) keywordPos.add(i)
                from = i + k.length
            }
        }
        if (keywordPos.isEmpty()) return null
        var best: String? = null
        var bestDist = Int.MAX_VALUE
        for (m in RUN.findAll(text)) {
            val start = m.range.first
            val end = m.range.last + 1
            val before = if (start > 0) text[start - 1] else null
            val after = if (end < text.length) text[end] else null
            // \d in Kotlin regex is ASCII here; guard against longer runs.
            if (isDigit(before) || isDigit(after)) continue
            if (before == '+' || isAlnum(before)) continue
            if (isAlnum(after)) continue
            if ((before == ',' || before == '.' || before == '/') && start > 1 &&
                isDigit(text[start - 2])) continue
            if ((after == ',' || after == '.' || after == '/') && end + 1 < text.length &&
                isDigit(text[end + 1])) continue
            val tail = lower.substring(end, minOf(end + 8, lower.length)).trimStart()
            if (CURRENCY.any { tail.startsWith(it) }) continue
            var dist = Int.MAX_VALUE
            for (k in keywordPos) dist = minOf(dist, kotlin.math.abs(k - start))
            if (dist < bestDist) {
                bestDist = dist
                best = m.value
            }
        }
        return best
    }
}
