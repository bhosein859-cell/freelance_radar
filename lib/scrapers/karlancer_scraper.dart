import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/structured_data.dart';

/// Dedicated scraper for **کارلنسر / karlancer.com**.
///
/// Site facts this parser relies on (verified against public listings):
/// * project detail pages live under `/projects/<slug>-<publicId>`,
///   e.g. `/projects/طراحی-لوگو-هویت-بصری-206e1455o675`;
/// * the slug always ends with a 12 character alphanumeric public id;
/// * the listing page is `/search` (the older `/projects` path now only
///   serves detail pages and is kept as a secondary candidate).
///
/// Parsing strategies, in order:
/// 1. project anchors recognised by the ID suffix pattern,
/// 2. semantic containers (`<article>`, cards) that wrap such anchors,
/// 3. structured data (JSON-LD / Next.js payload),
/// 4. budget / date / skill extraction from the card text.
class KarlancerScraper extends BaseScraper {
  KarlancerScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'کارلنسر',
          sourceKey: 'karlancer',
          seedUrls: const <String>[
            'https://www.karlancer.com/search',
            'https://www.karlancer.com/projects',
          ],
        );

  /// `/projects/<slug>-<id>` where the id is 12+ alphanumerics.
  static final RegExp _projectPath = RegExp(
    r'/projects?/([^/?#]+?)(?:\?|#|$)',
    caseSensitive: false,
  );
  static final RegExp _projectIdSuffix = RegExp(r'-([a-z0-9]{10,16})$', caseSensitive: false);

  static const List<String> _budgetSelectors = <String>[
    '[class*="budget"]',
    '[class*="price"]',
    '[class*="hazine"]',
    '[data-testid*="budget"]',
    '[class*="amount"]',
  ];

  static const List<String> _dateSelectors = <String>[
    'time',
    '[class*="date"]',
    '[class*="time"]',
    '[class*="publish"]',
    '[class*="created"]',
  ];

  static const List<String> _descriptionSelectors = <String>[
    '[class*="description"]',
    '[class*="desc"]',
    '[class*="excerpt"]',
    '[class*="summary"]',
    'p',
  ];

  static const List<String> _titleSelectors = <String>[
    'h1',
    'h2',
    'h3',
    'h4',
    '[class*="title"]',
    '[class*="name"]',
    '[data-testid*="title"]',
  ];

  @override
  List<FreelanceProject> parse(String html, String pageUrl) {
    final document = parseDocument(html);
    final origin = originOf(pageUrl);
    final found = <String, FreelanceProject>{};

    // Strategy 1 + 2: anchors that look like project detail links.
    for (final anchor in queryAll(document, <String>['a[href]'])) {
      final href = anchor.attributes['href'] ?? '';
      final resolved = absoluteUrl(href, pageUrl);
      if (resolved == null) continue;
      if (!isProjectUrl(resolved)) continue;

      final card = _enclosingCard(anchor);
      if (card == null) continue;
      final project = _projectFrom(anchor, card, resolved);
      if (project != null) found.putIfAbsent(project.url, () => project);
    }

    // Strategy 3: structured data.
    for (final item in StructuredData.fromJsonLd(document, baseUrl: pageUrl)) {
      final url = item.url ?? '';
      if (!isProjectUrl(url)) continue;
      final title = pickTitle(<String?>[item.title, _slugToTitle(url)]);
      if (title == null) continue;
      found.putIfAbsent(
        url,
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
      final title = pickTitle(<String?>[
        StructuredData.titleOf(map),
        _slugToTitle(resolved),
      ]);
      if (title == null) continue;
      found.putIfAbsent(
        resolved,
        () => makeProject(
          title: title,
          url: resolved,
          description: StructuredData.descriptionOf(map) ?? '',
          budget: _budgetFromMap(map) ?? TextUtils.extractBudget(_cardTextFromMap(map)),
          postedAt: TextUtils.parseAnyDate(_dateFromMap(map)),
          skills: _skillsFromMap(map),
          proposalCount: _countFromMap(map),
        ),
      );
    }

    if (found.isEmpty) {
      // Distinguish "page fetched but empty result set" from "markup changed".
      if (_looksLikeEmptyResult(document)) return const <FreelanceProject>[];
      throw const ScrapeParseException(
        'no karlancer project link matched /projects/<slug>-<id>',
        details: 'checked anchors, JSON-LD and __NEXT_DATA__',
      );
    }

    final projects = found.values.toList(growable: true);
    projects.sort((a, b) => (b.postedAt ?? DateTime(2000)).compareTo(a.postedAt ?? DateTime(2000)));
    return projects.take(120).toList(growable: false);
  }

  /// `true` for `https://www.karlancer.com/projects/<slug>-<publicId>`.
  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.contains('karlancer.com')) return false;
    final match = _projectPath.firstMatch(uri.path);
    if (match == null) return false;
    final slug = Uri.decodeComponent(match.group(1) ?? '');
    // Reject the bare listing path and pagination/filter segments.
    if (slug.isEmpty || slug == 'projects' || slug == 'search') return false;
    if (RegExp(r'^(page|tag|category|skill|sort)/', caseSensitive: false).hasMatch(slug)) {
      return false;
    }
    // Public ids look like `206e1455o675`; accept slug-only URLs only when
    // they are long enough to carry a real title.
    return _projectIdSuffix.hasMatch(slug) || slug.length >= 12;
  }

  /// Walks up from an anchor to the closest plausible card container.
  ///
  /// Hidden helper links (mobile menu, "compare" toggles) have no card, so an
  /// anchor whose ancestor chain looks hidden is dropped instead of being
  /// promoted to a project row.
  dom.Element? _enclosingCard(dom.Element anchor) {
    if (isHiddenElement(anchor)) return null;
    dom.Element current = anchor;
    for (var depth = 0; depth < 6; depth++) {
      final parent = current.parent;
      if (parent == null) break;
      current = parent;
      if (current.localName == 'article') return current;
      final marker = '${current.className} ${current.id}'.toLowerCase();
      if (marker.contains('card') ||
          marker.contains('project') ||
          marker.contains('item') ||
          marker.contains('job') ||
          marker.localName == 'li') {
        return current;
      }
    }
    return anchor.parent ?? anchor;
  }

  FreelanceProject? _projectFrom(
    dom.Element anchor,
    dom.Element card,
    String url,
  ) {
    final cardText = visibleText(card);
    final title = pickTitle(<String?>[
      firstNonEmptyText(anchor, _titleSelectors),
      firstNonEmptyText(card, _titleSelectors),
      TextUtils.collapse(anchor.text),
      _slugToTitle(url),
    ]);
    if (title == null) return null;

    // Budget: dedicated node first, then the first budget phrase in the card.
    String? budget;
    for (final element in queryAll(card, _budgetSelectors)) {
      final value = textOf(element);
      if (TextUtils.extractBudget(value) != null) {
        budget = TextUtils.extractBudget(value);
        break;
      }
    }
    budget ??= TextUtils.extractBudget(cardText);

    // Publication date: <time datetime> first, then any date-ish text.
    DateTime? postedAt;
    for (final element in queryAll(card, _dateSelectors)) {
      final candidate = attributeOf(element, <String>['datetime', 'data-date', 'title']) ??
          textOf(element);
      postedAt = TextUtils.parseAnyDate(candidate);
      if (postedAt != null) break;
    }
    postedAt ??= TextUtils.parseAnyDate(cardText);

    final description = _description(card, anchor, title);
    final skills = _skills(card, cardText);
    final proposals = TextUtils.extractCount(cardText, <String>['پیشنهاد', 'پیشنهادها']);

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

  String _description(dom.Element card, dom.Element anchor, String title) {
    for (final element in queryAll(card, _descriptionSelectors)) {
      final value = textOf(element);
      if (value.length >= 25 && value != title) return value;
    }
    final full = textOf(card);
    final withoutTitle = title.isEmpty ? full : full.replaceFirst(title, '');
    return withoutTitle.length > 25 ? withoutTitle : '';
  }

  List<String> _skills(dom.Element card, String cardText) {
    final chips = <String>[];
    for (final element in queryAll(card, <String>[
      '[class*="skill"]', '[class*="tag"]', '[class*="label"]', 'a[href*="/search?skill"]',
    ])) {
      final value = TextUtils.collapse(element.text).replaceAll('#', '').replaceAll('_', ' ');
      if (value.isEmpty || value.length > 40) continue;
      chips.add(value);
      if (chips.length >= 6) break;
    }
    if (chips.isNotEmpty) return chips;
    final tags = <String>{};
    for (final match in RegExp(r'#([\u0600-\u06FFA-Za-z_]{2,30})').allMatches(cardText)) {
      tags.add(match.group(1)!.replaceAll('_', ' '));
      if (tags.length >= 6) break;
    }
    return tags.toList(growable: false);
  }

  /// Builds a readable title from `/projects/<slug>-<id>` when the anchor
  /// text is empty (icon-only links etc.).
  String? _slugToTitle(String url) {
    final match = _projectPath.firstMatch(Uri.tryParse(url)?.path ?? '');
    if (match == null) return null;
    var slug = Uri.decodeComponent(match.group(1) ?? '');
    slug = slug.replaceFirst(_projectIdSuffix, '');
    slug = slug.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return slug.length >= 6 ? slug : null;
  }

  bool _looksLikeEmptyResult(dom.Document document) {
    final text = TextUtils.collapse(document.body?.text).toLowerCase();
    if (text.isEmpty) return false;
    return TextUtils.containsAny(text, <String>[
      'پروژه‌ای یافت نشد',
      'پروژه ای یافت نشد',
      'نتیجه‌ای یافت نشد',
      'نتیجه ای یافت نشد',
      'موردی یافت نشد',
      'no results',
      'پروژه‌ای پیدا نشد',
      'هیچ پروژه‌ای',
    ]);
  }

  String? _budgetFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'budget',
      'price',
      'amount',
      'cost',
      'budget_text',
      'price_text',
      'min_budget',
    ]) {
      final value = map[key];
      if (value == null) continue;
      if (value is num) return '${TextUtils.toLatinDigits(value.toString())} تومان';
      if (value is String) {
        final extracted = TextUtils.extractBudget(value) ?? TextUtils.normaliseBudget(value);
        if (extracted != null) return extracted;
      }
      if (value is Map) {
        final min = value['min'] ?? value['from'] ?? value['low'];
        final max = value['max'] ?? value['to'] ?? value['high'];
        if (min != null || max != null) {
          final parts = <String>[
            if (min != null) TextUtils.toLatinDigits('$min'),
            if (max != null) TextUtils.toLatinDigits('$max'),
          ];
          return '${parts.join(' تا ')} تومان';
        }
      }
    }
    return null;
  }

  String? _cardTextFromMap(Map<String, dynamic> map) {
    final parts = <String>[
      StructuredData.titleOf(map) ?? '',
      StructuredData.descriptionOf(map) ?? '',
    ];
    return parts.join(' ');
  }

  String? _dateFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'created_at',
      'createdAt',
      'published_at',
      'publishedAt',
      'posted_at',
      'date',
      'published',
    ]) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  List<String> _skillsFromMap(Map<String, dynamic> map) {
    for (final key in const <String>['skills', 'tags', 'categories', 'expertises']) {
      final value = map[key];
      if (value is List) {
        return value
            .map((entry) {
              if (entry is String) return entry;
              if (entry is Map) return (entry['title'] ?? entry['name'] ?? '').toString();
              return '';
            })
            .where((entry) => entry.trim().isNotEmpty)
            .take(6)
            .toList();
      }
    }
    return const <String>[];
  }

  int? _countFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'proposals_count',
      'proposalsCount',
      'bids_count',
      'bidsCount',
      'offers_count',
    ]) {
      final value = map[key];
      if (value is int) return value;
      if (value is String) return int.tryParse(TextUtils.toLatinDigits(value));
    }
    return null;
  }
}
