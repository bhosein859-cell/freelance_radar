import 'package:flutter_test/flutter_test.dart';

import 'package:freelance_radar/models/project_model.dart';
import 'package:freelance_radar/scrapers/base_scraper.dart';
import 'package:freelance_radar/scrapers/karlancer_scraper.dart';
import 'package:freelance_radar/scrapers/parscoders_scraper.dart';
import 'package:freelance_radar/scrapers/ponisha_scraper.dart';
import 'package:freelance_radar/scrapers/scrape_result.dart';
import 'package:freelance_radar/services/aggregator_service.dart';

import 'support/mock_http.dart';

void main() {
  _honestyContractTests();

  group('ScrapeResult', () {
    test('failures carry no projects but keep status code and message', () {
      final result = ScrapeResult.failure(
        sourceName: 'پونیشا',
        sourceKey: 'ponisha',
        status: ScrapeStatus.blocked,
        statusCode: 403,
        errorMessage: 'پونیشا درخواست را مسدود کرد',
      );
      expect(result.projects, isEmpty);
      expect(result.statusCode, 403);
      expect(result.status, ScrapeStatus.blocked);
      expect(result.hasError, isTrue);
      expect(result.status.isFailure, isTrue);
      expect(result.errorMessage, contains('مسدود'));
    });

    test('a successful result exposes an unmodifiable project list', () {
      final project = FreelanceProject(
        id: 'p1',
        sourceKey: 'karlancer',
        sourceName: 'کارلنسر',
        title: 'طراحی لوگو',
        url: 'https://www.karlancer.com/projects/logo-1a2b3c4d5e6f',
      );
      final result = ScrapeResult.successful(
        sourceName: 'کارلنسر',
        sourceKey: 'karlancer',
        projects: <FreelanceProject>[project],
        statusCode: 200,
      );
      expect(result.projectCount, 1);
      expect(result.isSuccess, isTrue);
      expect(() => result.projects.add(project), throwsUnsupportedError);
      expect(result.toSummaryLine(), contains('success'));
    });

    test('an empty page is not a failure', () {
      final result = ScrapeResult.noMatches(sourceName: 'کارلنسر', sourceKey: 'karlancer');
      expect(result.status, ScrapeStatus.empty);
      expect(result.status.isFailure, isFalse);
      expect(result.hasError, isFalse);
    });
  });

  group('FreelanceProject', () {
    test('round-trips through JSON', () {
      final project = FreelanceProject(
        id: 'ponisha_abc',
        sourceKey: 'ponisha',
        sourceName: 'پونیشا',
        title: 'طراحی وب‌سایت فروشگاهی',
        url: 'https://ponisha.ir/project/153894/a/b',
        description: 'شرح پروژه',
        budget: '۱٬۲۰۰٬۰۰۰ تومان',
        postedAt: DateTime.utc(2025, 12, 11, 8, 30),
        skills: const <String>['سئو', 'لینک سازی'],
        proposalCount: 12,
      );
      final restored = FreelanceProject.fromJson(project.toJson());
      expect(restored.id, project.id);
      expect(restored.sourceKey, 'ponisha');
      expect(restored.sourceName, 'پونیشا');
      expect(restored.budget, project.budget);
      expect(restored.skills, project.skills);
      expect(restored.proposalCount, 12);
      expect(restored.postedAt, project.postedAt);
    });

    test('tolerates legacy payloads written with the old platform key', () {
      final restored = FreelanceProject.fromJson(<String, dynamic>{
        'id': 'x',
        'title': 't',
        'url': 'https://example.com/p/1',
        'platform': 'کارلنسر',
      });
      expect(restored.sourceName, 'کارلنسر');
      expect(restored.sourceKey, isEmpty);
    });
  });

  group('navigation filtering', () {
    test('menu, footer and legal links are rejected', () {
      final scraper = KarlancerScraper();
      expect(scraper.isNonProjectUrl('https://www.karlancer.com/about'), isTrue);
      expect(scraper.isNonProjectUrl('https://www.karlancer.com/blog/x'), isTrue);
      expect(scraper.isNonProjectUrl('https://www.karlancer.com/signin'), isTrue);
      expect(scraper.isNonProjectUrl('https://www.karlancer.com/'), isTrue);
      expect(scraper.isNonProjectUrl('https://parscoders.com/help/category/10/list/22'), isTrue);
      expect(scraper.isNonProjectUrl('https://ponisha.ir/support/new-ticket'), isTrue);
      // Real project URLs survive.
      expect(scraper.isNonProjectUrl('https://www.karlancer.com/projects/logo-206e1455o675'), isFalse);
      expect(scraper.isNonProjectUrl('https://ponisha.ir/project/153894/link-building/لینک'), isFalse);
      expect(scraper.isNonProjectUrl('https://parscoders.com/project/615785/py'), isFalse);
    });

    test('absoluteUrl drops navigation links before parsing', () {
      final scraper = PonishaScraper();
      expect(scraper.absoluteUrl('/about', 'https://ponisha.ir/'), isNull);
      expect(scraper.absoluteUrl('/rules', 'https://ponisha.ir/'), isNull);
      expect(scraper.absoluteUrl('/project/190001/x', 'https://ponisha.ir/'),
          'https://ponisha.ir/project/190001/x');
    });
  });

  group('AggregatorService', () {
    test('keeps partial successes, keeps source order, reports per-source errors', () async {
      final aggregator = AggregatorService(
        concurrency: 2,
        scrapers: <BaseScraper>[
          _StubScraper(
            platform: 'کارلنسر',
            sourceKey: 'karlancer',
            build: () => ScrapeResult.successful(
              sourceName: 'کارلنسر',
              sourceKey: 'karlancer',
              projects: <FreelanceProject>[
                FreelanceProject(
                  id: 'k1',
                  sourceKey: 'karlancer',
                  sourceName: 'کارلنسر',
                  title: 'طراحی لوگو',
                  url: 'https://www.karlancer.com/projects/logo-1a2b3c4d5e6f',
                  postedAt: DateTime.utc(2025, 12, 10),
                ),
              ],
            ),
          ),
          _StubScraper(
            platform: 'پونیشا',
            sourceKey: 'ponisha',
            build: () => ScrapeResult.failure(
              sourceName: 'پونیشا',
              sourceKey: 'ponisha',
              status: ScrapeStatus.blocked,
              statusCode: 403,
              errorMessage: 'مسدود شد',
            ),
          ),
          _StubScraper(
            platform: 'پارس‌کدرز',
            sourceKey: 'parscoders',
            build: () => throw StateError('boom'),
          ),
        ],
      );

      final result = await aggregator.fetchAll();

      expect(result.projects, hasLength(1));
      expect(result.errors.keys, containsAll(<String>['پونیشا', 'پارس‌کدرز']));
      expect(result.blockedSources.single.sourceKey, 'ponisha');
      expect(result.results.map((value) => value.sourceKey),
          <String>['karlancer', 'ponisha', 'parscoders']);
      expect(result.hasPartialFailure, isTrue);
    });

    test('sorts newest first and removes duplicates', () async {
      final older = FreelanceProject(
        id: 'a',
        sourceKey: 'karlancer',
        sourceName: 'کارلنسر',
        title: 'قدیمی',
        url: 'https://www.karlancer.com/projects/old-1a2b3c4d5e6f',
        postedAt: DateTime.utc(2025, 12, 1),
      );
      final newer = FreelanceProject(
        id: 'b',
        sourceKey: 'karlancer',
        sourceName: 'کارلنسر',
        title: 'جدید',
        url: 'https://www.karlancer.com/projects/new-1a2b3c4d5e6f',
        postedAt: DateTime.utc(2025, 12, 10),
      );
      final aggregator = AggregatorService(
        scrapers: <BaseScraper>[
          _StubScraper(
            platform: 'کارلنسر',
            sourceKey: 'karlancer',
            build: () => ScrapeResult.successful(
              sourceName: 'کارلنسر',
              sourceKey: 'karlancer',
              projects: <FreelanceProject>[older, newer, newer],
            ),
          ),
          _StubScraper(
            platform: 'پونیشا',
            sourceKey: 'ponisha',
            build: () => ScrapeResult.noMatches(sourceName: 'پونیشا', sourceKey: 'ponisha'),
          ),
        ],
      );

      final result = await aggregator.fetchAll(platforms: <String>['کارلنسر']);
      expect(result.projects, hasLength(2));
      expect(result.projects.first.title, 'جدید');
      expect(result.results, hasLength(1));
    });

    test('marks projects that are not in knownIds as new', () async {
      final known = FreelanceProject(
        id: 'known',
        sourceKey: 'karlancer',
        sourceName: 'کارلنسر',
        title: 'دیده‌شده',
        url: 'https://www.karlancer.com/projects/known-1a2b3c4d5e6f',
      );
      final fresh = FreelanceProject(
        id: 'fresh',
        sourceKey: 'karlancer',
        sourceName: 'کارلنسر',
        title: 'تازه',
        url: 'https://www.karlancer.com/projects/fresh-1a2b3c4d5e6f',
      );
      final aggregator = AggregatorService(
        scrapers: <BaseScraper>[
          _StubScraper(
            platform: 'کارلنسر',
            sourceKey: 'karlancer',
            build: () => ScrapeResult.successful(
              sourceName: 'کارلنسر',
              sourceKey: 'karlancer',
              projects: <FreelanceProject>[known, fresh],
            ),
          ),
        ],
      );

      final result = await aggregator.fetchAll(knownIds: <String>{'known'});
      expect(result.projects.firstWhere((p) => p.id == 'fresh').isNew, isTrue);
      expect(result.projects.firstWhere((p) => p.id == 'known').isNew, isFalse);
    });

    test('drops navigation URLs even if a parser lets them through', () async {
      final aggregator = AggregatorService(
        scrapers: <BaseScraper>[
          _StubScraper(
            platform: 'کارلنسر',
            sourceKey: 'karlancer',
            build: () => ScrapeResult.successful(
              sourceName: 'کارلنسر',
              sourceKey: 'karlancer',
              projects: <FreelanceProject>[
                FreelanceProject(
                  id: 'nav',
                  sourceKey: 'karlancer',
                  sourceName: 'کارلنسر',
                  title: 'قوانین و مقررات',
                  url: 'https://www.karlancer.com/rules',
                ),
              ],
              urlFilter: KarlancerScraper().isNonProjectUrl,
            ),
          ),
        ],
      );
      final result = await aggregator.fetchAll();
      expect(result.projects, isEmpty);
    });

    test('applies the keyword locally when a source cannot search server side', () async {
      final aggregator = AggregatorService(
        scrapers: <BaseScraper>[
          _StubScraper(
            platform: 'پارس‌کدرز',
            sourceKey: 'parscoders',
            supportsServerSearch: false,
            build: () => ScrapeResult.successful(
              sourceName: 'پارس‌کدرز',
              sourceKey: 'parscoders',
              projects: <FreelanceProject>[
                FreelanceProject(
                  id: 'py',
                  sourceKey: 'parscoders',
                  sourceName: 'پارس‌کدرز',
                  title: 'پروژه پایتون',
                  url: 'https://parscoders.com/project/615785/py',
                ),
                FreelanceProject(
                  id: 'php',
                  sourceKey: 'parscoders',
                  sourceName: 'پارس‌کدرز',
                  title: 'پروژه پی‌اچ‌پی',
                  url: 'https://parscoders.com/project/615786/php',
                ),
              ],
            ),
          ),
        ],
      );

      final result = await aggregator.fetchAll(keyword: 'پایتون');
      expect(result.projects, hasLength(1));
      expect(result.projects.single.title, contains('پایتون'));
    });
  });

  group('Karlancer scraper', () {
    final scraper = KarlancerScraper();

    test('only accepts real project detail URLs', () {
      expect(scraper.isProjectUrl('https://www.karlancer.com/projects/طراحی-لوگو-206e1455o675'), isTrue);
      expect(scraper.isProjectUrl('https://www.karlancer.com/projects/2w6o0mr348ne'), isTrue);
      expect(scraper.isProjectUrl('https://www.karlancer.com/search'), isFalse);
      expect(scraper.isProjectUrl('https://www.karlancer.com/projects'), isFalse);
      expect(scraper.isProjectUrl('https://example.com/projects/x-206e1455o675'), isFalse);
    });

    test('throws instead of inventing projects when markup is unknown', () {
      expect(
        () => scraper.parse('<html><body><p>سلام</p></body></html>', 'https://www.karlancer.com/search'),
        throwsA(isA<ScrapeParseException>()),
      );
    });

    test('an explicit "no results" page returns an empty list', () {
      final projects = scraper.parse(
        '<html><body><h1>پروژه‌ای یافت نشد</h1></body></html>',
        'https://www.karlancer.com/search',
      );
      expect(projects, isEmpty);
    });

    test('forwards the keyword through the q parameter', () {
      expect(scraper.keywordParameter, 'q');
      final urls = scraper.buildListingUrls(keyword: 'لوگو');
      expect(urls, isNotEmpty);
      expect(urls.first, contains('q='));
      expect(Uri.decodeFull(urls.first), contains('لوگو'));
      expect(scraper.withKeyword('https://www.karlancer.com/search', 'لوگو'),
          contains('q='));
    });
  });

  group('Ponisha scraper', () {
    final scraper = PonishaScraper();

    test('recognises project URLs by numeric id', () {
      expect(scraper.isProjectUrl('https://ponisha.ir/project/153894/a/b'), isTrue);
      expect(scraper.isProjectUrl('https://ponisha.ir/project/177168'), isTrue);
      expect(scraper.isProjectUrl('https://ponisha.ir/search/projects'), isFalse);
      expect(scraper.isProjectUrl('https://ponisha.ir/blog/x'), isFalse);
    });

    test('uses the query parameter for keyword search', () {
      expect(scraper.keywordParameter, 'query');
      expect(scraper.buildListingUrls(keyword: 'سئو').first, contains('query='));
      // Extra whitespace is collapsed, not sent verbatim.
      expect(Uri.decodeFull(scraper.withKeyword('https://ponisha.ir/search/projects', '  سئو  ')),
          endsWith('query=سئو'));
    });
  });

  group('Parscoders scraper', () {
    final scraper = ParscodersScraper();

    test('recognises project URLs and ignores skill listing pages', () {
      expect(scraper.isProjectUrl('https://parscoders.com/project/615785/x'), isTrue);
      expect(scraper.isProjectUrl('https://parscoders.com/project/615785'), isTrue);
      expect(scraper.isProjectUrl('https://parscoders.com/project/skills/website-design'), isFalse);
      expect(scraper.isProjectUrl('https://parscoders.com/'), isFalse);
    });

    test('searches through the listing search parameter', () {
      expect(scraper.supportsServerSearch, isTrue);
      expect(scraper.keywordParameter, 'search');
      final withKeyword = scraper.buildListingUrls(keyword: 'پایتون');
      expect(withKeyword.first, contains('search='));
      // The AJAX listing fragment stays the first candidate source.
      expect(scraper.seedUrls.first, contains('/project/ajax/project-search'));
    });

    test('the AJAX listing endpoint is not mistaken for a project page', () {
      expect(
        scraper.isProjectUrl('https://parscoders.com/project/ajax/project-search?page=2'),
        isFalse,
      );
    });
  });

  group('HTTP failure mapping (canned responses, no real network)', () {
    test('Cloudflare interstitial -> blocked, no projects', () async {
      final scraper = PonishaScraper(
        client: dioWith(<String, MockResponse>{
          'https://ponisha.ir/search/projects': const MockResponse(
            body: '<html><head><title>Just a moment...</title></head>'
                '<body>Checking your browser before accessing ponisha.ir</body></html>',
            headers: <String, List<String>>{'cf-ray': <String>['8a1b2c3d4e5f']},
          ),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.projects, isEmpty);
      expect(result.status, ScrapeStatus.blocked);
      expect(result.errorMessage, contains('مسدود'));
      expect(result.errorMessage, contains('Cloudflare'));
    });

    test('ArvanCloud challenge -> blocked', () async {
      final scraper = KarlancerScraper(
        client: dioWith(<String, MockResponse>{
          'https://www.karlancer.com/search': const MockResponse(
            body: '<html><body>محافظت‌شده توسط arvancloud</body></html>',
            statusCode: 403,
            headers: <String, List<String>>{'server': <String>['ArvanCloud']},
          ),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.status, ScrapeStatus.blocked);
      expect(result.projects, isEmpty);
      expect(result.errorMessage, contains('آروان'));
    });

    test('404 -> notFound with the HTTP code', () async {
      final scraper = ParscodersScraper(
        client: dioWith(<String, MockResponse>{
          'https://parscoders.com/': const MockResponse(body: '<html>404</html>', statusCode: 404),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.status, ScrapeStatus.notFound);
      expect(result.statusCode, 404);
      expect(result.projects, isEmpty);
    });

    test('429 -> rateLimited', () async {
      final scraper = ParscodersScraper(
        client: dioWith(<String, MockResponse>{
          'https://parscoders.com/': const MockResponse(
            body: '<html>slow down</html>',
            statusCode: 429,
          ),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.status, ScrapeStatus.rateLimited);
      expect(result.statusCode, 429);
      expect(result.errorMessage, contains('429'));
    });

    test('500 -> serverError', () async {
      final scraper = PonishaScraper(
        client: dioWith(<String, MockResponse>{
          'https://ponisha.ir/search/projects': const MockResponse(
            body: '<html>oops</html>',
            statusCode: 500,
          ),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.status, ScrapeStatus.serverError);
      expect(result.statusCode, 500);
    });

    test('connection failure -> networkError', () async {
      final scraper = PonishaScraper(
        client: dioWith(const <String, MockResponse>{}),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.status, ScrapeStatus.networkError);
      expect(result.projects, isEmpty);
    });

    test('unrecognised markup -> parseError, never fabricated data', () async {
      final scraper = KarlancerScraper(
        client: dioWith(<String, MockResponse>{
          'https://www.karlancer.com/search': const MockResponse(
            body: '<html><body><div>new layout without links</div></body></html>',
          ),
        }),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(result.projects, isEmpty);
      expect(result.status, ScrapeStatus.parseError);
      expect(result.errorMessage, contains('ساختار'));
    });

    test('a 404 on the first listing URL falls through to the next candidate', () async {
      final adapter = CannedHttpAdapter(<String, MockResponse>{
        'https://parscoders.com/project/list': const MockResponse(
          body: '<html><body>nothing here either</body></html>',
          statusCode: 404,
        ),
        'https://parscoders.com/': const MockResponse(body: '<html>404</html>', statusCode: 404),
      });
      final scraper = ParscodersScraper(
        client: dioWith(const <String, MockResponse>{}, adapter: adapter),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();
      expect(adapter.requests, hasLength(2));
      expect(result.attemptedUrls, containsAll(scraper.seedUrls));
      expect(result.status, ScrapeStatus.notFound);
    });

    test('a blocked host is not retried on the alternate path', () async {
      final adapter = CannedHttpAdapter(<String, MockResponse>{
        'https://www.karlancer.com/search': const MockResponse(
          body: '<html>arvancloud</html>',
          statusCode: 403,
        ),
      });
      final scraper = KarlancerScraper(
        client: dioWith(const <String, MockResponse>{}, adapter: adapter),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      await scraper.fetch();
      expect(adapter.requests, hasLength(1));
    });
  });
}

class _StubScraper extends BaseScraper {
  _StubScraper({
    required String platform,
    required String sourceKey,
    required ScrapeResult Function() build,
    bool supportsServerSearch = true,
  })  : _build = build,
        super(
          platform: platform,
          sourceKey: sourceKey,
          seedUrls: const <String>['https://example.com'],
          supportsServerSearch: supportsServerSearch,
        );

  @override
  List<String> buildListingUrls({String? keyword}) => seedUrls;

  // Return the canned result without touching the network: the aggregator's
  // keyword/filter logic is what these tests exercise.
  @override
  Future<ScrapeResult> fetch({String? keyword}) async => _build();

  final ScrapeResult Function() _build;

  @override
  List<FreelanceProject> parse(String html, String pageUrl) => const <FreelanceProject>[];

  @override
  Future<ScrapeResult> fetch({String? keyword}) async => _build();
}

/// Verifies that every failure path is reported honestly: correct status,
/// HTTP code, a Persian message, and **zero** projects.
void _honestyContractTests() {
  group('Anti-mock contract', () {
    test('no failure result ever carries projects', () {
      final statuses = ScrapeStatus.values.where((status) => status.isFailure);
      for (final status in statuses) {
        final result = ScrapeResult.failure(
          sourceName: 'منبع',
          sourceKey: 'key',
          status: status,
          statusCode: 418,
          errorMessage: 'خطا',
        );
        expect(result.projects, isEmpty);
        expect(result.status, status);
        expect(result.statusCode, 418);
        expect(result.errorMessage, isNotEmpty);
        expect(result.status.persianLabel, isNotEmpty);
      }
    });
  });
}
