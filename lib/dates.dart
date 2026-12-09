/// Date conversion & formatting for Neon Message.
///
/// Three calendars, selected by a string kind so settings can store it
/// directly: 'solar' (Jalali / شمسی), 'lunar' (Hijri / قمری) and
/// 'gregorian' (میلادی). Anything else is treated as 'gregorian'.
///
/// Jalali uses the standard jalaali algorithm (33-year-cycle breaks table,
/// as in jalaali-js). Verified against known dates:
///   2024-03-20 -> 1403-01-01 (1 Farvardin 1403)
///   2026-12-09 -> 1405-09-18 (18 Azar 1405)
///   2025-03-21 -> 1404-01-01
///
/// Hijri uses the arithmetic ("Kuwaiti") algorithm. It is APPROXIMATE:
/// sighting-based / official calendars (e.g. Umm al-Qura) can differ by
/// ±1 day. Spot check: 2024-03-11 -> 1445-09-01 (1 Ramadan 1445).

enum DateFormatKind { solar, lunar, gregorian }

/// A year/month/day triple in some calendar.
class Ymd {
  final int year;
  final int month;
  final int day;
  const Ymd(this.year, this.month, this.day);
  @override
  String toString() => '$year/$month/$day';
}

// ---------------------------------------------------------------------------
// Digit localization
// ---------------------------------------------------------------------------

const _faDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
const _arDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

/// Replaces ASCII digits with localized digits for fa/ur/ps/ku (Persian
/// digits) and ar (Arabic-Indic digits). Other languages are unchanged.
String localizeDigits(String input, String langCode) {
  final List<String>? digits = switch (langCode) {
    'fa' || 'ur' || 'ps' || 'ku' => _faDigits,
    'ar' => _arDigits,
    _ => null,
  };
  if (digits == null) return input;
  final buf = StringBuffer();
  for (final unit in input.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) {
      buf.write(digits[unit - 0x30]);
    } else {
      buf.writeCharCode(unit);
    }
  }
  return buf.toString();
}

// ---------------------------------------------------------------------------
// Jalali (solar) conversion — jalaali algorithm
// ---------------------------------------------------------------------------

/// Truncating division (matches jalaali-js `div`).
int _div(int a, int b) => a ~/ b;

/// Remainder matching truncating division (Dart's % alone differs for
/// negative operands, which occur in the breaks-table arithmetic).
int _mod(int a, int b) => a - _div(a, b) * b;

class _JalCal {
  final int leap; // 0 = leap year, 1..4 = years since last leap
  final int gy; // Gregorian year of Farvardin 1
  final int march; // March day of Farvardin 1
  const _JalCal(this.leap, this.gy, this.march);
}

_JalCal _jalCal(int jy) {
  const breaks = [
    -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060,
    2097, 2192, 2262, 2324, 2394, 2456, 3178
  ];
  final gy = jy + 621;
  var leapJ = -14;
  var jp = breaks[0];
  var jump = 0;
  for (var i = 1; i < breaks.length; i++) {
    final jm = breaks[i];
    jump = jm - jp;
    if (jy < jm) break;
    leapJ += _div(jump, 33) * 8 + _div(_mod(jump, 33), 4);
    jp = jm;
  }
  var n = jy - jp;
  leapJ += _div(n, 33) * 8 + _div(_mod(n, 33) + 3, 4);
  if (_mod(jump, 33) == 4 && jump - n == 4) leapJ += 1;
  final leapG = _div(gy, 4) - _div((_div(gy, 100) + 1) * 3, 4) - 150;
  final march = 20 + leapJ - leapG;
  if (jump - n < 6) n = n - jump + _div(jump + 4, 33) * 33;
  var leap = _mod(_mod(n + 1, 33) - 1, 4);
  if (leap == -1) leap = 4;
  return _JalCal(leap, gy, march);
}

/// Gregorian date -> Julian day number (jalaali-js g2d).
int _g2d(int gy, int gm, int gd) {
  var d = _div((gy + _div(gm - 8, 6) + 100100) * 1461, 4) +
      _div(153 * _mod(gm + 9, 12) + 2, 5) +
      gd -
      34840408;
  d = d - _div(_div(gy + 100100 + _div(gm - 8, 6), 100) * 3, 4) + 752;
  return d;
}

