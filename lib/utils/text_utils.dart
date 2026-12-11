import 'jalali_date.dart';

/// Text normalisation helpers shared by the site specific parsers.
///
/// Everything here is pure and side-effect free so it can be unit tested
/// without network access.
class TextUtils {
  const TextUtils._();

  // ZWNJ (U+200C) is a letter-joiner, not whitespace: collapsing it would
  // turn «می‌شود» into «می شود». Only whitespace and bidi marks collapse.
  static final RegExp _whitespace = RegExp(r'[\s\u200f\u200e]+');

  /// Collapses every whitespace run (including ZWNJ-adjacent spaces and
  /// bidi marks) into a single space and trims the result.
  static String collapse(String? input) {
    if (input == null || input.isEmpty) return '';
    return input
        .replaceAll('\u200e', '')
        .replaceAll('\u200f', '')
        .replaceAll('\u00a0', ' ')
        .replaceAll(_whitespace, ' ')
        .trim();
  }

  /// [collapse] plus truncation on a word boundary with a trailing ellipsis.
  static String shorten(String? input, int maxLength) {
    final value = collapse(input);
    if (value.length <= maxLength) return value;
    final cut = value.substring(0, maxLength);
    final lastSpace = cut.lastIndexOf(' ');
    final safe = lastSpace > maxLength * 0.6 ? cut.substring(0, lastSpace) : cut;
    return '${safe.trimRight()}…';
  }

  /// Converts Persian/Arabic digits to ASCII so numbers can be parsed.
  static String toLatinDigits(String input) {
    if (input.isEmpty) return input;
    var value = fromPersianDigits(input);
    // Arabic thousands separator, Arabic decimal separator and Persian
    // thousands separator all normalise to their ASCII counterparts.
    value = value
        .replaceAll('\u066c', ',')
        .replaceAll('\u066b', '.')
        .replaceAll('\u066b', '.')
        .replaceAll('\u060c', ',')
        .replaceAll('\u066a', '%');
    return value;
  }

  /// Parses `"۱۲٫۵ میلیون تومان"`, `"2,500,000-6,000,000 تومان"` or
  /// `"۴۵٫۰۰۰٫۰۰۰"` into an integer Toman amount when unambiguous.
  static int? parseTomanAmount(String input) {
    final text = toLatinDigits(input).replaceAll('\u200c', '');
    final match = RegExp(r'(\d[\d,.]*)').firstMatch(text);
    if (match == null) return null;
    var raw = match.group(1)!;
    // Decide whether dots are thousand separators (Persian style) or decimals.
    final hasComma = raw.contains(',');
    final dotCount = '.'.allMatches(raw).length;
    if (!hasComma && dotCount > 0) {
      final digitsAfterDot = raw.length - raw.lastIndexOf('.') - 1;
      if (dotCount > 1 || digitsAfterDot == 3) {
        raw = raw.replaceAll('.', '');
      }
    }
    raw = raw.replaceAll(',', '');
    final value = double.tryParse(raw);
    if (value == null || value <= 0) return null;
    // Apply the multiplier *before* rounding so «۲٫۵ میلیون» stays 2,500,000.
    var amount = value;
    final lower = text.toLowerCase();
    if (lower.contains('میلیارد')) {
      amount *= 1000000000;
    } else if (lower.contains('میلیون')) {
      amount *= 1000000;
    } else if (lower.contains('هزار')) {
      amount *= 1000;
    }
    return amount.round();
  }

  /// Normalises a budget snippet for display: single line, ASCII spacing,
  /// keeping the original Persian words and digits.
  static String? normaliseBudget(String? input) {
    final value = collapse(input)
        .replaceAll(RegExp(r'\s*[-–—]\s*'), ' تا ')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (value.isEmpty) return null;
    if (value.length > 80) return shorten(value, 80);
    return value;
  }

