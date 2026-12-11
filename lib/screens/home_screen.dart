import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/project_model.dart';
import '../services/aggregator_service.dart';
import '../services/storage_service.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _storage = StorageService();
  final _aggregator = AggregatorService();
  final _searchController = TextEditingController();
  List<ProjectModel> _projects = [];
  List<String> _keywords = [];
  Map<String, bool> _platforms = {};
  Map<String, String> _statuses = {};
  Map<String, String> _errors = {};
  DateTime? _lastRefresh;
  bool _loading = false;
  bool _favoritesOnly = false;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final values = await Future.wait([
      _storage.loadKeywords(), _storage.loadPlatforms(), _storage.loadStatuses(), _storage.loadLastRefresh(),
    ]);
    if (!mounted) return;
    _keywords = values[0] as List<String>;
    _platforms = values[1] as Map<String, bool>;
    _statuses = values[2] as Map<String, String>;
    _lastRefresh = values[3] as DateTime?;
    setState(() {});
    await _refresh();
  }

  Future<void> _refresh({String? keyword}) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final enabled = _platforms.entries.where((e) => e.value).map((e) => e.key).toList();
      final result = await _aggregator.fetchAll(keyword: keyword, platforms: enabled);
      final now = DateTime.now();
      await _storage.saveLastRefresh(now);
      if (!mounted) return;
      setState(() { _projects = result.projects; _errors = result.errors; _lastRefresh = now; });
    } catch (error) {
      if (mounted) _showMessage('دریافت پروژه‌ها ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleStatus(ProjectModel project, String status) async {
    final next = _statuses[project.id] == status ? '' : status;
    await _storage.setProjectStatus(project.id, next);
    if (mounted) setState(() { if (next.isEmpty) { _statuses.remove(project.id); } else { _statuses[project.id] = next; } });
  }

  Future<void> _open(ProjectModel project) async {
    final uri = Uri.tryParse(project.url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) _showMessage('بازکردن پیوند ممکن نشد');
    }
  }

  void _showMessage(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  List<ProjectModel> get _visibleProjects => _projects.where((project) {
    final q = _filter.trim().toLowerCase();
    final matches = q.isEmpty || '${project.title} ${project.description} ${project.platform}'.toLowerCase().contains(q);
    return matches && (!_favoritesOnly || _statuses[project.id] == 'favorite');
  }).toList();

  @override
  void dispose() { _searchController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final projects = _visibleProjects;
    return Scaffold(
      appBar: AppBar(
        title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('رادار فریلنسر', style: TextStyle(fontWeight: FontWeight.w800)),
          Text('پروژه‌های تازه، یک‌جا', style: TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
        actions: [
          IconButton(tooltip: 'علاقه‌مندی‌ها', onPressed: () => setState(() => _favoritesOnly = !_favoritesOnly),
            icon: Icon(_favoritesOnly ? Icons.favorite : Icons.favorite_border, color: _favoritesOnly ? Colors.red : null)),
          IconButton(tooltip: 'تنظیمات', onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(storage: _storage)));
            _keywords = await _storage.loadKeywords(); _platforms = await _storage.loadPlatforms();
            if (mounted) { setState(() {}); await _refresh(); }
          }, icon: const Icon(Icons.tune)),
        ],
      ),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Column(children: [
          Row(children: [
            Expanded(child: TextField(controller: _searchController,
              onChanged: (value) => setState(() => _filter = value),
              onSubmitted: (value) => _refresh(keyword: value.trim().isEmpty ? null : value.trim()),
              decoration: InputDecoration(hintText: 'جست‌وجو یا دریافت با واژه', prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () {
                  FocusScope.of(context).unfocus();
                  final value = _searchController.text.trim(); _refresh(keyword: value.isEmpty ? null : value);
                }), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
            )),
            const SizedBox(width: 8),
            IconButton.filledTonal(tooltip: 'به‌روزرسانی', onPressed: _loading ? null : () => _refresh(),
              icon: _loading ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh)),
          ]),
          if (_keywords.isNotEmpty) Align(alignment: Alignment.centerRight, child: SingleChildScrollView(
            scrollDirection: Axis.horizontal, child: Row(children: _keywords.map((word) => Padding(
              padding: const EdgeInsets.only(left: 6, top: 8), child: ActionChip(label: Text(word), onPressed: () {
                _searchController.text = word; setState(() => _filter = word); _refresh(keyword: word);
              }),
            )).toList()),
          )),
          Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(top: 8), child: Text(
            _lastRefresh == null ? 'هنوز به‌روزرسانی نشده' : 'آخرین بررسی: ${DateFormat('yyyy/MM/dd  HH:mm').format(_lastRefresh!.toLocal())}',
            style: Theme.of(context).textTheme.bodySmall,
          ))),
        ])),
        if (_errors.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Card(color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(padding: const EdgeInsets.all(10), child: Text('برخی منابع پاسخ ندادند: ${_errors.keys.join('، ')}', style: const TextStyle(fontSize: 12))))),
        Expanded(child: _loading && _projects.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : projects.isEmpty
              ? _EmptyState(loading: _loading, hasEnabledSource: _platforms.values.any((v) => v), onRefresh: () => _refresh())
              : RefreshIndicator(onRefresh: () => _refresh(), child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: projects.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _ProjectCard(
                    project: projects[index], status: _statuses[projects[index].id] ?? '',
                    onOpen: () => _open(projects[index]),
                    onFavorite: () => _toggleStatus(projects[index], 'favorite'),
                    onSeen: () => _toggleStatus(projects[index], 'seen'),
                  ),
                ))),
      ]),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.project, required this.status, required this.onOpen, required this.onFavorite, required this.onSeen});
  final ProjectModel project;
  final String status;
  final VoidCallback onOpen, onFavorite, onSeen;

  @override
  Widget build(BuildContext context) => Card(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(.5))),
    child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onOpen, child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(30)), child: Text(project.platform, style: const TextStyle(fontSize: 12))),
          const Spacer(),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'علاقه‌مندی', onPressed: onFavorite,
            icon: Icon(status == 'favorite' ? Icons.favorite : Icons.favorite_border, color: status == 'favorite' ? Colors.red : null)),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'علامت‌گذاری به‌عنوان دیده‌شده', onPressed: onSeen,
            icon: Icon(status == 'seen' ? Icons.visibility : Icons.visibility_outlined)),
        ]),
        const SizedBox(height: 4),
        Text(project.title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold), maxLines: 2, overflow: TextOverflow.ellipsis),
        if (project.description.isNotEmpty) ...[
          const SizedBox(height: 8), Text(project.description, maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.black54)),
        ],
        const SizedBox(height: 12),
        Row(children: [
          if (project.budget != null) Expanded(child: Text(project.budget!, style: const TextStyle(fontWeight: FontWeight.w600))),
          const Spacer(),
          const Icon(Icons.open_in_new, size: 16), const SizedBox(width: 4), const Text('مشاهده پروژه', style: TextStyle(fontSize: 12)),
        ]),
      ],
    ))),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.loading, required this.hasEnabledSource, required this.onRefresh});
  final bool loading, hasEnabledSource;
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(
    mainAxisSize: MainAxisSize.min, children: [
      Icon(loading ? Icons.radar : Icons.search_off, size: 56, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 16),
      Text(!hasEnabledSource ? 'هیچ منبعی فعال نیست' : loading ? 'در حال بررسی منابع…' : 'پروژه‌ای پیدا نشد', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Text(!hasEnabledSource ? 'از تنظیمات، دست‌کم یک منبع را فعال کنید.' : 'بعداً دوباره امتحان کنید یا واژهٔ دیگری جست‌وجو کنید.', textAlign: TextAlign.center),
      const SizedBox(height: 16), if (!loading && hasEnabledSource) OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.refresh), label: const Text('تلاش دوباره')),
    ],
  )));
}
