import '../../utils/text_utils.dart';

/// Field extraction shared by the marketplaces whose cards are rendered as
/// `<label> <value>` pairs on the server:
///
/// * «بودجه ۲۵,۰۰۰,۰۰۰ تومان»
/// * «مهلت تحویل ۵ روز»
/// * «پیشنهادها ۳ نفر» / «۳ پیشنهاد»
/// * «انتشار ۱۷ ساعت پیش» / «۴ ساعت پیش»
///
/// Everything is regex based and anchored on the Persian label on purpose:
/// these sites ship hashed/minified CSS classes (or none at all), so CSS
/// selectors rot quickly, while the Persian labels stay stable across
/// redesigns. When a label is missing the field stays `null` — nothing is
/// ever guessed, because a wrong budget is worse than no budget.
class ListingFields {
  const ListingFields._();

  static final RegExp _money = RegExp(
    r'(?:بودجه|مبلغ|قیمت|دستمزد|هزینه)\s*:?\s*'
    // «حداقل/حداکثر بودجه» prefixes are kept inside the captured value so the
    // displayed budget stays unambiguous.
    r'(((?:حداقل|حداکثر)\s+)?(?:از\s*)?'
    r'[0-9۰-۹٠-٩][0-9۰-۹٠-٩,٬.٫]{0,20}'
    r'(?:میلیون|میلیارد|هزار)?\s*'
    r'(?:تومان|ریال|دلار|یورو|\$|€))',
  );

  static final RegExp _moneyRange = RegExp(
    r'((?:حداقل|حداکثر) بودجه\s*:?\s*)?'
    r'[0-9۰-۹٠-٩][0-9۰-۹٠-٩,٬.]{0,18}'
    r'\s*(?:تا|الی|-|–)\s*'
    r'[0-9۰-۹٠-٩][0-9۰-۹٠-٩,٬.]{0,18}'
    r'\s*(?:میلیون|میلیارد|هزار)?\s*(?:تومان|ریال)',
  );

  static final RegExp _proposalAfterLabel =
      RegExp(r'پیشنهاد(?:ها|های)?(?:\s*:|\s+)\s*([0-9۰-۹٠-٩]{1,4})');

  static final RegExp _proposalBeforeLabel =
      RegExp(r'([0-9۰-۹٠-٩]{1,4})\s*پیشنهاد(?:ها)?(?:[^\u0600-\u06FF]|$)');

  /// «۴۵ دقیقه پیش», «2 روز پیش», «امروز», «دیروز».
  static final RegExp _relativeTime = RegExp(
    r'([0-9۰-۹٠-٩]+\s*(?:ثانیه|دقیقه|ساعت|روز|هفته|ماه|سال)\s*(?:پیش|قبل))'
    r'|همین حالا|امروز|دیروز',
  );

  /// Budget phrase of a card, or `null` when the card shows no money.
  ///
  /// A labelled phrase («بودجه … تومان») wins over a bare amount, so a price
  /// mentioned inside the project description cannot hijack the field.
  static String? budget(String? cardText) {
    final text = TextUtils.collapse(cardText);
    if (text.isEmpty) return null;

    final labelled = _money.firstMatch(text);
    if (labelled != null) {
      final value = TextUtils.normaliseBudget(labelled.group(1));
      // `_money` already requires a currency token, so any match is a budget.
      if (value != null) return value;
    }

    final range = _moneyRange.firstMatch(text);
    if (range != null) {
      final value = TextUtils.normaliseBudget(range.group(0));
      if (value != null) return value;
    }

    return TextUtils.extractBudget(text);
  }

  /// Number of proposals sent on a project, from «پیشنهادها ۳ نفر» or
  /// «۳ پیشنهاد». The digits must sit next to the word, so «زمان پیشنهادی
  /// ۴ روز» (a deadline) is never read as a proposal count.
  static int? proposalCount(String? cardText) {
    final text = TextUtils.toLatinDigits(TextUtils.collapse(cardText));
    if (text.isEmpty) return null;
    final after = _proposalAfterLabel.firstMatch(text);
    if (after != null) return int.tryParse(after.group(1)!);
    final before = _proposalBeforeLabel.firstMatch(text);
    if (before != null) return int.tryParse(before.group(1)!);
    return null;
  }

  /// Publish time of a card parsed from its relative phrase.
  static DateTime? postedAt(String? cardText, {DateTime? now}) {
    final text = TextUtils.collapse(cardText);
    if (text.isEmpty) return null;
    final match = _relativeTime.firstMatch(text);
    if (match == null) return null;
    return TextUtils.parseAnyDate(match.group(0), now: now);
  }

  /// Card text with the publish caption («انتشار ۱۷ ساعت پیش», «۴ ساعت پیش»,
  /// «امروز») removed, so a bare number/unit pair left in the card can be read
  /// as the delivery deadline without confusing it with the publish time.
  static String withoutPublishTime(String? cardText) {
    final text = TextUtils.collapse(cardText).replaceFirst(RegExp(r'^\s*انتشار\s*'), '');
    return TextUtils.collapse(text.replaceAll(_relativeTime, ' '));
  }

  /// Delivery deadline of a card («مهلت تحویل ۵ روز», «زمان پیشنهادی ۳۰ روز»).
  static String? deadline(String? cardText) {
    final text = TextUtils.collapse(cardText);
    if (text.isEmpty) return null;
    final match = RegExp(
      r'(?:مهلت تحویل|زمان پیشنهادی|مهلت اجرا|مهلت ارسال|تحویل)\s*:?\s*'
      r'([0-9۰-۹٠-٩]{1,4}\s*(?:ساعت|روز|هفته|ماه))',
    ).firstMatch(text);
    if (match == null) return null;
    return TextUtils.collapse(match.group(1));
  }
}
