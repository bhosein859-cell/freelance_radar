import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../base_scraper.dart';

/// A project candidate recovered from machine readable markup
/// (JSON-LD, Next.js `__NEXT_DATA__`, inline JSON blobs).
class StructuredItem {
  const StructuredItem({
    this.url,
    this.title,
    this.description,
    this.budget,
    this.postedAt,
    this.skills = const <String>[],
    this.proposalCount,
  });

  final String? url;
  final String? title;
  final String? description;
  final String? budget;
  final DateTime? postedAt;
  final List<String> skills;
  final int? proposalCount;

  bool get isUsable => (url ?? '').isNotEmpty && (title ?? '').isNotEmpty;

  @override
  String toString() => 'StructuredItem($title, $url)';
}

/// Generic extractor for structured data embedded in HTML pages.
///
/// This is shared infrastructure: it knows nothing about a specific
/// marketplace. Site scrapers call it as an *additional* parsing strategy
/// and validate the results against their own URL patterns.
class StructuredData {
  const StructuredData._();

  /// All JSON documents found in `<script type="application/ld+json">`.
  static List<Object?> jsonLdDocuments(dom.Document document) {
    final documents = <Object?>[];
    for (final script in document.querySelectorAll('script[type="application/ld+json"]')) {
      final raw = script.text.trim();
      if (raw.isEmpty) continue;
      final decoded = _tryDecode(raw);
      if (decoded != null) documents.add(decoded);
    }
    return documents;
  }

