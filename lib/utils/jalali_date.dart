/// Jalali (Solar Hijri) ↔ Gregorian date helpers.
///
/// The Iranian marketplaces publish dates either as Jalali timestamps
/// (`۱۴۰۴/۰۹/۲۰`) or as relative phrases («۳ ساعت پیش»). Both are converted
/// to a normalised Gregorian [DateTime] so project lists can be sorted.
///
/// The conversion follows the well known Borkowski/Khayyam algorithm used by
/// `jalaali-js` / `jdate`, which is accurate for the years 1178–3178 Jalali
/// (1799–3799 Gregorian) — far beyond anything a freelancing site needs.
library;

/// Gregorian helpers -----------------------------------------------------------------

/// Divides by truncating towards negative infinity, matching the reference
/// algorithm (Dart's `~/` truncates towards zero, which breaks for the
/// negative Jalali break-years below 1).
int _div(int a, int b) {
  if (b == 0) return 0;
  final result = a ~/ b;
  return (a % b != 0 && ((a < 0) != (b < 0))) ? result - 1 : result;
}

int _mod(int a, int b) => a - _div(a, b) * b;

/// Days since 1970-01-01 for a Gregorian date (proleptic Gregorian).
int gregorianToEpochDay(int year, int month, int day) {
  final a = _div(14 - month, 12);
  final y = year + 4800 - a;
  final m = month + 12 * a - 3;
  final jdn = day +
      _div(153 * m + 2, 5) +
      365 * y +
      _div(y, 4) -
      _div(y, 100) +
      _div(y, 400) -
      32045;
  return jdn - 2440588;
}

/// Inverse of [gregorianToEpochDay]. Returns `(year, month, day)`.
({int year, int month, int day}) epochDayToGregorian(int epochDay) {
  final jdn = epochDay + 2440588;
  final a = jdn + 32044;
  final b = _div(4 * a + 3, 146097);
  final c = a - _div(146097 * b, 4);
  final d = _div(4 * c + 3, 1461);
  final e = c - _div(1461 * d, 4);
  final m = _div(5 * e + 2, 153);
  return (
    year: 100 * b + d - 4800 + _div(m, 10),
    month: m + 3 - 12 * _div(m, 10),
    day: e - _div(153 * m + 2, 5) + 1,
  );
}

/// Jalali helpers --------------------------------------------------------------------

const List<int> _breaks = <int>[
  -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, //
  1635, 2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178,
];

/// Returns `(leap, gregorianYear, marchDay)` for a Jalali year: whether the
/// year is leap and the Gregorian day of March that starts Farvardin 1.
({int leap, int gregorianYear, int marchDay}) _jalaliToJalCal(int jalaliYear) {
  var gy = jalaliYear + 621;
  var leapJ = -14;
  var jp = _breaks[0];
  var jump = 0;

  for (var i = 1; i < _breaks.length; i++) {
    final jm = _breaks[i];
    jump = jm - jp;
    if (jalaliYear < jm) break;
    leapJ = leapJ + _div(jump, 33) * 8 + _div(_mod(jump, 33), 4);
    jp = jm;
  }

  var n = jalaliYear - jp;
  leapJ = leapJ + _div(n, 33) * 8 + _div(_mod(n, 33) + 3, 4);
  if (_mod(jump, 33) == 4 && jump - n == 4) {
    leapJ += 1;
  }

  final leapG = _div(gy, 4) - _div((_div(gy, 100) + 1) * 3, 4) - 150;
  final march = 20 + leapJ - leapG;

  if (jump - n < 6) {
    n = n - jump + _div(jump + 4, 33) * 33;
  }
  var leap = _mod(_mod(n + 1, 33) - 1, 4);
  if (leap == -1) leap = 4;

  return (leap: leap, gregorianYear: gy, marchDay: march);
}

/// Days since epoch for a Jalali date.
int jalaliToEpochDay(int year, int month, int day) {
  final cal = _jalaliToJalCal(year);
  // Day of Farvardin 1 of this Jalali year (31 days for the first 6 months).
  final farvardin1 =
      gregorianToEpochDay(cal.gregorianYear, 3, cal.marchDay);
  final offset = (month - 1) * 31 - _div(month, 7) * (month - 7) + day - 1;
  return farvardin1 + offset;
}

