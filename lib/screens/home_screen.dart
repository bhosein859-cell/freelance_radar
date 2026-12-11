import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/project_model.dart';
import '../scrapers/scrape_result.dart';
import '../services/aggregator_service.dart';
import '../services/storage_service.dart';
import '../utils/jalali_date.dart';
import 'settings_screen.dart';
import 'source_status_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _storage = StorageService();
  final _aggregator = AggregatorService();
  final _searchController = TextEditingController();

  List<FreelanceProject> _projects = <FreelanceProject>[];
  List<ScrapeResult> _results = <ScrapeResult>[];
  List<String> _keywords = <String>[];
  Map<String, bool> _platforms = <String, bool>{};
  Map<String, String> _statuses = <String, String>{};
  DateTime? _lastRefresh;
  bool _loading = false;
  bool _loadedFromCache = false;
  bool _favoritesOnly = false;
  String _filter = '';
  String? _lastKeyword;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final values = await Future.wait(<Future<Object?>>[
      _storage.loadKeywords(),
      _storage.loadPlatforms(),
      _storage.loadStatuses(),
      _storage.loadLastRefresh(),
      _storage.loadProjects(),
    ]);
    if (!mounted) return;
    setState(() {
      _keywords = values[0] as List<String>;
      _platforms = values[1] as Map<String, bool>;
      _statuses = values[2] as Map<String, String>;
      _lastRefresh = values[3] as DateTime?;
      _projects = values[4] as List<FreelanceProject>;
      _loadedFromCache = _projects.isNotEmpty;
    });
    await _refresh();
  }

  Future<void> _refresh({String? keyword, bool keepKeyword = false}) async {
    if (_loading) return;
    if (!keepKeyword) _lastKeyword = keyword;
    setState(() => _loading = true);
    try {
      final enabled = _platforms.entries
          .where((entry) => entry.value)
          .map((entry) => entry.key)
          .toList(growable: false);
      final result = await _aggregator.fetchAll(keyword: _lastKeyword, platforms: enabled);
      if (!mounted) return;
      final now = DateTime.now();

      await _storage.saveLastRefresh(now);
      if (result.projects.isNotEmpty) {
        await _storage.saveProjects(result.projects);
      }
      await _storage.saveSourceStatus(<String, String>{
        for (final source in result.results)
          source.sourceKey:
              '${source.status.persianLabel}${source.statusCode == null ? '' : ' (HTTP ${source.statusCode})'}',
      });

      if (!mounted) return;
      setState(() {
        _results = result.results;
        _lastRefresh = now;
        if (result.projects.isNotEmpty) {
          _projects = result.projects;
          _loadedFromCache = false;
        } else if (result.results.isNotEmpty &&
            result.results.every((source) => source.status.isFailure)) {
          // Every source failed: keep the cached list instead of wiping the
          // screen, and let the banner explain why nothing was refreshed.
          _loadedFromCache = _projects.isNotEmpty;
        } else {
          // At least one source answered and genuinely had no matches.
          _projects = const <FreelanceProject>[];
          _loadedFromCache = false;
        }
      });
    } catch (error) {
      if (mounted) _showMessage('دریافت پروژه‌ها ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleStatus(FreelanceProject project, String status) async {
    final next = _statuses[project.id] == status ? '' : status;
    await _storage.setProjectStatus(project.id, next);
    if (!mounted) return;
    setState(() {
      if (next.isEmpty) {
        _statuses.remove(project.id);
      } else {
        _statuses[project.id] = next;
      }
    });
  }

  Future<void> _open(FreelanceProject project) async {
    final uri = Uri.tryParse(project.url);
    if (uri == null) {
      _showMessage('نشانی پروژه معتبر نیست');
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) _showMessage('بازکردن پیوند ممکن نشد');
  }

  void _showMessage(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  List<FreelanceProject> get _visibleProjects => _projects.where((project) {
        final query = _filter.trim().toLowerCase();
        final haystack =
            '${project.title} ${project.description} ${project.sourceName} ${project.skills.join(' ')}'
                .toLowerCase();
        final matches = query.isEmpty || haystack.contains(query);
        return matches && (!_favoritesOnly || _statuses[project.id] == 'favorite');
      }).toList(growable: false);

  List<ScrapeResult> get _failedResults =>
      _results.where((result) => result.status.isFailure).toList(growable: false);

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsScreen(storage: _storage)),
    );
    if (!mounted) return;
    final values = await Future.wait(<Future<Object?>>[
      _storage.loadKeywords(),
      _storage.loadPlatforms(),
    ]);
    if (!mounted) return;
    setState(() {
      _keywords = values[0] as List<String>;
      _platforms = values[1] as Map<String, bool>;
    });
    await _refresh(keepKeyword: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final projects = _visibleProjects;
    final failures = _failedResults;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('رادار فریلنسر', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('پروژه‌های تازه، یک‌جا', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'وضعیت منابع',
            onPressed: () => SourceStatusSheet.show(
              context,
              results: _results,
              onRetry: () => _refresh(keepKeyword: true),
            ),
            icon: Badge(
              isLabelVisible: failures.isNotEmpty,
              label: Text('${failures.length}'),
              child: const Icon(Icons.monitor_heart_outlined),
            ),
          ),
          IconButton(
            tooltip: 'علاقه‌مندی‌ها',
            onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly),
            icon: Icon(_favoritesOnly ? Icons.favorite : Icons.favorite_border,
                color: _favoritesOnly ? Colors.red : null),
          ),
          IconButton(tooltip: 'تنظیمات', onPressed: _openSettings, icon: const Icon(Icons.tune)),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _filter = value),
                        onSubmitted: (value) => _refresh(
                          keyword: value.trim().isEmpty ? null : value.trim(),
                        ),
                        decoration: InputDecoration(
                          hintText: 'جست‌وجو در نتایج یا دریافت با واژه',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: IconButton(
                            tooltip: 'دریافت از منابع با این واژه',
                            icon: const Icon(Icons.arrow_forward),
                            onPressed: () {
                              FocusScope.of(context).unfocus();
                              final value = _searchController.text.trim();
                              _refresh(keyword: value.isEmpty ? null : value);
                            },
                          ),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'به‌روزرسانی',
                      onPressed: _loading ? null : () => _refresh(keepKeyword: true),
                      icon: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                    ),
                  ],
                ),
                if (_keywords.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _keywords
                            .map((word) => Padding(
                                  padding: const EdgeInsets.only(left: 6, top: 8),
                                  child: ActionChip(
                                    label: Text(word),
                                    onPressed: () {
                                      _searchController.text = word;
                                      setState(() => _filter = word);
                                      _refresh(keyword: word);
                                    },
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: <Widget>[
                        Text(
                          _lastRefresh == null
                              ? 'هنوز به‌روزرسانی نشده'
                              : 'آخرین بررسی: ${toPersianDigits(formatJalaliNumeric(_lastRefresh!, withTime: true))}',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (_loadedFromCache) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceVariant,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text('نمایش از حافظهٔ دستگاه',
                                style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (failures.isNotEmpty && !_loading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Material(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => SourceStatusSheet.show(
                    context,
                    results: _results,
                    onRetry: () => _refresh(keepKeyword: true),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.warning_amber_rounded,
                            size: 18, color: theme.colorScheme.onErrorContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'دریافت از این منابع ممکن نشد: '
                            '${failures.map((result) => result.sourceName).join('، ')}'
                            ' — برای جزئیات بزنید',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: _loading && _projects.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : projects.isEmpty
                    ? _EmptyState(
                        loading: _loading,
                        hasEnabledSource: _platforms.values.any((value) => value),
                        hasFailure: failures.isNotEmpty,
                        onRefresh: () => _refresh(keepKeyword: true),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _refresh(keepKeyword: true),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: projects.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) => _ProjectCard(
                            project: projects[index],
                            status: _statuses[projects[index].id] ?? '',
                            onOpen: () => _open(projects[index]),
                            onFavorite: () => _toggleStatus(projects[index], 'favorite'),
                            onSeen: () => _toggleStatus(projects[index], 'seen'),
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.project,
    required this.status,
    required this.onOpen,
    required this.onFavorite,
    required this.onSeen,
  });

  final FreelanceProject project;
  final String status;
  final VoidCallback onOpen;
  final VoidCallback onFavorite;
  final VoidCallback onSeen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seen = status == 'seen';
    return Opacity(
      opacity: seen ? 0.75 : 1,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: theme.dividerColor.withOpacity(.5)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Text(project.sourceName, style: const TextStyle(fontSize: 12)),
                    ),
                    if (project.postedAt != null) ...[
                      const SizedBox(width: 8),
                      Text(toPersianDigits(formatJalaliLong(project.postedAt!)),
                          style: theme.textTheme.bodySmall),
                    ],
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'علاقه‌مندی',
                      onPressed: onFavorite,
                      icon: Icon(
                        status == 'favorite' ? Icons.favorite : Icons.favorite_border,
                        color: status == 'favorite' ? Colors.red : null,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'دیده‌شده',
                      onPressed: onSeen,
                      icon: Icon(
                        seen ? Icons.visibility : Icons.visibility_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  project.title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (project.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    project.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: Colors.black54),
                  ),
                ],
                if (project.hasSkills) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: project.skills
                        .take(4)
                        .map((skill) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: theme.dividerColor),
                              ),
                              child: Text(skill, style: const TextStyle(fontSize: 11)),
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    if (project.hasBudget)
                      Expanded(
                        child: Text(
                          project.budget!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    if (project.proposalCount != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text('${toPersianDigits('${project.proposalCount}')} پیشنهاد',
                            style: theme.textTheme.bodySmall),
                      ),
                    const Spacer(),
                    const Icon(Icons.open_in_new, size: 16),
                    const SizedBox(width: 4),
                    const Text('مشاهده پروژه', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.loading,
    required this.hasEnabledSource,
    required this.hasFailure,
    required this.onRefresh,
  });

  final bool loading;
  final bool hasEnabledSource;
  final bool hasFailure;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String title;
    final String subtitle;
    if (!hasEnabledSource) {
      title = 'هیچ منبعی فعال نیست';
      subtitle = 'از تنظیمات، دست‌کم یک منبع را فعال کنید.';
    } else if (loading) {
      title = 'در حال بررسی منابع…';
      subtitle = 'درخواست‌ها مستقیم به سایت‌ها فرستاده می‌شود.';
    } else if (hasFailure) {
      title = 'پروژه‌ای دریافت نشد';
      subtitle = 'منابع پاسخ معتبری ندادند. «وضعیت منابع» را ببینید تا دلیل دقیق را بدانید.';
    } else {
      title = 'پروژه‌ای پیدا نشد';
      subtitle = 'بعداً دوباره تلاش کنید یا واژهٔ دیگری جست‌وجو کنید.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              loading
                  ? Icons.radar
                  : hasFailure
                      ? Icons.cloud_off
                      : Icons.search_off,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(subtitle, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (!loading && hasEnabledSource)
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh),
                label: const Text('تلاش دوباره'),
              ),
          ],
        ),
      ),
    );
  }
}
