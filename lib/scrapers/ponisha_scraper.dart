import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/structured_data.dart';

/// Dedicated scraper for **پونیشا / ponisha.ir**.
///
/// Site facts this parser relies on:
/// * the public project list lives at `/search/projects`;
/// * detail pages are `/project/<numericId>/<category-slug>/<title-slug>`
///   (older links use the two-segment `/project/<id>/<title-slug>` form);
/// * every card shows a budget («بودجه») and a relative publish time
///   («۴ ساعت پیش»), plus optional skill chips.
///
/// The numeric id is always present, so it doubles as the stable key and
/// protects against duplicate cards (mobile/desktop markup variants).
class PonishaScraper extends BaseScraper {
  PonishaScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'پونیشا',
          sourceKey: 'ponisha',
          seedUrls: const <String>[
            'https://ponisha.ir/search/projects',
            'https://ponisha.ir/projects',
          ],
        );

  static final RegExp _projectPath = RegExp(
    r'^/project(?:s)?/(\d{3,9})(?:/|$)',
    caseSensitive: false,
  );

  static const List<String> _titleSelectors = <String>[
    '[class*="title"]',
    'h2',
    'h3',
    'h4',
    'a[class*="title"]',
  ];

  static const List<String> _budgetSelectors = <String>[
    '[class*="budget"]',
    '[class*="price"]',
    '[class*="amount"]',
    '[class*="money"]',
  ];

  static const List<String> _dateSelectors = <String>[
    'time',
    '[class*="date"]',
    '[class*="time"]',
    '[class*="publish"]',
  ];

  static const List<String> _descriptionSelectors = <String>[
    '[class*="description"]',
    '[class*="desc"]',
    '[class*="summary"]',
    '[class*="excerpt"]',
    'p',
  ];

  static const List<String> _skillSelectors = <String>[
    '[class*="skill"]',
    '[class*="tag"]',
    '[class*="chip"]',
    'a[href*="skill"]',
  ];

  /// The new site puts the keyword in `query`; older links used `q`.
  @override
  List<String> buildListingUrls({String? keyword}) {
    final value = keyword?.trim() ?? '';
    if (value.isEmpty) return seedUrls;
    return seedUrls
        .map((url) => appendQuery(url, 'query', value))
        .toList(growable: false);
  }


  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.endsWith('ponisha.ir')) return false;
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

    // Strategy 1: cards wrapping a /project/<id> anchor.
    for (final anchor in queryAll(document, <String>['a[href]'])) {
      final resolved = absoluteUrl(anchor.attributes['href'], pageUrl);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      final id = projectId(resolved);
      if (id == null) continue;
      final card = _enclosingCard(anchor);
      if (card == null) continue;
      final project = _projectFrom(anchor, card, resolved);
      if (project == null) continue;
      // Prefer the card that yielded the most information.
      final existing = found[id];
      if (existing == null || _richness(project) > _richness(existing)) {
        found[id] = project;
      }
    }

    // Strategy 2: structured data.
    for (final item in StructuredData.fromJsonLd(document, baseUrl: pageUrl)) {
      final url = item.url ?? '';
      if (!isProjectUrl(url)) continue;
      final id = projectId(url) ?? url;
      final title = pickTitle(<String?>[item.title]);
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

    // Strategy 3: JSON payload (Next.js / Nuxt style).
    final payload = StructuredData.nextData(document);
    for (final map in StructuredData.projectMaps(payload)) {
      final rawUrl = StructuredData.urlOf(map);
      if (rawUrl == null) continue;
      final resolved = absoluteUrl(rawUrl, origin);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      final id = projectId(resolved) ?? resolved;
      final title = pickTitle(<String?>[StructuredData.titleOf(map)]);
      if (title == null) continue;
      found.putIfAbsent(
        id,
        () => makeProject(
          title: title,
          url: resolved,
          description: StructuredData.descriptionOf(map) ?? '',
          budget: _budgetFromMap(map) ?? TextUtils.extractBudget(StructuredData.descriptionOf(map)),
          postedAt: TextUtils.parseAnyDate(_dateFromMap(map)),
          skills: _skillsFromMap(map),
          proposalCount: _proposalCountFromMap(map),
        ),
      );
    }

    if (found.isEmpty) {
      if (_looksLikeEmptyResult(document)) return const <FreelanceProject>[];
      throw const ScrapeParseException(
        'no ponisha link matched /project/<numeric id>',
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
    for (var depth = 0; depth < 6; depth++) {
      final parent = current.parent;
      if (parent == null) break;
      current = parent;
      if (current.localName == 'article' || current.localName == 'li') return current;
      final marker = '${current.className} ${current.id}'.toLowerCase();
      if (marker.contains('card') ||
          marker.contains('project') ||
          marker.contains('item') ||
          marker.contains('row') ||
          marker.contains('box')) {
        return current;
      }
    }
    return anchor.parent ?? anchor;
  }

  FreelanceProject? _projectFrom(dom.Element anchor, dom.Element card, String url, String id) {
    final cardText = visibleText(card);
    final title = pickTitle(<String?>[
      firstNonEmptyText(card, _titleSelectors),
      TextUtils.collapse(anchor.text),
      _titleFromUrl(url),
    ]);
    if (title == null) return null;

    // Budget: the first Persian money phrase anywhere in the card.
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
      final candidate = attributeOf(element, <String>['datetime', 'data-time', 'title']) ??
          textOf(element);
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
      'پیشنهاددهنده',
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
      if (value.length >= 25 && value != title) return value;
    }
    return '';
  }

  List<String> _skills(dom.Element card, String cardText) {
    final chips = <String>[];
    for (final element in queryAll(card, _skillSelectors)) {
      final value = TextUtils.collapse(element.text).replaceAll('#', '').replaceAll('_', ' ');
      if (value.isEmpty || value.length > 40 || chips.contains(value)) continue;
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

  /// `/project/153894/link-building-seo/لینک-سازی...` -> «لینک سازی ...»
  /// Only used as a last resort when no visible title is available.
  String? _titleFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    if (segments.length < 3) return null;
    final slug = Uri.decodeComponent(segments.last).replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return slug.length >= 6 ? slug : null;
  }

  int _richness(FreelanceProject project) =>
      project.description.length +
      (project.hasBudget ? 50 : 0) +
      (project.postedAt != null ? 20 : 0) +
      project.skills.length * 5;

  bool _looksLikeEmptyResult(dom.Document document) {
    final text = TextUtils.collapse(document.body?.text).toLowerCase();
    if (text.isEmpty) return false;
    return TextUtils.containsAny(text, <String>[
      'پروژه‌ای یافت نشد',
      'پروژه ای یافت نشد',
      'نتیجه‌ای یافت نشد',
      'نتیجه ای یافت نشد',
      'موردی یافت نشد',
      'no projects',
      'nothing found',
    ]);
  }

  String? _budgetFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'budget',
      'price',
      'amount',
      'min_budget',
      'max_budget',
      'budget_range',
    ]) {
      final value = map[key];
      if (value == null) continue;
      if (value is num) return '${TextUtils.toLatinDigits('$value')} تومان';
      if (value is String) {
        final parsed = TextUtils.extractBudget(value) ?? TextUtils.normaliseBudget(value);
        if (parsed != null) return parsed;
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

  String? _dateFromMap(Map<String, dynamic> map) {
    for (final key in const <String>[
      'created_at',
      'createdAt',
      'published_at',
      'publishedAt',
      'posted_at',
      'expires_at',
    ]) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  List<String> _skillsFromMap(Map<String, dynamic> map) {
    for (final key in const <String>['skills', 'tags', 'expertises', 'categories']) {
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

  int? _proposalCountFromMap(Map<String, dynamic> map) {
    for (final key in const <String>['proposals_count', 'proposalsCount', 'bids_count']) {
      final value = map[key];
      if (value is int) return value;
      if (value is String) return int.tryParse(TextUtils.toLatinDigits(value));
    }
    return null;
  }
}
