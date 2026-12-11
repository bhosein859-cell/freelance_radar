import 'package:flutter_test/flutter_test.dart';

import 'package:freelance_radar/utils/jalali_date.dart';
import 'package:freelance_radar/utils/text_utils.dart';

void main() {
  group('TextUtils.collapse', () {
    test('collapses whitespace, ZWNJ runs and bidi marks', () {
      // ZWNJ must survive (it is part of Persian spelling); only real
      // whitespace and bidi marks are collapsed/removed.
      expect(TextUtils.collapse('  سلام \u200c  دنیا \u200f '), 'سلام \u200c دنیا');
      expect(TextUtils.collapse('می\u200cشود'), 'می\u200cشود');
      expect(TextUtils.collapse('a\u00a0b'), 'a b');
      expect(TextUtils.collapse(null), '');
    });

    test('shorten keeps whole words and adds an ellipsis', () {
      final result = TextUtils.shorten('یک دو سه چهار پنج شش هفت', 16);
      expect(result.endsWith('…'), isTrue);
      expect(result.length, lessThanOrEqualTo(17));
    });
  });

  group('TextUtils.parseTomanAmount', () {
    test('handles Persian separators and multipliers', () {
      expect(TextUtils.parseTomanAmount('۱٬۲۰۰٬۰۰۰ تومان'), 1200000);
      expect(TextUtils.parseTomanAmount('۲٫۵ میلیون تومان'), 2500000);
      expect(TextUtils.parseTomanAmount('45,000,000 تومان'), 45000000);
      expect(TextUtils.parseTomanAmount('۸۰۰ هزار تومان'), 800000);
      expect(TextUtils.parseTomanAmount('۱.۵ میلیارد'), 1500000000);
    });

    test('returns null when there is no number', () {
      expect(TextUtils.parseTomanAmount('مبلغ قابل مذاکره'), isNull);
    });
  });

  group('TextUtils.extractBudget', () {
    test('finds a budget anchored by a keyword', () {
      const text = 'توضیح پروژه. بودجه: بین ۸۰۰,۰۰۰ تا ۲,۵۰۰,۰۰۰ تومان. مدت: ۷ روز';
      final budget = TextUtils.extractBudget(text);
      expect(budget, isNotNull);
      expect(budget, contains('تومان'));
      // Digits are kept as written on the site (Persian here).
      expect(budget, contains('۸۰۰,۰۰۰'));
      expect(budget, contains('تا'));
    });

    test('normalises a dash range to "تا"', () {
      expect(TextUtils.extractBudget('پرداخت ۲,۰۰۰,۰۰۰-۴,۰۰۰,۰۰۰ تومان'), contains('تا'));
    });

    test('ignores numbers that are not money', () {
      expect(TextUtils.extractBudget('۷ روز و ۳ ساعت زمان لازم است'), isNull);
      expect(TextUtils.extractBudget(''), isNull);
    });
  });

  group('TextUtils.parseRelativeDate', () {
    final now = DateTime(2025, 12, 11, 12, 0);

    test('parses relative Persian phrases', () {
      expect(TextUtils.parseRelativeDate('۳ ساعت پیش', now: now), DateTime(2025, 12, 11, 9));
      expect(TextUtils.parseRelativeDate('چهار روز پیش', now: now), DateTime(2025, 12, 7, 12));
      expect(TextUtils.parseRelativeDate('۲ هفته پیش', now: now), DateTime(2025, 11, 27, 12));
      expect(TextUtils.parseRelativeDate('دیروز', now: now), DateTime(2025, 12, 10));
      expect(TextUtils.parseRelativeDate('امروز', now: now), DateTime(2025, 12, 11));
      expect(TextUtils.parseRelativeDate('۱۵ دقیقه پیش', now: now), DateTime(2025, 12, 11, 11, 45));
    });

    test('returns null for text without a time hint', () {
      expect(TextUtils.parseRelativeDate('مبلغ قابل مذاکره', now: now), isNull);
    });
  });

  group('TextUtils.parseAbsoluteDate', () {
    test('parses Jalali numeric and named dates', () {
      expect(TextUtils.parseAbsoluteDate('۱۴۰۴/۰۹/۲۰'), DateTime(2025, 12, 11));
      expect(TextUtils.parseAbsoluteDate('1404-9-20'), DateTime(2025, 12, 11));
      expect(TextUtils.parseAbsoluteDate('۲۰ آذر ۱۴۰۴'), DateTime(2025, 12, 11));
    });

    test('parses Gregorian ISO timestamps', () {
      final parsed = TextUtils.parseAbsoluteDate('2025-12-09T10:15:00Z');
      expect(parsed?.toUtc(), DateTime.utc(2025, 12, 9, 10, 15));
    });

    test('returns null for garbage', () {
      expect(TextUtils.parseAbsoluteDate('به‌روزرسانی شده'), isNull);
    });
  });

  group('formatAmount', () {
    test('groups thousands with Persian digits', () {
      expect(TextUtils.formatAmount(2500000), '۲,۵۰۰,۰۰۰ تومان');
      expect(TextUtils.formatAmount(900), isNull);
      expect(TextUtils.formatAmount(null), isNull);
    });
  });

  group('relative time labels', () {
    test('formatRelativePersian covers minutes, hours, days and dates', () {
      final now = DateTime(2025, 12, 11, 12);
      expect(formatRelativePersian(now.subtract(const Duration(seconds: 20)), now: now), 'همین حالا');
      expect(formatRelativePersian(now.subtract(const Duration(minutes: 5)), now: now), '۵ دقیقه پیش');
      expect(formatRelativePersian(now.subtract(const Duration(hours: 3)), now: now), '۳ ساعت پیش');
      expect(formatRelativePersian(now.subtract(const Duration(days: 1)), now: now), 'دیروز');
      expect(formatRelativePersian(now.subtract(const Duration(days: 4)), now: now), '۴ روز پیش');
      // Older than a month falls back to the Jalali date.
      expect(formatRelativePersian(DateTime(2024, 3, 20), now: now), contains('فروردین'));
    });

    test('formatLastRefresh combines relative and exact Jalali time', () {
      final now = DateTime(2025, 12, 11, 12);
      final label = formatLastRefresh(now.subtract(const Duration(minutes: 5)), now: now);
      expect(label, startsWith('۵ دقیقه پیش'));
      expect(label, contains('۱۴۰۴/۰۹/۲۰'));
    });
  });

  group('Jalali conversion', () {
    test('known Jalali/Gregorian pairs', () {
      final pairs = <String, DateTime>{
        '1404/09/20': DateTime(2025, 12, 11),
        '1403/01/01': DateTime(2024, 3, 20),
        '1402/12/29': DateTime(2024, 3, 19),
        '1399/12/30': DateTime(2021, 3, 20),
        '1350/01/01': DateTime(1971, 3, 21),
      };
      pairs.forEach((jalali, gregorian) {
        final parts = jalali.split('/').map(int.parse).toList();
        final converted = jalaliToDateTime(parts[0], parts[1], parts[2]);
        expect(converted, gregorian, reason: jalali);
        final back = dateTimeToJalali(gregorian);
        // Compare normalised numbers: the map keys keep their own padding.
        expect(back.year, parts[0], reason: jalali);
        expect(back.month, parts[1], reason: jalali);
        expect(back.day, parts[2], reason: jalali);
        expect(
          toPersianDigits(formatJalaliNumeric(gregorian)),
          toPersianDigits(jalali),
          reason: jalali,
        );
      });
    });

    test('round-trips every day of the 1403 leap year without drift', () {
      final start = jalaliToDateTime(1403, 1, 1);
      final end = jalaliToDateTime(1404, 1, 1);
      // The loop counts calendar days: comparing instants would lose one day
      // whenever a DST transition shifts a local midnight by an hour (which is
      // what happens on CI runners with TZ=Europe/*).
      var day = start;
      var count = 0;
      while (day.isBefore(end)) {
        final jalali = dateTimeToJalali(day);
        final back = jalaliToDateTime(jalali.year, jalali.month, jalali.day);
        expect(
          DateTime(back.year, back.month, back.day),
          DateTime(day.year, day.month, day.day),
          reason: 'day ${day.toIso8601String()}',
        );
        day = DateTime(day.year, day.month, day.day + 1);
        count++;
      }
      // 1403 (2024-03-20 .. 2025-03-20) is the leap year: 366 days.
      expect(count, 366);
    });

    test('formats Persian labels', () {
      final date = DateTime(2025, 12, 11, 8, 5);
      expect(formatJalaliNumeric(date), '1404/09/20');
      expect(toPersianDigits(formatJalaliNumeric(date)), '۱۴۰۴/۰۹/۲۰');
      expect(formatJalaliLong(date), '20 آذر 1404');
      expect(toPersianDigits('1404/09/20'), '۱۴۰۴/۰۹/۲۰');
      expect(fromPersianDigits('۱۴۰۴'), '1404');
    });
  });
}
