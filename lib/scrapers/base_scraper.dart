import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/project_model.dart';

abstract class BaseScraper {
  BaseScraper({required this.platform, required this.searchUrl})
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 15),
          followRedirects: true,
          maxRedirects: 5,
          responseType: ResponseType.plain,
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
            'Accept-Language': 'fa-IR,fa;q=0.9,en-US;q=0.8,en;q=0.7',
            'Cache-Control': 'no-cache',
          },
        ));

  final String platform;
  final String searchUrl;
  final Dio _dio;

  Future<List<ProjectModel>> fetch({String? keyword}) async {
    final target = keyword == null || keyword.trim().isEmpty
        ? searchUrl
        : withKeyword(keyword.trim());
    final response = await _dio.get<String>(target);
    final html = response.data;
    if (html == null || html.isEmpty) return const [];
    return parse(html, response.realUri.toString());
  }

  String withKeyword(String keyword) =>
      '$searchUrl${searchUrl.contains('?') ? '&' : '?'}q=${Uri.encodeQueryComponent(keyword)}';

  List<ProjectModel> parse(String source, String pageUrl) {
    final document = html_parser.parse(source);
    final candidates = <ProjectModel>[];
    final seen = <String>{};

    // First preference: recognizable project-card containers.
    const cardSelectors = [
      '[class*="project-card"]', '[class*="projectCard"]',
      '[class*="project-item"]', '[class*="projectItem"]',
      '[class*="job-card"]', '[class*="job-item"]',
      'article', '[data-testid*="project"]',
    ];
    for (final selector in cardSelectors) {
      for (final card in document.querySelectorAll(selector)) {
        final project = projectFromElement(card, pageUrl);
        if (project != null && seen.add(project.url)) candidates.add(project);
      }
    }

    // Fallback to links that look like project detail links. This handles markup
    // changes while excluding navigation links and very short labels.
    for (final anchor in document.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href'] ?? '';
      final text = clean(anchor.text);
      if (text.length < 8 || !looksLikeProjectPath(href)) continue;
      final project = projectFromAnchor(anchor, pageUrl);
      if (project != null && seen.add(project.url)) candidates.add(project);
    }
    return candidates.take(100).toList(growable: false);
  }

  ProjectModel? projectFromElement(dom.Element element, String pageUrl) {
    final anchor = element.querySelector('a[href]');
    if (anchor == null) return null;
    final titleElement = element.querySelector('h1, h2, h3, h4, [class*="title"]') ?? anchor;
    final title = clean(titleElement.text);
    if (title.length < 5 || title.length > 180) return null;
    final url = resolveUrl(anchor.attributes['href'] ?? '', pageUrl);
    if (url == null || !looksLikeProjectPath(url)) return null;
    final description = clean(element.querySelector('[class*="description"], p')?.text ?? '');
    return makeProject(title: title, url: url, description: description,
        budget: findBudget(clean(element.text)));
  }

  ProjectModel? projectFromAnchor(dom.Element anchor, String pageUrl) {
    final title = clean(anchor.text);
    final url = resolveUrl(anchor.attributes['href'] ?? '', pageUrl);
    if (url == null || title.length < 8 || title.length > 180) return null;
    final context = clean(anchor.parent?.parent?.text ?? anchor.parent?.text ?? '');
    return makeProject(title: title, url: url,
        description: context == title ? '' : context,
        budget: findBudget(context));
  }

  ProjectModel makeProject({required String title, required String url,
      required String description, String? budget}) => ProjectModel(
        id: '${platform.toLowerCase()}_${_stableHash(url)}',
        title: title,
        url: url,
        platform: platform,
        description: description.length > 300 ? '${description.substring(0, 300)}…' : description,
        budget: budget,
      );

  String clean(String input) => input.replaceAll(RegExp(r'\s+'), ' ').trim();

  int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  String? findBudget(String text) {
    final match = RegExp(r'([\d۰-۹٠-٩,٬.]+\s*(?:تا|[-–])?\s*[\d۰-۹٠-٩,٬.]*\s*(?:تومان|ریال|میلیون|هزار))')
        .firstMatch(text);
    return match?.group(0)?.trim();
  }

  bool looksLikeProjectPath(String path) {
    final value = path.toLowerCase();
    return value.contains('project') || value.contains('job') || value.contains('task') ||
        value.contains('/p/') || value.contains('/offer/');
  }

  String? resolveUrl(String href, String base) {
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript:')) return null;
    final uri = Uri.tryParse(base)?.resolve(href);
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https')) return null;
    return uri.toString();
  }
}
