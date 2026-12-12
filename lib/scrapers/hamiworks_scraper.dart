import '../models/project_model.dart';
import 'base_scraper.dart';

/// Dedicated scraper for **حامی‌ورکس / hamiworks.com**.
///
/// The domain used to host a project board (`/projects/search-projects`) but
/// is now compromised: it redirects visitors to an unrelated gambling site.
/// The network layer refuses to parse a foreign redirect
/// (`isForeignRedirect`), and this source additionally reports the situation
/// explicitly so the app never shows spam and never claims "no projects".
///
/// It is registered as a disabled-by-default source: the chip exists, the
/// status sheet explains the reason, and re-enabling it is a one-line change
/// once the domain is back to serving a real listing.
class HamiWorksScraper extends BaseScraper {
  HamiWorksScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'حامی‌ورکس',
          sourceKey: 'hamiworks',
          seedUrls: const <String>[
            'https://hamiworks.com/projects/search-projects',
          ],
          supportsServerSearch: false,
        );

  @override
  List<FreelanceProject> parse(String html, String pageUrl) {
    throw const ScrapeUnavailableException(
      'دامنهٔ حامی‌ورکس دیگر فهرست پروژه ندارد و بازدیدکنندگان را به یک سایت '
      'نامرتبط هدایت می‌کند؛ این منبع غیرفعال شده تا محتوای نامعتبر نمایش داده نشود.',
      details: 'hamiworks.com is hijacked (redirects to foreign host)',
    );
  }
}
