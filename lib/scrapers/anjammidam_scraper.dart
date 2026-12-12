import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/flat_listing_parser.dart';

/// Dedicated scraper for **انجام میدم / anjammidam.com**.
///
/// انجام میدم is **not** a project board: it is a marketplace of ready-made
/// service packages («کاره»), Fiverr-style. Customer «پروژه اختصاصی» requests
/// (`/looking-for-freelancer`) are private and never published, so the only
/// public, real listings are the kareh pages:
///
/// * `https://anjammidam.com/kareh/special-list` (featured services)
/// * `https://anjammidam.com/category/<category>` (e.g. `programming-tech`)
///
/// A detail link is `https://anjammidam.com/kareh/<seller>/<slug>/<numericId>`
/// and the card shows the service text plus its price («از ۳ میلیون تومان» /
/// «۱۰۰ هزار تومان») and the seller name.
///
/// Those are scraped as-is — nothing is invented — and the price is what the
/// freelancer charges, so the UI shows the source as «انجام میدم» with the
/// seller in the skills row.
class AnjammidamScraper extends BaseScraper {
  AnjammidamScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'انجام میدم',
          sourceKey: 'anjammidam',
          seedUrls: const <String>[
            'https://anjammidam.com/kareh/special-list',
            'https://anjammidam.com/category/programming-tech',
          ],
          // The site does have `/search?q=`, but it answered with an error page
          // during probing; filtering locally keeps the refresh honest instead
          // of showing unrelated services for a keyword.
          supportsServerSearch: false,
        );

  static final RegExp _karehPath = RegExp(
    r'^/kareh/[^/]+/[^/]+/(\d{3,12})/?$',
    caseSensitive: false,
  );

  /// Trailing price of a kareh card («از ۳ میلیون تومان»).
  static final RegExp _trailingPrice = RegExp(
    r'\s*(?:از\s*)?[\d۰-۹٠-٩][\d۰-۹٠-٩,.]*\s*(?:میلیون|میلیارد|هزار)?\s*تومان\s*$',
  );

  bool isKarehUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (!uri.host.endsWith('anjammidam.com')) return false;
    if (uri.pathSegments.isEmpty || uri.pathSegments.first != 'kareh') return false;
    return _karehPath.hasMatch(uri.path);
  }

  String? karehId(String url) => _karehPath.firstMatch(Uri.tryParse(url)?.path ?? '')?.group(1);

  @override
  List<FreelanceProject> parse(String html, String pageUrl) => FlatListingParser(
        scraper: this,
        html: html,
        pageUrl: pageUrl,
        isProjectUrl: isKarehUrl,
        idOf: karehId,
        // `/kareh/...` is this site's own detail pattern; the generic
        // navigation veto would be meaningless here.
        applyGenericVeto: false,
        titleOf: (card, anchor, cardText) => _titleOf(anchor),
        skillsOf: (card) => _sellerOf(card),
      ).parse();

  /// «من میتونم ویدیو های شما رو … تدوین کنم» — the card anchor holds the
  /// service sentence followed by the price; the image slug is not text.
  String? _titleOf(dom.Element anchor) {
    final text = TextUtils.collapse(anchor.text).replaceAll(_trailingPrice, '').trim();
    if (text.length < 8) return null;
    return TextUtils.shorten(text, 120);
  }

  /// The seller link right below a kareh card points at `/kareh/<seller>`.
  List<String> _sellerOf(dom.Element card) {
    final anchor = card.querySelector('a[href^="/kareh/"]');
    final href = anchor?.attributes['href'] ?? '';
    final segments = Uri.tryParse(href)?.pathSegments ?? const <String>[];
    if (segments.length < 3) return const <String>[];
    final seller = BaseScraper.safeDecode(segments[1]).replaceAll(RegExp(r'[-_.]+'), ' ').trim();
    return seller.isEmpty ? const <String>[] : <String>[seller];
  }
}