  /// JSON payload of a Next.js application, when present.
  static Map<String, dynamic>? nextData(dom.Document document) {
    final script = document.querySelector('script#__NEXT_DATA__');
    if (script == null) return null;
    final decoded = _tryDecode(script.text.trim());
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  /// Extracts project-ish entries from JSON-LD documents.
  ///
  /// Understands `ItemList > ListItem > item`, `Product`, `JobPosting`,
  /// `CreativeWork` and `Offer` nodes. Each entry is validated by the
  /// caller against its own URL pattern, so a broad net is fine here.
  static List<StructuredItem> fromJsonLd(
    dom.Document document, {
    required String baseUrl,
    Set<String> acceptedTypes = const <String>{
      'listitem',
      'product',
      'jobposting',
      'creativework',
      'offer',
      'service',
    },
  }) {
    final items = <StructuredItem>[];
    for (final doc in jsonLdDocuments(document)) {
      _walkJsonLd(doc, baseUrl, acceptedTypes, items, 0);
    }
    return items;
  }

  /// Recursively walks arbitrary JSON and returns maps that look like a
  /// project (have a title-ish key *and* a link-ish key).
  static List<Map<String, dynamic>> projectMaps(Object? json,
      {int maxDepth = 12, int maxResults = 400}) {
    final results = <Map<String, dynamic>>[];
    _walkForProjects(json, results, maxDepth, 0, maxResults);
    return results;
  }

  /// Reads `title`, `name`, `label` (in that order) from a map.
  static String? titleOf(Map<String, dynamic> map) {
    for (final key in const <String>['title', 'name', 'projectTitle', 'label', 'subject']) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  /// Reads a URL-ish field from a map.
  static String? urlOf(Map<String, dynamic> map) {
    for (final key in const <String>[
      'url',
      'href',
      'link',
      'slug',
      'permalink',
      'projectUrl',
      'project_url',
      'absolute_url',
    ]) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  static String? descriptionOf(Map<String, dynamic> map) {
    for (final key in const <String>['description', 'summary', 'excerpt', 'body', 'content']) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  static void _walkJsonLd(
    Object? node,
    String baseUrl,
    Set<String> acceptedTypes,
    List<StructuredItem> out,
    int depth,
  ) {
    if (depth > 8 || out.length > 200) return;
    if (node is List) {
      for (final entry in node) {
        _walkJsonLd(entry, baseUrl, acceptedTypes, out, depth + 1);
      }
      return;
    }
    if (node is! Map) return;

    final map = node.cast<String, dynamic>();
    final rawType = map['@type'];
    final types = rawType is List
        ? rawType.map((value) => value.toString().toLowerCase())
        : <String>[(rawType ?? '').toString().toLowerCase()];
    final matched = types.any(acceptedTypes.contains);

    if (matched) {
      final nested = map['item'] is Map ? map['item'] as Map : map;
      final item = _itemFromMap(nested.cast<String, dynamic>(), baseUrl);
      if (item != null) out.add(item);
    }

    for (final value in map.values) {
      if (value is Map || value is List) {
        _walkJsonLd(value, baseUrl, acceptedTypes, out, depth + 1);
      }
    }
  }

  static StructuredItem? _itemFromMap(Map<String, dynamic> map, String baseUrl) {
    var url = urlOf(map);
    if (url == null) return null;
    // A stray `%` in a href would throw "Illegal percent encoding"; the shared
    // helper escapes it instead of dropping the item.
    final resolved = Uri.tryParse(baseUrl)?.resolve(BaseScraper.resolveUrl(url, baseUrl) ?? url);
    if (resolved == null) return null;
    url = resolved.toString();

    final rawOffers = map['offers'] ?? map['priceSpecification'];
    final offerMap = rawOffers is Map
        ? rawOffers.cast<String, dynamic>()
        : (rawOffers is List && rawOffers.isNotEmpty && rawOffers.first is Map
            ? (rawOffers.first as Map).cast<String, dynamic>()
            : null);
    final budget = offerMap == null ? null : _budgetFromOffer(offerMap);

    return StructuredItem(
      url: url,
      title: titleOf(map),
      description: descriptionOf(map),
      budget: budget,
      postedAt: DateTime.tryParse((map['datePosted'] ?? map['datePublished'] ?? map['dateCreated'] ?? '').toString()),
    );
  }

  /// Formats an `Offer` / `AggregateOffer` node as a display budget,
  /// e.g. `800000 تا 2500000 تومان`.
  static String? _budgetFromOffer(Map<String, dynamic> offer) {
    final low = (offer['price'] ?? offer['lowPrice'] ?? offer['minPrice'] ?? '').toString().trim();
    final high = (offer['highPrice'] ?? offer['maxPrice'] ?? '').toString().trim();
    final currency = (offer['priceCurrency'] ?? '').toString().toUpperCase();
    final suffix = switch (currency) {
      'IRR' => ' ریال',
      'IRT' || 'TOMAN' => ' تومان',
      _ => '',
    };
    if (low.isEmpty && high.isEmpty) return null;
    if (low.isEmpty) return 'تا $high$suffix'.trim();
    if (high.isEmpty || high == low) return '$low$suffix'.trim();
    return '$low تا $high$suffix'.trim();
  }

  static void _walkForProjects(
    Object? node,
    List<Map<String, dynamic>> out,
    int maxDepth,
    int depth,
    int maxResults,
  ) {
    if (depth > maxDepth || out.length >= maxResults) return;
    if (node is List) {
      for (final entry in node) {
        _walkForProjects(entry, out, maxDepth, depth + 1, maxResults);
      }
      return;
    }
    if (node is! Map) return;

    final map = node.cast<String, dynamic>();
    final title = titleOf(map);
    final url = urlOf(map);
    final looksLikeProject = title != null &&
        title.length >= 6 &&
        url != null &&
        (map.containsKey('budget') ||
            map.containsKey('price') ||
            map.containsKey('description') ||
            map.containsKey('posted_at') ||
            map.containsKey('created_at') ||
            map.containsKey('skills'));
    if (looksLikeProject) {
      out.add(map);
    }
    for (final value in map.values) {
      if (value is Map || value is List) {
        _walkForProjects(value, out, maxDepth, depth + 1, maxResults);
      }
    }
  }

  static Object? _tryDecode(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      // Some sites wrap the payload in a JS assignment or HTML comment.
      final start = raw.indexOf('{');
      final end = raw.lastIndexOf('}');
      if (start != -1 && end > start) {
        try {
          return jsonDecode(raw.substring(start, end + 1));
        } catch (_) {
          return null;
        }
      }
      return null;
    }
  }

  /// Convenience: parses a raw HTML string when a scraper only has text.
  static dom.Document asDocument(String html) => html_parser.parse(html);
}
