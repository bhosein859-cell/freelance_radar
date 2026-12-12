import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/listing_fields.dart';

/// Dedicated scraper for **لنسریفای / lancerify.com**.
///
/// Site facts this parser relies on:
/// * the public list is `https://lancerify.com/search-projects`
///   (`/projects` does not exist);
/// * detail links are `https://lancerify.com/project/<persian-slug>-<numericId>`;
/// * `https://lancerify.com/projects/<skill>` are skill chips, never details;
/// * `https://lancerify.com/project/post-project` (and
///   `/project/suggestion/...`) are actions, not projects;
/// * a card shows a relative publish time («۱ روز پیش»), optional badges
///   (ویژه/فوری/متمایز), the title, the snippet, 0–4 skill links, then the
///   labelled block «بودجه ۲۵,۰۰۰,۰۰۰ تومان»، «مهلت تحویل ۵ روز»،
///   «پیشنهادها ۱ نفر» and the «ارسال پیشنهاد» button.
///
/// The numeric suffix of the slug is the stable key; the slug itself is only
/// cosmetic.
class LancerifyScraper extends BaseScraper {
  LancerifyScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'لنسریفای',
          sourceKey: 'lancerify',
          seedUrls: const <String>[
            'https://lancerify.com/search-projects',
          ],
          // The listing ships a «جستجو» box but no documented GET parameter;
          // sending an unknown one is silently ignored, so the keyword is
          // applied locally instead of returning 12 unrelated projects.
          supportsServerSearch: false,
        );

  static final RegExp _detailPath = RegExp(
    r'^/project/[^/]*?-(\d{2,9})/?$',
    caseSensitive: false,
  );

  static const Set<String> _nonDetailFirstSegments = <String>{
    'post-project',
    'post',
    'create',
    'new',
    'suggestion',
    'suggestions',
    'edit',
  };

  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (!uri.host.endsWith('lancerify.com')) return false;
    final segments = uri.pathSegments;
    if (segments.length != 2) return false;
    if (segments.first.toLowerCase() != 'project') return false;
    if (_nonDetailFirstSegments.contains(segments[1].toLowerCase())) return false;
    return _detailPath.hasMatch(uri.path);
  }

  /// `.../sakht-video-20626` → `20626`
  String? projectId(String url) =>
      _detailPath.firstMatch(Uri.tryParse(url)?.path ?? '')?.group(1);

  @override
  List<FreelanceProject> parse(String html, String pageUrl) {
    final document = parseDocument(html);
    final found = <String, FreelanceProject>{};
    var anchorsSeen = 0;
    final origin = originOf(pageUrl);

    for (final anchor in document.querySelectorAll('a[href]')) {
      final resolved = absoluteUrl(anchor.attributes['href'], pageUrl);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      if (isHiddenElement(anchor)) continue;
      anchorsSeen++;

      final id = projectId(resolved);
      if (id == null) continue;
      final card = _cardFor(anchor, id, origin);
      final cardText = visibleText(card);
      final title = _titleOf(card, anchor, cardText, origin);
      if (title == null) continue;

      final project = makeProject(
        title: title,
        url: resolved,
        description: _description(cardText, title),
        budget: ListingFields.budget(cardText),
        postedAt: ListingFields.postedAt(cardText),
        skills: _skills(card),
        proposalCount: ListingFields.proposalCount(cardText),
      );

      final existing = found[id];
      if (existing == null || _richness(project) > _richness(existing)) {
        found[id] = project;
      }
    }

    if (found.isEmpty) {
      if (anchorsSeen == 0 && hasEmptyResultMarker(document)) {
        return const <FreelanceProject>[];
      }
      throw ScrapeParseException(
        anchorsSeen == 0
            ? 'no /project/<slug>-<id> anchor found'
            : 'project anchors found but no title could be recovered',
        details: 'anchors=$anchorsSeen',
      );
    }

    final projects = found.values.toList(growable: true)
      ..sort((a, b) =>
          (b.postedAt ?? DateTime(2000)).compareTo(a.postedAt ?? DateTime(2000)));
    return projects.take(120).toList(growable: false);
  }

  /// Card of [anchor]: the largest ancestor that holds no *other* project.
  dom.Element _cardFor(dom.Element anchor, String projectId, String origin) {
    dom.Element? node = anchor.parent;
    dom.Element best = anchor;
    var depth = 0;
    while (node != null && depth < 8) {
      var foreign = false;
      for (final link in node.querySelectorAll('a[href]')) {
        final resolved = BaseScraper.resolveUrl(link.attributes['href'] ?? '', origin);
        if (resolved == null || !isProjectUrl(resolved)) continue;
        if (projectId(resolved) == projectId) continue;
        foreign = true;
        break;
      }
      if (foreign) break;
      best = node;
      node = node.parent;
      depth++;
    }
    return best;
  }

  /// The card title is the detail anchor whose text is the longest label of
  /// the card (the badge texts «ویژه»/«فوری» sit next to it).
  String? _titleOf(dom.Element card, dom.Element anchor, String cardText, String uriBase) {
    var best = '';
    for (final link in card.querySelectorAll('a[href]')) {
      final resolved = BaseScraper.resolveUrl(link.attributes['href'] ?? '', uriBase);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      final value = TextUtils.collapse(link.text);
      if (value.length > best.length) best = value;
    }
    final candidates = <String?>[
      best,
      TextUtils.collapse(anchor.text),
      firstTextOf(card, const <String>['h1', 'h2', 'h3', 'h4']),
    ];
    return pickTitle(candidates, minLength: 6);
  }

  List<String> _skills(dom.Element card) {
    final skills = <String>[];
    for (final link in card.querySelectorAll('a[href*="/projects/"]')) {
      final uri = Uri.tryParse(link.attributes['href'] ?? '');
      if (uri == null || uri.pathSegments.length < 2) continue;
      final value = TextUtils.collapse(link.text);
      if (value.isEmpty || value.length > 45) continue;
      if (skills.contains(value)) continue;
      skills.add(value);
      if (skills.length >= 6) break;
    }
    return skills;
  }

  String _description(String cardText, String title) {
    if (cardText.isEmpty) return '';
    var value = cardText;
    final titleIndex = value.indexOf(title);
    if (titleIndex >= 0) value = value.substring(titleIndex + title.length);
    for (final marker in const <String>[
      'بودجه',
      'مهلت تحویل',
      'پیشنهادها',
      'ارسال پیشنهاد',
    ]) {
      final index = value.indexOf(marker);
      if (index > 15) {
        value = value.substring(0, index);
        break;
      }
    }
    final cleaned = TextUtils.collapse(value);
    return cleaned.length >= 20 ? cleaned : '';
  }

  int _richness(FreelanceProject project) =>
      project.description.length +
      (project.hasBudget ? 50 : 0) +
      (project.postedAt != null ? 20 : 0) +
      project.skills.length * 5;
}
