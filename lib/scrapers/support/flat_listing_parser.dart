import 'package:html/dom.dart' as dom;

import '../../models/project_model.dart';
import '../../utils/text_utils.dart';
import '../base_scraper.dart';
import 'listing_fields.dart';

/// Shared parser for marketplaces that render their listing server side with
/// one anchor per project and no stable card class names.
///
/// This is exactly the shape of **کافه پروژه** (`app.cafeprozhe.com/projects`)
/// and **تایپیران** (`typeiran.com/projects`). Instead of hard-coding classes
/// that get hashed on every deploy, the "card" of an anchor is the largest
/// ancestor that still contains no *other* project link. That slice always
/// holds the title, the snippet, the budget/deadline labels and the publish
/// time, and it can never bleed into a neighbouring project.
class FlatListingParser {
  FlatListingParser({
    required BaseScraper scraper,
    required this.html,
    required this.pageUrl,
    required this.isProjectUrl,
    this.idOf,
    this.rejectUrl,
    this.skillsOf,
    this.titleOf,
    this.applyGenericVeto = true,
  }) : _scraper = scraper;

  final BaseScraper _scraper;
  final String html;
  final String pageUrl;
  final bool Function(String url) isProjectUrl;

  /// Id used to collapse duplicate anchors (mobile + desktop markup) of the
  /// same project. Falls back to the resolved URL.
  final String? Function(String url)? idOf;

  /// Extra veto, e.g. `/project/create` or `/project/suggestion/create/<id>`
  /// links that technically match the detail pattern.
  final bool Function(String url)? rejectUrl;

  /// Skill chips of the card, e.g. `a[href*="?skills="]` on کافه پروژه.
  final List<String> Function(dom.Element card)? skillsOf;

  /// Site specific title extraction. Return `null` to fall back to the generic
  /// heading/slug strategy.
  final String? Function(dom.Element card, dom.Element anchor, String cardText)? titleOf;

  /// Whether [BaseScraper.nonProjectPathSegments] is applied on top of
  /// [isProjectUrl]. Disable it for sources whose detail path contains a
  /// generic word (e.g. `/kareh/<seller>/…` on انجام میدم).
  final bool applyGenericVeto;

  static const List<String> _headingSelectors = <String>[
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  ];

  static const List<String> _trailingMetadata = <String>[
    'زمان پیشنهادی',
    'مهلت تحویل',
    'مهلت اجرا',
    'بودجه',
    'پیشنهادها',
    'ثبت پیشنهاد',
    'مشاهده پروژه',
    'مهارت‌ها',
  ];

  /// Parses the page into projects, newest first. Returns an empty list when
  /// the page is a valid "nothing matched" listing.
  List<FreelanceProject> parse() {
    final document = _scraper.parseDocument(html);
    final found = <String, FreelanceProject>{};
    var anchorsSeen = 0;

    for (final anchor in document.querySelectorAll('a[href]')) {
      final resolved = _resolve(anchor.attributes['href']);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      if (rejectUrl?.call(resolved) ?? false) continue;
      if (_scraper.isHiddenElement(anchor)) continue;
      anchorsSeen++;

      final id = idOf?.call(resolved) ?? resolved;
      final card = _cardFor(anchor, id);
      final cardText = _scraper.visibleText(card);
      final project = _projectFor(anchor, card, resolved, cardText);
      if (project == null) continue;
      final existing = found[id];
      if (existing == null || _richness(project) > _richness(existing)) {
        found[id] = project;
      }
    }

    if (found.isEmpty) {
      if (anchorsSeen == 0 && _scraper.hasEmptyResultMarker(document)) {
        return const <FreelanceProject>[];
      }
      throw ScrapeParseException(
        anchorsSeen == 0
            ? 'no project anchor matched the expected listing shape'
            : 'project anchors found but no title could be recovered',
        details: 'anchors=$anchorsSeen',
      );
    }

    final projects = found.values.toList(growable: true)
      ..sort((a, b) =>
          (b.postedAt ?? DateTime(2000)).compareTo(a.postedAt ?? DateTime(2000)));
    return projects.take(120).toList(growable: false);
  }

  String? _resolve(String? href) {
    final value = href?.trim() ?? '';
    if (value.isEmpty) return null;
    if (applyGenericVeto) return _scraper.absoluteUrl(value, pageUrl);
    return BaseScraper.resolveUrl(value, pageUrl);
  }

  /// Largest ancestor that still belongs to this one project.
  ///
  /// Distinct project *ids* are counted, not raw links: a card repeats the
  /// same detail link for its title and its «ارسال پیشنهاد» button, and those
  /// duplicates must not push the scope up to the whole list.
  dom.Element _cardFor(dom.Element anchor, String projectId) {
    dom.Element? node = anchor.parent;
    dom.Element best = anchor;
    var depth = 0;
    while (node != null && depth < 8) {
      if (_foreignProjectCount(node, projectId) > 0) break;
      best = node;
      node = node.parent;
      depth++;
    }
    return best;
  }

