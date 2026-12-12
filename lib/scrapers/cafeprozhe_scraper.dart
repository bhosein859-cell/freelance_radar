import 'package:html/dom.dart' as dom;

import '../models/project_model.dart';
import '../utils/text_utils.dart';
import 'base_scraper.dart';
import 'support/flat_listing_parser.dart';

/// Dedicated scraper for **کافه پروژه / cafeprozhe.com**.
///
/// Site facts this parser relies on:
/// * the public, server-rendered list is `https://app.cafeprozhe.com/projects`
///   (the apex `cafeprozhe.com` is a WordPress blog, not a listing);
/// * detail links are `https://app.cafeprozhe.com/project/<id>` and
///   `https://app.cafeprozhe.com/project/<id>/<code>-<slug>`;
/// * `https://app.cafeprozhe.com/project/suggestion/create/<id>` is the
///   "send a proposal" action — it must never be treated as a project;
/// * a card shows `انتشار ۱۷ ساعت پیش`, the snippet, then
///   `- زمان پیشنهادی ۳۰ روز`, `- بودجه ۵,۰۰۰,۰۰۰ تومان`, `- ۱ پیشنهاد`
///   and the skill chips (`/projects?skills=2018`).
///
/// The numeric id is the stable key, so the two link shapes of one project
/// collapse into a single result.
class CafeProzheScraper extends BaseScraper {
  CafeProzheScraper({
    super.client,
    super.maxAttempts,
    super.minInterval,
    super.requestTimeout,
  }) : super(
          platform: 'کافه پروژه',
          sourceKey: 'cafeprozhe',
          seedUrls: const <String>[
            'https://app.cafeprozhe.com/projects',
          ],
          // No documented GET search parameter on this listing; the
          // aggregator filters the fetched page locally instead of sending a
          // query the site would silently ignore.
          supportsServerSearch: false,
        );

  static final RegExp _projectPath = RegExp(
    r'^/project/(\d{2,9})(?:/|$)',
    caseSensitive: false,
  );

  /// `/project/suggestion/create/<id>` matches the path above, so the action
  /// links are filtered explicitly.
  static const Set<String> _actionSegments = <String>{
    'suggestion',
    'suggestions',
    'create',
    'edit',
    'delete',
  };

  bool isProjectUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (!uri.host.endsWith('cafeprozhe.com')) return false;
    final match = _projectPath.firstMatch(uri.path);
    if (match == null) return false;
    final second = uri.pathSegments.length > 1 ? uri.pathSegments[1].toLowerCase() : '';
    if (_actionSegments.contains(second)) return false;
    return true;
  }

  String? projectId(String url) => _projectPath.firstMatch(Uri.tryParse(url)?.path ?? '')?.group(1);

  @override
  List<FreelanceProject> parse(String html, String pageUrl) => FlatListingParser(
        scraper: this,
        html: html,
        pageUrl: pageUrl,
        isProjectUrl: isProjectUrl,
        idOf: projectId,
        titleOf: _titleOf,
        skillsOf: _skills,
      ).parse();

  /// The title is the first real heading of the card; کافه پروژه prefixes it
  /// with the employer's project code («121543 - ماکسول»), which is stripped
  /// by the shared parser.
  String? _titleOf(dom.Element card, dom.Element anchor, String cardText) {
    for (final selector in const <String>['h1', 'h2', 'h3', 'h4', 'h5']) {
      for (final element in card.querySelectorAll(selector)) {
        final value = TextUtils.collapse(element.text);
        if (value.length >= 5) return value;
      }
    }
    return null;
  }

  List<String> _skills(dom.Element card) {
    final skills = <String>[];
    for (final anchor in card.querySelectorAll('a[href*="skills="]')) {
      final value = TextUtils.collapse(anchor.text);
      if (value.isEmpty || value.length > 45) continue;
      if (skills.contains(value)) continue;
      skills.add(value);
      if (skills.length >= 6) break;
    }
    return skills;
  }
}
