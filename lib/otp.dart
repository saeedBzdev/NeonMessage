/// One-time-code extraction, shared rules with the Kotlin port
/// (android/.../OtpExtractor.kt, used by the "Copy code" notification
/// action). Keep both in sync; both have unit tests with the same cases.
///
/// Rules (same spirit as the app's OTP filter + SmartText highlighting):
///  * the message must mention a code (keyword list below, any language
///    the app ships, case-insensitive);
///  * a code is a run of 4–8 digits (Latin, Persian or Arabic-Indic),
///    not glued to other digits, letters or a leading `+`, and not an
///    amount (followed by a currency word);
///  * when several runs qualify, the one closest to a keyword wins.
library;

const List<String> otpKeywords = [
  'code', 'otp', 'passcode', 'password', 'pin', 'verification', 'verify',
  'رمز', 'کد', 'كد', 'كود', 'رمز التحقق', 'تایید', 'تأیید',
  'kod', 'şifre', 'sifre', 'код', 'пароль', 'kennwort', 'bestätigung',
  'mot de passe', 'کۆد', 'وشەی',
];

const List<String> _currencyWords = [
  'ریال', 'تومان', 'rial', 'toman', 'usd', 'eur', r'$', '€', '%', 'ر.س',
  'درهم', 'دينار', 'lira', 'tl', '₺', 'руб', '₽',
];

String latinizeDigits(String v) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final out = StringBuffer();
  for (final r in v.runes) {
    final ch = String.fromCharCode(r);
    final i = fa.indexOf(ch);
    final j = ar.indexOf(ch);
    out.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return out.toString();
}

final RegExp _letter = RegExp(r'\p{L}', unicode: true);

bool _isLetterOrDigit(String ch) =>
    RegExp(r'[0-9A-Za-z\u00C0-\u024F\u0400-\u04FF]').hasMatch(ch);

/// The one-time code in [body], Latin digits, or null when none.
String? extractOtp(String body) {
  if (body.isEmpty) return null;
  final text = latinizeDigits(body);
  // Per code unit so indices in [lower] match [text] ('İ' would grow).
  final lower = text.split('').map((c) {
    final l = c.toLowerCase();
    return l.length == 1 ? l : c;
  }).join();
  final keywordPos = <int>[];
  for (final k in otpKeywords) {
    var from = 0;
    while (true) {
      final i = lower.indexOf(k, from);
      if (i < 0) break;
      // Word start only: "pin" must not match inside "shipping".
      if (i == 0 || !_letter.hasMatch(lower[i - 1])) keywordPos.add(i);
      from = i + k.length;
    }
  }
  if (keywordPos.isEmpty) return null;
  String? best;
  var bestDist = 1 << 30;
  for (final m in RegExp(r'\d{4,8}').allMatches(text)) {
    final before = m.start > 0 ? text[m.start - 1] : '';
    final after = m.end < text.length ? text[m.end] : '';
    if (before.isNotEmpty && (_isLetterOrDigit(before) || before == '+')) {
      continue;
    }
    if (after.isNotEmpty && _isLetterOrDigit(after)) continue;
    // Thousands separators / decimals: 1,250,000 or 12.5000 are amounts.
    if ((before == ',' || before == '.' || before == '/') &&
        m.start > 1 &&
        RegExp(r'\d').hasMatch(text[m.start - 2])) {
      continue;
    }
    if ((after == ',' || after == '.' || after == '/') &&
        m.end + 1 < text.length &&
        RegExp(r'\d').hasMatch(text[m.end + 1])) {
      continue;
    }
    final tail = lower
        .substring(m.end, (m.end + 8).clamp(0, lower.length))
        .trimLeft();
    if (_currencyWords.any(tail.startsWith)) continue;
    var dist = 1 << 30;
    for (final k in keywordPos) {
      final d = (k - m.start).abs();
      if (d < dist) dist = d;
    }
    if (dist < bestDist) {
      bestDist = dist;
      best = m.group(0);
    }
  }
  return best;
}