  int _foreignProjectCount(dom.Element element, String projectId) {
    for (final anchor in element.querySelectorAll('a[href]')) {
      final resolved = _resolve(anchor.attributes['href']);
      if (resolved == null || !isProjectUrl(resolved)) continue;
      if (rejectUrl?.call(resolved) ?? false) continue;
      if ((idOf?.call(resolved) ?? resolved) == projectId) continue;
      return 1;
    }
    return 0;
  }

  FreelanceProject? _projectFor(
    dom.Element anchor,
    dom.Element card,
    String url,
    String cardText,
  ) {
    final title = _cleanTitle(_scraper.pickTitle(<String?>[
      titleOf?.call(card, anchor, cardText),
      _headingText(card),
      TextUtils.collapse(anchor.text),
      _titleFromUrl(url),
    ]));
    if (title == null) return null;

    final budget = ListingFields.budget(cardText);
    return _scraper.makeProject(
      title: title,
      url: url,
      description: _withDeadline(_description(cardText, title), _deadlineOf(cardText)),
      budget: budget,
      postedAt: ListingFields.postedAt(cardText),
      skills: skillsOf?.call(card) ?? const <String>[],
      proposalCount: ListingFields.proposalCount(cardText),
    );
  }

  /// The most prominent heading of the card that is neither a label nor the
  /// employer name («باز», «مهارت‌ها», «ثبت پیشنهاد» …).
  String? _headingText(dom.Element card) {
    for (final selector in _headingSelectors) {
      for (final element in card.querySelectorAll(selector)) {
        final value = TextUtils.collapse(element.text);
        if (value.length < 5 || _isLabel(value)) continue;
        return value;
      }
    }
    return null;
  }

  /// «121543 - ماکسول» → «ماکسول»: کافه پروژه prefixes the employer's code.
  static final RegExp _leadingProjectCode = RegExp(r'^\d{3,8}\s*[-–]\s*');

  String? _cleanTitle(String? title) {
    if (title == null) return null;
    final cleaned = title.replaceFirst(_leadingProjectCode, '').trim();
    return cleaned.length >= 4 ? cleaned : title;
  }

  String _description(String cardText, String title) {
    if (cardText.isEmpty) return '';
    var value = cardText;
    final titleIndex = value.indexOf(title);
    if (titleIndex >= 0) value = value.substring(titleIndex + title.length);
    // Drop the publish caption sitting between the title and the snippet:
    // «انتشار ۱۷ ساعت پیش» / «۴ ساعت پیش» / «امروز».
    value = value
        .replaceFirst(RegExp(r'^\s*انتشار\s*'), '')
        .replaceFirst(
          RegExp(r'^\s*[0-9۰-۹٠-٩]+\s*(?:ثانیه|دقیقه|ساعت|روز|هفته|ماه)\s*(?:پیش|قبل)\s*'),
          '',
        )
        .replaceFirst(RegExp(r'^\s*(?:امروز|دیروز|همین حالا)\s*'), '');
    for (final marker in _trailingMetadata) {
      final index = value.indexOf(marker);
      if (index > 20) {
        value = value.substring(0, index);
        break;
      }
    }
    final cleaned = TextUtils.collapse(value);
    return cleaned.length >= 20 ? cleaned : '';
  }

  /// Deadline label of the card, falling back to the bare time value that
  /// تایپیران renders next to the views/proposals counters (its rows carry no
  /// «مهلت تحویل» label at all).
  String? _deadlineOf(String cardText) {
    final labelled = ListingFields.deadline(cardText);
    if (labelled != null) return labelled;
    final match = RegExp(r'(\d{1,4}\s*(?:ساعت|روز|هفته|ماه))').firstMatch(
      ListingFields.withoutPublishTime(cardText),
    );
    return match == null ? null : TextUtils.collapse(match.group(1));
  }

  /// The model has no deadline field, so the delivery time is appended to the
  /// description instead of being dropped.
  String _withDeadline(String description, String? deadline) {
    if (deadline == null) return description;
    final suffix = 'مهلت تحویل: $deadline';
    return description.isEmpty ? suffix : '$description — $suffix';
  }

  static const Set<String> _labels = <String>{
    'باز',
    'بسته',
    'مهارت‌ها',
    'ثبت پیشنهاد',
    'مشاهده پروژه',
    'ارسال پیشنهاد',
    'مشاهده همه',
    'اطلاعات بیشتر',
  };

  bool _isLabel(String value) => _labels.contains(value);

  String? _titleFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    if (segments.isEmpty) return null;
    var slug = BaseScraper.safeDecode(segments.last);
    if (RegExp(r'^\d+$').hasMatch(slug) && segments.length >= 2) {
      slug = BaseScraper.safeDecode(segments[segments.length - 2]);
    }
    final value = slug.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return value.length >= 6 ? value : null;
  }

  int _richness(FreelanceProject project) =>
      project.description.length +
      (project.hasBudget ? 50 : 0) +
      (project.postedAt != null ? 20 : 0) +
      project.skills.length * 5;
}
