import '../models/project_model.dart';
import 'base_scraper.dart';

/// Dedicated scraper for **کایا / kaya.ir**.
///
/// Site facts this parser relies on:
/// * the listing lives at `https://kaya.ir/projects` and its category pages
///   (`/projects/programming`, `/projects/ai`, `/projects/ui-ux`, …);
/// * the page is a client-rendered SPA: the HTML we receive contains only
///   «در حال بارگذاری» plus the static SEO copy, and the project grid is
///   filled from an internal API that is not publicly documented;
/// * when the grid has nothing to show, the site itself renders
///   «پروژه برای نمایش وجود ندارد».
///
/// Because of the above there is nothing to parse from the HTML: a silent
/// empty list would look like "no project matched" while the site may well be
/// full of projects, so this source reports an honest, explicit status
/// instead of guessing selectors or, worse, inventing rows.
class KayaScraper extends BaseScraper {
  KayaScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'کایا',
          sourceKey: 'kaya',
          seedUrls: const <String>[
            'https://kaya.ir/projects',
            'https://kaya.ir/projects/programming',
            'https://kaya.ir/projects/ai',
          ],
          supportsServerSearch: false,
        );

  static const List<String> _jsOnlyMarkers = <String>[
    'در حال بارگذاری',
    '__NEXT_DATA__',
    'id="__next"',
  ];

  @override
  List<FreelanceProject> parse(String html, String pageUrl) {
    // No project row is server rendered; do not pretend an empty answer.
    throw const ScrapeUnavailableException(
      'کایا فهرست پروژه‌ها را فقط با اجرای جاوااسکریپت نمایش می‌دهد و نسخهٔ وب '
      'هیچ پروژه‌ای در HTML ندارد؛ برای دیدن پروژه‌های دلاری کایا صفحهٔ آن را '
      'در مرورگر باز کنید.',
      details: 'kaya listing is client-rendered, no JSON endpoint is public',
    );
  }

  /// Kept for the diagnostics sheet / future JSON endpoint support.
  bool looksClientRendered(String html) {
    final lower = html.toLowerCase();
    return _jsOnlyMarkers.any((marker) => lower.contains(marker.toLowerCase()));
  }
}
