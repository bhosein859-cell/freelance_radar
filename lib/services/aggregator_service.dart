import '../models/project_model.dart';
import '../scrapers/anjammidam_scraper.dart';
import '../scrapers/base_scraper.dart';
import '../scrapers/cafeprozhe_scraper.dart';
import '../scrapers/hamiworks_scraper.dart';
import '../scrapers/karlancer_scraper.dart';
import '../scrapers/kaya_scraper.dart';
import '../scrapers/lancerify_scraper.dart';
import '../scrapers/parscoders_scraper.dart';
import '../scrapers/parsfreelancer_scraper.dart';
import '../scrapers/ponisha_scraper.dart';
import '../scrapers/scrape_result.dart';
import '../scrapers/typeiran_scraper.dart';

/// Result of one "refresh everything" cycle.
class AggregationResult {
  const AggregationResult({
    required this.projects,
    required this.results,
    required this.errors,
    this.startedAt,
    this.elapsed = Duration.zero,
  });

  /// Deduplicated, newest-first project list.
  final List<FreelanceProject> projects;

  /// Per source outcome, including ones that returned nothing.
  final List<ScrapeResult> results;

  /// Persian error messages keyed by source name (empty when all was fine).
  final Map<String, String> errors;

  final DateTime? startedAt;
  final Duration elapsed;

  bool get hasPartialFailure => errors.isNotEmpty;

  bool get hasAnyProject => projects.isNotEmpty;

  /// Sources that were blocked by anti-bot protection.
  List<ScrapeResult> get blockedSources =>
      results.where((result) => result.status == ScrapeStatus.blocked).toList(growable: false);

  ScrapeResult? resultFor(String sourceKey) {
    for (final result in results) {
      if (result.sourceKey == sourceKey) return result;
    }
    return null;
  }
}

/// Fans out to every enabled source, keeps partial successes and never
/// propagates a single source's failure to the caller.
class AggregatorService {
  AggregatorService({
    List<BaseScraper>? scrapers,
    this.concurrency = 2,
    this.perSourceTimeout = const Duration(seconds: 45),
  }) : scrapers = List<BaseScraper>.unmodifiable(scrapers ??
            <BaseScraper>[
              KarlancerScraper(),
              PonishaScraper(),
              ParscodersScraper(),
              LancerifyScraper(),
              ParsFreelancerScraper(),
              TypeiranScraper(),
              CafeProzheScraper(),
              AnjammidamScraper(),
              KayaScraper(),
              HamiWorksScraper(),
            ]);

  final List<BaseScraper> scrapers;

  /// How many sources are hit at the same time. Two keeps the app polite
  /// and avoids tripping rate limits on slow mobile connections.
  final int concurrency;

  /// Absolute ceiling per source, on top of the HTTP level timeouts.
  final Duration perSourceTimeout;

  List<String> get availablePlatforms =>
      scrapers.map((scraper) => scraper.platform).toList(growable: false);

  List<String> get availableKeys =>
      scrapers.map((scraper) => scraper.sourceKey).toList(growable: false);

  Future<AggregationResult> fetchAll({
    String? keyword,
    List<String>? platforms,
    Set<String> knownIds = const <String>{},
  }) async {
    final started = DateTime.now();
    final keywordTrimmed = keyword?.trim() ?? '';
    final enabled = scrapers
        .where((scraper) => platforms == null || platforms.contains(scraper.platform))
        .toList(growable: false);

    if (enabled.isEmpty) {
      return AggregationResult(
        projects: const <FreelanceProject>[],
        results: const <ScrapeResult>[],
        errors: const <String, String>{},
        startedAt: started,
        elapsed: DateTime.now().difference(started),
      );
    }

    final results = <ScrapeResult>[];
    final queue = <BaseScraper>[...enabled];
    final batches = <Future<void>>[];

    Future<void> drain() async {
      while (queue.isNotEmpty) {
        final scraper = queue.removeAt(0);
        results.add(await _runOne(scraper, keywordTrimmed));
      }
    }

    final workers = concurrency.clamp(1, enabled.length).toInt();
    for (var i = 0; i < workers; i++) {
      batches.add(drain());
    }
    await Future.wait(batches);

    // Preserve the configured source order for a stable UI.
    results.sort(
      (a, b) => availableKeys.indexOf(a.sourceKey).compareTo(availableKeys.indexOf(b.sourceKey)),
    );

    final projects = <FreelanceProject>[];
    final seenUrls = <String>{};
    final seenIds = <String>{};
    final errors = <String, String>{};

    for (final result in results) {
      if (result.hasError) errors[result.sourceName] = result.errorMessage!;
      for (final project in result.projects) {
        if (seenUrls.contains(project.url) || seenIds.contains(project.id)) continue;
        // Final safety net: never surface a navigation/legal URL even if a
        // parser regressed (see BaseScraper.isNonProjectUrl).
        final veto = result.urlFilter;
        if (veto != null && veto(project.url)) continue;
        seenUrls.add(project.url);
        seenIds.add(project.id);
        projects.add(project.isNew
            ? project
            : project.copyWith(isNew: !knownIds.contains(project.id)));
      }
    }

    projects.sort(_newestFirst);

    return AggregationResult(
      projects: List<FreelanceProject>.unmodifiable(projects),
      results: List<ScrapeResult>.unmodifiable(results),
      errors: Map<String, String>.unmodifiable(errors),
      startedAt: started,
      elapsed: DateTime.now().difference(started),
    );
  }

