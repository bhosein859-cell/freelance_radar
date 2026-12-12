import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'scrape_result.dart';
import 'support/http_adapter.dart';

/// Signals a site specific parse failure. Site parsers throw this when the
/// page was downloaded but its structure is no longer recognisable.
class ScrapeParseException implements Exception {
  const ScrapeParseException(this.message, {this.details});

  final String message;
  final String? details;

  @override
  String toString() => 'ScrapeParseException: $message${details == null ? '' : ' ($details)'}';
}

/// Signals that the site is reachable but structurally cannot provide a
/// public project list (dead/hijacked domain, JavaScript-only listing, a
/// marketplace that only publishes ready-made services).
///
/// The parser throws this with an accurate Persian explanation so the UI can
/// say *why* the source is empty instead of pretending it found nothing.
class ScrapeUnavailableException implements Exception {
  const ScrapeUnavailableException(this.message, {this.details});

  final String message;
  final String? details;

  @override
  String toString() => 'ScrapeUnavailableException: $message';
}

/// Signals an anti-bot wall (Cloudflare, ArvanCloud, CAPTCHA, JS challenge).
class BotProtectionException implements Exception {
  const BotProtectionException({
    required this.provider,
    this.statusCode,
    this.details,
  });

  /// `cloudflare`, `arvancloud`, `captcha` or `challenge`.
  final String provider;
  final int? statusCode;
  final String? details;

  @override
  String toString() => 'BotProtectionException($provider, http=$statusCode)';
}

/// Everything a site scraper needs from the network layer.
///
/// **This class must stay free of site specific scraping logic.** Each
/// source implements its own `parse` method and only borrows:
/// * a browser-like [Dio] client with sane timeouts / retries,
/// * challenge and error classification,
/// * small DOM helpers ([firstText], [pickText], ...),
/// * [FreelanceProject] construction with stable ids.
abstract class BaseScraper {
  BaseScraper({
    required this.platform,
    required this.sourceKey,
    required List<String> seedUrls,
    Dio? client,
    this.requestTimeout = const Duration(seconds: 22),
    this.maxAttempts = 2,
    this.minInterval = const Duration(milliseconds: 400),
    this.supportsServerSearch = true,
  })  : seedUrls = List<String>.unmodifiable(seedUrls),
        _dio = client ?? _buildClient(requestTimeout);

  /// Persian display name, e.g. `کارلنسر`.
  final String platform;

  /// Machine key, e.g. `karlancer`.
  final String sourceKey;

  /// Listing URLs, tried in order until one answers. First entry is the
  /// canonical/best known listing path.
  final List<String> seedUrls;

  final Duration requestTimeout;

  /// Total attempts per URL for *retryable* failures only (timeouts, 5xx,
  /// connection resets). 4xx and bot challenges are never retried blindly.
  final int maxAttempts;

  /// Minimum delay between consecutive requests to the same host. Keeps
  /// personal-use scraping polite.
  final Duration minInterval;

  /// Whether [buildListingUrls] forwards the keyword to the site itself.
  /// When `false` the aggregator filters the fetched list locally.
  final bool supportsServerSearch;

  final Dio _dio;

  final Map<String, DateTime> _lastRequestAt = <String, DateTime>{};

  /// Default parser: implemented by every site scraper. It receives the raw
  /// HTML and the final (redirect-resolved) URL.
  List<FreelanceProject> parse(String html, String pageUrl);

  /// Query parameter each marketplace uses for keyword search.
  ///
  /// * کارلنسر — `q` (`/search?q=لوگو`)
  /// * پونیشا — `query` (`/search/projects?query=لوگو`)
  /// * پارس‌کدرز — `search` on the listing (`/?search=لوگو`); its advanced
  ///   search form is a POST, so the aggregator still filters client side.
  String get keywordParameter => 'q';

  /// Keyword value after marketplace-specific normalisation (the default
  /// trims only, which all three sites accept).
  String keywordValue(String keyword) => keyword.trim();

  /// Listing URLs for this source, including the keyword when supported.
  ///
  /// When [supportsServerSearch] is `false` the keyword is *not* appended:
  /// the aggregator filters the fetched page locally instead, which avoids
  /// sending a query the site would ignore (or answering with an error).
  List<String> buildListingUrls({String? keyword}) {
    final trimmed = keyword?.trim() ?? '';
    if (trimmed.isEmpty || !supportsServerSearch) return seedUrls;
    final value = keywordValue(trimmed);
    if (value.isEmpty) return seedUrls;
    return seedUrls
        .map((url) => appendQuery(url, keywordParameter, value))
        .toList(growable: false);
  }

