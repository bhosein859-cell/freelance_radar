import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/project_model.dart';
import '../scrapers/scrape_result.dart';
import '../services/aggregator_service.dart';
import '../services/storage_service.dart';
import '../utils/jalali_date.dart';
import 'settings_screen.dart';
import 'source_status_sheet.dart';

/// Main listing screen: quick filters, search, favourites and source health.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _storage = StorageService();
  final _aggregator = AggregatorService();
  final _searchController = TextEditingController();

  /// Projects from the latest refresh (or the on-device cache).
  List<FreelanceProject> _projects = <FreelanceProject>[];

  /// Full snapshots of favourited projects, kept even after they vanish
  /// from the source site.
  List<FreelanceProject> _favorites = <FreelanceProject>[];

  Map<String, ProjectFlags> _flags = <String, ProjectFlags>{};
  List<ScrapeResult> _results = <ScrapeResult>[];
  List<String> _keywords = <String>[];
  Map<String, bool> _platforms = <String, bool>{};
  Set<String> _seenIds = <String>{};

  DateTime? _lastRefresh;
  bool _loading = false;
  bool _loadedFromCache = false;
  bool _favoritesOnly = false;
  bool _hideSeen = false;
  String _filter = '';
  String _platformFilter = _allPlatforms;
  String? _lastKeyword;

  static const String _allPlatforms = 'همه';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final values = await Future.wait(<Future<Object?>>[
      _storage.loadKeywords(),
      _storage.loadPlatforms(),
      _storage.loadProjectFlags(),
      _storage.loadLastRefresh(),
      _storage.loadProjects(),
      _storage.loadFavorites(),
      _storage.loadSeenIds(),
    ]);
    if (!mounted) return;
    setState(() {
      _keywords = values[0] as List<String>;
      _platforms = values[1] as Map<String, bool>;
      _flags = values[2] as Map<String, ProjectFlags>;
      _lastRefresh = values[3] as DateTime?;
      _projects = values[4] as List<FreelanceProject>;
      _favorites = values[5] as List<FreelanceProject>;
      _seenIds = values[6] as Set<String>;
      _loadedFromCache = _projects.isNotEmpty;
    });
    await _refresh(keepKeyword: true);
  }

  /// Reloads everything the UI depends on, then optionally fetches.
  Future<void> _refresh({String? keyword, bool keepKeyword = false}) async {
    if (_loading) return;
    if (!keepKeyword) _lastKeyword = keyword;
    setState(() => _loading = true);
    try {
      final enabled = _platforms.entries
          .where((entry) => entry.value)
          .map((entry) => entry.key)
          .toList(growable: false);
      // "New" = not present in the cache and never seen before.
      final knownIds = <String>{
        ..._projects.map((project) => project.id),
        ..._seenIds,
      };

      final result = await _aggregator.fetchAll(
        keyword: _lastKeyword,
        platforms: enabled,
        knownIds: knownIds,
      );
      if (!mounted) return;
      final now = DateTime.now();

      await _storage.saveLastRefresh(now);

      final flags = await _storage.loadProjectFlags();
      final favoriteIds = <String>{
        for (final entry in flags.entries)
          if (entry.value.favorite) entry.key,
      };

      // Remember every id we have now displayed, so the next refresh can badge
      // only genuinely new projects.
      final nextSeenIds = <String>{
        ..._seenIds,
        ...result.projects.map((project) => project.id),
        ..._projects.map((project) => project.id),
      };

      if (result.projects.isNotEmpty) {
        await _storage.saveProjects(result.projects);
        await _storage.saveSeenIds(nextSeenIds);
      }

      // Push fresh snapshots into the favourites archive.
      await _storage.syncFavorites(
        favourites: <FreelanceProject>[...result.projects, ..._projects],
        favoriteIds: favoriteIds,
      );
      await _storage.saveSourceStatus(<String, String>{
        for (final source in result.results)
          source.sourceKey:
              '${source.status.persianLabel}${source.statusCode == null ? '' : ' (HTTP ${source.statusCode})'}',
      });

      final favorites = await _storage.loadFavorites();
      if (!mounted) return;
      setState(() {
        _results = result.results;
        _lastRefresh = now;
        _flags = flags;
        _favorites = favorites;
        _seenIds = nextSeenIds;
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

  Future<void> _toggleFavorite(FreelanceProject project) async {
    final current = _flags[project.id] ?? const ProjectFlags();
    final next = !current.favorite;
    await _storage.toggleFavorite(project.id, favorite: next);
    final flags = await _storage.loadProjectFlags();
    final favoriteIds = <String>{
      for (final entry in flags.entries)
        if (entry.value.favorite) entry.key,
    };
    await _storage.syncFavorites(
      favourites: <FreelanceProject>[
        if (next) project,
        ..._projects,
        ..._favorites,
      ],
      favoriteIds: favoriteIds,
    );
    final favorites = await _storage.loadFavorites();
    if (!mounted) return;
    setState(() {
      _flags = flags;
      _favorites = favorites;
    });
  }

  Future<void> _toggleSeen(FreelanceProject project) async {
    final current = _flags[project.id] ?? const ProjectFlags();
    final next = !current.seen;
    // Only `seen` changes; an existing favourite flag is preserved.
    await _storage.toggleSeen(project.id, seen: next);
    final flags = await _storage.loadProjectFlags();
    if (!mounted) return;
    setState(() => _flags = flags);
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

  bool _isFavorite(FreelanceProject project) => _flags[project.id]?.favorite ?? false;

  bool _isSeen(FreelanceProject project) => _flags[project.id]?.seen ?? false;

  List<String> get _platformChoices => <String>[
        _allPlatforms,
        ..._platforms.keys,
      ];

  List<FreelanceProject> get _visibleProjects {
    // Favourites come from the archive so they survive removal at the source.
    final source = _favoritesOnly ? <FreelanceProject>[..._favorites, ..._projects] : _projects;
    final seenUrls = <String>{};
    final query = _filter.trim().toLowerCase();
    return source.where((project) {
      if (!seenUrls.add(project.url)) return false;
      if (_favoritesOnly && !_isFavorite(project)) return false;
      if (_hideSeen && _isSeen(project)) return false;
      if (_platformFilter != _allPlatforms && project.sourceName != _platformFilter) return false;
      if (query.isEmpty) return true;
      final haystack =
          '${project.title} ${project.description} ${project.sourceName} ${project.skills.join(' ')}'
              .toLowerCase();
      return haystack.contains(query);
    }).toList(growable: false);
  }

  List<ScrapeResult> get _failedResults =>
      _results.where((result) => result.status.isFailure).toList(growable: false);

  /// Failures worth a red banner.
  ///
  /// «دامنه در دسترس نیست» (hijacked / JS-only sources) is expected and stays
  /// in «وضعیت منابع» instead of nagging on every refresh.
  List<ScrapeResult> get _bannerFailures => _failedResults
      .where((result) => result.status != ScrapeStatus.unavailable)
      .toList(growable: false);

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsScreen(storage: _storage)),
    );
    if (!mounted) return;
    final values = await Future.wait(<Future<Object?>>[
      _storage.loadKeywords(),
      _storage.loadPlatforms(),
      _storage.loadProjectFlags(),
    ]);
    if (!mounted) return;
    setState(() {
      _keywords = values[0] as List<String>;
      _platforms = values[1] as Map<String, bool>;
      _flags = values[2] as Map<String, ProjectFlags>;
    });
    await _refresh(keepKeyword: true);
  }

  Future<void> _clearSearch() async {
    _searchController.clear();
    setState(() => _filter = '');
    // A cleared box means "show everything again": drop the keyword too.
    if (_lastKeyword != null) {
      await _refresh(keyword: null);
    }
  }

  void _openSourceStatus() {
    SourceStatusSheet.show(
      context,
      results: _results,
      onRetry: () => _refresh(keepKeyword: true),
    );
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
    final failures = _bannerFailures;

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
            onPressed: _openSourceStatus,
            icon: Badge(
              isLabelVisible: failures.isNotEmpty,
              label: Text('${failures.length}'),
              child: const Icon(Icons.monitor_heart_outlined),
            ),
          ),
          IconButton(
            tooltip: _favoritesOnly ? 'نمایش همه' : 'علاقه‌مندی‌ها',
            onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly),
            icon: Icon(
              _favoritesOnly ? Icons.favorite : Icons.favorite_border,
              color: _favoritesOnly ? Colors.red : null,
            ),
          ),
          IconButton(tooltip: 'تنظیمات', onPressed: _openSettings, icon: const Icon(Icons.tune)),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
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
                          hintText: 'جست‌وجو یا دریافت با واژه',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (_searchController.text.isNotEmpty || _filter.isNotEmpty)
                                IconButton(
                                  tooltip: 'پاک‌کردن جست‌وجو',
                                  icon: const Icon(Icons.close, size: 20),
                                  onPressed: _clearSearch,
                                ),
                              IconButton(
                                tooltip: 'دریافت از منابع با این واژه',
                                icon: const Icon(Icons.arrow_forward),
                                onPressed: () {
                                  FocusScope.of(context).unfocus();
                                  final value = _searchController.text.trim();
                                  _refresh(keyword: value.isEmpty ? null : value);
                                },
                              ),
                            ],
                          ),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'به‌روزرسانی',
                      onPressed: _loading
                          ? null
                          : () => _refresh(
                                keyword: _searchController.text.trim().isEmpty
                                    ? null
                                    : _searchController.text.trim(),
                              ),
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
                const SizedBox(height: 8),
                // Quick platform filters + hide-seen toggle.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final name in _platformChoices)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: FilterChip(
                            label: Text(name),
                            selected: _platformFilter == name,
                            onSelected: (_) => setState(() => _platformFilter = name),
                          ),
                        ),
                      const SizedBox(width: 8),
                      FilterChip(
                        avatar: _hideSeen ? null : const Icon(Icons.visibility_off_outlined, size: 16),
                        label: const Text('مخفی‌کردن دیده‌شده‌ها'),
                        selected: _hideSeen,
                        onSelected: (value) => setState(() => _hideSeen = value),
                      ),
                    ],
                  ),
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
                        Flexible(
                          child: Text(
                            _lastRefresh == null
                                ? 'هنوز به‌روزرسانی نشده'
                                : 'آخرین بررسی: ${formatLastRefresh(_lastRefresh!)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        if (_loadedFromCache) ...<Widget>[
                          const SizedBox(width: 8),
                          _Pill(
                            label: 'نمایش از حافظهٔ دستگاه',
                            color: theme.colorScheme.surfaceContainerHighest,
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Material(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _openSourceStatus,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'دریافت از این منابع ممکن نشد: '
                                '${failures.map((result) => result.sourceName).join('، ')}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        // Inline, per-platform reason + a shortcut to full details.
                        for (final failure in failures)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, right: 26),
                            child: Text(
                              '• ${failure.sourceName}: ${failure.errorMessage ?? 'خطای نامشخص'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onErrorContainer.withValues(alpha: .85),
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _openSourceStatus,
                            icon: const Icon(Icons.info_outline, size: 16),
                            label: const Text('جزئیات خطاها'),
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
                        favoritesOnly: _favoritesOnly,
                        hasEnabledSource: _platforms.values.any((value) => value),
                        hasFailure: failures.isNotEmpty,
                        onRefresh: () => _refresh(keepKeyword: true),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _refresh(
                          keyword: _searchController.text.trim().isEmpty
                              ? null
                              : _searchController.text.trim(),
                        ),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: projects.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final project = projects[index];
                            return _ProjectCard(
                              project: project,
                              isFavorite: _isFavorite(project),
                              isSeen: _isSeen(project),
                              onOpen: () => _open(project),
                              onFavorite: () => _toggleFavorite(project),
                              onSeen: () => _toggleSeen(project),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      );
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.project,
    required this.isFavorite,
    required this.isSeen,
    required this.onOpen,
    required this.onFavorite,
    required this.onSeen,
  });

  final FreelanceProject project;
  final bool isFavorite;
  final bool isSeen;
  final VoidCallback onOpen;
  final VoidCallback onFavorite;
  final VoidCallback onSeen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: isSeen ? 0.72 : 1,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: theme.dividerColor.withValues(alpha: .5)),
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
                    if (project.isNew) ...<Widget>[
                      const SizedBox(width: 6),
                      _Pill(label: 'جدید', color: theme.colorScheme.tertiaryContainer),
                    ],
                    if (project.postedAt != null) ...<Widget>[
                      const SizedBox(width: 8),
                      Text(
                        formatRelativePersian(project.postedAt!),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'علاقه‌مندی',
                      onPressed: onFavorite,
                      icon: Icon(
                        isFavorite ? Icons.favorite : Icons.favorite_border,
                        color: isFavorite ? Colors.red : null,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: isSeen ? 'علامت‌گذاری به‌عنوان ندیده' : 'دیده‌شده',
                      onPressed: onSeen,
                      icon: Icon(isSeen ? Icons.visibility : Icons.visibility_outlined),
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
                if (project.description.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    project.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: Colors.black54),
                  ),
                ],
                if (project.hasSkills) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: project.skills
                        .take(4)
                        .map(
                          (skill) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Text(skill, style: const TextStyle(fontSize: 11)),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 12),
                // Row children are either `Expanded`/`Flexible` or plain widgets;
                // mixing `Expanded` with `Spacer` inside the same Row threw
                // "Incorrect use of ParentDataWidget" on narrow screens.
                Row(
                  children: <Widget>[
                    if (project.hasBudget)
                      Expanded(
                        flex: 2,
                        child: Text(
                          project.budget!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      )
                    else
                      const Spacer(),
                    if (project.proposalCount != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${toPersianDigits('${project.proposalCount}')} پیشنهاد',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    const SizedBox(width: 10),
                    const Icon(Icons.open_in_new, size: 16),
                    const SizedBox(width: 4),
                    const Text('مشاهده', style: TextStyle(fontSize: 12)),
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
    required this.favoritesOnly,
    required this.hasEnabledSource,
    required this.hasFailure,
    required this.onRefresh,
  });

  final bool loading;
  final bool favoritesOnly;
  final bool hasEnabledSource;
  final bool hasFailure;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String title;
    final String subtitle;
    if (favoritesOnly) {
      title = 'هنوز پروژه‌ای را علاقه‌مند نکرده‌اید';
      subtitle = 'با زدن قلب روی هر کارت، پروژه در همین تب نگه داشته می‌شود.';
    } else if (!hasEnabledSource) {
      title = 'هیچ منبعی فعال نیست';
      subtitle = 'از تنظیمات، دست‌کم یک منبع را فعال کنید.';
    } else if (loading) {
      title = 'در حال بررسی منابع…';
      subtitle = 'درخواست‌ها مستقیم به سایت‌ها فرستاده می‌شود.';
    } else if (hasFailure) {
      title = 'پروژه‌ای دریافت نشد';
      subtitle = 'منابع پاسخ معتبری ندادند. جزئیات خطاها را ببینید تا دلیل دقیق را بدانید.';
    } else {
      title = 'پروژه‌ای پیدا نشد';
      subtitle = 'بعداً دوباره تلاش کنید، فیلترها را بردارید یا واژهٔ دیگری جست‌وجو کنید.';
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
                  : favoritesOnly
                      ? Icons.favorite_border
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
            if (!loading && hasEnabledSource && !favoritesOnly)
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
