import '../models/project_model.dart';
import '../scrapers/base_scraper.dart';
import '../scrapers/karlancer_scraper.dart';
import '../scrapers/parscoders_scraper.dart';
import '../scrapers/ponisha_scraper.dart';

class AggregationResult {
  const AggregationResult({required this.projects, required this.errors});
  final List<ProjectModel> projects;
  final Map<String, String> errors;
}

class AggregatorService {
  final List<BaseScraper> _scrapers = [
    KarlancerScraper(),
    PonishaScraper(),
    ParscodersScraper(),
  ];

  Future<AggregationResult> fetchAll({String? keyword, List<String>? platforms}) async {
    final enabled = platforms == null ? _scrapers : _scrapers.where((s) => platforms.contains(s.platform)).toList();
    final outcomes = await Future.wait(enabled.map((scraper) async {
      try {
        return (scraper.platform, await scraper.fetch(keyword: keyword), null as String?);
      } catch (error) {
        return (scraper.platform, <ProjectModel>[], error.toString());
      }
    }));
    final projects = <ProjectModel>[];
    final errors = <String, String>{};
    final urls = <String>{};
    for (final outcome in outcomes) {
      projects.addAll(outcome.$2.where((project) => urls.add(project.url)));
      if (outcome.$3 != null) errors[outcome.$1] = outcome.$3!;
    }
    projects.sort((a, b) => (b.postedAt ?? DateTime(2000)).compareTo(a.postedAt ?? DateTime(2000)));
    return AggregationResult(projects: projects, errors: errors);
  }
}