  /// Compatibility helper: returns [url] with this source's keyword
  /// parameter applied (used by tests and by custom listing builders).
  String withKeyword(String url, String keyword) {
    final value = keywordValue(keyword);
    if (value.isEmpty) return url;
    return appendQuery(url, keywordParameter, value);
  }

  /// Whether another listing path is worth trying after [reason].
  ///
  /// Only a missing path (404/410) justifies walking to the next candidate:
  /// that is exactly how a marketplace relocation looks. A blocked, throttled,
  /// unreachable or differently-structured page is not retried, because a
  /// second request would either deepen the block or waste a round trip.
  bool shouldTryNextCandidate(ScrapeStatus reason) {
    switch (reason) {
      case ScrapeStatus.notFound:
        return true;
      case ScrapeStatus.parseError:
      case ScrapeStatus.serverError:
      case ScrapeStatus.forbidden:
      case ScrapeStatus.success:
      case ScrapeStatus.empty:
      case ScrapeStatus.blocked:
      case ScrapeStatus.rateLimited:
      case ScrapeStatus.timeout:
      case ScrapeStatus.networkError:
      case ScrapeStatus.unavailable:
      case ScrapeStatus.unknown:
        return false;
    }
  }

  /// Fetches and parses this source. Never throws for network or parse
  /// problems and never fabricates projects.
  Future<ScrapeResult> fetch({String? keyword}) async {
    final started = DateTime.now();
    final attempted = <String>[];
    final candidates = buildListingUrls(keyword: keyword);

    if (candidates.isEmpty) {
      return ScrapeResult.failure(
        sourceName: platform,
        sourceKey: sourceKey,
        status: ScrapeStatus.unknown,
        errorMessage: 'نشانی فهرست پروژه‌های $platform تنظیم نشده است.',
        debugDetails: 'seedUrls is empty',
        attemptedUrls: attempted,
      );
    }

    ScrapeResult? lastFailure;
    // A "no results" answer from one path must not be overwritten by the
    // failure of the next candidate path.
    ScrapeResult? emptyResult;

    for (var index = 0; index < candidates.length; index++) {
      final url = candidates[index];
      attempted.add(url);
      final outcome = await _attempt(url);

      if (outcome is _AttemptSuccess) {
        final projects = outcome.projects;
        if (projects.isEmpty) {
          emptyResult ??= ScrapeResult.noMatches(
            sourceName: platform,
            sourceKey: sourceKey,
            statusCode: outcome.statusCode,
            debugDetails: outcome.debug,
            elapsed: DateTime.now().difference(started),
            attemptedUrls: List<String>.unmodifiable(attempted),
            urlFilter: isNonProjectUrl,
          );
          // Another candidate path may still carry the real listing.
          continue;
        }
        return ScrapeResult.successful(
          sourceName: platform,
          sourceKey: sourceKey,
          projects: projects,
          statusCode: outcome.statusCode,
          debugDetails: outcome.debug,
          elapsed: DateTime.now().difference(started),
          attemptedUrls: List<String>.unmodifiable(attempted),
          urlFilter: isNonProjectUrl,
        );
      }

      final failure = outcome as _AttemptFailure;
      lastFailure = ScrapeResult.failure(
        sourceName: platform,
        sourceKey: sourceKey,
        status: failure.status,
        statusCode: failure.statusCode,
        errorMessage: failure.message,
        debugDetails: failure.debug,
        elapsed: DateTime.now().difference(started),
        attemptedUrls: List<String>.unmodifiable(attempted),
      );

      if (!shouldTryNextCandidate(failure.status)) break;
    }

    if (emptyResult != null) return emptyResult;
    return lastFailure ??
        ScrapeResult.failure(
          sourceName: platform,
          sourceKey: sourceKey,
          status: ScrapeStatus.unknown,
          errorMessage: 'دریافت پروژه‌ها از $platform ممکن نشد.',
          debugDetails: 'no attempts were made',
          elapsed: DateTime.now().difference(started),
          attemptedUrls: attempted,
        );
  }

