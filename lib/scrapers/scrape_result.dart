import '../models/project_model.dart';

/// Outcome of a single source scrape.
///
/// The status exists so the UI can distinguish "the site simply has no
/// matching project right now" from "the request was blocked / failed",
/// without ever inventing placeholder projects.
enum ScrapeStatus {
  /// The page loaded and at least one project was parsed.
  success,

  /// The page loaded, but no project matched (nothing is wrong).
  empty,

  /// Anti-bot protection (Cloudflare, ArvanCloud, CAPTCHA, JS challenge).
  blocked,

  /// The source asked us to slow down (HTTP 429).
  rateLimited,

  /// The listing path no longer exists (HTTP 404/410).
  notFound,

  /// The source refused access (HTTP 401/403 without a bot challenge).
  forbidden,

  /// The source returned a server error (HTTP 5xx).
  serverError,

  /// Connection or read timeout.
  timeout,

  /// DNS / TLS / socket level failure.
  networkError,

  /// The HTML was fetched but did not contain the expected structure.
  parseError,

  /// The domain is dead, parked, or hijacked and no longer serves the project
  /// list (it may redirect to an unrelated, possibly malicious, host).
  unavailable,

  /// Anything not covered above.
  unknown;

  /// `true` when the scrape produced no usable data *because something
  /// went wrong* (as opposed to [ScrapeStatus.empty]).
  bool get isFailure => this != ScrapeStatus.success && this != ScrapeStatus.empty;

  /// Short Persian label used in the diagnostics sheet.
  String get persianLabel => switch (this) {
        ScrapeStatus.success => 'موفق',
        ScrapeStatus.empty => 'بدون نتیجه',
        ScrapeStatus.blocked => 'مسدود توسط ضدربات',
        ScrapeStatus.rateLimited => 'محدودیت تعداد درخواست',
        ScrapeStatus.notFound => 'نشانی پیدا نشد',
        ScrapeStatus.forbidden => 'دسترسی رد شد',
        ScrapeStatus.serverError => 'خطای سرور',
        ScrapeStatus.timeout => 'پایان مهلت',
        ScrapeStatus.networkError => 'خطای شبکه',
        ScrapeStatus.parseError => 'ساختار صفحه ناشناخته',
        ScrapeStatus.unavailable => 'دامنه در دسترس نیست',
        ScrapeStatus.unknown => 'خطای نامشخص',
      };
}

/// Immutable description of what a source returned.
///
/// Exactly one of [projects] / [errorMessage] is populated: a failed scrape
/// always carries an empty project list plus an accurate Persian message and
/// the HTTP status code, never mock data.
class ScrapeResult {
  ScrapeResult({
    required this.sourceName,
    required this.projects,
    this.sourceKey = '',
    this.statusCode,
    this.errorMessage,
    this.debugDetails,
    DateTime? timestamp,
    this.status = ScrapeStatus.success,
    this.elapsed = Duration.zero,
    this.attemptedUrls = const <String>[],
    this.urlFilter,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Persian display name of the source, e.g. `کارلنسر`.
  final String sourceName;

  /// Machine key, e.g. `karlancer`.
  final String sourceKey;

  /// Parsed projects. Always empty when [errorMessage] is set.
  final List<FreelanceProject> projects;

  /// HTTP status of the final response, when a response was received.
  final int? statusCode;

  /// Clear Persian message shown to the user when the scrape failed.
  final String? errorMessage;

  /// Short technical hint for diagnostics (exception type, URL, markers).
  final String? debugDetails;

  final DateTime timestamp;

  final ScrapeStatus status;

  final Duration elapsed;

  /// Every URL that was tried, in order. Handy when a source moves its
  /// listing page to a new path.
  final List<String> attemptedUrls;

  /// Optional veto used by the aggregator to drop navigation/legal URLs.
  /// Returns `true` when a URL must **not** be treated as a project.
  final bool Function(String url)? urlFilter;

  bool get isSuccess => status == ScrapeStatus.success;

  bool get hasError => errorMessage != null && errorMessage!.trim().isNotEmpty;

  int get projectCount => projects.length;

  factory ScrapeResult.successful({
    required String sourceName,
    required String sourceKey,
    required List<FreelanceProject> projects,
    int? statusCode,
    Duration elapsed = Duration.zero,
    List<String> attemptedUrls = const <String>[],
    String? debugDetails,
    DateTime? timestamp,
    bool Function(String url)? urlFilter,
  }) =>
      ScrapeResult(
        sourceName: sourceName,
        sourceKey: sourceKey,
        projects: List<FreelanceProject>.unmodifiable(projects),
        statusCode: statusCode,
        debugDetails: debugDetails,
        status: ScrapeStatus.success,
        elapsed: elapsed,
        attemptedUrls: attemptedUrls,
        timestamp: timestamp,
        urlFilter: urlFilter,
      );

  /// Empty, successful page with nothing to show (not an error).
  factory ScrapeResult.noMatches({
    required String sourceName,
    required String sourceKey,
    int? statusCode,
    String? debugDetails,
    Duration elapsed = Duration.zero,
    List<String> attemptedUrls = const <String>[],
    DateTime? timestamp,
    bool Function(String url)? urlFilter,
  }) =>
      ScrapeResult(
        sourceName: sourceName,
        sourceKey: sourceKey,
        projects: const <FreelanceProject>[],
        statusCode: statusCode,
        debugDetails: debugDetails,
        status: ScrapeStatus.empty,
        urlFilter: urlFilter,
        elapsed: elapsed,
        attemptedUrls: attemptedUrls,
        timestamp: timestamp,
      );

  /// Hard failure: no projects, a Persian explanation and the status code.
  factory ScrapeResult.failure({
    required String sourceName,
    required String sourceKey,
    required ScrapeStatus status,
    required String errorMessage,
    int? statusCode,
    String? debugDetails,
    Duration elapsed = Duration.zero,
    List<String> attemptedUrls = const <String>[],
    DateTime? timestamp,
  }) =>
      ScrapeResult(
        sourceName: sourceName,
        sourceKey: sourceKey,
        projects: const <FreelanceProject>[],
        statusCode: statusCode,
        errorMessage: errorMessage,
        debugDetails: debugDetails,
        status: status == ScrapeStatus.success || status == ScrapeStatus.empty
            ? ScrapeStatus.unknown
            : status,
        elapsed: elapsed,
        attemptedUrls: attemptedUrls,
        timestamp: timestamp,
      );

  /// One line summary used for logging and the diagnostics screen.
  String toSummaryLine() {
    final buffer = StringBuffer()
      ..write('[')
      ..write(sourceKey.isEmpty ? sourceName : sourceKey)
      ..write('] ')
      ..write(status.name);
    if (statusCode != null) buffer.write(' HTTP $statusCode');
    buffer.write(' projects=${projects.length}');
    buffer.write(' in ${elapsed.inMilliseconds}ms');
    if (errorMessage != null) buffer.write(' error="$errorMessage"');
    if (debugDetails != null) buffer.write(' debug="$debugDetails"');
    return buffer.toString();
  }

  @override
  String toString() => 'ScrapeResult(${toSummaryLine()})';
}
