import '../models/project_model.dart';
import 'base_scraper.dart';
import 'support/flat_listing_parser.dart';

/// Dedicated scraper for **پارس‌فریلنسر / parsfreelancer.com**.
///
/// Site facts this parser relies on:
/// * the public listing answers on `https://parsfl.ir/search-projects`
///   (the old `parsfreelancer.com` / `/projects` paths do not answer);
/// * detail links are `https://parsfl.ir/project/<persian-slug>`, i.e. they
///   carry **no numeric id** — the slug itself is stable, so the canonical URL
///   is used as the key;
/// * `https://parsfl.ir/project-cat/<category>` are category pages,
///   `/Proposal/Create/...` is the proposal action, `/freelancer` and
///   `/work-guide` are marketing pages — all vetoed below;
/// * the card markup is the Getlancer template shared with لنسریفای: relative
///   time, title, snippet, skill chips (`/projects/<skill>`), then
///   «بودجه … تومان»، «مهلت تحویل … روز»، «پیشنهادها … نفر».
class ParsFreelancerScraper extends BaseScraper {
  ParsFreelancerScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'پارس‌فریلنسر',
          sourceKey: 'parsfreelancer',
          seedUrls: const <String>[
            'https://parsfl.ir/search-projects',
          ],
          supportsServerSearch: false,
        );

  /// Hosts that serve the same listing (the old domain still redirects).
  static const Set<String> _hosts = <String>{
    'parsfl.ir',
    'parsfreelancer.com',
    'parsfreelancer.ir',
    'www.parsfl.ir',
  };

  static const Set<String> _nonDetailSegments = <String>{
    'project-cat',
    'projects',
    'proposal',
    'proposals',
    'post-project',
    'create',
    'freelancer',
    'work-guide',
    'blog',
    'about',
    'faq',
    'terms',
    'pricing',
  };

  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (!_hosts.contains(uri.host.toLowerCase())) return false;
    final segments = uri.pathSegments;
    if (segments.length != 2) return false;
    if (segments.first != 'project') return false;
    return !_nonDetailSegments.contains(segments[1].toLowerCase());
  }

  @override
  List<FreelanceProject> parse(String html, String pageUrl) => FlatListingParser(
        scraper: this,
        html: html,
        pageUrl: pageUrl,
        isProjectUrl: isProjectUrl,
        rejectUrl: (url) => url.toLowerCase().contains('/proposal/'),
        skillsOf: (card) {
          final skills = <String>[];
          for (final link in card.querySelectorAll('a[href*="/projects/"]')) {
            final value = textOf(link);
            if (value.isEmpty || value.length > 45) continue;
            if (skills.contains(value)) continue;
            skills.add(value);
            if (skills.length >= 6) break;
          }
          return skills;
        },
      ).parse();
}