  Future<_AttemptOutcome> _attempt(String url) async {
    final requestedUri = Uri.parse(url);
    Response<String>? response;
    DioException? requestError;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        await _throttle(url);
        response = await _dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain, followRedirects: true),
        );
        final status = response.statusCode ?? 0;
        final retryable = status == 429 || status >= 500;
        if (!retryable) break;
        requestError = null;
        if (attempt == maxAttempts) break;
        await Future<void>.delayed(Duration(milliseconds: 700 * attempt));
      } on DioException catch (error) {
        requestError = error;
        final status = error.response?.statusCode;
        final retryable = _isRetryable(error, status);
        if (!retryable || attempt == maxAttempts) break;
        await Future<void>.delayed(Duration(milliseconds: 700 * attempt));
      } on SocketException catch (error) {
        requestError = DioException(
          requestOptions: RequestOptions(path: url),
          error: error,
          type: DioExceptionType.connectionError,
        );
      } on TimeoutException {
        requestError = DioException(
          requestOptions: RequestOptions(path: url),
          type: DioExceptionType.receiveTimeout,
        );
      }
    }

    if (response == null) {
      final dioError = requestError;
      return _classifyDioError(url, dioError);
    }

    final status = response.statusCode ?? 0;
    final html = response.data ?? '';
    final finalUrl = response.realUri.toString();
    final lowerHtml = html.toLowerCase();

    // A hijacked or parked domain may answer 200 with unrelated content. Never
    // parse it: report the source as unavailable instead of shipping spam.
    if (isForeignRedirect(requestedUri, response.realUri)) {
      return _AttemptFailure(
        status: ScrapeStatus.unavailable,
        statusCode: status,
        message: _foreignHostMessage,
        debug: 'redirected url=$finalUrl',
      );
    }
    final headers = response.headers.map
        .map((key, values) => MapEntry(key.toLowerCase(), values.join(',')));

    // Bot wall detection must run before the status check: Cloudflare often
    // answers 200 with a JS challenge page, and ArvanCloud answers 403.
    final challenge = detectChallenge(
      html: lowerHtml,
      headers: headers,
      statusCode: status,
    );
    if (challenge != null) {
      return _AttemptFailure(
        status: ScrapeStatus.blocked,
        statusCode: status,
        message: _blockedMessage(challenge),
        debug: 'challenge=$challenge url=$finalUrl len=${html.length}',
      );
    }

    if (html.trim().isEmpty) {
      return _AttemptFailure(
        status: _statusForCode(status),
        statusCode: status,
        message: _httpMessage(status),
        debug: 'empty body, url=$finalUrl',
      );
    }

    if (status >= 400) {
      final reason = _statusForCode(status);
      if (status == 404 || status == 410) {
        return _AttemptFailure(
          status: ScrapeStatus.notFound,
          statusCode: status,
          message: 'نشانی فهرست پروژه‌های $platform یافت نشد (HTTP $status). '
              'ممکن است مسیر صفحه تغییر کرده باشد.',
          debug: 'url=$finalUrl',
        );
      }
      return _AttemptFailure(
        status: reason,
        statusCode: status,
        message: _httpMessage(status),
        debug: 'url=$finalUrl len=${html.length}',
      );
    }

    try {
      final projects = parse(html, finalUrl);
      final distinct = <String, FreelanceProject>{};
      for (final project in projects) {
        if (project.url.isEmpty || project.title.isEmpty) continue;
        distinct.putIfAbsent(project.url, () => project);
      }
      return _AttemptSuccess(
        projects: List<FreelanceProject>.unmodifiable(distinct.values),
        statusCode: status,
        debug: 'url=$finalUrl len=${html.length}',
      );
    } on BotProtectionException catch (error) {
      return _AttemptFailure(
        status: ScrapeStatus.blocked,
        statusCode: status,
        message: _blockedMessage(error.provider),
        debug: 'challenge=${error.provider} url=$finalUrl',
      );
    } on ScrapeUnavailableException catch (error) {
      return _AttemptFailure(
        status: ScrapeStatus.unavailable,
        statusCode: status,
        message: error.message,
        debug: '${error.details ?? '-'} url=$finalUrl',
      );
    } on ScrapeParseException catch (error) {
      return _AttemptFailure(
        status: ScrapeStatus.parseError,
        statusCode: status,
        message: 'ساختار صفحهٔ $platform شناسایی نشد؛ احتمالاً قالب سایت تغییر کرده است.',
        debug: '${error.message} url=$finalUrl',
      );
    } catch (error) {
      return _AttemptFailure(
        status: ScrapeStatus.parseError,
        statusCode: status,
        message: 'پردازش پاسخ $platform ممکن نشد.',
        debug: '${error.runtimeType}: $error url=$finalUrl',
      );
    }
  }

  _AttemptFailure _classifyDioError(String url, DioException? error) {
    if (error == null) {
      return _AttemptFailure(
        status: ScrapeStatus.unknown,
        message: 'درخواست به $platform انجام نشد.',
        debug: 'no response, url=$url',
      );
    }
    final inner = error.error?.toString() ?? '';
    final status = error.response?.statusCode;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return _AttemptFailure(
          status: ScrapeStatus.timeout,
          statusCode: status,
          message: 'پاسخی از $platform در زمان تعیین‌شده دریافت نشد. '
              'اتصال شبکه یا دسترسی به سایت را بررسی کنید.',
          debug: '${error.type.name} inner=${inner.isEmpty ? '-' : inner} url=$url',
        );
      case DioExceptionType.badCertificate:
        return _AttemptFailure(
          status: ScrapeStatus.networkError,
          statusCode: status,
          message: 'گواهی امنیتی $platform پذیرفته نشد؛ اتصال امن برقرار نیست.',
          debug: 'badCertificate url=$url',
        );
      case DioExceptionType.connectionError:
        final ssl = inner.toLowerCase().contains('handshake') ||
            inner.toLowerCase().contains('certificate');
        return _AttemptFailure(
          status: ScrapeStatus.networkError,
          statusCode: status,
          message: ssl
              ? 'اتصال امن به $platform برقرار نشد؛ گواهی یا تنظیمات شبکه مانع است.'
              : 'اتصال به $platform برقرار نشد؛ اینترنت یا فیلترینگ/تحریم را بررسی کنید.',
          debug: 'connectionError inner=${inner.isEmpty ? '-' : inner} url=$url',
        );
      case DioExceptionType.badResponse:
        final code = status ?? 0;
        return _AttemptFailure(
          status: _statusForCode(code),
          statusCode: code,
          message: _httpMessage(code),
          debug: 'badResponse url=$url',
        );
      case DioExceptionType.cancel:
        return _AttemptFailure(
          status: ScrapeStatus.unknown,
          statusCode: status,
          message: 'درخواست به $platform لغو شد.',
          debug: 'cancelled url=$url',
        );
      case DioExceptionType.unknown:
      default:
        // `default` is required: dio keeps adding enum values (e.g.
        // `transformTimeout` in 5.11), and a non-exhaustive switch is a
        // compile error that would break the build on every dio bump.
        return _AttemptFailure(
          status: ScrapeStatus.networkError,
          statusCode: status,
          message: 'ارتباط با $platform ناموفق بود.',
          debug: '${error.type.name} inner=${inner.isEmpty ? '-' : inner} url=$url',
        );
    }
  }

  bool _isRetryable(DioException error, int? status) {
    if (status != null) {
      return status == 429 || status >= 500;
    }
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;
  }

  ScrapeStatus _statusForCode(int status) {
    if (status == 429) return ScrapeStatus.rateLimited;
    if (status == 401 || status == 403) return ScrapeStatus.forbidden;
    if (status == 404 || status == 410) return ScrapeStatus.notFound;
    if (status >= 500) return ScrapeStatus.serverError;
    return ScrapeStatus.unknown;
  }

  static const String _foreignHostMessage =
      'این سایت به دامنه دیگری هدایت می‌شود و محتوای معتبر پروژه ندارد.';

  String _httpMessage(int status) {
    if (status == 429) {
      return '$platform درخواست‌ها را موقتاً محدود کرده است (HTTP 429). '
          'چند دقیقه بعد دوباره تلاش کنید.';
    }
    if (status == 401) {
      return '$platform دسترسی را نپذیرفت (HTTP 401).';
    }
    if (status == 403) {
      return '$platform دسترسی برنامه را رد کرد (HTTP 403)؛ '
          'احتمالاً دسترسی خودکار مسدود شده است.';
    }
    if (status == 404 || status == 410) {
      return 'نشانی فهرست پروژه‌های $platform یافت نشد (HTTP $status).';
    }
    if (status >= 500) {
      return '$platform با خطای سرور پاسخ داد (HTTP $status).';
    }
    return '$platform پاسخ غیرمنتظره‌ای برگرداند (HTTP $status).';
  }

  String _blockedMessage(String provider) {
    final label = switch (provider) {
      'cloudflare' => 'محافظت Cloudflare',
      'arvancloud' => 'سپر ابری آروان',
      'captcha' => 'کد امنیتی (CAPTCHA)',
      _ => 'چالش امنیتی جاوااسکریپت',
    };
    return '$platform درخواست را مسدود کرد ($label). '
        'درخواست خودکار مرورگر جعلی لازم است؛ از مرورگر معمولی صفحه را باز کنید.';
  }

  /// Returns `cloudflare`, `arvancloud`, `captcha`, `challenge` or `null`.
  ///
  /// Takes the already-lowercased HTML to stay cheap on large pages.
  String? detectChallenge({
    required String html,
    required Map<String, String> headers,
    int? statusCode,
  }) {
    final server = headers['server']?.toLowerCase() ?? '';
    final cfMitigated = headers['cf-mitigated']?.toLowerCase() ?? '';

    final cloudflare = server.contains('cloudflare') ||
        headers.containsKey('cf-ray') ||
        cfMitigated.isNotEmpty ||
        html.contains('cf-browser-verification') ||
        html.contains('__cf_chl') ||
        html.contains('cf_chl_opt') ||
        html.contains('just a moment...') ||
        html.contains('attention required! | cloudflare') ||
        html.contains('checking your browser before accessing');

    final arvancloud = server.contains('arvan') ||
        headers.containsKey('ar-request-id') ||
        headers.containsKey('ar-error-code') ||
        html.contains('arvancloud') ||
        html.contains('arvan_js_challenge');

    final captcha = html.contains('g-recaptcha') ||
        html.contains('hcaptcha') ||
        html.contains('cf-turnstile') ||
        html.contains('recaptcha/api.js') ||
        html.contains('کد امنیتی را وارد کنید');

    final challenge = statusCode == 503 &&
        (html.contains('challenge') ||
            html.contains('ja3') ||
            html.contains('ja4') ||
            html.contains('sec-fetch'));

    if (arvancloud) return 'arvancloud';
    if (cloudflare) return 'cloudflare';
    if (captcha && html.length < 60000) return 'captcha';
    if (challenge) return 'challenge';
    return null;
  }

  Future<void> _throttle(String url) async {
    final host = Uri.tryParse(url)?.host ?? '';
    final last = _lastRequestAt[host];
    if (last != null) {
      final elapsed = DateTime.now().difference(last);
      if (elapsed < minInterval) {
        await Future<void>.delayed(minInterval - elapsed);
      }
    }
    _lastRequestAt[host] = DateTime.now();
  }

  static Dio _buildClient(Duration timeout) {
    final dio = ResilientHttpClientAdapter.createClient(
      connectTimeout: timeout,
      receiveTimeout: timeout,
    );
    dio.options = BaseOptions(
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        followRedirects: true,
        maxRedirects: 8,
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null,
        headers: const <String, String>{
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/131.0.0.0 Safari/537.36',
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,'
              'image/avif,image/webp,*/*;q=0.8',
          'Accept-Language': 'fa-IR,fa;q=0.9,en-US;q=0.8,en;q=0.7',
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
          'Upgrade-Insecure-Requests': '1',
        },
    );
    return dio;
  }

  // ---------------------------------------------------------------------------
  // DOM helpers shared by the site parsers
  // ---------------------------------------------------------------------------

  dom.Document parseDocument(String html) => html_parser.parse(html);

  /// Directory root of [url], e.g. `https://ponisha.ir` for a deep link.
  String originOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    final scheme = uri.scheme.isEmpty ? 'https' : uri.scheme;
    return uri.hasPort ? '$scheme://${uri.host}:${uri.port}' : '$scheme://${uri.host}';
  }

  /// Resolves [href] against [base]; returns `null` for non-http(s) links
  /// and for links that can never be a project detail page (menus, footer,
  /// "post a project", login, rules, help, ...).
  String? absoluteUrl(String? href, String base) {
    final value = href?.trim() ?? '';
    if (value.isEmpty || value.startsWith('#') || value.toLowerCase().startsWith('javascript:')) {
      return null;
    }
    final resolved = resolveUrl(value, base);
    if (resolved == null) return null;
    return isNonProjectUrl(resolved) ? null : resolved;
  }

  /// `Uri.decodeComponent` that never throws.
  ///
  /// A single malformed escape (or a `%` that reached us twice-decoded) makes
  /// `Uri.decodeComponent` throw `ArgumentError('Illegal percent encoding in
  /// URI')`, which would abort parsing of the whole page. Slugs and titles are
  /// cosmetic, so degrade to the raw value instead.
  static String safeDecode(String? value) {
    final text = value ?? '';
    if (text.isEmpty || !text.contains('%')) return text;
    try {
      return Uri.decodeComponent(text);
    } on ArgumentError {
      return text;
    } on FormatException {
      return text;
    }
  }

  /// Resolves [href] against [base] without ever throwing.
  ///
  /// `Uri.parse` rejects links with a stray `%` ("Illegal percent encoding"),
  /// and a single broken href must not abort the whole page: the escaped
  /// variant is tried first, then the raw one.
  static String? resolveUrl(String href, String base) {
    final value = href.trim();
    if (value.isEmpty) return null;
    final candidates = <String>{value, _escapePercent(value)};
    for (final candidate in candidates) {
      final resolved = Uri.tryParse(base)?.resolve(candidate);
      if (resolved == null) continue;
      if (resolved.scheme != 'http' && resolved.scheme != 'https') continue;
      return resolved.toString();
    }
    return null;
  }

  /// Percent-encodes only the `%` characters that are not part of a valid
  /// escape, leaving everything else (including Persian text) untouched.
  static String _escapePercent(String input) {
    final buffer = StringBuffer();
    for (var index = 0; index < input.length; index++) {
      final char = input[index];
      if (char == '%') {
        final rest = index + 2 < input.length ? input.substring(index + 1, index + 3) : '';
        final isEscape = rest.length == 2 && RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(rest);
        buffer.write(isEscape ? '%' : '%25');
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// First path segments / keywords that never identify a project detail page.
  ///
  /// Covers navigation, authentication, rules/legal, marketing and support
  /// pages across the three supported marketplaces. A project URL always
  /// carries a numeric id or a public id, so this list is a cheap pre-filter
  /// that keeps menus and footers out of the results.
  static const Set<String> nonProjectPathSegments = <String>{
    // navigation / auth
    'login', 'signin', 'sign-in', 'signup', 'sign-up', 'register', 'logout',
    'auth', 'account', 'profile', 'dashboard', 'user', 'users',
    // legal / support / static
    'about', 'contact', 'help', 'faq', 'rules', 'terms', 'privacy', 'policy',
    'blog', 'news', 'magazine', 'article', 'articles', 'support', 'ticket',
    'tickets', 'careers', 'jobs-career',
    // catalogue / marketing
    'category', 'categories', 'tag', 'tags', 'skill', 'skills', 'search',
    'freelancers', 'freelancer', 'employers', 'companies', 'portfolio', 'pricing',
    'plans', 'post', 'create', 'new', 'submit', 'publish', 'offer', 'offers',
    'bids', 'wallet', 'payment', 'payments', 'transactions', 'notifications',
    'messages', 'chat', 'invite', 'referral',
  };

  /// `true` when [url] is one of those navigation/marketing pages.
  bool isNonProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return true;
    final segments = uri.pathSegments
        .map((segment) => segment.trim().toLowerCase())
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) return true; // site root, never a detail page
    for (final segment in segments) {
      if (nonProjectPathSegments.contains(segment)) return true;
    }
    return false;
  }

  /// Persian/English markers marketplaces render when nothing matched.
  /// Used by site parsers to tell "empty result set" from "broken markup".
  static const List<String> emptyResultMarkers = <String>[
    'پروژه‌ای یافت نشد',
    'پروژه ای یافت نشد',
    'پروژه‌ای پیدا نشد',
    'پروژه ای پیدا نشد',
    'نتیجه‌ای یافت نشد',
    'نتیجه ای یافت نشد',
    'موردی یافت نشد',
    'موردی پیدا نشد',
    'هیچ پروژه‌ای',
    'no results',
    'no projects',
    'nothing found',
  ];

  /// `true` when the page explicitly says the result list is empty.
  bool hasEmptyResultMarker(dom.Document document) {
    final text = TextUtils.collapse(document.body?.text).toLowerCase();
    if (text.isEmpty) return false;
    return TextUtils.containsAny(text, emptyResultMarkers);
  }

  /// Adds/replaces a query parameter while preserving the rest of the URL.
  String appendQuery(String url, String key, String value) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final params = Map<String, dynamic>.from(uri.queryParameters);
    params[key] = value;
    return uri.replace(queryParameters: params).toString();
  }

  /// Trimmed, whitespace-collapsed text of an element (empty when null).
  String textOf(dom.Element? element) => TextUtils.collapse(element?.text);

  /// `true` when the element (or one of its ancestors) is hidden.
  ///
  /// Client-side rendered marketplaces ship their card templates inside
  /// `<template>`, `<script type="text/x-template">` or `d-none` wrappers.
  /// Those nodes exist in the DOM but are not visible listings, so treating
  /// them as projects would surface phantom rows.
  bool isHiddenElement(dom.Element? element) {
    const hiddenTags = <String>{'template', 'script', 'style', 'noscript'};
    const hiddenClassTokens = <String>{
      'd-none',
      'hidden',
      'is-hidden',
      'sr-only',
      'visually-hidden',
      'display-none',
      'hide',
      'invisible',
    };
    dom.Element? node = element;
    var depth = 0;
    while (node != null && depth < 12) {
      final tag = (node.localName ?? '').toLowerCase();
      if (hiddenTags.contains(tag)) return true;
      final style = (node.attributes['style'] ?? '').replaceAll(' ', '').toLowerCase();
      if (style.contains('display:none') || style.contains('visibility:hidden')) return true;
      if ((node.attributes['hidden'] ?? '').isEmpty && node.attributes.containsKey('hidden')) {
        return true;
      }
      if ((node.attributes['aria-hidden'] ?? '').toLowerCase() == 'true') return true;
      final classes = (node.attributes['class'] ?? '').toLowerCase().split(RegExp(r'\s+'));
      if (classes.any(hiddenClassTokens.contains)) return true;
      node = node.parent;
      depth++;
    }
    return false;
  }

  /// Text with `<script>`, `<style>` and `<template>` content removed, so a
  /// budget regex never matches JavaScript source.
  String visibleText(dom.Element? element) {
    if (element == null) return '';
    final clone = element.clone(true);
    for (final tag in const <String>['script', 'style', 'template', 'noscript']) {
      for (final node in clone.querySelectorAll(tag).toList()) {
        node.remove();
      }
    }
    return TextUtils.collapse(clone.text);
  }

  /// First non-empty text among [selectors].
  String firstNonEmptyText(dom.Element root, List<String> selectors) {
    for (final selector in selectors) {
      final value = textOf(root.querySelector(selector));
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  /// Query that tolerates imperfect markup.
  ///
  /// * Accepts a [dom.Document] or a [dom.Element] as root.
  /// * Every selector is applied, invalid ones are skipped instead of
  ///   throwing (a single malformed selector must not break a whole scrape).
  /// * Results are de-duplicated and returned in document order.
  List<dom.Element> queryAll(dom.Node? root, List<String> selectors) {
    if (root == null) return const <dom.Element>[];
    final result = <dom.Element>[];
    final seen = <dom.Element>{};
    for (final selector in selectors) {
      for (final element in _queryOne(root, selector)) {
        if (seen.add(element)) result.add(element);
      }
    }
    return result;
  }

  /// Like [queryAll] but returns only the first match, or `null`.
  dom.Element? queryFirst(dom.Element? root, List<String> selectors) {
    final all = queryAll(root, selectors);
    return all.isEmpty ? null : all.first;
  }

  /// Text of the first element matching any selector (collapsed, possibly '').
  String firstTextOf(dom.Element? root, List<String> selectors) =>
      textOf(queryFirst(root, selectors));

  static final RegExp _attributeSubstring =
      RegExp(r'^\[([a-zA-Z-]+)([*^$]?)="([^"]*)"\]$');

  /// `querySelectorAll` shared by [dom.Document] and [dom.Element] roots.
  List<dom.Element> _selectAll(dom.Node root, String selector) {
    if (root is dom.Document) return root.querySelectorAll(selector);
    if (root is dom.Element) return root.querySelectorAll(selector);
    return const <dom.Element>[];
  }

  Iterable<dom.Element> _queryOne(dom.Node root, String selector) {
    final trimmed = selector.trim();
    if (trimmed.isEmpty) return const <dom.Element>[];
    try {
      return _selectAll(root, trimmed);
    } catch (_) {
      // Fall back to a manual, case-insensitive substring match for the
      // common `[class*="needle"]` form.
      final match = _attributeSubstring.firstMatch(trimmed);
      if (match != null && match.group(2) == '*') {
        final attribute = match.group(1)!.toLowerCase();
        final needle = match.group(3)!.toLowerCase();
        final scope = root is dom.Element
            ? root.getElementsByTagName('*')
            : (root is dom.Document ? root.getElementsByTagName('*') : const <dom.Element>[]);
        return scope.where(
          (element) => (element.attributes[attribute] ?? '').toLowerCase().contains(needle),
        );
      }
      return const <dom.Element>[];
    }
  }

  /// Reads an attribute, checking aliases in order.
  String? attributeOf(dom.Element? element, List<String> names) {
    if (element == null) return null;
    for (final name in names) {
      final value = element.attributes[name];
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  /// Chooses the plausible project title among candidates: rejects empty,
  /// too short, too long and navigation-like labels.
  String? pickTitle(Iterable<String?> candidates, {int minLength = 6, int maxLength = 180}) {
    for (final candidate in candidates) {
      final value = TextUtils.collapse(candidate);
      if (value.length < minLength || value.length > maxLength) continue;
      if (_isNavigationLabel(value)) continue;
      return value;
    }
    return null;
  }

  static const Set<String> _navigationLabels = <String>{
    'مشاهده',
    'مشاهده پروژه',
    'جزئیات',
    'جزئیات بیشتر',
    'بیشتر',
    'ادامه',
    'ثبت پیشنهاد',
    'ارسال پیشنهاد',
    'ورود',
    'ثبت نام',
    'پروژه‌های من',
  };

  bool _isNavigationLabel(String value) => _navigationLabels.contains(value);

  /// Builds a project with a stable, source prefixed id.
  FreelanceProject makeProject({
    required String title,
    required String url,
    String description = '',
    String? budget,
    DateTime? postedAt,
    List<String> skills = const <String>[],
    int? proposalCount,
    int descriptionLimit = 320,
  }) =>
      FreelanceProject(
        id: '${sourceKey}_${stableHash(_canonicalUrl(url))}',
        sourceKey: sourceKey,
        sourceName: platform,
        title: TextUtils.collapse(title),
        url: _canonicalUrl(url),
        description: TextUtils.shorten(description, descriptionLimit),
        budget: TextUtils.normaliseBudget(budget),
        postedAt: postedAt,
        skills: List<String>.unmodifiable(
          skills.map(TextUtils.collapse).where((skill) => skill.isNotEmpty).toSet(),
        ),
        proposalCount: proposalCount,
      );

  /// Removes tracking query parameters and fragments so the same project
  /// always yields the same id. Falls back to the raw URL when the value
  /// cannot be re-assembled (a malformed link must never abort a scrape).
  String _canonicalUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return url;
    try {
      final query = Map<String, String>.from(parsed.queryParameters)
        ..removeWhere((key, _) => const <String>{
              'utm_source',
              'utm_medium',
              'utm_campaign',
              'utm_term',
              'utm_content',
              'ref',
              'fbclid',
              'gclid',
            }.contains(key.toLowerCase()));
      return parsed.replace(queryParameters: query.isEmpty ? null : query, fragment: '').toString();
    } catch (_) {
      return url;
    }
  }

  /// FNV-1a 32 bit hash rendered as 8 hex characters, used for ids.
  String stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

// ---------------------------------------------------------------------------
// Internal attempt plumbing
// ---------------------------------------------------------------------------

sealed class _AttemptOutcome {
  const _AttemptOutcome();
}

class _AttemptSuccess extends _AttemptOutcome {
  const _AttemptSuccess({required this.projects, required this.statusCode, this.debug});

  final List<FreelanceProject> projects;
  final int statusCode;
  final String? debug;
}

/// True when the request ended on a host unrelated to the requested one,
/// e.g. a hijacked domain that now answers with gambling spam.
bool isForeignRedirect(Uri requested, Uri actual) {
  final from = _registrableHost(requested.host);
  final to = _registrableHost(actual.host);
  if (from.isEmpty || to.isEmpty) {
    return false;
  }
  return from != to;
}

String _registrableHost(String host) {
  final parts = host.toLowerCase().split('.').where((p) => p.isNotEmpty).toList();
  if (parts.length < 2) {
    return parts.join('.');
  }
  return parts.sublist(parts.length - 2).join('.');
}

class _AttemptFailure extends _AttemptOutcome {
  const _AttemptFailure({
    required this.status,
    required this.message,
    this.statusCode,
    this.debug,
  });

  final ScrapeStatus status;
  final String message;
  final int? statusCode;
  final String? debug;
}