  Future<ScrapeResult> _runOne(BaseScraper scraper, String keyword) async {
    try {
      final result = await scraper
          .fetch(keyword: keyword.isEmpty ? null : keyword)
          .timeout(perSourceTimeout, onTimeout: () {
        return ScrapeResult.failure(
          sourceName: scraper.platform,
          sourceKey: scraper.sourceKey,
          status: ScrapeStatus.timeout,
          errorMessage: 'دریافت پروژه‌ها از ${scraper.platform} بیش از حد طول کشید '
              '(${perSourceTimeout.inSeconds} ثانیه). شبکه را بررسی کنید.',
          debugDetails: 'aggregator timeout ${perSourceTimeout.inSeconds}s',
        );
      });
      if (keyword.isEmpty || !result.isSuccess) {
        return result;
      }
      if (scraper.supportsServerSearch) {
        // Keep whatever the server returned, but make sure at least one match
        // exists. Some listings ignore an unknown query parameter, and in that
        // case showing 100 unrelated projects for a narrow search is worse
        // than filtering locally.
        final serverFiltered = _filterByKeyword(result.projects, keyword);
        if (serverFiltered.length < result.projects.length / 2) {
          return _withProjects(result, serverFiltered, 'keyword filtered locally');
        }
        return result;
      }
      // No GET search endpoint: apply the keyword locally.
      final filtered = _filterByKeyword(result.projects, keyword);
      return _withProjects(result, filtered, 'client-side keyword filter');
    } catch (error, stack) {
      // Never let one source break the refresh: surface a Persian message
      // with the exception type, and keep the stack for the diagnostics sheet.
      return ScrapeResult.failure(
        sourceName: scraper.platform,
        sourceKey: scraper.sourceKey,
        status: ScrapeStatus.unknown,
        errorMessage: 'خطای غیرمنتظره در دریافت ${scraper.platform} '
            '(${error.runtimeType}). دوباره تلاش کنید.',
        debugDetails: '$error\n${stack.toString().split('\n').take(4).join(' | ')}',
      );
    }
  }

  /// Returns [result] with a different project list, preserving metadata.
  ScrapeResult _withProjects(ScrapeResult result, List<FreelanceProject> projects, String note) =>
      ScrapeResult.successful(
        sourceName: result.sourceName,
        sourceKey: result.sourceKey,
        projects: projects,
        statusCode: result.statusCode,
        debugDetails: '${result.debugDetails ?? '-'}; $note',
        elapsed: result.elapsed,
        attemptedUrls: result.attemptedUrls,
        urlFilter: result.urlFilter,
      );

  List<FreelanceProject> _filterByKeyword(List<FreelanceProject> projects, String keyword) {
    final needles = keyword
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (needles.isEmpty) return projects;
    return projects.where((project) {
      final haystack = '${project.title} ${project.description} ${project.skills.join(' ')}'
          .toLowerCase();
      return needles.every(haystack.contains);
    }).toList(growable: false);
  }

  static int _newestFirst(FreelanceProject a, FreelanceProject b) {
    final aTime = a.postedAt;
    final bTime = b.postedAt;
    if (aTime == null && bTime == null) return a.title.compareTo(b.title);
    if (aTime == null) return 1;
    if (bTime == null) return -1;
    return bTime.compareTo(aTime);
  }
}