  /// Formats an integer Toman amount for display: `2500000` -> `۲,۵۰۰,۰۰۰ تومان`.
  /// Values below one thousand are treated as non-budgets and dropped.
  static String? formatAmount(int? amount, {String unit = 'تومان'}) {
    if (amount == null || amount < 1000) return null;
    final digits = amount.toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      final remaining = digits.length - index;
      buffer.write(digits[index]);
      if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
    }
    return '${toPersianDigits(buffer.toString())} $unit';
  }

  /// Counts how many times each of [markers] occurs (case insensitive).
  static int countMarkers(String haystack, List<String> markers) {
    final lower = haystack.toLowerCase();
    var total = 0;
    for (final marker in markers) {
      if (marker.isEmpty) continue;
      var index = lower.indexOf(marker.toLowerCase());
      while (index != -1) {
        total++;
        index = lower.indexOf(marker.toLowerCase(), index + marker.length);
      }
    }
    return total;
  }

  static bool containsAny(String haystack, List<String> needles) {
    final lower = haystack.toLowerCase();
    return needles.any((needle) => lower.contains(needle.toLowerCase()));
  }

  // ---------------------------------------------------------------------------
  // Dates
  // ---------------------------------------------------------------------------

  static const Map<String, int> _persianMonths = <String, int>{
    'فروردین': 1,
    'اردیبهشت': 2,
    'خرداد': 3,
    'تیر': 4,
    'مرداد': 5,
    'شهریور': 6,
    'مهر': 7,
    'آبان': 8,
    'آذر': 9,
    'دی': 10,
    'بهمن': 11,
    'اسفند': 12,
  };

  /// Parses relative phrases like «۳ دقیقه پیش», «چهار روز پیش»,
  /// «امروز», «دیروز», «۲ ساعت قبل» and returns an absolute [DateTime].
  static DateTime? parseRelativeDate(String? input, {DateTime? now}) {
    final value = collapse(input);
    if (value.isEmpty) return null;
    final reference = now ?? DateTime.now();

    if (value.contains('همین حالا') || value.contains('لحظه')) return reference;
    if (value.contains('امروز')) {
      return DateTime(reference.year, reference.month, reference.day);
    }
    if (value.contains('دیروز')) {
      final yesterday = reference.subtract(const Duration(days: 1));
      return DateTime(yesterday.year, yesterday.month, yesterday.day);
    }
    if (value.contains('پریروز')) {
      final day = reference.subtract(const Duration(days: 2));
      return DateTime(day.year, day.month, day.day);
    }

    final normalised = toLatinDigits(value);
    final numberMatch = RegExp(r'(\d+)').firstMatch(normalised);
    final wordNumber = _wordToNumber(normalised);
    final amount = numberMatch != null
        ? int.tryParse(numberMatch.group(1)!)
        : wordNumber;
    if (amount == null) return null;

    if (normalised.contains('ثانیه') || normalised.contains('لحظه')) {
      return reference.subtract(Duration(seconds: amount));
    }
    if (normalised.contains('دقیقه')) {
      return reference.subtract(Duration(minutes: amount));
    }
    if (normalised.contains('ساعت') || normalised.contains('ساعتی')) {
      return reference.subtract(Duration(hours: amount));
    }
    if (normalised.contains('روز')) {
      return reference.subtract(Duration(days: amount));
    }
    if (normalised.contains('هفته')) {
      return reference.subtract(Duration(days: amount * 7));
    }
    if (normalised.contains('ماه')) {
      return reference.subtract(Duration(days: amount * 30));
    }
    if (normalised.contains('سال')) {
      return DateTime(reference.year - amount, reference.month, reference.day);
    }
    return null;
  }

  static int? _wordToNumber(String input) {
    const words = <String, int>{
      'یک': 1,
      'دو': 2,
      'سه': 3,
      'چهار': 4,
      'پنج': 5,
      'شش': 6,
      'شیش': 6,
      'هفت': 7,
      'هشت': 8,
      'نه': 9,
      'ده': 10,
      'یازده': 11,
      'دوازده': 12,
      'سی': 30,
      'بیست': 20,
    };
    for (final entry in words.entries) {
      if (RegExp('(^|\\s)${entry.key}(\\s|\$)').hasMatch(input)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Parses the many absolute date formats used by the three marketplaces.
  ///
  /// Supported examples:
  /// * `۱۴۰۴/۰۹/۲۰`, `1404-9-20`
  /// * `۲۰ آذر ۱۴۰۴`, `20 آذر 1404`
  /// * `آذر ۲۰, ۱۴۰۴`
  /// * `2025-12-11`, `2025/12/11 14:30`
  /// * RFC-1123 / ISO-8601 timestamps from `datetime="..."` attributes
  static DateTime? parseAbsoluteDate(String? input) {
    final value = collapse(input);
    if (value.isEmpty) return null;

    // 1) ISO-8601 / RFC-1123 (already Gregorian).
    final iso = DateTime.tryParse(value.replaceAll(' ', 'T'));
    if (iso != null && value.contains(RegExp(r'^\d{4}[-/]\d{1,2}[-/]\d{1,2}'))) {
      return iso.toLocal();
    }
    final rfc = DateTime.tryParse(value);
    if (rfc != null && RegExp(r'[A-Za-z]{3}').hasMatch(value) && value.contains(',')) {
      return rfc.toLocal();
    }

    final latin = toLatinDigits(value);

    // 2) Numeric Jalali or Gregorian: YYYY/MM/DD (also with Persian digits).
    final numeric = RegExp(r'(\d{3,4})\s*[/\-.]\s*(\d{1,2})\s*[/\-.]\s*(\d{1,2})')
        .firstMatch(latin);
    if (numeric != null) {
      final year = int.parse(numeric.group(1)!);
      final month = int.parse(numeric.group(2)!);
      final day = int.parse(numeric.group(3)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        if (year > 1700) {
          return DateTime(year, month, day);
        }
        if (year > 1200 && year < 1600) {
          return jalaliToDateTime(year, month, day);
        }
      }
    }

    // 3) «۲۰ آذر ۱۴۰۴»
    for (final entry in _persianMonths.entries) {
      if (!value.contains(entry.key)) continue;
      final dayMatch = RegExp(r'(\d{1,2})\s*' + entry.key).firstMatch(latin) ??
          RegExp(entry.key + r'\s*(\d{1,2})').firstMatch(latin);
      final yearMatch = RegExp(r'(1[34]\d{2})').firstMatch(latin);
      if (dayMatch != null && yearMatch != null) {
        final day = int.parse(dayMatch.group(1)!);
        final year = int.parse(yearMatch.group(1)!);
        if (day >= 1 && day <= 31) {
          return jalaliToDateTime(year, entry.value, day);
        }
      }
    }

    // 4) «1404» only (year) — too vague to sort on.
    return null;
  }

  /// Best effort combination of relative and absolute formats.
  static DateTime? parseAnyDate(String? input, {DateTime? now}) =>
      parseRelativeDate(input, now: now) ?? parseAbsoluteDate(input);

  // ---------------------------------------------------------------------------
  // Budgets
  // ---------------------------------------------------------------------------

  static final RegExp _budgetPattern = RegExp(
    r'((?:حداقل|حداکثر|بودجه|مبلغ|قیمت|پیشنهاد)[^0-9۰-۹]{0,15})?'
    r'([0-9۰-۹٠-٩][0-9۰-۹٠-٩,٬.٫\s]{0,18})'
    r'\s*(تا|الی|-|–)?\s*'
    r'([0-9۰-۹٠-٩][0-9۰-۹٠-٩,٬.٫\s]{0,18})?'
    r'\s*(میلیارد|میلیون|هزار)?\s*(تومان|ریال|ت)?',
  );

  /// Extracts the first plausible budget phrase from a block of text.
  static String? extractBudget(String? input) {
    final text = collapse(input);
    if (text.isEmpty) return null;

    // Prefer a phrase anchored by a budget keyword.
    for (final keyword in const <String>[
      'بودجه',
      'مبلغ',
      'قیمت پیشنهادی',
      'حق الزحمه',
      'حق‌الزحمه',
      'دستمزد',
    ]) {
      final index = text.indexOf(keyword);
      if (index == -1) continue;
      final window = text.substring(index, (index + 90).clamp(0, text.length).toInt());
      final candidate = _firstBudgetIn(window);
      if (candidate != null) return candidate;
    }
    return _firstBudgetIn(text);
  }

  static String? _firstBudgetIn(String text) {
    for (final match in _budgetPattern.allMatches(text)) {
      final whole = collapse(match.group(0));
      final digits = RegExp(r'[0-9۰-۹٠-٩]').hasMatch(whole);
      if (!digits) continue;
      final hasCurrency = whole.contains('تومان') ||
          whole.contains('ریال') ||
          whole.contains('میلیون') ||
          whole.contains('هزار') ||
          whole.contains('میلیارد');
      if (!hasCurrency) continue;
      final normalised = normaliseBudget(whole
          .replaceAll(RegExp(r'^[^0-9۰-۹٠-٩]*'), '')
          .replaceAll(RegExp(r'^\s*(تا|الی)\s*'), ''));
      if (normalised == null) continue;
      if (normalised.replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'), '').isEmpty) continue;
      return normalised;
    }
    return null;
  }

  /// Extracts an integer proposal/bid count from text like «۱۲ پیشنهاد».
  static int? extractCount(String? input, List<String> units) {
    final text = collapse(input);
    if (text.isEmpty) return null;
    final latin = toLatinDigits(text);
    for (final unit in units) {
      final match = RegExp(r'(\d{1,5})\s*' + unit).firstMatch(latin);
      if (match != null) return int.tryParse(match.group(1)!);
    }
    return null;
  }
}