/// Julian day number -> Gregorian year only (all d2j needs).
int _d2gYear(int jdn) {
  var j = 4 * jdn + 139361631;
  j += _div(_div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908;
  final i = _div(_mod(j, 1461), 4) * 5 + 308;
  final gm = _mod(_div(i, 153), 12) + 1;
  return _div(j, 1461) - 100100 + _div(8 - gm, 6);
}

/// Converts a Gregorian date to Jalali (solar Hijri).
/// Example: gregorianToJalali(2026, 12, 9) -> Ymd(1405, 9, 18).
Ymd gregorianToJalali(int gy, int gm, int gd) {
  final jdn = _g2d(gy, gm, gd);
  var jy = _d2gYear(jdn) - 621;
  final r = _jalCal(jy);
  final jdn1f = _g2d(gy, 3, r.march);
  var k = jdn - jdn1f;
  if (k >= 0) {
    if (k <= 185) return Ymd(jy, 1 + _div(k, 31), _mod(k, 31) + 1);
    k -= 186;
  } else {
    jy -= 1;
    k += 179;
    if (r.leap == 1) k += 1;
  }
  return Ymd(jy, 7 + _div(k, 30), _mod(k, 30) + 1);
}

// ---------------------------------------------------------------------------
// Hijri (lunar) conversion — arithmetic / Kuwaiti algorithm (approximate)
// ---------------------------------------------------------------------------

/// Gregorian date -> Julian day number (integer, Fliegel–Van Flandern).
int _gregorianToJdn(int year, int month, int day) {
  final a = (14 - month) ~/ 12;
  final y = year + 4800 - a;
  final m = month + 12 * a - 3;
  return day +
      (153 * m + 2) ~/ 5 +
      365 * y +
      y ~/ 4 -
      y ~/ 100 +
      y ~/ 400 -
      32045;
}

/// Converts a Gregorian date to lunar Hijri. Approximate (±1 day versus
/// sighting-based calendars). Example: 2024-03-11 -> Ymd(1445, 9, 1).
Ymd gregorianToHijri(int gy, int gm, int gd) {
  final jdn = _gregorianToJdn(gy, gm, gd);
  var l = jdn - 1948440 + 10632;
  final n = (l - 1) ~/ 10631;
  l = l - 10631 * n + 354;
  final j = ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
      (l ~/ 5670) * ((43 * l) ~/ 15238);
  l = l - ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
      (j ~/ 16) * ((15238 * j) ~/ 43) +
      29;
  final month = (24 * l) ~/ 709;
  final day = l - (709 * month) ~/ 24;
  final year = 30 * n + j - 30;
  return Ymd(year, month, day);
}

/// Converts [dt] (its local Gregorian y/m/d) into the calendar named by
/// [kind]: 'solar', 'lunar' or 'gregorian' (default).
Ymd convertDate(DateTime dt, String kind) {
  switch (kind) {
    case 'solar':
      return gregorianToJalali(dt.year, dt.month, dt.day);
    case 'lunar':
      return gregorianToHijri(dt.year, dt.month, dt.day);
    default:
      return Ymd(dt.year, dt.month, dt.day);
  }
}

// ---------------------------------------------------------------------------
// Month names & formatting
// ---------------------------------------------------------------------------

const _solarMonthsFa = [
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
  'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'
];
const _solarMonthsAr = [
  'فروردين', 'ارديبهشت', 'خرداد', 'تير', 'مرداد', 'شهريور',
  'مهر', 'آبان', 'آذر', 'دي', 'بهمن', 'اسفند'
];
const _solarMonthsEn = [
  'Farvardin', 'Ordibehesht', 'Khordad', 'Tir', 'Mordad', 'Shahrivar',
  'Mehr', 'Aban', 'Azar', 'Dey', 'Bahman', 'Esfand'
];
const _lunarMonthsAr = [
  'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
  'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'
];
const _lunarMonthsFa = [
  'محرم', 'صفر', 'ربیع‌الاول', 'ربیع‌الثانی', 'جمادی‌الاول', 'جمادی‌الثانی',
  'رجب', 'شعبان', 'رمضان', 'شوال', 'ذی‌القعده', 'ذی‌الحجه'
];
const _lunarMonthsEn = [
  'Muharram', 'Safar', 'Rabi al-awwal', 'Rabi al-thani', 'Jumada al-ula',
  'Jumada al-akhirah', 'Rajab', 'Shaban', 'Ramadan', 'Shawwal',
  'Dhu al-Qadah', 'Dhu al-Hijjah'
];
const _gregMonthsFa = [
  'ژانویه', 'فوریه', 'مارس', 'آوریل', 'مه', 'ژوئن',
  'ژوئیه', 'اوت', 'سپتامبر', 'اکتبر', 'نوامبر', 'دسامبر'
];
const _gregMonthsAr = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
];
const _gregMonthsEn = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

List<String> _monthNames(String kind, String langCode) {
  final fa = langCode == 'fa' || langCode == 'ur' || langCode == 'ps' || langCode == 'ku';
  final ar = langCode == 'ar';
  switch (kind) {
    case 'solar':
      return fa ? _solarMonthsFa : (ar ? _solarMonthsAr : _solarMonthsEn);
    case 'lunar':
      return ar ? _lunarMonthsAr : (fa ? _lunarMonthsFa : _lunarMonthsEn);
    default:
      return fa ? _gregMonthsFa : (ar ? _gregMonthsAr : _gregMonthsEn);
  }
}

/// Long date in the chosen calendar, e.g.
/// formatDate(DateTime(2026,12,9), 'solar', 'fa') -> '۱۸ آذر ۱۴۰۵'
/// formatDate(DateTime(2026,12,9), 'solar', 'en') -> '18 Azar 1405'
/// formatDate(DateTime(2026,12,9), 'gregorian', 'en') -> '9 Dec 2026'
String formatDate(DateTime dt, String kind, String langCode) {
  final d = convertDate(dt, kind);
  final month = _monthNames(kind, langCode)[d.month - 1];
  return localizeDigits('${d.day} $month ${d.year}', langCode);
}

/// Numeric date yyyy/mm/dd in the chosen calendar, with localized digits
/// for fa/ar (and ur/ps/ku), e.g. '۱۴۰۵/۰۹/۱۸' or '2026/12/09'.
String formatDateShort(DateTime dt, String kind, String langCode) {
  final d = convertDate(dt, kind);
  final mm = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  return localizeDigits('${d.year}/$mm/$dd', langCode);
}