/// Converts a Jalali date to a Gregorian [DateTime] (local midnight).
DateTime jalaliToDateTime(int year, int month, int day,
    {int hour = 0, int minute = 0}) {
  final g = epochDayToGregorian(jalaliToEpochDay(year, month, day));
  return DateTime(g.year, g.month, g.day, hour, minute);
}

/// Converts a Gregorian [DateTime] into `(year, month, day)` in Jalali.
({int year, int month, int day}) dateTimeToJalali(DateTime date) {
  final local = date.toLocal();
  final epochDay = gregorianToEpochDay(local.year, local.month, local.day);
  // Find the Jalali year that contains this epoch day.
  var gy = local.year;
  var jy = gy - 621;
  var cal = _jalaliToJalCal(jy);
  var firstDay = gregorianToEpochDay(cal.gregorianYear, 3, cal.marchDay);
  if (epochDay < firstDay) {
    jy -= 1;
    cal = _jalaliToJalCal(jy);
    firstDay = gregorianToEpochDay(cal.gregorianYear, 3, cal.marchDay);
  }
  final offset = epochDay - firstDay; // 0 == 1 Farvardin
  if (offset < 186) {
    return (year: jy, month: 1 + offset ~/ 31, day: offset % 31 + 1);
  }
  return (year: jy, month: 7 + (offset - 186) ~/ 30, day: (offset - 186) % 30 + 1);
}

const List<String> _jalaliMonthNames = <String>[
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', //
  'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
];

String jalaliMonthName(int month) =>
    (month >= 1 && month <= 12) ? _jalaliMonthNames[month - 1] : '';

String _two(int value) => value.toString().padLeft(2, '0');

/// `۱۴۰۴/۰۹/۲۰`-style label in Persian digits.
String formatJalaliNumeric(DateTime date, {bool withTime = false}) {
  final j = dateTimeToJalali(date);
  final base = '${j.year}/${_two(j.month)}/${_two(j.day)}';
  if (!withTime) return base;
  final local = date.toLocal();
  return '$base ${_two(local.hour)}:${_two(local.minute)}';
}

/// `۲۰ آذر ۱۴۰۴`-style label in Persian digits.
String formatJalaliLong(DateTime date) {
  final j = dateTimeToJalali(date);
  return '${j.day} ${jalaliMonthName(j.month)} ${j.year}';
}

String toPersianDigits(String input) {
  const latin = '0123456789';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    final index = latin.indexOf(char);
    buffer.write(index >= 0 ? persian[index] : char);
  }
  return buffer.toString();
}

String fromPersianDigits(String input) {
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const latin = '0123456789';
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    final p = persian.indexOf(char);
    if (p >= 0) {
      buffer.write(latin[p]);
      continue;
    }
    final a = arabic.indexOf(char);
    buffer.write(a >= 0 ? latin[a] : char);
  }
  return buffer.toString();
}

/// Human friendly relative time in Persian, e.g. «۵ دقیقه پیش».
///
/// Falls back to the Jalali date for anything older than a month, so the
/// label never becomes something like «۳ ماه پیش» when an exact date is
/// more useful.
String formatRelativePersian(DateTime time, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final local = time.toLocal();
  final diff = reference.difference(local);

  if (diff.isNegative) {
    // Slightly in the future (clock skew): treat as "just now".
    return 'همین حالا';
  }
  if (diff.inSeconds < 60) return 'همین حالا';
  if (diff.inMinutes < 60) {
    return '${toPersianDigits('${diff.inMinutes}')} دقیقه پیش';
  }
  if (diff.inHours < 24) {
    return '${toPersianDigits('${diff.inHours}')} ساعت پیش';
  }
  if (diff.inDays == 1) return 'دیروز';
  if (diff.inDays < 30) {
    return '${toPersianDigits('${diff.inDays}')} روز پیش';
  }
  return toPersianDigits(formatJalaliLong(local));
}

/// Combined label for the «آخرین بررسی» line: relative time plus the exact
/// Jalali timestamp, e.g. «۵ دقیقه پیش (۱۴۰۴/۰۹/۲۰ ۱۴:۳۰)».
String formatLastRefresh(DateTime time, {DateTime? now}) {
  final relative = formatRelativePersian(time, now: now);
  final exact = toPersianDigits(formatJalaliNumeric(time, withTime: true));
  return '$relative ($exact)';
}
