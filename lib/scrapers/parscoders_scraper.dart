import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/structured_data.dart';

/// Dedicated scraper for **پارس‌کدرز / parscoders.com**.
///
/// Site facts this parser relies on:
/// * project detail pages are `/project/<numericId>/<title-slug>`
///   (older links may be `/project/<id>` only);
/// * the public listing is the site root `/` and skill filtered
///   listing pages under `/project/skills/<skill,...>`;
/// * cards show the title, a short excerpt, skill chips written as
///   `#tag` and sometimes an explicit «بودجه» range.
///
/// The card layout is a plain table/list, so the parser anchors on the
/// numeric project id instead of CSS class names, which change often.
class ParscodersScraper extends BaseScraper {
  ParscodersScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
    bool supportsServerSearch = true,
  }) : super(
          platform: 'پارس‌کدرز',
          sourceKey: 'parscoders',
          // The listing page performs a GET search via `?search=`.
          supportsServerSearch: supportsServerSearch,
          seedUrls: const <String>[
            // Public JSON/AJAX fragment used by the listing page's infinite
            // scroll: 25 cards per page, no login required.
            'https://parscoders.com/project/ajax/project-search?page=1',
            'https://parscoders.com/',
          ],
        );

  /// The advanced form is a POST, but the plain listing accepts `?search=`.
  @override
  String get keywordParameter => 'search';

  static final RegExp _projectPath = RegExp(
    r'^/project/(?:view/)?(\d{3,9})(?:/|$)',
    caseSensitive: false,
  );

  static const List<String> _budgetSelectors = <String>[
    '[class*="budget"]',
    '[class*="price"]',
    '[class*="amount"]',
    '[class*="cost"]',
  ];

  static const List<String> _dateSelectors = <String>[
    'time',
    '[class*="date"]',
    '[class*="time"]',
    '[class*="ago"]',
  ];

  static const List<String> _descriptionSelectors = <String>[
    '[class*="description"]',
    '[class*="desc"]',
    '[class*="summary"]',
    '[class*="excerpt"]',
    'p',
  ];

  static const List<String> _skillSelectors = <String>[
    'a[href*="/project/skills/"]',
    '[class*="tag"]',
    '[class*="skill"]',
  ];


  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.contains('parscoders.com')) return false;
    // Listing surfaces: skill pages and the AJAX fragment are not projects.
    if (uri.path.startsWith('/project/skills')) return false;
    if (uri.path.startsWith('/project/ajax')) return false;
    return _projectPath.hasMatch(uri.path);
  }

  String? projectId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    return _projectPath.firstMatch(uri.path)?.group(1);
  }

  @override
  List<FreelanceProject> parse(String html, String pageUrl) {
    final document = parseDocument(html);
    final origin = originOf(pageUrl);
    final found = <String, FreelanceProject>{};

    for (final anchor in queryAll(document, <String>['a[href]'])) {
      final resolved = absoluteUrl(anchor.attributes['href'], pageUrl);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      final id = projectId(resolved);
      if (id == null) continue;
      final card = _enclosingCard(anchor);
      if (card == null) continue;
      final project = _projectFrom(anchor, card, resolved, id);
      if (project == null) continue;
      final existing = found[id];
      if (existing == null || _richness(project) > _richness(existing)) {
        found[id] = project;
      }
    }

    for (final item in StructuredData.fromJsonLd(document, baseUrl: pageUrl)) {
      final url = item.url ?? '';
      if (!isProjectUrl(url)) continue;
      final id = projectId(url) ?? url;
      final title = pickTitle(<String?>[item.title, _titleFromUrl(url)]);
      if (title == null) continue;
      found.putIfAbsent(
        id,
        () => makeProject(
          title: title,
          url: url,
          description: item.description ?? '',
          budget: item.budget,
          postedAt: item.postedAt,
        ),
      );
    }

    for (final map in StructuredData.projectMaps(StructuredData.nextData(document))) {
      final rawUrl = StructuredData.urlOf(map);
      if (rawUrl == null) continue;
      final resolved = absoluteUrl(rawUrl, origin);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      final id = projectId(resolved) ?? resolved;
      final title = pickTitle(<String?>[StructuredData.titleOf(map), _titleFromUrl(resolved)]);
      if (title == null) continue;
      found.putIfAbsent(
        id,
        () => makeProject(
          title: title,
          url: resolved,
          description: StructuredData.descriptionOf(map) ?? '',
          budget: _budgetFromMap(map),
          // Embedded payloads carry machine dates and proposal counters, which
          // are far more reliable than parsing them back out of card text.
          postedAt: TextUtils.parseAnyDate(_dateFromMap(map)),
          proposalCount: _proposalCountFromMap(map),
        ),
      );
    }

    if (found.isEmpty) {
      if (hasEmptyResultMarker(document)) return const <FreelanceProject>[];
      throw const ScrapeParseException(
        'no parscoders link matched /project/<numeric id>',
        details: 'checked anchors, JSON-LD and embedded JSON',
      );
    }

    final projects = found.values.toList(growable: true);
    projects.sort((a, b) => (b.postedAt ?? DateTime(2000)).compareTo(a.postedAt ?? DateTime(2000)));
    return projects.take(120).toList(growable: false);
  }

  /// Walks up from an anchor to the closest plausible card container.
  ///
  /// Hidden helper links (mobile menu, "compare" toggles) have no card, so an
  /// anchor whose ancestor chain looks hidden is dropped instead of being
  /// promoted to a project row.
  dom.Element? _enclosingCard(dom.Element anchor) {
    if (isHiddenElement(anchor)) return null;
    dom.Element current = anchor;
    for (var depth = 0; depth < 7; depth++) {
      final parent = current.parent;
      if (parent == null) break;
      current = parent;
      if (current.localName == 'article' || current.localName == 'li') return current;
      if (current.localName == 'tr' || current.localName == 'tbody') return current;
      final marker = '${current.className} ${current.id}'.toLowerCase();
      if (marker.contains('card') ||
          marker.contains('project') ||
          marker.contains('item') ||
          marker.contains('list-group-item') ||
          marker.contains('row')) {
        return current;
      }
    }
    return anchor.parent ?? anchor;
  }

  FreelanceProject? _projectFrom(dom.Element anchor, dom.Element card, String url, String id) {
    final cardText = visibleText(card);
    final title = pickTitle(<String?>[
      TextUtils.collapse(anchor.text),
      firstNonEmptyText(card, <String>['h2', 'h3', 'h4', '[class*="title"]']),
      _titleFromUrl(url),
    ]);
    if (title == null) return null;

    String? budget;
    for (final element in queryAll(card, _budgetSelectors)) {
      final candidate = TextUtils.extractBudget(textOf(element));
      if (candidate != null) {
        budget = candidate;
        break;
      }
    }
    budget ??= TextUtils.extractBudget(cardText);

    DateTime? postedAt;
    for (final element in queryAll(card, _dateSelectors)) {
      final candidate = attributeOf(element, <String>['datetime', 'title']) ?? textOf(element);
      postedAt = TextUtils.parseAnyDate(candidate);
      if (postedAt != null) break;
    }
    postedAt ??= TextUtils.parseAnyDate(cardText);

    final description = _description(card, title);
    final skills = _skills(card, cardText);
    final proposals = TextUtils.extractCount(cardText, <String>[
      'پیشنهاد',
      'پیشنهادها',
      'پیشنهاد دهنده',
    ]);

    return makeProject(
      title: title,
      url: url,
      description: description,
      budget: budget,
      postedAt: postedAt,
      skills: skills,
      proposalCount: proposals,
    );
  }

  String _description(dom.Element card, String title) {
    for (final element in queryAll(card, _descriptionSelectors)) {
      final value = textOf(element);
      // Skip blocks that are just a wrapper around the title link.
      if (value.length < 30 || value == title) continue;
      if (value.length - title.length < 20) continue;
      return value;
    }
    return '';
  }

  /// Skill tags on parscoders are hashtags (`#python`, `#website_design`)
  /// and/or links to `/project/skills/...`. Multi-tag blocks are split so a
  /// single container never turns into one giant "skill".
  List<String> _skills(dom.Element card, String cardText) {
    final skills = <String>{};

    for (final match in _hashtagPattern.allMatches(cardText)) {
      final value = match.group(1)!.replaceAll('_', ' ').trim();
      if (value.isNotEmpty) skills.add(value);
      if (skills.length >= 6) return skills.take(6).toList(growable: false);
    }

    for (final element in queryAll(card, _skillSelectors)) {
      final raw = TextUtils.collapse(element.text);
      if (raw.isEmpty) continue;
      final tokens = raw.contains('#')
          ? raw.split(RegExp(r'[#\s\u060c,،]+'))
          : <String>[raw.replaceAll('#', '')];
      for (final token in tokens) {
        final value = token.replaceAll('_', ' ').trim();
        if (value.isEmpty || value.length > 30) continue;
        skills.add(value);
        if (skills.length >= 6) return skills.take(6).toList(growable: false);
      }
    }
    return skills.take(6).toList(growable: false);
  }

  static final RegExp _hashtagPattern =
      RegExp(r'#([\u0600-\u06FFA-Za-z_][\u0600-\u06FFA-Za-z0-9_]{1,30})');

  String? _titleFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    if (segments.length < 3) return null;
    final slug = BaseScraper.safeDecode(segments[2]).replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return slug.length >= 6 ? slug : null;
  }

  int _richness(FreelanceProject project) =>
      project.description.length +
      (project.hasBudget ? 50 : 0) +
      (project.postedAt != null ? 20 : 0) +
      project.skills.length * 5;


  /// Reads `proposals_count` style keys shared by all three payloads.
  int? _proposalCountFromMap(Map<String, dynamic> map) {
    for (final key in const <String>['proposals_count', 'proposalsCount', 'bids_count']) {
      final value = map[key];
      if (value is int) return value;
      if (value is String) return int.tryParse(TextUtils.toLatinDigits(value));
    }
    return null;
  }

  String? _dateFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'created_at',
      'createdAt',
      'published_at',
      'posted_at',
      'date',
    ]) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  String? _budgetFromMap(Map<String, dynamic> map) {
    for (final key in const <String>['budget', 'price', 'amount', 'min_budget', 'max_budget']) {
      final value = map[key];
      if (value is num && value > 0) return '${TextUtils.toLatinDigits('$value')} تومان';
      if (value is String && value.trim().isNotEmpty) {
        return TextUtils.extractBudget(value) ?? TextUtils.normaliseBudget(value);
      }
    }
    return null;
  }
}
