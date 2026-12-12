import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/flat_listing_parser.dart';

/// Dedicated scraper for **تایپیران / typeiran.com**.
///
/// Site facts this parser relies on:
/// * the public list is `https://typeiran.com/projects` (a Next.js page that
///   is still server rendered, so every row is inside the HTML);
/// * the keyword filter is the real `keyword` query parameter
///   (`/projects?keyword=تایپ`) and the server honours it;
/// * detail links look like `https://typeiran.com/project/<numericId>/<slug>`;
/// * a row carries `[#<id>] <title>`, the employer name, a relative publish
///   time («۴ ساعت پیش»), the status «باز», a deadline («2 ساعت»), a view
///   count and a proposal count.
///
/// The numeric id is always present, so it doubles as the stable key and
/// protects against the mobile/desktop duplicate rows.
class TypeiranScraper extends BaseScraper {
  TypeiranScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'تایپیران',
          sourceKey: 'typeiran',
          seedUrls: const <String>[
            'https://typeiran.com/projects',
          ],
        );

  static final RegExp _projectPath = RegExp(
    r'^/project/(\d{3,9})(?:/|$)',
    caseSensitive: false,
  );

  /// «\[#882355\] تایپ فوری» — the bracketed id is a stable title marker.
  static final RegExp _markedTitle = RegExp(r'\[#(\d{3,9})\]\s*(.+)');

  @override
  String get keywordParameter => 'keyword';

  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (!uri.host.endsWith('typeiran.com')) return false;
    return _projectPath.hasMatch(uri.path);
  }

  String? projectId(String url) =>
      _projectPath.firstMatch(Uri.tryParse(url)?.path ?? '')?.group(1);

  @override
  List<FreelanceProject> parse(String html, String pageUrl) => FlatListingParser(
        scraper: this,
        html: html,
        pageUrl: pageUrl,
        isProjectUrl: isProjectUrl,
        idOf: projectId,
        titleOf: _markedTitleOf,
      ).parse();

  /// The title sits in the row heading right after the `[#<id>]` marker:
  /// «[#882355] تایپ فوری». Reading it from the heading keeps the description
  /// snippet out of the title (a plain text walk cannot tell where a title
  /// ends and the employer's snippet begins).
  String? _markedTitleOf(dom.Element card, dom.Element anchor, String cardText) {
    for (final selector in const <String>['h1', 'h2', 'h3', 'h4', 'h5', 'h6']) {
      for (final heading in card.querySelectorAll(selector)) {
        final value = TextUtils.collapse(heading.text).replaceFirst(_idPrefix, '').trim();
        if (value.length >= 4) return value;
      }
    }
    // No heading: fall back to the marker line, cut at the first strong
    // punctuation so only the headline survives.
    final match = _markedTitle.firstMatch(cardText);
    if (match == null) return null;
    final rest = TextUtils.collapse(match.group(2)).split(RegExp(r'[.،؛؟!]')).first;
    final value = TextUtils.collapse(rest);
    if (value.length < 6) return null;
    return TextUtils.shorten(value, 90);
  }

  static final RegExp _idPrefix = RegExp(r'^\[#\d{3,9}\]\s*');
}
